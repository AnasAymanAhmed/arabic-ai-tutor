import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('builds an RTL Word-compatible HTML document with tables', () {
    final html = ResearchExportService.buildWordHtml(
      'بحث عربي',
      '# خلاصة\n\n| البند | القيمة |\n| --- | --- |\n| مثال | ١ |',
    );

    expect(html, contains('<html lang="ar" dir="rtl">'));
    expect(html, contains('<meta charset="utf-8">'));
    expect(html, contains('خلاصة'));
    expect(html, contains('<table>'));
    expect(html, contains('Cairo'));
    expect(html, contains('بحث موثق من إعداد ذاكرلي'));
  });

  test(
    'uses LTR English labels, extracts English H1 title, and filters Arabic references',
    () {
      const englishReport = '''
# Bayesian Structural Time Series Models

## 1. Formulation
Let \$\\left(y_t\\right) \\approx \\theta_t + \\gamma_t + \\varepsilon_t\$ where \$\\varepsilon_t \\sim \\mathcal{N}(0, \\sigma^2)\$ and \$\\mu \\le \\Sigma\$.
Matrix form: \\begin{bmatrix} 1 & 0 \\\\ 0 & 1 \\end{bmatrix}.

| Metric | Details |
| --- | --- |
| CRPS | Line one<br/>Line two |

```python
# This python comment must not enter TOC
def fit_model(y):
    return y
```

## References & Verified Sources

[1] مصدر عربي عن السلاسل الزمنية. https://ar.wikipedia.org/wiki/time_series

[2] Scott, S. L. & Varian, H. R. (2014). Predicting the Present with Bayesian Structural Time Series. https://example.org/bsts-paper

[3] Duplicate link paper. https://example.org/bsts-paper
''';

      final html = ResearchExportService.buildDocumentHtml(
        'عنوان عربي قديم من طلب المستخدم',
        englishReport,
      );

      expect(html, contains('<html lang="en" dir="ltr">'));
      expect(html, contains('Prepared by Zakerly Research Engine'));
      expect(html, contains('Table of Contents'));
      expect(html, contains('Bayesian Structural Time Series Models'));
      expect(html, isNot(contains('عنوان عربي قديم')));
      expect(html, isNot(contains('<=ft(')));
      expect(html, isNot(contains(r'\begin{bmatrix}')));
      expect(html, contains('θ'));
      expect(html, contains('γ'));
      expect(html, contains('ε'));
      expect(html, contains('≈'));
      expect(html, contains('≤'));
      expect(html, contains('Line one<br/>Line two'));
      expect(html, contains('<pre dir="ltr">'));
      expect(html, isNot(contains('<li>This python comment')));
      expect(html, isNot(contains('مصدر عربي')));
      expect(html, isNot(contains('ar.wikipedia.org')));
      // Autolink renders <a href="URL">URL</a> once per unique reference.
      expect(
        RegExp(r'>https://example\.org/bsts-paper<').allMatches(html).length,
        1,
      );
    },
  );

  test('ignores # comments inside fenced code blocks when splitting chapters', () {
    const markdown = '''
# Chapter One
Intro text.

```python
# Not a chapter heading
x = 1
```

## Chapter Two
More text.
''';
    final chapters = ResearchExportService.splitChapters(markdown);
    expect(chapters.map((c) => c.title).toList(), ['Chapter One', 'Chapter Two']);
  });

  test('escapes title markup and strips executable HTML', () {
    final html = ResearchExportService.buildWordHtml(
      '<title>',
      '<script>alert(1)</script>\n\n[unsafe](javascript:alert(1))',
    );

    expect(html, contains('&lt;title&gt;'));
    expect(html, isNot(contains('<script>')));
    expect(html, isNot(contains('javascript:')));
  });

  test('splits school presentation headings into separate landscape slides', () {
    const markdown =
        '## Slide 1: Introduction\n\n- First point\n\n'
        '## Slide 2: Results\n\nSpeaker Notes: Explain the chart.';

    expect(ResearchExportService.containsSlides(markdown), isTrue);
    expect(ResearchExportService.splitSlides(markdown), [
      (title: 'Introduction', body: '- First point'),
      (title: 'Results', body: 'Speaker Notes: Explain the chart.'),
    ]);
  });

  test('buildPdfBytes delegates HTML template to Printing.convertHtml', () async {
    String? capturedHtml;
    PdfPageFormat? capturedFormat;
    final fakePdf = Uint8List.fromList(utf8.encode('%PDF-1.7\nFAKE_HTML_PDF'));
    ResearchExportService.htmlToPdfConverter = ({
      required String html,
      required PdfPageFormat format,
    }) async {
      capturedHtml = html;
      capturedFormat = format;
      return fakePdf;
    };
    addTearDown(() => ResearchExportService.htmlToPdfConverter = null);

    final bytes = await ResearchExportService.buildPdfBytes(
      title: 'Bayesian Modeling Report',
      markdown:
          '# Bayesian Modeling Report\n\n## 1. Model\n\nEquation: \$\\theta \\approx \\mu\$.',
    );

    expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
    expect(capturedHtml, isNotNull);
    expect(capturedHtml, contains('<html lang="en" dir="ltr">'));
    expect(capturedHtml, contains('θ ≈ μ'));
    expect(capturedFormat, PdfPageFormat.a4);
  });
}
