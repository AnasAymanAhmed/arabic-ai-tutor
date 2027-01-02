/// Gates G5 and G6: the executive summary must match the bibliography.
///
/// The audited report opened with "11 interlocking sections against 36 verified
/// sources" while its bibliography held five entries, three of them off-topic,
/// and Appendix B printed "harvested 66 · accepted 36 · cited 5" next to it. The
/// summary is written before the citation pass, so it cannot know the cited
/// count; this gate rewrites it afterwards, in Dart, from the three real numbers
/// and the evidence certificate, and states the size of the evidence base.
library;

import '../models/evidence_level.dart';

/// The developer-facing outcome of one consistency pass.
class ReportConsistencyReport {
  const ReportConsistencyReport({
    this.sections = 0,
    this.accepted = 0,
    this.cited = 0,
    this.summaryRewritten = false,
    this.protocolSentenceAdded = false,
    this.limitedBaseSentenceAdded = false,
    this.uncitedBibliographyEntries = const [],
    this.violations = const [],
  });

  static const ReportConsistencyReport empty = ReportConsistencyReport();

  final int sections;
  final int accepted;
  final int cited;
  final bool summaryRewritten;
  final bool protocolSentenceAdded;
  final bool limitedBaseSentenceAdded;

  /// Bibliography numbers no sentence cited; they leave the bibliography.
  final List<int> uncitedBibliographyEntries;

  /// Blocking findings: the summary still claims more than the bibliography.
  final List<String> violations;

  bool get isClean => violations.isEmpty;

  bool get limitedEvidenceBase => cited < ReportConsistencyGate.minimumEvidenceBase;

  String summary({required bool isEnglish}) => isEnglish
      ? 'Report consistency: $sections sections · $accepted accepted · '
            '$cited cited · ${violations.length} blocking finding(s)'
      : 'اتساق التقرير: $sections قسمًا · $accepted مقبول · $cited مُستشهد به · '
            '${violations.length} ملاحظة حاجبة';

  Map<String, dynamic> toJson() => {
    'sections': sections,
    'accepted': accepted,
    'cited': cited,
    'summaryRewritten': summaryRewritten,
    'protocolSentenceAdded': protocolSentenceAdded,
    'limitedBaseSentenceAdded': limitedBaseSentenceAdded,
    'uncitedBibliographyEntries': uncitedBibliographyEntries,
    'violations': violations,
  };
}

abstract final class ReportConsistencyGate {
  /// A report with fewer cited references than this states that its evidence
  /// base is limited (G6).
  static const int minimumEvidenceBase = 8;

  static final RegExp _summaryHeading = RegExp(
    r'^(#{2,4})\s*(executive\s+summary|الملخص\s+التنفيذي)\s*$',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _limitationsHeading = RegExp(
    r'^(#{2,4})\s*(limitations|القيود|المحددات)\s*$',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _referencesHeading = RegExp(
    r'^(#{2,4})\s*(references|bibliography|المراجع|قائمة\s+المراجع)\s*$',
    caseSensitive: false,
    multiLine: true,
  );

  /// `This report integrates 11 interlocking sections against 36 verified
  /// sources, moving from …` and its Arabic mirror.
  static final RegExp _countSentence = RegExp(
    r'This report integrates \d+ interlocking sections against \d+ verified '
    r'sources,[^.]*\.',
    caseSensitive: false,
  );

  static final RegExp _arabicCountSentence = RegExp(
    r'يضم هذا التقرير \d+ قسمًا مترابطًا مدعومة بـ\d+ مصدرًا موثقًا،[^.]*\.',
  );

  static final RegExp _verifiedSourcesClaim = RegExp(
    r'\b\d+\s+verified\s+sources\b',
    caseSensitive: false,
  );

  static final RegExp _arabicVerifiedSourcesClaim = RegExp(
    r'\d+\s+مصدرًا\s+موثقًا',
  );

  static final RegExp _bibliographyEntry = RegExp(
    r'^\s*\[(\d{1,4})\]\s+\S',
    multiLine: true,
  );

  /// Rewrites the executive summary, adds the protocol sentence of a theoretical
  /// run, states a limited evidence base and drops an uncited bibliography
  /// entry.
  static ({String text, ReportConsistencyReport report}) apply(
    String document, {
    required int sections,
    required int accepted,
    required int cited,
    required EvidenceLevel level,
    required bool isEnglish,
    Set<int> citedNumbers = const {},
  }) {
    if (document.trim().isEmpty) {
      return (text: document, report: ReportConsistencyReport.empty);
    }
    var text = document;
    var summaryRewritten = false;
    var protocolAdded = false;
    var limitedAdded = false;
    final violations = <String>[];

    final countLine = isEnglish
        ? '$sections sections · $accepted accepted sources · $cited cited · '
              'evidence level: ${level.label}.'
        : '$sections قسمًا · $accepted مصدرًا مقبولًا · $cited مُستشهد به · '
              'مستوى الدليل: ${level.arabicLabel}.';

    // G5 — the count sentence of the summary.
    final summaryMatch = _summaryHeading.firstMatch(text);
    if (summaryMatch != null) {
      final bodyStart = summaryMatch.end;
      final rest = text.substring(bodyStart);
      String? replaced;
      final english = _countSentence.firstMatch(rest);
      if (english != null) {
        replaced = rest.replaceRange(english.start, english.end, countLine);
      } else {
        final arabic = _arabicCountSentence.firstMatch(rest);
        if (arabic != null) {
          replaced = rest.replaceRange(arabic.start, arabic.end, countLine);
        }
      }
      if (replaced != null) {
        text = text.substring(0, bodyStart) + replaced;
        summaryRewritten = true;
      } else if (!rest.contains(countLine)) {
        // No count sentence at all: state the three numbers explicitly.
        text = '${text.substring(0, bodyStart)}\n\n$countLine\n${rest.trimLeft()}'
            .replaceAll(RegExp(r'\n{3,}'), '\n\n')
            .trimRight();
        summaryRewritten = true;
      }
      // The protocol statement of a theoretical run must open the summary.
      if (level == EvidenceLevel.theoretical) {
        final protocol = isEnglish
            ? 'This is a protocol and design paper: no measurement was executed '
                  'for it.'
            : 'هذه ورقة بروتوكول وتصميم: لم تُنفَّذ أي قياسات لها.';
        if (!text.contains(protocol)) {
          final match = _summaryHeading.firstMatch(text)!;
          text =
              '${text.substring(0, match.end)}\n\n$protocol'
              '${text.substring(match.end)}';
          protocolAdded = true;
        }
      }
      // A surviving "N verified sources" claim is a BLOCK: the accepted count
      // may never be printed as if it were the cited count.
      final summaryTail = text.substring(_summaryHeading.firstMatch(text)!.end);
      if (_verifiedSourcesClaim.hasMatch(summaryTail)) {
        text = text.replaceAllMapped(
          _verifiedSourcesClaim,
          (match) => countLine,
        );
        violations.add(
          'the executive summary printed the accepted count as verified sources',
        );
      }
      if (_arabicVerifiedSourcesClaim.hasMatch(summaryTail)) {
        violations.add(
          'the executive summary printed "مصدرًا موثقًا" instead of the cited count',
        );
      }
    } else {
      violations.add('the report carries no executive summary to reconcile');
    }

    // G6 — the evidence base of a short bibliography is stated, not implied.
    if (cited < minimumEvidenceBase) {
      final sentence = isEnglish
          ? 'The evidence base of this report is limited to $cited cited '
                'sources, below the $minimumEvidenceBase-source minimum an '
                'empirical claim needs.'
          : 'قاعدة الأدلة في هذا التقرير محدودة بـ$cited مصادر مُستشهد بها، وهي '
                'دون الحد الأدنى ($minimumEvidenceBase مصادر) الذي يتطلبه ادعاء '
                'تجريبي.';
      if (!text.contains(sentence)) {
        final summary = _summaryHeading.firstMatch(text);
        if (summary != null) {
          text = _appendToSection(text, summary, sentence);
          limitedAdded = true;
        }
        final limitations = _limitationsHeading.firstMatch(text);
        if (limitations != null) {
          text = _appendToSection(text, limitations, sentence, isLast: true);
          limitedAdded = true;
        }
      }
    }

    // G6 — the bibliography holds only cited entries.
    final uncited = <int>[];
    final references = _referencesHeading.firstMatch(text);
    if (references != null) {
      final tail = text.substring(references.end);
      final nextHeading = RegExp(
        r'^#{1,4}\s',
        multiLine: true,
      ).firstMatch(tail);
      final blockEnd = nextHeading == null
          ? tail.length
          : nextHeading.start;
      final block = tail.substring(0, blockEnd);
      for (final entry in _bibliographyEntry.allMatches(block)) {
        final number = int.parse(entry.group(1)!);
        // An entry with no citation anywhere in the prose leaves the
        // bibliography; it stays in Appendix B (G6). The renumbering contract
        // keeps the list contiguous 1..K, so a number above K is uncited even
        // when the caller could not hand over the citing set.
        final referenced = citedNumbers.isEmpty
            ? number <= cited
            : citedNumbers.contains(number);
        if (!referenced) uncited.add(number);
      }
      if (uncited.isNotEmpty) {
        var cleaned = block;
        for (final number in uncited) {
          cleaned = cleaned.replaceAll(
            RegExp('^\\s*\\[$number\\][^\\n]*\\n?', multiLine: true),
            '',
          );
        }
        text = text.substring(0, references.end) + cleaned + tail.substring(blockEnd);
        violations.add(
          'the bibliography carried ${uncited.length} entry(ies) no sentence cites',
        );
      }
    }

    return (
      text: text,
      report: ReportConsistencyReport(
        sections: sections,
        accepted: accepted,
        cited: cited,
        summaryRewritten: summaryRewritten,
        protocolSentenceAdded: protocolAdded,
        limitedBaseSentenceAdded: limitedAdded,
        uncitedBibliographyEntries: uncited,
        violations: violations,
      ),
    );
  }

  /// Appends [sentence] as one paragraph at the end of the section that starts
  /// at [heading] (before the next heading).
  static String _appendToSection(
    String text,
    RegExpMatch heading,
    String sentence, {
    bool isLast = false,
  }) {
    final rest = text.substring(heading.end);
    final next = RegExp(r'^#{1,4}\s', multiLine: true).firstMatch(rest);
    final end = next == null ? rest.length : next.start;
    final body = rest.substring(0, end).trimRight();
    final tail = rest.substring(end);
    return '${text.substring(0, heading.end)}\n\n$body\n\n$sentence\n$tail'
        .replaceAll(RegExp(r'\n{3,}'), '\n\n');
  }
}
