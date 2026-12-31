import 'dart:convert';

import 'package:arabic_ai_tutor/models/research_evidence_drawer.dart';
import 'package:arabic_ai_tutor/services/math_formalism_validator.dart';
import 'package:arabic_ai_tutor/services/research_evidence_engine.dart';
import 'package:arabic_ai_tutor/services/research_ir_compiler.dart';
import 'package:flutter_test/flutter_test.dart';

ResearchIr _ir() => const ResearchIrCompiler().deterministic(
  topic: 'Bayesian seasonal forecasting',
  chapters: const [
    ResearchChapter(title: 'Problem Formulation'),
    ResearchChapter(title: 'Model Specification'),
    ResearchChapter(title: 'Posterior Inference'),
  ],
  cards: const [
    ResearchEvidenceCard(number: 1, type: 'academic', title: 'State-space'),
  ],
  isEnglish: true,
);

ResearchIr _unitIr() => const ResearchIr(
  topic: 'physics',
  symbols: [
    ResearchSymbol(
      symbol: 't',
      name: 'elapsed time',
      mathType: ResearchSymbol.vector,
      shape: '(T,)',
      unitOrDomain: 'seconds',
    ),
    ResearchSymbol(
      symbol: 'd',
      name: 'distance',
      mathType: ResearchSymbol.vector,
      shape: '(T,)',
      unitOrDomain: 'meters',
    ),
    ResearchSymbol(
      symbol: 's',
      name: 'speed',
      mathType: ResearchSymbol.vector,
      shape: '(T,)',
      unitOrDomain: 'meters',
    ),
    ResearchSymbol(
      symbol: 'w',
      name: 'normalised weight',
      mathType: ResearchSymbol.vector,
      shape: '(T,)',
      unitOrDomain: 'dimensionless',
    ),
  ],
);

const _validSpecJson = '''
```json
{
  "objective": "minimise expected CRPS",
  "log_posterior": "log p(θ|y) = Σ_t log N(y_t | F θ_t, R) + log p(θ)",
  "algorithm_steps": [
    "assemble F, Q and R from the typed symbols",
    "run pytensor.scan over t = 1..T",
    "evaluate the log-posterior with log-sum-exp",
    "sample with NUTS and clip the gradient norm"
  ],
  "complexity": {"time": "O(T p^3)", "space": "O(T p^2)"},
  "stability_guards": ["log-sum-exp", "cholesky jitter", "gradient-clipping"],
  "seed": 42
}
```
''';

void main() {
  group('LaTeX canonicalizer', () {
    const canonicalizer = LatexCanonicalizer();

    test('normalises Greek and statistical glyphs', () {
      final result = canonicalizer.canonicalize(
        r'\alpha + \theta + \Theta + \eta + \epsilon',
      );
      expect(result.text, 'α + θ + Θ + η + ε');
    });

    test('applies the longest command first', () {
      expect(canonicalizer.canonicalize(r'A \subseteq B').text, 'A ⊆ B');
      expect(canonicalizer.canonicalize(r'A \subset B').text, 'A ⊂ B');
      expect(canonicalizer.canonicalize(r'x \to \infty').text, 'x → ∞');
      expect(
        canonicalizer.canonicalize(r'x \in \mathbb{R}^{T}').text,
        'x ∈ ℝ^{T}',
      );
    });

    test('normalises statistical symbols and relations', () {
      expect(canonicalizer.canonicalize(r'\hat{R} < 1.01').text, 'R̂ < 1.01');
      expect(canonicalizer.canonicalize(r'p \propto q').text, 'p ∝ q');
      expect(canonicalizer.canonicalize(r'a \mid b').text, 'a ∣ b');
    });

    test('balances braces and reports the repair', () {
      final result = canonicalizer.canonicalize('f(x} = {y');
      expect(
        '{'.allMatches(result.text).length,
        '}'.allMatches(result.text).length,
      );
      expect(result.repairs.join(' '), contains('unbalanced closing brace'));
      expect(result.repairs.join(' '), contains('unclosed "{"'));
    });

    test('normalises pmatrix environments into bracketed matrices', () {
      final environment = canonicalizer.canonicalize(
        r'$\begin{pmatrix} a & b \\ c & d \end{pmatrix}$',
      );
      expect(environment.text, contains('[ a, b ; c, d ]'));
      expect(environment.text, isNot(contains('pmatrix')));

      final array = canonicalizer.canonicalize(
        r'$\begin{array}{cc} a & b \\ c & d \end{array}$',
      );
      expect(array.text, contains('[ a, b ; c, d ]'));

      final artifact = canonicalizer.canonicalize(r'A = pmatrix a & b \\ c & d');
      expect(artifact.text, isNot(contains('pmatrix')));
      expect(artifact.text, contains('[ a, b ; c, d ]'));
    });

    test('balances \\left and \\right pairs', () {
      final unclosed = canonicalizer.canonicalize(r'\left( x + y');
      expect(unclosed.text, contains(r'\right.'));
      expect(unclosed.repairs.join(' '), contains('unpaired \\left'));

      final extra = canonicalizer.canonicalize(r'x \right) + y');
      expect(extra.text, isNot(contains(r'\right)')));
      expect(extra.repairs.join(' '), contains('unmatched \\right'));
    });

    test('never rewrites fenced code blocks', () {
      const input = 'Text\n```python\nvalue = {a\n```\n';
      final result = canonicalizer.canonicalize(input);
      expect(result.text, contains('value = {a'));
      expect(result.repairs, isEmpty);
    });
  });

  group('Tensor dimensionality checker', () {
    const checker = TensorDimensionalityChecker();

    test('flags a symbol that is absent from ResearchIR.symbols', () {
      final issues = checker.check('y_t = F @ zeta_t', ir: _ir());
      expect(
        issues.map((issue) => issue.code),
        contains('tensor.undeclared_symbol'),
      );
      expect(
        issues.map((issue) => issue.message).join(' '),
        contains('"zeta"'),
      );
    });

    test('accepts a compatible matrix-vector product', () {
      final issues = checker.check('y_t = F @ θ_t', ir: _ir());
      expect(issues, isEmpty);
    });

    test('rejects incompatible inner dimensions', () {
      final issues = checker.check('y_t = F @ R', ir: _ir());
      expect(
        issues.map((issue) => issue.message).join(' '),
        contains('inner dimensions p ≠ T'),
      );
    });

    test('rejects a product whose result contradicts the declared LHS', () {
      final issues = checker.check('R = F @ Q', ir: _ir());
      expect(
        issues.map((issue) => issue.message).join(' '),
        contains('but R is declared (T, T)'),
      );
    });

    test('reports a shaped symbol with no declared shape', () {
      const ir = ResearchIr(
        topic: 't',
        symbols: [
          ResearchSymbol(
            symbol: 'A',
            name: 'operator',
            mathType: ResearchSymbol.operator_,
          ),
        ],
      );
      final issues = checker.check('A @ y_t', ir: ir);
      expect(
        issues.map((issue) => issue.code),
        contains('tensor.missing_shape'),
      );
    });
  });

  group('Physical unit homogeneity guard', () {
    const guard = UnitHomogeneityGuard();

    test('rejects adding incompatible physical units', () {
      final issues = guard.check('z = t + d', ir: _unitIr());
      expect(issues, hasLength(1));
      expect(issues.first.code, 'unit.inhomogeneous_addition');
      expect(issues.first.message, contains('time'));
      expect(issues.first.message, contains('length'));
    });

    test('accepts additions of identical units and dimensionless terms', () {
      expect(guard.check('z = s + d', ir: _unitIr()), isEmpty);
      expect(guard.check('z = w + d', ir: _unitIr()), isEmpty);
    });

    test('rejects a transcendental function of a dimensional quantity', () {
      final issues = guard.check('z = log(t) + 1', ir: _unitIr());
      expect(
        issues.map((issue) => issue.code),
        contains('unit.transcendental_argument'),
      );
    });
  });

  group('Hypothesis-to-theorem traceability', () {
    const traceability = HypothesisTraceability();

    test('flags a theorem with no [Supports H#] tag', () {
      final issues = traceability.check(
        '## Theorem 1\n\nThe estimator is consistent.\n\n'
        '## Lemma 1\n\nThe bound decays.',
        ir: _ir(),
      );
      final messages = issues.map((issue) => issue.message).join(' ');
      expect(messages, contains('no [Supports H#] traceability tag'));
    });

    test('accepts tagged statements that name real hypotheses', () {
      final issues = traceability.check(
        '## Theorem 1 [Supports H1]\n\nProof.\n\n'
        '## Lemma 1 [Supports H2]\n\nProof.',
        ir: _ir(),
      );
      expect(issues, isEmpty);
    });

    test('flags a tag that names an unknown hypothesis', () {
      final issues = traceability.check(
        '## Theorem 1 [Supports H9]\n\nProof.\n\n'
        '## Lemma 1 [Supports H1]\n\nProof.',
        ir: _ir(),
      );
      expect(
        issues.map((issue) => issue.message).join(' '),
        contains('unknown hypothesis H9'),
      );
    });

    test('requires Theorem 1 and Lemma 1 in Engine 3 text', () {
      final issues = traceability.check('No formal statement here.', ir: _ir());
      final messages = issues.map((issue) => issue.message).join(' ');
      expect(messages, contains('Theorem 1 is mandatory'));
      expect(messages, contains('Lemma 1 is mandatory'));
    });
  });

  group('MathToCodeSpec validation', () {
    const validator = MathToCodeSpecValidator();

    test('accepts a complete specification', () {
      final spec = MathToCodeSpec.tryParse(_validSpecJson);
      expect(spec, isNotNull);
      expect(validator.validate(spec), isEmpty);
      expect(spec!.seed, 42);
      expect(spec.timeComplexity, 'O(T p^3)');
    });

    test('rejects a specification without stability guards or seed', () {
      final spec = MathToCodeSpec.tryParse(
        jsonEncode({
          'objective': 'minimise CRPS',
          'log_posterior': 'log p(θ|y)',
          'algorithm_steps': ['a', 'b', 'c'],
          'complexity': {'time': 'O(T)', 'space': 'O(T)'},
          'stability_guards': ['log-sum-exp'],
          'seed': 7,
        }),
      );
      final issues = validator.validate(spec);
      final codes = issues.map((issue) => issue.code).toList();
      expect(codes, contains('spec.missing_guard'));
      expect(codes, contains('spec.missing_seed'));
    });

    test('rejects a missing artefact', () {
      final issues = validator.validate(null);
      expect(issues.single.code, 'spec.missing');
    });

    test('the deterministic spec passes the same contract', () {
      final spec = MathToCodeSpec.deterministic(_ir());
      expect(validator.validate(spec), isEmpty);
      expect(spec.stabilityGuards, contains('log-sum-exp'));
      expect(spec.logPosterior, contains('log p('));
    });

    test('ignores prose braces before the JSON artefact', () {
      final spec = MathToCodeSpec.tryParse(
        'Derivation \\frac{a}{b} then the artefact:\n$_validSpecJson',
      );
      expect(spec, isNotNull);
      expect(spec!.objective, 'minimise expected CRPS');
    });
  });

  group('MathFormalismValidator', () {
    const validator = MathFormalismValidator();

    test('publishes the Engine 3 contract constants', () {
      expect(MathFormalismValidator.temperature, 0.10);
      expect(MathFormalismValidator.maxTokens, 8192);
      expect(MathFormalismValidator.timeout, const Duration(seconds: 240));
      expect(MathFormalismValidator.pillars, hasLength(10));
    });

    test('validates a clean formal section end to end', () {
      final report = validator.validate(
        '## Theorem 1 [Supports H1]\n\nUnder A1–A3 the design is identified.\n\n'
        '## Lemma 1 [Supports H2]\n\nThe error bound decays geometrically.',
        ir: _ir(),
        isEnglish: true,
        mathToCodeSpecJson: _validSpecJson,
      );
      expect(report.passed, isTrue, reason: report.feedback);
      expect(report.spec, isNotNull);
    });

    test('reports the canonicalised text and its repairs', () {
      final report = validator.validate(
        '## Theorem 1 [Supports H1]\n\nLet \\alpha be fixed.\n\n'
        '## Lemma 1 [Supports H2]\n\nDone.',
        ir: _ir(),
        isEnglish: true,
        mathToCodeSpecJson: _validSpecJson,
      );
      expect(report.canonicalText, contains('α'));
      expect(report.canonicalText, isNot(contains(r'\alpha')));
    });

    test('pass 3A/3B/3C suffixes carry the ten pillars', () {
      final ir = _ir();
      final section3 = validator.promptSuffix(
        chapterIndex: 2,
        ir: ir,
        isEnglish: true,
      );
      expect(section3, contains('10-PILLAR'));
      expect(section3, contains('Theorem 1'));
      expect(section3, contains('Lemma 1'));
      expect(section3, contains('[Supports H#]'));
      expect(section3, contains('jitter εI'));
      expect(section3, contains('Fisher'));

      final section4 = validator.promptSuffix(
        chapterIndex: 3,
        ir: ir,
        isEnglish: true,
      );
      expect(section4, contains('NUTS/HMC'));
      expect(section4, contains('ADVI'));
      expect(section4, contains('Laplace'));
      expect(section4, contains('MathToCodeSpec.json'));
      expect(section4, contains('log-sum-exp'));
      expect(section4, contains('SEED = 42'));
      expect(section4, contains('∇_θ L'));

      final arabic = validator.promptSuffix(
        chapterIndex: 2,
        ir: ir,
        isEnglish: false,
      );
      expect(arabic, contains('التمريرة 3B'));
      expect(arabic, contains('MathToCodeSpec'));
    });

    test('proof guard keeps a valid draft over a garbled revision', () {
      const original =
          '## Theorem 1 [Supports H1]\n\n'
          'A complete proof with assumptions A1–A3 follows here.';
      expect(
        validator.acceptsCriticRevision(
          original: original,
          candidate:
              '## Theorem 1 [Supports H1]\n\n'
              'A rewritten proof with the missing rank condition added.',
        ),
        isTrue,
      );
      expect(
        validator.acceptsCriticRevision(
          original: original,
          candidate: '{"verdict":"revise","issues":["missing rank"]}',
        ),
        isFalse,
      );
      expect(
        validator.acceptsCriticRevision(original: original, candidate: 'ok'),
        isFalse,
      );
      expect(
        validator.acceptsCriticRevision(
          original: original,
          candidate:
              'This reply only repeats the same prose about the model '
              'and its parameters without any formal derivation, so the earlier '
              'section must be kept unchanged.',
        ),
        isFalse,
      );
    });
  });
}
