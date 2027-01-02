import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:arabic_ai_tutor/controllers/chat_controller.dart';
import 'package:arabic_ai_tutor/models/research_pdf_style.dart';
import 'package:arabic_ai_tutor/services/pdf_exporter.dart';
import 'package:arabic_ai_tutor/services/research_error_registry.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';
import 'package:arabic_ai_tutor/widgets/message_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String pngA =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
const String pngB =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';
const String pngC =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC';

/// A manuscript that carries every defect `Report_11`, `Report_13` and
/// `Report_14` shipped, plus the future tensor / Lévy failure modes of
/// `docs/RESEARCH_ERRORS_AND_PREVENTION.md`.
const String bugLoadedManuscript = r'''
# Spatio-Temporal Tensor Forecasting under Lévy Jumps

## 1. Problem Formulation

This paper fixes the Canonical Notation and Dimensionality Contract below and
reuses it in every chapter.

| Symbol | Math type | Shape | Unit |
| --- | --- | --- | --- |
| $x_t$ | tensor | (T, D, C) | m^3 |
| $\mathcal{X}$ | tensor | (T, D1, D2) | - |

The posterior is $\frac{1}{2}\theta + \gamma \otimes \mathcal{X} \times_1
\Delta L_t$ with $\odot$ mixing.

## 2. Methodology

### 1. Rank condition

The rank condition holds for the identified model, and the estimator stays
consistent under every reported horizon of the simulation study.

## 3. Data and Feasibility

![Forecast uncertainty band](fig_1_forecast_uncertainty.png)

| Condition | Bound | Note |
| --- | --- | --- |
| $|\delta| < 0.1$ | tight | **bold** |
| $\|\theta\| < 2$ | loose | $\nu(dz)$ |

## 4. Identification

Identification rests on the rank condition of Section 2 and on the jump
intensity that the Lévy measure defines for every horizon.

## 5. Prior Specification

#### Canonical Notation and Dimensionality Contract

| Symbol | Math type | Shape | Unit |
| --- | --- | --- | --- |
| $x_t$ | tensor | (T, D, C) | m^3 |

The inverse-gamma prior is Inv-Gamma( , \beta_0) and the indicator is I( ).

## 6. Computation

```python
# Requirements: pymc>=5.10
import pymc as pm

pm.sample(draws=2000, tune=1000)
```

# Requirements: pymc>=5.10, arviz>=0.17

The sampler runs four chains so the gradient check stays meaningful for every
seeded draw of the posterior surface.

## 7. Results

The baseline comparison is summarised in the tables of the appendix and the
calibration residuals stay inside the reported band.

## 8. Ablations

![Baseline ablation benchmark](fig_2_baseline_ablation_bench.png)

Short note.

## 9. Discussion

![Calibration residuals](fig_3_calibration_residuals.png)

The canonical notation contract is restated here.

The complexity is O!(T;p;k) and the aligned block follows.
\begin{aligned}
a &= b \\
c &= d
\end{aligned}

## 10. Reproducibility

Every reported number comes from executed stdout. ResearchIR locks the
notation. The protocol is theoretical. Every simulation number is synthetic.
No empirical results are claimed. Evidence [H17] fixes CRPS at 0.42 [1] while
[3] is unsupported.

## 11. Critical Limitations

The computational cost grows with the number of tensor modes and the horizon.

## 12. Writer Added Section

This closing paragraph was added by the writer after the locked structure and
must never become a twelfth chapter of the published report.

## 13. Another Phantom Chapter

A second stray section that used to open a blank page inside the exported PDF.

## Appendix A — Search Protocol

Query log.

## Appendix B — Source Ledger

Ledger text.

## References

[1] Scott, S. L. (2014). Bayesian Structural Time Series. https://example.org/bsts

[1] Scott, S. L. (2014). Bayesian Structural Time Series. https://example.org/bsts

[2] Wiener, N. (1949). Extrapolation and Smoothing. https://example.org/wiener
''';

Map<String, dynamic> _documentMessage() => {
  'role': 'ai',
  'modelId': 'research-mode',
  'researchPath': 'academic',
  'researchDepth': 'high',
  'researchDirectPdf': true,
  'researchDocumentTitle': 'Spatio-Temporal Tensor Forecasting',
  'researchPageCount': 21,
  'researchAbstract': 'A tensor-valued state space model with Lévy jumps.',
  'researchFullMarkdown': bugLoadedManuscript,
  'text': bugLoadedManuscript,
  'researchSources': [
    {'title': 'Bayesian Structural Time Series', 'uri': 'https://example.org/bsts'},
  ],
};

/// Body of the numbered chapter [number] of the assembled document.
String _chapterBody(String html, int number) {
  final pattern = RegExp(
    '<h2[^>]*>\\s*$number\\.\\s[\\s\\S]*?</h2>([\\s\\S]*?)(?=<h2|</body>)',
    caseSensitive: false,
  );
  final match = pattern.firstMatch(html);
  return match?.group(1) ?? '';
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.path,
    );
  });

  tearDown(() {
    ChatController.shareFileHandler = null;
    ResearchExportService.htmlToPdfConverter = null;
    PdfExporter.clearEngineFigures();
  });

  group('Direct PDF share buttons (2x2 grid)', () {
    testWidgets('renders the four export buttons and no saved-file shortcut', (
      tester,
    ) async {
      final actions = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              msg: _documentMessage(),
              isLastAi: true,
              isLoading: false,
              onEdit: () {},
              onRegenerate: () {},
              onResearchAction: actions.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('PDF قياسي'), findsOneWidget);
      expect(find.text('PDF فاخر'), findsOneWidget);
      expect(find.text('تحميل Word (.doc)'), findsOneWidget);
      expect(find.text('عرض المصادر'), findsOneWidget);

      expect(find.text('فتح الملف المحفوظ'), findsNothing);
      expect(find.text('تحميل / فتح ملف PDF'), findsNothing);

      await tester.tap(find.text('PDF قياسي'));
      await tester.tap(find.text('PDF فاخر'));
      await tester.tap(find.text('تحميل Word (.doc)'));

      expect(actions, [
        'export-pdf-standard',
        'export-pdf-luxury',
        'export-word',
      ]);
    });

    for (final action in ['export-pdf-standard', 'export-pdf-luxury']) {
      test('$action builds a non-empty PDF and opens the share sheet', () async {
        PdfExporter.registerEngineFigures(
          const {
            'fig_1_forecast_uncertainty.png': pngA,
            'fig_2_baseline_ablation_bench.png': pngB,
            'fig_3_calibration_residuals.png': pngC,
          },
        );

        String? capturedHtml;
        ResearchExportService.htmlToPdfConverter = ({
          required String html,
          required PdfPageFormat format,
        }) async {
          capturedHtml = html;
          return Uint8List.fromList(
            utf8.encode('%PDF-1.7\n${html.length}'),
          );
        };

        final shared = <String>[];
        ChatController.shareFileHandler = (path, subject) async {
          shared.add(path);
        };

        final controller = ChatController();
        addTearDown(controller.dispose);
        final message = _documentMessage();
        final failures = <String>[];

        await controller.handleResearchExportAction(
          action,
          message,
          title: 'Spatio-Temporal Tensor Forecasting',
          showMessage: failures.add,
        );

        expect(failures, isEmpty);
        final export = message['researchExport'] as Map;
        final file = File(export['path'] as String);
        expect(await file.exists(), isTrue);
        expect(await file.readAsBytes(), isNotEmpty);
        expect(export['format'], 'pdf');

        // The template the button promises is the template that was built.
        final luxury = action == 'export-pdf-luxury';
        expect(
          capturedHtml,
          luxury
              ? contains('<body class="luxury"')
              : contains('<body class="standard"'),
        );
        expect(capturedHtml, contains('data:image/png;base64,'));
        expect(
          shared,
          [export['path']],
          reason: 'the system share sheet must open right after the export',
        );
      });
    }
  });

  group('Proactive self-healing pipeline', () {
    setUp(() {
      PdfExporter.registerEngineFigures(
        const {
          'fig_1_forecast_uncertainty.png': pngA,
          'fig_2_baseline_ablation_bench.png': pngB,
          'fig_3_calibration_residuals.png': pngC,
        },
      );
    });

    for (final style in ResearchPdfStyle.values) {
      test('the bug-loaded manuscript leaves 0 defects in ${style.name}', () async {
        final (html, report) = await ResearchExportService.prepareDocumentHtml(
          title: 'Spatio-Temporal Tensor Forecasting',
          markdown: bugLoadedManuscript,
          style: style,
          mathFontBytes: Uint8List.fromList([1, 2, 3, 4]),
        );

        expect(
          report.violations,
          isEmpty,
          reason: report.violations.join('; '),
        );
        expect(report.checkedRuleIds, ResearchErrorRegistry.ruleIds);
        expect(ResearchErrorRegistry.lastReport.isClean, isTrue);
        expect(
          style == ResearchPdfStyle.luxury,
          html.contains('<body class="luxury"'),
        );

        // A. Strict 11-chapter lock: chapters 1..11 and nothing beyond.
        expect(
          RegExp(r'<h2[^>]*>\s*(\d{1,2})\.')
              .allMatches(html)
              .map((match) => int.parse(match.group(1)!))
              .toList(),
          List<int>.generate(11, (index) => index + 1),
        );
        expect(html, contains('Appendix A'));
        expect(html, contains('Appendix B'));
        // The stray chapters are folded into Chapter 11, never dropped.
        expect(html, contains('Writer Added Section'));
      });
    }

    test('historical and future defects are repaired in the rendered stream', () async {
      final (html, _) = await ResearchExportService.prepareDocumentHtml(
        title: 'Spatio-Temporal Tensor Forecasting',
        markdown: bugLoadedManuscript,
        mathFontBytes: Uint8List.fromList([1, 2, 3, 4]),
      );

      // A. Code shielding: the dependency comment never becomes a chapter.
      expect(
        RegExp(r'<h[12][^>]*>[^<]*Requirements').hasMatch(html),
        isFalse,
      );

      // B. Single clean numbering in the body and in the table of contents.
      expect(html, isNot(contains('1. 1. ')));
      expect(html, contains('2.1 Rank condition'));

      // C. The notation table appears exactly once, in Chapter 1.
      final notationTables = RegExp(r'<table[\s\S]*?</table>')
          .allMatches(html)
          .where((match) => match.group(0)!.contains('Symbol'))
          .length;
      expect(notationTables, 1, reason: 'the locked contract is rendered once');
      expect(html, isNot(contains('is restated here')));

      // D. Math-aware table cells survive as real cells.
      expect(_chapterBody(html, 3), contains('tight'));
      expect(RegExp(r'<p[^>]*>\s*\|').hasMatch(html), isFalse);

      // E. Unicode math, tensor operators and empty slots.
      expect(html, isNot(contains(r'\theta')));
      expect(html, isNot(contains(r'\times_')));
      expect(html, contains('θ'));
      expect(html, contains('⊗'));
      expect(html, contains('⊙'));
      expect(html, contains('×₁'));
      expect(html, isNot(contains('Inv-Gamma( ,')));
      expect(html, contains('Inv-Gamma(·,'));
      expect(html, isNot(contains('O!(')));
      expect(html, isNot(contains('aligned')));

      // F. Zero internal leakage.
      for (final phrase in [
        '[H17]',
        'ResearchIR',
        'executed stdout',
        'The protocol is theoretical',
        'simulation number is synthetic',
        'No empirical results are claimed',
      ]) {
        expect(html, isNot(contains(phrase)), reason: phrase);
      }

      // G. Figures live in Chapter 7, keep their caption and never split a page.
      final chapterSeven = _chapterBody(html, 7);
      expect(chapterSeven, contains('<figure class="chart-figure">'));
      expect(chapterSeven, contains('<figcaption'));
      expect(chapterSeven, contains('data:image/png;base64,'));
      expect(_chapterBody(html, 3), isNot(contains('data:image/png;base64,')));
      expect(html, contains('page-break-inside: avoid'));

      // G. Near-empty chapter starts no new page.
      expect(
        RegExp(
          r'<div class="chapter-break"></div>\s*<h2[^>]*>\s*8\.',
        ).hasMatch(html),
        isFalse,
      );

      // Citations map 1-to-1 onto the bibliography.
      expect(html, isNot(contains('[3]')));
      expect('[1]'.allMatches(html).length, greaterThan(0));
    });

    test('the Word export runs through the same gate', () async {
      final html = ResearchExportService.buildWordHtml(
        'Spatio-Temporal Tensor Forecasting',
        bugLoadedManuscript,
      );

      expect(ResearchErrorRegistry.lastReport.violations, isEmpty);
      expect(html, contains('<figure class="chart-figure">'));
      expect(html, isNot(contains('[H17]')));
      expect(html, isNot(contains('1. 1. ')));
      expect(html, isNot(contains('Inv-Gamma( ,')));
    });

    test('the PDF byte pipeline never writes a defective document', () async {
      String? captured;
      ResearchExportService.htmlToPdfConverter = ({
        required String html,
        required PdfPageFormat format,
      }) async {
        captured = html;
        return Uint8List.fromList(utf8.encode('%PDF-1.7\nFAKE'));
      };

      final bytes = await ResearchExportService.buildPdfBytes(
        title: 'Spatio-Temporal Tensor Forecasting',
        markdown: bugLoadedManuscript,
        mathFontBytes: Uint8List.fromList([1, 2, 3, 4]),
      );

      expect(bytes, isNotEmpty);
      expect(captured, isNotNull);
      expect(ResearchErrorRegistry.lastReport.isClean, isTrue);
      expect(
        ResearchErrorRegistry.lastReport.checkedRuleIds,
        ResearchErrorRegistry.ruleIds,
      );
    });
  });

  group('New registry rules are not vacuous', () {
    test('E8 reports a phantom twelfth chapter', () {
      final report = ResearchErrorRegistry.audit(
        '<!doctype html><html><head><style>${ResearchErrorRegistry.guardStyle}'
        '</style></head><body><h2>1. One</h2><p>Body.</p>'
        '<h2>12. Writer Added</h2><p>Body.</p></body></html>',
      );
      expect(report.failedRuleIds, contains('E8'));
    });

    test('E9 reports an orphaned notation paragraph', () {
      final report = ResearchErrorRegistry.audit(
        '<!doctype html><html><head><style>${ResearchErrorRegistry.guardStyle}'
        '</style></head><body><h2>1. One</h2>'
        '<p>The canonical notation contract follows.</p>'
        '<p>Nothing else.</p></body></html>',
      );
      expect(report.failedRuleIds, contains('E9'));
    });

    test('P6 reports an empty math argument', () {
      final report = ResearchErrorRegistry.audit(
        '<!doctype html><html><head><style>${ResearchErrorRegistry.guardStyle}'
        '</style></head><body><h2>1. One</h2>'
        '<p>The prior is Inv-Gamma( , beta).</p></body></html>',
      );
      expect(report.failedRuleIds, contains('P6'));
    });

    test('P7 reports a figure outside the results chapter', () {
      final report = ResearchErrorRegistry.audit(
        '<!doctype html><html><head><style>${ResearchErrorRegistry.guardStyle}'
        '</style></head><body>'
        '<h2>1. One</h2><p>Body.</p>'
        '<figure class="chart-figure">'
        '<img src="data:image/png;base64,$pngA" alt="A">'
        '<figcaption>Figure 1: A</figcaption></figure>'
        '<h2>7. Results</h2><p>Body.</p>'
        '<h2>8. Ablations</h2><p>Body.</p>'
        '</body></html>',
      );
      expect(report.failedRuleIds, contains('P7'));
    });

    test('P8 reports a near-empty chapter on a forced break', () {
      final report = ResearchErrorRegistry.audit(
        '<!doctype html><html><head><style>${ResearchErrorRegistry.guardStyle}'
        '</style></head><body><h2>1. One</h2><p>Body.</p>'
        '<div class="chapter-break"></div><h2>2. Two</h2><p>Short.</p>'
        '</body></html>',
      );
      expect(report.failedRuleIds, contains('P8'));
    });
  });

  group('Five reported PDF formatting glitches', () {
    const glitchManuscript = r'''
# Spatio-Temporal Tensor Forecasting under Levy Jumps

## 1. 1. Problem Formulation

We model the latent field. The symbols, dimensions and domains are locked in the
contract table below.

The prior is $\text{Inv-Gamma}(\alpha, \beta_0)$ with $\Theta_{step}$ fixed and
the posterior is KL(\pi_0 | \pi_\delta) with $\hat{R}$ and $\epsilon_{t}$.

Every reported number comes from executed stdout. The pre-flight linter accepted
every pillar before execution. Falsification rules from ResearchIR fix the
baselines.

## 4. Methodology

| Benchmark | diagnostic | Complexity | RMSE | Time (s) | Notes |
| --- | --- | --- | --- | --- | --- |
| BSTS | $|\delta| < 0.1$ | $O(T p^2)$ | 0.41 | 12.5 | stable |
| SARIMA | ok | $O(T)$ | 0.55 | 3.1 | baseline |

| Symbol | Type | Shape | Unit / Domain |
| --- | --- | --- | --- |
| $\Theta_{step}$ | vector | $p$ | $R^p$ |

## 7. Implementation

The cost is $O!(T;p;k)$ and the environment is
\begin{aligned} a &= b \end{aligned}.

## 11. Conclusion

We close the report.
''';

    test('one Table of Contents number and no list marker', () {
      final html = ResearchExportService.buildWordHtml(
        'Paper',
        glitchManuscript,
      );
      final toc = RegExp(
        r'<ol class="toc">([\s\S]*?)</ol>',
      ).firstMatch(html)!.group(1)!;
      expect(toc, contains('1. Problem Formulation'));
      expect(toc, isNot(contains('1. 1.')));
      expect(html, isNot(contains('1. 1. ')));
      // The canonical number is in the item text, so the marker must be off.
      expect(
        RegExp(
          r'ol\.toc\s*\{\s*list-style:\s*none',
        ).hasMatch(html),
        isTrue,
      );
    });

    test('the notation table is pinned directly below its introduction', () {
      final html = ResearchExportService.buildWordHtml(
        'Paper',
        glitchManuscript,
      );
      final intro = html.indexOf('locked in the');
      final after = html.substring(intro);
      final table = after.indexOf('<table');
      final nextParagraph = after.indexOf('<p ', table == -1 ? 0 : table);
      expect(table, greaterThan(-1));
      expect(
        nextParagraph == -1 || nextParagraph > table,
        isTrue,
        reason: 'the locked table must follow the paragraph that announces it',
      );
      expect(after.substring(0, table), isNot(contains('</table>')));
    });

    test('math pipes never shift a table column', () {
      final html = ResearchExportService.buildWordHtml(
        'Paper',
        glitchManuscript,
      );
      // Each `<tr>` segment runs up to the next `<tr>` (the renderer emits no
      // closing tag), so the row that carries BSTS is the whole benchmark row.
      final row = html.split('<tr>').firstWhere((part) => part.contains('BSTS'));
      expect(RegExp(r'<td\b').allMatches(row).length, 6);
      expect(row, contains('∣δ∣'));
      expect(row, isNot(contains(r'$')));
      expect(row, isNot(contains(r'\mid')));
    });

    test('uppercase Greek, conditional bars and complexity survive', () {
      final html = ResearchExportService.buildWordHtml(
        'Paper',
        glitchManuscript,
      );
      expect(html, contains('Θ'));
      expect(html, contains('Inv-Gamma('));
      expect(html, contains('π<sub>0</sub>'));
      expect(html, contains('R̂'));
      expect(html, contains('O(T;p;k)'));
      expect(html, isNot(contains(r'O!(')));
      expect(html, isNot(contains(r'$1')));
      expect(html, isNot(contains('aligned')));
      expect(html, isNot(contains(r'\Theta')));
    });

    test('internal audit sentences never reach the reader', () {
      final html = ResearchExportService.buildWordHtml(
        'Paper',
        glitchManuscript,
      );
      expect(html, isNot(contains('executed stdout')));
      expect(html, isNot(contains('pre-flight linter')));
      expect(html, isNot(contains('ResearchIR')));
      expect(html, isNot(contains('10-pillar')));
    });

    test('six-column tables are protected as wide tables', () {
      final html = ResearchExportService.buildWordHtml(
        'Paper',
        glitchManuscript,
      );
      expect(html, contains('class="wide-table"'));
      expect(html, contains('table.wide-table'));
      expect(ResearchErrorRegistry.lastReport.isClean, isTrue);
    });
  });

  group('Export never blocks the UI isolate', () {
    test('the PDF assembly runs while the main isolate keeps ticking', () async {
      final manuscript = StringBuffer('# Large Report\n\n');
      for (var chapter = 1; chapter <= 11; chapter++) {
        manuscript.writeln('## $chapter. Chapter $chapter\n');
        for (var section = 1; section <= 4; section++) {
          manuscript.writeln('### $chapter.$section Section\n');
          for (var paragraph = 0; paragraph < 6; paragraph++) {
            manuscript.writeln(
              'The latent field \$\\mathcal{X}_{t}\$ follows a Lévy process '
              'with \$\\nu(dz)\$ and KL(\\pi_0 | \\pi_\\delta) drift; the cost '
              'is \$O!(T;p;k)\$ with \$\\Theta_{step}\$ fixed. ' * 3,
            );
            manuscript.writeln();
          }
        }
      }
      String? captured;
      ResearchExportService.htmlToPdfConverter = ({
        required String html,
        required PdfPageFormat format,
      }) async {
        captured = html;
        return Uint8List.fromList(utf8.encode('%PDF-1.7\nFAKE'));
      };

      var ticks = 0;
      final timer = Timer.periodic(
        const Duration(milliseconds: 10),
        (_) => ticks++,
      );
      final bytes = await ResearchExportService.buildPdfBytes(
        title: 'Large Report',
        markdown: manuscript.toString(),
        mathFontBytes: Uint8List.fromList([1, 2, 3, 4]),
      );
      timer.cancel();

      expect(bytes, isNotEmpty);
      expect(captured, isNotNull);
      expect(
        ticks,
        greaterThan(3),
        reason: 'the UI isolate must keep running during the assembly',
      );
      expect(
        ResearchErrorRegistry.lastReport.isClean,
        isTrue,
        reason: ResearchErrorRegistry.lastReport.violations.join('; '),
      );
    });
  });
}
