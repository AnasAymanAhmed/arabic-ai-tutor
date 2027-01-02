/// Gate G5 — the executive summary must match the bibliography.
///
/// The audited report opened with "11 interlocking sections against 36 verified
/// sources" while its bibliography held five entries.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:arabic_ai_tutor/models/evidence_level.dart';
import 'package:arabic_ai_tutor/services/report_consistency_gate.dart';

const String _report = '''
## 1. Introduction

The load model is specified below.

### Executive Summary

This report integrates 11 interlocking sections against 36 verified sources, moving from the evidence base to a locked formalism, a reproducible implementation and a final audit.

The study is anchored on a scoped claim.

## 11. Conclusion

The protocol is reproducible [1].

### Limitations

The findings are bounded by the retrieved literature.

## References

[1] Ruiz, A. (2020). Solar irradiance benchmarking for PV plants. *Solar Energy*.
[2] Dennis, B. (2001). Bayesian state-space for population dynamics. *Ecology*.
[3] Doe, J. (2019). Corruption indices. *Journal of Comparative Economics*.
[4] Roe, B. (2018). Quantum-state space. *Foundations of Physics*.
[5] Smith, J. (2017). Grid tariffs. *Energy Policy*.
[6] Uncited, A. (2016). Never referenced. *Journal of Nothing*.
''';

void main() {
  test('the summary states the three real numbers and the level instead of '
      '"36 verified sources"', () {
    final result = ReportConsistencyGate.apply(
      _report,
      sections: 11,
      accepted: 36,
      cited: 5,
      level: EvidenceLevel.theoretical,
      isEnglish: true,
    );

    // The three numbers and the certificate replace the false claim.
    expect(
      result.text,
      contains('11 sections · 36 accepted sources · 5 cited · '
          'evidence level: Theoretical.'),
    );
    expect(result.text, isNot(contains('verified sources')));
    expect(result.text, isNot(contains('against 36')));
    expect(result.report.summaryRewritten, isTrue);

    // A theoretical run opens its summary with the protocol statement.
    expect(result.report.protocolSentenceAdded, isTrue);
    expect(
      result.text,
      contains('This is a protocol and design paper: no measurement was '
          'executed for it.'),
    );
    // The cited count is never the accepted count.
    expect(result.text, contains('5 cited'));
    expect(result.text, isNot(contains('36 cited')));

    // Any surviving "N verified sources" claim is a blocking finding.
    final broken = ReportConsistencyGate.apply(
      '### Executive Summary\n\nThis paper rests on 36 verified sources.\n',
      sections: 11,
      accepted: 36,
      cited: 5,
      level: EvidenceLevel.theoretical,
      isEnglish: true,
    );
    expect(broken.report.isClean, isFalse);
    expect(broken.report.violations, isNotEmpty);
  });
}
