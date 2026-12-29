import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/services/research_audit.dart';
import 'package:arabic_ai_tutor/services/research_integrity_validator.dart';

EvidenceMatrix matrixWith({
  int verified = 0,
  int supported = 0,
  int contested = 0,
  int unverified = 0,
  int proposed = 0,
}) {
  final rows = <EvidenceMatrixRow>[
    for (var i = 0; i < verified; i++)
      EvidenceMatrixRow(
        claim: 'verified claim $i',
        sourceNumbers: const [1],
        status: VerificationStatus.verified,
        basis: '[1]',
      ),
    for (var i = 0; i < supported; i++)
      EvidenceMatrixRow(
        claim: 'supported claim $i',
        sourceNumbers: const [1],
        status: VerificationStatus.supported,
        basis: '[1]',
      ),
    for (var i = 0; i < contested; i++)
      EvidenceMatrixRow(
        claim: 'contested claim $i',
        sourceNumbers: const [1, 2],
        status: VerificationStatus.contested,
        basis: '[1] vs [2]',
      ),
    for (var i = 0; i < unverified; i++)
      EvidenceMatrixRow(
        claim: 'unverified claim $i',
        sourceNumbers: const [],
        status: VerificationStatus.unverified,
        basis: 'none',
      ),
    for (var i = 0; i < proposed; i++)
      EvidenceMatrixRow(
        claim: 'proposed claim $i',
        sourceNumbers: const [],
        status: VerificationStatus.proposed,
        basis: 'protocol',
      ),
  ];
  return EvidenceMatrix(
    rows: rows,
    contradictions: const [],
    unresolvedClaims: const [],
    gapValidation: 'ok',
    noveltyBoundaries: 'ok',
  );
}

const passingSectionTwo = r'''
y_t = \theta_t + \gamma_t + \varepsilon_t
\sum_{s} \gamma_{j,s} = 0
''';

const passingSectionSix = '''```stan
// y_t = \\theta_t + \\gamma_t + \\varepsilon_t
data {
  int N;
  vector[N] y;
}
parameters {
  real theta;
  real season1;
  real gamma;
  real<lower=0> sigma;
}
model {
  season1 ~ normal(0, 1);
  gamma ~ normal(0, 1);
  y ~ normal(theta + season1 + gamma, sigma);
}
```''';

void main() {
  const validator = AcademicIntegrityValidator();

  group('citation audit', () {
    test('passes only when vouched claims exist without conflict', () {
      final result = validator.auditCitations(
        text: 'Claim A [Verified] [1]. Claim B [Supported] [2].',
        matrix: matrixWith(),
        sourceCount: 2,
      );
      expect(result.verified, 1);
      expect(result.supported, 1);
      expect(result.vouched, 2);
      expect(result.passed, isTrue);
      expect(result.verdict, 'PASS');
      expect(result.statusLine, contains('Verified=1'));
    });

    test('needs revision when no verified or supported claims exist', () {
      final result = validator.auditCitations(
        text: 'A [Unverified] claim and a [Contested] claim.',
        matrix: matrixWith(),
        sourceCount: 2,
      );
      expect(result.vouched, 0);
      expect(result.passed, isFalse);
      expect(result.verdict, 'NEEDS REVISION');
    });

    test('needs revision when contested or unverified claims remain', () {
      final result = validator.auditCitations(
        text: '[Verified] [Supported] [Contested] [Unverified]',
        matrix: matrixWith(),
        sourceCount: 2,
      );
      expect(result.vouched, 2);
      expect(result.contested, 1);
      expect(result.unverified, 1);
      expect(result.passed, isFalse);
      expect(result.statusLine, contains('NEEDS REVISION'));
    });

    test('needs revision when citations point outside the bibliography', () {
      final result = validator.auditCitations(
        text: 'Supported claim [Supported] [1] and invented [9].',
        matrix: matrixWith(),
        sourceCount: 3,
      );
      expect(result.unmappedCitations, 1);
      expect(result.passed, isFalse);
      expect(result.verdict, 'NEEDS REVISION');
    });

    test('falls back to the evidence matrix when no inline tags exist', () {
      final result = validator.auditCitations(
        text: 'Prose without status tags.',
        matrix: matrixWith(verified: 2, supported: 1, proposed: 1),
        sourceCount: 2,
      );
      expect(result.vouched, 3);
      expect(result.passed, isTrue);
    });
  });

  group('equation-code audit', () {
    test('passes a standard Stan model with seasonal terms in the likelihood',
        () {
      final result = validator.auditEquationCode(
        sectionTwo: passingSectionTwo,
        sectionSix: passingSectionSix,
      );
      expect(result.passed, isTrue, reason: result.issues.join('; '));
      expect(result.status, 'PASS');
    });

    test('fails on banned non-standard functions such as smn_normal', () {
      final result = validator.auditEquationCode(
        sectionTwo: passingSectionTwo,
        sectionSix: '''```stan
parameters { real season1; real gamma; }
model {
  season1 ~ normal(0, 1);
  gamma ~ normal(0, 1);
  y ~ smn_normal(season1 + gamma, 1);
}
```''',
      );
      expect(result.passed, isFalse);
      expect(result.status, 'FAIL');
      expect(result.issues.join(' '), contains('smn_normal'));
    });

    test('fails when a declared seasonal parameter never enters the likelihood',
        () {
      final result = validator.auditEquationCode(
        sectionTwo: passingSectionTwo,
        sectionSix: '''```stan
parameters {
  real theta;
  real season1;
  real gamma;
}
model {
  y ~ normal(theta, 1);
}
```''',
      );
      expect(result.passed, isFalse);
      expect(result.issues.join(' '), contains('season1'));
      expect(result.issues.join(' '), contains('gamma'));
    });

    test('fails when additive structure becomes multiplicative without proof',
        () {
      final result = validator.auditEquationCode(
        sectionTwo: passingSectionTwo,
        sectionSix: '''```stan
parameters { real season1; real gamma; real theta; }
model {
  real mu = theta * season1;
  season1 ~ normal(0, 1);
  gamma ~ normal(0, 1);
  y ~ normal(mu + gamma, 1);
}
```''',
      );
      expect(result.passed, isFalse);
      expect(result.issues.join(' '), contains('multiplicative'));
    });

    test('fails when Section 6 has no code block', () {
      final result = validator.auditEquationCode(
        sectionTwo: passingSectionTwo,
        sectionSix: 'Prose only.',
      );
      expect(result.passed, isFalse);
      expect(result.issues.join(' '), contains('no Stan/PyMC code'));
    });

    test('never reports a bare PASS for reproducibility', () {
      final result = validator.auditEquationCode(
        sectionTwo: passingSectionTwo,
        sectionSix: passingSectionSix,
      );
      expect(result.reproducibility, 'PROTOCOL & STATICALLY VERIFIED');
      expect(result.reproducibility, isNot('PASS'));
    });
  });

  group('integrity summary', () {
    test('shows FAIL with the concrete reason in the equation row', () {
      final citations = validator.auditCitations(
        text: 'Claim [Verified] [1].',
        matrix: matrixWith(),
        sourceCount: 1,
      );
      final equation = validator.auditEquationCode(
        sectionTwo: passingSectionTwo,
        sectionSix: '```stan\nparameters { real season1; }\nmodel { y ~ normal(0, 1); }\n```',
      );
      final summary = validator.buildSummaryMarkdown(
        citations: citations,
        equation: equation,
        isEnglish: true,
        unmappedCitations: 0,
        fillerParagraphsRemoved: 0,
      );
      expect(summary, contains('Citation audit'));
      expect(summary, contains('Equation ↔ code consistency'));
      expect(summary, contains('FAIL'));
      expect(summary, contains('season1'));
      expect(summary, contains('PROTOCOL & STATICALLY VERIFIED'));
    });

    test('uses NEEDS REVISION instead of PASS when citations fail', () {
      final citations = validator.auditCitations(
        text: 'Only [Unverified] claim.',
        matrix: matrixWith(),
        sourceCount: 1,
      );
      final summary = validator.buildSummaryMarkdown(
        citations: citations,
        equation: null,
        isEnglish: true,
        unmappedCitations: 0,
        fillerParagraphsRemoved: 0,
      );
      expect(summary, contains('NEEDS REVISION'));
      expect(summary, isNot(contains('| Citation audit | PASS')));
    });
  });
}
