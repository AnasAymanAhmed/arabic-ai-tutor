import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/models/research_evidence_drawer.dart';
import 'package:arabic_ai_tutor/services/research_audit.dart';
import 'package:arabic_ai_tutor/services/research_evidence_engine.dart';

void main() {
  const plan = ResearchPlan(
    title: 'Bayesian Hierarchical Seasonal Forecasting',
    pathName: 'academic',
    depthName: 'high',
    questions: [
      ResearchQuestion(
        id: 'q1',
        text: 'How do hierarchical priors stabilize seasonal components?',
        focus: 'priors',
      ),
      ResearchQuestion(
        id: 'q2',
        text: 'Do seasonal rainfall trends rise or fall in coastal basins?',
        focus: 'trends',
      ),
    ],
    chapters: [
      ResearchChapter(title: 'Problem Formulation'),
      ResearchChapter(title: 'Model Specification'),
    ],
  );

  const cards = [
    ResearchEvidenceCard(
      number: 1,
      title: 'Bayesian hierarchical priors stabilize seasonal components',
      type: 'academic',
      kind: 'fulltext',
      venue: 'Journal of the American Statistical Association',
      year: 2025,
      fullText: 'We show hierarchical priors stabilize seasonal components.',
      score: 0.92,
      credibility: 'عالية',
    ),
    ResearchEvidenceCard(
      number: 2,
      title: 'Seasonal rainfall trends increase in coastal basins',
      type: 'academic',
      kind: 'abstract',
      year: 2024,
      abstractText: 'Rainfall trends increase across coastal basins.',
      score: 0.7,
      credibility: 'عالية',
    ),
    ResearchEvidenceCard(
      number: 3,
      title: 'Seasonal rainfall trends decline in coastal basins',
      type: 'academic',
      kind: 'abstract',
      year: 2024,
      abstractText: 'Rainfall trends decline across coastal basins.',
      score: 0.7,
      credibility: 'عالية',
    ),
  ];

  test('builds a claim-to-source matrix with verification tags and contradictions',
      () {
    const builder = EvidenceMatrixBuilder();
    final matrix = builder.build(
      plan: plan,
      cards: cards,
      isEnglish: true,
      existingConflicts: const ['[2] vs [3] report conflicting directions.'],
    );

    expect(matrix.rows, hasLength(3)); // 2 claims + proposed contribution
    expect(
      matrix.rows.first.status,
      anyOf(VerificationStatus.verified, VerificationStatus.supported),
    );
    expect(matrix.rows[1].status, VerificationStatus.contested);
    expect(matrix.rows.last.status, VerificationStatus.proposed);
    expect(matrix.contradictions, isNotEmpty);
    expect(matrix.unresolvedClaims, isNotEmpty);

    final markdown = matrix.toMarkdown(isEnglish: true);
    expect(markdown, contains('Evidence & Verification Matrix'));
    expect(markdown, contains('| C1 |'));
    expect(markdown, contains('[Contested]'));
    expect(markdown, contains('[Proposed]'));
    expect(markdown, contains('Research gap validation'));
    expect(markdown, contains('Novelty boundaries'));
  });

  test('detects contradictory evidence directly from opposing source text', () {
    const builder = EvidenceMatrixBuilder();
    final matrix = builder.build(
      plan: plan,
      cards: cards,
      isEnglish: true,
    );
    expect(
      matrix.contradictions.any(
        (line) => line.contains('[2]') && line.contains('[3]'),
      ),
      isTrue,
    );
  });

  test('flags a resolved gap when every claim has strong verified support', () {
    const builder = EvidenceMatrixBuilder();
    const resolvedPlan = ResearchPlan(
      title: 'Verified Topic',
      pathName: 'academic',
      depthName: 'high',
      questions: [
        ResearchQuestion(
          id: 'q1',
          text: 'Bayesian hierarchical priors stabilize seasonal components',
          focus: 'priors',
        ),
      ],
    );
    final matrix = builder.build(
      plan: resolvedPlan,
      cards: cards.take(1).toList(),
      isEnglish: true,
    );
    expect(matrix.unresolvedClaims, isEmpty);
    expect(matrix.gapValidation, contains('narrow the declared gap'));
  });

  test('audit strips unmapped citations and generic filler, then summarises', () {
    const matrix = EvidenceMatrix(
      rows: [
        EvidenceMatrixRow(
          claim: 'Hierarchical priors stabilize seasonal components',
          sourceNumbers: [1],
          status: VerificationStatus.verified,
          basis: '[1] peer-reviewed full text',
        ),
        EvidenceMatrixRow(
          claim: 'Proposed model',
          sourceNumbers: [],
          status: VerificationStatus.proposed,
          basis: 'formal protocol',
        ),
      ],
      contradictions: [],
      unresolvedClaims: [],
      gapValidation: 'ok',
      noveltyBoundaries: 'ok',
    );

    const text = '''
# Paper

## 1. Introduction

In today's rapidly evolving world, this paragraph is generic filler.

## 6. Reproducible Pipeline

```python
seed = 42
theta = y_t
```

## 7. Limitations

A real claim is supported [1] while an invented citation [9] must be flagged.
''';

    const auditor = ResearchIntegrityAuditor();
    final outcome = auditor.audit(
      text: text,
      drafts: const [text],
      sourceCount: 1,
      matrix: matrix,
      isEnglish: true,
    );

    expect(outcome.text, isNot(contains('[9]')));
    expect(outcome.text, contains('[1]'));
    expect(
      outcome.text,
      isNot(contains("In today's rapidly evolving world")),
    );
    expect(outcome.unmappedCitationsRemoved, 1);
    expect(outcome.fillerParagraphsRemoved, 1);
    expect(outcome.summaryMarkdown, contains('Research Integrity & Verification Summary'));
    expect(outcome.summaryMarkdown, contains('Citation audit'));
    expect(outcome.summaryMarkdown, contains('Reproducibility'));
    expect(outcome.notes.first, contains('Peer-Review & Integrity Audit'));
  });

  test('relabels fabricated diagnostics as unexecuted target criteria', () {
    const matrix = EvidenceMatrix(
      rows: [
        EvidenceMatrixRow(
          claim: 'Hierarchical priors stabilize seasonal components',
          sourceNumbers: [1],
          status: VerificationStatus.verified,
          basis: '[1] peer-reviewed full text',
        ),
      ],
      contradictions: [],
      unresolvedClaims: [],
      gapValidation: 'ok',
      noveltyBoundaries: 'ok',
    );
    const text = '''
# Paper

## 5. Simulation

Our sampler achieved ESS = 5000 and R̂ = 1.00.

## 7. Limitations

A real claim is supported [1].
''';
    const auditor = ResearchIntegrityAuditor();
    final outcome = auditor.audit(
      text: text,
      drafts: const [text],
      sourceCount: 1,
      matrix: matrix,
      isEnglish: true,
    );
    expect(
      outcome.text,
      contains(
        'ESS = 5000 and R̂ = 1.00. '
        '(Target Acceptance Criterion — Not Executed)',
      ),
    );
    expect(outcome.summaryMarkdown, contains('Reported-results guard'));
    // Section 12's body table never carries raw status banners and never points
    // at an internal audit appendix: granular diagnostics stay in the run log.
    expect(outcome.summaryMarkdown, isNot(contains('WARN')));
    expect(outcome.summaryMarkdown, isNot(contains('NEEDS REVISION')));
    expect(outcome.summaryMarkdown, isNot(contains('Appendix C')));
    expect(outcome.summaryMarkdown, isNot(contains('الملحق ج')));
    expect(
      outcome.notes.join(' '),
      contains('relabelled as Target Acceptance Criteria'),
    );
  });

  const verifiedMatrix = EvidenceMatrix(
    rows: [
      EvidenceMatrixRow(
        claim: 'Hierarchical priors stabilize seasonal components',
        sourceNumbers: [1],
        status: VerificationStatus.verified,
        basis: '[1] peer-reviewed full text',
      ),
    ],
    contradictions: [],
    unresolvedClaims: [],
    gapValidation: 'ok',
    noveltyBoundaries: 'ok',
  );

  test('overall verdict fails when Section 6 has no probabilistic code', () {
    const text = """
# Paper

## 1. Introduction

A real claim is supported [Verified] [1].

## 6. Reproducible Pipeline

Prose only, no code block at all.
""";
    const drafts = [
      '# Paper',
      'y_t = θ_t + ε_t',
      '',
      '',
      '',
      'Prose only, no code block at all.',
    ];
    const auditor = ResearchIntegrityAuditor();
    final outcome = auditor.audit(
      text: text,
      drafts: drafts,
      sourceCount: 1,
      matrix: verifiedMatrix,
      isEnglish: true,
    );
    expect(outcome.passed, isFalse);
    expect(outcome.failures.join(' '), contains('Equation'));
    // Section 12 keeps the granular detail inside the status row: it reports
    // the dimension that is still under review instead of shouting FAIL.
    expect(outcome.summaryMarkdown, contains('Research Integrity'));
    expect(outcome.summaryMarkdown, contains('Verification status'));
    expect(
      outcome.summaryMarkdown,
      contains('2 core dimension(s) still need author review'),
    );
    expect(
      outcome.summaryMarkdown,
      contains('Dimensions under review: Equation ↔ code; '
          'Mathematical proof rigor'),
    );
    expect(outcome.summaryMarkdown, isNot(contains('OVERALL VERDICT')));
  });

  test('Section 12 reports the live Pyodide execution, not a static scan', () {
    const text = """
# Paper

## 1. Introduction

A real claim is supported [Verified] [1].

## 10. Reproducible Pipeline

```python
import numpy as np
SEED = 42
```
""";
    const auditor = ResearchIntegrityAuditor();
    final executed = auditor.audit(
      text: text,
      drafts: const [text],
      sourceCount: 1,
      matrix: verifiedMatrix,
      isEnglish: true,
      pyodideExecuted: true,
    );
    expect(
      executed.summaryMarkdown,
      contains('Executed Live via Pyodide Sandbox (SEED = 42)'),
    );
    expect(
      executed.summaryMarkdown,
      isNot(contains('No Live Runtime Execution')),
    );

    final staticScan = auditor.audit(
      text: text,
      drafts: const [text],
      sourceCount: 1,
      matrix: verifiedMatrix,
      isEnglish: true,
    );
    expect(
      staticScan.summaryMarkdown,
      contains('No Live Runtime Execution'),
    );
    expect(
      staticScan.summaryMarkdown,
      isNot(contains('Executed Live via Pyodide Sandbox')),
    );
  });

  test('chapter gate failures are merged into the overall verdict', () {
    const text = """
# Paper

A real claim is supported [Verified] [1].
""";
    const auditor = ResearchIntegrityAuditor();
    final outcome = auditor.audit(
      text: text,
      drafts: const [text],
      sourceCount: 1,
      matrix: verifiedMatrix,
      isEnglish: true,
      chapterFailures: const [
        'Section 2 — chapter has 120 words; the minimum is 857.',
      ],
    );
    expect(outcome.passed, isFalse);
    expect(outcome.failures.first, contains('Section 2'));
    expect(outcome.failures.join(' '), contains('minimum is 857'));
    // The summary lists the dimension under review once instead of repeating
    // the full defect list three times.
    expect(
      outcome.summaryMarkdown,
      contains('Dimensions under review: Section 2'),
    );
  });
}
