/// Machine-readable enforcement of `docs/RESEARCH_ERRORS_AND_PREVENTION.md`.
///
/// Every rule in the specification carries a stable id (`E1`…`E7` for the
/// historical defects, `P1`…`P5` for the anticipated ones). This registry holds
/// the same ids, repairs what is deterministic and audits the produced document
/// before it becomes a PDF or a Word file.
///
/// An audit violation is a run diagnostic for the developer, never text for the
/// reader: the export must always produce a document.
class ResearchRule {
  const ResearchRule(this.id, this.title, {required this.historical});

  final String id;
  final String title;
  final bool historical;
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
  });

  const ResearchGuardReport.empty()
    : checkedRuleIds = const [],
      violations = const [];

  final List<String> checkedRuleIds;
  final List<ResearchViolation> violations;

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
  static const List<ResearchRule> rules = [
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
  ];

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
    output = _downgradeCodeHeadings(output); // E1
    output = _collapseDoubleNumbers(output); // E2
    output = _renumberSubheadings(output); // E2
    output = _dropEmptyChapters(output); // P3
    output = _collapseBreaks(output); // P3
    output = _sanitizeTextNodes(output); // E5, E7, P1
    output = _rectifyCitations(output); // P4
    output = _injectGuardStyle(output); // P1, P2, P5
    // The PDF and Word entry points embed the captured figures afterwards, so a
    // bare payload is not a defect at this stage (see [enforceFigures]).
    final report = audit(output, figures: figures, figuresEmbedded: false);
    lastReport = report;
    return (html: output, report: report);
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
    _auditTables(prose, document, fail);
    _auditNotation(document, prose, fail);
    _auditLatexAndLeaks(prose, fail);
    _auditMathOverflow(prose, html, fail);
    _auditFigures(document, figures, figuresEmbedded, fail);
    _auditPageBreaks(document, fail);
    _auditCitations(prose, fail);

    return ResearchGuardReport(
      checkedRuleIds: ruleIds,
      violations: violations,
    );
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
        final doubled = RegExp(r'^\s*(\d{1,3})\s*\.\s*\1\s*\.').firstMatch(text);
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

  // ----------------------------------------------------------------------- E3 --

  static void _auditTables(
    String prose,
    String document,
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
  }

  // ----------------------------------------------------------------------- E4 --

  static final RegExp _notationMention = RegExp(
    r'canonical\s+notation|notation\s*(?:&|and)\s*(?:dimensionality|dimensio)'
    r'|symbol\s+dictionary|عقد\s*الرموز|جدول\s*الرموز|الرموز\s*والأبعاد',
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
  }

  // -------------------------------------------------------------------- E5/E7 --

  static const List<String> _latexCommands = [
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
  ];

  static final RegExp _latexCommandPattern = RegExp(
    '\\\\\\b(?:${_latexCommands.join('|')})\\b',
  );

  static final RegExp _rawDollarMath = RegExp(r'\$[^$\n]{1,200}\$');
  static final RegExp _corruptedComplexity = RegExp(r'O!\(');
  static final RegExp _standaloneAligned = RegExp(r'(?<![\w\\])aligned(?![\w])');

  static const List<String> _leakPhrases = [
    'synthetic unless a real',
    'every simulation number is synthetic',
    'all simulation numbers are synthetic',
    'no empirical results are claimed',
    'no empirical results are reported',
    'theoretical protocol',
    'not executed',
    '10-pillar',
    '10 pillar',
    'as an AI',
    'language model',
    'automated pipeline',
    'لا توجد مصادر كافية',
    'المصادر المتاحة محدودة',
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
    if (RegExp(
      r'\[(?:\s*synthetic\s*|اصطناعي)\]',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(text)) {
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
      fail('P1', 'structural math macro reached the document: ${macro.group(0)}');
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
    if (figuresEmbedded && hasBareImage && _chartFigure.allMatches(document).isEmpty) {
      fail('P5', 'a data image was emitted outside a captioned figure');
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
        fail('P4', 'in-text citation [${match.group(1)}] has no bibliography entry');
      }
    }
  }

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
      final numbering = RegExp(
        r'^\s*(\d{1,3})(?:\s*\.\s*(\d{1,3}))?\s*\.\s*',
      ).firstMatch(text);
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
      RegExp(
        r'<(pre|code|style|script)\b[\s\S]*?</\1>',
        caseSensitive: false,
      ),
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
    var output = text
        .replaceAll(RegExp(r'\[H\d{1,4}\]'), '')
        .replaceAll(
          RegExp(r'\[\s*(?:synthetic|اصطناعي)\s*\]', caseSensitive: false),
          '',
        );
    output = _dropLeakSentences(output);
    output = _stripLatex(output);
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

  static final RegExp _fracMacro = RegExp(r'\\[dt]?frac\{([^{}]+)\}\{([^{}]+)\}');
  static final RegExp _wrapMacro = RegExp(
    r'\\(?:mathcal|mathbb|mathbf|mathrm|text|operatorname|overrightarrow|'
    r'widehat|widetilde|overline|underline|hat|tilde|bar|vec|underbrace)'
    r'\{([^{}]*)\}',
  );

  static String _stripLatex(String text) {
    if (!text.contains(r'\') && !text.contains(r'$')) return text;
    var output = text
        .replaceAll(
          RegExp(r'\\(?:begin|end)\{[^{}]*\}'),
          ' ',
        )
        .replaceAll(RegExp(r'\$([^$\n]{1,200})\$'), r'$1');
    for (var pass = 0; pass < 2; pass++) {
      output = output.replaceAllMapped(_fracMacro, (match) {
        return '(${match.group(1)})/(${match.group(2)})';
      });
      output = output.replaceAllMapped(_wrapMacro, (match) {
        return match.group(1) ?? '';
      });
    }
    final ordered = _macroGlyphs.entries.toList()
      ..sort((a, b) => b.key.length.compareTo(a.key.length));
    for (final entry in ordered) {
      output = output.replaceAll(entry.key, entry.value);
    }
    output = output
        .replaceAll(RegExp(r'(?<![\w\\])aligned(?![\w])'), ' ')
        .replaceAll(RegExp(r'O!\((.*?)\)'), r'O($1)')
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
      RegExp(
        r'<(pre|code)\b[\s\S]*?</\1>',
        caseSensitive: false,
      ),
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
''';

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
        style.contains('page-break-inside: avoid');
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

  static String _plainText(String html) => _decodeEntities(
    html.replaceAll(_tag, ' '),
  ).replaceAll(RegExp(r'[ \t]{2,}'), ' ').trim();

  static String _decodeEntities(String text) => text
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&nbsp;', ' ');

  static String _escape(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}
