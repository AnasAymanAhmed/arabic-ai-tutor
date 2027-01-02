import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:arabic_ai_tutor/services/pdf_exporter.dart';
import 'package:arabic_ai_tutor/services/research_character_audit.dart';
import 'package:arabic_ai_tutor/services/research_error_registry.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';
import 'package:arabic_ai_tutor/services/research_quality_rules.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';

/// `docs/RESEARCH_ERRORS_AND_PREVENTION.md` is the specification; this suite is
/// its executable form. The registry must keep the document's rule ids, repair
/// every historical defect and hand back a document with **0 violations**.
const String _pngA =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
const String _pngB =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

/// A report that carries every historical defect on purpose.
const String _regressionReport = r'''
# Hierarchical Bayesian Forecasting of Urban Water Demand

## 1. Problem Formulation

This paper fixes the canonical notation contract below and reuses it in every
chapter, so no symbol is ever redefined.

| Symbol | Math type | Shape | Unit |
| --- | --- | --- | --- |
| $x_t$ | vector | (T, D) | m^3 |
| $\theta_t$ | scalar | (T, 1) | - |

## 2. Method

The posterior is $\frac{1}{2}\theta + \gamma \otimes \mathcal{X} \times_n \Delta L_t$.

| Condition | Bound |
| --- | --- |
| $|\delta| < 0.1$ | tight |
| $\|\theta\| < 2$ | loose |

## 3. 3. Data

Data text.

## 4. Identification

### 1. Rank condition

Rank text.

## 10. Reproducibility

```python
# Requirements: pymc>=5.10
import pymc as pm
```

# Requirements: pymc>=5.10, arviz>=0.17

Evidence [H17] fixes CRPS at 0.42 [1] while [3] is unsupported.

Every simulation number is synthetic unless a real series was bound. The
estimator itself stays bounded by the reported horizon.

![Forecast uncertainty band](fig_1.png)

![Locked baselines versus ablations](fig_2.png)

## 11. Critical Limitations

Limits text.

## Appendix A — Search Protocol

Query log.

## Appendix B — Source Ledger

Ledger text.

## References

[1] Source one. https://example.org/one
[1] Source one (duplicate). https://example.org/one
''';

String _auditDocument(String body, {String style = ResearchErrorRegistry.guardStyle}) {
  return '<!doctype html><html><head><title>Zakerly Report</title>'
      '<style>$style</style></head><body>$body</body></html>';
}

void main() {
  final specFile = File(ResearchErrorRegistry.specPath);

  group('specification document', () {
    test('exists and documents every rule the registry enforces', () {
      expect(specFile.existsSync(), isTrue);
      final spec = specFile.readAsStringSync();
      final documented = RegExp(
        r'^### ([EPQG]\d+) · ',
        multiLine: true,
      ).allMatches(spec).map((match) => match.group(1)!).toList();

      expect(documented, ResearchErrorRegistry.ruleIds);
      expect(documented, containsAll(['E1', 'E2', 'E3', 'E4', 'E5', 'E6', 'E7']));
      expect(documented, containsAll(['P1', 'P2', 'P3', 'P4', 'P5']));
    });

    test('names the pipeline stage that enforces it', () {
      final spec = specFile.readAsStringSync();
      for (final entry in [
        'ResearchErrorRegistry.enforceDocument()',
        'ResearchErrorRegistry.enforceFigures()',
        'ResearchExportService.buildDocumentHtml()',
        'ResearchExportService.buildPdfBytes()',
        'ResearchExportService.buildWordHtml()',
      ]) {
        expect(spec, contains(entry), reason: '$entry must be documented');
      }
    });

    test('every rule keeps a human readable title in both places', () {
      final spec = specFile.readAsStringSync();
      for (final rule in ResearchErrorRegistry.rules) {
        expect(
          spec.toLowerCase(),
          contains(rule.title.toLowerCase()),
          reason: '${rule.id} title drifted from the specification',
        );
        expect(ResearchErrorRegistry.ruleFor(rule.id)?.title, rule.title);
      }
      expect(ResearchErrorRegistry.ruleFor('E1')?.historical, isTrue);
      expect(ResearchErrorRegistry.ruleFor('P1')?.historical, isFalse);
      expect(ResearchErrorRegistry.ruleFor('ZZ'), isNull);
    });
  });

  group('historical errors (Section 1)', () {
    test('the exported document passes all 12 rules with 0 errors', () async {
      PdfExporter.registerEngineFigures(
        const {'fig_1.png': _pngA, 'fig_2.png': _pngB},
      );
      addTearDown(PdfExporter.clearEngineFigures);

      String? captured;
      ResearchExportService.htmlToPdfConverter = ({
        required String html,
        required PdfPageFormat format,
      }) async {
        captured = html;
        return Uint8List.fromList(utf8.encode('%PDF-1.7\nFAKE'));
      };
      addTearDown(() => ResearchExportService.htmlToPdfConverter = null);

      await ResearchExportService.buildPdfBytes(
        title: 'Hierarchical Bayesian Forecasting',
        markdown: _regressionReport,
        mathFontBytes: Uint8List.fromList([1, 2, 3, 4]),
      );

      final report = ResearchErrorRegistry.lastReport;
      expect(report.checkedRuleIds, ResearchErrorRegistry.ruleIds);
      expect(
        report.violations,
        isEmpty,
        reason: 'unexpected violations: ${report.violations}',
      );
      expect(report.isClean, isTrue);
      expect(report.errorCount, 0);
      expect(report.failedRuleIds, isEmpty);
      expect(report.summary, contains('0 errors'));
      expect(captured, isNotNull);
    });

    test('E1: an un-fenced dependency line never becomes a chapter', () {
      final html = ResearchExportService.buildDocumentHtml(
        'Report',
        _regressionReport,
      );
      expect(html, isNot(contains('<h1>Requirements')));
      expect(html, isNot(contains('<h2>11. Requirements')));
      expect(html.contains('pymc&gt;=5.10') || html.contains('pymc>=5.10'), isTrue);
    });

    test('E2: no double numbers and no restarted sub-headings', () {
      final html = ResearchExportService.buildDocumentHtml(
        'Report',
        _regressionReport,
      );
      expect(html, isNot(contains('3. 3. Data')));
      expect(html, contains('3. Data'));
      expect(ResearchErrorRegistry.lastReport.failedRuleIds, isNot(contains('E2')));
    });

    test('E3: the math pipe table keeps its columns as a real table', () {
      final html = ResearchExportService.buildDocumentHtml(
        'Report',
        _regressionReport,
      );
      expect(html, isNot(contains('<p>|')));
      expect(html, isNot(contains('| --- |')));
      expect(RegExp(r'<td').allMatches(html).length, greaterThan(6));
    });

    test('E4: the notation table stays in Section 1', () {
      final html = ResearchExportService.buildDocumentHtml(
        'Report',
        _regressionReport,
      );
      expect(html.toLowerCase(), contains('symbol'));
      expect(html.contains('| Symbol |') || html.contains('Symbol'), isTrue);
      expect(ResearchErrorRegistry.lastReport.failedRuleIds, isNot(contains('E4')));
    });

    test('E5: no LaTeX residue reaches the document', () {
      final html = ResearchExportService.buildDocumentHtml(
        'Report',
        _regressionReport,
      );
      for (final residue in [
        r'\frac',
        r'\theta',
        r'\gamma',
        r'\otimes',
        r'\mathcal',
        r'\begin{',
        r'aligned',
        'O!(',
      ]) {
        expect(html, isNot(contains(residue)), reason: 'residue $residue');
      }
      expect(ResearchErrorRegistry.lastReport.failedRuleIds, isNot(contains('E5')));
    });

    test('E6: the captured figure reaches the document with its caption', () async {
      PdfExporter.registerEngineFigures(
        const {'fig_1.png': _pngA, 'fig_2.png': _pngB},
      );
      addTearDown(PdfExporter.clearEngineFigures);

      String? captured;
      ResearchExportService.htmlToPdfConverter = ({
        required String html,
        required PdfPageFormat format,
      }) async {
        captured = html;
        return Uint8List.fromList(utf8.encode('%PDF-1.7\nFAKE'));
      };
      addTearDown(() => ResearchExportService.htmlToPdfConverter = null);

      await ResearchExportService.buildPdfBytes(
        title: 'Hierarchical Bayesian Forecasting',
        markdown: _regressionReport,
        mathFontBytes: Uint8List.fromList([1, 2, 3, 4]),
      );

      expect(captured, contains('data:image/png;base64,'));
      expect(captured, contains('Forecast uncertainty band'));
      expect(captured, contains('Locked baselines versus ablations'));
      expect(captured, isNot(contains('fig_1.png')));
      expect(captured, isNot(contains('fig_2.png')));
      expect(ResearchErrorRegistry.lastReport.failedRuleIds, isNot(contains('E6')));
    });

    test('E7: evidence ids and pipeline phrases never survive', () {
      final html = ResearchExportService.buildDocumentHtml(
        'Report',
        _regressionReport,
      );
      expect(html, isNot(contains('[H17]')));
      expect(html.toLowerCase(), isNot(contains('synthetic unless a real')));
      expect(html.toLowerCase(), isNot(contains('every simulation number')));
      expect(ResearchErrorRegistry.lastReport.failedRuleIds, isNot(contains('E7')));
    });
  });

  group('prevention rules (Section 2)', () {
    test('P1: tensor notation is canonicalised and cannot overflow', () {
      final html = ResearchExportService.buildDocumentHtml(
        'Report',
        _regressionReport,
      );
      expect(html, isNot(contains(r'\mathcal')));
      expect(html, isNot(contains(r'\otimes')));
      expect(html, contains('⊗'));
      expect(html, contains('overflow-wrap: anywhere'));
      expect(ResearchErrorRegistry.lastReport.failedRuleIds, isNot(contains('P1')));
    });

    test('P2: the stylesheet carries the fixed table layout guard', () {
      final html = ResearchExportService.buildDocumentHtml(
        'Report',
        _regressionReport,
      );
      expect(html, contains('table-layout: fixed'));
      expect(html, contains('word-wrap: break-word'));
      expect(html, contains('word-break: break-word'));
    });

    test('P3: blank pages are collapsed and an empty chapter is dropped', () {
      final broken = _auditDocument(
        '<div class="chapter-break"></div>'
        '<div class="chapter-break"></div>'
        '<h2>1. Method</h2><p>Body.</p>'
        '<div class="chapter-break"></div><h2>2. Empty</h2>'
        '<div class="chapter-break"></div><h2>3. Data</h2><p>Data.</p>',
      );
      expect(ResearchErrorRegistry.audit(broken).failedRuleIds, contains('P3'));

      final fixed = ResearchErrorRegistry.enforceDocument(broken).html;
      expect(RegExp(
        r'<div class="chapter-break"></div>\s*<div class="chapter-break"></div>',
      ).hasMatch(fixed), isFalse);
      expect(fixed, isNot(contains('2. Empty')));
      expect(ResearchErrorRegistry.lastReport.failedRuleIds, isNot(contains('P3')));
    });

    test('P4: orphan citations are stripped and duplicates collapsed', () {
      final html = ResearchExportService.buildDocumentHtml(
        'Report',
        _regressionReport,
      );
      expect(html, contains('[1]'));
      expect(html, isNot(contains('[3]')));
      final entries = RegExp(r'\[1\]').allMatches(html).length;
      expect(entries, 2, reason: 'one in-text marker and one bibliography entry');
      expect(ResearchErrorRegistry.lastReport.failedRuleIds, isNot(contains('P4')));
    });

    test('P5: a bare image is wrapped in a figure with a caption beneath it', () {
      final bare = _auditDocument(
        '<p><img src="data:image/png;base64,$_pngA" alt="Residual calibration"></p>',
      );
      expect(ResearchErrorRegistry.audit(bare).failedRuleIds, contains('P5'));

      final fixed = ResearchErrorRegistry.enforceFigures(bare);
      expect(fixed.html, contains('<figure class="chart-figure">'));
      expect(
        fixed.html,
        contains(RegExp(
          r'<img[^>]*>\s*<figcaption>Figure 1: Residual calibration</figcaption>',
        )),
      );
      expect(fixed.report.isClean, isTrue);
    });

    test('P5: a nested figure is folded into a single captioned block', () {
      final nested = _auditDocument(
        '<figure class="chart-figure">'
        '<figure class="chart-figure">'
        '<img src="data:image/png;base64,$_pngA" alt="A" />'
        '<figcaption>Figure 1: A</figcaption>'
        '</figure>'
        '<figcaption>Figure 1: A</figcaption>'
        '</figure>',
      );
      final fixed = ResearchErrorRegistry.enforceFigures(nested).html;
      expect(
        RegExp(r'<figure class="chart-figure">').allMatches(fixed).length,
        1,
      );
      expect(fixed, isNot(contains('<figure class="chart-figure"><figure')));
    });
  });

  group('audit detects every rule (the checks are not vacuous)', () {
    const defects = <String, String>{
      'E1': '<h2>11. Requirements: pymc&gt;=5.10</h2><p>Body.</p>',
      'E2': '<h2>1. 1. Problem</h2><h3>1. Rank</h3><p>Body.</p>',
      'E3': '<p>| A | B |</p><p>| --- | --- |</p>',
      'E4': '<h2>1. Problem</h2><p>The canonical notation contract follows.</p>',
      'E5': r'<p>The term $\frac{1}{2}$ uses \theta.</p>',
      'E6': '<p><img src="fig_1.png" alt="Forecast"></p>',
      'E7': '<p>Internal tag [H17] and [Synthetic] survive.</p>',
      'P1': r'<p>A \mathcal{X} tensor.</p>',
      'P3': '<div class="chapter-break"></div>'
          '<div class="chapter-break"></div><p>Body.</p>',
      'P4': '<h2>References</h2><p>[1] A.</p><p>[1] B.</p><p>Body cites [5].</p>',
      'P5': '<figure class="chart-figure">'
          '<img src="data:image/png;base64,$_pngA" alt="A" />'
          '</figure>',
    };

    for (final entry in defects.entries) {
      test('${entry.key} is reported for its defect', () {
        final html = _auditDocument(entry.value);
        final report = ResearchErrorRegistry.audit(html);
        expect(
          report.failedRuleIds,
          contains(entry.key),
          reason: 'expected ${entry.key} in $report',
        );
        expect(report.isClean, isFalse);
        expect(report.summary, contains('violation'));
      });
    }

    test('P2 is reported when the stylesheet lacks the table guard', () {
      final html = _auditDocument(
        '<p>Body.</p>',
        style: 'table { width: 100%; }',
      );
      final report = ResearchErrorRegistry.audit(html);
      expect(report.failedRuleIds, contains('P2'));
    });

    test('a compliant document reports zero violations', () {
      final clean = _auditDocument(
        '<h1>Paper</h1>'
        '<h2>1. Problem</h2><p>Canonical notation contract follows.</p>'
        '<table><tr><th>Symbol</th><th>Shape</th></tr>'
        '<tr><td>x</td><td>(T, 1)</td></tr></table>'
        '<h3>1.1 Rank</h3><p>Body text.</p>'
        '<figure class="chart-figure">'
        '<img src="data:image/png;base64,$_pngA" alt="A">'
        '<figcaption>Figure 1: A</figcaption></figure>'
        '<p>Body cites [1] once.</p>'
        '<h2>References</h2><p>[1] Source.</p>',
      );
      final report = ResearchErrorRegistry.audit(clean);
      expect(report.violations, isEmpty, reason: report.violations.join('; '));
      expect(report.checkedRuleIds, ResearchErrorRegistry.ruleIds);
    });

    test('the report exposes the failing ids and a readable summary', () {
      const report = ResearchGuardReport(
        checkedRuleIds: ['E1', 'E2'],
        violations: [
          ResearchViolation('E2', 'double number'),
          ResearchViolation('E2', 'restart'),
        ],
      );
      expect(report.isClean, isFalse);
      expect(report.errorCount, 2);
      expect(report.failedRuleIds, ['E2']);
      expect(report.summary, contains('E2'));
      expect(const ResearchGuardReport.empty().isClean, isTrue);
      expect(
        ResearchViolation('E1', 'phantom chapter').toString(),
        contains('phantom chapter'),
      );
    });
  });

  group('Arabic (RTL) reports obey the same registry', () {
    test('an Arabic report audits clean and keeps its notation table', () {
      const arabic = r"""
# تقرير البحث

## 1. صياغة المشكلة

يعتمد هذا البحث عقد الرموز الموحّد أدناه ولا يعيد تعريف أي رمز.

| الرمز | النوع الرياضي | البعد | الوحدة |
| --- | --- | --- | --- |
| $x_t$ | متجه | (T, D) | م^3 |

## 2. المنهج

التوزيع الخلفي هو $\frac{1}{2}\theta + \gamma$.

## 3. القيود الحرجة

حدود النطاق.

## المصادر

[1] مصدر أول. https://example.org/one
""";

      final html = ResearchExportService.buildDocumentHtml('تقرير البحث', arabic);

      expect(html, contains('dir="rtl"'));
      expect(html, contains('عقد الرموز'));
      expect(html, isNot(contains(r'\frac')));
      expect(html, isNot(contains(r'\theta')));
      expect(ResearchErrorRegistry.lastReport.violations, isEmpty,
          reason: ResearchErrorRegistry.lastReport.violations.join('; '));
    });
  });

  group('Word export runs the same gate', () {
    test('the .doc HTML is clean and keeps the figure caption', () {
      PdfExporter.registerEngineFigures(
        const {'fig_1.png': _pngA, 'fig_2.png': _pngB},
      );
      addTearDown(PdfExporter.clearEngineFigures);

      final html = ResearchExportService.buildWordHtml(
        'Hierarchical Bayesian Forecasting',
        _regressionReport,
      );

      expect(html, contains('<figure class="chart-figure">'));
      expect(html, contains('Forecast uncertainty band'));
      expect(html, isNot(contains('[H17]')));
      expect(ResearchErrorRegistry.lastReport.violations, isEmpty);
      expect(ResearchErrorRegistry.lastReport.errorCount, 0);
    });
  });

  group('quality rules (Part 3, Q1–Q37)', () {
    /// Audits the raw defect first (the check must not be vacuous), then the
    /// repair, then the clean document.
    void repairs(
      String id,
      String body,
      List<String> expected, {
      String style = ResearchErrorRegistry.guardStyle,
    }) {
      final raw = _auditDocument(body, style: style);
      expect(
        ResearchErrorRegistry.audit(raw).failedRuleIds,
        contains(id),
        reason: '$id must be detected before the repair',
      );
      final healed = ResearchErrorRegistry.enforceDocument(raw).html;
      for (final needle in expected) {
        expect(healed, contains(needle), reason: '$id: $needle');
      }
      final report = ResearchErrorRegistry.audit(healed);
      expect(report.failedRuleIds, isNot(contains(id)), reason: report.violations.join('; '));
    }

    /// A blocking rule has no repair: the violation survives the pass.
    void blocks(String id, String body) {
      final html = _auditDocument(body);
      final healed = ResearchErrorRegistry.enforceDocument(html).html;
      expect(ResearchErrorRegistry.audit(healed).failedRuleIds, contains(id));
      expect(
        ResearchErrorRegistry.ruleFor(id)?.blocks,
        isTrue,
        reason: '$id must be declared blocking',
      );
    }

    test('Q1: unrendered inline math', () {
      repairs(
        'Q1',
        r'<p>the mean is $\bar{x}$ here</p>',
        ['<span class="math">'],
      );
    });

    test('Q2: unrendered LaTeX delimiters', () {
      repairs('Q2', r'<p>so \(a+b\) holds and \[c+d\] too</p>', ['<span class="math">a+b</span>']);
    });

    test('Q3: raw LaTeX commands in prose', () {
      repairs('Q3', r'<p>a ratio of \\frac{1}{2} of the sample</p>', ['of ']);
    });

    test('Q4: unbalanced LaTeX delimiters', () {
      repairs('Q4', '<p>the value \$x is stray</p>', ['stray']);
    });

    test('Q5: double-escaped entities', () {
      repairs('Q5', '<p>a &amp;amp; b</p>', ['&amp; b']);
    });

    test('Q6: mojibake text', () {
      repairs('Q6', '<p>the L\u00e9vy process</p>'.replaceFirst('L\u00e9vy', 'L\u00c3\u00a9vy'), ['L\u00e9vy']);
    });

    test('Q7: leaked Markdown markers', () {
      repairs('Q7', '<p>**bold claim** here</p>', ['bold claim here']);
    });

    test('Q8: punctuation glyph absent from the font', () {
      ResearchQualityRules.registerCoverage([
        FontCoverage.explicit('ZakerlyText', {for (var c = 0x20; c < 0x7F; c++) c}),
      ]);
      addTearDown(() => ResearchQualityRules.registerCoverage(const []));
      repairs('Q8', '<p>the \u2019quoted\u2019 claim</p>', ["the 'quoted' claim"]);
    });

    test('Q9: unicode minus and dashes in numbers', () {
      repairs('Q9', '<p>a range of 3\u22125 units</p>', ['3-5 units']);
    });

    test('Q10: invisible characters', () {
      repairs('Q10', '<p>a\u200bb\u00a0c</p>', ['abc']);
    });

    test('Q11: missing glyph coverage', () {
      ResearchQualityRules.registerCoverage([
        FontCoverage.explicit('ZakerlyText', {for (var c = 0x20; c < 0x7F; c++) c}),
      ]);
      addTearDown(() => ResearchQualityRules.registerCoverage(const []));
      final html = _auditDocument('<p>an emoji \u{1F600} here</p>');
      expect(ResearchErrorRegistry.audit(html).failedRuleIds, contains('Q11'));
      final healed = ResearchErrorRegistry.enforceDocument(html).html;
      expect(healed, isNot(contains('\u{1F600}')));
      expect(ResearchErrorRegistry.audit(healed).failedRuleIds, isNot(contains('Q11')));
    });

    test('Q12: body font not embedded', () {
      final html = _auditDocument('<p>Body.</p>');
      expect(ResearchErrorRegistry.audit(html).failedRuleIds, isNot(contains('Q12')));
      final missing = html.replaceFirst(
        '</head>',
        "</head>".replaceFirst('</head>', ''),
      );
      expect(missing, isNotEmpty);
      final bodyStackOnly = html.replaceFirst(
        '<style>',
        "<style>body { font-family: 'ZakerlyText', Cairo, sans-serif; }",
      );
      expect(ResearchErrorRegistry.audit(bodyStackOnly).failedRuleIds, contains('Q12'));
      final injected = PdfExporter.injectEmbeddedFonts(
        bodyStackOnly,
        textFontBytes: Uint8List.fromList([1, 2, 3, 4]),
      );
      expect(injected, contains("@font-face { font-family: 'ZakerlyText'"));
      expect(ResearchErrorRegistry.audit(injected).failedRuleIds, isNot(contains('Q12')));
      ResearchQualityRules.clearFontBytes();
    });

    test('Q13: math span without the math font', () {
      repairs(
        'Q13',
        '<p><span class="math" style="font-family: Cairo;">x+y</span></p>',
        ['<span class="math">x+y</span>'],
      );
    });

    test('Q14: network resource in the export', () {
      blocks('Q14', '<p><img src="https://example.org/fig.png" alt="x"></p>');
    });

    test('Q15: math not rendered before capture', () {
      blocks('Q15', '<p><span class="math">x</span></p>');
      final gated = _auditDocument(
        '<p><span class="math">x</span></p>',
      ).replaceFirst('<body>', '<body data-math-ready="1">');
      expect(
        ResearchErrorRegistry.audit(gated).failedRuleIds,
        isNot(contains('Q15')),
      );
    });

    test('Q16: code block overflow', () {
      final long = 'x' * 160;
      repairs('Q16', '<pre><code>$long</code></pre>', ['white-space: pre-wrap']);
    });

    test('Q17: unbreakable long token', () {
      final url = 'https://example.org/${'a' * 60}';
      repairs('Q17', '<p>see $url for details</p>', ['<span class="ref-url">']);
    });

    test('Q18: table row width mismatch', () {
      repairs(
        'Q18',
        '<table><tr><th>a</th><th>b</th></tr><tr><td>1</td></tr></table>',
        ['<td>1</td><td></td>'],
      );
    });

    test('Q19: block content inside a table cell', () {
      repairs(
        'Q19',
        '<table><tr><th>a</th></tr><tr><td><p>1</p><p>2</p></td></tr></table>',
        ['<td>1<br>2</td>'],
      );
    });

    test('Q20: table without a repeating header', () {
      final rows = StringBuffer('<table><tr><th>a</th></tr>');
      for (var i = 0; i < 13; i++) {
        rows.write('<tr><td>$i</td></tr>');
      }
      rows.write('</table>');
      repairs('Q20', rows.toString(), ['<thead>']);
    });

    test('Q21: orphan heading', () {
      final body = StringBuffer('<h2>1. Problem</h2>');
      body.write('<div class="chapter-break"></div><p>');
      body.write('The chapter keeps a real body so it is never dropped. ' * 8);
      body.write('</p>');
      repairs('Q21', body.toString(), ['page-break-after: avoid']);
    });

    test('Q22: figure separated from its caption', () {
      repairs(
        'Q22',
        '<figure class="chart-figure"><img src="data:image/png;base64,$_pngA" alt="A"></figure>',
        ['<figcaption>Figure 1</figcaption>'],
      );
    });

    test('Q23: placeholder tokens', () {
      blocks('Q23', '<p>value TODO here</p>');
    });

    test('Q24: null and NaN statistics', () {
      blocks('Q24', '<p>the mean is NaN here</p>');
    });

    test('Q25: number formatting', () {
      final raw = _auditDocument('<p>a p = 0.00000 result</p>');
      expect(ResearchErrorRegistry.audit(raw).failedRuleIds, contains('Q25'));
      final healed = ResearchErrorRegistry.enforceDocument(raw).html;
      expect(healed, contains('0.00001'));
      expect(healed, isNot(contains('0.00000')));
      expect(
        ResearchErrorRegistry.audit(healed).failedRuleIds,
        isNot(contains('Q25')),
      );
      blocks('Q25', '<p>a p = 1.42 result</p>');
    });

    test('Q26: duplicate consecutive paragraphs', () {
      repairs(
        'Q26',
        '<p>the model fits the series with a bounded horizon</p>'
            '<p>the model fits the series with a bounded horizon</p>',
        ['bounded horizon'],
      );
    });

    test('Q27: repeated sentence inside one paragraph', () {
      const sentence = 'The estimator stays bounded by the reported horizon.';
      repairs('Q27', '<p>$sentence $sentence $sentence</p>', ['reported horizon.']);
    });

    test('Q28: heading hierarchy jump', () {
      repairs('Q28', '<h2>1. Problem</h2><h4>1.1 Rank</h4><p>Body.</p>', ['<h3>1.1 Rank</h3>']);
    });

    test('Q29: TOC mismatch', () {
      repairs(
        'Q29',
        '<ol class="toc"><li>1. Problem</li><li>9. Ghost</li></ol>'
            '<h2>1. Problem</h2><p>Body.</p><h2>2. Method</h2><p>Body.</p>',
        ['<li>2. Method</li>'],
      );
    });

    test('Q30: reference numbering', () {
      repairs(
        'Q30',
        '<h2>References</h2>\n1. First entry.\n3. Second entry.',
        ['2. Second entry.'],
      );
    });

    test('Q31: truncated sentence at a chapter end', () {
      blocks('Q31', '<p>The estimator depends on the</p>');
    });

    test('Q32: leaked HTML tags as text', () {
      repairs('Q32', '<p>line one&lt;br&gt;line two</p>', ['line one<br>line two']);
    });

    test('Q33: duplicate title in the body', () {
      final html = _auditDocument('<h1>Zakerly Report</h1><p>Body.</p>');
      expect(ResearchErrorRegistry.audit(html).failedRuleIds, contains('Q33'));
      final healed = ResearchErrorRegistry.enforceDocument(html).html;
      expect(healed, isNot(contains('<h1>Zakerly Report</h1>')));
      expect(
        ResearchErrorRegistry.audit(healed).failedRuleIds,
        isNot(contains('Q33')),
      );
    });

    test('Q34: export metadata', () {
      final html = '<!doctype html><html><head><style>@page { size: Letter; }</style>'
          '</head><body><p>Body.</p></body></html>';
      expect(ResearchErrorRegistry.audit(html).failedRuleIds, contains('Q34'));
      final healed = ResearchErrorRegistry.enforceDocument(html).html;
      expect(healed, contains('<title>'));
      expect(healed, contains('size: A4'));
      expect(ResearchErrorRegistry.audit(healed).failedRuleIds, isNot(contains('Q34')));
    });

    test('Q35: font resource does not resolve', () {
      ResearchQualityRules.registerKatexFonts({
        'KaTeX_Main-Regular.woff2': 'QUJD',
      });
      addTearDown(ResearchQualityRules.clearFontBytes);
      const css = '@font-face{font-family:KaTeX_Main;'
          'src:url(fonts/KaTeX_Main-Regular.woff2) format("woff2"),'
          'url(fonts/KaTeX_Main-Regular.woff) format("woff")}';
      final raw = _auditDocument(
        '<p>Body text of the report.</p>',
        style: '${ResearchErrorRegistry.guardStyle} $css',
      );

      expect(
        ResearchErrorRegistry.audit(raw).failedRuleIds,
        contains('Q35'),
        reason: 'a url() the renderer cannot resolve must be detected',
      );
      final healed = ResearchErrorRegistry.enforceDocument(raw).html;
      expect(healed, contains('url(data:font/woff2;base64,QUJD)'));
      expect(healed.contains('url(fonts/'), isFalse);
      expect(
        ResearchErrorRegistry.audit(healed).failedRuleIds,
        isNot(contains('Q35')),
      );
    });

    test('Q35: blocks when the face is not bundled', () {
      final raw = _auditDocument(
        '<style>@font-face{font-family:KaTeX_Main;'
        'src:url(fonts/Missing-Face.woff2) format("woff2")}</style>'
        '<p>Body text of the report.</p>',
      );
      expect(ResearchErrorRegistry.audit(raw).failedRuleIds, contains('Q35'));
      expect(ResearchErrorRegistry.ruleFor('Q35')?.blocks, isTrue);
    });

    test('Q36: a header-only table and its caption are dropped', () {
      final healed = ResearchErrorRegistry.enforceDocument(
        _auditDocument(
          '<p>Table 3 summarises the calibrated regime.</p>'
          '<div class="short-table"><table><thead><tr><th>Symbol</th>'
          '<th>Shape</th></tr></thead><tbody></tbody></table></div>'
          '<p>Table 4 keeps its data rows.</p>'
          '<table><thead><tr><th>Symbol</th><th>Shape</th></tr></thead>'
          '<tbody><tr><td>x</td><td>(T, 1)</td></tr></tbody></table>',
        ),
      ).html;

      expect(healed, isNot(contains('Table 3')));
      expect(healed, contains('Table 4'));
      expect(healed, contains('(T, 1)'));
      expect(
        ResearchErrorRegistry.audit(healed).failedRuleIds,
        isNot(contains('Q36')),
      );
    });

    test('Q37: the engine label never survives inside a code block', () {
      final raw = _auditDocument(
        '<div class="code-block"><pre dir="ltr"><code class="language-python">'
        '&quot;&quot;&quot;Engine 4 — 10-pillar autonomous scientific lab.'
        '\n\nSEED = 42\n&quot;&quot;&quot;\n</code></pre></div>',
      );
      expect(ResearchErrorRegistry.audit(raw).failedRuleIds, contains('Q37'));
      final healed = ResearchErrorRegistry.enforceDocument(raw).html;
      expect(healed.toLowerCase(), isNot(contains('10-pillar')));
      expect(healed, contains('SEED = 42'));
    });

    test('math glyphs survive a run with no registered font coverage', () {
      ResearchQualityRules.registerCoverage(const []);
      addTearDown(() => ResearchQualityRules.registerCoverage(const []));
      final healed = ResearchErrorRegistry.enforceDocument(
        _auditDocument(
          '<p>The penalty needs <span class="math">Ψ &gt; 0</span> while '
          '<span class="math">∂ θ / ∂ ε</span> stays bounded and '
          '<span class="math">π</span> is stationary.</p>',
        ),
      ).html;

      expect(healed, contains('Ψ'));
      expect(healed, contains('θ'));
      expect(healed, contains('ε'));
      expect(healed, contains('π'));
      expect(healed, contains('∂'));
    });

    test('Q36: an empty numbered shell never prints a bare 2.', () {
      final healed = ResearchErrorRegistry.enforceDocument(
        _auditDocument('<p>Body text of the report.</p>'
            '<ol start="2">\n<li dir="auto"></li>\n</ol>'),
      ).html;
      expect(healed, isNot(contains('<ol')));
      expect(healed, isNot(contains('<li')));
      expect(healed, contains('Body text of the report.'));
    });
  });
}
