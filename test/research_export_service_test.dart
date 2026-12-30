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

  test(
    'Code-Fence Shield handles ~~~ fences, indented fences and keeps code lines',
    () {
      const markdown = '''
# Paper

## 1. Intro
Intro text.

   ~~~~python
   # not a heading
   ## also not a heading
   def f(x):
       return x
   ~~~~

## 2. References & Verified Sources

[1] Source one. https://example.org/one
''';
      final chapters = ResearchExportService.splitChapters(markdown);
      expect(chapters.map((c) => c.title).toList(), [
        '1. Intro',
        '2. References & Verified Sources',
      ]);
      final intro = chapters.first.body;
      expect(intro, contains('# not a heading'));
      expect(intro, contains('## also not a heading'));
      expect(intro, contains('def f(x):'));
      expect(intro, contains('    return x'));
    },
  );

  test('Citation Bounds Guard strips citations outside the pinned bibliography',
      () {
    const markdown = '''
# Paper

## 1. Body

Supported claim [1] and an invented claim [5].

```python
refs = [9]
```

## References & Verified Sources

[1] First source. https://example.org/a

[2] Second source. https://example.org/b
''';
    final html = ResearchExportService.buildDocumentHtml('Paper', markdown);
    expect(html, contains('Supported claim [1]'));
    expect(html, isNot(contains('[5]')));
    expect(html, contains('refs = [9]'));
  });

  test('pins the bibliography last and never creates a chapter from a code fence',
      () {
    const markdown = '''
# Paper

## 1. Intro

Text.

```python
# ===== Section 7 (fake heading) =====
F_mat = [[1, 0], [0, 1]]
```

## References & Verified Sources

[1] First source. https://example.org/a
''';
    final html = ResearchExportService.buildDocumentHtml('Paper', markdown);
    final headings = RegExp(r'<h2>([^<]*)</h2>')
        .allMatches(html)
        .map((m) => m.group(1)!)
        .toList();
    expect(headings.last, contains('References'));
    expect(headings.where((h) => h.contains('fake')), isEmpty);
  });

  test('wraps short tables so they never split across PDF pages', () {
    final html = ResearchExportService.buildWordHtml(
      'Table Report',
      '# Table Report\n\n| A | B |\n| --- | --- |\n| 1 | 2 |',
    );
    expect(html, contains('<div class="short-table">'));
    expect(html, contains('<table>'));
    expect(html, contains('.short-table { page-break-inside: avoid; }'));
  });

  test('normalizes the Arabic Bayesian typo ببيس to بايز', () {
    final cleaned = ResearchExportService.sanitizeTextForPdf(
      'نموذج ببيس الهرمي',
    );
    expect(cleaned, contains('بايز'));
    expect(cleaned, isNot(contains('ببيس')));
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

  test('uses real plan.title on cover instead of generic Academic Research Report', () {
    const markdown = '''
## 1. Formulation
Let y_t = F^\\top \\theta_t + \\varepsilon_t.
''';
    final html = ResearchExportService.buildDocumentHtml(
      'Research Plan: Bayesian Analysis of Multiple-Seasonal Time Series',
      markdown,
    );

    expect(html, contains('Bayesian Analysis of Multiple-Seasonal Time Series'));
    expect(html, isNot(contains('Academic Research Report')));
    expect(html, isNot(contains('Research Plan:')));
  });

  test(
    'converts \\top before \\to and cleans \\tilde, \\hat, \\bar, \\bigl, \\underbrace, \\operatorname and ASCII diagrams',
    () {
      const text = r'''
Model: $y_t = F^\top \theta_t + \varepsilon_t$, $\tilde{x}$, $\hat{x}$, $\bar{x}$, $\overline{y}$.
Bracing: $\underbrace{A + B}_{trend}$ and $\underbrace{C}{seasonal}$.
Sizing: $\bigl(\Bigl(\big(x\big)\Bigr)\bigr)$ with $\operatorname{diag}(W)$, $\operatorname{Var}(y_t)$, $\operatorname{Cov}(a,b)$.
Transition: $\theta_t \to \theta_{t+1}$.

```
[ \theta_t ] ---> [ W = \operatorname{diag}(\sigma_1^2) ] ---> [ \varepsilon_t ]
```
''';

      final cleaned = ResearchExportService.sanitizeTextForPdf(text);
      expect(cleaned, contains('Fᵀ'));
      expect(cleaned, isNot(contains(r'^\rightarrow p')));
      expect(cleaned, isNot(contains('^→p')));
      expect(cleaned, contains('x\u0303'));
      expect(cleaned, contains('x\u0302'));
      expect(cleaned, contains('x\u0304'));
      expect(cleaned, contains('y\u0304'));
      expect(cleaned, contains('A + B [trend]'));
      expect(cleaned, contains('C [seasonal]'));
      expect(cleaned, contains('(((x)))'));
      expect(cleaned, contains('diag(W)'));
      expect(cleaned, contains('Var(y_t)'));
      expect(cleaned, contains('Cov(a,b)'));
      expect(cleaned, contains('θ_t → θ_{t+1}'));
      // ASCII diagram block without language tag should also be cleaned
      expect(cleaned, contains('[ θ_t ]'));
      expect(cleaned, contains('[ W = diag(σ_1^2) ]'));
      expect(cleaned, contains('[ ε_t ]'));
    },
  );

  test('prepends the resolved plan title when the markdown has no H1', () {
    final titled = ResearchExportService.ensureTitleHeading(
      '## 1. Formulation\n\nText.',
      'Bayesian Analysis of Multiple-Seasonal Time Series',
    );
    expect(
      titled.startsWith('# Bayesian Analysis of Multiple-Seasonal Time Series'),
      isTrue,
    );

    final untouched = ResearchExportService.ensureTitleHeading(
      '# Existing Title\n\nBody.',
      'Another Title',
    );
    expect(untouched, '# Existing Title\n\nBody.');
  });

  test('strips aligned environments and converts widehat, trig, and set symbols', () {
    const text = r'''
$$
\begin{aligned}
\theta_t &= F^\top \theta_{t-1} + \varepsilon_t \\
y_t &= \widehat{x} + \cos(\omega) + \sin(\phi) + \tan(\kappa)
\end{aligned}
$$
Bounds: $\lfloor x \rfloor$, $\lceil y \rceil$, $A \cap B \cup C$, $\vdots$, $\ddots$, $\cdots$.
''';
    final cleaned = ResearchExportService.sanitizeTextForPdf(text);
    expect(cleaned, isNot(contains(r'\begin{aligned}')));
    expect(cleaned, isNot(contains(r'\end{aligned}')));
    expect(cleaned, contains('<br/>'));
    expect(cleaned, contains('x\u0302'));
    expect(cleaned, contains('cos(ω)'));
    expect(cleaned, contains('sin(φ)'));
    expect(cleaned, contains('tan(κ)'));
    expect(cleaned, contains('⌊'));
    expect(cleaned, contains('⌋'));
    expect(cleaned, contains('⌈'));
    expect(cleaned, contains('⌉'));
    expect(cleaned, contains('∩'));
    expect(cleaned, contains('∪'));
    expect(cleaned, contains('⋮'));
    expect(cleaned, contains('⋱'));
    expect(cleaned, contains('⋯'));
  });

  test('renders sub/superscripts, stacked fractions and math callouts', () {
    const markdown = '''
# Academic Paper

## 1. Model

Let the state be θ_t = F^\\top θ_{t-1} + ε_t and the ratio \\frac{a+b}{c}.

**Proposition 1.** Under Assumption 1, the posterior is proper.

**Theorem 2.** The estimator is consistent.
''';
    final html = ResearchExportService.buildDocumentHtml(
      'Academic Paper',
      markdown,
    );
    expect(html, contains('θ<sub>t</sub>'));
    expect(html, contains('θ<sub>t-1</sub>'));
    expect(html, contains('<span class="frac">'));
    expect(html, contains('class="math-callout"'));
    expect(html, contains('Proposition 1.'));
    expect(html, contains('Theorem 2.'));
  });

  test('converts structured chart blocks into inline SVG', () {
    const markdown = '''
# Charted Report

## 1. Results

```chart
{"type": "bar", "title": "Coverage", "labels": ["A", "B", "C"], "values": [0.8, 0.9, 0.7]}
```
''';
    final html = ResearchExportService.buildDocumentHtml(
      'Charted Report',
      markdown,
    );
    expect(html, contains('<svg'));
    expect(html, contains('class="chart"'));
    expect(html, contains('<rect'));
    expect(html, contains('Coverage'));
    expect(html, isNot(contains('language-chart')));
  });

  test('includes chapter 7, integrity summary and references in the export', () {
    const markdown = '''
# Full Paper

## 1. Introduction
Text one.

## 7. Critical Limitations & Open Research Frontiers
Text seven.

## Research Integrity & Verification Summary
| Audit Dimension | Result |
| --- | --- |
| Verified | 4 |

## References & Verified Sources

[1] Scott, S. L. (2014). Bayesian Structural Time Series. https://example.org/bsts
''';
    final html = ResearchExportService.buildDocumentHtml(
      'Full Paper',
      markdown,
    );
    expect(html, contains('Critical Limitations'));
    expect(html, contains('Research Integrity &amp; Verification Summary'));
    expect(html, contains('References &amp; Verified Sources'));
    expect(html, contains('example.org/bsts'));
  });
}

