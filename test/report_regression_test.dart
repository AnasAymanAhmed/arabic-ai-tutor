/// Gate G8 — the audited 47-page report becomes the regression fixture.
///
/// Every case below is a defect the real report proved: broken prose left by a
/// citation removal, three off-topic references carrying 50 in-text markers,
/// "36 verified sources" over a five-entry bibliography, 29 percentage claims
/// with no evidence and a closing "nothing failed in this run" verdict.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:arabic_ai_tutor/models/evidence_level.dart';
import 'package:arabic_ai_tutor/models/source_reconciliation.dart';
import 'package:arabic_ai_tutor/services/claim_evidence_ledger.dart';
import 'package:arabic_ai_tutor/services/report_consistency_gate.dart';
import 'package:arabic_ai_tutor/services/scientific_integrity_gate.dart';
import 'package:arabic_ai_tutor/services/semantic_citation_auditor.dart';
import 'package:arabic_ai_tutor/services/verification_editor_service.dart';

const String _topic = 'Short-horizon microgrid energy load forecasting';

/// The five bibliography entries of the audited report: two irradiance papers
/// and three that belong to another field.
const List<CitationReference> _bibliography = [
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
    author: 'Fuchs',
    year: 2013,
  ),
  CitationReference(
    number: 3,
    title: 'Solar irradiance benchmarking for PV plants',
    venue: 'Solar Energy',
    author: 'Ruiz',
    year: 2020,
  ),
  CitationReference(
    number: 4,
    title: 'Bayesian state-space for corruption indices',
    venue: 'Journal of Comparative Economics',
    author: 'Smith',
    year: 2019,
  ),
  CitationReference(
    number: 5,
    title: 'Shortwave irradiance nowcasting with sky cameras',
    venue: 'Renewable Energy',
    author: 'Kim',
    year: 2021,
  ),
];

/// The paragraph that shipped in Chapter 2 of the report.
const String _defectParagraph = '''
## 2. Related Work

Whereas [1] demonstrates Bayesian and non-Bayesian state-space estimation for nonlinear population dynamics, [4] warns that neglecting correlation between uncertain variables and oversimplifying distributions produces inaccurate state-space determination. [2] extends Bayesian state-space logic to corruption indices, showing cross-domain transferability, while [4] offers a quantum-Bayesian formalism that diverges from the classical machinery adopted here.

Shortwave irradiance nowcasting fixes the solar input series of the microgrid [5].

Solar irradiance benchmarking fixes the shortwave input of the microgrid [3].
''';

/// The percentage claims of the report, quoted verbatim.
const String _claims = '''
## 7. Results

The calibrated model improves CRPS by at least 5% against the strongest baseline.
The ablation reduces the interval score by 12% over the locked baseline.
The tensor factorisation improves coverage by 10% at the 95% interval.
''';

void main() {
  test('the audited report passes every gate it failed', () {
    // 1. The broken prose of the related-work paragraph is repaired.
    final cited = const SemanticCitationAuditor().audit(
      _defectParagraph,
      topic: _topic,
      references: _bibliography,
    );
    expect(cited.text, isNot(contains('Whereas')));
    expect(cited.text.toLowerCase(), isNot(contains('while offers')));
    expect(cited.text, isNot(contains('cross-domain transferability')));
    expect(cited.text, contains('microgrid [5].'));
    expect(cited.text, contains('microgrid [3].'));

    // 2. The three off-topic entries leave the document; two survive.
    expect(
      [for (final hit in cited.report.offTopic) hit.reference],
      containsAll([1, 2, 4]),
    );
    expect(cited.report.supportedNumbers, containsAll([3, 5]));
    for (final number in [1, 2, 4]) {
      expect(cited.text, isNot(contains('[$number]')));
    }
    final reconciliation = SourceReconciliation.from(
      harvested: 66,
      accepted: 36,
      citedNumbers: cited.report.supportedNumbers.toSet(),
    );
    expect(reconciliation.cited, 2);

    // 3. The summary may no longer claim 36 verified sources over a five-entry
    // bibliography.
    final summary = ReportConsistencyGate.apply(
      '### Executive Summary\n\nThis report integrates 11 interlocking sections '
          'against 36 verified sources, moving from the evidence base to a '
          'final audit.\n\n## References\n\n[1] One.\n',
      sections: 11,
      accepted: 36,
      cited: 5,
      level: EvidenceLevel.theoretical,
      isEnglish: true,
    );
    expect(summary.text, contains('5 cited'));
    expect(summary.text, isNot(contains('verified sources')));

    // 4. The percentage claims carry the theoretical marker, and the marker
    // survives the publication sanitiser.
    final ledger = const ClaimEvidenceLedger().audit(
      _claims,
      isEnglish: true,
      theoretical: true,
    );
    expect(
      '(theoretical, not executed)'.allMatches(ledger.text).length,
      3,
    );
    expect(ledger.report.unboundNumeric, 3);
    final published = const VerificationEditorService().sanitizeForPublication(
      ledger.text,
      isEnglish: true,
    );
    expect(
      '(theoretical, not executed)'.allMatches(published).length,
      3,
      reason: 'the sanitiser must never strip the claim marker',
    );
    expect(published, contains('The tensor factorisation improves coverage by '
        '10% at the 95% interval (theoretical, not executed).'));

    // 5. The "nothing failed in this run / all verification checks passed"
    // verdict never reaches the reader, and the counts it hid are printed by
    // the integrity status page instead.
    final cleaned = const VerificationEditorService().sanitizeForPublication(
      '## 11. Conclusion\n\nNothing failed in this run — the scholarly core is '
      'judged structurally complete and the companion code station passed all '
      'checks and is reproducible as specified.\n',
      isEnglish: true,
    );
    expect(cleaned.toLowerCase(), isNot(contains('nothing failed')));
    expect(cleaned.toLowerCase(), isNot(contains('checks passed')));

    const context = IntegrityContext(
      armed: true,
      isEnglish: true,
      level: 'Theoretical',
      reasonCode: 'NO_ALIGNED_DATA',
      theoretical: true,
      harvested: 66,
      accepted: 36,
      cited: 2,
      offTopicNumbers: [1, 2, 4],
      weakSupportNumbers: [3],
      unboundClaims: 29,
      brokenSentences: 6,
    );
    final page = ScientificIntegrityGate.attach(
      '<html><body><h2>Conclusion</h2><p>Text.</p></body></html>',
      context: context,
    );
    expect(page, contains('Integrity status'));
    expect(
      page,
      contains('Evidence level: Theoretical (reason: NO_ALIGNED_DATA)'),
    );
    expect(page, contains('Sources: harvested 66 · accepted 36 · cited 2'));
    expect(page, contains('Citations rejected as off-topic: 3'));
    expect(page, contains('Numeric claims without evidence: 29'));
    ScientificIntegrityGate.reset();
  });
}
