import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:arabic_ai_tutor/services/pdf_exporter.dart';
import 'package:arabic_ai_tutor/services/research_error_registry.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';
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
  return '<!doctype html><html><head><style>$style</style></head>'
      '<body>$body</body></html>';
}

void main() {
  final specFile = File(ResearchErrorRegistry.specPath);

  group('specification document', () {
    test('exists and documents every rule the registry enforces', () {
      expect(specFile.existsSync(), isTrue);
      final spec = specFile.readAsStringSync();
      final documented = RegExp(
        r'^### ([EP]\d+) · ',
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
}
