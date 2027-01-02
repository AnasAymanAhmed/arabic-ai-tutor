import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:share_plus/share_plus.dart';

import '../models/chat_attachment.dart';
import '../utils/app_log.dart';
import '../utils/assistant_text.dart';
import '../models/chat_session.dart';
import '../models/curriculum_subject.dart';
import '../models/research_export_action.dart';
import '../models/skill.dart';
import '../models/answer_style.dart';
import '../services/ai_service.dart';
import '../services/offline_ai_service.dart';
import '../services/research_background_service.dart';
import '../services/research_cancellation.dart';
import '../services/research_evidence_engine.dart';
import '../services/engines/engine_checkpoint.dart';
import '../models/research_mission.dart';
import '../models/research_pdf_style.dart';
import '../services/research_service.dart';
import '../services/research_export_service.dart';
import '../storage/app_storage.dart';
import '../storage/chat_image_storage.dart';
import '../utils/chat_history.dart';

class ChatController extends ChangeNotifier {
  String selectedModel = 'curriculum-mode';
  ResearchPath researchPath = ResearchPath.school;
  ResearchDepth researchDepth = ResearchDepth.low;
  CurriculumSubject selectedSubject = CurriculumSubject.arabic;
  List<Skill> pinnedSkills = [];
  List<Skill> allSkills = [];
  final List<ChatSession> _sessions = [];
  final Map<String, dynamic> settings = {};
  ChatSession? activeSession;
  bool isLoading = false;
  bool isPreparingMessage = false;
  int _sessionSelectionGeneration = 0;
  int get sessionSelectionGeneration => _sessionSelectionGeneration;
  StreamSubscription<String>? streamSubscription;
  Timer? responseFlushTimer;
  final StringBuffer streamResponseDeltas = StringBuffer();
  String streamResponseSnapshot = '';
  bool streamResponseIsDelta = false;
  bool streamResponseRemoveBranding = true;
  Map<String, dynamic>? streamTargetChat;
  List? streamTargetMessages;
  int? streamTargetMessageIndex;
  int? streamTargetGeneration;
  int streamGeneration = 0;
  bool Function()? isNearBottom;
  VoidCallback? onFollowOutput;
  bool _disposed = false;
  int _researchGeneration = 0;
  ResearchCancellation? _researchCancellation;
  Timer? _researchPersistTimer;
  ChatController({ResearchService? researchService})
    : _researchService = researchService ?? ResearchService();

  final ResearchService _researchService;

  List<ChatSession> get sessions => List.unmodifiable(_sessions);

  List<Map<String, dynamic>> get sessionRecords =>
      _sessions.map((session) => session.toMap()).toList(growable: false);

  Map<String, dynamic>? get activeChat => activeSession?.toMap();

  Future<String> initialize() async {
    await AppStorage.loadCachedCurriculum();
    await OfflineAiService.discoverModelOnStartup();
    unawaited(
      AppStorage.syncCurriculumIfDue().then((result) {
        if (result != null && !result.succeeded) {
          AppLog.error(
            'curriculum',
            result.error ?? 'curriculum refresh failed',
            message: 'تعذر تحديث المنهج تلقائيًا',
          );
        }
      }),
    );
    final loadedSessions = await AppStorage.loadSessions();
    final loadedSettings = await AppStorage.loadSettings();
    final draft = await AppStorage.loadDraft();
    final loadedPinnedSkills = await AppStorage.loadPinnedSkills();
    final loadedSkills = await AppStorage.loadSkills();
    if (_disposed) return draft;
    _sessions
      ..clear()
      ..addAll(loadedSessions.map(ChatSession.new));
    settings
      ..clear()
      ..addAll(loadedSettings);
    pinnedSkills = loadedPinnedSkills;
    allSkills = loadedSkills;
    activeSession = ChatSession(_newEmptyChat());
    await normaliseInterruptedRuns();
    if (_disposed) return draft;
    notifyListeners();
    return draft;
  }

  Future<void> refreshSkills() async {
    final loadedPinnedSkills = await AppStorage.loadPinnedSkills();
    final loadedSkills = await AppStorage.loadSkills();
    if (_disposed) return;
    pinnedSkills = loadedPinnedSkills;
    allSkills = loadedSkills;
    notifyListeners();
  }

  Future<void> saveDraft(String draft) async {
    try {
      await AppStorage.saveDraft(draft);
    } catch (error) {
      AppLog.error('chat', error, message: 'تعذر حفظ مسودة السؤال');
    }
  }

  Map<String, dynamic> createEmptyChat() => _newEmptyChat();

  void setActiveChat(Map<String, dynamic>? chat) {
    activeSession = chat == null ? null : ChatSession(chat);
    // A chat opened after startup may still carry a stale running flag.
    unawaited(normaliseInterruptedRuns());
  }

  void addSession(Map<String, dynamic> session) {
    if (_sessions.any((item) => item.id == session['id'].toString())) return;
    _sessions.insert(0, ChatSession(session));
    sortSessions();
  }

  void removeSession(Map<String, dynamic> session) {
    _sessions.removeWhere((item) => identical(item.toMap(), session));
  }

  void clearSessions() {
    _sessions.clear();
  }

  void togglePinned(Map<String, dynamic> session) {
    session['pinned'] = session['pinned'] != true;
    sortSessions();
    unawaited(AppStorage.saveSession(session, saveMessages: false));
  }

  Future<void> renameSession(Map<String, dynamic> session, String title) async {
    session['title'] = title;
    await AppStorage.saveSession(session, saveMessages: false);
  }

  /// Saves the session before it leaves the screen. A running generation or
  /// research job keeps its message list loaded and untouched, so switching
  /// chats or starting a new one never cancels the work in flight.
  Future<void> unloadSession(Map<String, dynamic> session) async {
    if (session['messagesLoaded'] != true ||
        !_sessions.any((item) => identical(item.toMap(), session))) {
      return;
    }
    await AppStorage.saveSession(session);
    if (_hasActiveWork(session)) return;
    session['messages'] = <Map<String, dynamic>>[];
    session['messagesLoaded'] = false;
  }

  bool _hasActiveWork(Map<String, dynamic> chat) {
    if (!isLoading) return false;
    if (identical(streamTargetChat, chat)) return true;
    final messages = chat['messages'];
    return messages is List &&
        messages.whereType<Map>().any(
          (message) => message['researchPhase'] == 'writing',
        );
  }

  Future<void> stopGeneration() async {
    if (selectedModel == 'research-mode' && activeChat != null) {
      cancelResearch(activeChat!);
    } else {
      invalidateResearch();
    }
    flushStreamResponse();
    streamGeneration++;
    await streamSubscription?.cancel();
    streamSubscription = null;
    responseFlushTimer?.cancel();
    responseFlushTimer = null;
    clearStreamTarget();
    isLoading = false;
    final messages = activeChat?['messages'] as List?;
    if (messages != null && messages.isNotEmpty) {
      final last = messages.last;
      if (last['role'] == 'ai' &&
          (last['text'] == null || (last['text'] as String).trim().isEmpty)) {
        messages.removeLast();
      }
    }
    if (!_disposed) notifyListeners();
    final chat = activeChat;
    if (chat != null) await AppStorage.saveSession(chat);
  }

  Future<void> deleteSession(
    Map<String, dynamic> session, {
    required Future<void> Function(Iterable<dynamic>) cleanupImages,
  }) async {
    final sessionId = session['id'].toString();
    final messages = session['messagesLoaded'] == true
        ? (session['messages'] as List? ?? const <dynamic>[])
        : await AppStorage.loadSessionMessages(sessionId);
    if (identical(activeChat, session)) {
      flushStreamResponse();
      streamGeneration++;
      await streamSubscription?.cancel();
      streamSubscription = null;
      responseFlushTimer?.cancel();
      responseFlushTimer = null;
      clearStreamTarget();
      isLoading = false;
    }
    await cleanupImages(messages);
    removeSession(session);
    if (identical(activeChat, session)) {
      activeSession = ChatSession(_newEmptyChat());
    }
    await AppStorage.deleteSession(sessionId);
    if (!_disposed) notifyListeners();
  }

  Future<void> clearAllSessions({
    required Future<void> Function(Iterable<dynamic>) cleanupImages,
  }) async {
    streamGeneration++;
    await streamSubscription?.cancel();
    streamSubscription = null;
    responseFlushTimer?.cancel();
    responseFlushTimer = null;
    clearStreamTarget();
    isLoading = false;
    final allMessages = <dynamic>[];
    for (final session in _sessions) {
      allMessages.addAll(
        session.messagesLoaded
            ? session.messages.map((message) => message.toMap()).toList()
            : await AppStorage.loadSessionMessages(session.id),
      );
    }
    await cleanupImages(allMessages);
    _sessions.clear();
    activeSession = ChatSession(_newEmptyChat());
    await AppStorage.clearSessions();
    if (!_disposed) notifyListeners();
  }

  Future<void> sendMessage({
    required String text,
    int? editIndex,
    List<ChatAttachment> attachments = const [],
    required Future<void> Function(
      String text,
      int? editIndex,
      List<ChatAttachment> attachments,
    )
    sendResearchMessage,
    required VoidCallback clearComposer,
    required VoidCallback scrollToBottom,
    required ValueChanged<String> showMessage,
  }) async {
    final messageText = text.trim();
    final modelId = selectedModel;
    if (modelId == 'research-mode') {
      await sendResearchMessage(messageText, editIndex, attachments);
      return;
    }
    final hasPdfAttachment = attachments.any(
      (attachment) => attachment.isPdfText || attachment.isPdfPage,
    );
    if (hasPdfAttachment &&
        modelId != 'general-mode' &&
        modelId != 'curriculum-mode') {
      showMessage(
        modelId == 'offline-model'
            ? 'لا يمكن إرفاق ملفات PDF في وضع الأوفلاين.'
            : 'إرفاق PDF متاح في نماذج الأونلاين فقط.',
      );
      return;
    }
    final selectedAttachments = attachments
        .take(modelId == 'offline-model' ? 4 : 20)
        .toList(growable: false);
    final skillForThisMessage = _mentionedSkill(messageText, modelId);
    final requestText = _textWithoutSkillMention(
      messageText,
      skillForThisMessage,
    );
    final modelText = textForModel(requestText, selectedAttachments);
    final imageAttachments = selectedAttachments
        .where((attachment) => attachment.isImage)
        .toList(growable: false);
    if ((messageText.isEmpty && selectedAttachments.isEmpty) ||
        isLoading ||
        isPreparingMessage ||
        activeChat == null) {
      return;
    }
    if (modelText.trim().isEmpty && imageAttachments.isEmpty) {
      showMessage('اكتب سؤالك بعد اختصار المهارة أو أرفق صورة.');
      return;
    }

    final chat = activeChat!;
    final selectionGeneration = _sessionSelectionGeneration;
    final messages = chat['messages'] as List;
    final oldMessages = editIndex == null
        ? const <dynamic>[]
        : messages.sublist(editIndex).toList();
    final savedImagePaths = <String>[];
    final persistedImages = <Map<String, String>>[];
    final persistedPdfs = <Map<String, String>>[
      for (final attachment in selectedAttachments)
        if (attachment.isPdfText)
          {
            'name': attachment.fileName ?? 'ملف PDF',
            'text': attachment.textContent ?? '',
          },
    ];
    isPreparingMessage = true;
    notifyListeners();
    try {
      for (final attachment in imageAttachments) {
        final imagePath = await ChatImageStorage.save(attachment.bytes);
        savedImagePaths.add(imagePath);
        persistedImages.add({
          'imagePath': imagePath,
          'imageMimeType': attachment.mimeType,
          if (attachment.fileName != null) 'fileName': attachment.fileName!,
          if (attachment.pdfName != null) 'pdfName': attachment.pdfName!,
        });
      }
    } catch (error) {
      AppLog.error('chat', error, message: 'تعذر حفظ الصور المرفقة');
      isPreparingMessage = false;
      if (!_disposed) notifyListeners();
      await _cleanupImages([
        for (final imagePath in savedImagePaths)
          {
            'images': [
              {'imagePath': imagePath},
            ],
          },
      ], showMessage);
      showMessage('تعذر حفظ الصور المرفقة. حاول اختيارها مرة أخرى.');
      return;
    }
    if (_disposed ||
        !identical(activeChat, chat) ||
        selectionGeneration != _sessionSelectionGeneration) {
      isPreparingMessage = false;
      await _cleanupImages([
        for (final imagePath in savedImagePaths)
          {
            'images': [
              {'imagePath': imagePath},
            ],
          },
      ], showMessage);
      return;
    }
    if (oldMessages.isNotEmpty) await _cleanupImages(oldMessages, showMessage);
    if (_disposed ||
        !identical(activeChat, chat) ||
        selectionGeneration != _sessionSelectionGeneration) {
      isPreparingMessage = false;
      if (!_disposed) notifyListeners();
      await _cleanupImages([
        for (final imagePath in savedImagePaths)
          {
            'images': [
              {'imagePath': imagePath},
            ],
          },
      ], showMessage);
      return;
    }
    isPreparingMessage = false;
    if (editIndex != null) messages.removeRange(editIndex, messages.length);
    if (messages.isEmpty) {
      chat['title'] = messageText.isEmpty
          ? selectedAttachments.any((attachment) => attachment.isPdfText)
                ? 'سؤال بملف PDF'
                : 'سؤال بصورة'
          : messageText.length > 26
          ? '${messageText.substring(0, 26)}...'
          : messageText;
      if (!_sessions.any((session) => session.id == chat['id'].toString())) {
        addSession(chat);
      }
    }
    messages
      ..add({
        'role': 'user',
        'text': messageText,
        'modelText': modelText,
        if (persistedImages.isNotEmpty) 'images': persistedImages,
        if (persistedPdfs.isNotEmpty) 'pdfs': persistedPdfs,
      })
      ..add({'role': 'ai', 'text': '', 'modelId': modelId});
    isLoading = true;
    clearComposer();
    settings['usageCount'] =
        (settings['usageCount'] ?? 0) + (modelId == 'debate-mode' ? 0 : 1);
    notifyListeners();
    unawaited(AppStorage.saveSettings(settings));
    unawaited(AppStorage.saveSession(chat));
    unawaited(AppStorage.saveDraft(''));
    scrollToBottom();

    final aiIndex = messages.length - 1;
    final generation = ++streamGeneration;
    streamResponseDeltas.clear();
    streamResponseSnapshot = '';
    streamResponseIsDelta =
        modelId == 'general-mode' || modelId == 'curriculum-mode';
    streamResponseRemoveBranding = modelId != 'debate-mode';
    streamTargetChat = chat;
    streamTargetMessages = messages;
    streamTargetMessageIndex = aiIndex;
    streamTargetGeneration = generation;
    final history =
        ChatHistory.forModel(
              messages: messages,
              currentUserIndex: aiIndex - 1,
              modelId: modelId,
            )
            .map((dynamic message) {
              if (message is Map && message['modelText'] is String) {
                return {...message, 'text': message['modelText']};
              }
              return message;
            })
            .toList(growable: false);
    streamSubscription =
        AiService.streamResponse(
          modelId: modelId,
          geminiGeneralKey: settings['geminiGeneralKey'] ?? '',
          geminiCurriculumKey1: settings['geminiCurriculumKey1'] ?? '',
          geminiCurriculumKey2: settings['geminiCurriculumKey2'] ?? '',
          customInstruction: settings['customInstruction'] ?? '',
          answerStyle: AnswerStyleSettings.fromMap(settings),
          history: history,
          userText: modelText,
          subjectId: selectedSubject.id,
          activeSkill: skillForThisMessage,
          attachments: imageAttachments,
        ).listen(
          (partial) {
            if (_disposed ||
                generation != streamGeneration ||
                aiIndex >= messages.length) {
              return;
            }
            queueStreamUpdate(partial);
          },
          onError: (error) {
            if (_disposed ||
                generation != streamGeneration ||
                aiIndex >= messages.length) {
              return;
            }
            responseFlushTimer?.cancel();
            responseFlushTimer = null;
            final message = modelId == 'offline-model'
                ? '⚠️ تعذر تشغيل النموذج المحلي بدون إنترنت.\n'
                      '${error is TimeoutException ? error.message : error}\n'
                      'تحقق من اختيار ملف النموذج ‎.task‎ من الإعدادات وسلامته، ثم حاول مجددًا.'
                : error is StateError &&
                      error.message.toString().contains('النموذج')
                ? error.message.toString()
                : _friendlyAiError(error);
            messages[aiIndex]['text'] = streamResponseRemoveBranding
                ? AssistantText.removeGeminiBranding(message)
                : message;
            messages[aiIndex]['isError'] = true;
            isLoading = false;
            streamSubscription = null;
            clearStreamTarget();
            notifyListeners();
            unawaited(AppStorage.saveSession(chat));
          },
          onDone: () {
            if (_disposed ||
                generation != streamGeneration ||
                aiIndex >= messages.length) {
              return;
            }
            flushStreamResponse(finish: true);
            streamSubscription = null;
            unawaited(AppStorage.saveSession(chat));
          },
        );
  }

  Future<void> sendResearchMessage({
    required String text,
    int? editIndex,
    required List<ChatAttachment> attachments,
    required VoidCallback clearComposer,
    required VoidCallback scrollToBottom,
    required ValueChanged<String> showMessage,
    required Future<void> Function(String action, Map<String, dynamic> message)
    onExportRequest,
  }) async {
    if (selectedModel == 'offline-model') {
      showMessage('وضع البحوث يعمل أونلاين فقط.');
      return;
    }
    if (isLoading || isPreparingMessage || activeChat == null) return;
    final exportIntent = RegExp(
      r'(?:صدّر|تصدير|احفظ|حوّل|حول|اعمل|export|save|convert)\s*.*(?:pdf|word|وورد|doc)',
      caseSensitive: false,
    ).hasMatch(text);
    final messages = activeChat!['messages'] as List;
    if (exportIntent && messages.isNotEmpty) {
      final previous = messages.reversed.whereType<Map>().firstWhere(
        (message) =>
            message['role'] == 'ai' &&
            message['modelId'] == 'research-mode' &&
            message['researchPlanPending'] != true &&
            (message['text'] as String? ?? '').isNotEmpty,
        orElse: () => const {},
      );
      if (previous.isNotEmpty) {
        clearComposer();
        await AppStorage.saveDraft('');
        final format =
            RegExp(r'word|وورد|doc', caseSensitive: false).hasMatch(text)
            ? ResearchExportAction.exportWord
            : ResearchExportAction.exportPdf;
        await onExportRequest(format, previous.cast<String, dynamic>());
        return;
      }
    }
    final selectedAttachments = attachments.take(20).toList(growable: false);
    final prompt = textForModel(text, selectedAttachments);
    if (prompt.trim().isEmpty && selectedAttachments.isEmpty) {
      showMessage('اكتب موضوع البحث أو أرفق ملفًا.');
      return;
    }
    final chat = activeChat!;
    final messagesInChat = chat['messages'] as List;
    final savedImages = <String>[];
    final imageRecords = <Map<String, String>>[];
    isPreparingMessage = true;
    notifyListeners();
    try {
      for (final attachment in selectedAttachments.where(
        (item) => item.isImage,
      )) {
        final imagePath = await ChatImageStorage.save(attachment.bytes);
        savedImages.add(imagePath);
        imageRecords.add({
          'imagePath': imagePath,
          'imageMimeType': attachment.mimeType,
          if (attachment.fileName != null) 'fileName': attachment.fileName!,
          if (attachment.pdfName != null) 'pdfName': attachment.pdfName!,
        });
      }
    } catch (error) {
      isPreparingMessage = false;
      if (!_disposed) notifyListeners();
      await _cleanupImages([
        for (final imagePath in savedImages)
          {
            'images': [
              {'imagePath': imagePath},
            ],
          },
      ], showMessage);
      showMessage('تعذر حفظ مرفقات البحث: $error');
      return;
    }
    if (_disposed || !identical(activeChat, chat)) {
      isPreparingMessage = false;
      await _cleanupImages([
        for (final imagePath in savedImages)
          {
            'images': [
              {'imagePath': imagePath},
            ],
          },
      ], showMessage);
      return;
    }
    if (editIndex != null && editIndex < messagesInChat.length) {
      await _cleanupImages(messagesInChat.sublist(editIndex), showMessage);
      if (_disposed || !identical(activeChat, chat)) {
        isPreparingMessage = false;
        await _cleanupImages([
          for (final imagePath in savedImages)
            {
              'images': [
                {'imagePath': imagePath},
              ],
            },
        ], showMessage);
        return;
      }
      messagesInChat.removeRange(editIndex, messagesInChat.length);
    }
    final userMessage = <String, dynamic>{
      'role': 'user',
      'text': text,
      'modelText': prompt,
      if (imageRecords.isNotEmpty) 'images': imageRecords,
      if (selectedAttachments.any((item) => item.isPdfText))
        'pdfs': [
          for (final attachment in selectedAttachments)
            if (attachment.isPdfText)
              {
                'name': attachment.fileName ?? 'ملف PDF',
                'text': attachment.textContent ?? '',
              },
        ],
    };
    final researchDepthUsed = ResearchService.effectiveDepth(
      researchPath,
      researchDepth,
    );
    final aiMessage = <String, dynamic>{
      'role': 'ai',
      'text': '',
      'modelId': 'research-mode',
      'researchPath': researchPath.name,
      'researchDepth': researchDepthUsed.name,
      'researchPrompt': prompt,
      'researchRunId':
          '${chat['id']}-${DateTime.now().microsecondsSinceEpoch}',
      'researchStatus': researchPath == ResearchPath.academic
          ? '🔎 المحرك الأول — البحث والتوثيق: انطلاق خط الإنتاج تلقائياً...'
          : researchDepthUsed == ResearchDepth.low
          ? 'جاري البحث وصياغة الرد...'
          : 'جاري جمع المصادر وإعداد الخطة...',
      'researchStartedAt': DateTime.now().millisecondsSinceEpoch,
      'researchIsRunning': true,
      'researchTrace': const <Map<String, dynamic>>[],
      'researchChapters': const <Map<String, dynamic>>[],
    };
    if (messagesInChat.isEmpty) {
      chat['title'] = text.isEmpty
          ? 'بحث بملف مرفق'
          : text.length > 26
          ? '${text.substring(0, 26)}...'
          : text;
      if (!_sessions.any((session) => session.id == chat['id'].toString())) {
        addSession(chat);
      }
    }
    messagesInChat
      ..add(userMessage)
      ..add(aiMessage);
    clearComposer();
    isPreparingMessage = false;
    isLoading = true;
    final generation = ++_researchGeneration;
    final cancellation = ResearchCancellation();
    _researchCancellation = cancellation;
    notifyListeners();
    await AppStorage.saveDraft('');
    if (_disposed) return;
    // The run is owned by the app-level background service, not by this chat
    // screen: leaving the chat or backgrounding the app never pauses it.
    await _beginBackgroundResearch(chat, aiMessage);
    unawaited(AppStorage.saveSession(chat));
    scrollToBottom();

    final keys = ResearchKeys.fromSettings(settings);
    try {
      await _saveResearchRun(chat, aiMessage, 'running');
      if (researchPath == ResearchPath.academic) {
        await _runAcademicThreeEnginePipeline(
          chat: chat,
          message: aiMessage,
          prompt: prompt,
          keys: keys,
          attachments: selectedAttachments,
          cancellation: cancellation,
          generation: generation,
        );
        if (!_isCurrentResearch(chat, aiMessage, generation)) return;
        isLoading = false;
        notifyListeners();
        await AppStorage.saveSession(chat);
        scrollToBottom();
        return;
      }
      final needsApproval = ResearchService.requiresPlanApproval(
        researchPath,
        researchDepth,
      );
      final result = needsApproval
          ? await _researchService.prepare(
              prompt: prompt,
              path: researchPath,
              depth: researchDepthUsed,
              keys: keys,
              attachments: selectedAttachments,
              cancellation: cancellation,
              onProgress: (stage) =>
                  _setResearchStage(aiMessage, stage, generation),
              onTrace: (event) => _recordTrace(aiMessage, event, generation),
            )
          : await _researchService.answer(
              prompt: prompt,
              path: researchPath,
              depth: researchDepthUsed,
              keys: keys,
              attachments: selectedAttachments,
              cancellation: cancellation,
              onProgress: (stage) =>
                  _setResearchStage(aiMessage, stage, generation),
              onTrace: (event) => _recordTrace(aiMessage, event, generation),
            );
      if (!_isCurrentResearch(chat, aiMessage, generation)) return;
      aiMessage.addAll(result.toMetadata());
      aiMessage['researchStatus'] = null;
      if (needsApproval) {
        final planText = result.package?.plan.toMarkdown(
              includeFocus: researchPath == ResearchPath.academic,
            ) ??
            result.text;
        aiMessage
          ..['text'] = planText
          ..['researchPlan'] = planText
          ..['researchPlanPending'] = true
          ..['researchPhase'] = 'awaiting_approval';
      } else {
        aiMessage
          ..['text'] = result.text
          ..['researchPlanPending'] = false
          ..['researchPhase'] = 'completed';
      }
      aiMessage['researchFinishedAt'] = DateTime.now().millisecondsSinceEpoch;
      await _saveResearchRun(
        chat,
        aiMessage,
        needsApproval ? 'awaiting_approval' : 'completed',
      );
      isLoading = false;
      notifyListeners();
      await AppStorage.saveSession(chat);
      scrollToBottom();
    } catch (error) {
      if (!_isCurrentResearch(chat, aiMessage, generation)) return;
      final stopped = error is ResearchCancelledException;
      aiMessage
        ..['isError'] = !stopped
        ..['text'] = stopped
            ? 'تم إيقاف البحث بأمان.'
            : 'تعذر إكمال وضع البحوث: $error'
        ..['researchStatus'] = null
        ..['researchPhase'] = stopped ? 'stopped' : 'failed'
        ..['researchFinishedAt'] = DateTime.now().millisecondsSinceEpoch;
      try {
        await _saveResearchRun(chat, aiMessage, 'failed');
      } catch (storageError) {
        AppLog.error('research', storageError, message: 'تعذر حفظ حالة مشروع البحث');
      }
      isLoading = false;
      notifyListeners();
      await AppStorage.saveSession(chat);
    } finally {
      await _endBackgroundResearch(aiMessage);
    }
  }

  bool _isCurrentResearch(
    Map<String, dynamic> chat,
    Map<String, dynamic> message,
    int generation,
  ) =>
      !_disposed &&
      generation == _researchGeneration &&
      (chat['messages'] as List).contains(message);

  Future<void> _saveResearchRun(
    Map<String, dynamic> chat,
    Map<String, dynamic> message,
    String status,
  ) async {
    final rawSources = message['researchSources'];
    final sources = rawSources is List
        ? rawSources
              .whereType<Map>()
              .map((source) => Map<String, dynamic>.from(source))
              .toList(growable: false)
        : const <Map<String, dynamic>>[];
    final rawPackage = message['researchPackage'];
    final package = rawPackage is Map
        ? Map<String, dynamic>.from(rawPackage)
        : const <String, dynamic>{};
    final rawCards = package['cards'];
    final cards = rawCards is List
        ? rawCards
              .whereType<Map>()
              .map((card) => Map<String, dynamic>.from(card))
              .toList(growable: false)
        : const <Map<String, dynamic>>[];
    await AppStorage.saveResearchRun(
      id: message['researchRunId'] as String,
      sessionId: chat['id'].toString(),
      prompt: message['researchPrompt'] as String? ?? '',
      path: message['researchPath'] as String? ?? researchPath.name,
      depth: message['researchDepth'] as String? ?? researchDepth.name,
      status: status,
      sources: sources,
      evidence: message['researchEvidence'] as String? ?? '',
      packageJson: package.isEmpty ? '' : jsonEncode(package),
      evidenceCards: cards,
    );
  }

  /// Registers the run with the app-level background service, which holds the
  /// partial wake lock and the persistent progress notification until
  /// [_endBackgroundResearch] runs.
  Future<void> _beginBackgroundResearch(
    Map<String, dynamic> chat,
    Map<String, dynamic> message,
  ) async {
    final runId = message['researchRunId']?.toString() ?? '';
    final chatId = chat['id']?.toString() ?? '';
    if (runId.isEmpty || chatId.isEmpty) return;
    await ResearchBackgroundService.instance.beginRun(
      runId: runId,
      chatId: chatId,
      title: _researchTitle(message, chat['title']?.toString() ?? 'بحث ذاكري'),
      stage: message['researchStatus']?.toString() ?? '',
    );
  }

  Future<void> _endBackgroundResearch([Map<String, dynamic>? message]) async {
    if (message != null) _markResearchRunning(message, false);
    await ResearchBackgroundService.instance.endRun();
  }

  /// `researchIsRunning` is the only live-run signal the UI trusts; the
  /// `researchStatus` string is a display label and may be stale.
  void _markResearchRunning(Map<String, dynamic> message, bool running) {
    message['researchIsRunning'] = running;
  }

  /// Best-effort persistence: a failed write must never abort a repair or a
  /// chapter retry that already reached a consistent in-memory state.
  Future<void> _persistChat(Map<String, dynamic> chat) async {
    try {
      await AppStorage.saveSession(chat);
    } on Object catch (error) {
      AppLog.error('session', error, message: 'تعذر حفظ المحادثة');
    }
  }

  void _setResearchStage(
    Map<String, dynamic> message,
    String stage,
    int generation, {
    int? station,
    int chapter = 0,
    Map<String, dynamic>? chat,
  }) {
    // A run keeps writing to the chat that started it, even when the user has
    // already moved to another conversation.
    final owner = chat ?? activeChat;
    final ownerMessages = owner?['messages'] as List?;
    if (_disposed ||
        generation != _researchGeneration ||
        ownerMessages == null ||
        !ownerMessages.contains(message)) {
      return;
    }
    final rawLog = message['researchLog'];
    final log = rawLog is List ? List<String>.from(rawLog) : <String>[];
    final isRetryNotice = stage.contains('تذبذب في الشبكة') ||
        stage.toLowerCase().contains('retrying');
    if (!isRetryNotice) {
      log.removeWhere(
        (entry) =>
            entry.contains('تذبذب في الشبكة') ||
            entry.toLowerCase().contains('retrying'),
      );
    }
    if (log.isEmpty || log.last != stage) log.add(stage);
    if (log.length > 40) log.removeRange(0, log.length - 40);
    message['researchLog'] = log;
    message['researchStatus'] = stage;
    final background = ResearchBackgroundService.instance;
    if (background.isRunning) {
      unawaited(background.updateStage(stage));
    }
    _appendTrace(
      message,
      ResearchTraceEvent(
        atMs: _elapsedMs(message),
        station: station ?? researchStationForStatus(stage),
        chapter: chapter,
        text: stage,
      ),
    );
    notifyListeners();
    _scheduleResearchPersist(chat: owner);
  }

  /// Station/chapter aware variant used by the live mission card.
  void _recordTrace(
    Map<String, dynamic> message,
    ResearchTraceEvent event,
    int generation, {
    Map<String, dynamic>? chat,
  }) {
    final owner = chat ?? activeChat;
    final ownerMessages = owner?['messages'] as List?;
    if (_disposed ||
        generation != _researchGeneration ||
        ownerMessages == null ||
        !ownerMessages.contains(message)) {
      return;
    }
    _appendTrace(
      message,
      ResearchTraceEvent(
        atMs: _elapsedMs(message),
        station: event.station,
        chapter: event.chapter,
        text: event.text,
      ),
    );
    notifyListeners();
    _scheduleResearchPersist(chat: owner);
  }

  void _appendTrace(Map<String, dynamic> message, ResearchTraceEvent event) {
    final raw = message['researchTrace'];
    final trace = raw is List ? List<Map<String, dynamic>>.from(
      raw.whereType<Map>().map((entry) => Map<String, dynamic>.from(entry)),
    ) : <Map<String, dynamic>>[];
    final previous = trace.isEmpty ? null : trace.last;
    if (previous != null &&
        previous['x'] == event.text &&
        previous['s'] == event.station &&
        previous['c'] == event.chapter) {
      return;
    }
    trace.add(event.toJson());
    if (trace.length > 400) trace.removeRange(0, trace.length - 400);
    message['researchTrace'] = trace;
  }

  int _elapsedMs(Map<String, dynamic> message) {
    final started = message['researchStartedAt'];
    if (started is! num) return 0;
    final finish = message['researchFinishedAt'];
    final end = finish is num ? finish.toInt() : DateTime.now().millisecondsSinceEpoch;
    final delta = end - started.toInt();
    return delta < 0 ? 0 : delta;
  }

  /// Debounced persistence: the mission card keeps its timer, per-station trace
  /// and chapter states on disk even if the app is closed mid-run.
  void _scheduleResearchPersist({Map<String, dynamic>? chat}) {
    if (_disposed) return;
    _researchPersistTimer?.cancel();
    _researchPersistTimer = Timer(const Duration(milliseconds: 700), () {
      final target = chat ?? activeChat;
      if (_disposed || target == null) return;
      unawaited(
        _persistChat(target),
      );
    });
  }

  Future<ResearchPackage?> _packageForMessage(
    Map<String, dynamic> message,
  ) async {
    final raw = message['researchPackage'];
    if (raw is Map) {
      try {
        return ResearchPackage.fromJson(Map<String, dynamic>.from(raw));
      } on Object catch (error) {
        AppLog.error('research', error, message: 'تعذر قراءة حزمة الأدلة من الرسالة');
      }
    }
    final runId = message['researchRunId'];
    if (runId is String && runId.isNotEmpty) {
      try {
        final stored = await AppStorage.loadResearchRun(runId);
        final package = stored?['package'];
        if (package is Map) {
          return ResearchPackage.fromJson(
            Map<String, dynamic>.from(package),
          );
        }
      } on Object catch (error) {
        AppLog.error('research', error, message: 'تعذر استعادة مشروع البحث من قاعدة البيانات');
      }
    }
    return null;
  }

  void cancelResearch(Map<String, dynamic> chat) {
    _researchCancellation?.cancel();
    // Manual stop: the wake lock is released and the persistent notification is
    // dismissed right away.
    unawaited(ResearchBackgroundService.instance.endRun());
    _researchGeneration++;
    isLoading = false;
    final messages = chat['messages'] as List? ?? const [];
    final last = messages.isNotEmpty ? messages.last : null;
    if (last is Map && last['modelId'] == 'research-mode') {
      last['researchStatus'] = null;
      last['researchIsRunning'] = false;
      last['researchFinishedAt'] =
          DateTime.now().millisecondsSinceEpoch;
      final response = last['text'] as String? ?? '';
      if (response.isEmpty) last['text'] = 'تم إيقاف البحث.';
      unawaited(AppStorage.saveSession(chat));
    }
    if (!_disposed) notifyListeners();
  }

  /// Stops the running research without discarding finished chapters: the
  /// writer loop checks the cancellation token between stations and sections,
  /// then the card is persisted with everything completed so far.
  Future<void> stopResearch(Map<String, dynamic> message) async {
    _researchCancellation?.cancel();
    await ResearchBackgroundService.instance.requestStop();
    await _endBackgroundResearch();
    message
      ..['researchStopRequested'] = true
      ..['researchIsRunning'] = false
      ..['researchStatus'] = '⏹️ جاري إيقاف البحث بأمان...';
    if (!_disposed) notifyListeners();
    final chat = activeChat;
    if (chat != null) await AppStorage.saveSession(chat);
  }

  void invalidateResearch() {
    _researchGeneration++;
  }

  Future<void> updateResearchPlan(Map<String, dynamic> message) async {
    message['researchPlan'] = message['text'];
    final chat = activeChat;
    if (chat != null) await AppStorage.saveSession(chat);
    if (!_disposed) notifyListeners();
  }

  Future<void> executeResearchPlan(
    Map<String, dynamic> message, {
    required ValueChanged<String> showMessage,
  }) async {
    if (isLoading || activeChat == null) return;
    final chat = activeChat!;
    final messages = chat['messages'] as List;
    final messageIndex = messages.indexOf(message);
    final userMessage = messageIndex > 0 && messages[messageIndex - 1] is Map
        ? messages[messageIndex - 1] as Map
        : const <String, dynamic>{};
    final prompt = (message['researchPrompt'] as String? ??
            userMessage['modelText'] as String? ??
            userMessage['text'] as String? ??
            '')
        .trim();
    final plan =
        message['researchPlan'] as String? ?? message['text'] as String? ?? '';
    if (prompt.isEmpty || plan.trim().isEmpty) {
      showMessage('تعذر تنفيذ البحث لأن الموضوع أو الخطة غير متوفر.');
      return;
    }
    final path = message['researchPath'] == ResearchPath.academic.name
        ? ResearchPath.academic
        : ResearchPath.school;
    final depth = switch (message['researchDepth']) {
      'high' => ResearchDepth.high,
      'medium' => ResearchDepth.medium,
      _ => ResearchDepth.medium,
    };
    final rawSources = message['researchSources'];
    final sources = rawSources is List
        ? rawSources.whereType<Map>().map(ResearchSource.fromJson).toList()
        : <ResearchSource>[];
    final package = await _packageForMessage(message);
    final generation = ++_researchGeneration;
    final cancellation = ResearchCancellation();
    _researchCancellation = cancellation;
    await _beginBackgroundResearch(chat, message);
    isLoading = true;
    message
      ..['researchPrompt'] = prompt
      ..['researchPlan'] = plan
      ..['researchPlanPending'] = false
      ..['researchPhase'] = 'writing'
      ..['researchStartedAt'] = DateTime.now().millisecondsSinceEpoch
      ..['researchIsRunning'] = true
      ..remove('researchFinishedAt')
      ..remove('researchStopRequested')
      ..['researchTrace'] = const <Map<String, dynamic>>[]
      // The chapter cards are kept: the service seeds finished sections from
      // the engine checkpoint, so the progress counter must not fall back to
      // zero when a partial run is retried.
      ..['researchChapters'] ??= const <Map<String, dynamic>>[];
    _setResearchStage(message, '🚀 بدء تنفيذ الخطة المعتمدة...', generation);
    notifyListeners();
    try {
      message['researchRunId'] ??=
          '${chat['id']}-${DateTime.now().microsecondsSinceEpoch}';
      await _saveResearchRun(chat, message, 'running');
      final result = await _researchService.executePlan(
        prompt: prompt,
        plan: plan,
        path: path,
        depth: depth,
        keys: ResearchKeys.fromSettings(settings),
        sources: sources,
        evidence: message['researchEvidence'] as String?,
        evidenceCards: package?.cards ?? const [],
        package: package,
        cancellation: cancellation,
        runId: message['researchRunId']?.toString(),
        onProgress: (stage) => _setResearchStage(message, stage, generation),
        onTrace: (event) => _recordTrace(message, event, generation),
        onChaptersUpdate: (chapters) {
          if (!_isCurrentResearch(chat, message, generation)) return;
          message['researchChapters'] = chapters;
          message['researchUpdatedAt'] = DateTime.now().millisecondsSinceEpoch;
          notifyListeners();
          _scheduleResearchPersist();
        },
      );
      if (!_isCurrentResearch(chat, message, generation)) return;
      final recovery = result.recovery;
      final hasMissingChapters = recovery?.hasMissingChapters ?? false;
      final isAcademicHigh =
          path == ResearchPath.academic && depth == ResearchDepth.high;
      message.addAll(result.toMetadata());
      message['researchFullMarkdown'] = result.text;
      message['researchRecovery'] = recovery?.toJson();
      if (hasMissingChapters) {
        message['researchDirectPdf'] = false;
        message['text'] = result.text;
      }

      if (isAcademicHigh && !hasMissingChapters) {
        await _finalizeAcademicHighExport(
          chat: chat,
          message: message,
          prompt: prompt,
          result: result,
          generation: generation,
        );
        if (!_isCurrentResearch(chat, message, generation)) return;
      } else {
        if (isAcademicHigh) {
          message
            ..['researchStatus'] = null
            ..['researchPlanPending'] = false
            ..['researchPhase'] = 'partial';
        } else {
          message
            ..['researchDirectPdf'] = false
            ..['text'] = result.text
            ..['researchStatus'] = null
            ..['researchPlanPending'] = false
            ..['researchPhase'] = hasMissingChapters ? 'partial' : 'completed';
        }
      }
      message['researchFinishedAt'] = DateTime.now().millisecondsSinceEpoch;
      await _saveResearchRun(chat, message, 'completed');
      isLoading = false;
      notifyListeners();
      await AppStorage.saveSession(chat);
    } catch (error) {
      if (!_isCurrentResearch(chat, message, generation)) return;
      final safeError = ResearchService.sanitizeErrorMessage(error);
      message
        ..['researchStatus'] = null
        ..['researchPlanPending'] = true
        ..['researchPhase'] = 'awaiting_approval';
      try {
        await _saveResearchRun(chat, message, 'failed');
      } catch (storageError) {
        AppLog.error('research', storageError, message: 'تعذر حفظ حالة مشروع البحث');
      }
      isLoading = false;
      notifyListeners();
      await AppStorage.saveSession(chat);
      showMessage('تعذر تنفيذ خطة البحث: $safeError');
    } finally {
      await _endBackgroundResearch(message);
    }
  }

  /// The academic deep path is one automatic production line. Engine 1
  /// (literature & evidence) locks the plan, the numbered references and the
  /// model contract; Gate 1 hands over to Engine 2 (synthesis & modeling) which
  /// writes the eleven chapters plus the reproducible code section; Gate 2 then
  /// releases Engine 3 (verification & publishing) which audits, numbers and
  /// exports the PDF. No approval button appears anywhere in the chain.
  Future<void> _runAcademicThreeEnginePipeline({
    required Map<String, dynamic> chat,
    required Map<String, dynamic> message,
    required String prompt,
    required ResearchKeys keys,
    required List<ChatAttachment> attachments,
    required ResearchCancellation cancellation,
    required int generation,
  }) async {
    void stage(
      String text, {
      required int station,
      int chapter = 0,
    }) => _setResearchStage(
      message,
      text,
      generation,
      station: station,
      chapter: chapter,
      chat: chat,
    );

    void progress(String text) =>
        _setResearchStage(message, text, generation, chat: chat);

    void trace(ResearchTraceEvent event) =>
        _recordTrace(message, event, generation, chat: chat);

    // ---- Engine 1 — Literature & Evidence ----
    message['researchRunId'] ??=
        '${chat['id']}-${DateTime.now().microsecondsSinceEpoch}';
    final runId = message['researchRunId'].toString();
    stage(
      '🔎 المحرك الأول — البحث والتوثيق: استعلامات إنجليزية قصيرة على '
      'OpenAlex وCrossRef وSemantic Scholar وarXiv مع تنقية خارج التخصص',
      station: ResearchStation.discovery,
    );
    final prepared = await _researchService.prepare(
      prompt: prompt,
      path: ResearchPath.academic,
      depth: ResearchDepth.high,
      keys: keys,
      attachments: attachments,
      cancellation: cancellation,
      runId: runId,
      onProgress: progress,
      onTrace: trace,
    );
    if (!_isCurrentResearch(chat, message, generation)) return;
    cancellation.throwIfCancelled();
    message.addAll(prepared.toMetadata());
    final plan =
        prepared.package?.plan.toMarkdown(includeFocus: true) ?? prepared.text;
    final package = prepared.package;
    final sources = prepared.sources;
    message
      ..['researchPlan'] = plan
      ..['researchPhase'] = 'writing'
      ..['researchPlanPending'] = false;
    await _saveResearchRun(chat, message, 'running');
    if (!_isCurrentResearch(chat, message, generation)) return;

    // ---- Gate 1 — automatic hand-off, no user approval ----
    stage(
      '✅ بوابة التسليم 1: عقد مقفول و${sources.length} مرجعاً معتمداً — '
      'الانتقال التلقائي إلى المحرك الثاني: التأسيس وعقد الرموز',
      station: ResearchStation.contract,
    );

    // ---- Engine 2 — Foundations & Notation (contract + Sections 1–2) ----
    final chapterCount = package?.plan.chapters.length ?? 11;
    stage(
      '📐 المحرك الثاني — التأسيس وعقد الرموز: كتابة $chapterCount فصلاً على '
      'العقد المقفول، ثم مراجعة نقدية لبرهان قابلية التحديد في القسم 2',
      station: ResearchStation.writing,
    );
    final result = await _researchService.executePlan(
      prompt: prompt,
      plan: plan,
      path: ResearchPath.academic,
      depth: ResearchDepth.high,
      keys: keys,
      sources: sources,
      evidence: prepared.evidence,
      evidenceCards: package?.cards ?? const [],
      package: package,
      cancellation: cancellation,
      onProgress: progress,
      onTrace: trace,
      onChaptersUpdate: (chapters) {
        if (!_isCurrentResearch(chat, message, generation)) return;
        message['researchChapters'] = chapters;
        message['researchUpdatedAt'] = DateTime.now().millisecondsSinceEpoch;
        notifyListeners();
        _scheduleResearchPersist(chat: chat);
      },
    );
    if (!_isCurrentResearch(chat, message, generation)) return;
    final recovery = result.recovery;
    final hasMissingChapters = recovery?.hasMissingChapters ?? false;
    message.addAll(result.toMetadata());
    message['researchFullMarkdown'] = result.text;
    message['researchRecovery'] = recovery?.toJson();
    if (hasMissingChapters) {
      message
        ..['researchDirectPdf'] = false
        ..['text'] = result.text
        ..['researchStatus'] = null
        ..['researchPlanPending'] = false
        ..['researchPhase'] = 'partial'
        ..['researchFinishedAt'] = DateTime.now().millisecondsSinceEpoch;
      await _saveResearchRun(chat, message, 'partial');
      return;
    }
    stage(
      '✅ بوابة التسليم 2: لا مخالفات رياضية أو متغيرات مفتوحة — '
      'المصلح الجراحي عدّل الأسطر المتأثرة فقط',
      station: ResearchStation.writing,
    );

    // ---- Engine 5 — Verification & Publishing ----
    stage(
      '🔍 المحرك الخامس — التدقيق والإخراج: مطابقة الاستشهادات [X] مع القائمة '
      'المعتمدة وترقيم الفصول وتوليد الـ PDF',
      station: ResearchStation.audit,
    );
    await _finalizeAcademicHighExport(
      chat: chat,
      message: message,
      prompt: prompt,
      result: result,
      generation: generation,
    );
    if (!_isCurrentResearch(chat, message, generation)) return;
    message['researchFinishedAt'] = DateTime.now().millisecondsSinceEpoch;
    await _saveResearchRun(chat, message, 'completed');
    // Engine 5 saved the final report: the ephemeral workspace self-destructs.
    await _researchService.discardWorkspace(runId);
  }

  Future<void> _finalizeAcademicHighExport({
    required Map<String, dynamic> chat,
    required Map<String, dynamic> message,
    required String prompt,
    required ResearchResult result,
    required int generation,
  }) async {
    _setResearchStage(
      message,
      'توليد وتنسيق وثيقة الـ PDF الأكاديمية...',
      generation,
      station: ResearchStation.delivery,
      chat: chat,
    );
    notifyListeners();
    final exportTitle = ResearchExportService.resolveReportTitle(
      _researchTitle(message, prompt),
      result.text,
    );
    final exportMarkdown = _researchExportMarkdown(
      result.text,
      message['researchSources'],
    );
    final pageCount = ResearchExportService.estimatePageCount(result.text);
    final abstractText = ResearchExportService.extractExecutiveAbstract(
      result.text,
      maxWords: 200,
    );
    // A report that failed the integrity gates is never auto-exported: the
    // author must acknowledge the reasons before the PDF is generated.
    final failedIntegrity =
        (message['researchIntegrityFailures'] as List?)?.isNotEmpty == true;
    if (!failedIntegrity) {
      try {
        final pdfFile = await ResearchExportService.exportPdf(
          title: exportTitle,
          markdown: exportMarkdown,
          landscapeSlides: false,
          style: ResearchPdfStyle.fromSettings(settings),
        );
        if (!_isCurrentResearch(chat, message, generation)) return;
        message['researchExport'] = {
          'path': pdfFile.path,
          'name': pdfFile.uri.pathSegments.last,
          'format': 'pdf',
          'pageCount': pageCount,
        };
      } catch (pdfError) {
        AppLog.error('export', pdfError, message: 'تعذر توليد ملف PDF تلقائيًا');
      }
    } else {
      _setResearchStage(
        message,
        '⚠️ البحث لم يجتز تدقيق النزاهة؛ التصدير يتطلب تأكيدك للأسباب.',
        generation,
        chat: chat,
      );
    }
    message
      ..['researchDirectPdf'] = !failedIntegrity
      ..['researchDocumentTitle'] = exportTitle
      ..['researchPageCount'] = pageCount
      ..['researchAbstract'] = abstractText
      ..['text'] = abstractText.isNotEmpty ? abstractText : exportTitle
      ..['researchStatus'] = null
      ..['researchPlanPending'] = false
      ..['researchRecovery'] = null
      ..['researchPhase'] = 'completed'
      ..['researchFinishedAt'] = DateTime.now().millisecondsSinceEpoch;
  }

  /// Recovery state of a partially written run.
  ///
  /// The persisted `researchRecovery` map wins. When it is missing (messages
  /// saved by an older build, a run interrupted before assembly, a restored
  /// session) the same shape is rebuilt from the engine checkpoint, so a retry
  /// continues from the finished chapters instead of restarting at Chapter 1.
  Future<ResearchRecoveryState> researchRecoveryFor(
    Map<String, dynamic> message,
  ) async {
    final raw = message['researchRecovery'];
    if (raw is Map) {
      final parsed = ResearchRecoveryState.fromJson(
        Map<String, dynamic>.from(raw),
      );
      if (parsed.hasMissingChapters) return parsed;
    }
    final runId = message['researchRunId']?.toString().trim() ?? '';
    final checkpoint = runId.isEmpty
        ? null
        : await const EngineCheckpointStore().load(runId);
    final sections = checkpoint?.sections ?? const <int, String>{};
    final completed = <int, String>{
      for (final entry in sections.entries)
        if (entry.value.trim().isNotEmpty) entry.key + 1: entry.value,
    };
    if (completed.isEmpty) return const ResearchRecoveryState();
    final chapterCount = _plannedChapterCount(message, completed.keys);
    final missing = [
      for (var chapter = 1; chapter <= chapterCount; chapter++)
        if (!completed.containsKey(chapter)) chapter,
    ];
    if (missing.isEmpty) return const ResearchRecoveryState();
    final rawSources = message['researchSources'];
    return ResearchRecoveryState(
      missingChapters: missing,
      completedChapters: completed,
      lockedPlan: (checkpoint?.plan.trim().isNotEmpty ?? false)
          ? checkpoint!.plan
          : message['researchPlan'] as String? ?? '',
      lockedSources: rawSources is List
          ? [
              for (final source in rawSources)
                if (source is Map) ResearchSource.fromJson(source),
            ]
          : const [],
    );
  }

  /// Chapter count of the locked plan: the highest completed chapter never
  /// exceeds it, and the persisted chapter cards know every planned section.
  int _plannedChapterCount(Map<String, dynamic> message, Iterable<int> done) {
    var total = 0;
    for (final chapter in done) {
      if (chapter > total) total = chapter;
    }
    final rawChapters = message['researchChapters'];
    if (rawChapters is List && rawChapters.length > total) {
      total = rawChapters.length;
    }
    return total;
  }

  /// A run whose persisted chapter cards still hold a queued or failed section.
  bool _hasUnfinishedChapters(Map<String, dynamic> message) {
    final rawChapters = message['researchChapters'];
    if (rawChapters is! List) return message['researchPhase'] == 'partial';
    for (final chapter in rawChapters) {
      if (chapter is! Map) continue;
      final status = chapter['status']?.toString() ?? '';
      if (status != 'done' && status.isNotEmpty) return true;
    }
    return message['researchPhase'] == 'partial';
  }

  /// Repairs every persisted research message that a crash, a force stop or a
  /// process kill left marked as running. It is idempotent, it never touches
  /// the run this controller is driving, and it persists each touched session
  /// exactly once.
  Future<void> normaliseInterruptedRuns() async {
    if (_disposed) return;
    final seen = <String>{};
    final chats = <Map<String, dynamic>>[];
    for (final session in _sessions) {
      if (seen.add(session.id)) chats.add(session.data);
    }
    final current = activeChat;
    if (current != null && seen.add(current['id'].toString())) chats.add(current);
    var normalised = false;
    for (final chat in chats) {
      final messages = chat['messages'];
      if (messages is! List) continue;
      var touched = false;
      for (final raw in messages) {
        if (raw is! Map) continue;
        final message = raw is Map<String, dynamic>
            ? raw
            : Map<String, dynamic>.from(raw);
        if (message['modelId'] != 'research-mode') continue;
        if (message['researchIsRunning'] != true) continue;
        if (_isLiveResearch(message)) continue;
        message['researchIsRunning'] = false;
        message['researchStatus'] = null;
        if (message['researchPhase'] == 'writing') {
          message['researchPhase'] = 'interrupted';
        }
        message['researchFinishedAt'] ??=
            DateTime.now().millisecondsSinceEpoch;
        final missing = _unfinishedChapterNumbers(message);
        final rawRecovery = message['researchRecovery'];
        final recovery = rawRecovery is Map
            ? Map<String, dynamic>.from(rawRecovery)
            : <String, dynamic>{};
        recovery['missingChapters'] = missing;
        message['researchRecovery'] = recovery;
        touched = true;
      }
      if (!touched) continue;
      normalised = true;
      await _persistChat(chat);
    }
    if (normalised && !_disposed) notifyListeners();
  }

  /// A run this process is actually driving: the background service holds it,
  /// or the controller is inside a generation loop for that message.
  bool _isLiveResearch(Map<String, dynamic> message) {
    if (isLoading) return true;
    final run = ResearchBackgroundService.instance.activeRun;
    if (run == null) return false;
    return message['researchRunId'] == null ||
        run.runId == message['researchRunId']?.toString();
  }

  /// Chapter numbers (1-based) whose card is neither `done` nor `review`.
  List<int> _unfinishedChapterNumbers(Map<String, dynamic> message) {
    final rawChapters = message['researchChapters'];
    if (rawChapters is! List) return const [];
    return [
      for (final chapter in rawChapters.whereType<Map>())
        if (chapter['status'] != 'done' &&
            chapter['status'] != 'review' &&
            chapter['index'] is num)
          (chapter['index'] as num).toInt() + 1,
    ];
  }

  /// True resume for a partially written Academic HIGH run: regenerates only
  /// the missing chapters from the locked plan/sources, keeps every completed
  /// chapter verbatim, rebuilds the integrity report and re-exports the PDF.
  /// It never resends the research question or rebuilds the plan.
  Future<void> resumeMissingChapters(
    Map<String, dynamic> message, {
    required ValueChanged<String> showMessage,
  }) async {
    if (isLoading || activeChat == null) return;
    final recovery = await researchRecoveryFor(message);
    if (!recovery.hasMissingChapters) {
      if (_hasUnfinishedChapters(message)) {
        // Nothing recoverable in the message or the checkpoint: re-run the
        // locked plan. Finished chapters are still seeded from the engine
        // checkpoint, so the run never starts again from Chapter 1.
        await executeResearchPlan(message, showMessage: showMessage);
        return;
      }
      showMessage('كل الفصول مكتملة بالفعل.');
      return;
    }
    final prompt = (message['researchPrompt'] as String? ?? '').trim();
    final plan = recovery.lockedPlan.trim().isNotEmpty
        ? recovery.lockedPlan
        : message['researchPlan'] as String? ?? message['text'] as String? ?? '';
    if (prompt.isEmpty || plan.trim().isEmpty) {
      showMessage('تعذر استكمال الفصول الناقصة لأن الخطة المحفوظة غير متوفرة.');
      return;
    }
    final chat = activeChat!;
    final path = message['researchPath'] == ResearchPath.academic.name
        ? ResearchPath.academic
        : ResearchPath.school;
    final depth = switch (message['researchDepth']) {
      'high' => ResearchDepth.high,
      'medium' => ResearchDepth.medium,
      _ => ResearchDepth.medium,
    };
    final lockedSources = recovery.lockedSources.isNotEmpty
        ? recovery.lockedSources
        : [
            for (final raw in (message['researchSources'] as List?) ?? const [])
              if (raw is Map) ResearchSource.fromJson(raw),
          ];
    final package = await _packageForMessage(message);
    final generation = ++_researchGeneration;
    final cancellation = ResearchCancellation();
    _researchCancellation = cancellation;
    await _beginBackgroundResearch(chat, message);
    isLoading = true;
    message
      ..['researchPhase'] = 'writing'
      ..['researchIsRunning'] = true
      ..['researchStartedAt'] ??= DateTime.now().millisecondsSinceEpoch
      ..remove('researchFinishedAt')
      ..remove('researchStopRequested')
      ..['researchTrace'] ??= const <Map<String, dynamic>>[];
    _setResearchStage(
      message,
      '♻️ استكمال الفصول الناقصة (${recovery.missingChapters.join('، ')}) دون إعادة توليد المكتملة...',
      generation,
    );
    notifyListeners();
    try {
      final result = await _researchService.resumeMissingChapters(
        prompt: prompt,
        plan: plan,
        path: path,
        depth: depth,
        keys: ResearchKeys.fromSettings(settings),
        lockedSources: lockedSources,
        completedChapters: recovery.completedChapters,
        missingChapters: recovery.missingChapters,
        evidence: message['researchEvidence'] as String?,
        evidenceCards: package?.cards ?? const [],
        package: package,
        cancellation: cancellation,
        runId: message['researchRunId']?.toString(),
        onProgress: (stage) => _setResearchStage(message, stage, generation),
        onTrace: (event) => _recordTrace(message, event, generation),
        onChaptersUpdate: (chapters) {
          if (!_isCurrentResearch(chat, message, generation)) return;
          message['researchChapters'] = chapters;
          notifyListeners();
          _scheduleResearchPersist();
        },
      );
      if (!_isCurrentResearch(chat, message, generation)) return;
      final updated = result.recovery;
      final stillMissing = updated?.hasMissingChapters ?? false;
      message.addAll(result.toMetadata());
      message['researchFullMarkdown'] = result.text;
      message['researchRecovery'] = updated?.toJson();
      if (stillMissing) {
        message
          ..['researchDirectPdf'] = false
          ..['text'] = result.text
          ..['researchStatus'] = null
          ..['researchPlanPending'] = false
          ..['researchPhase'] = 'partial';
      } else if (path == ResearchPath.academic && depth == ResearchDepth.high) {
        await _finalizeAcademicHighExport(
          chat: chat,
          message: message,
          prompt: prompt,
          result: result,
          generation: generation,
        );
        if (!_isCurrentResearch(chat, message, generation)) return;
      } else {
        message
          ..['researchDirectPdf'] = false
          ..['text'] = result.text
          ..['researchStatus'] = null
          ..['researchPlanPending'] = false
          ..['researchPhase'] = 'completed';
      }
      message['researchFinishedAt'] = DateTime.now().millisecondsSinceEpoch;
      await _saveResearchRun(chat, message, 'completed');
      isLoading = false;
      notifyListeners();
      await AppStorage.saveSession(chat);
      showMessage(
        stillMissing
            ? 'لم تكتمل الفصول ${updated?.missingChapters.join('، ')} بعد. يمكنك إعادة المحاولة.'
            : 'اكتملت جميع الفصول بنجاح.',
      );
    } catch (error) {
      if (!_isCurrentResearch(chat, message, generation)) return;
      final safeError = ResearchService.sanitizeErrorMessage(error);
      message
        ..['researchStatus'] = null
        ..['researchPhase'] = 'partial'
        ..['researchFinishedAt'] = DateTime.now().millisecondsSinceEpoch;
      isLoading = false;
      notifyListeners();
      await AppStorage.saveSession(chat);
      showMessage('تعذر استكمال الفصول الناقصة: $safeError');
    } finally {
      await _endBackgroundResearch(message);
    }
  }

  /// Rewrites exactly one chapter of a stopped or partial run and leaves every
  /// other chapter untouched: `resumeMissingChapters` is reused with a single
  /// index, then the editor and the PDF export run again.
  Future<void> retrySingleChapter(
    Map<String, dynamic> message,
    int chapterNumber, {
    required ValueChanged<String> showMessage,
  }) async {
    if (activeChat == null) return;
    if (isLoading || message['researchIsRunning'] == true) {
      showMessage('لا يمكن إعادة كتابة فصل أثناء تشغيل البحث.');
      return;
    }
    if (chapterNumber < 1) return;
    final recovery = await researchRecoveryFor(message);
    final prompt = (message['researchPrompt'] as String? ?? '').trim();
    final plan = recovery.lockedPlan.trim().isNotEmpty
        ? recovery.lockedPlan
        : message['researchPlan'] as String? ?? message['text'] as String? ?? '';
    if (prompt.isEmpty || plan.trim().isEmpty) {
      showMessage('تعذر إعادة كتابة الفصل لأن الخطة المحفوظة غير متوفرة.');
      return;
    }
    final chat = activeChat!;
    final path = message['researchPath'] == ResearchPath.academic.name
        ? ResearchPath.academic
        : ResearchPath.school;
    final depth = switch (message['researchDepth']) {
      'high' => ResearchDepth.high,
      'medium' => ResearchDepth.medium,
      _ => ResearchDepth.medium,
    };
    final lockedSources = recovery.lockedSources.isNotEmpty
        ? recovery.lockedSources
        : [
            for (final raw in (message['researchSources'] as List?) ?? const [])
              if (raw is Map) ResearchSource.fromJson(raw),
          ];
    final package = await _packageForMessage(message);
    final completed = Map<int, String>.from(recovery.completedChapters);
    final generation = ++_researchGeneration;
    final cancellation = ResearchCancellation();
    _researchCancellation = cancellation;
    await _beginBackgroundResearch(chat, message);
    isLoading = true;
    message
      ..['researchIsRunning'] = true
      ..['researchPhase'] = 'writing'
      ..['researchStartedAt'] ??= DateTime.now().millisecondsSinceEpoch
      ..remove('researchFinishedAt')
      ..remove('researchStopRequested')
      ..['researchTrace'] ??= const <Map<String, dynamic>>[];
    _setResearchStage(
      message,
      '♻️ إعادة كتابة الفصل $chapterNumber فقط مع الحفاظ على بقية الفصول...',
      generation,
    );
    notifyListeners();
    try {
      final result = await _researchService.resumeMissingChapters(
        prompt: prompt,
        plan: plan,
        path: path,
        depth: depth,
        keys: ResearchKeys.fromSettings(settings),
        lockedSources: lockedSources,
        completedChapters: completed,
        missingChapters: [chapterNumber],
        onlyChapterIndices: {chapterNumber - 1},
        evidence: message['researchEvidence'] as String?,
        evidenceCards: package?.cards ?? const [],
        package: package,
        cancellation: cancellation,
        runId: message['researchRunId']?.toString(),
        onProgress: (stage) => _setResearchStage(message, stage, generation),
        onTrace: (event) => _recordTrace(message, event, generation),
        onChaptersUpdate: (chapters) {
          if (!_isCurrentResearch(chat, message, generation)) return;
          message['researchChapters'] = chapters;
          notifyListeners();
          _scheduleResearchPersist();
        },
      );
      if (!_isCurrentResearch(chat, message, generation)) return;
      final updated = result.recovery;
      final stillMissing = updated?.hasMissingChapters ?? false;
      message.addAll(result.toMetadata());
      message['researchFullMarkdown'] = result.text;
      message['researchRecovery'] = updated?.toJson();
      message
        ..['researchDirectPdf'] = false
        ..['text'] = result.text
        ..['researchStatus'] = null
        ..['researchPlanPending'] = false
        ..['researchPhase'] = stillMissing ? 'partial' : 'completed';
      if (!stillMissing) {
        await _finalizeAcademicHighExport(
          chat: chat,
          message: message,
          prompt: prompt,
          result: result,
          generation: generation,
        );
        if (!_isCurrentResearch(chat, message, generation)) return;
      }
      message['researchFinishedAt'] = DateTime.now().millisecondsSinceEpoch;
      isLoading = false;
      notifyListeners();
      await _persistChat(chat);
      await _saveResearchRun(chat, message, 'completed');
      showMessage('تمت إعادة كتابة الفصل $chapterNumber مع الحفاظ على بقية الفصول.');
    } catch (error) {
      if (!_isCurrentResearch(chat, message, generation)) return;
      final safeError = ResearchService.sanitizeErrorMessage(error);
      message
        ..['researchStatus'] = null
        ..['researchPhase'] = 'partial'
        ..['researchFinishedAt'] = DateTime.now().millisecondsSinceEpoch;
      isLoading = false;
      notifyListeners();
      await _persistChat(chat);
      showMessage('تعذر إعادة كتابة الفصل $chapterNumber: $safeError');
    } finally {
      await _endBackgroundResearch(message);
    }
  }

  /// Reruns the adaptive researcher to fill evidence gaps and refreshes the
  /// approval package while keeping the user on the approval gate.
  Future<void> extendResearchEvidence(
    Map<String, dynamic> message, {
    required ValueChanged<String> showMessage,
  }) async {
    if (isLoading || activeChat == null) return;
    final chat = activeChat!;
    final messages = chat['messages'] as List;
    final messageIndex = messages.indexOf(message);
    final userMessage = messageIndex > 0 && messages[messageIndex - 1] is Map
        ? messages[messageIndex - 1] as Map
        : const <String, dynamic>{};
    final prompt = (message['researchPrompt'] as String? ??
            userMessage['modelText'] as String? ??
            userMessage['text'] as String? ??
            '')
        .trim();
    if (prompt.isEmpty) {
      showMessage('تعذر استكمال البحث لأن موضوع البحث غير متوفر.');
      return;
    }
    final path = message['researchPath'] == ResearchPath.academic.name
        ? ResearchPath.academic
        : ResearchPath.school;
    final depth = switch (message['researchDepth']) {
      'high' => ResearchDepth.high,
      'medium' => ResearchDepth.medium,
      _ => ResearchDepth.low,
    };
    final package = await _packageForMessage(message);
    if (package == null) {
      showMessage('لا توجد حزمة أدلة محفوظة لهذا البحث.');
      return;
    }
    final generation = ++_researchGeneration;
    isLoading = true;
    message['researchPlanPending'] = true;
    _markResearchRunning(message, true);
    _setResearchStage(message, '🧭 استكمال البحث لسد النواقص...', generation);
    notifyListeners();
    try {
      message['researchRunId'] ??=
          '${chat['id']}-${DateTime.now().microsecondsSinceEpoch}';
      final result = await _researchService.extendEvidence(
        prompt: prompt,
        path: path,
        depth: depth,
        keys: ResearchKeys.fromSettings(settings),
        package: package,
        onProgress: (stage) => _setResearchStage(message, stage, generation),
      );
      if (!_isCurrentResearch(chat, message, generation)) return;
      message.addAll(result.toMetadata());
      final planText = result.package?.plan.toMarkdown(
            includeFocus: path == ResearchPath.academic,
          ) ??
          message['researchPlan'] as String? ??
          result.text;
      message
        ..['text'] = planText
        ..['researchPlan'] = planText
        ..['researchStatus'] = null
        ..['researchIsRunning'] = false
        ..['researchPlanPending'] = true
        ..['researchPhase'] = 'awaiting_approval';
      await _saveResearchRun(chat, message, 'awaiting_approval');
      isLoading = false;
      notifyListeners();
      await AppStorage.saveSession(chat);
    } catch (error) {
      if (!_isCurrentResearch(chat, message, generation)) return;
      message
        ..['researchStatus'] = null
        ..['researchIsRunning'] = false
        ..['researchPlanPending'] = true
        ..['researchPhase'] = 'awaiting_approval';
      isLoading = false;
      notifyListeners();
      await AppStorage.saveSession(chat);
      showMessage('تعذر استكمال البحث: $error');
    }
  }

  Future<void> modifyResponse(
    Map<String, dynamic> message,
    String action, {
    required ValueChanged<String> showMessage,
  }) async {
    if (isLoading || activeChat == null) return;
    final chat = activeChat!;
    final oldText = message['text'] as String? ?? '';
    final instruction = switch (action) {
      'summarize' =>
        'لخّص الرد التالي في نقاط مركزة ومختصرة مع الحفاظ على أهم الحقائق.',
      'expand' => 'اشرح الرد التالي بتفصيل أكبر، مع أمثلة وتوضيحات مفيدة.',
      'simplify' => 'بسّط الرد التالي بلغة سهلة وواضحة تناسب طالبًا مبتدئًا.',
      _ => null,
    };
    if (instruction == null || oldText.trim().isEmpty) return;
    final sources = message['researchSources'];
    final sourceContext = sources is List
        ? sources
              .whereType<Map>()
              .map((source) {
                final title = source['title'] ?? source['fileName'] ?? 'مصدر';
                final uri = source['uri'];
                return uri is String ? '- $title: $uri' : '- $title';
              })
              .join('\n')
        : '';
    final basePrompt =
        '$instruction\n\nالرد:\n$oldText'
        '${sourceContext.isEmpty ? '' : '\n\nمصادر الرد:\n$sourceContext'}';
    // The edit must see the original image/file the answer was based on.
    var attachments = const <ChatAttachment>[];
    try {
      attachments = await attachmentsFromMessage(message);
    } catch (error) {
      AppLog.error('chat', error, message: 'تعذر تحميل مرفقات الرسالة الأصلية');
    }
    final prompt = textForModel(basePrompt, attachments);
    final imageAttachments = attachments
        .where((attachment) => attachment.isImage)
        .toList(growable: false);

    if (message['modelId'] == 'research-mode') {
      final generation = ++_researchGeneration;
      final path = message['researchPath'] == ResearchPath.academic.name
          ? ResearchPath.academic
          : ResearchPath.school;
      message['researchStatus'] = 'جاري تعديل الرد...';
      isLoading = true;
      notifyListeners();
      try {
        final result = await _researchService.answer(
          prompt: prompt,
          path: path,
          depth: ResearchDepth.low,
          keys: ResearchKeys.fromSettings(settings),
          attachments: attachments,
          onProgress: (stage) => _setResearchStage(message, stage, generation),
        );
        if (!_isCurrentResearch(chat, message, generation)) return;
        message
          ..['text'] = result.text
          ..['researchStatus'] = null
          ..addAll(result.toMetadata());
        isLoading = false;
        notifyListeners();
        await AppStorage.saveSession(chat);
      } catch (error) {
        if (!_isCurrentResearch(chat, message, generation)) return;
        message
          ..['text'] = oldText
          ..['researchStatus'] = null;
        isLoading = false;
        notifyListeners();
        await AppStorage.saveSession(chat);
        showMessage('تعذر تعديل الرد: $error');
      }
      return;
    }

    final modelId = message['modelId'] as String?;
    if (modelId != 'general-mode' &&
        modelId != 'curriculum-mode' &&
        modelId != 'gemini-curriculum') {
      return;
    }
    final generation = ++streamGeneration;
    final messages = chat['messages'] as List;
    final index = messages.indexOf(message);
    if (index < 0) return;
    message['text'] = '';
    isLoading = true;
    streamResponseDeltas.clear();
    streamResponseSnapshot = '';
    streamResponseIsDelta = true;
    streamResponseRemoveBranding = true;
    streamTargetChat = chat;
    streamTargetMessages = messages;
    streamTargetMessageIndex = index;
    streamTargetGeneration = generation;
    notifyListeners();
    streamSubscription =
        AiService.streamResponse(
          modelId: modelId ?? 'gemini-3.5-flash-lite',
          geminiGeneralKey: settings['geminiGeneralKey'] ?? '',
          geminiCurriculumKey1: settings['geminiCurriculumKey1'] ?? '',
          geminiCurriculumKey2: settings['geminiCurriculumKey2'] ?? '',
          customInstruction: settings['customInstruction'] ?? '',
          answerStyle: AnswerStyleSettings.fromMap(settings),
          history: const [],
          userText: prompt,
          subjectId: selectedSubject.id,
          attachments: imageAttachments,
        ).listen(
          queueStreamUpdate,
          onError: (error) {
            if (_disposed || generation != streamGeneration) return;
            responseFlushTimer?.cancel();
            message
              ..['text'] = oldText
              ..['isError'] = true;
            isLoading = false;
            streamSubscription = null;
            clearStreamTarget();
            notifyListeners();
            unawaited(AppStorage.saveSession(chat));
            showMessage('تعذر تعديل الرد: ${_friendlyAiError(error)}');
          },
          onDone: () {
            if (_disposed || generation != streamGeneration) return;
            flushStreamResponse(finish: true);
            streamSubscription = null;
            unawaited(AppStorage.saveSession(chat));
          },
        );
  }

  /// Template currently selected for PDF export.
  ResearchPdfStyle get pdfStyle => ResearchPdfStyle.fromSettings(settings);

  /// Remembers the template the user picked in the export sheet, so the next
  /// export (including the pre-generated Academic HIGH PDF) starts from it.
  Future<void> rememberPdfStyle(ResearchPdfStyle style) async {
    if (settings['researchPdfStyle'] == style.id) return;
    settings['researchPdfStyle'] = style.id;
    await AppStorage.saveSettings(settings);
    if (!_disposed) notifyListeners();
  }

  Future<void> handleResearchExportAction(
    String action,
    Map<String, dynamic> message, {
    required String title,
    required ValueChanged<String> showMessage,
    ResearchPdfStyle? style,
    bool shareAfterExport = false,
  }) async {
    if (action == ResearchExportAction.exportPdfStandard) {
      action = ResearchExportAction.exportPdf;
      style = ResearchPdfStyle.standard;
      shareAfterExport = true;
    } else if (action == ResearchExportAction.exportPdfLuxury) {
      action = ResearchExportAction.exportPdf;
      style = ResearchPdfStyle.luxury;
      shareAfterExport = true;
    }
    final sourceMarkdown =
        (message['researchFullMarkdown'] as String?)?.trim().isNotEmpty == true
        ? message['researchFullMarkdown'] as String
        : (message['text'] as String? ?? '');
    final exportTitle = ResearchExportService.resolveReportTitle(
      _researchTitle(message, title),
      sourceMarkdown,
    );
    if (action == ResearchExportAction.exportWord) {
      try {
        final file = await ResearchExportService.exportWord(
          title: exportTitle,
          markdown: _researchExportMarkdown(
            sourceMarkdown,
            message['researchSources'],
          ),
        );
        message['researchExport'] = {
          'path': file.path,
          'name': file.uri.pathSegments.last,
          'format': 'doc',
        };
        final chat = activeChat;
        if (chat != null) await AppStorage.saveSession(chat);
        if (!_disposed) notifyListeners();
        await _shareExportFile(file.path, exportTitle);
      } catch (error, stack) {
        AppLog.error(
          'export',
          error,
          stack: stack,
          message: 'تعذر إنشاء ملف Word',
          provider: exportTitle,
        );
        showMessage('تعذر إنشاء ملف Word: $error');
      }
    } else if (action == ResearchExportAction.shareFile) {
      final export = message['researchExport'];
      final filePath = export is Map ? export['path'] as String? : null;
      if (filePath == null || !await File(filePath).exists()) {
        // If Academic HIGH pre-generated file was evicted from temp storage, regenerate silently.
        if (message['researchDirectPdf'] == true &&
            sourceMarkdown.trim().isNotEmpty) {
          await handleResearchExportAction(
            ResearchExportAction.exportPdf,
            message,
            title: exportTitle,
            showMessage: showMessage,
          );
          final refreshed = message['researchExport'];
          final refreshedPath =
              refreshed is Map ? refreshed['path'] as String? : null;
          if (refreshedPath != null && await File(refreshedPath).exists()) {
            await _shareExportFile(refreshedPath, exportTitle);
            return;
          }
        }
        showMessage('ملف التصدير غير موجود؛ أعد إنشاءه.');
        return;
      }
      try {
        await _shareExportFile(filePath, exportTitle);
      } catch (error, stack) {
        AppLog.error(
          'export',
          error,
          stack: stack,
          message: 'تعذرت مشاركة الملف',
          provider: exportTitle,
        );
        showMessage('تعذرت مشاركة الملف: $error');
      }
    } else if (action == ResearchExportAction.exportPdf) {
      try {
        final markdown = _researchExportMarkdown(
          sourceMarkdown,
          message['researchSources'],
        );
        final isPresentation =
            message['researchPath'] == ResearchPath.school.name &&
            ResearchExportService.containsSlides(markdown);
        final file = await ResearchExportService.exportPdf(
          title: exportTitle,
          markdown: markdown,
          landscapeSlides: isPresentation,
          style: style ?? pdfStyle,
        );
        message['researchExport'] = {
          'path': file.path,
          'name': file.uri.pathSegments.last,
          'format': 'pdf',
        };
        final chat = activeChat;
        if (chat != null) await AppStorage.saveSession(chat);
        if (!_disposed) notifyListeners();
        if (shareAfterExport) await _shareExportFile(file.path, exportTitle);
      } catch (error, stack) {
        AppLog.error(
          'export',
          error,
          stack: stack,
          message: 'تعذر إنشاء ملف PDF (${style?.id ?? 'default'})',
          provider: exportTitle,
        );
        showMessage('تعذر إنشاء ملف PDF: $error');
      }
    }
  }

  /// Test seam for the native share sheet of the exported files.
  @visibleForTesting
  static Future<void> Function(String path, String? subject)? shareFileHandler;

  static Future<void> _shareExportFile(String path, String? subject) {
    final handler = shareFileHandler;
    if (handler != null) return handler(path, subject);
    return Share.shareXFiles([XFile(path)], subject: subject);
  }

  String _researchTitle(Map<String, dynamic> message, String fallback) {
    final docTitle = message['researchDocumentTitle'];
    if (docTitle is String &&
        docTitle.trim().isNotEmpty &&
        docTitle.trim().toLowerCase() != 'academic research report') {
      return docTitle.trim();
    }
    final rawPackage = message['researchPackage'];
    if (rawPackage is Map && rawPackage['plan'] is Map) {
      final title = (rawPackage['plan'] as Map)['title'];
      if (title is String && title.trim().isNotEmpty) {
        return title
            .replaceFirst(
              RegExp(
                r'^(?:خطة البحث|Research Plan)\s*[:：]\s*',
                caseSensitive: false,
              ),
              '',
            )
            .trim();
      }
    }
    final plan = message['researchPlan'] as String?;
    if (plan != null) {
      for (final line in plan.split('\n')) {
        final clean = line
            .replaceFirst(RegExp(r'^#{1,4}\s*'), '')
            .replaceFirst(
              RegExp(
                r'^(?:خطة البحث|Research Plan)\s*[:：]\s*',
                caseSensitive: false,
              ),
              '',
            )
            .trim();
        if (clean.isNotEmpty) return clean;
      }
    }
    return fallback;
  }

  String _researchExportMarkdown(String text, Object? rawSources) {
    final cleanText = text.trim();
    if (RegExp(
      r'#{1,4}\s*(?:📚\s*)?(?:قائمة\s+)?(?:المصادر|المراجع)|#{1,4}\s*(?:References|Bibliography|Works\s+Cited)',
      caseSensitive: false,
    ).hasMatch(cleanText)) {
      return cleanText;
    }
    if (rawSources is! List) return cleanText;
    final lines = <String>[];
    for (final source in rawSources.whereType<Map>()) {
      final title = (source['title'] ?? source['fileName'] ?? 'مصدر')
          .toString();
      final uri = source['uri'];
      lines.add(uri is String ? '- [$title]($uri)' : '- $title');
    }
    return lines.isEmpty
        ? cleanText
        : '$cleanText\n\n## المصادر\n${lines.join('\n')}';
  }

  Future<List<ChatAttachment>> attachmentsFromMessage(
    Map<String, dynamic> message,
  ) async {
    final attachments = <ChatAttachment>[];
    final images = message['images'];
    if (images is List) {
      for (final image in images) {
        if (image is Map && attachments.length < 20) {
          final bytes = image['imagePath'] is String
              ? await File(image['imagePath'] as String).readAsBytes()
              : image['imageBase64'] is String
              ? base64Decode(image['imageBase64'] as String)
              : null;
          if (bytes != null) {
            attachments.add(
              ChatAttachment(
                bytes: bytes,
                mimeType: image['imageMimeType'] as String? ?? 'image/jpeg',
                sourcePath: image['imagePath'] as String?,
                fileName: image['fileName'] as String?,
                pdfName: image['pdfName'] as String?,
              ),
            );
          }
        }
      }
    }
    if (attachments.isEmpty &&
        (message['imagePath'] is String || message['imageBase64'] is String)) {
      attachments.add(
        ChatAttachment(
          bytes: message['imagePath'] is String
              ? await File(message['imagePath'] as String).readAsBytes()
              : base64Decode(message['imageBase64'] as String),
          mimeType: message['imageMimeType'] as String? ?? 'image/jpeg',
          sourcePath: message['imagePath'] as String?,
        ),
      );
    }
    final pdfs = message['pdfs'];
    if (pdfs is List) {
      for (final pdf in pdfs) {
        if (pdf is Map) {
          attachments.add(
            ChatAttachment(
              bytes: Uint8List(0),
              mimeType: 'application/pdf',
              fileName: pdf['name'] as String? ?? 'ملف PDF',
              textContent: pdf['text'] as String? ?? '',
            ),
          );
        }
      }
    }
    return attachments;
  }

  Future<void> cleanupImages(
    Iterable<dynamic> messages, {
    required ValueChanged<String> onError,
  }) => _cleanupImages(messages, onError);

  Future<void> _cleanupImages(
    Iterable<dynamic> messages,
    ValueChanged<String> onError,
  ) async {
    try {
      await ChatImageStorage.deleteFromMessages(messages);
    } catch (error) {
      AppLog.error('chat', error, message: 'تعذر حذف بعض ملفات الصور المحفوظة');
      onError('تعذر حذف بعض ملفات الصور من الجهاز.');
    }
  }

  Skill? _mentionedSkill(String text, String modelId) {
    if (modelId == 'debate-mode') return null;
    final mentions = RegExp(
      r'(?<![A-Za-z0-9_])@([A-Za-z][A-Za-z0-9_]{0,11})(?![A-Za-z0-9_])',
      caseSensitive: false,
    ).allMatches(text);
    for (final mention in mentions) {
      final code = mention.group(1)!.toLowerCase();
      for (final skill in allSkills) {
        if (skill.code.toLowerCase() != code) continue;
        if (modelId == 'general-mode' ||
            skill.subjectId == selectedSubject.id) {
          return skill;
        }
      }
    }
    return null;
  }

  String _textWithoutSkillMention(String text, Skill? skill) {
    if (skill == null) return text;
    return text
        .replaceAll(
          RegExp(
            r'(?<![A-Za-z0-9_])@' +
                RegExp.escape(skill.code) +
                r'(?![A-Za-z0-9_])',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
        .trim();
  }

  String textForModel(String text, List<ChatAttachment> attachments) {
    final question = text.trim();
    final boundedQuestion =
        question.length <= ChatHistory.maxCurrentQuestionCharacters
        ? question
        : '${question.substring(0, ChatHistory.maxCurrentQuestionCharacters - 1).trimRight()}…';
    final sections = <String>[boundedQuestion];
    var remaining =
        ChatHistory.maxCurrentPromptCharacters - boundedQuestion.length;
    for (final attachment in attachments) {
      final extractedText = attachment.textContent?.trim() ?? '';
      if (extractedText.isEmpty) continue;
      if (remaining <= 0) break;
      final header = 'نص الملف المرفق (${attachment.fileName ?? 'PDF'}):\n';
      final separatorLength = sections.length == 1 ? 0 : 2;
      final available = remaining - separatorLength - header.length;
      if (available <= 0) break;
      final boundedText = extractedText.length <= available
          ? extractedText
          : '${extractedText.substring(0, available - 1).trimRight()}…';
      sections.add('$header$boundedText');
      remaining -= separatorLength + header.length + boundedText.length;
    }
    return sections.where((section) => section.isNotEmpty).join('\n\n');
  }

  String _friendlyAiError(Object error) {
    if (error is TimeoutException) return 'انتهت مهلة الاتصال. حاول مرة أخرى.';
    if (error is StateError && error.message.toString().contains('مفتاح API')) {
      return error.message.toString();
    }
    final message = error.toString().toLowerCase();
    if (message.contains('socket') ||
        message.contains('network') ||
        message.contains('connection') ||
        message.contains('unreachable')) {
      return 'تعذر الاتصال بالإنترنت. تحقق من اتصالك ثم حاول مرة أخرى.';
    }
    if (message.contains('api key') ||
        message.contains('apikey') ||
        message.contains('unauthenticated') ||
        message.contains('permission_denied') ||
        message.contains('401') ||
        message.contains('403')) {
      return 'مفتاح Gemini غير صالح أو لا يملك صلاحية الاستخدام. راجعه من الإعدادات.';
    }
    return 'تعذر الحصول على إجابة الآن. تحقق من اتصال الإنترنت ومفتاح Gemini ثم حاول مرة أخرى.';
  }

  void sortSessions() {
    final records = _sessions.map((session) => session.toMap()).toList();
    AppStorage.sortSessions(records);
    _sessions
      ..clear()
      ..addAll(records.map(ChatSession.new));
  }

  Future<void> selectSession(
    Map<String, dynamic> session, {
    required Future<void> Function(Map<String, dynamic>) beforeSwitch,
    required VoidCallback onSelected,
  }) async {
    if (_disposed) return;
    if (activeChat?['id'] == session['id']) return;
    final generation = ++_sessionSelectionGeneration;
    final previous = activeChat;
    if (previous != null) await beforeSwitch(previous);
    if (_disposed || generation != _sessionSelectionGeneration) return;
    if (session['messagesLoaded'] != true) {
      final messages = await AppStorage.loadSessionMessages(
        session['id'].toString(),
      );
      if (_disposed || generation != _sessionSelectionGeneration) return;
      session['messages'] = messages;
      session['messagesLoaded'] = true;
    }
    activeSession = ChatSession(session);
    notifyListeners();
    onSelected();
  }

  void startNewChat({
    required Future<void> Function(Map<String, dynamic>) beforeSwitch,
  }) {
    _sessionSelectionGeneration++;
    final previous = activeChat;
    if (previous != null) unawaited(beforeSwitch(previous));
    activeSession = ChatSession(_newEmptyChat());
    notifyListeners();
  }

  void invalidateSessionSelection() {
    _sessionSelectionGeneration++;
  }

  void queueStreamUpdate(String partial) {
    if (streamResponseIsDelta) {
      streamResponseDeltas.write(partial);
    } else {
      streamResponseSnapshot = partial;
    }
    if (!streamResponseRemoveBranding) {
      flushStreamResponse();
      return;
    }
    if (responseFlushTimer?.isActive == true) return;
    responseFlushTimer = Timer(
      const Duration(milliseconds: 70),
      flushStreamResponse,
    );
  }

  void flushStreamResponse({bool finish = false}) {
    responseFlushTimer?.cancel();
    responseFlushTimer = null;
    final chat = streamTargetChat;
    final messages = streamTargetMessages;
    final index = streamTargetMessageIndex;
    if (_disposed ||
        chat == null ||
        messages == null ||
        index == null ||
        streamTargetGeneration != streamGeneration ||
        index >= messages.length) {
      if (finish) clearStreamTarget();
      return;
    }

    final response = streamResponseIsDelta
        ? streamResponseDeltas.toString()
        : streamResponseSnapshot;
    final displayedResponse = streamResponseRemoveBranding
        ? AssistantText.removeGeminiBranding(response)
        : response;
    final followOutput =
        identical(activeChat, chat) && (isNearBottom?.call() ?? false);
    messages[index]['text'] = displayedResponse;
    if (finish) isLoading = false;
    notifyListeners();
    if (followOutput) onFollowOutput?.call();
    if (finish) {
      clearStreamTarget();
      unawaited(AppStorage.saveSession(chat));
    }
  }

  void clearStreamTarget() {
    streamTargetChat = null;
    streamTargetMessages = null;
    streamTargetMessageIndex = null;
    streamTargetGeneration = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _researchPersistTimer?.cancel();
    _researchPersistTimer = null;
    responseFlushTimer?.cancel();
    responseFlushTimer = null;
    streamGeneration++;
    final chat = streamTargetChat;
    final messages = streamTargetMessages;
    final index = streamTargetMessageIndex;
    if (chat != null &&
        messages != null &&
        index != null &&
        index < messages.length) {
      final response = streamResponseIsDelta
          ? streamResponseDeltas.toString()
          : streamResponseSnapshot;
      messages[index]['text'] = streamResponseRemoveBranding
          ? AssistantText.removeGeminiBranding(response)
          : response;
      unawaited(AppStorage.saveSession(chat));
    }
    unawaited(streamSubscription?.cancel());
    streamSubscription = null;
    clearStreamTarget();
    _researchService.close();
    super.dispose();
  }

  Map<String, dynamic> _newEmptyChat() => {
    'id': DateTime.now().millisecondsSinceEpoch.toString(),
    'title': 'محادثة جديدة',
    'pinned': false,
    'messages': <Map<String, dynamic>>[],
    'messagesLoaded': true,
  };
}
