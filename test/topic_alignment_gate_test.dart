/// Gate G1 — one topic gate shared by the harvested data and the bibliography.
///
/// The audited 47-page report cited "A Quantum-Bayesian Route to Quantum-State
/// Space", "Bayesian state-space for population dynamics (Ecology)" and
/// "Bayesian state-space for corruption indices" in an energy-forecasting paper.
/// The same ontology that refuses a GDP dataset must refuse them.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:arabic_ai_tutor/services/semantic_citation_auditor.dart';
import 'package:arabic_ai_tutor/services/topic_alignment.dart';

const String _topic =
    'Short-horizon microgrid energy load forecasting with solar irradiance';

void main() {
  test('the quantum-Bayesian and corruption references are refused, the '
      'irradiance references survive', () {
    const chapter = '''
## 2. Related Work

Bayesian state-space estimation underpins the load model [1].
Shortwave irradiance benchmarking fixes the solar input series [3].
Corruption indices extend the same state-space logic to institutional data [5].
A quantum-Bayesian formalism diverges from the classical machinery [2].
Irradiance verification keeps the clear-sky index honest [4].
''';
    final result = const SemanticCitationAuditor().audit(
      chapter,
      topic: _topic,
      references: const [
        CitationReference(
          number: 1,
          title: 'Bayesian state-space for population dynamics',
          venue: 'Ecology',
        ),
        CitationReference(
          number: 2,
          title: 'A Quantum-Bayesian Route to Quantum-State Space',
          venue: 'Foundations of Physics',
        ),
        CitationReference(
          number: 3,
          title: 'Solar irradiance benchmarking for PV plants',
          venue: 'Solar Energy',
        ),
        CitationReference(
          number: 4,
          title: 'Solar irradiance verification against ground stations',
          venue: 'Renewable Energy',
        ),
        CitationReference(
          number: 5,
          title: 'Bayesian state-space for corruption indices',
          venue: 'Journal of Comparative Economics',
        ),
      ],
    );

    // The ontology is active: the topic is an energy topic.
    expect(TopicAlignment.terms(_topic), containsAll(['energy', 'solar']));
    expect(result.report.topicGateActive, isTrue);

    // G1 refuses the three off-topic entries and keeps the two aligned ones.
    final refused = {
      for (final hit in result.report.offTopic) hit.reference: hit.kind,
    };
    expect(refused.keys, containsAll([1, 2, 5]));
    expect(refused[2], CitationRejection.offTopic);
    expect(
      refused.length,
      3,
      reason: 'only the off-topic entries are refused by the topic gate',
    );
    expect(
      result.report.offTopic.firstWhere((hit) => hit.reference == 5).kind,
      CitationRejection.offTopic,
    );
    // Both term sets travel with the violation.
    final corruption = result.report.offTopic.firstWhere(
      (hit) => hit.reference == 5,
    );
    expect(corruption.referenceTerms, isEmpty);
    expect(corruption.topicTerms, isNotEmpty);
    expect(corruption.describe(), contains('OFF_TOPIC'));
    expect(corruption.describe(), contains('topic terms'));

    // The aligned references keep their markers and stay in the bibliography.
    expect(result.report.supportedNumbers, containsAll([3, 4]));
    expect(result.text, contains('solar input series [3]'));
    expect(result.text, contains('clear-sky index honest [4]'));
    // Every marker of a refused reference is gone.
    for (final number in [1, 2, 5]) {
      expect(
        result.text.contains('[$number]'),
        isFalse,
        reason: '[$number] was refused by the topic gate',
      );
    }
  });
}
