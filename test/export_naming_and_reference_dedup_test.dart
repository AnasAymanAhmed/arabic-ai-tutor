import 'dart:convert';
import 'dart:io';

import 'package:arabic_ai_tutor/models/research_pdf_style.dart';
import 'package:arabic_ai_tutor/services/research_error_registry.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';
import 'package:arabic_ai_tutor/utils/research_text.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _manuscript = r'''
# Spatio-Temporal Tensor Forecasting under Levy Jumps

## 1. Problem Formulation

The latent field is a Levy-driven tensor with a hierarchical prior [1].

## 2. Methodology

The estimator is hierarchical and Bayesian [1] and the ablation baseline is [3].

## 3. Data and Feasibility

Data text.

## 4. Identification

Identification text.

## 5. Prior Specification

Prior text.

## 6. Computation

Computation text.

## 7. Results

Results text.

## 8. Ablations

Ablation text.

## 9. Discussion

Discussion text.

## 10. Reproducibility

Reproducibility text.

## 11. Critical Limitations

Limitation text.

## Appendix A — Search Protocol

Query log.

## Appendix B — Source Ledger

Ledger text.

## References

[1] Author, A. (2020). Hierarchical Bayesian forecasting of demand. https://doi.org/10.1000/ABC

[2] Author, B. (2021). Tensor factor models for time series. https://doi.org/10.1000/def

[3] Author, A. (2020). Hierarchical Bayesian forecasting of demand. https://doi.org/10.1000/abc
''';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => Directory.systemTemp.path,
    );
  });

  group('topic-based export file names', () {
    test('the standard and luxury templates never share a file name', () {
      final standard = ResearchExportService.exportFileName(
        title: 'Hierarchical Bayesian Tensor Forecasting',
        style: ResearchPdfStyle.standard,
      );
      final luxury = ResearchExportService.exportFileName(
        title: 'Hierarchical Bayesian Tensor Forecasting',
        style: ResearchPdfStyle.luxury,
      );
      final word = ResearchExportService.exportFileName(
        title: 'Hierarchical Bayesian Tensor Forecasting',
        word: true,
      );

      expect(standard, 'Hierarchical_Bayesian_Tensor_Forecasting_Standard.pdf');
      expect(luxury, 'Hierarchical_Bayesian_Tensor_Forecasting_Luxury.pdf');
      expect(word, 'Hierarchical_Bayesian_Tensor_Forecasting.doc');
      expect(standard, isNot(luxury));
    });

    test('the name is a filesystem-safe slug of the topic', () {
      final name = ResearchExportService.exportFileName(
        title: r'MCMC / Lévy: "jumps" & tensor*modes?',
        style: ResearchPdfStyle.standard,
      );
      expect(name, 'MCMC_Levy_jumps_tensor_modes_Standard.pdf');
      expect(RegExp(r'[<>:"/\\|?*]').hasMatch(name), isFalse);
      expect(name, endsWith('_Standard.pdf'));
    });

    test('the slug never exceeds the documented length', () {
      final long = List.filled(40, 'Tensor').join(' ');
      final slug = ResearchExportService.topicSlug(long);
      expect(
        slug.length,
        lessThanOrEqualTo(ResearchExportService.maxFileNameSlug),
      );
      expect(slug, isNot(endsWith('_')));
      expect(slug, isNot(contains('__')));
    });

    test('an Arabic topic keeps its letters', () {
      final name = ResearchExportService.exportFileName(
        title: 'نمذجة السلاسل الزمنية الهرمية',
        style: ResearchPdfStyle.luxury,
      );
      expect(name, 'نمذجة_السلاسل_الزمنية_الهرمية_Luxury.pdf');
    });

    test('a duplicated title marker never reaches the file name', () {
      final name = ResearchExportService.exportFileName(
        title: 'Spatio-Temporal Tensor Model_1',
        style: ResearchPdfStyle.luxury,
      );
      expect(name, 'Spatio-Temporal_Tensor_Model_Luxury.pdf'.replaceAll('-', '_'));
      expect(name.contains('_1'), isFalse);
    });

    test('an Arabic-only topic is not replaced by the generic title', () {
      const markdown = '''# نمذجة السلاسل الزمنية الهرمية

## 1. المشكلة

نص عربي فقط يصف المشكلة الإحصائية بدقة.

## 2. المنهجية

نص عربي يصف المنهجية.
''';
      final title = ResearchExportService.resolveReportTitle(
        'Academic Research Report',
        markdown,
      );
      expect(title, contains('نمذجة'));
      expect(
        ResearchExportService.exportFileName(
          title: title,
          style: ResearchPdfStyle.luxury,
        ),
        isNot(startsWith('Academic_Research_Report')),
      );
    });

    test('an empty title falls back to a timestamped report name', () {
      final name = ResearchExportService.exportFileName(
        title: '   ',
        style: ResearchPdfStyle.standard,
        now: DateTime(2027, 1, 1, 13, 45, 6),
      );
      expect(name, 'Research_Report_20270101_134506.pdf');
    });

    test('the written file carries the topic name', () async {
      final directory = await Directory.systemTemp.createTemp('export-name');
      addTearDown(() => directory.delete(recursive: true));
      ResearchExportService.htmlToPdfConverter = ({
        required String html,
        required PdfPageFormat format,
      }) async => Uint8List.fromList(utf8.encode('%PDF-1.7\n${html.length}'));
      addTearDown(() => ResearchExportService.htmlToPdfConverter = null);

      final pdf = await ResearchExportService.exportPdf(
        title: 'Spatio-Temporal Tensor Forecasting',
        markdown: _manuscript,
        style: ResearchPdfStyle.luxury,
        outputDirectory: directory.path,
      );
      expect(
        pdf.uri.pathSegments.last,
        'Spatio_Temporal_Tensor_Forecasting_Luxury.pdf',
      );
      expect(pdf.existsSync(), isTrue);

      final word = await ResearchExportService.exportWord(
        title: 'Spatio-Temporal Tensor Forecasting',
        markdown: _manuscript,
        outputDirectory: directory.path,
      );
      expect(
        word.uri.pathSegments.last,
        'Spatio_Temporal_Tensor_Forecasting.doc',
      );
    });
  });

  group('reference deduplication by DOI and title', () {
    test('a DOI differing only in letter case is the same reference', () {
      expect(
        ResearchText.referenceDoi('https://doi.org/10.1000/ABC'),
        ResearchText.referenceDoi('https://doi.org/10.1000/abc'),
      );
      expect(ResearchText.referenceDoi('No identifier here'), isNull);
    });

    test('the normalized title drops authors, year, URL and punctuation', () {
      expect(
        ResearchText.referenceTitle(
          'Author, A. (2020). Hierarchical Bayesian Forecasting of Demand. '
          'https://doi.org/10.1000/abc',
        ),
        'hierarchical bayesian forecasting of demand',
      );
      expect(
        ResearchText.titleSimilarity(
          'hierarchical bayesian forecasting of demand',
          'hierarchical bayesian forecasting of demand',
        ),
        1.0,
      );
    });

    test('the bibliography keeps one entry and rewrites the citation', () {
      final normalized = ResearchExportService.normalizeReferencesSection(
        _manuscript,
        isEnglish: true,
      );

      expect('[1]'.allMatches(normalized).length, greaterThanOrEqualTo(2));
      expect(normalized, isNot(contains('[3]')));
      expect(normalized, contains('Hierarchical Bayesian forecasting'));
      // The in-text citation of the dropped duplicate now points at [1].
      expect(normalized, contains('the ablation baseline is [1]'));
      expect(normalized, contains('[2] Author, B. (2021)'));
      expect(RegExp(r'^\[3\]', multiLine: true).hasMatch(normalized), isFalse);
    });

    test('the rendered document has no duplicate bibliography entry', () async {
      final html = ResearchExportService.buildWordHtml('Paper', _manuscript);
      final bibliography = html.substring(html.indexOf('References'));
      expect(bibliography, isNot(contains('[3]')));
      expect(ResearchErrorRegistry.lastReport.failedRuleIds, isEmpty);
    });
  });

  group('Greek letters and diacritics survive the export', () {
    test('a decomposed accent is recomposed', () {
      expect(
        ResearchText.composeLatinDiacritics('Le\u0301vy jumps'),
        'Lévy jumps',
      );
      // Math accents are never folded into a Latin letter.
      expect(
        ResearchText.composeLatinDiacritics('R\u0302 and O\u0302'),
        'R\u0302 and O\u0302',
      );
    });

    test('slugs fold accents without losing the word', () {
      expect(ResearchText.foldLatinAccents('Lévy-driven'), 'Levy-driven');
    });

    test('the rendered document keeps Levy, Greek and operators', () async {
      const manuscript = r'''
# Levy Jumps

## 1. Problem Formulation

The latent field $x_t$ follows a Lévy process with $\theta$, $\gamma$ and
$\delta$ parameters, so $\theta \in \Theta$ and $x \in \mathbb{R}^d$.

## 2. Method

The prior is $\beta$ with $\kappa$ and $\epsilon$, and the tensor product is
$\mathcal{X} \times_1 G \otimes \nu(dz) \odot \Delta L_t$.

## 3. Data

Data.

## 4. Identification

Identification.

## 5. Prior

Prior.

## 6. Computation

Computation.

## 7. Results

Results.

## 8. Ablations

Ablations.

## 9. Discussion

Discussion.

## 10. Reproducibility

Reproducibility.

## 11. Limitations

Limitations.
''';
      final html = ResearchExportService.buildWordHtml('Paper', manuscript);
      for (final glyph in [
        'Lévy',
        'θ',
        'γ',
        'δ',
        'β',
        'κ',
        'ε',
        'Θ',
        '∈',
        '⊗',
        '⊙',
      ]) {
        expect(
          html,
          contains(glyph),
          reason: '$glyph vanished from the export',
        );
      }
      expect(ResearchErrorRegistry.lastReport.failedRuleIds, isEmpty);
    });

    test('the body font stack never leads with the math font', () async {
      final html = ResearchExportService.buildWordHtml('Paper', _manuscript);
      for (final style in RegExp(r'body\s*\{([^}]*)\}').allMatches(html)) {
        final family = RegExp(
          r'font-family\s*:([^;]+)',
          caseSensitive: false,
        ).firstMatch(style.group(1) ?? '');
        if (family == null) continue;
        final first = family.group(1)!.split(',').first.trim();
        expect(first.toLowerCase(), isNot(contains('notosansmath')));
      }
      // The math font still typesets the math runs.
      expect(html, contains(".math, .math-callout, .frac"));
      expect(html, contains('NotoSansMath'));
    });

    test('a math-font body stack is reported and repaired', () {
      final broken =
          '<!doctype html><html><head><style>'
          "body { font-family: 'NotoSansMath', 'DejaVu Sans', serif; }"
          '</style></head><body><h2>1. One</h2><p>Lévy body.</p></body></html>';
      final report = ResearchErrorRegistry.audit(broken);
      expect(report.failedRuleIds, contains('P12'));

      final healed = ResearchErrorRegistry.healUntilClean(broken);
      expect(healed.report.failedRuleIds, isNot(contains('P12')));
      expect(healed.html, isNot(contains("font-family: 'NotoSansMath'")));
    });
  });

  group('the new rules are enforced, not just documented', () {
    test('P9 and P10 are part of the machine-readable registry', () {
      expect(
        ResearchErrorRegistry.ruleIds,
        containsAll(['P9', 'P10', 'P11', 'P12']),
      );
      expect(
        ResearchErrorRegistry.ruleFor('P10')?.title,
        'Duplicate references under different indices (same DOI or title)',
      );
    });

    test('P10 reports two indices that carry the same DOI', () {
      final report = ResearchErrorRegistry.audit(
        '<!doctype html><html><head><style>${ResearchErrorRegistry.guardStyle}'
        '</style></head><body><h2>1. One</h2><p>Body.</p>'
        '<h2>References</h2>'
        '<p>[1] A. Author (2020). Bayesian tensor forecasting. '
        'https://doi.org/10.1000/abc</p>'
        '<p>[2] A. Author (2020). Bayesian tensor forecasting. '
        'https://doi.org/10.1000/ABC</p></body></html>',
      );
      expect(report.failedRuleIds, contains('P10'));
    });

    test('P11 reports a decomposed accent', () {
      final report = ResearchErrorRegistry.audit(
        '<!doctype html><html><head><style>${ResearchErrorRegistry.guardStyle}'
        '</style></head><body><h2>1. One</h2><p>Le\u0301vy jumps.</p>'
        '</body></html>',
      );
      expect(report.failedRuleIds, contains('P11'));
    });
  });
}
