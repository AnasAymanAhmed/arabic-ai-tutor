/// Machine-readable enforcement of `docs/RESEARCH_ERRORS_AND_PREVENTION.md`.
///
/// Every rule in the specification carries a stable id (`E1`…`E7` for the
/// historical defects, `P1`…`P5` for the anticipated ones). This registry holds
/// the same ids, repairs what is deterministic and audits the produced document
/// before it becomes a PDF or a Word file.
///
/// An audit violation is a run diagnostic for the developer, never text for the
/// reader: the export must always produce a document.
library;

import '../utils/research_text.dart';
import 'research_quality_rules.dart';

class ResearchRule {
  const ResearchRule(
    this.id,
    this.title, {
    required this.historical,
    this.blocks = false,
  });

  final String id;
  final String title;
  final bool historical;

  /// A blocking rule has no deterministic repair: the violation is recorded for
  /// the developer and the document is never silently rewritten.
  final bool blocks;
}

class ResearchViolation {
  const ResearchViolation(this.ruleId, this.detail);

  final String ruleId;
  final String detail;

  @override
  String toString() => '$ruleId: $detail';
}

class ResearchGuardReport {
  const ResearchGuardReport({
    required this.checkedRuleIds,
    required this.violations,
    this.healPasses = 0,
  });

  const ResearchGuardReport.empty()
    : checkedRuleIds = const [],
      violations = const [],
      healPasses = 0;

  final List<String> checkedRuleIds;
  final List<ResearchViolation> violations;

  /// How many repair passes the self-healing export gate needed before it
  /// wrote the file (0 when the document was already clean).
  final int healPasses;

  bool get isClean => violations.isEmpty;

  int get errorCount => violations.length;

  List<String> get failedRuleIds =>
      {for (final violation in violations) violation.ruleId}.toList()..sort();

  String get summary => isClean
      ? 'research error registry: ${checkedRuleIds.length} rules checked, 0 errors'
      : 'research error registry: '
            '${violations.length} violation(s) in ${failedRuleIds.join(', ')}';
}

class ResearchErrorRegistry {
  const ResearchErrorRegistry._();

  static const String specPath = 'docs/RESEARCH_ERRORS_AND_PREVENTION.md';

  /// Must stay identical to the rule ids documented in [specPath]; the test
  /// suite fails when the specification and this list drift apart.
  static const List<ResearchRule> _baseRules = [
    ResearchRule(
      'E1',
      'Chapter splitting by Python comments',
      historical: true,
    ),
    ResearchRule(
      'E2',
      'Double chapter and section numbering',
      historical: true,
    ),
    ResearchRule(
      'E3',
      'Unparsed Markdown tables containing math',
      historical: true,
    ),
    ResearchRule('E4', 'Missing Chapter 1 notation table', historical: true),
    ResearchRule('E5', 'LaTeX and symbol corruption', historical: true),
    ResearchRule('E6', 'Missing simulation figures', historical: true),
    ResearchRule('E7', 'Internal audit and tag leakage', historical: true),
    ResearchRule(
      'E8',
      'Phantom chapters beyond the locked 11-chapter structure',
      historical: true,
    ),
    ResearchRule(
      'E9',
      'Orphaned notation contract paragraph without its table',
      historical: true,
    ),
    ResearchRule(
      'P1',
      'Complex math, tensor and stochastic notation overflow',
      historical: false,
    ),
    ResearchRule('P2', 'Wide multi-column table overflow', historical: false),
    ResearchRule(
      'P3',
      'Blank / orphan pages and broken page breaks',
      historical: false,
    ),
    ResearchRule(
      'P4',
      'Citation mismatch and duplicate bibliography entries',
      historical: false,
    ),
    ResearchRule(
      'P5',
      'Chart caption and resolution integrity',
      historical: false,
    ),
    ResearchRule(
      'P6',
      'Empty math parentheses and vanished glyphs',
      historical: false,
    ),
    ResearchRule(
      'P7',
      'Figure placement inside the results chapter',
      historical: false,
    ),
    ResearchRule(
      'P8',
      'Near-empty orphan pages from forced chapter breaks',
      historical: false,
    ),
    ResearchRule(
      'P9',
      'Generic export file names instead of the report topic',
      historical: false,
    ),
    ResearchRule(
      'P10',
      'Duplicate references under different indices (same DOI or title)',
      historical: false,
    ),
    ResearchRule(
      'P11',
      'Decomposed diacritics and replacement glyphs (Lévy)',
      historical: false,
    ),
    ResearchRule(
      'P12',
      'Math font shadowing the text font (vanished Greek and accents)',
      historical: false,
    ),
    ResearchRule(
      'G1',
      'Off-topic reference still carrying an in-text marker',
      historical: false,
      blocks: true,
    ),
    ResearchRule(
      'G2',
      'Sentence broken by a citation removal',
      historical: false,
      blocks: true,
    ),
    ResearchRule(
      'G3',
      'Unbound numeric claim in the exported document',
      historical: false,
      blocks: true,
    ),
    ResearchRule(
      'G7',
      'Integrity status page',
      historical: false,
    ),
  ];

  /// The full catalogue: the historical and anticipated rules, the scientific
  /// integrity gates G1–G3 and the quality rules Q1–Q38.
  static final List<ResearchRule> rules = [
    ..._baseRules,
    for (final rule in qualityRules)
      ResearchRule(rule.id, rule.title, historical: false, blocks: rule.blocks),
  ];

  /// The academic report is locked to Chapters 1–11 plus Appendices A/B and
  /// References; anything the writer adds beyond that is folded back.
  static const int lockedChapterCount = 11;

  /// Chapter that carries the Engine 4 figures in the locked structure.
  static const int resultsChapterNumber = 7;

  /// A rendered chapter below this size (plain text, no image) would be an
  /// orphan page if it started on a forced break.
  static const int minimumChapterCharacters = 150;

  /// Diagnostics of the last document that left the export pipeline.
  static ResearchGuardReport lastReport = const ResearchGuardReport.empty();

  static List<String> get ruleIds => [for (final rule in rules) rule.id];

  static ResearchRule? ruleFor(String id) {
    for (final rule in rules) {
      if (rule.id == id) return rule;
    }
    return null;
  }

  // ------------------------------------------------------------- enforcement --

  /// Repairs the document-level rules and returns the audited result. Used by
  /// `ResearchExportService.buildDocumentHtml()`, the single funnel shared by
  /// the PDF and the Word export.
  static ({String html, ResearchGuardReport report}) enforceDocument(
    String html, {
    Map<String, String>? figures,
  }) {
    var output = html;
    // Q1–Q34 run first: unrendered `$…$` must become a math span before the E5
    // sanitiser drops the stray dollar signs from prose.
    output = ResearchQualityRules.repair(output);
    output = _downgradeCodeHeadings(output); // E1
    output = _collapseDoubleNumbers(output); // E2
    output = _renumberSubheadings(output); // E2
    output = _dropEmptyChapters(output); // P3
    output = _dropOrphanChapterBreaks(output); // P8
    output = _collapseBreaks(output); // P3
    output = _pinNotationTableBelowIntro(output); // E4/E9
    output = _dropOrphanNotationParagraphs(output); // E9
    output = _dropOrphanNotationHeadings(output); // E9
    output = _repairTextFontPrecedence(output); // P12
    output = _repairDiacritics(output); // P11
    output = _sanitizeTextNodes(output); // E5, E6, E7, P1, P6
    output = _collapseDuplicateReferences(output); // P10
    output = _rectifyCitations(output); // P4
    output = _markWideTables(output); // P2
    output = _dropEmptyContainers(output); // P3
    output = _injectGuardStyle(output); // P1, P2, P5
    // Second pass: the E1/E2/P repairs rebuild tags, so the Q guards (headings,
    // code blocks, spans) are re-applied on the final markup.
    output = ResearchQualityRules.repair(output);
    // Reference de-duplication shrinks a chapter after the first orphan-break
    // pass, so the near-empty page is re-checked on the final markup.
    output = _dropOrphanChapterBreaks(output); // P8
    // The PDF and Word entry points embed the captured figures afterwards, so a
    // bare payload is not a defect at this stage (see [enforceFigures]).
    final report = audit(output, figures: figures, figuresEmbedded: false);
    lastReport = report;
    return (html: output, report: report);
  }

  /// The mandatory post-render gate every export path (standard PDF, luxury
  /// HTML/CSS PDF and Word) passes between sanitisation and the file write:
  /// repair → audit → repair again until the document is clean.
  ///
  /// A violation that survives [maxPasses] is a developer signal recorded in
  /// [lastReport]; it never blocks the export.
  static ({String html, ResearchGuardReport report}) healUntilClean(
    String html, {
    Map<String, String>? figures,
    int maxPasses = 3,
  }) {
    var output = html;
    var report = audit(output, figures: figures);
    var passes = 0;
    while (!report.isClean && passes < maxPasses) {
      output = enforceDocument(output, figures: figures).html;
      output = _collapseNestedFigures(_wrapBareFigures(output));
      report = audit(output, figures: figures);
      passes++;
    }
    lastReport = ResearchGuardReport(
      checkedRuleIds: report.checkedRuleIds,
      violations: report.violations,
      healPasses: passes,
    );
    return (html: output, report: lastReport);
  }

  /// Last automated check before the bytes reach the disk. It asserts the
  /// publication invariants of the rendered stream — no double numbering
  /// (`1. 1.`), no empty math parentheses (`( ,`), no blacklisted internal
  /// phrase and a 1-to-1 citation/bibliography mapping — and records the
  /// report in [lastReport].
  static ResearchGuardReport verifyBeforeWrite(
    String html, {
    Map<String, String>? figures,
  }) {
    final report = audit(html, figures: figures);
    lastReport = report;
    return report;
  }

  /// Repairs the figure contract of an assembled document: a bare data-URI
  /// image is wrapped in a captioned figure and a nested figure is folded into
  /// its parent (E6, P5).
  static ({String html, ResearchGuardReport report}) enforceFigures(
    String html, {
    Map<String, String>? figures,
  }) {
    var output = _wrapBareFigures(html);
    output = _collapseNestedFigures(output);
    output = _injectGuardStyle(output);
    final report = audit(output, figures: figures);
    lastReport = report;
    return (html: output, report: report);
  }

  // -------------------------------------------------------------------- audit --

  /// Verifies every rule against an assembled document. [figures] lets the
  /// caller assert that each captured Engine 4 payload reached the document.
  static ResearchGuardReport audit(
    String html, {
    Map<String, String>? figures,
    bool figuresEmbedded = true,
  }) {
    final violations = <ResearchViolation>[];
    final document = _maskNonContent(html);
    final prose = _maskCode(document);

    void fail(String ruleId, String detail) =>
        violations.add(ResearchViolation(ruleId, detail));

    _auditHeadings(document, fail);
    _auditChapterLock(document, fail);
    _auditTables(prose, document, _styleOf(html), fail);
    _auditNotation(document, prose, fail);
    _auditLatexAndLeaks(prose, fail);
    _auditEmptyMath(prose, fail);
    _auditMathOverflow(prose, html, fail);
    _auditFigures(document, figures, figuresEmbedded, fail);
    _auditFigurePlacement(document, fail);
    _auditPageBreaks(document, fail);
    _auditNearEmptyPages(document, fail);
    _auditCitations(prose, fail);
    _auditReferenceDuplicates(prose, fail); // P10
    _auditDiacritics(prose, fail); // P11
    _auditTextFontPrecedence(html, fail); // P12
    // The quality audit masks <pre>/<code>/<style> itself; it needs the raw
    // markup because the font, readiness and overflow gates read the CSS.
    ResearchQualityRules.audit(html, fail); // Q1 … Q34

    return ResearchGuardReport(checkedRuleIds: ruleIds, violations: violations);
  }

  // ------------------------------------------------------------------- E1/E2 --

  static final RegExp _headingTag = RegExp(
    r'<h([1-6])([^>]*)>([\s\S]*?)</h\1>',
    caseSensitive: false,
  );

  static final RegExp _codeHeading = RegExp(
    r'^\s*(?:Requirements?|Dependencies|Dependency|Imports?|Installation|'
    r'Setup|Outputs?|Environment|Pip|المتطلبات|التثبيت|التبعيات|المخرجات)\b',
    caseSensitive: false,
  );

  static final RegExp _versionSpecifier = RegExp(
    r'(?:[><=~!]=|\bpip\s+install\b|\bconda\s+install\b)',
    caseSensitive: false,
  );

  static void _auditHeadings(
    String document,
    void Function(String ruleId, String detail) fail,
  ) {
    var chapterNumber = 0;
    for (final match in _headingTag.allMatches(document)) {
      final level = int.tryParse(match.group(1) ?? '3') ?? 3;
      final attributes = (match.group(2) ?? '').toLowerCase();
      final text = _plainText(match.group(3) ?? '');
      if (text.isEmpty) continue;
      if (level <= 2) {
        final withoutNumber = text.replaceFirst(
          RegExp(r'^\s*\d{1,3}\s*\.\s*'),
          '',
        );
        if (_codeHeading.hasMatch(withoutNumber) ||
            withoutNumber.contains('#') ||
            _versionSpecifier.hasMatch(withoutNumber)) {
          fail('E1', 'code artefact became a heading: "$text"');
        }
      }
      if (level == 2) {
        final isAppendix = attributes.contains('appendix-heading');
        final leading = RegExp(r'^\s*(\d{1,3})\s*\.').firstMatch(text);
        chapterNumber = isAppendix || leading == null
            ? (isAppendix ? 0 : chapterNumber + 1)
            : int.parse(leading.group(1)!);
        final doubled = RegExp(r'^\s*(\d{1,3})\s*\.\s*\1\s*\.')
            .firstMatch(text);
        if (doubled != null) {
          fail('E2', 'chapter heading carries a double number: "$text"');
        }
        continue;
      }
      if (level != 3 || chapterNumber == 0) continue;
      final numbering = RegExp(r'^\s*(\d{1,3})(?:\s*\.\s*(\d{1,3}))?\s*\.')
          .firstMatch(text);
      if (numbering == null) continue;
      final base = int.parse(numbering.group(1)!);
      if (base != chapterNumber) {
        fail(
          'E2',
          'sub-heading "$text" restarts at $base inside chapter $chapterNumber',
        );
      }
    }
    final tocDoubles = RegExp(
      r'<li[^>]*>\s*(\d{1,3})\s*\.\s*\1\s*\.',
      caseSensitive: false,
    ).hasMatch(document);
    if (tocDoubles) {
      fail('E2', 'table of contents entry carries a double number');
    }
  }

  // ----------------------------------------------------------------------- E8 --

  /// Chapter numbers of the locked body: every numbered `<h2>` that is not an
  /// appendix, in document order.
  static List<int> _chapterNumbers(String document) {
    final numbers = <int>[];
    for (final match in _headingTag.allMatches(document)) {
      if ((int.tryParse(match.group(1) ?? '') ?? 0) != 2) continue;
      if ((match.group(2) ?? '').toLowerCase().contains('appendix-heading')) {
        continue;
      }
      final text = _plainText(match.group(3) ?? '');
      final leading = RegExp(r'^\s*(\d{1,3})\s*\.').firstMatch(text);
      if (leading == null) continue;
      numbers.add(int.parse(leading.group(1)!));
    }
    return numbers;
  }

  static void _auditChapterLock(
    String document,
    void Function(String ruleId, String detail) fail,
  ) {
    final seen = <int>{};
    for (final number in _chapterNumbers(document)) {
      if (number > lockedChapterCount) {
        fail(
          'E8',
          'chapter $number exceeds the locked $lockedChapterCount-chapter '
              'structure',
        );
      }
      if (!seen.add(number)) {
        fail('E8', 'chapter number $number appears more than once');
      }
    }
  }

  // ----------------------------------------------------------------------- E3 --

  static void _auditTables(
    String prose,
    String document,
    String style,
    void Function(String ruleId, String detail) fail,
  ) {
    final paragraphPipes = RegExp(r'<p[^>]*>\s*\|').hasMatch(prose);
    if (paragraphPipes) {
      fail('E3', 'a table degraded into a pipe paragraph');
    }
    final fencedTable = RegExp(
      r'<pre[^>]*>\s*<code[^>]*>\s*\|[\s\S]{0,400}?---',
      caseSensitive: false,
    ).hasMatch(document);
    if (fencedTable) {
      fail('E3', 'a table stayed inside a fenced code block');
    }
    final leakedDelimiter = RegExp(
      r'<td[^>]*>\s*:?-{3,}:?\s*</td>',
      caseSensitive: false,
    ).hasMatch(document);
    if (leakedDelimiter) {
      fail('E3', 'a delimiter row leaked into a table body');
    }
    // P2: a wide table that is not marked keeps the global `overflow-wrap:
    // anywhere` and splits its headers mid-word (`Benchma-rk`).
    for (final match in RegExp(
      r'<table([^>]*)>([\s\S]*?)</table>',
      caseSensitive: false,
    ).allMatches(document)) {
      if ((match.group(1) ?? '').contains('wide-table')) continue;
      if (_columnCount(match.group(2) ?? '') < wideTableColumnThreshold) {
        continue;
      }
      fail(
        'P2',
        'a table with $wideTableColumnThreshold+ columns is not protected as '
            'wide-table',
      );
      break;
    }
    // E2: the TOC repeats the canonical number in the item text, so a list
    // marker on top of it prints "1. 1. Problem Formulation".
    if (document.contains('<ol class="toc">') &&
        !RegExp(
          r'ol\.toc\s*\{[^}]*list-style(?:-type)?\s*:\s*none',
          caseSensitive: false,
        ).hasMatch(style)) {
      fail('E2', 'the TOC list markers are not suppressed (double numbering)');
    }
  }

  // ----------------------------------------------------------------------- E4 --

  static final RegExp _notationMention = RegExp(
    r'canonical\s+notation|notation\s*(?:&|and)\s*(?:dimensionality|dimensio)'
    r'|symbol\s+dictionary|contract\s+table|notation\s+table'
    r'|locked\s+in\s+the\s+(?:contract|notation)|table\s+below'
    r'|عقد\s*الرموز|جدول\s*الرموز|الرموز\s*والأبعاد|جدول\s*العقد|الجدول\s*أدناه',
    caseSensitive: false,
    unicode: true,
  );

  static bool _hasNotationTable(String document) {
    for (final match in RegExp(
      r'<table[\s\S]*?</table>',
      caseSensitive: false,
    ).allMatches(document)) {
      final text = _plainText(match.group(0)!).toLowerCase();
      if (text.contains('symbol') || text.contains('الرمز')) return true;
    }
    return false;
  }

  static void _auditNotation(
    String document,
    String prose,
    void Function(String ruleId, String detail) fail,
  ) {
    final mentions = _notationMention.hasMatch(_plainText(prose));
    if (mentions && !_hasNotationTable(document)) {
      fail('E4', 'the notation contract is referenced but its table is absent');
    }
    if (_orphanNotationSpan(document) != null) {
      fail('E9', 'a notation contract paragraph is not followed by its table');
    }
    if (_orphanNotationHeadingSpan(document) != null) {
      fail('E9', 'a duplicate notation contract heading has no table under it');
    }
  }

  static final RegExp _headingBlock = RegExp(
    r'<h([1-6])[^>]*>([\s\S]*?)</h\1>',
    caseSensitive: false,
  );

  /// True when the markup at [index] opens the locked notation table, either
  /// directly or through a wrapper and an introductory paragraph.
  static bool _opensNotationTable(String html, int index) {
    var rest = html.substring(index).trimLeft().toLowerCase();
    final wrapper = RegExp(r'^<div[^>]*>\s*');
    if (rest.startsWith('<p')) {
      final close = rest.indexOf('</p>');
      if (close < 0) return false;
      rest = rest.substring(close + 4).trimLeft();
    }
    if (rest.startsWith('<table')) return true;
    final match = wrapper.firstMatch(rest);
    return match != null && rest.substring(match.end).startsWith('<table');
  }

  /// A duplicate `Canonical Notation and Dimensionality Contract` heading whose
  /// paragraph was dropped as an orphan (`page 6` of `Report_13`) is bookkeeping
  /// residue: it survives only when a table or a real paragraph follows it.
  static ({int start, int end})? _orphanNotationHeadingSpan(String document) {
    for (final match in _headingBlock.allMatches(document)) {
      if (!_notationMention.hasMatch(_plainText(match.group(2) ?? ''))) {
        continue;
      }
      if (_opensNotationTable(document, match.end)) continue;
      if (document
          .substring(match.end)
          .trimLeft()
          .toLowerCase()
          .startsWith('<p')) {
        continue;
      }
      return (start: match.start, end: match.end);
    }
    return null;
  }

  static String _dropOrphanNotationHeadings(String html) {
    var output = html;
    for (var pass = 0; pass < 6; pass++) {
      final span = _orphanNotationHeadingSpan(output);
      if (span == null) break;
      output =
          '${output.substring(0, span.start)}${output.substring(span.end)}';
    }
    return output;
  }

  /// The first `<p>` that announces the canonical notation contract while the
  /// very next block is not the locked table. Kept as a span so the repair and
  /// the audit agree on what an orphan paragraph is.
  static ({int start, int end})? _orphanNotationSpan(String document) {
    for (final match in RegExp(
      r'<p[^>]*>([\s\S]*?)</p>',
      caseSensitive: false,
    ).allMatches(document)) {
      if (!_notationMention.hasMatch(_plainText(match.group(1) ?? ''))) {
        continue;
      }
      final rest = document.substring(match.end).trimLeft().toLowerCase();
      if (rest.startsWith('<table') ||
          RegExp(r'^<div[^>]*>\s*<table').hasMatch(rest)) {
        continue;
      }
      return (start: match.start, end: match.end);
    }
    return null;
  }

  static String _dropOrphanNotationParagraphs(String html) {
    var output = html;
    for (var pass = 0; pass < 6; pass++) {
      final span = _orphanNotationSpan(output);
      if (span == null) break;
      output = output.substring(0, span.start) + output.substring(span.end);
    }
    return output;
  }

  /// Reads "…the symbols, dimensions and domains are locked in the contract
  /// table below." as a promise: the locked table must render directly under
  /// that paragraph even when the writer emitted it later in the document.
  /// Without this the sentence pointed at a table three pages further down.
  static String _pinNotationTableBelowIntro(String html) {
    final intro = _orphanNotationSpan(html);
    if (intro == null) return html;
    final table = _firstNotationTableSpan(html);
    if (table == null) return html;
    if (table.start <= intro.end) {
      // The table precedes its own introduction: move the paragraph under it.
      final paragraph = html.substring(intro.start, intro.end);
      final withoutIntro =
          html.substring(0, intro.start) + html.substring(intro.end);
      final shift = intro.end - intro.start;
      final insertAt = table.end - shift;
      return '${withoutIntro.substring(0, insertAt)}\n$paragraph'
          '${withoutIntro.substring(insertAt)}';
    }
    final start = _notationHeadingStart(html, table.start);
    final block = html.substring(start, table.end);
    final without = html.substring(0, start) + html.substring(table.end);
    return '${without.substring(0, intro.end)}\n$block'
        '${without.substring(intro.end)}';
  }

  /// A heading that belongs to the table (`Canonical Notation and
  /// Dimensionality Contract`) travels with it, so pinning the table never
  /// leaves an orphaned heading behind.
  static int _notationHeadingStart(String html, int tableStart) {
    final before = html.substring(0, tableStart);
    final heading = RegExp(
      r'<h[1-6][^>]*>[\s\S]*?</h[1-6]>\s*$',
      caseSensitive: false,
    ).firstMatch(before);
    if (heading == null) return tableStart;
    if (!_notationMention.hasMatch(_plainText(heading.group(0) ?? ''))) {
      return tableStart;
    }
    return heading.start;
  }

  /// The first table that carries the locked contract header
  /// (`Symbol`/`الرمز` plus a type/shape column).
  static ({int start, int end})? _firstNotationTableSpan(String document) {
    for (final match in RegExp(
      r'<table[\s\S]*?</table>',
      caseSensitive: false,
    ).allMatches(document)) {
      final text = _plainText(match.group(0)!).toLowerCase();
      if (text.contains('symbol') || text.contains('الرمز')) {
        return (start: match.start, end: match.end);
      }
    }
    return null;
  }

  // -------------------------------------------------------------------- E5/E7 --

  /// Every macro the registry can *name* is stripped after its glyph was
  /// applied; the shared [`ResearchText`] table contributes the uppercase Greek
  /// and relation names (`Theta`, `Gamma`, `mid`, …) that used to survive as raw
  /// LaTeX and print as a blank.
  static final List<String> _latexCommands = <String>[
    ...{
      'frac',
      'sqrt',
      'begin',
      'end',
      'aligned',
      'align',
      'array',
      'matrix',
      'theta',
      'gamma',
      'delta',
      'sigma',
      'lambda',
      'varepsilon',
      'epsilon',
      'alpha',
      'beta',
      'mu',
      'pi',
      'times',
      'otimes',
      'oplus',
      'sum',
      'prod',
      'int',
      'partial',
      'nabla',
      'infty',
      'left',
      'right',
      'text',
      'mathcal',
      'mathbb',
      'mathbf',
      'mathrm',
      'operatorname',
      'underbrace',
      'overline',
      'hat',
      'tilde',
      'bar',
      'vec',
      'top',
      'le',
      'ge',
      'ne',
      'cdot',
      'pm',
      'quad',
      'qquad',
      for (final key in ResearchText.latexGlyphs.keys) key.substring(1),
    },
  ];

  static final RegExp _latexCommandPattern = RegExp(
    '\\\\\\b(?:${_latexCommands.join('|')})\\b',
  );

  static final RegExp _rawDollarMath = RegExp(r'\$[^$\n]{1,200}\$');
  static final RegExp _corruptedComplexity = RegExp(r'O!\(');
  static final RegExp _standaloneAligned = RegExp(
    r'(?<![\w\\])aligned(?![\w])',
  );

  /// Internal audit vocabulary that must never reach a reader. Kept in sync
  /// with `VerificationEditorService.selfReferencePhrases`; the registry removed
  /// the sentence, not the whole paragraph, so surrounding science survives.
  static const List<String> _leakPhrases = [
    'synthetic unless a real',
    'every simulation number is synthetic',
    'every reported number comes from executed stdout',
    'all simulation numbers are synthetic',
    'no empirical results are claimed',
    'no empirical results are reported',
    'the pre-flight linter accepted every pillar before execution',
    'pre-flight linter',
    'engine 4 — 10-pillar autonomous scientific lab',
    'engine 4 - 10-pillar autonomous scientific lab',
    '10-pillar autonomous scientific lab',
    'researchir.baselines',
    'falsification rules from researchir',
    'the protocol is theoretical',
    'theoretical protocol',
    'not executed',
    '10-pillar',
    '10 pillar',
    'researchir',
    'audit log',
    'rigor signals',
    'verification engine',
    'automated pipeline',
    'pipeline run',
    'executed stdout',
    'as an AI',
    'language model',
    'insufficient sources',
    'limited available sources',
    'synthetic fallback',
    'could not retrieve the full text',
    'no live data available',
    'لا توجد مصادر كافية',
    'المصادر المتاحة محدودة',
    'النص الكامل غير متوفر',
  ];

  static void _auditLatexAndLeaks(
    String prose,
    void Function(String ruleId, String detail) fail,
  ) {
    final text = _plainText(prose);
    final command = _latexCommandPattern.firstMatch(text);
    if (command != null) {
      fail('E5', 'raw LaTeX command survived: ${command.group(0)}');
    }
    if (_corruptedComplexity.hasMatch(text)) {
      fail('E5', 'corrupted complexity notation O!(…)');
    }
    if (_standaloneAligned.hasMatch(text)) {
      fail('E5', 'raw "aligned" environment marker survived');
    }
    final dollars = _rawDollarMath.firstMatch(text);
    if (dollars != null) {
      fail('E5', 'raw math delimiter survived: ${dollars.group(0)}');
    }
    if (RegExp(r'\[H\d{1,4}\]').hasMatch(text)) {
      fail('E7', 'internal evidence id leaked into the document');
    }
    if (ResearchText.hasStraySyntheticTag(text)) {
      fail('E7', 'synthetic execution tag leaked into the document');
    }
    final lower = text.toLowerCase();
    for (final phrase in _leakPhrases) {
      if (lower.contains(phrase.toLowerCase())) {
        fail('E7', 'internal pipeline phrase leaked: "$phrase"');
        break;
      }
    }
  }

  // ----------------------------------------------------------------------- P6 --

  static final RegExp _emptyMathSlotStart = RegExp(r'\(\s*[,;]');
  static final RegExp _emptyMathSlotEnd = RegExp(r'[,;]\s*\)');
  static final RegExp _emptyMathSlotOnly = RegExp(r'\(\s*\)');

  /// A vanished argument (`Inv-Gamma( , β₀)`, `I( )`) is either a glyph the
  /// font could not render or a macro that was stripped with its content. The
  /// slot is filled with a middle dot so the maths stays readable instead of
  /// shipping empty parentheses.
  static String _fillEmptyMathSlots(String text) => text
      .replaceAllMapped(_emptyMathSlotOnly, (_) => '(·)')
      .replaceAllMapped(_emptyMathSlotStart, (match) {
        final separator = match.group(0)!.trim().substring(1).trim();
        return '(·$separator';
      })
      .replaceAllMapped(_emptyMathSlotEnd, (match) {
        final separator = match.group(0)!.trim().substring(0, 1);
        return '$separator ·)';
      });

  static void _auditEmptyMath(
    String prose,
    void Function(String ruleId, String detail) fail,
  ) {
    final text = _plainText(prose);
    final start = _emptyMathSlotStart.firstMatch(text);
    if (start != null) {
      fail('P6', 'empty math argument before the separator: ${start.group(0)}');
      return;
    }
    final end = _emptyMathSlotEnd.firstMatch(text);
    if (end != null) {
      fail('P6', 'empty math argument after the separator: ${end.group(0)}');
      return;
    }
    if (_emptyMathSlotOnly.hasMatch(text)) {
      fail('P6', 'empty math parentheses survived');
    }
  }

  // ----------------------------------------------------------------------- P1 --

  static final RegExp _structuralMacro = RegExp(
    r'\\mathcal|\\otimes|\\times_|\\sum_|\\int_|\\mathbb\{|\\Delta\s*L_',
  );

  static void _auditMathOverflow(
    String prose,
    String document,
    void Function(String ruleId, String detail) fail,
  ) {
    final macro = _structuralMacro.firstMatch(_plainText(prose));
    if (macro != null) {
      fail(
        'P1',
        'structural math macro reached the document: ${macro.group(0)}',
      );
    }
    final style = _styleOf(document);
    if (!style.contains('overflow-wrap')) {
      fail('P1', 'the stylesheet cannot break a long math run');
    }
    if (!style.contains('table-layout: fixed')) {
      fail('P2', 'the stylesheet lacks a fixed table layout');
    }
    if (!style.contains('word-wrap: break-word')) {
      fail('P2', 'the stylesheet cannot wrap long table cells');
    }
    if (!style.contains('page-break-inside: avoid')) {
      fail('P5', 'the stylesheet may split a figure from its caption');
    }
  }

  // ----------------------------------------------------------------------- P7 --

  /// Engine 4 figures belong to the results chapter (Chapter 7 of the locked
  /// structure) and to the body, never after the bibliography.
  static void _auditFigurePlacement(
    String document,
    void Function(String ruleId, String detail) fail,
  ) {
    final figures = _chartFigure.allMatches(document).toList(growable: false);
    if (figures.isEmpty) return;
    final references = _referencesHeading.firstMatch(document);
    if (references != null) {
      for (final figure in figures) {
        if (figure.start > references.start) {
          fail('P7', 'a chart figure was placed after the bibliography');
          return;
        }
      }
    }
    final headings = <({int number, int start, int end})>[];
    for (final match in _headingTag.allMatches(document)) {
      if ((int.tryParse(match.group(1) ?? '') ?? 0) != 2) continue;
      if ((match.group(2) ?? '').toLowerCase().contains('appendix-heading')) {
        continue;
      }
      final text = _plainText(match.group(3) ?? '');
      final leading = RegExp(r'^\s*(\d{1,3})\s*\.').firstMatch(text);
      if (leading == null) continue;
      headings.add((
        number: int.parse(leading.group(1)!),
        start: match.start,
        end: match.end,
      ));
    }
    final results = headings.where(
      (heading) => heading.number == resultsChapterNumber,
    );
    if (results.isEmpty) return;
    final window = results.first;
    final next = headings.where((heading) => heading.start > window.start);
    final windowEnd = next.isEmpty
        ? (references?.start ?? document.length)
        : next.first.start;
    for (final figure in figures) {
      if (figure.start < window.start || figure.start > windowEnd) {
        fail(
          'P7',
          'a chart figure sits outside the results chapter '
              '($resultsChapterNumber)',
        );
        return;
      }
    }
  }

  // -------------------------------------------------------------------- E6/P5 --

  static final RegExp _dataImage = RegExp(
    r"""<img\b[^>]*src\s*=\s*["']data:image/(?:png|jpeg);base64,([^"']+)["'][^>]*>""",
    caseSensitive: false,
  );

  static final RegExp _chartFigure = RegExp(
    r'<figure class="chart-figure">([\s\S]*?)</figure>',
    caseSensitive: false,
  );

  static void _auditFigures(
    String document,
    Map<String, String>? figures,
    bool figuresEmbedded,
    void Function(String ruleId, String detail) fail,
  ) {
    if (RegExp(r'\]\(fig_\d+\.png\)').hasMatch(document) ||
        RegExp(
          r'''<img\b[^>]*src\s*=\s*["']fig_\d+\.png["']''',
          caseSensitive: false,
        ).hasMatch(document) ||
        RegExp(r'<p[^>]*>\s*!\s*\[', caseSensitive: false).hasMatch(document)) {
      fail('E6', 'an unresolved figure marker survived');
    }
    if (figures != null) {
      for (final entry in figures.entries) {
        final payload = entry.value.replaceAll(RegExp(r'\s+'), '');
        if (payload.isEmpty) continue;
        if (!document.contains(payload)) {
          fail('E6', 'captured figure ${entry.key} is missing');
        }
      }
    }
    final seen = <String>{};
    for (final image in _dataImage.allMatches(document)) {
      final payload = (image.group(1) ?? '').replaceAll(RegExp(r'\s+'), '');
      if (!seen.add(payload)) {
        fail('E6', 'a figure payload was embedded twice');
      }
    }
    if (RegExp(
      r'<figure[^>]*>\s*<figure',
      caseSensitive: false,
    ).hasMatch(document)) {
      fail('P5', 'a figure block is nested inside another figure');
    }
    for (final figure in _chartFigure.allMatches(document)) {
      final inner = figure.group(1) ?? '';
      if (!_dataImage.hasMatch(inner)) {
        fail('P5', 'a chart figure has no image');
      }
      if (!RegExp(
        r'</?img[^>]*>\s*<figcaption',
        caseSensitive: false,
      ).hasMatch(inner)) {
        fail('P5', 'a chart figure has no caption directly beneath it');
      }
    }
    final hasBareImage = RegExp(
      r'''<img\b[^>]*src\s*=\s*["']data:image/(?:png|jpeg);base64,''',
      caseSensitive: false,
    ).hasMatch(document);
    if (figuresEmbedded &&
        hasBareImage &&
        _chartFigure.allMatches(document).isEmpty) {
      fail('P5', 'a data image was emitted outside a captioned figure');
    }
  }

  // ----------------------------------------------------------------------- P8 --

  /// Chapters that start on a forced page break while carrying fewer than
  /// [minimumChapterCharacters] characters of text and no image. Such a chapter
  /// renders as a nearly blank page.
  /// A bibliography or appendix page legitimately carries one short entry, so
  /// it is never treated as an orphan page.
  static final RegExp _backMatterHeading = RegExp(
    r'references|bibliography|appendix|sources|مراجع|ملحق|مصادر',
    caseSensitive: false,
  );

  static List<({int breakStart, int headingStart})> _nearEmptyChapters(
    String document,
  ) {
    final chapters = <({int breakStart, int headingStart})>[];
    final breakPattern = RegExp(
      r'<div class="chapter-break"></div>\s*<h2[^>]*>[\s\S]{0,300}?</h2>',
      caseSensitive: false,
    );
    for (final match in breakPattern.allMatches(document)) {
      final headingEnd = match.end;
      final rest = document.substring(headingEnd);
      final nextBreak = rest.indexOf('<div class="chapter-break">');
      final body = nextBreak < 0 ? rest : rest.substring(0, nextBreak);
      if (_backMatterHeading.hasMatch(match.group(0)!)) continue;
      if (body.contains('<img') || body.contains('<figure')) continue;
      if (_plainText(body).length >= minimumChapterCharacters) continue;
      chapters.add((breakStart: match.start, headingStart: match.end));
    }
    return chapters;
  }

  static String _dropOrphanChapterBreaks(String html) {
    final chapters = _nearEmptyChapters(html);
    if (chapters.isEmpty) return html;
    final buffer = StringBuffer();
    var cursor = 0;
    for (final chapter in chapters) {
      if (chapter.breakStart < cursor) continue;
      buffer.write(html.substring(cursor, chapter.breakStart));
      cursor = chapter.breakStart;
      final breakEnd = html.indexOf('<h2', cursor);
      if (breakEnd < 0) break;
      cursor = breakEnd;
    }
    if (cursor >= html.length) return html;
    buffer.write(html.substring(cursor));
    return buffer.toString();
  }

  static void _auditNearEmptyPages(
    String document,
    void Function(String ruleId, String detail) fail,
  ) {
    final chapters = _nearEmptyChapters(document);
    if (chapters.isNotEmpty) {
      fail(
        'P8',
        'a chapter under $minimumChapterCharacters characters starts on a '
            'forced break and produces an orphan page',
      );
    }
  }

  // ----------------------------------------------------------------------- P3 --

  static void _auditPageBreaks(
    String document,
    void Function(String ruleId, String detail) fail,
  ) {
    if (RegExp(
      r'<div class="chapter-break"></div>\s*<div class="chapter-break"></div>',
      caseSensitive: false,
    ).hasMatch(document)) {
      fail('P3', 'two consecutive chapter breaks produce a blank page');
    }
    if (RegExp(
      r'<body[^>]*>\s*<div class="chapter-break"></div>',
      caseSensitive: false,
    ).hasMatch(document)) {
      fail('P3', 'the document opens with a blank page break');
    }
    if (RegExp(
      r'<div class="chapter-break"></div>\s*(?:<div class="chapter-break"></div>\s*)*</body>',
      caseSensitive: false,
    ).hasMatch(document)) {
      fail('P3', 'the document ends with a blank page break');
    }
    if (RegExp(
      r'<div class="chapter-break"></div>\s*<h2[^>]*>[\s\S]{0,200}?</h2>\s*(?=<div class="chapter-break"></div>|</body>)',
      caseSensitive: false,
    ).hasMatch(document)) {
      fail('P3', 'a chapter carries a heading but no content');
    }
  }

  // ----------------------------------------------------------------------- P4 --

  static final RegExp _referencesHeading = RegExp(
    r'<h2[^>]*>\s*(?:\d{1,3}\s*\.\s*)?(?:References|Bibliography|Works\s+Cited|'
    r'المصادر|المراجع)\b[\s\S]{0,80}?</h2>',
    caseSensitive: false,
    unicode: true,
  );

  /// One bibliography entry: its `[n]` marker and the text up to the next
  /// marker or the end of its block, so two entries inside one paragraph are
  /// still separated correctly.
  static final RegExp _bibliographyEntry = RegExp(
    r'\[(\d{1,3})\]\s*((?:(?!\[\d{1,3}\]|</p>|</li>)[\s\S])*)',
  );

  static ({Set<int> numbers, List<int> duplicates}) _bibliography(String html) {
    final heading = _referencesHeading.firstMatch(html);
    if (heading == null) return (numbers: <int>{}, duplicates: <int>[]);
    final tail = html.substring(heading.end);
    final numbers = <int>{};
    final duplicates = <int>[];
    for (final entry in _bibliographyEntry.allMatches(tail)) {
      final number = int.tryParse(entry.group(1) ?? '');
      if (number == null) continue;
      if (!numbers.add(number)) duplicates.add(number);
    }
    return (numbers: numbers, duplicates: duplicates);
  }

  static void _auditCitations(
    String prose,
    void Function(String ruleId, String detail) fail,
  ) {
    final bibliography = _bibliography(prose);
    if (bibliography.numbers.isEmpty) return;
    for (final duplicate in bibliography.duplicates) {
      fail('P4', 'bibliography entry [$duplicate] appears more than once');
    }
    final heading = _referencesHeading.firstMatch(prose);
    final body = heading == null ? prose : prose.substring(0, heading.start);
    for (final match in RegExp(r'\[(\d{1,3})\]').allMatches(body)) {
      final number = int.tryParse(match.group(1) ?? '');
      if (number == null) continue;
      if (!bibliography.numbers.contains(number)) {
        fail(
          'P4',
          'in-text citation [${match.group(1)}] has no bibliography entry',
        );
      }
    }
  }

  // --------------------------------------------------------------- P10/P11 --

  /// Reference entries as they appear in the rendered bibliography, with the
  /// span each one occupies so a duplicate can be removed without disturbing
  /// its neighbours.
  static List<({int start, int end, int number, String text})>
  _referenceEntries(String html) {
    final heading = _referencesHeading.firstMatch(html);
    if (heading == null) return const [];
    final entries = <({int start, int end, int number, String text})>[];
    for (final match in _bibliographyEntry.allMatches(html, heading.end)) {
      final number = int.tryParse(match.group(1) ?? '');
      if (number == null) continue;
      entries.add((
        start: match.start,
        end: match.end,
        number: number,
        text: _plainText(match.group(2) ?? ''),
      ));
    }
    return entries;
  }

  static const double _referenceTitleThreshold = 0.90;

  /// The surviving entry of a duplicated work, or null when the entry is new.
  static int? _duplicateOf(
    ({int start, int end, int number, String text}) entry,
    Map<String, int> byDoi,
    Map<String, int> byTitle,
  ) {
    final doi = ResearchText.referenceDoi(entry.text);
    if (doi != null && byDoi[doi] != null) return byDoi[doi];
    final title = ResearchText.referenceTitle(entry.text);
    if (title.isEmpty) return null;
    for (final known in byTitle.entries) {
      if (ResearchText.titleSimilarity(known.key, title) >
          _referenceTitleThreshold) {
        return known.value;
      }
    }
    return null;
  }

  /// The same work can enter the bibliography twice under two indices: the
  /// providers hand it back with different author formatting and the writer
  /// reprints it. Two entries are the same when their normalized DOI matches,
  /// or when their normalized titles are more than 90 % similar.
  static void _auditReferenceDuplicates(
    String prose,
    void Function(String ruleId, String detail) fail,
  ) {
    final entries = _referenceEntries(prose);
    if (entries.length < 2) return;
    final byDoi = <String, int>{};
    final byTitle = <String, int>{};
    for (final entry in entries) {
      final survivor = _duplicateOf(entry, byDoi, byTitle);
      if (survivor != null) {
        fail('P10', 'reference [${entry.number}] duplicates [$survivor]');
        continue;
      }
      final doi = ResearchText.referenceDoi(entry.text);
      final title = ResearchText.referenceTitle(entry.text);
      if (doi != null) byDoi[doi] = entry.number;
      if (title.isNotEmpty) byTitle[title] = entry.number;
    }
  }

  /// Collapses a duplicated bibliography entry into its canonical index,
  /// renumbers the survivors contiguously and rewrites the in-text citations so
  /// the citation-to-bibliography mapping stays 1-to-1.
  static String _collapseDuplicateReferences(String html) {
    final entries = _referenceEntries(html);
    if (entries.length < 2) return html;

    final byDoi = <String, int>{};
    final byTitle = <String, int>{};
    final canonical = <int, int>{};
    final duplicates = <({int start, int end, int number})>[];
    for (final entry in entries) {
      final survivor = _duplicateOf(entry, byDoi, byTitle);
      if (survivor != null) {
        canonical[entry.number] = survivor;
        duplicates.add((
          start: entry.start,
          end: entry.end,
          number: entry.number,
        ));
        continue;
      }
      canonical[entry.number] = entry.number;
      final doi = ResearchText.referenceDoi(entry.text);
      final title = ResearchText.referenceTitle(entry.text);
      if (doi != null) byDoi[doi] = entry.number;
      if (title.isNotEmpty) byTitle[title] = entry.number;
    }
    if (duplicates.isEmpty) return html;

    final dropped = duplicates.map((d) => d.number).toSet();
    final renumbered = <int, int>{};
    for (final entry in entries) {
      if (dropped.contains(entry.number)) continue;
      renumbered[entry.number] = renumbered.length + 1;
    }
    final remap = <int, int>{
      for (final entry in canonical.entries)
        if (renumbered[entry.value] != null)
          entry.key: renumbered[entry.value]!,
    };

    var output = html;
    for (final duplicate in duplicates.reversed) {
      output =
          output.substring(0, duplicate.start) +
          output.substring(duplicate.end);
    }
    output = output.replaceAllMapped(_bibliographyEntry, (match) {
      final number = int.tryParse(match.group(1) ?? '');
      final next = number == null ? null : remap[number];
      if (next == null || next == number) return match.group(0)!;
      return '[$next]${match.group(2) ?? ''}';
    });
    return _remapInTextCitations(output, remap);
  }

  /// Rewrites `[old]` markers outside code blocks and outside markdown links.
  static String _remapInTextCitations(String html, Map<int, int> remap) {
    final heading = _referencesHeading.firstMatch(html);
    final bodyEnd = heading?.start ?? html.length;
    final body = html.substring(0, bodyEnd);
    final tail = html.substring(bodyEnd);
    final masked = <String>[];
    final withMarkers = body.replaceAllMapped(
      RegExp(r'<(pre|code)\b[\s\S]*?</\1>', caseSensitive: false),
      (match) {
        masked.add(match.group(0)!);
        return '\uE100R${masked.length - 1}\uE101';
      },
    );
    var rewritten = withMarkers.replaceAllMapped(
      RegExp(r'\[(\d{1,3})\](?!\()'),
      (match) {
        final number = int.tryParse(match.group(1) ?? '');
        final next = number == null ? null : remap[number];
        return next == null ? match.group(0)! : '[$next]';
      },
    );
    for (var index = 0; index < masked.length; index++) {
      rewritten = rewritten.replaceAll('\uE100R$index\uE101', masked[index]);
    }
    return '$rewritten$tail';
  }

  /// A PDF extract delivers `Lévy` as `e` + U+0301, and a font without the
  /// combining mark printed the word as `L vy`. The `U+FFFD` a decoder leaves
  /// behind is equally unreadable.
  static void _auditDiacritics(
    String prose,
    void Function(String ruleId, String detail) fail,
  ) {
    if (prose.contains('\uFFFD')) {
      fail('P11', 'the rendered text contains a replacement character');
    }
    if (ResearchText.composeLatinDiacritics(prose) != prose) {
      fail('P11', 'a Latin letter is still decomposed from its diacritic');
    }
  }

  static String _repairDiacritics(String html) {
    if (!html.contains('\uFFFD') &&
        ResearchText.composeLatinDiacritics(html) == html) {
      return html;
    }
    final masked = <String>[];
    var output = html.replaceAllMapped(
      RegExp(r'<(pre|code)\b[\s\S]*?</\1>', caseSensitive: false),
      (match) {
        masked.add(match.group(0)!);
        return '\uE100D${masked.length - 1}\uE101';
      },
    );
    output = ResearchText.composeLatinDiacritics(
      output.replaceAll('\uFFFD', ''),
    );
    for (var index = 0; index < masked.length; index++) {
      output = output.replaceAll('\uE100D$index\uE101', masked[index]);
    }
    return output;
  }

  static final RegExp _bodyRule = RegExp(
    r'(body\s*\{)([^}]*)\}',
    caseSensitive: false,
  );

  static final RegExp _fontFamilyDeclaration = RegExp(
    r'font-family\s*:([^;]+)',
    caseSensitive: false,
  );

  static const Set<String> _mathFontFamilies = {
    "'NotoSansMath'",
    "'Noto Sans Math'",
    'NotoSansMath',
    'Noto Sans Math',
  };

  /// The embedded math font carries math glyphs but almost no accented Latin,
  /// so a `body { font-family: … 'NotoSansMath' … }` rule shadowed the text
  /// font and `Lévy` printed as `L vy`.
  static void _auditTextFontPrecedence(
    String html,
    void Function(String ruleId, String detail) fail,
  ) {
    for (final rule in _bodyRule.allMatches(html)) {
      final family = _fontFamilyDeclaration.firstMatch(rule.group(2) ?? '');
      if (family == null) continue;
      final first = (family.group(1) ?? '').split(',').first.trim();
      if (_mathFontFamilies.contains(first)) {
        fail('P12', 'the body font stack starts with the math font: $first');
      }
    }
  }

  static String _repairTextFontPrecedence(String html) =>
      html.replaceAllMapped(_bodyRule, (rule) {
        final declaration = rule.group(2) ?? '';
        final family = _fontFamilyDeclaration.firstMatch(declaration);
        if (family == null) return rule.group(0)!;
        final stack = (family.group(1) ?? '').split(',');
        if (!_mathFontFamilies.contains(stack.first.trim())) {
          return rule.group(0)!;
        }
        final text = stack
            .map((f) => f.trim())
            .where((f) => f.isNotEmpty && !_mathFontFamilies.contains(f))
            .toList();
        if (text.isEmpty) return rule.group(0)!;
        final patched = declaration.replaceFirst(
          family.group(1)!,
          ' ${text.join(', ')}',
        );
        return '${rule.group(1)}$patched}';
      });

  // ---------------------------------------------------------------- repairs --

  static String _downgradeCodeHeadings(String html) =>
      html.replaceAllMapped(_headingTag, (match) {
        final level = int.tryParse(match.group(1) ?? '2') ?? 2;
        if (level > 2) return match.group(0)!;
        final text = _plainText(match.group(3) ?? '');
        final withoutNumber = text.replaceFirst(
          RegExp(r'^\s*\d{1,3}\s*\.\s*'),
          '',
        );
        final artefact =
            _codeHeading.hasMatch(withoutNumber) ||
            withoutNumber.contains('#') ||
            _versionSpecifier.hasMatch(withoutNumber);
        if (!artefact) return match.group(0)!;
        return '<p class="code-note">${match.group(3)!}</p>';
      });

  static final RegExp _doubleNumber = RegExp(
    r'^\s*(\d{1,3})\s*\.\s*\1\s*\.\s*',
  );

  static String _collapseDoubleNumbers(String html) {
    var output = html.replaceAllMapped(
      RegExp(r'<h2([^>]*)>([\s\S]*?)</h2>', caseSensitive: false),
      (match) {
        final inner = match.group(2)!;
        final text = _plainText(inner);
        final fixed = text.replaceFirst(_doubleNumber, r'$1. ');
        if (fixed == text) return match.group(0)!;
        return '<h2${match.group(1)}>${_escape(fixed)}</h2>';
      },
    );
    output = output.replaceAllMapped(
      RegExp(r'<li([^>]*)>([\s\S]*?)</li>', caseSensitive: false),
      (match) {
        final inner = match.group(2)!;
        final text = _plainText(inner);
        final fixed = text.replaceFirst(_doubleNumber, r'$1. ');
        if (fixed == text) return match.group(0)!;
        return '<li${match.group(1)}>${_escape(fixed)}</li>';
      },
    );
    return output;
  }

  static String _renumberSubheadings(String html) {
    var chapterNumber = 0;
    return html.replaceAllMapped(_headingTag, (match) {
      final level = int.tryParse(match.group(1) ?? '3') ?? 3;
      final attributes = (match.group(2) ?? '').toLowerCase();
      final text = _plainText(match.group(3) ?? '');
      if (level == 2) {
        if (attributes.contains('appendix-heading')) {
          chapterNumber = 0;
          return match.group(0)!;
        }
        final leading = RegExp(r'^\s*(\d{1,3})\s*\.').firstMatch(text);
        chapterNumber = leading == null
            ? chapterNumber + 1
            : int.parse(leading.group(1)!);
        return match.group(0)!;
      }
      if (level != 3 || chapterNumber == 0) return match.group(0)!;
      final numbering = RegExp(r'^\s*(\d{1,3})(?:\s*\.\s*(\d{1,3}))?\s*\.\s*')
          .firstMatch(text);
      if (numbering == null) return match.group(0)!;
      final base = int.parse(numbering.group(1)!);
      if (base == chapterNumber) return match.group(0)!;
      final tail = numbering.group(2) ?? base.toString();
      final rest = text.substring(numbering.end);
      return '<h3${match.group(2)}>${_escape('$chapterNumber.$tail $rest')}</h3>';
    });
  }

  static String _dropEmptyChapters(String html) => html.replaceAll(
    RegExp(
      r'<div class="chapter-break"></div>\s*<h2[^>]*>[\s\S]{0,200}?</h2>\s*'
      r'(?=<div class="chapter-break"></div>|</body>)',
      caseSensitive: false,
    ),
    '',
  );

  static String _collapseBreaks(String html) {
    var output = html.replaceAll(
      RegExp(
        r'(?:<div class="chapter-break"></div>\s*){2,}',
        caseSensitive: false,
      ),
      '<div class="chapter-break"></div>\n',
    );
    output = output.replaceAll(
      RegExp(
        r'(<body[^>]*>)\s*<div class="chapter-break"></div>\s*',
        caseSensitive: false,
      ),
      r'$1',
    );
    output = output.replaceAll(
      RegExp(
        r'\s*<div class="chapter-break"></div>\s*(</body>)',
        caseSensitive: false,
      ),
      r'$1',
    );
    return output;
  }

  /// Canonicalises text nodes: strips the LaTeX residue and the internal
  /// pipeline phrases, never touching `<pre>`, `<code>`, `<style>` or `<script>`
  /// content.
  static String _sanitizeTextNodes(String html) {
    final masked = <String>[];
    String protect(String value) {
      masked.add(value);
      return '\uE100M${masked.length - 1}\uE101';
    }

    var work = html.replaceAllMapped(
      RegExp(r'<(pre|code|style|script)\b[\s\S]*?</\1>', caseSensitive: false),
      (match) => protect(match.group(0)!),
    );
    work = work.replaceAllMapped(RegExp(r'>([^<>]+)<'), (match) {
      final text = match.group(1)!;
      if (text.trim().isEmpty) return match.group(0)!;
      final cleaned = _cleanText(text);
      return cleaned == text ? match.group(0)! : '>$cleaned<';
    });
    for (var index = 0; index < masked.length; index++) {
      work = work.replaceAll('\uE100M$index\uE101', masked[index]);
    }
    return work;
  }

  static String _cleanText(String text) {
    var output = ResearchText.stripStraySyntheticTags(
      text.replaceAll(RegExp(r'\[H\d{1,4}\]'), ''),
    );
    output = _dropLeakSentences(output);
    output = _stripLatex(output);
    // The two repairs below must run even when the text node carries no
    // backslash or `$`, which is exactly how `O!(T;p;k)` and a stray
    // `aligned` keyword reach the exporter.
    output = output
        .replaceAllMapped(
          RegExp(r'O!\((.*?)\)'),
          (match) => 'O(${match.group(1)})',
        )
        .replaceAll(_standaloneAligned, ' ');
    output = _fillEmptyMathSlots(output);
    return output.replaceAll(RegExp(r'[ \t]{2,}'), ' ');
  }

  static String _dropLeakSentences(String text) {
    final matched = _leakPhrases.any(
      (phrase) => text.toLowerCase().contains(phrase.toLowerCase()),
    );
    if (!matched) return text;
    final sentences = text.split(RegExp(r'(?<=[.!?؟])\s+'));
    final kept = [
      for (final sentence in sentences)
        if (!_leakPhrases.any(
          (phrase) => sentence.toLowerCase().contains(phrase.toLowerCase()),
        ))
          sentence,
    ];
    return kept.join(' ').trim();
  }

  static const Map<String, String> _macroGlyphs = {
    r'\varepsilon': 'ε',
    r'\epsilon': 'ε',
    r'\vartheta': 'θ',
    r'\theta': 'θ',
    r'\gamma': 'γ',
    r'\delta': 'δ',
    r'\Delta': 'Δ',
    r'\sigma': 'σ',
    r'\Sigma': 'Σ',
    r'\lambda': 'λ',
    r'\mu': 'μ',
    r'\pi': 'π',
    r'\beta': 'β',
    r'\alpha': 'α',
    r'\omega': 'ω',
    r'\otimes': '⊗',
    r'\oplus': '⊕',
    r'\times': '×',
    r'\cdot': '·',
    r'\pm': '±',
    r'\sum': '∑',
    r'\prod': '∏',
    r'\int': '∫',
    r'\partial': '∂',
    r'\nabla': '∇',
    r'\infty': '∞',
    r'\le': '≤',
    r'\ge': '≥',
    r'\ne': '≠',
    r'\top': 'ᵀ',
    r'\quad': ' ',
    r'\qquad': ' ',
  };

  static final RegExp _fracMacro = RegExp(
    r'\\[dt]?frac\{([^{}]+)\}\{([^{}]+)\}',
  );
  static final RegExp _wrapMacro = RegExp(
    r'\\(?:mathcal|mathbb|mathbf|mathrm|text|operatorname|overrightarrow|'
    r'widehat|widetilde|overline|underline|hat|tilde|bar|vec|underbrace)'
    r'\{([^{}]*)\}',
  );

  static String _stripLatex(String text) {
    if (!text.contains(r'\') && !text.contains(r'$')) return text;
    var output = text
        .replaceAll(RegExp(r'\\(?:begin|end)\{[^{}]*\}'), ' ')
        .replaceAll(RegExp(r'\$([^$\n]{1,200})\$'), r'$1');
    for (var pass = 0; pass < 2; pass++) {
      output = output.replaceAllMapped(_fracMacro, (match) {
        return '(${match.group(1)})/(${match.group(2)})';
      });
      output = output.replaceAllMapped(_wrapMacro, (match) {
        return match.group(1) ?? '';
      });
    }
    // The registry's own table plus the shared [`ResearchText`] one: uppercase
    // Greek (`\Theta`, `\Gamma`, `\Lambda`), relations and `\mid` used to be
    // absent here, so each of them vanished into a blank space on its way out.
    final glyphs = <String, String>{
      ...ResearchText.latexGlyphs,
      ..._macroGlyphs,
    };
    final ordered = glyphs.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    for (final entry in ordered) {
      output = output.replaceAll(entry.key, entry.value);
    }
    output = output
        .replaceAll(RegExp(r'(?<![\w\\])aligned(?![\w])'), ' ')
        .replaceAllMapped(
          RegExp(r'O!\((.*?)\)'),
          (match) => 'O(${match.group(1)})',
        )
        .replaceAll(_latexCommandPattern, ' ');
    return output.replaceAll(RegExp(r'[ \t]{2,}'), ' ');
  }

  static String _rectifyCitations(String html) {
    final bibliography = _bibliography(html);
    if (bibliography.numbers.isEmpty) return html;
    final heading = _referencesHeading.firstMatch(html);
    if (heading == null) return html;
    var body = html.substring(0, heading.start);
    var references = html.substring(heading.start);
    final seen = <int>{};
    references = references.replaceAllMapped(_bibliographyEntry, (match) {
      final number = int.tryParse(match.group(1) ?? '');
      if (number == null) return match.group(0)!;
      if (seen.add(number)) return match.group(0)!;
      return '';
    });
    final masked = <String>[];
    body = body.replaceAllMapped(
      RegExp(r'<(pre|code)\b[\s\S]*?</\1>', caseSensitive: false),
      (match) {
        masked.add(match.group(0)!);
        return '\uE100C${masked.length - 1}\uE101';
      },
    );
    body = body.replaceAllMapped(RegExp(r'\s?\[(\d{1,3})\]'), (match) {
      final number = int.tryParse(match.group(1) ?? '');
      if (number == null || bibliography.numbers.contains(number)) {
        return match.group(0)!;
      }
      return '';
    });
    for (var index = 0; index < masked.length; index++) {
      body = body.replaceAll('\uE100C$index\uE101', masked[index]);
    }
    return '$body$references';
  }

  // ------------------------------------------------------------------- figures --

  static final RegExp _bareFigureImage = RegExp(
    r'''(?<!<figure class="chart-figure">)<img\b[^>]*src\s*=\s*["']data:image/(?:png|jpeg);base64,[^"']+["'][^>]*>''',
    caseSensitive: false,
  );

  static String _wrapBareFigures(String html) {
    var figureNumber = 0;
    return html.replaceAllMapped(_bareFigureImage, (match) {
      final tag = match.group(0)!;
      final alt = RegExp(
        r'''\balt\s*=\s*["']([^"']*)["']''',
        caseSensitive: false,
      ).firstMatch(tag);
      final caption = _decodeEntities(alt?.group(1) ?? '').trim();
      figureNumber++;
      return '<figure class="chart-figure">$tag'
          '<figcaption>Figure $figureNumber: '
          '${caption.isEmpty ? 'Automated simulation' : _escape(caption)}'
          '</figcaption></figure>';
    });
  }

  static String _collapseNestedFigures(String html) {
    final nested = RegExp(
      r'<figure class="chart-figure">\s*(<figure class="chart-figure">[\s\S]*?</figure>)[\s\S]*?</figure>',
      caseSensitive: false,
    );
    var output = html;
    while (nested.hasMatch(output)) {
      output = output.replaceAllMapped(nested, (match) => match.group(1)!);
    }
    return output;
  }

  // --------------------------------------------------------------------- style --

  static const String guardStyle = '''
    /* research-error-registry guard (docs/RESEARCH_ERRORS_AND_PREVENTION.md) */
    table { table-layout: fixed; word-wrap: break-word; }
    th, td { word-break: break-word; overflow-wrap: anywhere; }
    p, li, .math, .math-callout, .chart-figure { overflow-wrap: anywhere; }
    .chart-figure { page-break-inside: avoid; break-inside: avoid; }
    /* P2: six or more columns get a smaller font and never break mid-word, so a
       header stays "Benchmark", "diagnostic" and "Complexity". */
    table.wide-table { font-size: 8.5pt; }
    table.wide-table th, table.wide-table td {
      font-size: 8.5pt; word-break: normal; overflow-wrap: break-word;
    }
    /* E2: the canonical "N." prefix is already in the item text, so the list
       marker is suppressed, so a numbered item never prints its number twice. */
    ol.toc { list-style: none; list-style-type: none; margin: 0; padding: 0; }
    ol.toc li { list-style: none; list-style-type: none; }
''';

  /// Column count that switches a table into `wide-table` typography.
  static const int wideTableColumnThreshold = 6;

  /// Marks every table with six or more columns; the stylesheet then protects
  /// its headers from mid-word breaking.
  static String _markWideTables(String html) {
    if (!html.contains('<table')) return html;
    return html.replaceAllMapped(
      RegExp(r'<table([^>]*)>([\s\S]*?)</table>', caseSensitive: false),
      (match) {
        final attributes = match.group(1) ?? '';
        if (attributes.contains('wide-table')) return match.group(0)!;
        if (_columnCount(match.group(2) ?? '') < wideTableColumnThreshold) {
          return match.group(0)!;
        }
        return '<table${_withWideClass(attributes)}>${match.group(2)}</table>';
      },
    );
  }

  static String _withWideClass(String attributes) {
    final declared = RegExp(
      r'class\s*=\s*"([^"]*)"',
      caseSensitive: false,
    ).firstMatch(attributes);
    if (declared == null) return '$attributes class="wide-table"';
    final merged = '${declared.group(1)} wide-table'.trim();
    return attributes.replaceFirst(declared.group(0)!, 'class="$merged"');
  }

  static int _columnCount(String tableBody) {
    final row = RegExp(
      r'<tr[^>]*>([\s\S]*?)</tr>',
      caseSensitive: false,
    ).firstMatch(tableBody);
    if (row == null) return 0;
    return RegExp(
      r'<t[hd]\b',
      caseSensitive: false,
    ).allMatches(row.group(1) ?? '').length;
  }

  /// A container left behind by a moved table (or a writer that wrapped a table
  /// in a blockquote) renders as an empty box or an extra blank page. Chapter
  /// and page break markers are deliberately excluded: they are empty by design.
  static String _dropEmptyContainers(String html) {
    final emptyTableWrap = RegExp(
      r'<div\b[^>]*class="[^"]*(?:short-table|table-wrap|table-figure)[^"]*"'
      r'[^>]*>\s*</div>',
      caseSensitive: false,
    );
    final emptyQuote = RegExp(
      r'<blockquote\b[^>]*>\s*</blockquote>',
      caseSensitive: false,
    );
    var output = html;
    for (var pass = 0; pass < 5; pass++) {
      final cleaned = output
          .replaceAll(emptyTableWrap, '')
          .replaceAll(emptyQuote, '');
      if (cleaned == output) break;
      output = cleaned;
    }
    return output;
  }

  static String _styleOf(String html) {
    final buffer = StringBuffer();
    for (final match in RegExp(
      r'<style[^>]*>([\s\S]*?)</style>',
      caseSensitive: false,
    ).allMatches(html)) {
      buffer.writeln(match.group(1));
    }
    return buffer.toString();
  }

  static String _injectGuardStyle(String html) {
    final style = _styleOf(html);
    final complete =
        style.contains('table-layout: fixed') &&
        style.contains('word-wrap: break-word') &&
        style.contains('overflow-wrap: anywhere') &&
        style.contains('page-break-inside: avoid') &&
        style.contains('wide-table') &&
        style.contains('list-style: none');
    if (complete) return html;
    if (!html.contains('</style>')) return html;
    return html.replaceFirst('</style>', '$guardStyle</style>');
  }

  // -------------------------------------------------------------------- helpers --

  static String _maskNonContent(String html) => html.replaceAll(
    RegExp(r'<(style|script)\b[\s\S]*?</\1>', caseSensitive: false),
    ' ',
  );

  static String _maskCode(String html) => html.replaceAll(
    RegExp(r'<(pre|code)\b[\s\S]*?</\1>', caseSensitive: false),
    ' ',
  );

  static final RegExp _tag = RegExp(r'<[^>]*>');

  static String _plainText(String html) =>
      _decodeEntities(html.replaceAll(_tag, ' '))
          .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
          .trim();

  // Kept local: decodes &amp; first, so &amp;lt; becomes < (see html_text.dart).
  static String _decodeEntities(String text) => text
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&nbsp;', ' ');

  // Kept local: escapes only &, < and > so quotes stay literal in text nodes.
  static String _escape(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}
