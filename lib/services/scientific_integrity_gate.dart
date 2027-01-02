/// Gate G7 — the export always ships, and it ships an integrity status page.
///
/// The audited report left the pipeline with off-topic citations, broken prose
/// and 29 unbound percentage claims, and the reader could not tell: the file
/// looked the same as a verified one. The export must never be refused — a user
/// who waited ten minutes for a 47-page report needs the file — so the export
/// ends with one short, deterministic status page that states exactly how much
/// evidence the report has.
///
/// The page carries six lines, generated in Dart from the same reports the
/// pipeline already produced (citation audit, claim ledger, source
/// reconciliation, evidence certificate). It is inserted at the very end of the
/// document, before the References section, in both export templates and in the
/// Word export, because the insertion happens inside the shared post-render
/// funnel of `ResearchExportService`.
///
/// Nothing here ever throws and nothing here is reader-facing prose: the page is
/// a table of counts, and the detailed findings stay in
/// `ResearchErrorRegistry.lastReport` and in the in-app audit log.
library;

import 'claim_evidence_ledger.dart';
import 'citation_sentence_repair.dart';

/// The verified set and the counts of one research report.
///
/// It is plain data on purpose: the export assembles the document in a
/// background isolate, so the context crosses the isolate boundary as JSON.
class IntegrityContext {
  const IntegrityContext({
    this.armed = false,
    this.isEnglish = true,
    this.topic = '',
    this.level = '',
    this.levelArabic = '',
    this.reasonCode,
    this.theoretical = false,
    this.harvested = 0,
    this.accepted = 0,
    this.cited = 0,
    this.offTopicNumbers = const [],
    this.weakSupportNumbers = const [],
    this.unboundClaims = 0,
    this.brokenSentences = 0,
    this.runtimeNumbers = const [],
  });

  /// No report was registered: a document exported outside the research
  /// pipeline carries no certificate, so there is nothing to state.
  static const IntegrityContext inactive = IntegrityContext();

  /// True when a research report registered this context.
  final bool armed;

  /// Language of the report the page is written in.
  final bool isEnglish;
  final String topic;

  /// `Theoretical`, `Runtime Verified`, … and the Arabic label.
  final String level;
  final String levelArabic;

  /// `NO_ALIGNED_DATA`, … when the run stopped below a runtime certificate.
  final String? reasonCode;
  final bool theoretical;

  final int harvested;
  final int accepted;
  final int cited;
  final List<int> offTopicNumbers;
  final List<int> weakSupportNumbers;
  final int unboundClaims;
  final int brokenSentences;
  final List<String> runtimeNumbers;

  Map<String, dynamic> toJson() => {
    'armed': armed,
    'isEnglish': isEnglish,
    'topic': topic,
    'level': level,
    'levelArabic': levelArabic,
    'reasonCode': reasonCode,
    'theoretical': theoretical,
    'harvested': harvested,
    'accepted': accepted,
    'cited': cited,
    'offTopicNumbers': offTopicNumbers,
    'weakSupportNumbers': weakSupportNumbers,
    'unboundClaims': unboundClaims,
    'brokenSentences': brokenSentences,
    'runtimeNumbers': runtimeNumbers,
  };

  static IntegrityContext fromJson(Map<String, dynamic>? json) {
    if (json == null || json.isEmpty) return IntegrityContext.inactive;
    List<int> ints(Object? value) => [
      for (final item in (value as List?) ?? const [])
        if (item is num) item.toInt() else int.tryParse('$item') ?? 0,
    ];
    int count(Object? value) =>
        value is num ? value.toInt() : int.tryParse('$value') ?? 0;
    return IntegrityContext(
      armed: json['armed'] == true,
      isEnglish: json['isEnglish'] != false,
      topic: '${json['topic'] ?? ''}',
      level: '${json['level'] ?? ''}',
      levelArabic: '${json['levelArabic'] ?? ''}',
      reasonCode: json['reasonCode'] == null ? null : '${json['reasonCode']}',
      theoretical: json['theoretical'] == true,
      harvested: count(json['harvested']),
      accepted: count(json['accepted']),
      cited: count(json['cited']),
      offTopicNumbers: ints(json['offTopicNumbers']),
      weakSupportNumbers: ints(json['weakSupportNumbers']),
      unboundClaims: count(json['unboundClaims']),
      brokenSentences: count(json['brokenSentences']),
      runtimeNumbers: [
        for (final item in (json['runtimeNumbers'] as List?) ?? const [])
          '$item',
      ],
    );
  }
}

/// One diagnostic finding of the integrity audit (developer-facing only).
class IntegrityFinding {
  const IntegrityFinding({
    required this.ruleId,
    required this.chapter,
    required this.detail,
    required this.snippet,
  });

  /// `G1`, `G2` or `G3`.
  final String ruleId;
  final String chapter;
  final String detail;
  final String snippet;

  String describe() =>
      '$ruleId · $chapter — $detail${snippet.isEmpty ? '' : ' · "$snippet"'}';

  @override
  String toString() => describe();
}

/// The six counts of the status page.
class IntegrityStatus {
  const IntegrityStatus({
    required this.level,
    required this.levelArabic,
    required this.reasonCode,
    required this.harvested,
    required this.accepted,
    required this.cited,
    required this.offTopic,
    required this.weakSupport,
    required this.unboundClaims,
    required this.brokenSentences,
  });

  factory IntegrityStatus.fromContext(IntegrityContext context) =>
      IntegrityStatus(
        level: context.level,
        levelArabic: context.levelArabic,
        reasonCode: context.reasonCode,
        harvested: context.harvested,
        accepted: context.accepted,
        cited: context.cited,
        offTopic: context.offTopicNumbers.length,
        weakSupport: context.weakSupportNumbers.length,
        unboundClaims: context.unboundClaims,
        brokenSentences: context.brokenSentences,
      );

  final String level;
  final String levelArabic;
  final String? reasonCode;
  final int harvested;
  final int accepted;
  final int cited;
  final int offTopic;
  final int weakSupport;
  final int unboundClaims;
  final int brokenSentences;

  static const String englishTitle = 'Integrity status';
  static const String arabicTitle = 'حالة السلامة العلمية';

  /// The six deterministic lines, in the order the gate prescribes.
  List<String> lines({required bool isEnglish}) {
    final reason = reasonCode == null ? '' : ' (reason: $reasonCode)';
    final level = isEnglish
        ? '${this.level.isEmpty ? 'Theoretical' : this.level}$reason'
        : '${levelArabic.isEmpty ? (this.level.isEmpty ? 'نظري' : this.level) : levelArabic}$reason';
    return isEnglish
        ? [
            'Evidence level: $level',
            'Sources: harvested $harvested · accepted $accepted · cited $cited',
            'Citations rejected as off-topic: $offTopic',
            'Citations with weak support: $weakSupport',
            'Numeric claims without evidence: $unboundClaims',
            'Sentences removed or rewritten for broken prose: $brokenSentences',
          ]
        : [
            'مستوى الدليل: $level',
            'المصادر: المحصود $harvested · المقبول $accepted · المستشهد به $cited',
            'الإحالات المرفوضة لخروجها عن الموضوع: $offTopic',
            'الإحالات ذات الدعم الضعيف: $weakSupport',
            'الادعاءات الرقمية بلا دليل: $unboundClaims',
            'الجمل المحذوفة أو المعاد صياغتها لخلل تركيبي: $brokenSentences',
          ];
  }
}

abstract final class ScientificIntegrityGate {
  /// Rule ids of the scientific-integrity audit.
  static const List<String> strictRuleIds = ['G1', 'G2', 'G3'];

  /// The context of the report being exported, seeded by the research pipeline.
  static IntegrityContext current = IntegrityContext.inactive;

  static void registerReport(IntegrityContext context) => current = context;

  static void reset() => current = IntegrityContext.inactive;

  static final RegExp _chapterTag = RegExp(
    r'<h([12])[^>]*>([\s\S]*?)</h\1>',
    caseSensitive: false,
  );
  static final RegExp _blockTag = RegExp(
    r'<(pre|code|style|script|table|figure|thead|tbody)\b[^>]*>[\s\S]*?</\1>',
    caseSensitive: false,
  );
  static final RegExp _tag = RegExp(r'<[^>]+>');
  static final RegExp _sentenceBreak = RegExp(r'(?<=[.!?؟])\s+');
  static final RegExp _marker = RegExp(r'\[(\d{1,4})\](?!\()');
  static final RegExp _referenceSection = RegExp(
    r'^(references|bibliography|المراجع|قائمة\s+المراجع)',
    caseSensitive: false,
  );
  static const String _statusClass = 'integrity-status';

  /// Audits the assembled [html] against [context] and returns the findings.
  /// Diagnostics only: the export never depends on the result.
  static List<IntegrityFinding> audit(
    String html, {
    required IntegrityContext context,
  }) {
    if (!context.armed || html.trim().isEmpty) return const [];
    final findings = <IntegrityFinding>[];
    for (final section in _sections(html)) {
      if (_referenceSection.hasMatch(section.title.trim())) continue;
      findings.addAll(_auditSection(section.title, section.text, context));
    }
    return findings;
  }

  /// Appends the integrity status page at the very end of [html], before the
  /// References section, and returns the document unchanged when the export was
  /// not produced by a research report.
  static String attach(String html, {IntegrityContext? context}) {
    final effective = context ?? current;
    if (!effective.armed || html.trim().isEmpty) return html;
    if (html.contains('class="$_statusClass"')) return html;
    final isEnglish = effective.isEnglish;
    final page = _renderPage(
      IntegrityStatus.fromContext(effective),
      isEnglish: isEnglish,
    );
    final heading = _referencesHeading(html);
    if (heading == null) {
      final bodyEnd = html.toLowerCase().lastIndexOf('</body>');
      if (bodyEnd < 0) return '$html\n$page';
      return '${html.substring(0, bodyEnd)}$page\n${html.substring(bodyEnd)}';
    }
    return '${html.substring(0, heading.start)}$page\n${html.substring(heading.start)}';
  }

  /// The status page as HTML (`<section class="integrity-status">`).
  static String _renderPage(IntegrityStatus status, {required bool isEnglish}) {
    final title = isEnglish
        ? IntegrityStatus.englishTitle
        : IntegrityStatus.arabicTitle;
    final rows = [
      for (final line in status.lines(isEnglish: isEnglish))
        '<p>$line</p>',
    ].join();
    return '<section class="$_statusClass" dir="${isEnglish ? 'ltr' : 'rtl'}">'
        '<h2>$title</h2>$rows</section>';
  }

  /// The `<h1>`/`<h2>` that opens the bibliography, if the document has one.
  static RegExpMatch? _referencesHeading(String html) {
    for (final match in _chapterTag.allMatches(html)) {
      final title = _plain(match.group(2) ?? '').trim();
      if (_referenceSection.hasMatch(title)) return match;
    }
    return null;
  }

  static List<({String title, String text})> _sections(String html) {
    final sections = <({String title, String text})>[];
    var currentTitle = '';
    var cursor = 0;
    var buffer = StringBuffer();
    for (final match in _chapterTag.allMatches(html)) {
      if (match.start < cursor) continue;
      buffer.write(html.substring(cursor, match.start));
      sections.add((title: currentTitle, text: buffer.toString()));
      buffer = StringBuffer();
      currentTitle = _plain(match.group(2) ?? '').trim();
      cursor = match.end;
    }
    buffer.write(html.substring(cursor));
    sections.add((title: currentTitle, text: buffer.toString()));
    return [
      for (final section in sections)
        if (section.text.trim().isNotEmpty)
          (title: section.title, text: _plain(section.text)),
    ];
  }

  static List<IntegrityFinding> _auditSection(
    String chapter,
    String prose,
    IntegrityContext context,
  ) {
    final findings = <IntegrityFinding>[];
    final name = chapter.isEmpty ? 'body' : chapter;

    // G1 — a marker still points at a refused reference.
    for (final number in context.offTopicNumbers) {
      if (RegExp('\\[$number\\](?!\\()').hasMatch(prose)) {
        findings.add(
          IntegrityFinding(
            ruleId: 'G1',
            chapter: name,
            detail: 'in-text marker [$number] points at a reference the topic '
                'gate refused',
            snippet: _snippetAround(prose, '[$number]'),
          ),
        );
      }
    }

    // G2 — a sentence a citation removal broke.
    for (final finding in CitationSentenceRepair.audit(prose)) {
      findings.add(
        IntegrityFinding(
          ruleId: 'G2',
          chapter: name,
          detail: finding.reason,
          snippet: finding.sentence,
        ),
      );
    }

    // G3 — a numeric claim that binds to nothing and carries no marker.
    final ledger = ClaimEvidenceLedger();
    for (final sentence in prose.split(_sentenceBreak)) {
      final claim = sentence.trim();
      if (claim.isEmpty || !ledger.isClaimSentence(claim)) continue;
      if (!RegExp(r'\d').hasMatch(claim)) continue;
      if (_marker.hasMatch(claim)) continue;
      if (_carriesMarker(claim)) continue;
      final numbers = ClaimEvidenceLedger.numbersIn(claim);
      if (numbers.isNotEmpty && numbers.every(context.runtimeNumbers.contains)) {
        continue;
      }
      findings.add(
        IntegrityFinding(
          ruleId: 'G3',
          chapter: name,
          detail: 'unbound numeric claim (no citation, no executed number and '
              'no deterministic marker)',
          snippet: claim,
        ),
      );
    }
    return findings;
  }

  static bool _carriesMarker(String sentence) {
    const ledger = ClaimEvidenceLedger();
    return sentence.contains(ledger.theoreticalMarker) ||
        sentence.contains(ledger.arabicTheoreticalMarker) ||
        sentence.contains(ledger.marker) ||
        sentence.contains(ledger.arabicMarker);
  }

  static String _plain(String html) => html
      .replaceAll(_blockTag, ' ')
      .replaceAll(_tag, ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&nbsp;', ' ')
      .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
      .trim();

  static String _snippetAround(String text, String needle) {
    final index = text.indexOf(needle);
    if (index < 0) return '';
    final start = index - 60 < 0 ? 0 : index - 60;
    final end = index + needle.length + 60 > text.length
        ? text.length
        : index + needle.length + 60;
    return text.substring(start, end).replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}
