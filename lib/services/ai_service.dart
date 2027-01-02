import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:google_generative_ai/google_generative_ai.dart';
import '../models/answer_style.dart';
import '../models/chat_attachment.dart';
import '../models/curriculum.dart';
import '../models/curriculum_subject.dart';
import '../models/skill.dart';
import '../storage/app_storage.dart';
import '../utils/chat_history.dart';
import 'offline_ai_service.dart';

class AiService {
  static const String _missingApiKeyMessage =
      'لم يتم العثور على مفتاح API. يُرجى إدخال مفتاح Gemini API في الإعدادات.';

  static const String _mathScienceSolvingRules =
      'قواعد حل مسائل الرياضيات والعلوم: '
      'تحقق من جميع الحسابات والخطوات بصمت ودقة كاملة قبل كتابة الإجابة. '
      'يُمنع منعًا باتًا كتابة أي تراجع أو تصحيح ذاتي مثل "عفوًا" أو "لنتراجع" أو "آسف أخطأت". '
      'قدّم الحل في خطوات مرتبة وواضحة ومفصولة بمسافات مريحة بنفس لغة السؤال. '
      'اكتب جميع المعادلات والصيغ الرياضية والكيميائية باستخدام صيغة LaTeX القياسية فقط: '
      '\$...\$ للصيغ داخل السطر، و\$\$...\$\$ للمعادلات المستقلة.';

  static const Duration _curriculumPrimaryTimeout = Duration(seconds: 5);

  /// Long pasted material is bounded, never dropped: the head and the tail of
  /// the paste both reach the on-device model.
  static const int offlinePromptLimit = 3000;
  static const int offlinePromptHead = 2500;
  static const int offlinePromptTail = 500;

  static String boundOfflinePrompt(String text) {
    if (text.length <= offlinePromptLimit) return text;
    final head = text.substring(0, offlinePromptHead).trimRight();
    final tail = text.substring(text.length - offlinePromptTail).trimLeft();
    return '$head…$tail';
  }

  static Stream<String> streamResponse({
    required String modelId,
    required String geminiGeneralKey,
    required String geminiCurriculumKey1,
    required String geminiCurriculumKey2,
    required String customInstruction,
    AnswerStyleSettings answerStyle = const AnswerStyleSettings(),
    required List<dynamic> history,
    required String userText,
    String? subjectId,
    Skill? activeSkill,
    List<ChatAttachment> attachments = const [],
  }) async* {
    // 4. Clean offline dictionary-only debate mode (no LLM, no Science paragraphs)
    if (modelId == 'debate-mode') {
      final dictionaryResult = AppCurriculum.dictionaryLookup(userText);
      if (dictionaryResult != null && dictionaryResult.trim().isNotEmpty) {
        yield AppCurriculum.normalizeEscapedNewlines(dictionaryResult);
      } else {
        yield 'غير موجودة في قاموس المنهج.';
      }
      return;
    }

    final extra = customInstruction.trim().isNotEmpty
        ? '\nتعليمات إضافية: ${customInstruction.trim()}'
        : '';
    final generalKey = AppStorage.resolveGeminiKey(geminiGeneralKey).trim();
    final curriculumKey1 = AppStorage.resolveGeminiKey(geminiCurriculumKey1).trim();
    final curriculumKey2 = AppStorage.resolveGeminiKey(geminiCurriculumKey2).trim();

    // 3. Standalone local AI mode with Gemma-3n multimodal vision (no OCR)
    if (modelId == 'offline-model') {
      final modelPath = await OfflineAiService.downloadedModelPath();
      if (modelPath == null) {
        throw StateError(
          'لم يتم العثور على نموذج .task. حدّده من الإعدادات أو ضع ملف Gemma في مجلد التنزيلات.',
        );
      }

      final imageBytes = attachments.map((a) => a.bytes).toList(growable: false);
      var combinedPrompt = userText.trim();

      if (combinedPrompt.isEmpty && imageBytes.isEmpty) {
        yield 'اكتب سؤالك أو أرفق صورة واضحة للبدء.';
        return;
      }

      // Keep long pasted material bounded without inflating the system prompt.
      combinedPrompt = boundOfflinePrompt(combinedPrompt).trim();

      final snippet = await AppStorage.searchCurriculumSnippet(
        combinedPrompt,
        maxCharacters: 160,
      );

      final lastTurnContext = _offlineLastTurnContext(history);
      var offlinePrompt = buildOfflineSystemPrompt(
        answerStyle: answerStyle,
        customInstruction: customInstruction,
        activeSkill: activeSkill,
        hasImages: imageBytes.isNotEmpty,
        snippet: snippet,
      );
      if (lastTurnContext.isNotEmpty) {
        offlinePrompt = '$offlinePrompt\n$lastTurnContext';
      }

      yield* OfflineAiService.generate(
        modelPath: modelPath,
        systemPrompt: offlinePrompt,
        userText: combinedPrompt,
        images: imageBytes,
      );
      return;
    }

    // Check if ALL Gemini API keys are empty
    if (generalKey.isEmpty && curriculumKey1.isEmpty && curriculumKey2.isEmpty) {
      throw StateError(_missingApiKeyMessage);
    }

    final onlineAnswerStyleRules = answerStyle.explanationRule;

    // 5. Skill-governed chat session
    if (activeSkill != null) {
      final skillPrompt =
          '${activeSkill.instructions.trim()}\n'
          '${answerStyle.languageRule(englishSubject: true)}\n'
          '$onlineAnswerStyleRules\n$_mathScienceSolvingRules$extra';
      final skillKeys = _uniqueNonEmpty([generalKey, curriculumKey1, curriculumKey2]);
      yield* _streamGeneralWithFallback(
        primaryKey: generalKey,
        fallbackKeys: _uniqueNonEmpty([curriculumKey1, curriculumKey2]),
        allKeys: skillKeys,
        sys: skillPrompt,
        history: history,
        text: userText,
        attachments: attachments,
      );
      return;
    }

    // 2. Curriculum mode with strict 7-subject isolation & smart key failover
    if (modelId == 'gemini-curriculum' || modelId == 'curriculum-mode') {
      final subject = CurriculumSubject.byId(subjectId);
      final isEnglishCurriculum =
          subject.id == 'english' || subject.id == 'math' || subject.id == 'science';
      final subjectBilingualRule =
          '${answerStyle.languageRule(englishSubject: isEnglishCurriculum)}\n';
      final sqliteBookContent = await AppStorage.getBookContentForSubject(subject.id);
      final isolatedContent = AppCurriculum.contentForSubject(
        subject.id,
        userText,
        bookContentOverride: sqliteBookContent,
      );

      final curriculumPrompt = isolatedContent.isNotEmpty
          ? 'أنت مدرس خبير لمادة ${subject.arabicName} (${subject.label}) للصف الأول الثانوي في المنهج المصري. '
              'ادخل في الإجابة مباشرة بدون مقدمات ترحيبية أو خواتيم إنشائية.\n'
              '$subjectBilingualRule'
              '$onlineAnswerStyleRules\n'
              '$_mathScienceSolvingRules$extra\n'
              'المحتوى المرجعي الخاص بهذه المادة فقط:\n$isolatedContent'
          : 'أنت مدرس خبير لمادة ${subject.arabicName} (${subject.label}) للصف الأول الثانوي (Grade 10) في المنهج المصري. '
              'ادخل في الإجابة مباشرة بدون مقدمات ترحيبية أو خواتيم إنشائية، '
              'وأجب بسلاسة اعتمادًا على المنهج المصري للصف الأول الثانوي لهذه المادة.\n'
              '$subjectBilingualRule'
              '$onlineAnswerStyleRules\n'
              '$_mathScienceSolvingRules$extra';

      yield* _streamCurriculumWithFailover(
        curriculumKey1: curriculumKey1,
        curriculumKey2: curriculumKey2,
        generalKey: generalKey,
        sys: curriculumPrompt,
        history: history,
        text: userText,
        attachments: attachments,
      );
      return;
    }

    // 1. General mode with smart key priority & rate-limit fallback
    if (modelId == 'general-mode') {
      final generalPrompt =
          'أنت مدرس خبير لجميع مواد الصف الأول الثانوي في المنهج المصري. '
          'ادخل في الإجابة مباشرة بدون مقدمات أو خواتيم.\n'
          '${answerStyle.languageRule(englishSubject: true, general: true)}\n'
          '$onlineAnswerStyleRules\n'
          '$_mathScienceSolvingRules$extra';
      yield* _streamGeneralWithFallback(
        primaryKey: generalKey,
        fallbackKeys: _uniqueNonEmpty([curriculumKey1, curriculumKey2]),
        allKeys: _uniqueNonEmpty([generalKey, curriculumKey1, curriculumKey2]),
        sys: generalPrompt,
        history: history,
        text: userText,
        attachments: attachments,
      );
      return;
    }
  }

  /// The on-device system prompt: the offline rules (multiple choice, sentence
  /// completion, the image rule) plus the user's answer-style settings.
  static String buildOfflineSystemPrompt({
    required AnswerStyleSettings answerStyle,
    required String customInstruction,
    Skill? activeSkill,
    bool hasImages = false,
    String snippet = '',
  }) {
    final extra = customInstruction.trim().isNotEmpty
        ? 'تعليمات إضافية: ${customInstruction.trim()}'
        : '';
    final base = [
      if (activeSkill != null && activeSkill.instructions.trim().isNotEmpty)
        'تعليمات المهارة: ${activeSkill.instructions.trim()}',
      'أنت مدرس مساعد. أجب بإيجاز وباللغة نفسها المستخدمة في السؤال.',
      answerStyle.languageRule(englishSubject: true, general: true),
      answerStyle.explanationRule,
      if (extra.isNotEmpty) extra,
      'للاختيار من متعدد: اكتب رقم السؤال والخيار الصحيح فقط، مثل: 1. a) revolves.',
      'لإكمال الجملة أو تصحيحها أو إعادة كتابتها: اكتب رقم السؤال والجملة كاملة بعد الحل، لا الكلمة المعطاة وحدها.',
      'للسؤال النصي العادي: أجب مباشرة بوضوح واختصار.',
      if (hasImages)
        'اقرأ الصورة بدقة، وحافظ على أرقام الأسئلة. حدّد نوع كل سؤال واتبع قاعدته أعلاه؛ لا تضف شرحاً غير مطلوب.',
    ].join('\n');
    return snippet.isEmpty ? base : '$base\nمرجع مختصر:\n$snippet';
  }

  static String _offlineLastTurnContext(List<dynamic> history) {
    final exchanges = <String>[];
    var cursor = history.length;
    while (exchanges.length < ChatHistory.offlineExchanges) {
      var answerIndex = -1;
      for (var index = cursor - 1; index >= 0; index--) {
        final message = history[index];
        if (message is Map && message['role'] == 'ai') {
          // An errored answer breaks the chain: the next turn continues from
          // nothing rather than from a broken exchange.
          if (message['isError'] == true) break;
          answerIndex = index;
          break;
        }
      }
      if (answerIndex < 1) break;
      var questionIndex = -1;
      for (var index = answerIndex - 1; index >= 0; index--) {
        final message = history[index];
        if (message is Map && message['role'] == 'user') {
          questionIndex = index;
          break;
        }
      }
      if (questionIndex < 0) break;
      final question = _boundedOfflineText(
        history[questionIndex],
        ChatHistory.offlineQuestionCharacters,
      );
      final answer = _boundedOfflineText(
        history[answerIndex],
        ChatHistory.offlineAnswerCharacters,
      );
      if (question.isEmpty || answer.isEmpty) break;
      exchanges.insert(0, 'الطالب: $question\nالمساعد: $answer');
      cursor = questionIndex;
    }
    if (exchanges.isEmpty) return '';

    var block = exchanges.join('\n');
    if (block.length > ChatHistory.offlineContextCharacters) {
      block = ChatHistory.trimMiddle(block, ChatHistory.offlineContextCharacters);
    }
    return exchanges.length == 1
        ? 'آخر دور مكتمل في المحادثة:\n$block'
        : 'آخر دورين مكتملين في المحادثة:\n$block';
  }

  static String _boundedOfflineText(dynamic message, int limit) {
    if (message is! Map) return '';
    final value = message['text'];
    final text = value is String ? value.trim() : '';
    return ChatHistory.trimMiddle(text, limit);
  }

  static List<String> _uniqueNonEmpty(List<String> keys) {
    final seen = <String>{};
    final result = <String>[];
    for (final key in keys) {
      final trimmed = key.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) {
        result.add(trimmed);
      }
    }
    return result;
  }

  static bool _isRateLimitError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('429') ||
        msg.contains('rate limit') ||
        msg.contains('rate_limit') ||
        msg.contains('quota') ||
        msg.contains('resource_exhausted') ||
        msg.contains('resource exhausted') ||
        msg.contains('too many requests');
  }

  /// General mode: prioritize geminiGeneralKey.
  /// Only fallback to curriculum keys if primary is empty or hits a rate limit.
  static Stream<String> _streamGeneralWithFallback({
    required String primaryKey,
    required List<String> fallbackKeys,
    required List<String> allKeys,
    required String sys,
    required List<dynamic> history,
    required String text,
    List<ChatAttachment> attachments = const [],
  }) async* {
    if (allKeys.isEmpty) {
      throw StateError(_missingApiKeyMessage);
    }

    final attempts = primaryKey.isNotEmpty
        ? _uniqueNonEmpty([primaryKey, ...fallbackKeys])
        : fallbackKeys;

    Object? lastError;
    StackTrace? lastStack;

    for (var i = 0; i < attempts.length; i++) {
      final key = attempts[i];
      final isPrimary = primaryKey.isNotEmpty && i == 0;
      var yieldedAny = false;
      try {
        await for (final partial in _streamGemini(
          key,
          sys,
          history,
          text,
          attachments: attachments,
        )) {
          yieldedAny = true;
          yield partial;
        }
        return;
      } catch (error, stackTrace) {
        lastError = error;
        lastStack = stackTrace;
        if (yieldedAny) rethrow;
        // Only fallback from primary to curriculum keys on rate limit.
        if (isPrimary && !_isRateLimitError(error)) {
          Error.throwWithStackTrace(error, stackTrace);
        }
        // If already on fallback keys, continue to next fallback on rate limit.
        if (!isPrimary && !_isRateLimitError(error)) {
          Error.throwWithStackTrace(error, stackTrace);
        }
      }
    }

    if (lastError != null && lastStack != null) {
      Error.throwWithStackTrace(lastError, lastStack);
    }
  }

  /// Curriculum mode: prioritize curriculumKey1 (switch to curriculumKey2 after 5s timeout
  /// or rate limit). Only fallback to generalKey if both are empty or hit rate limits.
  static Stream<String> _streamCurriculumWithFailover({
    required String curriculumKey1,
    required String curriculumKey2,
    required String generalKey,
    required String sys,
    required List<dynamic> history,
    required String text,
    List<ChatAttachment> attachments = const [],
  }) async* {
    final orderedCurriculum = _uniqueNonEmpty([curriculumKey1, curriculumKey2]);
    if (orderedCurriculum.isEmpty && generalKey.isEmpty) {
      throw StateError(_missingApiKeyMessage);
    }

    Object? lastError;
    StackTrace? lastStack;
    var curriculumFailedWithLimitOrTimeout = true;

    for (var i = 0; i < orderedCurriculum.length; i++) {
      final key = orderedCurriculum[i];
      final isFirstWithBackup = i == 0 && orderedCurriculum.length > 1;
      var yieldedAny = false;
      try {
        final stream = _streamGemini(
          key,
          sys,
          history,
          text,
          attachments: attachments,
        );
        await for (final partial in isFirstWithBackup
            ? _withFirstChunkTimeout(stream, _curriculumPrimaryTimeout)
            : stream) {
          yieldedAny = true;
          yield partial;
        }
        return;
      } catch (error, stackTrace) {
        lastError = error;
        lastStack = stackTrace;
        if (yieldedAny) rethrow;
        if (error is TimeoutException || _isRateLimitError(error)) {
          curriculumFailedWithLimitOrTimeout = true;
          continue;
        }
        curriculumFailedWithLimitOrTimeout = false;
        Error.throwWithStackTrace(error, stackTrace);
      }
    }

    if (generalKey.isNotEmpty &&
        !orderedCurriculum.contains(generalKey) &&
        curriculumFailedWithLimitOrTimeout) {
      await for (final partial in _streamGemini(
        generalKey,
        sys,
        history,
        text,
        attachments: attachments,
      )) {
        yield partial;
      }
      return;
    }

    if (lastError != null && lastStack != null) {
      Error.throwWithStackTrace(lastError, lastStack);
    }
  }

  /// Applies a timeout ONLY while waiting for the first chunk of a stream.
  static Stream<String> _withFirstChunkTimeout(
    Stream<String> source,
    Duration timeout,
  ) {
    final controller = StreamController<String>();
    StreamSubscription<String>? sub;
    var receivedFirst = false;

    final timer = Timer(timeout, () {
      if (!receivedFirst && !controller.isClosed) {
        sub?.cancel();
        controller.addError(
          TimeoutException('تجاوز المفتاح الأول مهلة الاستجابة (${timeout.inSeconds} ثوانٍ).'),
        );
        controller.close();
      }
    });

    sub = source.listen(
      (event) {
        if (!receivedFirst) {
          receivedFirst = true;
          timer.cancel();
        }
        if (!controller.isClosed) controller.add(event);
      },
      onError: (Object error, StackTrace stackTrace) {
        timer.cancel();
        if (!controller.isClosed) controller.addError(error, stackTrace);
      },
      onDone: () {
        timer.cancel();
        if (!controller.isClosed) controller.close();
      },
    );

    controller.onCancel = () {
      timer.cancel();
      return sub?.cancel();
    };

    return controller.stream;
  }

  static Stream<String> _streamGemini(
    String key,
    String sys,
    List<dynamic> history,
    String text, {
    List<ChatAttachment> attachments = const [],
  }) async* {
    final model = GenerativeModel(
      model: 'gemini-3.5-flash-lite',
      apiKey: key,
      systemInstruction: Content.system(sys),
    );
    final chatHistory = <Content>[];
    for (int i = 0; i < history.length - 1; i++) {
      final m = history[i];
      if (m['role'] == 'user') {
        final parts = await _storedUserParts(m);
        final historyText = m['text'] as String? ?? '';
        chatHistory.add(
          parts.isEmpty || (parts.length == 1 && parts.first is TextPart)
              ? Content.text(historyText)
              : Content.multi(parts),
        );
      } else {
        chatHistory.add(Content.model([TextPart(m['text'] as String? ?? '')]));
      }
    }
    final chat = model.startChat(history: chatHistory);
    final messageParts = <Part>[
      if (text.isNotEmpty) TextPart(text),
      for (final attachment in attachments) DataPart(attachment.mimeType, attachment.bytes),
    ];
    final message = attachments.isEmpty ? Content.text(text) : Content.multi(messageParts);
    await for (final chunk in chat.sendMessageStream(message)) {
      final text = chunk.text;
      if (text != null && text.isNotEmpty) {
        yield text;
      }
    }
  }

  static Future<List<Part>> _storedUserParts(Map<String, dynamic> message) async {
    final parts = <Part>[];
    final text = message['text'] as String? ?? '';
    if (text.isNotEmpty) parts.add(TextPart(text));
    final images = message['images'];
    if (images is List) {
      for (final image in images) {
        if (image is Map && (image['imagePath'] is String || image['imageBase64'] is String)) {
          final bytes = image['imagePath'] is String
              ? await File(image['imagePath'] as String).readAsBytes()
              : base64Decode(image['imageBase64'] as String);
          parts.add(
            DataPart(
              image['imageMimeType'] as String? ?? 'image/jpeg',
              bytes,
            ),
          );
        }
      }
    } else if (message['imagePath'] is String || message['imageBase64'] is String) {
      final bytes = message['imagePath'] is String
          ? await File(message['imagePath'] as String).readAsBytes()
          : base64Decode(message['imageBase64'] as String);
      parts.add(
        DataPart(
          message['imageMimeType'] as String? ?? 'image/jpeg',
          bytes,
        ),
      );
    }
    return parts;
  }
}
