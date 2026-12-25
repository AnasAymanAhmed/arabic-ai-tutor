import 'dart:convert';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:http/http.dart' as http;
import 'curriculum.dart';

class AiService {
  static Stream<String> streamResponse({
    required String modelType,
    required String geminiKey,
    required String groqKey,
    required String customInstruction,
    required List<dynamic> history,
    required String userText,
  }) async* {
    final extra = customInstruction.isNotEmpty ? '\nتعليمات إضافية: $customInstruction' : '';
    final curriculumPrompt = '${AppCurriculum.basePrompt}$extra\nالمنهج:\n${AppCurriculum.arabicData}';
    final generalPrompt = 'أنت مدرس خبير لجميع مواد الصف الأول الثانوي. ادخل في الإجابة مباشرة بدون مقدمات أو خواتيم.$extra';

    if (modelType == 'offline-model') {
      final matches = AppCurriculum.arabicData.split('\n').where((l) => l.contains(userText)).join('\n');
      yield matches.isNotEmpty ? '📴 **نتيجة بدون نت:**\n$matches' : '📴 لم أجد هذه الكلمة في الجزء المحفوظ من المنهج.';
      return;
    }

    if (modelType == 'gemini-curriculum') {
      yield* _streamGemini(geminiKey, curriculumPrompt, history, userText);
      return;
    }

    if (modelType == 'groq-curriculum') {
      yield* _streamGroq(groqKey, curriculumPrompt, history, userText);
      return;
    }

    if (modelType == 'general-dual') {
      String groqAnswer = '';
      await for (final chunk in _streamGroq(groqKey, generalPrompt, history, userText)) {
        groqAnswer = chunk;
        yield '🚀 **إجابة Groq:**\n$groqAnswer';
      }
      yield '🚀 **إجابة Groq:**\n$groqAnswer\n\n---\n⏳ *جاري المراجعة بواسطة Gemini...*';

      final reviewPrompt = 'راجع إجابة المساعد التالي على سؤال الطالب. إذا كانت صحيحة وكاملة اكتب فقط: "✅ مراجعة Gemini: الإجابة دقيقة وكاملة." أما إذا كان بها خطأ أو نقص فاكتب التصحيح أو الإضافة باختصار مباشر.\n\nسؤال الطالب: $userText\n\nإجابة المساعد:\n$groqAnswer';
      await for (final revChunk in _streamGemini(geminiKey, generalPrompt, [], reviewPrompt)) {
        yield '🚀 **إجابة Groq:**\n$groqAnswer\n\n---\n✨ **مراجعة Gemini:**\n$revChunk';
      }
    }
  }

  static Stream<String> _streamGemini(String key, String sys, List<dynamic> history, String text) async* {
    final model = GenerativeModel(model: 'gemini-3.5-flash-lite', apiKey: key, systemInstruction: Content.system(sys));
    final chatHistory = <Content>[];
    for (int i = 0; i < history.length - 1; i++) {
      final m = history[i];
      chatHistory.add(m['role'] == 'user' ? Content.text(m['text']) : Content.model([TextPart(m['text'])]));
    }
    final chat = model.startChat(history: chatHistory);
    String full = '';
    await for (final chunk in chat.sendMessageStream(Content.text(text))) {
      if (chunk.text != null) {
        full += chunk.text!;
        yield full;
      }
    }
  }

  static Stream<String> _streamGroq(String key, String sys, List<dynamic> history, String text) async* {
    final msgs = <Map<String, String>>[
      {'role': 'system', 'content': sys},
      for (final m in history) {'role': m['role'] == 'user' ? 'user' : 'assistant', 'content': m['text']},
      if (history.isEmpty) {'role': 'user', 'content': text},
    ];
    final uri = Uri.https(['api', 'groq', 'com'].join('.'), '/openai/v1/chat/completions');
    final req = http.Request('POST', uri)
      ..headers.addAll({'Authorization': 'Bearer $key', 'Content-Type': 'application/json'})
      ..body = jsonEncode({'model': 'llama-3.3-70b-versatile', 'messages': msgs, 'stream': true});

    final res = await req.send();
    if (res.statusCode != 200) {
      yield 'خطأ من Groq (${res.statusCode}): تأكد من المفتاح والإنترنت.';
      return;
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
 'dart:convert';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:http/http.dart' as http;
import 'curriculum.dart';

class AiService {
  static Stream<String> streamResponse({
    required String modelType,
    required String geminiKey,
    required String groqKey,
    required String customInstruction,
    required List<dynamic> history,
    required String userText,
  }) async* {
    final sysPrompt = '${AppCurriculum.basePrompt} '
        '${customInstruction.isNotEmpty ? "تعليمات الطالب الإضافية: $customInstruction. " : ""}'
        '\nالمنهج:\n${AppCurriculum.arabicData}';

    if (modelType == 'offline-model') {
      final matches = AppCurriculum.arabicData
          .split('\n')
          .where((l) => l.contains(userText))
          .join('\n');
      yield matches.isNotEmpty
          ? '📴 **نتيجة البحث بدون نت:**\n$matches'
          : '📴 لم أجد هذه الكلمة في الجزء المحفوظ حاليًا من المنهج.';
      return;
    }

    if (modelType == 'gemini-3.5-flash-lite') {
      final model = GenerativeModel(
        model: 'gemini-3.5-flash-lite',
        apiKey: geminiKey,
        systemInstruction: Content.system(sysPrompt),
      );
      final chatHistory = <Content>[];
      for (int i = 0; i < history.length - 1; i++) {
        final m = history[i];
        chatHistory.add(m['role'] == 'user'
            ? Content.text(m['text'])
            : Content.model([TextPart(m['text'])]));
      }
      final chat = model.startChat(history: chatHistory);
      final stream = chat.sendMessageStream(Content.text(userText));
      String full = '';
      await for (final chunk in stream) {
        if (chunk.text != null) {
          full += chunk.text!;
          yield full;
        }
      }
      return;
    }

    if (modelType == 'groq-llama') {
      final msgs = <Map<String, String>>[
        {'role': 'system', 'content': sysPrompt},
        for (final m in history)
          {'role': m['role'] == 'user' ? 'user' : 'assistant', 'content': m['text']},
      ];
      final groqUri = Uri.https('api.' + 'groq.com', '/openai/v1/chat/completions');
      final req = http.Request('POST', groqUri)
        ..headers.addAll({
          'Authorization': 'Bearer $groqKey',
          'Content-Type': 'application/json',
        })
        ..body = jsonEncode({
          'model': 'llama-3.3-70b-versatile',
          'messages': msgs,
          'stream': true,
        });

      final res = await req.send();
      if (res.statusCode != 200) {
        yield 'خطأ من Groq (${res.statusCode}): تأكد من المفتاح والإنترنت.';
        return;
      }
      String full = '';
      await for (final line in res.stream.transform(utf8.decoder).transform(const LineSplitter())) {
        if (line.startsWith('data: ') && line != 'data: [DONE]') {
          try {
            final data = jsonDecode(line.substring(6));
            final delta = data['choices'][0]['delta']['content'];
            if (delta != null) {
              full += delta;
              yield full;
            }
          } catch (_) {}
        }
      }
    }
  }
}
