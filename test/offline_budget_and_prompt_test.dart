import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/models/answer_style.dart';
import 'package:arabic_ai_tutor/services/ai_service.dart';
import 'package:arabic_ai_tutor/services/offline_ai_service.dart';

void main() {
  group('offline response budget', () {
    test('does not depend on the length of the user text', () {
      final short = OfflineAiService.sessionTokensFor('prompt', 'hi');
      final medium = OfflineAiService.sessionTokensFor('prompt', 'x' * 900);
      final long = OfflineAiService.sessionTokensFor('prompt', 'x' * 2800);
      expect(short, medium);
      expect(medium, long);
    });

    test('leaves room for a 2048-token reply on top of the prompt', () {
      final budget = OfflineAiService.sessionTokensFor('p' * 4000, 'u' * 200);
      expect(budget, greaterThanOrEqualTo(2048 + 2048));
      expect(budget % 1024, 0);
      expect(budget, lessThanOrEqualTo(8192));
    });

    test('a very long prompt is clamped to the hard ceiling', () {
      expect(OfflineAiService.sessionTokensFor('p' * 200000, ''), 8192);
    });
  });

  group('cold start timeout', () {
    tearDown(() => OfflineAiService.debugSetInstalledModel(null, null));

    test('a model that was never installed gets 120 seconds', () {
      OfflineAiService.debugSetInstalledModel(null, null);
      expect(
        OfflineAiService.loadTimeoutFor('/models/gemma.task'),
        const Duration(seconds: 120),
      );
    });

    test('a warm load keeps 45 seconds', () {
      OfflineAiService.debugSetInstalledModel('id-1', '/models/gemma.task');
      expect(
        OfflineAiService.loadTimeoutFor('/models/gemma.task'),
        const Duration(seconds: 45),
      );
      expect(OfflineAiService.operationTimeout, const Duration(seconds: 45));
    });

    test('a different model path is cold again', () {
      OfflineAiService.debugSetInstalledModel('id-1', '/models/other.task');
      expect(
        OfflineAiService.loadTimeoutFor('/models/gemma.task'),
        const Duration(seconds: 120),
      );
    });
  });

  group('offline prompt', () {
    test('carries the explanation rule and the custom instruction', () {
      final prompt = AiService.buildOfflineSystemPrompt(
        answerStyle: const AnswerStyleSettings(
          generalMode: ReplyLanguage.arabicOnly,
          explanation: ExplanationStyle.detailed,
        ),
        customInstruction: 'اكتب الحل بالخطوات',
      );
      expect(prompt, contains('أسلوب الإجابة'));
      expect(prompt, contains('تعليمات إضافية: اكتب الحل بالخطوات'));
      expect(prompt, contains('بالعربية فقط'));
    });

    test('keeps every offline rule', () {
      final prompt = AiService.buildOfflineSystemPrompt(
        answerStyle: const AnswerStyleSettings(),
        customInstruction: '',
        hasImages: true,
        snippet: 'مرجع',
      );
      expect(prompt, contains('أنت مدرس مساعد'));
      expect(prompt, contains('للاختيار من متعدد'));
      expect(prompt, contains('لإكمال الجملة أو تصحيحها أو إعادة كتابتها'));
      expect(prompt, contains('للسؤال النصي العادي'));
      expect(prompt, contains('اقرأ الصورة بدقة'));
      expect(prompt, contains('مرجع مختصر'));
      expect(prompt, isNot(contains('تعليمات إضافية')));
    });

    test('the image rule stays out when no image is attached', () {
      final prompt = AiService.buildOfflineSystemPrompt(
        answerStyle: const AnswerStyleSettings(),
        customInstruction: '',
      );
      expect(prompt, isNot(contains('اقرأ الصورة بدقة')));
    });
  });

  group('long pasted text', () {
    test('3000 characters are kept unchanged', () {
      final text = 'a' * 3000;
      expect(AiService.boundOfflinePrompt(text), text);
    });

    test('5000 characters become 2500 + ellipsis + 500', () {
      final text = '${'h' * 2500}${'m' * 2000}${'t' * 500}';
      final bounded = AiService.boundOfflinePrompt(text);
      expect(bounded.length, 2500 + 1 + 500);
      expect(bounded.startsWith('h' * 2500), isTrue);
      expect(bounded, contains('…'));
      expect(bounded.endsWith('t' * 500), isTrue);
      expect(bounded, isNot(contains('m')));
    });
  });
}
