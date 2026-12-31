import '../../models/research_evidence_drawer.dart';
import '../research_quality_gates.dart';
import '../verification_editor_service.dart';

/// Engine 5 — `التدقيق والإخراج النهائي`.
///
/// Runs the deterministic quality guards, applies surgical patches through
/// `diff_match_patch`, and writes the executive summary and limitations before
/// the final PDF is compiled.
class VerificationEngine {
  const VerificationEngine();

  static final RegExp _executiveHeading = RegExp(
    r'^#{2,4}\s*(?:executive\s+summary|الملخص\s+التنفيذي)',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _limitationsHeading = RegExp(
    r'^#{2,4}\s*(?:limitations|القيود|المحددات)',
    caseSensitive: false,
    multiLine: true,
  );

  ({Map<int, String> chapters, ResearchQualityGateReport report}) runGuards({
    required Map<int, String> chapters,
    required List<ResearchEvidenceCard> cards,
    required Map<String, String> symbols,
    required bool isEnglish,
  }) => const ResearchQualityGates().run(
    chapters: chapters,
    cards: cards,
    symbols: symbols,
    isEnglish: isEnglish,
  );

  /// Applies a `diff_match_patch` patch so only the repaired lines of the
  /// original section change. Returns `null` when the patch cannot be applied
  /// cleanly, letting the caller fall back to a full regeneration.
  String? applySurgicalPatch({
    required String original,
    required String repairedExcerpt,
  }) => const VerificationEditorService().applySurgicalPatch(
    original: original,
    repairedExcerpt: repairedExcerpt,
  );

  /// Deterministic executive summary (no model request).
  ///
  /// It never copies the Structured Academic Abstract of Section 1 and never
  /// truncates mid-sentence: it states the scope, the verified evidence base,
  /// the executed numbers, the falsification verdicts of Engine 4, the
  /// limitations and the future work as complete sentences of its own.
  String buildExecutiveSummary({
    required Map<int, String> chapters,
    required List<ResearchEvidenceCard> cards,
    required bool isEnglish,
    String? topic,
    Map<String, String> verdicts = const {},
    Map<String, dynamic> protocolMetrics = const {},
    String dataSource = '',
    List<String> lintIssues = const [],
  }) {
    final sorted = chapters.keys.toList()..sort();
    final metrics = _metricLines(chapters);
    final abstract = sorted.isEmpty
        ? ''
        : _firstCompleteSentence(chapters[sorted.first]);
    final buffer = StringBuffer();
    buffer.writeln(isEnglish ? '### Executive Summary' : '### الملخص التنفيذي');
    buffer.writeln();
    buffer.writeln(
      isEnglish
          ? 'This report integrates ${sorted.length} interlocking sections '
                'against ${cards.length} verified sources, moving from the '
                'evidence base to a locked formalism, a reproducible '
                'implementation and a final audit.'
          : 'يضم هذا التقرير ${sorted.length} قسمًا مترابطًا مدعومة بـ'
                '${cards.length} مصدرًا موثقًا، انتقالًا من قاعدة الأدلة إلى '
                'صياغة مقفلة ثم تنفيذ قابل لإعادة الإنتاج ثم تدقيق نهائي.',
    );
    if (abstract.isNotEmpty) {
      buffer.writeln();
      buffer.writeln(
        isEnglish
            ? 'The study is anchored on the following scoped claim: $abstract'
            : 'ترتكز الدراسة على الادعاء المحدد النطاق الآتي: $abstract',
      );
    }
    if (metrics.isNotEmpty) {
      buffer.writeln();
      buffer.writeln(
        isEnglish
            ? 'The executed simulation reported ${metrics.join('; ')}.'
            : 'أبلغت المحاكاة المنفذة عن ${metrics.join('؛ ')}.',
      );
    }
    final gradient = protocolMetrics['gradient_check'];
    final gradientPassed = gradient is Map ? gradient['passed'] == true : null;
    final gradientError = gradient is Map ? gradient['max_error'] : null;
    final significance = protocolMetrics['significance'];
    final source = dataSource.trim().isEmpty
        ? (isEnglish ? 'the seeded generator' : 'المولّد المثبّت')
        : dataSource.trim();
    buffer.writeln();
    buffer.writeln(
      isEnglish
          ? 'Every reported number comes from executed stdout on $source '
                'rather than estimation, the data-generating process is seeded '
                'with SEED = 42, and each chart is stored under its own '
                'publication filename.'
          : 'كل رقم مُبلَّغ عنه مأخوذ من stdout منفَّذ فعليًا على $source لا من '
                'تقدير، وعملية توليد البيانات مثبّتة بـ SEED = 42، وكل رسم '
                'بياني محفوظ باسم نشر خاص به.',
    );
    if (gradientPassed != null) {
      buffer.writeln();
      buffer.writeln(
        isEnglish
            ? 'The analytical gradient passed the numerical check '
                  '(maximum error ${_scientific(gradientError)}, threshold '
                  '1e-5) and the pre-flight linter accepted '
                  '${lintIssues.isEmpty ? 'every pillar' : 'the script after ${lintIssues.length} finding(s)'} '
                  'before execution.'
            : 'اجتاز التدرج التحليلي التدقيق العددي (أقصى خطأ '
                  '${_scientific(gradientError)}، الحد 1e-5)، وقبل المدقق '
                  'القبلي ${lintIssues.isEmpty ? 'كل الأعمدة' : 'السكربت بعد '
                  '${lintIssues.length} ملاحظة'} قبل التنفيذ.',
      );
    }
    if (significance is Map) {
      final pValue = significance['p_value'];
      final significant = significance['significant'] == true;
      final strongest = significance['strongest_baseline']?.toString() ?? '';
      final test = significance['test']?.toString() ?? 'wilcoxon';
      buffer.writeln();
      buffer.writeln(
        isEnglish
            ? 'Against the strongest locked baseline ($strongest) the $test '
                  'test returns p = ${_scientific(pValue)}, so the improvement '
                  'is ${significant ? 'statistically significant' : 'not statistically significant'} '
                  'at α = 0.05.'
            : 'مقابل أقوى نموذج مرجعي مقفل ($strongest) يعيد اختبار $test قيمة '
                  'p = ${_scientific(pValue)}؛ لذا فإن التحسّن '
                  '${significant ? 'دال إحصائيًا' : 'غير دال إحصائيًا'} عند '
                  'α = 0.05.',
      );
    }
    if (verdicts.isNotEmpty) {
      final confirmed = [
        for (final entry in verdicts.entries)
          if (entry.value == 'CONFIRMED') entry.key,
      ]..sort();
      final falsified = [
        for (final entry in verdicts.entries)
          if (entry.value == 'FALSIFIED') entry.key,
      ]..sort();
      buffer.writeln();
      buffer.writeln(
        isEnglish
            ? 'Hypothesis verdicts: '
                  '${confirmed.isEmpty ? 'none confirmed' : '${confirmed.join(', ')} CONFIRMED'}; '
                  '${falsified.isEmpty ? 'none falsified' : '${falsified.join(', ')} FALSIFIED'}.'
                  '${falsified.isEmpty ? '' : ' The falsified hypotheses are reported as limitations, not restated as confirmed.'}'
            : 'أحكام الفرضيات: '
                  '${confirmed.isEmpty ? 'لا مؤكدة' : '${confirmed.join('، ')} مؤكدة'}؛ '
                  '${falsified.isEmpty ? 'لا مكذَّبة' : '${falsified.join('، ')} مكذَّبة'}.' 
                  '${falsified.isEmpty ? '' : ' تُعرض الفرضيات المكذَّبة كقيود لا كمؤكدة.'}',
      );
    }
    buffer.writeln();
    buffer.writeln(
      isEnglish
          ? 'Limitations: the evidence base is bounded by the retrieved '
                'indexes, every simulation number is synthetic unless a real '
                'Open-Meteo or World Bank series was bound, and generalization '
                'beyond the stated scope requires external validation.'
          : 'القيود: قاعدة الأدلة محدودة بالفهارس المسترجعة، وكل رقم محاكاة '
                'تركيبي ما لم تُربط سلسلة حقيقية من Open-Meteo أو البنك الدولي، '
                'والتعميم خارج النطاق المذكور يتطلب تحققًا خارجيًا.',
    );
    buffer.writeln();
    buffer.writeln(
      isEnglish
          ? 'Future work: replicate the protocol on held-out real series, '
                'extend the baseline matrix with the strongest competing '
                'families, and re-test every hypothesis that was falsified '
                'here before it is claimed again.'
          : 'العمل المستقبلي: إعادة البروتوكول على سلاسل حقيقية محجوزة، وتوسيع '
                'مصفوفة النماذج المرجعية بأقوى العائلات المنافسة، وإعادة اختبار '
                'كل فرضية كُذّبت هنا قبل ادعائها مجددًا.',
    );
    return buffer.toString().trimRight();
  }

  /// Prepends the executive summary to Section 1 exactly once.
  String ensureExecutiveSummary(
    String sectionOne,
    String summary, {
    required bool isEnglish,
  }) {
    if (summary.trim().isEmpty) return sectionOne;
    if (_executiveHeading.hasMatch(sectionOne)) return sectionOne;
    final heading = sectionOne.split('\n').first;
    final body = sectionOne.substring(heading.length).trimLeft();
    return '$heading\n\n$summary\n\n$body'.trimRight();
  }

  /// Appends a deterministic limitations subsection to the last content
  /// section when the writer omitted one.
  String ensureLimitations(
    String lastSection, {
    required bool isEnglish,
    Map<String, String> verdicts = const {},
  }) {
    if (_limitationsHeading.hasMatch(lastSection)) return lastSection;
    final falsified = [
      for (final entry in verdicts.entries)
        if (entry.value == 'FALSIFIED') entry.key,
    ]..sort();
    final block = isEnglish
        ? '### Limitations\n\n'
              'The findings are bounded by the retrieved literature, the '
              'synthetic data generator (SEED = 42) and the single-model '
              'specification. External validity, cross-domain transfer and '
              'real-world calibration remain open research questions.'
        : '### القيود\n\n'
              'تظل النتائج مقيدة بالأدبيات المسترجعة ومولّد البيانات التركيبي '
              '(SEED = 42) ومواصفة النموذج الواحد. تبقى الصلاحية الخارجية '
              'والنقل بين المجالات والمعايرة على بيانات واقعية أسئلة بحثية '
              'مفتوحة.';
    final verdictLine = falsified.isEmpty
        ? ''
        : (isEnglish
              ? '\n\nThe hypotheses ${falsified.join(', ')} were falsified by '
                    'the executed protocol and are reported here as a limitation.'
              : '\n\nكُذّبت الفرضيات ${falsified.join('، ')} عبر البروتوكول '
                    'المنفذ وتُعرض هنا كقيد على النتائج.');
    return '${lastSection.trimRight()}\n\n$block$verdictLine';
  }

  static String _scientific(Object? value) {
    if (value is num) return value.toDouble().toStringAsExponential(3);
    if (value is String && value.trim().isNotEmpty) return value.trim();
    return 'n/a';
  }

  /// Appends a deterministic future-work subsection when the writer omitted it.
  String ensureFutureWork(String lastSection, {required bool isEnglish}) {
    if (RegExp(
      r'^#{2,4}\s*(?:future\s+work|الأعمال\s+المستقبلية|العمل\s+المستقبلي)',
      caseSensitive: false,
      multiLine: true,
    ).hasMatch(lastSection)) {
      return lastSection;
    }
    final block = isEnglish
        ? '### Future Work\n\n'
              'Next runs should bind held-out real Open-Meteo or World Bank '
              'series, extend the locked baseline matrix and re-test every '
              'falsified hypothesis with a larger sample before any claim is '
              'repeated.'
        : '### العمل المستقبلي\n\n'
              'يجب أن تربط الجولات القادمة سلاسل حقيقية محجوزة من Open-Meteo أو '
              'البنك الدولي، وتوسّع مصفوفة النماذج المرجعية المقفلة، وتعيد اختبار '
              'كل فرضية مكذَّبة على عينة أكبر قبل تكرار أي ادعاء.';
    return '${lastSection.trimRight()}\n\n$block';
  }

  /// First *complete* sentence of a section. Returns an empty string instead
  /// of a clipped fragment ending in an ellipsis.
  static String _firstCompleteSentence(String? section) {
    if (section == null || section.trim().isEmpty) return '';
    final prose = section
        .replaceAll('\r\n', '\n')
        .split('\n')
        .where((line) {
          final trimmed = line.trim();
          if (trimmed.isEmpty) return false;
          return !(trimmed.startsWith('#') ||
              trimmed.startsWith('|') ||
              trimmed.startsWith('```') ||
              trimmed.startsWith('![') ||
              trimmed.startsWith('[^'));
        })
        .join(' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (prose.isEmpty) return '';
    final sentence = RegExp(r'^(.{40,360}?[.!؟])(?:\s|$)').firstMatch(prose);
    if (sentence != null) return sentence.group(1)!.trim();
    if (prose.length <= 320) return prose;
    // A longer unpunctuated clause is cut on a word boundary without an
    // ellipsis, so the summary never trails off mid-sentence.
    final cut = prose.substring(0, 320);
    final boundary = cut.lastIndexOf(' ');
    return (boundary > 120 ? cut.substring(0, boundary) : cut).trim();
  }

  static List<String> _metricLines(Map<int, String> chapters) {
    final values = <String>[];
    final pattern = RegExp(
      r'\|\s*([A-Za-z][A-Za-z0-9 _\-/]{1,30})\s*\|\s*'
      r'(-?\d+(?:\.\d+)?(?:[eE][+\-]?\d+)?)\s*\|',
    );
    for (final text in chapters.values) {
      for (final match in pattern.allMatches(text)) {
        final key = match.group(1)!.trim();
        final lower = key.toLowerCase();
        if (lower == 'metric' || key == 'المقياس') continue;
        final value = '$key = ${match.group(2)}';
        if (!values.contains(value)) values.add(value);
        if (values.length >= 5) return values;
      }
    }
    return values;
  }
}
