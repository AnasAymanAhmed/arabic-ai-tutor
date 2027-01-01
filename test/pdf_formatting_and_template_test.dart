import 'package:arabic_ai_tutor/models/research_pdf_style.dart';
import 'package:arabic_ai_tutor/services/engines/foundations_engine.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';
import 'package:arabic_ai_tutor/services/research_ir_compiler.dart';
import 'package:arabic_ai_tutor/services/verification_editor_service.dart';
import 'package:arabic_ai_tutor/utils/research_text.dart';
import 'package:flutter_test/flutter_test.dart';

String _documentHtml(String markdown, {ResearchPdfStyle style = ResearchPdfStyle.standard}) =>
    ResearchExportService.buildDocumentHtml(
      'Hierarchical Bayesian Forecasting',
      markdown,
      style: style,
    );

void main() {
  group('table normalization', () {
    test('keeps a pipe that belongs to inline math inside its cell', () {
      const markdown = r'''
# Paper

## 1. Method

| Condition | Bound |
| --- | --- |
| $|\delta| < 0.1$ | tight |
''';
      final html = _documentHtml(markdown);
      expect(html, contains('<table'));
      final cells = RegExp(r'<td[^>]*>(.*?)</td>', dotAll: true)
          .allMatches(html)
          .map((match) => match.group(1)!.trim())
          .toList();
      expect(cells.length, 2);
      expect(cells.first, contains('0.1'));
      expect(cells.first, contains('δ'));
      expect(html, isNot(contains('<p>| Condition')));
    });

    test('rebuilds a delimiter row whose column count is short', () {
      const markdown = r'''
# Paper

## 1. Method

| Symbol | Meaning | Unit |
| --- | --- |
| `x_t` | state | m |
| `y_t` | observation | m |
''';
      final html = _documentHtml(markdown);
      expect(html, contains('<table'));
      expect(RegExp(r'<th[ >]').allMatches(html).length, 3);
      expect(RegExp('<tr').allMatches(html).length, 3);
    });

    test('merges rows that a blank line separated', () {
      const markdown = r'''
# Paper

## 1. Method

| A | B |
| --- | --- |
| 1 | 2 |

| 3 | 4 |
''';
      final html = _documentHtml(markdown);
      expect(html, contains('<table'));
      expect(RegExp('<tr').allMatches(html).length, 3);
      expect(html, isNot(contains('<p>| 3 | 4 |')));
    });

    test('un-fences a table that the writer wrapped in a code block', () {
      const markdown = r'''
# Paper

## 1. Method

```
| Symbol | Meaning |
| --- | --- |
| x | state |
```
''';
      final html = _documentHtml(markdown);
      expect(html, contains('<table'));
      expect(html, isNot(contains('<pre><code>| Symbol')));
    });

    test('never rewrites ordinary prose inside a fenced code block', () {
      const markdown = r'''
# Paper

## 1. Method

```python
# | a | b |
rows = [1, 2]
```
''';
      final html = _documentHtml(markdown);
      expect(html, contains('rows = [1, 2]'));
    });
  });

  group('assembled chapter structure', () {
    test('an un-fenced dependency line never becomes a phantom chapter', () {
      const markdown = r'''
# Paper

## 1. Introduction
Intro text.

## 10. Reproducibility
The experiment runs with the pinned environment.

```python
import pymc as pm
```

# Requirements: pymc>=5.10, arviz>=0.17, numpy>=1.26

## 11. Critical Limitations
Limits text.

## Appendix A — Search Protocol
Query log.

## Appendix B — Source Ledger
Ledger.

## References
[1] Source one. https://example.org/one
''';
      final chapters = ResearchExportService.splitChapters(markdown);
      final titles = chapters.map((chapter) => chapter.title).toList();
      expect(titles, hasLength(6));
      expect(titles.last, 'References');
      expect(
        titles.any((title) => title.contains('Requirements')),
        isFalse,
      );
      expect(
        chapters
            .firstWhere((chapter) => chapter.title.startsWith('10.'))
            .body,
        contains('# Requirements: pymc>=5.10'),
      );
    });

    test('section 4 sub-headings are numbered 4.1, 4.2 — never 1., 2.', () {
      const markdown = r'''
# Paper

## 1. Introduction
Intro text.

## 2. Method
Method text.

## 3. Data
Data text.

## 4. Identification
Ident text.

### 1. Identifiability Condition
The condition holds.

### 2. Rank Condition
The rank condition holds.

## Appendix A — Search Protocol
Query log.
''';
      final html = _documentHtml(markdown);
      expect(html, contains('4.1 Identifiability Condition'));
      expect(html, contains('4.2 Rank Condition'));
      expect(html, isNot(contains('>1. Identifiability Condition<')));
    });

    test('a title with two numbers yields one Table of Contents number', () {
      const markdown = r'''
# Paper

## 1. 1. Problem Formulation
Body text.

## 2. 2. Method
Body text.
''';
      final html = _documentHtml(markdown);
      expect(html, isNot(contains('1. 1.')));
      expect(html, isNot(contains('2. 2.')));
      expect(html, contains('1. Problem Formulation'));
    });
  });

  group('canonical notation table', () {
    const ir = ResearchIr(
      topic: 'Hierarchical forecasting',
      symbols: [
        ResearchSymbol(
          symbol: 'theta_t',
          name: 'state vector',
          mathType: ResearchSymbol.vector,
          shape: '(D)',
          unitOrDomain: 'ℝ^D',
        ),
      ],
    );

    test('is inserted right below the introductory sentence', () {
      final result = FoundationsEngine().ensureCanonicalNotationTable(
        chapters: const {
          0: 'The notation below fixes every symbol used later.\n\nSecond '
              'paragraph.',
        },
        ir: ir,
        isEnglish: true,
      );
      expect(result.inserted, isTrue);
      final text = result.chapters[0]!;
      expect(
        text.indexOf('| Symbol'),
        greaterThan(text.indexOf('The notation below fixes')),
      );
      expect(text, contains('theta_t'));
    });

    test('never duplicates a table the writer already produced', () {
      final result = FoundationsEngine().ensureCanonicalNotationTable(
        chapters: const {
          0: 'Symbols.\n\n'
              '| Symbol | Math type | Shape |\n| --- | --- | --- |\n'
              '| x_t | scalar | () |',
        },
        ir: ir,
        isEnglish: true,
      );
      expect(result.inserted, isFalse);
    });

    test('is a no-op without a compiled contract', () {
      final result = FoundationsEngine().ensureCanonicalNotationTable(
        chapters: const {0: 'Body.'},
        ir: ResearchIr.empty,
        isEnglish: true,
      );
      expect(result.inserted, isFalse);
      expect(result.chapters[0], 'Body.');
    });
  });

  group('execution disclaimers', () {
    test('are stripped clause by clause while the limit survives', () {
      const text =
          'The estimator is bounded by the observed horizon, every simulation '
          'number is synthetic unless a real Open-Meteo series was bound.';
      final cleaned = ResearchText.stripExecutionDisclaimers(text);
      expect(cleaned, contains('bounded by the observed horizon'));
      expect(cleaned.toLowerCase(), isNot(contains('synthetic')));
    });

    test('are stripped from table cells as well', () {
      const text = '| Metric | Status |\n'
          '| --- | --- |\n'
          '| CRPS | every simulation value is synthetic |';
      final cleaned = ResearchText.stripExecutionDisclaimers(text);
      expect(cleaned, isNot(contains('synthetic')));
      expect(cleaned, contains('| CRPS |'));
    });

    test('the publication gate drops the theoretical-protocol tags', () {
      final cleaned = VerificationEditorService().sanitizeForPublication(
        '## 10. Reproducibility\n\n'
        'Table 5: Baseline comparison (Theoretical Protocol — Not Executed).\n\n'
        'The posterior is stable at σ = 0.4, all numeric values are tagged '
        '[Synthetic].\n\n'
        '## 11. Critical Limitations\n\n'
        'Sampling variance grows with the horizon.',
        isEnglish: true,
      );
      final lower = cleaned.toLowerCase();
      expect(lower, isNot(contains('not executed')));
      expect(lower, isNot(contains('[synthetic]')));
      expect(lower, isNot(contains('theoretical protocol')));
      expect(cleaned, contains('Sampling variance grows with the horizon'));
    });

    test('raw LaTeX environments and dollars are removed from prose', () {
      const text = r'''
$$
\begin{aligned}
\theta_t &= F^\top \theta_{t-1} \\
y_t &= x_t + e_t
\end{aligned}
$$''';
      final cleaned = ResearchText.stripRawLatexEnvironments(text);
      expect(cleaned, isNot(contains(r'\begin{aligned}')));
      expect(cleaned, isNot(contains(r'\end{aligned}')));
      expect(cleaned, isNot(contains(r'$')));
      expect(cleaned, isNot(contains('&')));
      expect(cleaned, contains(r'\theta_t'));
    });

    test('a fenced code block is never rewritten', () {
      const text = '```python\nprice = "\$x\$"\n```';
      expect(ResearchText.stripRawLatexEnvironments(text), text);
    });
  });

  group('export template', () {
    const markdown = r'''
# Paper

## 1. Introduction
Body text with a claim [1].

## References
[1] Source one. https://example.org/one
''';

    test('the luxury template carries the institutional navy stylesheet', () {
      final luxury = _documentHtml(markdown, style: ResearchPdfStyle.luxury);
      expect(luxury, contains('#1E3A8A'));
      expect(luxury, contains('katex'));
      final standard = _documentHtml(markdown);
      expect(standard, isNot(contains('#1E3A8A')));
    });

    test('both templates end without the integrity summary appendix', () {
      for (final style in ResearchPdfStyle.values) {
        final html = _documentHtml(
          '$markdown\n\n## Appendix C — Research Integrity & Verification '
          'Summary\n\n| Check | Status |\n| --- | --- |\n| rigour | ok |\n',
          style: style,
        );
        expect(html.toLowerCase(), isNot(contains('verification summary')));
        expect(html.toLowerCase(), isNot(contains('appendix c')));
      }
    });
  });
}
