import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';
import 'package:arabic_ai_tutor/utils/research_text.dart';

void main() {
  test('rewrites raw LaTeX inside code comments into Unicode', () {
    final cleaned = ResearchText.sanitizeMathInCodeComments(
      '```python\n'
      r'# state: x_t in R^p and design R^{T×p} with y ≈ \approx '
      r'\theta_t + \times \epsilon'
      '\n'
      r'x = np.zeros(p)  # keep \theta here'
      '\n'
      '```',
    );

    expect(cleaned, contains('ℝᵖ'));
    expect(cleaned, contains('ℝᵀˣᵖ'));
    expect(cleaned, contains('≈ θ_t + × ε'));
    expect(cleaned, isNot(contains(r'\approx')));
    expect(cleaned, isNot(contains(r'\theta')));
    // Executable code is untouched.
    expect(cleaned, contains('x = np.zeros(p)'));
  });

  test('leaves prose outside fences alone', () {
    const text = r'Prose may mention \theta without a fence.';
    expect(ResearchText.sanitizeMathInCodeComments(text), text);
  });

  test('converts escaped approximation and dimension symbols', () {
    final cleaned = ResearchText.toUnicodeMath(r'a \≈ b, R^p, R^T×p');
    expect(cleaned, contains('≈'));
    expect(cleaned, contains('ℝᵖ'));
    expect(cleaned, contains('ℝᵀˣᵖ'));
  });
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
