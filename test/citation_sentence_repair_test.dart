/// Gate G2 — removing a citation may never break the sentence.
///
/// The audited report shipped this verbatim paragraph: the markers of the two
/// off-topic references were removed and left "Whereas demonstrates …" and
/// "while offers …" behind, plus a sentence that justified a corruption paper as
/// cross-domain support. None of it may survive the repair.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:arabic_ai_tutor/services/citation_sentence_repair.dart';
import 'package:arabic_ai_tutor/services/semantic_citation_auditor.dart';

const String _topic = 'Microgrid energy load forecasting from solar irradiance';

/// The paragraph that shipped in the 47-page report.
const String _defectReport = '''
## 2. Related Work

Whereas [1] demonstrates Bayesian and non-Bayesian state-space estimation for nonlinear population dynamics, [3] warns that neglecting correlation between uncertain variables and oversimplifying distributions through Normal assumptions produces inaccurate network-state determination. [4] extends Bayesian state-space logic to economic corruption indices, showing cross-domain transferability, while [2] offers a quantum-Bayesian formalism that diverges from the classical state-space machinery adopted here.

Shortwave irradiance benchmarking fixes the solar input series [5].
''';

void main() {
  test('the "Whereas demonstrates … while offers …" paragraph is gone and no '
      'sentence keeps a dangling clause', () {
    final result = const SemanticCitationAuditor().audit(
      _defectReport,
      topic: _topic,
      references: const [
        CitationReference(
          number: 1,
          title: 'Bayesian state-space for population dynamics',
          venue: 'Ecology',
          author: 'Dennis',
          year: 2001,
        ),
        CitationReference(
          number: 2,
          title: 'A Quantum-Bayesian Route to Quantum-State Space',
          venue: 'Foundations of Physics',
        ),
        CitationReference(
          number: 3,
          title: 'State-space models with correlated errors',
          venue: 'Ecology',
        ),
        CitationReference(
          number: 4,
          title: 'Bayesian state-space for corruption indices',
          venue: 'Journal of Comparative Economics',
        ),
        CitationReference(
          number: 5,
          title: 'Solar irradiance benchmarking for PV plants',
          venue: 'Solar Energy',
          author: 'Ruiz',
          year: 2020,
        ),
      ],
    );

    // The three off-topic entries are refused (G1); the aligned one survives.
    expect(
      [for (final hit in result.report.offTopic) hit.reference],
      containsAll([1, 2, 3, 4]),
    );
    expect(result.report.supportedNumbers, contains(5));

    // Nothing of the broken prose survives — not the sentence, not its
    // justification of a corruption paper, not the dangling clauses.
    expect(result.text, isNot(contains('Whereas')));
    expect(result.text.toLowerCase(), isNot(contains('while offers')));
    expect(result.text, isNot(contains('cross-domain transferability')));
    expect(result.text, isNot(contains('quantum-Bayesian formalism')));
    // The legitimate sentence of the paragraph is kept intact.
    expect(result.text, contains('solar input series [5].'));
    // And the global sentence audit is clean: no residual violation.
    expect(CitationSentenceRepair.audit(result.text), isEmpty);
    expect(result.report.proseFindings, isEmpty);
  });
}
