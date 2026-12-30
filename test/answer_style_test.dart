import 'package:arabic_ai_tutor/models/answer_style.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AnswerStyleSettings', () {
    test('defaults keep the previous bilingual behaviour', () {
      const settings = AnswerStyleSettings();
      expect(settings.englishSubjects, ReplyLanguage.englishThenArabic);
      expect(settings.arabicSubjects, ReplyLanguage.followQuestion);
      expect(settings.generalMode, ReplyLanguage.followQuestion);
      expect(settings.explanation, ExplanationStyle.detailed);
    });

    test('round-trips through the settings map', () {
      const settings = AnswerStyleSettings(
        englishSubjects: ReplyLanguage.englishOnly,
        arabicSubjects: ReplyLanguage.arabicOnly,
        generalMode: ReplyLanguage.arabicThenEnglish,
        explanation: ExplanationStyle.quickPoints,
      );

      final restored = AnswerStyleSettings.fromMap(settings.toMap());

      expect(restored.englishSubjects, ReplyLanguage.englishOnly);
      expect(restored.arabicSubjects, ReplyLanguage.arabicOnly);
      expect(restored.generalMode, ReplyLanguage.arabicThenEnglish);
      expect(restored.explanation, ExplanationStyle.quickPoints);
    });

    test('ignores unknown stored values', () {
      final restored = AnswerStyleSettings.fromMap({
        'replyLanguageEnglishSubjects': 'klingon',
        'explanationStyle': 42,
      });

      expect(restored, isA<AnswerStyleSettings>());
      expect(restored.englishSubjects, ReplyLanguage.englishThenArabic);
      expect(restored.explanation, ExplanationStyle.detailed);
    });

    test('language rules follow the chosen language', () {
      const settings = AnswerStyleSettings();

      expect(
        settings.languageRule(englishSubject: true),
        contains('السطر الأول (إنجليزي فقط'),
      );
      expect(
        settings.languageRule(englishSubject: false),
        contains('بنفس لغة سؤال الطالب'),
      );
      expect(
        settings
            .copyWith(englishSubjects: ReplyLanguage.englishOnly)
            .languageRule(englishSubject: true),
        contains('English only'),
      );
      expect(
        settings
            .copyWith(generalMode: ReplyLanguage.arabicOnly)
            .languageRule(englishSubject: true, general: true),
        contains('بالعربية فقط'),
      );
    });

    test('explanation rules change with the chosen style', () {
      const settings = AnswerStyleSettings();

      expect(
        settings.copyWith(explanation: ExplanationStyle.direct).explanationRule,
        contains('سطرين إلى ثلاثة'),
      );
      expect(
        settings
            .copyWith(explanation: ExplanationStyle.detailed)
            .explanationRule,
        contains('عناوين فرعية عريضة'),
      );
      expect(
        settings
            .copyWith(explanation: ExplanationStyle.quickPoints)
            .explanationRule,
        contains('نقاط قصيرة سريعة'),
      );
    });
  });
}
