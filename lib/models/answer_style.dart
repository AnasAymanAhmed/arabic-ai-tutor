import 'package:flutter/foundation.dart';

/// لغة الرد لكل مجموعة مواد، تُختار من الإعدادات بدل ما تكون ثابتة في الكود.
enum ReplyLanguage {
  followQuestion('حسب لغة السؤال'),
  arabicOnly('عربي فقط'),
  englishOnly('إنجليزي فقط'),
  arabicThenEnglish('عربي ثم إنجليزي'),
  englishThenArabic('إنجليزي ثم عربي');

  const ReplyLanguage(this.label);

  final String label;

  static ReplyLanguage fromName(Object? value, ReplyLanguage fallback) {
    if (value is! String) return fallback;
    for (final item in values) {
      if (item.name == value) return item;
    }
    return fallback;
  }
}

/// أسلوب الشرح: مختصر، مفصّل خطوة بخطوة، أو نقاط سريعة.
enum ExplanationStyle {
  direct('مباشر ومختصر'),
  detailed('شرح مفصّل خطوة بخطوة'),
  quickPoints('نقاط سريعة');

  const ExplanationStyle(this.label);

  final String label;

  static ExplanationStyle fromName(Object? value, ExplanationStyle fallback) {
    if (value is! String) return fallback;
    for (final item in values) {
      if (item.name == value) return item;
    }
    return fallback;
  }
}

@immutable
class AnswerStyleSettings {
  /// مواد المنهج الإنجليزي: English / Math / Science / Computer.
  final ReplyLanguage englishSubjects;

  /// المواد العربية: عربي / تاريخ / فلسفة.
  final ReplyLanguage arabicSubjects;

  /// الوضع العام (بدون مادة).
  final ReplyLanguage generalMode;

  final ExplanationStyle explanation;

  const AnswerStyleSettings({
    this.englishSubjects = ReplyLanguage.englishThenArabic,
    this.arabicSubjects = ReplyLanguage.followQuestion,
    this.generalMode = ReplyLanguage.followQuestion,
    this.explanation = ExplanationStyle.detailed,
  });

  factory AnswerStyleSettings.fromMap(Map<String, dynamic> settings) {
    return AnswerStyleSettings(
      englishSubjects: ReplyLanguage.fromName(
        settings['replyLanguageEnglishSubjects'],
        ReplyLanguage.englishThenArabic,
      ),
      arabicSubjects: ReplyLanguage.fromName(
        settings['replyLanguageArabicSubjects'],
        ReplyLanguage.followQuestion,
      ),
      generalMode: ReplyLanguage.fromName(
        settings['replyLanguageGeneral'],
        ReplyLanguage.followQuestion,
      ),
      explanation: ExplanationStyle.fromName(
        settings['explanationStyle'],
        ExplanationStyle.detailed,
      ),
    );
  }

  Map<String, dynamic> toMap() => {
    'replyLanguageEnglishSubjects': englishSubjects.name,
    'replyLanguageArabicSubjects': arabicSubjects.name,
    'replyLanguageGeneral': generalMode.name,
    'explanationStyle': explanation.name,
  };

  AnswerStyleSettings copyWith({
    ReplyLanguage? englishSubjects,
    ReplyLanguage? arabicSubjects,
    ReplyLanguage? generalMode,
    ExplanationStyle? explanation,
  }) {
    return AnswerStyleSettings(
      englishSubjects: englishSubjects ?? this.englishSubjects,
      arabicSubjects: arabicSubjects ?? this.arabicSubjects,
      generalMode: generalMode ?? this.generalMode,
      explanation: explanation ?? this.explanation,
    );
  }

  /// قواعد اللغة التي تُمرَّر للموديل حسب وضع الشات.
  String languageRule({required bool englishSubject, bool general = false}) {
    final language = general
        ? generalMode
        : (englishSubject ? englishSubjects : arabicSubjects);
    return switch (language) {
      ReplyLanguage.followQuestion =>
        'قاعدة اللغة: اكتب الرد بنفس لغة سؤال الطالب فقط، وممنوع خلط اللغتين '
            'في نفس السطر أو السطر الذي يليه.',
      ReplyLanguage.arabicOnly =>
        'قاعدة اللغة: اكتب الرد بالعربية فقط مهما كانت لغة السؤال.',
      ReplyLanguage.englishOnly =>
        'قاعدة اللغة: Write the whole answer in English only, even when the '
            'question is in Arabic.',
      ReplyLanguage.arabicThenEnglish =>
        'قاعدة اللغة (مهمة جدًا): لكل نقطة اكتب السطر الأول بالعربية فقط، '
            'ثم سطرًا تحته مباشرة بالإنجليزية فقط، واترك سطرًا فارغًا بين كل نقطة '
            'والتي تليها. ممنوع خلط اللغتين في نفس السطر.',
      ReplyLanguage.englishThenArabic =>
        'قاعدة الإجابة ثنائية اللغة (مهم جدًا): يُمنع خلط الإنجليزي والعربي في نفس '
            'السطر تمامًا. التزم بهذا القالب النظيف لكل نقطة:\n'
            '- السطر الأول (إنجليزي فقط - من اليسار لليمين): رقم السؤال والإجابة '
            'الصحيحة فقط بخط عريض (مثال: **1. wants**).\n'
            '- السطر الثاني (عربي فقط تحته مباشرة): شرح السبب بجملة عربية قصيرة '
            'وواضحة.\n'
            '- اترك سطرًا فارغًا بين كل سؤال والذي يليه.',
    };
  }

  String get explanationRule => switch (explanation) {
    ExplanationStyle.direct =>
      'أسلوب الإجابة: ابدأ دائمًا بالإجابة الأساسية المباشرة في سطر واحد بخط عريض '
          '(**...**)، ثم سطرين إلى ثلاثة أسطر شرح فقط عند الحاجة. بدون مقدمات '
          'ترحيبية أو خواتيم إنشائية.',
    ExplanationStyle.detailed =>
      'أسلوب الإجابة: ابدأ دائمًا بجملة أولى موجزة تحتوي على **الإجابة الأساسية '
          'المباشرة بخط عريض (**...**)**، ثم اتبعها بنقاط منظمة بعناوين فرعية '
          'عريضة، واشرح سبب كل خطوة.',
    ExplanationStyle.quickPoints =>
      'أسلوب الإجابة: نقاط قصيرة سريعة، كل نقطة سطر واحد فقط، بدون مقدمات '
          'وبدون خواتيم إنشائية.',
  };
}
