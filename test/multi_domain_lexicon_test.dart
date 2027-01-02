/// Gate G1 — the topic ontology knows every discipline, not just energy.
///
/// The gate used to hold seventeen energy terms, so any topic outside energy
/// switched it off and every reference was accepted. The catalogue now classifies
/// nine disciplines and the research domain comes from the locked topic first.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:arabic_ai_tutor/services/semantic_citation_auditor.dart';
import 'package:arabic_ai_tutor/services/topic_alignment.dart';

const String _energyTopic =
    'Short-horizon microgrid energy load forecasting with solar irradiance';

const String _educationTopic =
    'Formative assessment and student learning outcomes in rural primary '
    'schools';

void main() {
  test('a microgrid topic still refuses the quantum, corruption and population '
      'references', () {
    expect(TopicAlignment.classify(_energyTopic).domain, 'energy_power');
    expect(
      TopicAlignment.classify(
        'A Quantum-Bayesian Route to Quantum-State Space',
      ).domain,
      'physics',
    );
    expect(
      TopicAlignment.classify(
        'Bayesian state-space for corruption indices',
      ).domain,
      'economics_finance',
    );
    expect(
      TopicAlignment.classify(
        'Bayesian state-space for population dynamics',
      ).domain,
      'life_sciences',
    );

    final verdict = TopicAlignment.evaluate(
      topic: _energyTopic,
      text: 'A Quantum-Bayesian Route to Quantum-State Space',
    );
    expect(verdict.topicDomain, 'energy_power');
    expect(verdict.textDomain, 'physics');
    expect(verdict.aligned, isFalse);
    expect(verdict.describe(), contains('energy_power against physics'));

    const chapter = '''
## 2. Related Work

Bayesian state-space estimation underpins the load model [1].
Shortwave irradiance benchmarking fixes the solar input series [3].
Corruption indices extend the same state-space logic [4].
A quantum-Bayesian formalism diverges from the classical machinery [2].
''';
    final result = const SemanticCitationAuditor().audit(
      chapter,
      topic: _energyTopic,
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
          title: 'Bayesian state-space for corruption indices',
          venue: 'Journal of Comparative Economics',
        ),
      ],
    );

    expect(
      {for (final hit in result.report.offTopic) hit.reference},
      {1, 2, 4},
      reason: 'quantum, corruption and population are all outside the domain',
    );
    expect(result.report.supportedNumbers, contains(3));
    for (final number in [1, 2, 4]) {
      expect(result.text, isNot(contains('[$number]')));
    }
  });

  test('an education topic is classified as education and keeps its '
      'references', () {
    final topic = TopicAlignment.classify(_educationTopic);
    expect(topic.domain, 'education');
    expect(topic.label, 'Education');
    expect(topic.terms, containsAll(['assessment', 'student', 'school']));
    expect(topic.score, greaterThan(0.5));

    final verdict = TopicAlignment.evaluate(
      topic: _educationTopic,
      text: 'Formative assessment and student learning outcomes in primary '
          'schools',
    );
    expect(verdict.isActive, isTrue);
    expect(verdict.aligned, isTrue, reason: 'an education reference is on topic');
    expect(verdict.shared, isNotEmpty);

    // A physics reference is off-topic for an education study.
    expect(
      TopicAlignment.evaluate(
        topic: _educationTopic,
        text: 'Entanglement and qubit decoherence in superconducting circuits',
      ).aligned,
      isFalse,
    );

    const chapter = '''
## 2. Literature Review

Formative assessment raises student learning outcomes in primary schools [1].
''';
    final result = const SemanticCitationAuditor().audit(
      chapter,
      topic: _educationTopic,
      references: const [
        CitationReference(
          number: 1,
          title: 'Formative assessment and student learning outcomes',
          venue: 'Journal of Educational Research',
        ),
      ],
    );
    expect(result.report.offTopic, isEmpty);
    expect(result.report.supportedNumbers, contains(1));
    expect(result.text, contains('primary schools [1]'));
  });

  test('the catalogue covers the nine domains and the plan is only a fallback',
      () {
    expect(TopicAlignment.domainOrder, hasLength(9));
    for (final id in TopicAlignment.domainOrder) {
      final lexicon = TopicAlignment.lexiconFor(id);
      expect(lexicon, isNotNull, reason: '$id has a lexicon');
      expect(lexicon!.terms, isNotEmpty);
      expect(lexicon.label, isNotEmpty);
      // Every catalogue term is a known term for the classifier.
      for (final term in lexicon.terms.take(3)) {
        expect(
          TopicAlignment.classify(term).isKnown,
          isTrue,
          reason: '$term is a known term',
        );
      }
    }
    expect(
      [
        for (final lexicon in TopicAlignment.lexicons)
          if (['gdp', 'health', 'algorithm', 'curriculum'].any(
            lexicon.terms.contains,
          ))
            lexicon.id,
      ],
      containsAll([
        'economics_finance',
        'medicine_health',
        'computer_science',
        'education',
      ]),
    );

    // The topic decides; the plan is the fallback only.
    expect(
      TopicAlignment.researchDomain(
        topic: 'Curriculum design in primary schools',
        plan: 'quantum entanglement and qubit error correction',
      ).domain,
      'education',
    );
    expect(
      TopicAlignment.researchDomain(
        topic: 'A study of the regional question',
        plan: 'quantum entanglement and qubit error correction',
      ).domain,
      'physics',
    );
    // Deterministic: the same text always classifies the same way, and a text
    // outside every lexicon is unknown rather than guessed.
    expect(
      TopicAlignment.classify('Quantum entanglement of two qubits').describe(),
      TopicAlignment.classify('Quantum entanglement of two qubits').describe(),
    );
    expect(TopicAlignment.classify('On the nature of things').isKnown, isFalse);
  });
}
