/// Gate G6 — no orphan reference and a stated minimum evidence base.
///
/// Appendix B of the audited report printed "harvested 66 · accepted 36 · cited
/// 5": thirty-one accepted sources were listed in the appendix and never cited,
/// and the report claimed an evidence base it did not have.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:arabic_ai_tutor/models/evidence_level.dart';
import 'package:arabic_ai_tutor/services/report_consistency_gate.dart';

const String _report = '''
## 1. Introduction

The forecast binds solar irradiance [1] and load demand [2].

### Executive Summary

The report integrates 11 interlocking sections against 36 verified sources, moving from the evidence base to a final audit.

## 11. Conclusion

The pipeline is reproducible [3], [4], [5].

### Limitations

The findings are bounded by the retrieved literature.

## References

[1] Ruiz, A. (2020). Solar irradiance benchmarking for PV plants. *Solar Energy*.
[2] Smith, J. (2017). Load demand forecasting. *Energy Policy*.
[3] Roe, B. (2018). Grid tariffs. *Energy Economics*.
[4] Doe, J. (2019). Shortwave radiation. *Renewable Energy*.
[5] Poe, E. (2015). Microgrid dispatch. *IEEE Transactions*.
[6] Uncited, A. (2014). Never referenced anywhere. *Journal of Nothing*.
''';

void main() {
  test('five cited sources state the limited evidence base and the uncited '
      'bibliography entry leaves the list', () {
    final result = ReportConsistencyGate.apply(
      _report,
      sections: 11,
      accepted: 36,
      cited: 5,
      level: EvidenceLevel.theoretical,
      isEnglish: true,
      citedNumbers: const {1, 2, 3, 4, 5},
    );

    const sentence =
        'The evidence base of this report is limited to 5 cited sources, below '
        'the 8-source minimum an empirical claim needs.';

    // The limited base is stated in the summary AND in the limitations.
    expect(result.report.limitedEvidenceBase, isTrue);
    expect(result.report.limitedBaseSentenceAdded, isTrue);
    expect(sentence.allMatches(result.text).length, 2);
    final summary = result.text.substring(
      result.text.indexOf('### Executive Summary'),
      result.text.indexOf('## 11. Conclusion'),
    );
    final limitations = result.text.substring(
      result.text.indexOf('### Limitations'),
      result.text.indexOf('## References'),
    );
    expect(summary, contains(sentence));
    expect(limitations, contains(sentence));

    // The cited bibliography is contiguous 1..5 and nothing else survives.
    expect(result.report.uncitedBibliographyEntries, [6]);
    expect(result.text, contains('[5] Poe, E. (2015). Microgrid dispatch.'));
    expect(result.text, isNot(contains('[6]')));
    expect(result.text, isNot(contains('Never referenced anywhere')));

    // A report that reaches the minimum says nothing about a limited base.
    final healthy = ReportConsistencyGate.apply(
      _report,
      sections: 11,
      accepted: 36,
      cited: 8,
      level: EvidenceLevel.runtimeVerified,
      isEnglish: true,
      citedNumbers: const {1, 2, 3, 4, 5},
    );
    expect(healthy.report.limitedEvidenceBase, isFalse);
    expect(healthy.text, isNot(contains('limited to 8 cited sources')));
  });
}
