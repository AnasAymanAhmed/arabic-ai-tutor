/// Gate G3 — a claim may not bind to a reference the citation gate refused.
///
/// The audited report carried 29 percentage claims with no marker at all,
/// because F8 treated them as bound by an off-topic citation. Binding is now
/// recomputed after the citation pass: only a reference that survived the topic
/// gate (G1) and the support score may carry a claim.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:arabic_ai_tutor/services/claim_evidence_ledger.dart';
import 'package:arabic_ai_tutor/services/semantic_citation_auditor.dart';

const String _topic = 'Microgrid energy load forecasting from solar irradiance';

/// The claim uses the vocabulary of the aligned reference, so only the topic of
/// the cited entry decides whether it binds.
const String _claim =
    'The calibrated irradiance benchmarking model improves CRPS by at least 5% '
    'against the strongest baseline';

void main() {
  test('a CRPS claim citing an off-topic reference is marked, the same claim '
      'citing the irradiance reference is not', () {
    // The citation pass runs first, exactly as the pipeline orders it.
    String citeAndBind(String sentence, Map<int, String> titles) {
      final cited = const SemanticCitationAuditor().audit(
        '## 7. Results\n\n$sentence',
        topic: _topic,
        references: [
          for (final entry in titles.entries)
            CitationReference(number: entry.key, title: entry.value),
        ],
      );
      final rejected = {
        for (final hit in cited.report.unsupported) hit.reference,
      };
      final ledger = const ClaimEvidenceLedger().audit(
        cited.text,
        isEnglish: true,
        theoretical: true,
        verifiedCitations: cited.report.survivingNumbers.toSet(),
        rejectedCitations: rejected,
      );
      return ledger.text;
    }

    // [2] is a corruption index: the topic gate refuses it, its marker is gone,
    // and the numeric claim receives the deterministic marker.
    final offTopic = citeAndBind(
      '$_claim [2].',
      const {
        2: 'Bayesian state-space for corruption indices',
        3: 'Solar irradiance benchmarking for PV plants',
      },
    );
    expect(offTopic, contains('(theoretical, not executed)'));
    expect(offTopic, isNot(contains('[2]')));

    // ... and the entry binds the same claim to the irradiance reference.
    final onTopic = citeAndBind(
      '$_claim [2].',
      const {2: 'Solar irradiance benchmarking for PV plants'},
    );
    expect(
      onTopic,
      contains('against the strongest baseline [2].'),
    );
    expect(onTopic, isNot(contains('(theoretical, not executed)')));
  });
}
