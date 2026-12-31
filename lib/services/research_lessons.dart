import '../storage/app_storage.dart';

/// Engine 5's episodic memory: the recurring audit lessons of previous runs,
/// persisted in `AppStorage` and re-injected into the Engine 2 and Engine 3
/// prompts so the pipeline stops repeating the same defects.
class ResearchLessons {
  const ResearchLessons([this.lessons = const []]);

  static const int maxLessons = 15;

  final List<String> lessons;

  bool get isEmpty => lessons.isEmpty;

  static Future<ResearchLessons> load() async {
    try {
      return ResearchLessons(await AppStorage.loadResearchEpisodicLessons());
    } on Object {
      return const ResearchLessons();
    }
  }

  /// Merges [learned] with the stored lessons, de-duplicates and keeps only the
  /// most recent [maxLessons] entries.
  Future<ResearchLessons> remember(Iterable<String> learned) async {
    final merged = merge(lessons, learned);
    try {
      await AppStorage.saveResearchEpisodicLessons(merged);
    } on Object {
      // A storage failure must never break a finished research run.
    }
    return ResearchLessons(merged);
  }

  static List<String> merge(
    Iterable<String> existing,
    Iterable<String> learned,
  ) {
    final values = <String>[...existing];
    for (final raw in learned) {
      final lesson = normalise(raw);
      if (lesson.isEmpty) continue;
      values.removeWhere(
        (candidate) => candidate.toLowerCase() == lesson.toLowerCase(),
      );
      values.add(lesson);
    }
    if (values.length <= maxLessons) return values;
    return values.sublist(values.length - maxLessons);
  }

  static String normalise(String raw) =>
      raw.replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Context block injected into the Engine 2 / Engine 3 system prompts.
  String promptBlock({required bool isEnglish}) {
    if (isEmpty) return '';
    return isEnglish
        ? 'EPISODIC AUDIT MEMORY — defects found by the verification engine in '
              'previous runs. Avoid all of them in this draft:\n'
              '${[for (final lesson in lessons) '- $lesson'].join('\n')}'
        : 'ذاكرة التدقيق العرضية — عيوب رصدها محرك التحقق في جولات سابقة. تجنّب '
              'كل واحد منها في هذه المسودة:\n'
              '${[for (final lesson in lessons) '- $lesson'].join('\n')}';
  }

  /// Extracts the compact, reusable lessons from one finished audit.
  static List<String> derive({
    required bool isEnglish,
    List<String> undefinedSymbols = const [],
    List<String> orphanCitations = const [],
    int unsupportedCitations = 0,
    int offDomainDiscarded = 0,
    bool missingObserved = false,
    bool missingSeed = false,
    int latexIssues = 0,
    List<String> criticObjections = const [],
  }) {
    final lessons = <String>[];
    if (undefinedSymbols.isNotEmpty) {
      lessons.add(
        isEnglish
            ? 'Define every symbol the first time it appears; these were used '
                  'but never defined: ${undefinedSymbols.take(6).join(', ')}.'
            : 'عرّف كل رمز عند أول ظهور له؛ هذه رموز استُخدمت دون تعريف: '
                  '${undefinedSymbols.take(6).join('، ')}.',
      );
    }
    if (orphanCitations.isNotEmpty) {
      lessons.add(
        isEnglish
            ? 'Only cite verified bibliography markers; these had no matching '
                  'source: ${orphanCitations.take(6).join(', ')}.'
            : 'استشهد فقط بأرقام المراجع الموثقة؛ هذه بلا مصدر مطابق: '
                  '${orphanCitations.take(6).join('، ')}.',
      );
    }
    if (unsupportedCitations > 0) {
      lessons.add(
        isEnglish
            ? 'Attach a source marker to every empirical claim '
                  '($unsupportedCitations claim(s) had none).'
            : 'أرفق رقم مصدر بكل ادعاء تجريبي '
                  '($unsupportedCitations ادعاءً بلا مصدر).',
      );
    }
    if (offDomainDiscarded > 0) {
      lessons.add(
        isEnglish
            ? 'Never bring in out-of-domain sources: $offDomainDiscarded '
                  'clinical/foreign-domain hits were rejected by the domain '
                  'filter.'
            : 'لا تُدخل مصادر خارج التخصص: رُفض $offDomainDiscarded مصدرًا '
                  'طبيًا/خارج المجال عبر مرشح التخصص.',
      );
    }
    if (missingObserved) {
      lessons.add(
        isEnglish
            ? 'The PyMC/Python block must pass `observed=` to the likelihood; '
                  'a prior-only model is not a fit.'
            : 'يجب تمرير `observed=` إلى دالة الإمكان في كتلة PyMC/Python؛ '
                  'النموذج الذي بلا observed ليس ملاءمة.',
      );
    }
    if (missingSeed) {
      lessons.add(
        isEnglish
            ? 'Every simulation must pin SEED = 42 and print its metrics.'
            : 'كل محاكاة يجب أن تثبّت SEED = 42 وتطبع مقاييسها.',
      );
    }
    if (latexIssues > 0) {
      lessons.add(
        isEnglish
            ? 'Balance every LaTeX brace and \\begin/\\end pair '
                  '($latexIssues issue(s) detected).'
            : 'وازِن كل قوس LaTeX وكل زوج \\begin/\\end '
                  '($latexIssues خللًا مرصودًا).',
      );
    }
    for (final objection in criticObjections.take(3)) {
      lessons.add(
        isEnglish
            ? 'Skeptical reviewer objection: ${normalise(objection)}'
            : 'اعتراض المراجع المتشكك: ${normalise(objection)}',
      );
    }
    return [
      for (final lesson in lessons)
        if (lesson.trim().isNotEmpty) lesson.trim(),
    ];
  }
}
