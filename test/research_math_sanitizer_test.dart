import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';

void main() {
  test('converts raw LaTeX math commands into readable Unicode symbols', () {
    final cleaned = ResearchExportService.sanitizeTextForPdf(
      r'$\log(\lambda) + \gamma \times \epsilon \le \hat{R}$ '
      r'and $\sum_{j} \frac{a}{b} \blacksquare$',
    );

    expect(cleaned, contains('log(λ)'));
    expect(cleaned, contains('γ'));
    expect(cleaned, contains('×'));
    expect(cleaned, contains('ε'));
    expect(cleaned, contains('≤'));
    expect(cleaned, contains('R̂'));
    expect(cleaned, contains('∑'));
    expect(cleaned, contains('(a)/(b)'));
    expect(cleaned, contains('■'));
    expect(cleaned, isNot(contains(r'\log')));
    expect(cleaned, isNot(contains(r'\blacksquare')));
  });

  test('strips unknown raw LaTeX commands instead of leaking them', () {
    final cleaned = ResearchExportService.sanitizeTextForPdf(
      r'value \unknowncommand{x} and \anothermacro',
    );

    expect(cleaned, isNot(contains(r'\unknowncommand')));
    expect(cleaned, isNot(contains(r'\anothermacro')));
    expect(cleaned, contains('value'));
  });

  test('preserves programming code blocks verbatim', () {
    final cleaned = ResearchExportService.sanitizeTextForPdf(
      'Text\n```python\nvalue = "\\\\log(x)"\n```',
    );

    expect(cleaned, contains(r'\\log(x)'));
  });
}
