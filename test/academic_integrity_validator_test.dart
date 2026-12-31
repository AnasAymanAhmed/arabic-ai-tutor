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

const passingPyMCSectionSix = '''```python
# Requirements: pymc>=5.10, pytensor>=2.18, numpy>=1.26, arviz>=0.17
import numpy as np
import pymc as pm
import pytensor.tensor as pt
from pytensor import scan

RANDOM_SEED = 42

def generate_synthetic_multiseasonal_data(seed=42):
    rng = np.random.default_rng(seed)
    return rng.normal(size=120)

y = generate_synthetic_multiseasonal_data(seed=RANDOM_SEED)

with pm.Model() as model:
    R_mat = pm.HalfNormal("R_mat", sigma=1.0)
    Q_cov = pm.HalfNormal("Q_cov", sigma=1.0)
    sigma_e = pm.HalfNormal("sigma_e", sigma=1.0)
    seasonal_1 = pm.Normal("seasonal_1", mu=0.0, sigma=1.0, shape=12)

    def step(state, R_mat, Q_cov, seasonal_1):
        mu_t = state + R_mat * seasonal_1[0] + Q_cov * 0.1
        return mu_t

    states, _ = scan(
        fn=step,
        outputs_info=pt.zeros(1),
        non_sequences=[R_mat, Q_cov, seasonal_1],
        n_steps=y.shape[0],
    )
    mu = states[:, 0] + sigma_e * 0.0
    y_obs = pm.Normal("y_obs", mu=mu, sigma=sigma_e, observed=y)
```''';

const unusedVariablePyMCSectionSix = '''```python
import pymc as pm
import pytensor.tensor as pt
from pytensor import scan

y = pt.zeros(20)

with pm.Model() as model:
    R_mat = pm.HalfNormal("R_mat", sigma=1.0)
    Q_cov = pm.HalfNormal("Q_cov", sigma=1.0)
    sigma_e = pm.HalfNormal("sigma_e", sigma=1.0)

    def step(state):
        return state

    states, _ = scan(fn=step, outputs_info=pt.zeros(1), n_steps=y.shape[0])
    mu = states[:, 0] + Q_cov * 0.1 + sigma_e * 0.0
    y_obs = pm.Normal("y_obs", mu=mu, sigma=sigma_e, observed=y)
```''';

const missingObservedPyMCSectionSix = '''```python
import pymc as pm
import pytensor.tensor as pt
from pytensor import scan

y = pt.zeros(20)

with pm.Model() as model:
    R_mat = pm.HalfNormal("R_mat", sigma=1.0)
    Q_cov = pm.HalfNormal("Q_cov", sigma=1.0)
    sigma_e = pm.HalfNormal("sigma_e", sigma=1.0)

    def step(state, R_mat, Q_cov):
        return state + R_mat * Q_cov

    states, _ = scan(fn=step, outputs_info=pt.zeros(1), n_steps=y.shape[0])
    mu = states[:, 0] + sigma_e * 0.0
    y_obs = pm.Normal("y_obs", mu=mu, sigma=sigma_e)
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

    test(
      'ignores markdown links and years when counting unmapped citations',
      () {
        final result = validator.auditCitations(
          text:
              'See [1](https://example.com) and the [2024] report, '
              'supported by [1] and [Verified].',
          matrix: matrixWith(),
          sourceCount: 1,
        );
        expect(result.unmappedCitations, 0);
      },
    );

    test('distinctCitations keeps in-range numbers only', () {
      final citations = AcademicIntegrityValidator.distinctCitations(
        'a [1] b [2] c [1] d [9] e [2024] f [3](https://x.dev)',
        3,
      );
      expect(citations, {1, 2});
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
    test(
      'passes a standard Stan model with seasonal terms in the likelihood',
      () {
        final result = validator.auditEquationCode(
          sectionTwo: passingSectionTwo,
          sectionSix: passingSectionSix,
        );
        expect(result.passed, isTrue, reason: result.issues.join('; '));
        expect(result.status, 'PASS');
      },
    );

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

    test(
      'fails when a declared seasonal parameter never enters the likelihood',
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
      },
    );

    test(
      'fails when additive structure becomes multiplicative without proof',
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
      },
    );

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

  group('PyMC data-flow audit', () {
    test(
      'passes when R_mat, Q_cov, sigma_e and step are used after definition',
      () {
        final result = validator.auditPyMCDataFlow(passingPyMCSectionSix);
        expect(result.applicable, isTrue);
        expect(result.passed, isTrue, reason: result.issues.join('; '));
        expect(result.status, 'PASS');
        expect(result.evidenceReason, contains('observed=: present'));
        expect(result.evidenceReason, contains('R_mat: defined at line'));
        expect(result.evidenceReason, contains('Q_cov: defined at line'));
        expect(result.evidenceReason, contains('sigma_e: defined at line'));
        expect(result.evidenceReason, contains('step: defined at line'));
      },
    );

    test(
      'fails a defined-but-unused R_mat instead of accepting declaration only',
      () {
        final result = validator.auditPyMCDataFlow(
          unusedVariablePyMCSectionSix,
        );
        expect(result.applicable, isTrue);
        expect(result.passed, isFalse);
        expect(result.status, 'FAIL');
        expect(result.issues.join(' '), contains('R_mat'));
        expect(result.issues.join(' '), contains('defined but never used'));
      },
    );

    test('fails when the likelihood is not connected with observed=', () {
      final result = validator.auditPyMCDataFlow(missingObservedPyMCSectionSix);
      expect(result.passed, isFalse);
      expect(result.issues.join(' '), contains('observed='));
    });

    test('reports N/A for Stan code and keeps the Stan equation audit', () {
      final audit = validator.auditEquationCode(
        sectionTwo: passingSectionTwo,
        sectionSix: passingSectionSix,
      );
      expect(audit.dataFlow.applicable, isFalse);
      expect(audit.dataFlow.status, 'N/A');
      expect(audit.passed, isTrue, reason: audit.issues.join('; '));
    });

    test('passes a full additive PyMC model across Sections 2, 3 and 6', () {
      final audit = validator.auditEquationCode(
        sectionTwo: passingSectionTwo,
        sectionThree: '## Posterior\nθ_t = θ_{t-1} + η_t',
        sectionSix: passingPyMCSectionSix,
      );
      expect(audit.passed, isTrue, reason: audit.issues.join('; '));
      expect(audit.modelStructure, 'additive');
      expect(audit.modelStructureStatus, 'PASS');
      expect(audit.dataFlow.status, 'PASS');
    });

    test('flags a model structure change between Sections 2 and 3', () {
      final audit = validator.auditEquationCode(
        sectionTwo: passingSectionTwo,
        sectionThree: '## Posterior\nμ_t = \\theta_t \\times \\gamma_t',
        sectionSix: passingPyMCSectionSix,
      );
      expect(audit.passed, isFalse);
      expect(audit.modelStructureStatus, 'FAIL');
      expect(audit.issues.join(' '), contains('Section 3'));
      expect(audit.issues.join(' '), contains('multiplicative'));
    });
  });

  group('executed-results guard and audited summary reasons', () {
    test('flags unquoted numeric ESS/R̂/CRPS/MASE values', () {
      final result = validator.auditReportedMetrics(
        'Our sampler achieved ESS = 5000 and R̂ = 1.00.\n'
        'The model reached CRPS = 0.31 and MASE = 0.77.',
      );
      expect(result.passed, isFalse);
      expect(result.status, 'WARN');
      expect(result.violations, hasLength(2));
      expect(result.statusLine, contains('ESS = 5000'));
    });

    test('flags RMSE, coverage, p-value, interval and posterior summaries', () {
      final result = validator.auditReportedMetrics(
        'The holdout RMSE = 0.42 confirms the fit.\n'
        'Interval coverage 0.93 across all folds.\n'
        'The gain was significant, p = 0.03.\n'
        'The 95% confidence interval [0.31, 0.55] excludes zero.\n'
        'The posterior mean 0.71 ± 0.04 is stable.',
      );
      expect(result.passed, isFalse);
      expect(result.violations, hasLength(5));
      expect(result.statusLine, contains('RMSE'));
    });

    test('ignores metric-like tokens inside code spans and fences', () {
      final result = validator.auditReportedMetrics(
        '```python\nrmse = 0.42\ncoverage = 0.93\nAIC = 812\n```\n'
        'The helper `rmse = 0.42` only computes a number.',
      );
      expect(result.passed, isTrue);
    });

    test('allows targets and values quoted from a verified [N]', () {
      final result = validator.auditReportedMetrics(
        'Target acceptance criteria: R̂ < 1.01 and ESS_bulk > 400.\n'
        'The reported CRPSS = 0.42 [2] on the same dataset.\n'
        'MASE = 0.88 is the target threshold.',
      );
      expect(result.passed, isTrue);
      expect(result.status, 'PASS');
    });

    test(
      'adds an Audit Evidence & Reason column and static execution status',
      () {
        final citations = validator.auditCitations(
          text: 'Claim [Verified] [1].',
          matrix: matrixWith(),
          sourceCount: 1,
        );
        final equation = validator.auditEquationCode(
          sectionTwo: passingSectionTwo,
          sectionThree: 'θ_t = θ_{t-1} + η_t',
          sectionSix: unusedVariablePyMCSectionSix,
        );
        final metrics = validator.auditReportedMetrics('ESS = 5000');
        final summary = validator.buildSummaryMarkdown(
          citations: citations,
          equation: equation,
          isEnglish: true,
          unmappedCitations: 0,
          fillerParagraphsRemoved: 0,
          metrics: metrics,
        );
        expect(summary, contains('Audit Evidence & Reason'));
        expect(summary, contains('PyMC data-flow audit'));
        expect(summary, contains('Model structure consistency (2/3/10)'));
        expect(
          summary,
          contains('STATICALLY VERIFIED (No Live Runtime Execution)'),
        );
        expect(summary, contains('TARGETS ONLY — NOT EXECUTED'));
        expect(summary, contains('R_mat'));
        expect(summary, contains('defined but never used'));
        expect(summary, contains('ESS = 5000'));
      },
    );
  });

  group('state-space matrix integrity', () {
    const blockDiagonalSectionSix = '''```python
import numpy as np
import pymc as pm
import pytensor.tensor as pt
from pytensor import scan

trend_dim = 2
p = 4
F_mat = np.zeros((p, p))
F_mat[0, 0] = 1.0  # level
F_mat[1, 1] = 1.0  # slope
F_mat[2, 2] = 1.0  # seasonal lag 1
F_mat[3, 2] = 1.0  # seasonal lag 2
R_mat = np.eye(p)
Q_cov = np.eye(p)
sigma_e = pm.HalfNormal("sigma_e", sigma=1.0)
y = np.zeros(24)

with pm.Model() as model:
    def step(state):
        return F_mat @ state
    states, _ = scan(fn=step, outputs_info=pt.zeros(p), n_steps=y.shape[0])
    mu = states[:, 0] + sigma_e * 0.0 + Q_cov[0, 0] * 0.0 + R_mat[0, 0] * 0.0
    y_obs = pm.Normal("y_obs", mu=mu, sigma=sigma_e, observed=y)
```''';

    test('passes a block-diagonal F_mat with matching dimensions', () {
      final result = validator.auditStateSpaceMatrix(blockDiagonalSectionSix);
      expect(result.applicable, isTrue);
      expect(result.passed, isTrue, reason: result.issues.join('; '));
      expect(result.status, 'PASS');
      expect(result.evidenceReason, contains('trend block=0..1'));
    });

    test('fails when a seasonal row mixes in the trend block', () {
      final result = validator.auditStateSpaceMatrix('''```python
import numpy as np
import pymc as pm
import pytensor.tensor as pt
from pytensor import scan
trend_dim = 2
p = 4
F_mat = np.zeros((p, p))
F_mat[0, 0] = 1.0
F_mat[1, 1] = 1.0
F_mat[2, 1] = 1.0  # seasonal row points into the trend block
F_mat[3, 2] = 1.0
R_mat = np.eye(p)
Q_cov = np.eye(p)
sigma_e = pm.HalfNormal("sigma_e", sigma=1.0)
y = np.zeros(24)
with pm.Model() as model:
    def step(state):
        return F_mat @ state
    states, _ = scan(fn=step, outputs_info=pt.zeros(p), n_steps=y.shape[0])
    mu = states[:, 0] + sigma_e * 0.0
    y_obs = pm.Normal("y_obs", mu=mu, sigma=sigma_e, observed=y)
```''');
      expect(result.applicable, isTrue);
      expect(result.passed, isFalse);
      expect(result.issues.join(' '), contains('block-diagonal'));
      expect(result.issues.join(' '), contains('F=1 mixing'));
    });

    test('fails when the trend indicator is placed in a seasonal row', () {
      final result = validator.auditStateSpaceMatrix('''```python
import numpy as np
import pymc as pm
import pytensor.tensor as pt
from pytensor import scan
trend_dim = 2
p = 4
F_mat = np.zeros((p, p))
F_mat[0, 0] = 1.0
F_mat[1, 1] = 1.0
F_mat[2, 0] = 1.0  # trend F=1 leaking into a seasonal row
F_mat[3, 2] = 1.0
R_mat = np.eye(p)
Q_cov = np.eye(p)
sigma_e = pm.HalfNormal("sigma_e", sigma=1.0)
y = np.zeros(24)
with pm.Model() as model:
    def step(state):
        return F_mat @ state
    states, _ = scan(fn=step, outputs_info=pt.zeros(p), n_steps=y.shape[0])
    mu = states[:, 0] + sigma_e * 0.0
    y_obs = pm.Normal("y_obs", mu=mu, sigma=sigma_e, observed=y)
```''');
      expect(result.passed, isFalse);
      expect(result.issues.join(' '), contains('trend block'));
    });

    test('fails when Q_cov dimension does not match the state dimension', () {
      final result = validator.auditStateSpaceMatrix('''```python
import numpy as np
import pymc as pm
import pytensor.tensor as pt
from pytensor import scan
trend_dim = 2
p = 4
F_mat = np.zeros((p, p))
F_mat[0, 0] = 1.0
F_mat[1, 1] = 1.0
F_mat[2, 2] = 1.0
F_mat[3, 2] = 1.0
R_mat = np.eye(p)
Q_cov = np.eye(3)
sigma_e = pm.HalfNormal("sigma_e", sigma=1.0)
y = np.zeros(24)
with pm.Model() as model:
    def step(state):
        return F_mat @ state
    states, _ = scan(fn=step, outputs_info=pt.zeros(p), n_steps=y.shape[0])
    mu = states[:, 0] + sigma_e * 0.0
    y_obs = pm.Normal("y_obs", mu=mu, sigma=sigma_e, observed=y)
```''');
      expect(result.passed, isFalse);
      expect(result.issues.join(' '), contains('Q_cov dimension 3'));
    });

    test('detects mixing inside a literal np.array F_mat', () {
      final result = validator.auditStateSpaceMatrix('''```python
import numpy as np
import pymc as pm
import pytensor.tensor as pt
from pytensor import scan
trend_dim = 2
F_mat = np.array([
    [1.0, 1.0, 0.0, 0.0],
    [0.0, 1.0, 0.0, 0.0],
    [0.0, 1.0, 1.0, 0.0],
    [0.0, 0.0, 1.0, 0.0],
])
sigma_e = pm.HalfNormal("sigma_e", sigma=1.0)
y = np.zeros(24)
with pm.Model() as model:
    def step(state):
        return F_mat @ state
    states, _ = scan(fn=step, outputs_info=pt.zeros(4), n_steps=y.shape[0])
    mu = states[:, 0] + sigma_e * 0.0
    y_obs = pm.Normal("y_obs", mu=mu, sigma=sigma_e, observed=y)
```''');
      expect(result.applicable, isTrue);
      expect(result.passed, isFalse);
      expect(result.issues.join(' '), contains('F_mat[2,1]'));
    });

    test('is N/A when no F_mat is declared', () {
      final result = validator.auditStateSpaceMatrix(passingPyMCSectionSix);
      expect(result.applicable, isFalse);
      expect(result.status, 'N/A');
    });

    test('adds a state-space row to the integrity summary', () {
      final citations = validator.auditCitations(
        text: 'Claim [Verified] [1].',
        matrix: matrixWith(),
        sourceCount: 1,
      );
      final equation = validator.auditEquationCode(
        sectionTwo: passingSectionTwo,
        sectionSix: blockDiagonalSectionSix,
      );
      final summary = validator.buildSummaryMarkdown(
        citations: citations,
        equation: equation,
        isEnglish: true,
        unmappedCitations: 0,
        fillerParagraphsRemoved: 0,
      );
      expect(summary, contains('State-space matrix integrity'));
      expect(summary, contains('PASS — `F_mat` is block-diagonal'));
    });
  });

  group('notation, language and artifact audits', () {
    const validator = AcademicIntegrityValidator();

    test('maps Section 2 Greek symbols to Section 6 identifiers', () {
      final result = validator.auditNotationConsistency(
        sectionTwo: 'The observation noise is σ and the seasonal effect is γ.',
        sectionSix:
            '```python\n'
            'sigma_e = pm.HalfNormal("sigma_e", 1.0)\n'
            'gamma = pm.Normal("gamma", 0.0, 1.0)\n'
            '```',
      );
      expect(result.applicable, isTrue);
      expect(result.passed, isTrue);
      expect(result.checks, contains('σ↔sigma'));
      expect(result.checks, contains('γ↔gamma'));
    });

    test('fails when a declared Greek symbol has no code counterpart', () {
      final result = validator.auditNotationConsistency(
        sectionTwo: 'The observation noise is σ.',
        sectionSix: '```python\nmu = 0.0\n```',
      );
      expect(result.passed, isFalse);
      expect(result.issues.join(' '), contains('sigma'));
    });

    test('flags a full English sentence inside an Arabic report', () {
      final issues = validator.auditLanguagePurity(
        'هذه جملة عربية سليمة. This is a complete English sentence that '
        'should never appear inside the Arabic report body.',
        expectEnglish: false,
      );
      expect(issues, isNotEmpty);
    });

    test('flags the ببيس typo and accepts the corrected بايز', () {
      expect(validator.auditTypography('نموذج ببيس الهرمي'), isNotEmpty);
      expect(validator.auditTypography('نموذج بايز الهرمي'), isEmpty);
    });

    test('requires a table, equation, or code block in every chapter', () {
      expect(
        validator.auditArtifactPresence('نص عادي بلا أي عنصر تحليلي.'),
        isNotEmpty,
      );
      expect(
        validator.auditArtifactPresence(
          '| Symbol | Meaning |\n| --- | --- |\n| σ | noise |',
        ),
        isEmpty,
      );
      expect(validator.auditArtifactPresence('y_t = F x_t + ε_t'), isEmpty);
    });
  });

  group('Section 6 code extraction', () {
    const validator = AcademicIntegrityValidator();

    test('audits the PyMC fence even when another fence comes first', () {
      final result = validator.auditPyMCDataFlow(
        '```bash\npip install pymc\n```\n\n'
        '```python\n'
        'import pymc as pm\n'
        'R_mat = 1\n'
        'Q_cov = 1\n'
        'sigma_e = 1\n'
        'step = 1\n'
        'mu = R_mat + Q_cov + sigma_e + step\n'
        'y = [1.0]\n'
        'with pm.Model() as model:\n'
        '    pm.Normal("y_obs", mu=mu, sigma=sigma_e, observed=y)\n'
        '```',
      );
      expect(result.applicable, isTrue);
      expect(result.checks.join(' '), contains('state transition scan'));
      expect(
        result.checks.join(' '),
        contains('pm.Normal("y_obs", ...): present'),
      );
    });

    test('treats un-fenced Python as code, not as a missing code block', () {
      final result = validator.auditEquationCode(
        sectionTwo: 'y_t = θ_t + ε_t',
        sectionSix:
            '# Requirements: pymc>=5.10\n'
            'import pymc as pm\n'
            'with pm.Model() as model:\n'
            '    pm.Normal("y_obs", mu=0.0, sigma=1.0, observed=y)',
      );
      expect(
        result.issues.join(' '),
        isNot(contains('no Stan/PyMC code block found')),
      );
    });
  });

  test(
    'Python quality audit rejects scalar rebinding and undefined normal()',
    () {
      const validator = AcademicIntegrityValidator();
      final issues = validator.auditPythonQuality(
        '```python\n'
        'mu_true = np.zeros(T)\n'
        'mu_true = 10.0\n'
        'eps = normal(0, 1)\n'
        '```',
      );
      expect(issues.join(' '), contains('rebound to a scalar'));
      expect(issues.join(' '), contains('normal(...)'));
      expect(
        validator.auditPythonQuality(
          '```python\n'
          'mu_true = np.zeros(T)\n'
          'mu_true[0] = 10.0\n'
          'from scipy.stats import norm\n'
          'eps = norm.logpdf(0.0)\n'
          '```',
        ),
        isEmpty,
      );
    },
  );

  test('Python quality audit rejects the N(...) shorthand', () {
    const validator = AcademicIntegrityValidator();
    final issues = validator.auditPythonQuality(
      '```python\n'
      '# y_t ~ N(theta_t, sigma_e)\n'
      'import pymc as pm\n'
      '```',
    );
    expect(issues.join(' '), contains('`N(...)`'));
    expect(
      validator.auditPythonQuality(
        '```python\n'
        '# y_t ~ Normal(theta_t, sigma_e)\n'
        'import pymc as pm\n'
        'with pm.Model():\n'
        '    pm.Normal("y_obs", mu=0.0, sigma=1.0, observed=y)\n'
        '```',
      ),
      isEmpty,
    );
  });
}
