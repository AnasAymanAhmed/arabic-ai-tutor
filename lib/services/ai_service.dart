import 'dart:convert';
import 'package:google_generative_ai/google_generative_ai.dart';
import '../models/chat_attachment.dart';
import '../models/curriculum.dart';
import '../storage/app_storage.dart';
import 'offline_ai_service.dart';

class AiService {
  static Stream<String> streamResponse({
    required String modelType,
    required String geminiGeneralKey,
    required String geminiCurriculumKey1,
    required String geminiCurriculumKey2,
    required String customInstruction,
    required List<dynamic> history,
    required String userText,
    List<ChatAttachment> attachments = const [],
  }) async* {
    final extra = customInstruction.isNotEmpty ? '\nتعليمات إضافية: $customInstruction' : '';
    final curriculumPrompt = '${AppCurriculum.basePrompt}$extra\nالمنهج:\n${AppCurriculum.arabicData}';
    final generalPrompt = 'أنت مدرس خبير لجميع مواد الصف الأول الثانوي. ادخل في الإجابة مباشرة بدون مقدمات أو خواتيم.$extra';
    final curriculumKeys = _orderedUniqueKeys([
      geminiCurriculumKey1,
      geminiCurriculumKey2,
      geminiGeneralKey,
    ]);
    final generalKeys = _orderedUniqueKeys([
      geminiGeneralKey,
      geminiCurriculumKey1,
      geminiCurriculumKey2,
    ]);

    if (modelType == 'debate-mode') {
      final dictionaryResult = AppCurriculum.dictionaryLookup(userText);
      final isSingleWord = userText.trim().split(RegExp(r'\s+')).length == 1;
      if (isSingleWord) {
        yield dictionaryResult ?? 'غير موجودة في قاموس المنهج.';
        return;
      }
      final modelPath = await OfflineAiService.downloadedModelPath();
      if (modelPath != null) {
        final context = AppCurriculum.relevantContent(userText, maxCharacters: 1600);
        final offlinePrompt = '${AppCurriculum.debatePrompt}$extra\n'
            'استخدم هذا المحتوى المحفوظ فقط:\n$context';
        yield* OfflineAiService.generate(
          modelPath: modelPath,
          systemPrompt: offlinePrompt,
          history: history,
          userText: userText,
        );
        return;
      }

      yield dictionaryResult ?? 'غير موجودة في قاموس المنهج.';
      return;
    }

    if (modelType == 'offline-model') {
      final modelPath = await OfflineAiService.downloadedModelPath();
      if (modelPath != null) {
        final context = AppCurriculum.relevantContent(userText, maxCharacters: 1800);
        final offlinePrompt =
            '${AppCurriculum.basePrompt}$extra\nالمنهج ذو الصلة:\n$context';
        yield* OfflineAiService.generate(
          modelPath: modelPath,
          systemPrompt: offlinePrompt,
          history: history,
          userText: userText,
        );
        return;
      }

      final keywords = userText
          .toLowerCase()
          .split(RegExp(r'[\s،؛,.؟?!]+'))
          .where((word) => word.length > 2)
          .toList();
      final matches = AppCurriculum.arabicData
          .split('\n')
          .where((line) => keywords.any((word) => line.toLowerCase().contains(word)))
          .toSet()
          .join('\n');
      yield matches.isNotEmpty
          ? '📴 **نتيجة البحث المحلي:**\n$matches\n\nلإجابات ذكية دون إنترنت، اربط نموذج Qwen2.5-1.5B-Instruct (.task) من الإعدادات.'
          : '📴 لم أجد كلمة مطابقة في المنهج المحفوظ. اربط نموذج Qwen2.5-1.5B-Instruct (.task) من الإعدادات لإجابات ذكية دون إنترنت.';
      return;
    }

    if (modelType == 'gemini-curriculum' || modelType == 'curriculum-mode') {
      yield* _streamGeminiWithFailover(
        curriculumKeys,
        curriculumPrompt,
        history,
        userText,
        attachments: attachments,
      );
      return;
    }

    if (modelType == 'general-mode') {
      yield* _streamGeminiWithFailover(
        generalKeys,
        generalPrompt,
        history,
        userText,
        attachments: attachments,
      );
      return;
    }
  }

  static List<String> _orderedUniqueKeys(List<String> rawKeys) {
    final seen = <String>{};
    final result = <String>[];
    for (final raw in rawKeys) {
      final resolved = AppStorage.resolveGeminiKey(raw).trim();
      if (resolved.isNotEmpty && seen.add(resolved)) {
        result.add(resolved);
      }
    }
    return result;
  }

  static Stream<String> _streamGeminiWithFailover(
    List<String> keys,
    String sys,
    List<dynamic> history,
    String text, {
    List<ChatAttachment> attachments = const [],
  }) async* {
    if (keys.isEmpty) {
      throw StateError('لا يوجد مفتاح Gemini API صالح. أضف مفتاحًا في الإعدادات.');
    }
    Object? lastError;
    StackTrace? lastStack;
    for (final key in keys) {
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
      }
    }
    if (lastError != null && lastStack != null) {
      Error.throwWithStackTrace(lastError, lastStack);
    }
  }

  static Stream<String> _streamGemini(
    String key,
    String sys,
    List<dynamic> history,
    String text, {
    List<ChatAttachment> attachments = const [],
  }) async* {
    final model = GenerativeModel(model: 'gemini-3.5-flash-lite', apiKey: key, systemInstruction: Content.system(sys));
    final chatHistory = <Content>[];
    for (int i = 0; i < history.length - 1; i++) {
      final m = history[i];
      if (m['role'] == 'user') {
        final parts = _storedUserParts(m);
        final historyText = m['text'] as String? ?? '';
        chatHistory.add(parts.isEmpty || (parts.length == 1 && parts.first is TextPart)
            ? Content.text(historyText)
            : Content.multi(parts));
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
    String full = '';
    await for (final chunk in chat.sendMessageStream(message)) {
      if (chunk.text != null) {
        full += chunk.text!;
        yield full;
      }
    }
  }

  static List<Part> _storedUserParts(Map<String, dynamic> message) {
    final parts = <Part>[];
    final text = message['text'] as String? ?? '';
    if (text.isNotEmpty) parts.add(TextPart(text));
    final images = message['images'];
    if (images is List) {
      for (final image in images) {
        if (image is Map && image['imageBase64'] is String) {
          parts.add(
            DataPart(
              image['imageMimeType'] as String? ?? 'image/jpeg',
              base64Decode(image['imageBase64'] as String),
            ),
          );
        }
      }
    } else if (message['imageBase64'] is String) {
      parts.add(
        DataPart(
          message['imageMimeType'] as String? ?? 'image/jpeg',
          base64Decode(message['imageBase64'] as String),
        ),
      );
    }
    return parts;
  }
}
