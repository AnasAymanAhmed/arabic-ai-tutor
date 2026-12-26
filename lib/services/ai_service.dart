import 'dart:convert';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:http/http.dart' as http;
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
    required String groqKey,
    required String customInstruction,
    required List<dynamic> history,
    required String userText,
    List<ChatAttachment> attachments = const [],
  }) async* {
    final curriculumKey = geminiCurriculumKey1.trim().isNotEmpty
        ? geminiCurriculumKey1
        : geminiCurriculumKey2.trim().isNotEmpty
            ? geminiCurriculumKey2
            : geminiGeneralKey;
    final effectiveGeneralKey = AppStorage.resolveGeminiKey(geminiGeneralKey);
    final effectiveCurriculumKey = AppStorage.resolveGeminiKey(curriculumKey);
    final effectiveGroqKey = AppStorage.resolveGroqKey(groqKey);
    final extra = customInstruction.isNotEmpty ? '\nتعليمات إضافية: $customInstruction' : '';
    final curriculumPrompt = '${AppCurriculum.basePrompt}$extra\nالمنهج:\n${AppCurriculum.arabicData}';
    final generalPrompt = 'أنت مدرس خبير لجميع مواد الصف الأول الثانوي. ادخل في الإجابة مباشرة بدون مقدمات أو خواتيم.$extra';

    if (modelType == 'debate-mode') {
      final dictionaryResult = AppCurriculum.dictionaryLookup(userText);
      final isSingleWord = userText.trim().split(RegExp(r'\s+')).length == 1;
      if (isSingleWord) {
        yield dictionaryResult ?? 'غير موجودة في قاموس المنهج.';
        return;
      }
      final modelPath = await OfflineAiService.downloadedModelPath();
      if (modelPath != null) {
        final context = AppCurriculum.relevantContent(userText);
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
        final offlinePrompt =
            '${AppCurriculum.basePrompt}$extra\nالمنهج:\n${AppCurriculum.arabicData}';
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
          ? '📴 **نتيجة البحث المحلي:**\n$matches\n\nلإجابات ذكية دون إنترنت، نزّل نموذج 1 GB من الإعدادات.'
          : '📴 لم أجد كلمة مطابقة في المنهج المحفوظ. نزّل نموذج 1 GB من الإعدادات لإجابات ذكية دون إنترنت.';
      return;
    }

    if (modelType == 'gemini-curriculum') {
      yield* _streamGemini(
        effectiveCurriculumKey,
        curriculumPrompt,
        history,
        userText,
        attachments: attachments,
      );
      return;
    }

    if (modelType == 'curriculum-mode') {
      yield* _streamGemini(
        effectiveCurriculumKey,
        curriculumPrompt,
        history,
        userText,
        attachments: attachments,
      );
      return;
    }

    if (modelType == 'general-mode') {
      yield* _streamGemini(
        effectiveGeneralKey,
        generalPrompt,
        history,
        userText,
        attachments: attachments,
      );
      return;
    }

    if (modelType == 'groq-curriculum') {
      yield* _streamGroq(effectiveGroqKey, curriculumPrompt, history, userText);
      return;
    }

    if (modelType == 'general-dual') {
      String groqAnswer = '';
      await for (final chunk in _streamGroq(effectiveGroqKey, generalPrompt, history, userText)) {
        groqAnswer = chunk;
        yield '🚀 **إجابة Groq:**\n$groqAnswer';
      }
      yield '🚀 **إجابة Groq:**\n$groqAnswer\n\n---\n⏳ *جاري المراجعة بواسطة Gemini...*';

      final reviewPrompt = 'راجع إجابة المساعد التالي على سؤال الطالب. إذا كانت صحيحة وكاملة اكتب فقط: "✅ مراجعة Gemini: الإجابة دقيقة وكاملة." أما إذا كان بها خطأ أو نقص فاكتب التصحيح أو الإضافة باختصار مباشر.\n\nسؤال الطالب: $userText\n\nإجابة المساعد:\n$groqAnswer';
      await for (final revChunk in _streamGemini(effectiveGeneralKey, generalPrompt, [], reviewPrompt)) {
        yield '🚀 **إجابة Groq:**\n$groqAnswer\n\n---\n✨ **مراجعة Gemini:**\n$revChunk';
      }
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

  static Stream<String> _streamGroq(String key, String sys, List<dynamic> history, String text) async* {
    final msgs = <Map<String, String>>[
      {'role': 'system', 'content': sys},
      for (final m in history) {'role': m['role'] == 'user' ? 'user' : 'assistant', 'content': m['text']},
      {'role': 'user', 'content': text},
    ];
    final uri = Uri.https(['api', 'groq', 'com'].join('.'), '/openai/v1/chat/completions');
    final req = http.Request('POST', uri)
      ..headers.addAll({'Authorization': 'Bearer $key', 'Content-Type': 'application/json'})
      ..body = jsonEncode({'model': 'openai/gpt-oss-120b', 'messages': msgs, 'stream': true});

    final res = await req.send();
    if (res.statusCode != 200) {
      final body = await res.stream.bytesToString();
      var errorMessage = '';
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map<String, dynamic>) {
          final error = decoded['error'];
          if (error is Map<String, dynamic>) {
            final message = error['message'];
            if (message is String) errorMessage = message.trim();
          }
        }
      } on FormatException {
        // Keep the response body available when Groq does not return JSON.
      }
      if (errorMessage.isEmpty) {
        errorMessage = body.trim().isNotEmpty ? body.trim() : 'لم تُرفق تفاصيل';
      }
      throw FormatException('خطأ من Groq (${res.statusCode}): $errorMessage');
    }
    String full = '';
    await for (final line in res.stream.transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.startsWith('data: ') && line != 'data: [DONE]') {
        try {
          final delta = jsonDecode(line.substring(6))['choices'][0]['delta']['content'];
          if (delta != null) {
            full += delta;
            yield full;
          }
        } catch (_) {}
      }
    }
  }
}
