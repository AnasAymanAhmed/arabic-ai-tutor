import 'dart:convert';

import 'package:arabic_ai_tutor/models/research_evidence_drawer.dart';
import 'package:arabic_ai_tutor/services/research_evidence_engine.dart';
import 'package:arabic_ai_tutor/services/research_ir_compiler.dart';
import 'package:flutter_test/flutter_test.dart';

ResearchEvidenceCard _card(int number) => ResearchEvidenceCard(
  number: number,
  type: 'academic',
  title: 'Bayesian seasonal state-space model $number',
  abstractText: 'Hierarchical priors stabilise seasonal components.',
);

const _chapters = [
  ResearchChapter(title: 'Problem Formulation'),
  ResearchChapter(title: 'Model Specification'),
  ResearchChapter(title: 'Posterior Inference'),
  ResearchChapter(title: 'Methodological Comparison'),
  ResearchChapter(title: 'Empirical Validation'),
  ResearchChapter(title: 'Reproducible Pipeline'),
  ResearchChapter(title: 'Critical Limitations'),
];

Map<String, dynamic> _baseline(String name) => {
  'name': name,
  'family': 'classical',
  'axes': {
    'uncertainty': 'partial',
    'missing_data': 'listwise',
    'scalability': 'O(T)',
    'robustness': 'low',
    'interpretability': 'high',
  },
  'citations': [1],
};

Map<String, dynamic> _validIrMap() => {
  'symbols': [
    {
      'symbol': 'y_t',
      'name': 'observed series',
      'math_type': 'vector',
      'shape': '(T,)',
      'unit_or_domain': 'ℝ^T',
    },
    {
      'symbol': 'θ_t',
      'name': 'latent state',
      'math_type': 'vector',
      'shape': '(p,)',
      'unit_or_domain': 'ℝ^p',
    },
    {
      'symbol': 'F',
      'name': 'state transition matrix',
      'math_type': 'matrix',
      'shape': '(p, p)',
      'unit_or_domain': 'dimensionless',
    },
  ],
  'hypotheses': [
    {'id': 'H0', 'statement': 'no improvement over the strongest baseline'},
    {
      'id': 'H1',
      'statement': 'the hierarchical model lowers CRPS',
      'target_metric': 'CRPS',
      'expected_effect': '-5%',
      'falsification_criterion': '95% interval of the CRPS difference covers 0',
    },
    {
      'id': 'H2',
      'statement': 'the hierarchical model raises ELPD-LOO',
      'target_metric': 'ELPD-LOO',
      'expected_effect': '+2',
      'falsification_criterion': 'negative ELPD-LOO difference',
    },
  ],
  'concept_dag': [
    {'id': 'c1', 'concept': 'stationarity', 'depends_on': <String>[]},
    {
      'id': 'c2',
      'concept': 'identifiability',
      'depends_on': ['c1'],
    },
  ],
  'baselines': [_baseline('SARIMA'), _baseline('ETS'), _baseline('BSTS')],
};

ResearchIrCompilation _compile(
  Map<String, dynamic> payload, {
  List<String> lessons = const [],
}) => const ResearchIrCompiler().compile(
  jsonEncode(payload),
  topic: 'Bayesian seasonal forecasting',
  chapters: _chapters,
  cards: [_card(1), _card(2)],
  lessons: lessons,
  isEnglish: true,
);

void main() {
  group('ResearchIR schema compilation', () {
    test('compiles a complete artefact into a usable contract', () {
      final compilation = _compile(_validIrMap());
      expect(compilation.passed, isTrue, reason: compilation.issues.join('; '));
      expect(compilation.generatedByModel, isTrue);
      final ir = compilation.ir;
      expect(ir.isUsable, isTrue);
      expect(ir.symbols, hasLength(3));
      expect(ir.nullHypothesis, isNotNull);
      expect(ir.alternatives, hasLength(2));
      expect(ir.hypothesisIds, {'H0', 'H1', 'H2'});
      expect(ir.baselineNames, ['SARIMA', 'ETS', 'BSTS']);
      expect(ir.conceptOrder, ['c1', 'c2']);
      expect(ir.symbolFor('F')?.mathType, ResearchSymbol.matrix);
    });

    test('auto-repairs a symbol collision and keeps one meaning', () {
      final payload = _validIrMap();
      (payload['symbols'] as List).add({
        'symbol': 'σ',
        'name': 'observation noise scale',
        'math_type': 'scalar',
        'shape': '',
        'unit_or_domain': 'positive real',
      });
      (payload['symbols'] as List).add({
        'symbol': 'σ',
        'name': 'seasonal innovation variance',
        'math_type': 'scalar',
        'shape': '',
        'unit_or_domain': 'variance',
      });
      final compilation = _compile(payload);
      final sigma = compilation.ir.symbols.where((s) => s.symbol == 'σ');
      expect(sigma, hasLength(1));
      expect(sigma.first.name, 'observation noise scale');
      expect(
        compilation.repairs.join(' '),
        contains('symbol collision repaired'),
      );
    });

    test('enforces an explicit shape for every matrix/vector symbol', () {
      final payload = _validIrMap();
      (payload['symbols'] as List).add({
        'symbol': 'Q',
        'name': 'process noise covariance',
        'math_type': 'matrix',
        'unit_or_domain': 'variance',
      });
      final compilation = _compile(payload);
      final q = compilation.ir.symbolFor('Q');
      expect(q, isNotNull);
      expect(q!.canonicalShape, '(T, T)');
      expect(q.dimensions, ['T', 'T']);
      expect(compilation.repairs.join(' '), contains('had no explicit shape'));
    });

    test('rejects an unknown math_type and locks a scalar', () {
      final payload = _validIrMap();
      (payload['symbols'] as List).add({
        'symbol': 'ω',
        'name': 'rotation quaternion',
        'math_type': 'quaternion',
        'shape': '(4,)',
        'unit_or_domain': 'dimensionless',
      });
      final compilation = _compile(payload);
      expect(compilation.ir.symbolFor('ω')?.mathType, ResearchSymbol.scalar);
      expect(
        compilation.repairs.join(' '),
        contains('unknown math_type "quaternion"'),
      );
    });

    test('drops a symbol entry that has no name', () {
      final payload = _validIrMap();
      (payload['symbols'] as List).add({
        'symbol': 'z_t',
        'math_type': 'scalar',
      });
      final compilation = _compile(payload);
      expect(compilation.ir.symbolFor('z_t'), isNull);
      expect(compilation.issues.join(' '), contains('has no name'));
    });

    test('detects and deterministically breaks a concept DAG cycle', () {
      final payload = _validIrMap();
      payload['concept_dag'] = [
        {
          'id': 'c1',
          'concept': 'stationarity',
          'depends_on': ['c2'],
        },
        {
          'id': 'c2',
          'concept': 'identifiability',
          'depends_on': ['c1'],
        },
        {
          'id': 'c3',
          'concept': 'forecasting',
          'depends_on': ['c2'],
        },
      ];
      final compilation = _compile(payload);
      final order = compilation.ir.conceptOrder;
      expect(order, hasLength(3));
      expect(order.toSet(), {'c1', 'c2', 'c3'});
      expect(
        compilation.repairs.join(' '),
        contains('concept DAG cycle broken at c1'),
      );
      // Every dependency now points at an already ordered concept.
      final seen = <String>{};
      for (final concept in compilation.ir.concepts) {
        for (final dependency in concept.dependsOn) {
          expect(seen, contains(dependency));
        }
        seen.add(concept.id);
      }
    });

    test('drops a dependency that points at an unknown concept', () {
      final payload = _validIrMap();
      (payload['concept_dag'] as List).add({
        'id': 'c3',
        'concept': 'forecasting',
        'depends_on': ['c9'],
      });
      final compilation = _compile(payload);
      expect(
        compilation.repairs.join(' '),
        contains('dropped unknown/self dependencies c9'),
      );
      expect(compilation.ir.conceptOrder, ['c1', 'c2', 'c3']);
    });

    test('flags an incomplete alternative and rebuilds a quantitative one', () {
      final payload = _validIrMap();
      payload['hypotheses'] = [
        {'id': 'H0', 'statement': 'no improvement'},
        {
          'id': 'H1',
          'statement': 'the model is better',
          'target_metric': 'CRPS',
        },
      ];
      final compilation = _compile(payload);
      expect(compilation.passed, isFalse);
      expect(compilation.issues.join(' '), contains('is not quantitative'));
      expect(
        compilation.repairs.join(' '),
        contains('rebuilt deterministically'),
      );
      expect(compilation.ir.alternatives.length, greaterThanOrEqualTo(2));
      expect(
        compilation.ir.alternatives.every(
          (h) =>
              h.targetMetric.isNotEmpty &&
              h.expectedEffect.isNotEmpty &&
              h.falsificationCriterion.isNotEmpty,
        ),
        isTrue,
      );
    });

    test('flags a missing null hypothesis and rebuilds H0', () {
      final payload = _validIrMap();
      payload['hypotheses'] = [
        for (final hypothesis in payload['hypotheses'] as List)
          if ((hypothesis as Map)['id'] != 'H0') hypothesis,
      ];
      final compilation = _compile(payload);
      expect(compilation.issues.join(' '), contains('null hypothesis H0'));
      expect(compilation.ir.nullHypothesis, isNotNull);
    });

    test('locks 3–4 baselines and trims the surplus', () {
      final payload = _validIrMap();
      payload['baselines'] = [
        for (final name in ['SARIMA', 'ETS', 'BSTS', 'LSTM', 'GP'])
          _baseline(name),
      ];
      final compilation = _compile(payload);
      expect(compilation.ir.baselines, hasLength(4));
      expect(
        compilation.repairs.join(' '),
        contains('baseline matrix trimmed to 4 methods'),
      );
    });

    test('rebuilds baselines when fewer than three are supplied', () {
      final payload = _validIrMap();
      payload['baselines'] = [_baseline('SARIMA')];
      final compilation = _compile(payload);
      expect(compilation.passed, isFalse);
      expect(
        compilation.issues.join(' '),
        contains('baseline trade-off matrix needs 3–4'),
      );
      expect(compilation.ir.baselines.length, greaterThanOrEqualTo(3));
    });

    test(
      'rejects an unparseable artefact and falls back deterministically',
      () {
        final compilation = const ResearchIrCompiler().compile(
          'the model is additive and identifiable',
          topic: 'Bayesian seasonal forecasting',
          chapters: _chapters,
          cards: [_card(1)],
        );
        expect(compilation.passed, isFalse);
        expect(compilation.generatedByModel, isFalse);
        expect(compilation.ir.isUsable, isTrue);
      },
    );

    test('round-trips the artefact through JSON', () {
      final ir = _compile(_validIrMap()).ir;
      final restored = ResearchIr.fromJson(
        jsonDecode(jsonEncode(ir.toJson())) as Map<String, dynamic>,
      );
      expect(restored.symbols.length, ir.symbols.length);
      expect(restored.hypothesisIds, ir.hypothesisIds);
      expect(restored.baselineNames, ir.baselineNames);
      expect(restored.conceptOrder, ir.conceptOrder);
      expect(restored.version, ResearchIr.currentVersion);
    });

    test('keeps the prompt contract under 700 words', () {
      final payload = _validIrMap();
      payload['symbols'] = [
        for (var index = 0; index < 24; index++)
          {
            'symbol': 's_$index',
            'name':
                'a deliberately verbose symbol definition number $index that '
                'consumes the prompt budget',
            'math_type': 'vector',
            'shape': '(T, D)',
            'unit_or_domain': 'ℝ^{T×D}',
          },
      ];
      final compilation = _compile(
        payload,
        lessons: [
          'Never fabricate a numerical result without a verified citation.',
          'Define every symbol at first use.',
        ],
      );
      final block = compilation.ir.toPromptBlock(isEnglish: true);
      final words = block
          .split(RegExp(r'\s+'))
          .where((word) => word.isNotEmpty)
          .length;
      expect(words, lessThan(ResearchIrCompiler.maxSummaryWords));
      expect(block, contains('RESEARCH IR CONTRACT'));
      expect(block, contains('Falsifiable hypothesis matrix'));
    });

    test('injects episodic lessons as strict constraints', () {
      final compilation = _compile(
        _validIrMap(),
        lessons: const ['Never fabricate a CRPS value.'],
      );
      expect(compilation.ir.lessons, contains('Never fabricate a CRPS value.'));
      expect(
        compilation.ir.toPromptBlock(isEnglish: true),
        contains('Never fabricate a CRPS value.'),
      );
    });

    test('renders the canonical notation table once and strips duplicates', () {
      const compiler = ResearchIrCompiler();
      final ir = compiler.deterministic(
        topic: 'Bayesian seasonal forecasting',
        chapters: _chapters,
        cards: [_card(1)],
      );
      final table = ir.notationTable(isEnglish: true);
      expect(table, contains('Canonical Notation and Dimensionality Contract'));
      expect(table, contains('| Symbol | Math type | Shape |'));
      final stripped = compiler.stripDuplicateNotationTables({
        0: '## 1. Foundations\n\n$table\n',
        1: '## 2. Literature\n\n$table\n',
      });
      expect(stripped.removed, 1);
      expect(stripped.chapters[0], contains('Canonical Notation'));
      expect(stripped.chapters[1], isNot(contains('Canonical Notation')));
    });
  });

  group('ResearchIR split-pass execution', () {
    test('pass 2A carries the schema, dossier and lessons', () {
      const compiler = ResearchIrCompiler();
      final request = compiler.passARequest(
        topic: 'Bayesian seasonal forecasting',
        chapters: _chapters,
        cards: [_card(1), _card(2)],
        dossierDigest: 'Ranked harvested paragraph [H1].',
        lessons: const ['Never fabricate a CRPS value.'],
        isEnglish: true,
      );
      expect(request.system, contains('ResearchIR.json'));
      expect(request.user, contains('"symbols"'));
      expect(request.user, contains('"hypotheses"'));
      expect(request.user, contains('"concept_dag"'));
      expect(request.user, contains('"baselines"'));
      expect(request.user, contains('Ranked harvested paragraph [H1].'));
      expect(request.user, contains('Never fabricate a CRPS value.'));
      expect(request.user, contains('STRICT CONSTRAINTS FROM EPISODIC MEMORY'));
      expect(ResearchIrCompiler.passATemperature, 0.10);
      expect(ResearchIrCompiler.passBTemperature, 0.30);
      expect(ResearchIrCompiler.maxTokens, 8192);
    });

    test('pass 2B renders the table in Section 1 only', () {
      const compiler = ResearchIrCompiler();
      final ir = compiler.deterministic(
        topic: 'Bayesian seasonal forecasting',
        chapters: _chapters,
        cards: [_card(1)],
      );
      final sectionOne = compiler.splitPassSuffix(
        chapterIndex: 0,
        ir: ir,
        isEnglish: true,
      );
      final sectionTwo = compiler.splitPassSuffix(
        chapterIndex: 1,
        ir: ir,
        isEnglish: true,
      );
      expect(sectionOne, contains('PASS 2B — SECTION 1'));
      expect(
        sectionOne,
        contains('Canonical Notation and Dimensionality Contract'),
      );
      expect(sectionOne, contains('SINGLE NOTATION TABLE RULE'));
      expect(sectionTwo, contains('PASS 2B — SECTION 2'));
      expect(sectionTwo, contains('Synthesized Gap'));
      expect(sectionTwo, contains('supports'));
      expect(sectionTwo, contains('challenges'));
      expect(sectionTwo, contains('LOCKED BASELINE MODELS'));
      expect(
        sectionTwo,
        isNot(contains('Canonical Notation and Dimensionality Contract')),
      );
      expect(sectionTwo, contains('do NOT reprint'));
      expect(
        compiler.splitPassSuffix(chapterIndex: 3, ir: ir, isEnglish: true),
        contains('RESEARCH IR CONTRACT'),
      );
    });

    test('build retries once with repair feedback then accepts', () async {
      const compiler = ResearchIrCompiler();
      final users = <String>[];
      var calls = 0;
      final compilation = await compiler.build(
        topic: 'Bayesian seasonal forecasting',
        chapters: _chapters,
        cards: [_card(1)],
        isEnglish: true,
        complete: (system, user) async {
          calls++;
          users.add(user);
          if (calls == 1) return 'not json at all';
          return jsonEncode(_validIrMap());
        },
      );
      expect(calls, 2);
      expect(compilation.passed, isTrue);
      expect(compilation.generatedByModel, isTrue);
      expect(users.last, contains('FAILED THE DETERMINISTIC VALIDATOR'));
    });

    test(
      'build falls back to the deterministic artefact when offline',
      () async {
        const compiler = ResearchIrCompiler();
        final compilation = await compiler.build(
          topic: 'Bayesian seasonal forecasting',
          chapters: _chapters,
          cards: [_card(1)],
          isEnglish: true,
          complete: (system, user) async => throw StateError('offline'),
        );
        expect(compilation.generatedByModel, isFalse);
        expect(compilation.ir.isUsable, isTrue);
        expect(compilation.issues, isNotEmpty);
        expect(compilation.ir.hypothesisIds, {'H0', 'H1', 'H2'});
        expect(compilation.ir.baselines.length, inInclusiveRange(3, 4));
      },
    );

    test('deterministic artefact satisfies every schema requirement', () {
      const compiler = ResearchIrCompiler();
      final ir = compiler.deterministic(
        topic: 'Bayesian seasonal forecasting',
        chapters: _chapters,
        cards: [_card(1), _card(2)],
        lessons: const ['Pin SEED = 42.'],
        modelForm: 'state-space',
      );
      expect(ir.isUsable, isTrue);
      expect(ir.modelForm, 'state-space');
      expect(ir.lessons, contains('Pin SEED = 42.'));
      expect(
        ir.symbols.every((s) => !s.requiresShape || s.dimensions.isNotEmpty),
        isTrue,
      );
      expect(ir.alternatives.every((h) => h.isQuantitative), isTrue);
      expect(ir.concepts.length, _chapters.length);
      expect(ir.baselines.length, inInclusiveRange(3, 4));
      expect(ir.summaryJson, contains('"concept_dag"'));
    });
  });
}
