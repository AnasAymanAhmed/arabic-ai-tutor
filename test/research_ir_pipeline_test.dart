import 'dart:convert';

import 'package:arabic_ai_tutor/services/research_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
);

String _chapterReply(int section) =>
    '## Section $section Title\n\n'
    'Analysis for section $section with y_t = θ_t + ε_t [1].';

const _plan = '''
# Research Plan: Bayesian Time Series

## Core Research Questions
- **RQ1:** How do hierarchical priors stabilise seasonal components?

## Notation & Deliverables Contract
- y_t: observed value

## 7-Section Conference Paper Outline
1. Problem Formulation
2. Model Specification
3. Posterior Inference
4. Methodological Comparison
5. Empirical Validation
6. Reproducible Pipeline
7. Critical Limitations
''';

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

String _agentIrJson() => jsonEncode({
  'symbols': [
    {
      'symbol': 'y_t',
      'name': 'observed series',
      'math_type': 'vector',
      'shape': '(T,)',
      'unit_or_domain': 'ℝ^T',
    },
    {
      'symbol': 'F',
      'name': 'state transition matrix',
      'math_type': 'matrix',
      'shape': '(p, p)',
      'unit_or_domain': 'dimensionless',
    },
    {
      'symbol': 'θ_t',
      'name': 'latent state',
      'math_type': 'vector',
      'shape': '(p,)',
      'unit_or_domain': 'ℝ^p',
    },
  ],
  'hypotheses': [
    {'id': 'H0', 'statement': 'no improvement over the strongest baseline'},
    {
      'id': 'H1',
      'statement': 'the hierarchical model lowers CRPS',
      'target_metric': 'CRPS',
      'expected_effect': '-5%',
      'falsification_criterion': '95% interval covers zero',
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
});

void main() {
  test('Academic HIGH compiles ResearchIR before Engine 3 and governs every prompt', () async {
    final requestedPrompts = <String>[];
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final userContent = (body['messages'] as List)
          .whereType<Map>()
          .map((message) => message['content']?.toString() ?? '')
          .join('\n');
      requestedPrompts.add(userContent);
      final chapter = RegExp(r'الفصل (\d+) من 7').firstMatch(userContent);
      if (chapter != null) {
        final section = int.parse(chapter.group(1)!);
        return _json({
          'choices': [
            {
              'message': {'content': _chapterReply(section)},
            },
          ],
        });
      }
      if (userContent.contains('"concept_dag"')) {
        return _json({
          'choices': [
            {
              'message': {'content': _agentIrJson()},
            },
          ],
        });
      }
      return _json({
        'choices': [
          {
            'message': {'content': '- y_t: observation\n- θ_t: latent state'},
          },
        ],
      });
    });

    final service = ResearchService(client: client);
    addTearDown(service.close);

    final result = await service.executePlan(
      prompt: 'Bayesian Time Series Analysis',
      plan: _plan,
      path: ResearchPath.academic,
      depth: ResearchDepth.high,
      keys: const ResearchKeys(groq: ['gsk-key-1', 'gsk-key-2']),
      sources: const [],
    );

    // Pass 2A ran and the model artefact passed the deterministic validator.
    final log = result.log.join('\n');
    expect(log, contains('compiling ResearchIR.json'));
    expect(log, contains('ResearchIR locked'));
    expect(log, contains('ResearchIR v1'));
    expect(log, contains('MathToCodeSpec.json validated'));

    String promptFor(int section) => requestedPrompts.firstWhere(
      (prompt) => prompt.contains('الفصل $section من 7'),
    );

    // Pass 2B — Section 1 owns the single canonical notation table.
    final sectionOne = promptFor(1);
    expect(sectionOne, contains('PASS 2B — SECTION 1'));
    expect(
      sectionOne,
      contains('Canonical Notation and Dimensionality Contract'),
    );
    expect(sectionOne, contains('SINGLE NOTATION TABLE RULE'));
    expect(sectionOne, contains('H1'));

    // Pass 2B — Section 2 is graph-shaped and must not reprint the table.
    final sectionTwo = promptFor(2);
    expect(sectionTwo, contains('PASS 2B — SECTION 2'));
    expect(sectionTwo, contains('do NOT reprint'));
    expect(sectionTwo, contains('SARIMA'));

    // Engine 3 — Sections 3–6 are governed by the compiled artefact.
    final sectionThree = promptFor(3);
    expect(sectionThree, contains('RESEARCH IR CONTRACT'));
    expect(sectionThree, contains('10-PILLAR'));
    expect(sectionThree, contains('Theorem 1'));
    expect(sectionThree, contains('[Supports H#]'));

    final sectionFour = promptFor(4);
    expect(sectionFour, contains('NUTS/HMC'));
    expect(sectionFour, contains('MathToCodeSpec.json'));
    expect(sectionFour, contains('SEED = 42'));

    // Sections keep their order and content.
    for (var section = 1; section <= 7; section++) {
      expect(result.text, contains('Analysis for section $section'));
    }
  });

  test(
    'ResearchIR falls back deterministically when the agent answers prose',
    () async {
      final requestedPrompts = <String>[];
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final userContent = (body['messages'] as List)
            .whereType<Map>()
            .map((message) => message['content']?.toString() ?? '')
            .join('\n');
        requestedPrompts.add(userContent);
        final chapter = RegExp(r'الفصل (\d+) من 7').firstMatch(userContent);
        if (chapter != null) {
          return _json({
            'choices': [
              {
                'message': {
                  'content': _chapterReply(int.parse(chapter.group(1)!)),
                },
              },
            ],
          });
        }
        return _json({
          'choices': [
            {
              'message': {'content': 'The model is additive and identifiable.'},
            },
          ],
        });
      });

      final service = ResearchService(client: client);
      addTearDown(service.close);

      final result = await service.executePlan(
        prompt: 'Bayesian Time Series Analysis',
        plan: _plan,
        path: ResearchPath.academic,
        depth: ResearchDepth.high,
        keys: const ResearchKeys(groq: ['gsk-key-1', 'gsk-key-2']),
        sources: const [],
      );

      final log = result.log.join('\n');
      expect(log, contains('ResearchIR validator rejected the agent answer'));
      expect(log, contains('ResearchIR locked'));
      // The deterministic artefact still carries the locked baseline models.
      final sectionThree = requestedPrompts.firstWhere(
        (prompt) => prompt.contains('الفصل 3 من 7'),
      );
      expect(sectionThree, contains('SARIMA'));
      expect(sectionThree, contains('H0'));
      // A retry was issued with the validator feedback.
      expect(
        requestedPrompts.any(
          (prompt) => prompt.contains('FAILED THE DETERMINISTIC VALIDATOR'),
        ),
        isTrue,
      );
    },
  );
}
