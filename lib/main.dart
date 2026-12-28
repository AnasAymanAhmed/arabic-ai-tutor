import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'models/chat_attachment.dart';
import 'models/curriculum_subject.dart';
import 'models/skill.dart';
import 'services/ai_service.dart';
import 'services/offline_ai_service.dart';
import 'storage/app_storage.dart';
import 'storage/chat_image_storage.dart';
import 'utils/assistant_text.dart';
import 'utils/chat_history.dart';
import 'screens/settings_page.dart';
import 'widgets/message_bubble.dart';
import 'widgets/chat_drawer.dart';
import 'widgets/welcome_view.dart';
import 'widgets/chat_input.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('واجهة التطبيق واجهت خطأ غير متوقع: ${details.exception}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('التطبيق واجه خطأ غير متوقع: $error\n$stack');
    return true;
  };
  // Cairo assets are bundled so font loading never needs a network connection.
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(['Cairo'], license);
  });
  runApp(const ArabicTutorApp());
}

class ArabicTutorApp extends StatefulWidget {
  const ArabicTutorApp({super.key});
  @override
  State<ArabicTutorApp> createState() => _ArabicTutorAppState();
}

class _ArabicTutorAppState extends State<ArabicTutorApp> {
  bool isDark = true;

  @override
  void initState() {
    super.initState();
    unawaited(
      AppStorage.loadSettings()
          .then((cfg) {
            if (mounted) setState(() => isDark = cfg['isDark'] ?? true);
          })
          .catchError((Object error) {
            debugPrint('تعذر تحميل إعدادات المظهر: $error');
          }),
    );
  }

  void updateTheme(bool dark) => setState(() => isDark = dark);

  @override
  Widget build(BuildContext context) {
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final bgColor = isDark ? const Color(0xFF131314) : const Color(0xFFFFFFFF);
    final surfaceColor = isDark
        ? const Color(0xFF1E1F20)
        : const Color(0xFFF0F4F9);
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF38BDF8),
      brightness: brightness,
      surface: surfaceColor,
    );
    final baseTextTheme = ThemeData(
      brightness: brightness,
      colorScheme: colorScheme,
    ).textTheme.apply(fontFamily: 'Cairo');
    final textTheme = baseTextTheme;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      theme: ThemeData(
        brightness: brightness,
        useMaterial3: true,
        fontFamily: 'Cairo',
        colorScheme: colorScheme,
        textTheme: textTheme,
        primaryTextTheme: ThemeData(
          brightness: brightness,
          colorScheme: colorScheme,
        ).primaryTextTheme.apply(fontFamily: 'Cairo'),
        scaffoldBackgroundColor: bgColor,
        appBarTheme: AppBarTheme(
          backgroundColor: bgColor,
          foregroundColor: colorScheme.onSurface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        drawerTheme: DrawerThemeData(backgroundColor: surfaceColor),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: surfaceColor,
          labelStyle: TextStyle(color: colorScheme.onSurfaceVariant),
          hintStyle: TextStyle(color: colorScheme.onSurfaceVariant),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: colorScheme.primary, width: 1.8),
          ),
        ),
        dividerColor: colorScheme.outlineVariant.withValues(
          alpha: isDark ? 0.25 : 0.45,
        ),
      ),
      home: ChatScreen(onThemeChanged: updateTheme),
    );
  }
}

class ChatScreen extends StatefulWidget {
  final Function(bool) onThemeChanged;
  const ChatScreen({super.key, required this.onThemeChanged});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  String selectedModel = 'curriculum-mode';
  CurriculumSubject _selectedSubject = CurriculumSubject.arabic;
  List<Skill> _pinnedSkills = [];
  List<Skill> _allSkills = [];
  final GlobalKey _modePillKey = GlobalKey();
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey<ChatInputState> _chatInputKey = GlobalKey<ChatInputState>();
  List<Map<String, dynamic>> _sessions = [];
  Map<String, dynamic> _settings = {};
  Map<String, dynamic>? _activeChat;
  bool _isLoading = false;
  bool _isPreparingMessage = false;
  bool _showScrollBtn = false;
  bool _isScrolled = false;
  StreamSubscription<String>? _streamSub;
  Timer? _responseFlushTimer;
  final StringBuffer _streamResponseDeltas = StringBuffer();
  String _streamResponseSnapshot = '';
  bool _streamResponseIsDelta = false;
  bool _streamResponseRemoveBranding = true;
  Map<String, dynamic>? _streamTargetChat;
  List? _streamTargetMessages;
  int? _streamTargetMessageIndex;
  int? _streamTargetGeneration;
  StreamSubscription<List<SharedMediaFile>>? _sharingSubscription;
  bool _initialShareHandled = false;
  final List<List<SharedMediaFile>> _queuedShareEvents = [];
  final List<SharedMediaFile> _pendingSharedImages = [];
  Timer? _draftTimer;
  int _sessionSelectionGeneration = 0;
  int _streamGeneration = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_scheduleDraftSave);
    _initData();
    _scrollController.addListener(() {
      if (!_scrollController.hasClients) return;
      final messages = (_activeChat?['messages'] as List?) ?? const [];
      final position = _scrollController.position;
      final scrollOffset = position.maxScrollExtent - position.pixels;
      final shouldShow = messages.isNotEmpty && scrollOffset > 100;
      final scrolled = messages.isNotEmpty && position.pixels > 4;
      if (_showScrollBtn != shouldShow || _isScrolled != scrolled) {
        setState(() {
          _showScrollBtn = shouldShow;
          _isScrolled = scrolled;
        });
      }
    });
    _sharingSubscription = ReceiveSharingIntent.instance
        .getMediaStream()
        .listen(
      (media) {
        if (!_initialShareHandled) {
          _queuedShareEvents.add(media);
        } else {
          unawaited(_handleSharedMedia(media));
        }
      },
          onError: (Object error) =>
              debugPrint('تعذر استقبال المشاركة: $error'),
    );
    unawaited(_loadInitialSharedMedia());
  }

  Future<void> _initData() async {
    await AppStorage.loadCachedCurriculum();
    await OfflineAiService.discoverModelOnStartup();
    unawaited(
      AppStorage.syncCurriculumIfDue().then((result) {
      if (result != null && !result.succeeded) {
        debugPrint('تعذر تحديث المنهج تلقائيًا: ${result.error}');
      }
      }),
    );
    final s = await AppStorage.loadSessions();
    final cfg = await AppStorage.loadSettings();
    final draft = await AppStorage.loadDraft();
    final pinned = await AppStorage.loadPinnedSkills();
    final skills = await AppStorage.loadSkills();
    if (!mounted) return;
    _controller.value = TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: draft.length),
    );
    setState(() {
      _sessions = s;
      _settings = cfg;
      _pinnedSkills = pinned;
      _allSkills = skills;
      _activeChat = _newEmptyChat();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_processPendingSharedImages());
    });
  }

  Future<void> _refreshSkills() async {
    final pinned = await AppStorage.loadPinnedSkills();
    final skills = await AppStorage.loadSkills();
    if (!mounted) return;
    setState(() {
      _pinnedSkills = pinned;
      _allSkills = skills;
    });
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    _responseFlushTimer?.cancel();
    _saveDraft(_controller.text);
    _sharingSubscription?.cancel();
    _responseFlushTimer?.cancel();
    _responseFlushTimer = null;
    _streamGeneration++;
    final streamChat = _streamTargetChat;
    final streamMessages = _streamTargetMessages;
    final streamIndex = _streamTargetMessageIndex;
    if (streamChat != null &&
        streamMessages != null &&
        streamIndex != null &&
        streamIndex < streamMessages.length) {
      final response = _streamResponseIsDelta
          ? _streamResponseDeltas.toString()
          : _streamResponseSnapshot;
      streamMessages[streamIndex]['text'] = _streamResponseRemoveBranding
          ? AssistantText.removeGeminiBranding(response)
          : response;
      unawaited(AppStorage.saveSession(streamChat));
    }
    unawaited(_streamSub?.cancel());
    _streamSub = null;
    _clearStreamTarget();
    _controller.removeListener(_scheduleDraftSave);
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scheduleDraftSave() {
    _draftTimer?.cancel();
    _draftTimer = Timer(
      const Duration(milliseconds: 300),
      () => _saveDraft(_controller.text),
    );
  }

  void _saveDraft(String draft) {
    unawaited(
      AppStorage.saveDraft(draft).catchError((Object error) {
        debugPrint('تعذر حفظ مسودة السؤال: $error');
      }),
    );
  }

  Future<void> _loadInitialSharedMedia() async {
    var initialMedia = <SharedMediaFile>[];
    try {
      initialMedia = await ReceiveSharingIntent.instance.getInitialMedia();
      await _handleSharedMedia(initialMedia);
      await ReceiveSharingIntent.instance.reset();
    } catch (error) {
      debugPrint('تعذر تحميل المشاركة عند بدء التطبيق: $error');
    } finally {
      final initialKeys = initialMedia.map(_shareKey).toSet();
      _initialShareHandled = true;
      final queuedEvents = List<List<SharedMediaFile>>.from(_queuedShareEvents);
      _queuedShareEvents.clear();
      for (final event in queuedEvents) {
        final unique = event
            .where((item) => !initialKeys.remove(_shareKey(item)))
            .toList();
        if (unique.isNotEmpty) await _handleSharedMedia(unique);
      }
    }
  }

  String _shareKey(SharedMediaFile item) =>
      '${item.type.value}:${item.mimeType}:${item.path}';

  Future<void> _handleSharedMedia(List<SharedMediaFile> media) async {
    final sharedTexts = <String>[];
    for (final item in media) {
      final isImage =
          item.type == SharedMediaType.image ||
          (item.mimeType?.startsWith('image/') ?? false);
      if (isImage) {
        final input = _chatInputKey.currentState;
        if (input == null) {
          _pendingSharedImages.add(item);
        } else {
          try {
            await input.addSharedImagePath(item.path);
          } catch (error) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('تعذر تجهيز الصورة المشتركة: $error')),
              );
            }
          }
        }
      } else if (item.type == SharedMediaType.text ||
          item.type == SharedMediaType.url ||
          (item.mimeType?.startsWith('text/plain') ?? false)) {
        final text = await _readSharedText(item.path);
        if (text.trim().isNotEmpty) sharedTexts.add(text.trim());
      }
    }
    if (sharedTexts.isNotEmpty) {
      final sharedText = sharedTexts.join('\n');
      final currentText = _controller.text.trim();
      final text = currentText.isEmpty
          ? sharedText
          : '$currentText\n$sharedText';
      _controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
  }

  Future<String> _readSharedText(String value) async {
    final file = File(value);
    try {
      if (await file.exists()) return await file.readAsString();
    } on FileSystemException catch (error) {
      debugPrint('تعذر قراءة الملف النصي المشترك: $error');
    }
    return value;
  }

  Future<void> _processPendingSharedImages() async {
    final input = _chatInputKey.currentState;
    if (input == null || _pendingSharedImages.isEmpty) return;
    final pending = List<SharedMediaFile>.from(_pendingSharedImages);
    _pendingSharedImages.clear();
    for (final item in pending) {
      await _handleSharedMedia([item]);
    }
  }

  Map<String, dynamic> _newEmptyChat() => {
        'id': DateTime.now().millisecondsSinceEpoch.toString(),
        'title': 'محادثة جديدة',
        'pinned': false,
        'messages': <Map<String, dynamic>>[],
        'messagesLoaded': true,
      };

  Future<void> _selectSession(Map<String, dynamic> session) async {
    if (_activeChat?['id'] == session['id']) return;
    final generation = ++_sessionSelectionGeneration;
    final previousChat = _activeChat;
    if (previousChat != null) await _unloadSession(previousChat);
    if (!mounted || generation != _sessionSelectionGeneration) return;
    if (session['messagesLoaded'] != true) {
      final messages = await AppStorage.loadSessionMessages(
        session['id'].toString(),
      );
      if (!mounted || generation != _sessionSelectionGeneration) return;
      session['messages'] = messages;
      session['messagesLoaded'] = true;
    }
    if (mounted) {
      setState(() => _activeChat = session);
      _scrollToBottom();
    }
  }

  void _startNewChat() {
    _sessionSelectionGeneration++;
    final previousChat = _activeChat;
    if (previousChat != null) unawaited(_unloadSession(previousChat));
    setState(() {
      _activeChat = _newEmptyChat();
      _showScrollBtn = false;
    });
  }

  Future<void> _unloadSession(Map<String, dynamic> session) async {
    if (session['messagesLoaded'] != true || !_sessions.contains(session))
      return;
    if (_isLoading && identical(session, _activeChat)) {
      _flushStreamResponse();
      _streamGeneration++;
      await _streamSub?.cancel();
      _streamSub = null;
      _responseFlushTimer?.cancel();
      _responseFlushTimer = null;
      _clearStreamTarget();
      _isLoading = false;
      if (mounted) setState(() {});
    }
    await AppStorage.saveSession(session);
    session['messages'] = <Map<String, dynamic>>[];
    session['messagesLoaded'] = false;
  }

  void _stopGeneration() {
    _flushStreamResponse();
    _streamGeneration++;
    _streamSub?.cancel();
    _streamSub = null;
    _responseFlushTimer?.cancel();
    _responseFlushTimer = null;
    _clearStreamTarget();
    setState(() {
      _isLoading = false;
      if (_activeChat != null) {
        final msgs = _activeChat!['messages'] as List?;
        if (msgs != null && msgs.isNotEmpty) {
          final last = msgs.last;
          if (last['role'] == 'ai' &&
              (last['text'] == null ||
                  (last['text'] as String).trim().isEmpty)) {
            msgs.removeLast();
          }
        }
      }
    });
    final chat = _activeChat;
    if (chat != null) unawaited(AppStorage.saveSession(chat));
  }

  void _clearStreamTarget() {
    _streamTargetChat = null;
    _streamTargetMessages = null;
    _streamTargetMessageIndex = null;
    _streamTargetGeneration = null;
  }

  void _queueStreamUpdate(String partial) {
    if (_streamResponseIsDelta) {
      _streamResponseDeltas.write(partial);
    } else {
      _streamResponseSnapshot = partial;
    }
    if (!_streamResponseRemoveBranding) {
      _flushStreamResponse();
      return;
    }
    if (_responseFlushTimer?.isActive == true) return;
    _responseFlushTimer = Timer(
      const Duration(milliseconds: 70),
      () => _flushStreamResponse(),
    );
  }

  void _flushStreamResponse({bool finish = false}) {
    _responseFlushTimer?.cancel();
    _responseFlushTimer = null;

    final chat = _streamTargetChat;
    final messages = _streamTargetMessages;
    final index = _streamTargetMessageIndex;
    final generation = _streamTargetGeneration;
    if (!mounted ||
        chat == null ||
        messages == null ||
        index == null ||
        generation != _streamGeneration ||
        !identical(_activeChat, chat) ||
        index >= messages.length) {
      if (finish) _clearStreamTarget();
      return;
    }

    final response = _streamResponseIsDelta
        ? _streamResponseDeltas.toString()
        : _streamResponseSnapshot;
    final displayedResponse = _streamResponseRemoveBranding
        ? AssistantText.removeGeminiBranding(response)
        : response;
    final followOutput = _isNearBottom();
    final previousPixels = _scrollController.hasClients
        ? _scrollController.position.pixels
        : null;
    setState(() {
      messages[index]['text'] = displayedResponse;
      if (finish) _isLoading = false;
    });
    if (followOutput) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients &&
            previousPixels != null &&
            (_scrollController.position.pixels - previousPixels).abs() < 2) {
          _scrollController.jumpTo(
            _scrollController.position.maxScrollExtent,
          );
        }
      });
    }
    if (finish) _clearStreamTarget();
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 80), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  bool _isNearBottom() {
    if (!_scrollController.hasClients) return true;
    return _scrollController.position.maxScrollExtent -
            _scrollController.position.pixels <
        100;
  }

  String _friendlyAiError(Object error) {
    if (error is TimeoutException) return 'انتهت مهلة الاتصال. حاول مرة أخرى.';
    if (error is StateError &&
        error.message.toString().contains('مفتاح API')) {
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

  Future<List<ChatAttachment>> _attachmentsFromMessage(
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

  Future<void> _cleanupImages(Iterable<dynamic> messages) async {
    try {
      await ChatImageStorage.deleteFromMessages(messages);
    } catch (error) {
      debugPrint('تعذر حذف بعض ملفات الصور المحفوظة: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تعذر حذف بعض ملفات الصور من الجهاز.')),
        );
      }
    }
  }

  Future<void> _regenerateMessage(
    Map<String, dynamic> userMessage,
    int editIndex,
  ) async {
    try {
      final attachments = await _attachmentsFromMessage(userMessage);
      await _sendMessage(
        customText: userMessage['text'] as String? ?? '',
        editIndex: editIndex,
        attachments: attachments,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر فتح المرفقات المحفوظة لإعادة الإجابة.'),
          ),
        );
      }
    }
  }

  Future<void> _sendMessage({
    String? customText,
    int? editIndex,
    List<ChatAttachment> attachments = const [],
  }) async {
    final text = (customText ?? _controller.text).trim();
    final modelId = selectedModel;
    final hasPdfAttachment = attachments.any(
      (attachment) => attachment.isPdfText || attachment.isPdfPage,
    );
    if (hasPdfAttachment &&
        modelId != 'general-mode' &&
        modelId != 'curriculum-mode') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            modelId == 'offline-model'
                ? 'لا يمكن إرفاق ملفات PDF في وضع الأوفلاين.'
                : 'إرفاق PDF متاح في نماذج الأونلاين فقط.',
          ),
        ),
      );
      return;
    }
    final selectedAttachments = attachments
        .take(modelId == 'offline-model' ? 4 : 20)
        .toList(growable: false);
    final skillForThisMessage = _mentionedSkill(text, modelId);
    final requestText = _textWithoutSkillMention(text, skillForThisMessage);
    final modelText = _textForModel(requestText, selectedAttachments);
    final imageAttachments = selectedAttachments
        .where((attachment) => attachment.isImage)
        .toList(growable: false);
    if ((text.isEmpty && selectedAttachments.isEmpty) ||
        _isLoading ||
        _isPreparingMessage ||
        _activeChat == null) {
      return;
    }
    if (modelText.trim().isEmpty && imageAttachments.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('اكتب سؤالك بعد اختصار المهارة أو أرفق صورة.'),
        ),
      );
      return;
    }
    final chat = _activeChat!;
    final selectionGeneration = _sessionSelectionGeneration;
    final msgs = chat['messages'] as List;
    final oldMessages = editIndex == null
        ? const <dynamic>[]
        : msgs.sublist(editIndex).toList();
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
    _isPreparingMessage = true;
    setState(() {});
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
    } catch (_) {
      _isPreparingMessage = false;
      if (mounted) setState(() {});
      await _cleanupImages([
        for (final imagePath in savedImagePaths)
          {
            'images': [
              {'imagePath': imagePath},
            ],
          },
      ]);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر حفظ الصور المرفقة. حاول اختيارها مرة أخرى.'),
          ),
        );
      }
      return;
    }
    if (!mounted ||
        !identical(_activeChat, chat) ||
        selectionGeneration != _sessionSelectionGeneration) {
      _isPreparingMessage = false;
      if (mounted) setState(() {});
      await _cleanupImages([
        for (final imagePath in savedImagePaths)
          {
            'images': [
              {'imagePath': imagePath},
            ],
          },
      ]);
      return;
    }
    if (oldMessages.isNotEmpty) await _cleanupImages(oldMessages);
    _isPreparingMessage = false;

    setState(() {
      if (editIndex != null) msgs.removeRange(editIndex, msgs.length);
      if (msgs.isEmpty) {
        chat['title'] = text.isEmpty
            ? selectedAttachments.any((attachment) => attachment.isPdfText)
                  ? 'سؤال بملف PDF'
                  : 'سؤال بصورة'
            : text.length > 26
                ? '${text.substring(0, 26)}...'
                : text;
        if (!_sessions.any((s) => s['id'] == chat['id'])) {
          _sessions.insert(0, chat);
          AppStorage.sortSessions(_sessions);
        }
      }
      msgs.add({
        'role': 'user',
        'text': text,
        'modelText': modelText,
        if (persistedImages.isNotEmpty) 'images': persistedImages,
        if (persistedPdfs.isNotEmpty) 'pdfs': persistedPdfs,
      });
      msgs.add({'role': 'ai', 'text': '', 'modelId': modelId});
      _isLoading = true;
      _controller.clear();
      if (modelId != 'debate-mode') {
        _settings['usageCount'] = (_settings['usageCount'] ?? 0) + 1;
      }
    });
    _draftTimer?.cancel();
    _saveDraft('');
    AppStorage.saveSettings(_settings);
    AppStorage.saveSession(chat);
    _scrollToBottom();

    final aiIdx = msgs.length - 1;
    final generation = ++_streamGeneration;
    _streamResponseDeltas.clear();
    _streamResponseSnapshot = '';
    _streamResponseIsDelta =
        modelId == 'general-mode' || modelId == 'curriculum-mode';
    _streamResponseRemoveBranding = modelId != 'debate-mode';
    _streamTargetChat = chat;
    _streamTargetMessages = msgs;
    _streamTargetMessageIndex = aiIdx;
    _streamTargetGeneration = generation;
    final history = ChatHistory.forModel(
      messages: msgs,
      currentUserIndex: aiIdx - 1,
      modelId: modelId,
    )
        .map((dynamic message) {
          if (message is Map && message['modelText'] is String) {
            return {...message, 'text': message['modelText']};
          }
          return message;
        })
        .toList(growable: false);
    _streamSub =
        AiService.streamResponse(
      modelId: modelId,
      geminiGeneralKey: _settings['geminiGeneralKey'] ?? '',
      geminiCurriculumKey1: _settings['geminiCurriculumKey1'] ?? '',
      geminiCurriculumKey2: _settings['geminiCurriculumKey2'] ?? '',
      customInstruction: _settings['customInstruction'] ?? '',
          history: history,
          userText: modelText,
      subjectId: _selectedSubject.id,
          activeSkill: skillForThisMessage,
          attachments: imageAttachments,
    ).listen(
      (partial) {
        if (!mounted ||
            generation != _streamGeneration ||
            !identical(_activeChat, chat) ||
            aiIdx >= msgs.length) {
          return;
        }
        _queueStreamUpdate(partial);
      },
      onError: (e) {
        if (!mounted ||
            generation != _streamGeneration ||
            !identical(_activeChat, chat) ||
            aiIdx >= msgs.length) {
          return;
        }
        _responseFlushTimer?.cancel();
        _responseFlushTimer = null;
        final msgText = modelId == 'offline-model'
            ? '⚠️ تعذر تشغيل النموذج المحلي بدون إنترنت.\n'
                '${e is TimeoutException ? e.message : e}\n'
                'تحقق من اختيار ملف النموذج ‎.task‎ من الإعدادات وسلامته، ثم حاول مجددًا.'
            : e is StateError && e.message.toString().contains('النموذج')
                ? e.message.toString()
                : _friendlyAiError(e);
        setState(() {
          msgs[aiIdx]['text'] = _streamResponseRemoveBranding
              ? AssistantText.removeGeminiBranding(msgText)
              : msgText;
          msgs[aiIdx]['isError'] = true;
          _isLoading = false;
        });
        _streamSub = null;
        _clearStreamTarget();
        AppStorage.saveSession(chat);
      },
      onDone: () {
        if (!mounted ||
            generation != _streamGeneration ||
            !identical(_activeChat, chat) ||
            aiIdx >= msgs.length) {
          return;
        }
        _flushStreamResponse(finish: true);
        _streamSub = null;
        AppStorage.saveSession(chat);
      },
    );
  }

  Skill? _mentionedSkill(String text, String modelId) {
    if (modelId == 'debate-mode') return null;
    final mentions = RegExp(
      r'(?<![A-Za-z0-9_])@([A-Za-z][A-Za-z0-9_]{0,11})(?![A-Za-z0-9_])',
      caseSensitive: false,
    ).allMatches(text);
    for (final mention in mentions) {
      final code = mention.group(1)!.toLowerCase();
      for (final skill in _allSkills) {
        if (skill.code.toLowerCase() != code) continue;
        if (modelId == 'general-mode' ||
            skill.subjectId == _selectedSubject.id) {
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

  String _textForModel(String text, List<ChatAttachment> attachments) {
    final question = text.trim();
    final boundedQuestion = question.length <=
            ChatHistory.maxCurrentQuestionCharacters
        ? question
        : '${question.substring(
            0,
            ChatHistory.maxCurrentQuestionCharacters - 1,
          ).trimRight()}…';
    final sections = <String>[boundedQuestion];
    var remaining = ChatHistory.maxCurrentPromptCharacters -
        boundedQuestion.length;
    for (final attachment in attachments) {
      final extractedText = attachment.textContent?.trim() ?? '';
      if (extractedText.isEmpty) continue;
      if (remaining <= 0) break;
      final header =
          'نص الملف المرفق (${attachment.fileName ?? 'PDF'}):\n';
      final separatorLength = sections.length == 1 ? 0 : 2;
      final available = remaining - separatorLength - header.length;
      if (available <= 0) break;
      final boundedText = extractedText.length <= available
          ? extractedText
          : '${extractedText.substring(
              0,
              available - 1,
            ).trimRight()}…';
      sections.add(
        '$header$boundedText',
      );
      remaining -= separatorLength + header.length + boundedText.length;
    }
    return sections.where((section) => section.isNotEmpty).join('\n\n');
  }

  Future<void> _deleteSession(Map<String, dynamic> session) async {
    final sessionId = session['id'].toString();
    final messages = session['messagesLoaded'] == true
        ? (session['messages'] as List? ?? const <dynamic>[])
        : await AppStorage.loadSessionMessages(sessionId);
    if (identical(_activeChat, session)) {
      _flushStreamResponse();
      _streamGeneration++;
      await _streamSub?.cancel();
      _streamSub = null;
      _responseFlushTimer?.cancel();
      _responseFlushTimer = null;
      _clearStreamTarget();
      _isLoading = false;
    }
    await _cleanupImages(messages);
    if (!mounted) return;
    setState(() {
      _sessions.remove(session);
      if (identical(_activeChat, session)) _activeChat = _newEmptyChat();
    });
    await AppStorage.deleteSession(sessionId);
  }

  Future<void> _clearAllSessions() async {
    _streamGeneration++;
    await _streamSub?.cancel();
    _streamSub = null;
    _responseFlushTimer?.cancel();
    _responseFlushTimer = null;
    _clearStreamTarget();
    _isLoading = false;
    final allMessages = <dynamic>[];
    for (final session in _sessions) {
      allMessages.addAll(
        session['messagesLoaded'] == true
            ? (session['messages'] as List? ?? const <dynamic>[])
            : await AppStorage.loadSessionMessages(session['id'].toString()),
      );
    }
    await _cleanupImages(allMessages);
    if (!mounted) return;
    setState(() {
      _sessions.clear();
      _activeChat = _newEmptyChat();
    });
    await AppStorage.clearSessions();
  }

  void _showEditDialog(String title, String initial, Function(String) onSave) {
    final ctrl = TextEditingController(text: initial);
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title),
          content: TextField(controller: ctrl, maxLines: 2, autofocus: true),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                if (ctrl.text.trim().isNotEmpty) onSave(ctrl.text.trim());
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  void _launchSkill(Skill skill) {
    HapticFeedback.selectionClick();
    _sessionSelectionGeneration++;
    final previousChat = _activeChat;
    if (previousChat != null) unawaited(_unloadSession(previousChat));
    setState(() {
      selectedModel = 'general-mode';
      _activeChat = _newEmptyChat();
    });
    final mention = '@${skill.code} ';
    _controller.value = TextEditingValue(
      text: mention,
      selection: TextSelection.collapsed(offset: mention.length),
    );
  }

  String _currentModePillTitle() {
    return switch (selectedModel) {
      'curriculum-mode' => _selectedSubject.pillTitle,
      'general-mode' => '🌐 العام',
      'debate-mode' => '📖 القاموس السريع',
      'offline-model' => '🧠 ذاكرلي بدون نت',
      _ => _selectedSubject.pillTitle,
    };
  }

  Future<void> _showModeMenu() async {
    final pillContext = _modePillKey.currentContext;
    if (pillContext == null) return;
    final box = pillContext.findRenderObject() as RenderBox;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final position = RelativeRect.fromRect(
      Rect.fromPoints(
        box.localToGlobal(Offset(0, box.size.height + 6), ancestor: overlay),
        box.localToGlobal(
          box.size.bottomRight(const Offset(0, 6)),
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );
    final colorScheme = Theme.of(context).colorScheme;
    final textStyle = TextStyle(
      color: colorScheme.onSurface,
      fontFamily: 'Cairo',
      fontWeight: FontWeight.w600,
      fontSize: 14,
    );

    final selection = await showMenu<String>(
      context: context,
      position: position,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      color: colorScheme.surface,
      items: [
        PopupMenuItem<String>(
          value: 'curriculum-submenu',
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Row(
              children: [
                Text('📚 المنهج', style: textStyle),
                const Spacer(),
                Icon(
                  Icons.chevron_left_rounded,
                  size: 18,
                  color: colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        PopupMenuItem<String>(
          value: 'general-mode',
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Row(
              children: [
                Text('🌐 العام', style: textStyle),
                if (selectedModel == 'general-mode') ...[
                  const Spacer(),
                  Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: colorScheme.primary,
                  ),
                ],
              ],
            ),
          ),
        ),
        PopupMenuItem<String>(
          value: 'debate-mode',
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Row(
              children: [
                Text('📖 القاموس السريع', style: textStyle),
                if (selectedModel == 'debate-mode') ...[
                  const Spacer(),
                  Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: colorScheme.primary,
                  ),
                ],
              ],
            ),
          ),
        ),
        PopupMenuItem<String>(
          value: 'offline-model',
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Row(
              children: [
                Text('🧠 ذاكرلي بدون نت', style: textStyle),
                if (selectedModel == 'offline-model') ...[
                  const Spacer(),
                  Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: colorScheme.primary,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (_pinnedSkills.isNotEmpty) ...[
          const PopupMenuDivider(),
          for (final skill in _pinnedSkills)
            PopupMenuItem<String>(
              value: 'skill:${skill.id}',
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: Row(
                  children: [
                    Text(
                      skill.subject.emoji,
                      style: const TextStyle(fontSize: 16),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        skill.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textStyle,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );

    if (!mounted || selection == null) return;
    HapticFeedback.selectionClick();

    if (selection == 'curriculum-submenu') {
      await _showSubjectsSubMenu();
      return;
    }

    if (selection.startsWith('skill:')) {
      final skillId = selection.substring(6);
      final skill = _pinnedSkills.firstWhere(
        (s) => s.id == skillId,
        orElse: () => _pinnedSkills.first,
      );
      _launchSkill(skill);
      return;
    }

    setState(() {
      selectedModel = selection;
    });
  }

  Future<void> _showSubjectsSubMenu() async {
    final pillContext = _modePillKey.currentContext;
    if (pillContext == null) return;
    final box = pillContext.findRenderObject() as RenderBox;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final position = RelativeRect.fromRect(
      Rect.fromPoints(
        box.localToGlobal(Offset(0, box.size.height + 6), ancestor: overlay),
        box.localToGlobal(
          box.size.bottomRight(const Offset(0, 6)),
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );
    final colorScheme = Theme.of(context).colorScheme;
    final textStyle = TextStyle(
      color: colorScheme.onSurface,
      fontFamily: 'Cairo',
      fontWeight: FontWeight.w600,
      fontSize: 14,
    );

    final chosenSubjectId = await showMenu<String>(
      context: context,
      position: position,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      color: colorScheme.surface,
      items: [
        for (final subject in {
          for (final s in CurriculumSubject.all) s.id: s,
        }.values)
          PopupMenuItem<String>(
            value: subject.id,
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Row(
                children: [
                  Text(subject.displayName, style: textStyle),
                  if (selectedModel == 'curriculum-mode' &&
                      _selectedSubject.id == subject.id) ...[
                    const Spacer(),
                    Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: colorScheme.primary,
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );

    if (!mounted || chosenSubjectId == null) return;
    HapticFeedback.selectionClick();
    setState(() {
      selectedModel = 'curriculum-mode';
      _selectedSubject = CurriculumSubject.byId(chosenSubjectId);
    });
  }

  Future<void> _openSettings() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsPage(
          settings: _settings,
          onThemeChanged: widget.onThemeChanged,
          onLaunchSkill: _launchSkill,
          onClearAll: () {
            unawaited(_clearAllSessions());
          },
        ),
      ),
    );
    widget.onThemeChanged(_settings['isDark'] ?? true);
    await _refreshSkills();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_activeChat == null)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final messages = _activeChat!['messages'] as List;
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        bottom: _isScrolled
            ? PreferredSize(
                preferredSize: const Size.fromHeight(1),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                ),
              )
            : null,
        title: InkWell(
          key: _modePillKey,
          borderRadius: BorderRadius.circular(24),
          onTap: _showModeMenu,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            padding: const EdgeInsetsDirectional.only(
              start: 14,
              end: 10,
              top: 6,
              bottom: 6,
            ),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.4),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    _currentModePillTitle(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colorScheme.onSurface,
                      fontFamily: 'Cairo',
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 20,
                  color: colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'الإعدادات',
            icon: const Icon(Icons.settings_outlined),
            onPressed: _openSettings,
          ),
        ],
      ),
      drawer: ChatDrawer(
        sessions: _sessions,
        activeId: _activeChat!['id'],
        onNewChat: _startNewChat,
        onSelect: _selectSession,
        onPin: (session) {
          setState(() {
            session['pinned'] = session['pinned'] != true;
            AppStorage.sortSessions(_sessions);
          });
          AppStorage.saveSession(session, saveMessages: false);
        },
        onRename: (session) =>
            _showEditDialog('تعديل اسم المحادثة', session['title'], (val) {
          setState(() => session['title'] = val);
          AppStorage.saveSession(session, saveMessages: false);
        }),
        onDelete: (session) => unawaited(_deleteSession(session)),
      ),
      floatingActionButton: (_showScrollBtn && messages.isNotEmpty)
          ? Padding(
              padding: const EdgeInsets.only(bottom: 72),
              child: FloatingActionButton.small(
                shape: const CircleBorder(),
                onPressed: _scrollToBottom,
                child: const Icon(Icons.arrow_downward_rounded),
              ),
            )
          : null,
      body: Column(
        children: [
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: messages.isEmpty
                  ? WelcomeView(
                      key: ValueKey(
                        'welcome-${_activeChat!['id']}-$selectedModel-${_selectedSubject.id}',
                      ),
                      modelType: selectedModel,
                      subject: _selectedSubject,
                      onQuestionSelected: (question) =>
                          _sendMessage(customText: question),
                    )
                  : ListView.builder(
                      key: ValueKey('chat-${_activeChat!['id']}'),
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                      itemCount: messages.length,
                      itemBuilder: (context, idx) => MessageBubble(
                        key: ValueKey(
                          'msg-${_activeChat!['id']}-$idx-${messages[idx]['role']}',
                        ),
                        msg: messages[idx],
                        isLastAi:
                            messages[idx]['role'] == 'ai' &&
                            idx == messages.length - 1,
                        isLoading: _isLoading,
                        fontSize:
                            ((_settings['chatFontSize'] as num?)?.toDouble() ??
                                    16.0)
                                .clamp(13.0, 22.0),
                        onEdit: () {
                          final userIndex = messages[idx]['role'] == 'ai'
                              ? idx - 1
                              : idx;
                          if (userIndex < 0 ||
                              messages[userIndex]['role'] != 'user')
                            return;
                          _showEditDialog(
                            'تعديل السؤال',
                            messages[userIndex]['text'] as String? ?? '',
                            (val) async {
                              try {
                                final oldAttachments =
                                    await _attachmentsFromMessage(
                                      messages[userIndex],
                                    );
                                await _sendMessage(
                                  customText: val,
                                  editIndex: userIndex,
                                  attachments: oldAttachments,
                                );
                              } catch (_) {
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'تعذر فتح المرفقات المحفوظة لتعديل السؤال.',
                                      ),
                                    ),
                                  );
                                }
                              }
                            },
                          );
                        },
                        onRegenerate: () {
                          final userIndex = idx - 1;
                          if (userIndex >= 0 &&
                              messages[userIndex]['role'] == 'user') {
                            unawaited(
                              _regenerateMessage(
                                messages[userIndex],
                                userIndex,
                              ),
                            );
                          }
                        },
                      ),
                    ),
            ),
          ),
          ChatInput(
            key: _chatInputKey,
            controller: _controller,
            isLoading: _isLoading,
            isPreparingMessage: _isPreparingMessage,
            isDebateMode: selectedModel == 'debate-mode',
            isOfflineMode: selectedModel == 'offline-model',
            isOnlineModel:
                selectedModel == 'general-mode' ||
                selectedModel == 'curriculum-mode',
            isGeneralMode: selectedModel == 'general-mode',
            subjectId: _selectedSubject.id,
            skills: _allSkills,
            onSuggestionSelected: (word) => _sendMessage(customText: word),
            onSend: (attachments) => _sendMessage(attachments: attachments),
            onStop: _stopGeneration,
          ),
        ],
      ),
    );
  }
}
