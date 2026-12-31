import 'package:diff_match_patch/diff_match_patch.dart';

import '../../models/research_evidence_drawer.dart';
import '../research_quality_gates.dart';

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
  }) {
    if (original.trim().isEmpty || repairedExcerpt.trim().isEmpty) return null;
    if (original.trim() == repairedExcerpt.trim()) return null;
    final patches = patchMake(original, b: repairedExcerpt);
    if (patches.isEmpty) return null;
    final applied = patchApply(patches, original);
    if (applied.length < 2) return null;
    final flags = applied[1];
    if (flags is! List || flags.any((flag) => flag != true)) return null;
    final text = applied[0];
    if (text is! String || text.trim().isEmpty) return null;
    return text;
  }

  /// Deterministic executive summary (no model request) built from the real
  /// abstract, the source ledger and the section count.
  String buildExecutiveSummary({
    required Map<int, String> chapters,
    required List<ResearchEvidenceCard> cards,
    required bool isEnglish,
  }) {
    final sorted = chapters.keys.toList()..sort();
    final abstract = sorted.isEmpty
        ? ''
        : _firstParagraph(chapters[sorted.first]);
    final metrics = _metricLines(chapters);
    final buffer = StringBuffer();
    buffer.writeln(isEnglish ? '### Executive Summary' : '### الملخص التنفيذي');
    buffer.writeln();
    buffer.writeln(
      isEnglish
          ? 'This report synthesizes ${sorted.length} sections backed by '
                '${cards.length} verified sources.'
          : 'يولّف هذا التقرير ${sorted.length} قسمًا مدعومة بـ${cards.length} '
                'مصدرًا موثقًا.',
    );
    if (abstract.isNotEmpty) {
      buffer.writeln();
      buffer.writeln(abstract);
    }
    if (metrics.isNotEmpty) {
      buffer.writeln();
      buffer.writeln(
        isEnglish
            ? 'Executed results reported by the simulation: '
                  '${metrics.join('; ')}.'
            : 'النتائج المنفذة التي أبلغت عنها المحاكاة: '
                  '${metrics.join('؛ ')}.',
      );
    }
    buffer.writeln();
    buffer.writeln(
      isEnglish
          ? 'Limitations: the evidence base is bounded by the retrieved '
                'indexes, every simulation number is synthetic (SEED = 42), and '
                'generalization beyond the stated scope requires external '
                'validation.'
          : 'القيود: قاعدة الأدلة محدودة بالفهارس المسترجعة، وكل رقم محاكاة '
                'تركيبي (SEED = 42)، والتعميم خارج النطاق المذكور يتطلب تحققًا '
                'خارجيًا.',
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
  String ensureLimitations(String lastSection, {required bool isEnglish}) {
    if (_limitationsHeading.hasMatch(lastSection)) return lastSection;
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
    return '${lastSection.trimRight()}\n\n$block';
  }

  static String _firstParagraph(String? section) {
    if (section == null || section.trim().isEmpty) return '';
    final lines = section.replaceAll('\r\n', '\n').split('\n');
    final buffer = <String>[];
    var started = false;
    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty) {
        if (started) break;
        continue;
      }
      if (line.startsWith('#') ||
          line.startsWith('|') ||
          line.startsWith('```')) {
        continue;
      }
      started = true;
      buffer.add(line);
      if (buffer.join(' ').split(RegExp(r'\s+')).length >= 90) break;
    }
    final text = buffer.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.length <= 700) return text;
    return '${text.substring(0, 699).trimRight()}…';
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
