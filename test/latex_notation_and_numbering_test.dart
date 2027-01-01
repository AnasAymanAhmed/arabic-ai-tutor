import 'package:arabic_ai_tutor/services/academic_high_pipeline.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';
import 'package:arabic_ai_tutor/services/verification_editor_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LaTeX repair before the PDF is rendered', () {
    test('a matrix row separator never turns into a literal dollar group', () {
      final out = ResearchExportService.sanitizeTextForPdf(
        r'\begin{pmatrix} a & b \\ c & d \end{pmatrix}',
      );
      expect(out, contains('[ a, b; c, d ]'));
      expect(out, isNot(contains(r'$')));
      expect(out, isNot(contains(r'$1')));
    });

    test('the escaped-punctuation pass never prints a dollar group', () {
      final out = ResearchExportService.sanitizeTextForPdf(
        'x = 1 ; y = 2 [note]',
      );
      expect(out, isNot(contains(r'$1')));
      expect(out, contains('y = 2'));
    });

    test('nested braces inside a square root are expanded, not left as {…}', () {
      final out = ResearchExportService.sanitizeTextForPdf(
        r'\text{RMSE} = \sqrt{\frac{1}{T}\sum_{t=1}^{T}(y_t - \hat{y}_t)^2}',
      );
      expect(out, contains('√((1)/(T)'));
      // Script braces (`_{t=1}`) are converted to <sub>/<sup> later; only the
      // residue of an unmatched argument is a defect.
      expect(out, isNot(contains('{(1)')));
      expect(out, isNot(contains(r'\sqrt')));
      expect(out, isNot(contains(r'\frac')));
    });

    test('nested fractions keep both levels', () {
      final out = ResearchExportService.sanitizeTextForPdf(
        r'\frac{\frac{a}{b}}{c}',
      );
      expect(out, '((a)/(b))/(c)');
    });

    test('the estimator operator survives \\arg\\min', () {
      final out = ResearchExportService.sanitizeTextForPdf(
        r'\hat{\theta} = \arg\min_{\theta} \mathcal{L}(\theta)',
      );
      expect(out, contains('arg min'));
      expect(out, contains('L(θ)'));
      expect(out, isNot(contains(r'\arg')));
    });

    test('expectation stays inside the Basic Multilingual Plane', () {
      final out = ResearchExportService.sanitizeTextForPdf(r'\mathbb{E}[x]');
      expect(out, 'E[x]');
      expect(out.codeUnits.every((unit) => unit <= 0xFFFF), isTrue);
    });

    test('Greek letters are never silently dropped', () {
      final out = ResearchExportService.sanitizeTextForPdf(
        r'\upsilon + \Upsilon + \theta',
      );
      expect(out, contains('υ'));
      expect(out, contains('Υ'));
      expect(out, contains('θ'));
    });

    test('the complexity notation O(T·p·k) is preserved', () {
      final out = ResearchExportService.sanitizeTextForPdf(
        r'\mathcal{O}(T \cdot p \cdot k)',
      );
      expect(out, 'O(T · p · k)');
    });
  });

  group('Notation table normalisation', () {
    const service = VerificationEditorService();

    test('a bulleted symbol list becomes a real two-column table', () {
      const text = '### Notation Table\n'
          '- y_t: observation at time t\n'
          '- θ: parameter vector\n'
          '- σ²: observation variance\n';
      final out = service.normalizeNotationTables(text);
      expect(out, contains('| Symbol | Meaning |'));
      expect(out, contains('| --- | --- |'));
      expect(out, contains('| y_t | observation at time t |'));
      expect(out, contains('| θ | parameter vector |'));
      expect(out, isNot(contains('- y_t:')));
    });

    test('an Arabic notation heading gets Arabic column headers', () {
      const text = '## جدول الرموز\n'
          '- y_t: القيمة المرصودة\n'
          '- θ: متجه المعالم\n';
      final out = service.normalizeNotationTables(text);
      expect(out, contains('| الرمز | المعنى |'));
      expect(out, contains('| y_t | القيمة المرصودة |'));
    });

    test('an existing table and free-form prose are left untouched', () {
      const table = '### Notation\n\n| Symbol | Meaning |\n| --- | --- |\n'
          '| y_t | observation |\n';
      expect(service.normalizeNotationTables(table), table);

      const prose = '### Notation\n\nWe use y_t for the observation.\n';
      expect(service.normalizeNotationTables(prose), prose);

      const bullets = '### Notation\n- see the appendix for details\n';
      expect(service.normalizeNotationTables(bullets), bullets);
    });

    test('fenced code blocks are never rewritten', () {
      const text = '```\n### Notation Table\n- a: b\n- c: d\n```\n';
      expect(service.normalizeNotationTables(text), text);
    });

    test('the publication gate runs the normaliser', () {
      const text = '### Notation Table\n'
          '- y_t: observation\n'
          '- θ: parameter\n';
      final out = service.sanitizeForPublication(text, isEnglish: true);
      expect(out, contains('| Symbol | Meaning |'));
    });
  });

  group('Chapter numbering and table of contents', () {
    const compiler = DeterministicResearchCompiler();

    test('a duplicated leading number is stripped from the heading', () {
      const document = '## 1. 1. Problem Formulation\n\nBody one.\n\n'
          '## 2. 2. Literature Review\n\nBody two.\n';
      final compiled = compiler.compileDocument(
        document: document,
        chapterCount: 2,
        isEnglish: true,
      );
      expect(compiled.text, contains('## 1. Problem Formulation'));
      expect(compiled.text, contains('## 2. Literature Review'));
      expect(compiled.text, isNot(contains('1. 1.')));
      expect(compiled.text, isNot(contains('2. 2.')));
    });

    test('a Section label is renumbered without doubling the title number', () {
      const document = '## Section 2: 2. Literature Review\n\nBody two.\n\n'
          '## Section 3: 3. Model\n\nBody three.\n';
      final compiled = compiler.compileDocument(
        document: document,
        chapterCount: 2,
        isEnglish: true,
      );
      expect(compiled.text, contains('## Section 1'));
      expect(compiled.text, contains('Literature Review'));
      expect(compiled.text, isNot(contains('2. 2.')));
    });

    test('Arabic-Indic section numbers are renumbered too', () {
      const document = '## ١. مقدمة\n\nنص أول.\n\n## ٣. منهجية\n\nنص ثانٍ.\n';
      final compiled = compiler.compileDocument(
        document: document,
        chapterCount: 2,
        isEnglish: false,
      );
      expect(compiled.text, contains('## 1. مقدمة'));
      expect(compiled.text, contains('## 2. منهجية'));
    });

    test('a heading without a space after the number still parses', () {
      const document = '## 4.Results\n\nBody four.\n\n## 5.Conclusion\n\nBody.';
      final compiled = compiler.compileDocument(
        document: document,
        chapterCount: 2,
        isEnglish: true,
      );
      expect(compiled.text, contains('## 1. Results'));
      expect(compiled.text, contains('## 2. Conclusion'));
    });

    test('prose headings are never renumbered', () {
      const document = '## Introduction\n\nBody.\n\n## Method\n\nBody.';
      final compiled = compiler.compileDocument(
        document: document,
        chapterCount: 2,
        isEnglish: true,
      );
      expect(compiled.text, contains('## Introduction'));
      expect(compiled.text, contains('## Method'));
    });
  });
}
