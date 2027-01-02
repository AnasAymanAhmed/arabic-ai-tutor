import 'dart:convert';

import 'package:arabic_ai_tutor/services/pdf_exporter.dart';
import 'package:arabic_ai_tutor/services/research_service.dart';
import 'package:arabic_ai_tutor/widgets/message_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _plan = '''
# Research Plan: Bayesian Time Series

## Core Research Questions
- **RQ1:** How do priors affect seasonal forecasts?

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

const _keys = ResearchKeys(groq: ['gsk-key-1', 'gsk-key-2']);

int? _chapterOf(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! Map) return null;
  final messages = decoded['messages'];
  final content = messages is List
      ? messages
            .whereType<Map>()
            .map((message) => message['content']?.toString() ?? '')
            .join('\n')
      : '';
  final match = RegExp(r'الفصل (\d+) من 7').firstMatch(content);
  return match == null ? null : int.parse(match.group(1)!);
}

const _vocabulary = [
  'hierarchical',
  'seasonal',
  'harmonic',
  'posterior',
  'likelihood',
  'identifiability',
  'stationary',
  'ergodic',
  'calibration',
  'regularization',
  'spectral',
  'decomposition',
  'robustness',
  'sensitivity',
  'convergence',
  'diagnostics',
  'predictive',
  'interval',
  'latent',
  'diffuse',
  'informative',
  'conjugate',
  'marginal',
  'conditional',
  'stochastic',
  'volatility',
  'trend',
  'innovation',
  'residual',
  'autocorrelation',
];

/// Publication-length chapter stub: the pre-export gates require a real word
/// floor and distinct citations, so a ten-word placeholder would be healed.
String chapterStub(int chapter) {
  final buffer = StringBuffer('## Section $chapter Title\n\n');
  for (var i = 0; i < 160; i++) {
    final first = _vocabulary[(chapter * 7 + i) % _vocabulary.length];
    final second = _vocabulary[(chapter * 11 + i * 3) % _vocabulary.length];
    final third = _vocabulary[(chapter * 13 + i * 5) % _vocabulary.length];
    buffer.write(
      'The $first $second treatment of the $third component $chapter$i '
      'keeps y_t = θ_t + ε_t [1] and fixes informative priors. ',
    );
  }
  return buffer.toString();
}

http.Response _sectionResponse(int chapter) => http.Response(
  jsonEncode({
    'choices': [
      {
        'message': {'content': chapterStub(chapter)},
      },
    ],
  }),
  200,
  headers: {'content-type': 'application/json'},
);

void main() {
  test(
    'Academic HIGH auto-recovery rewrites only the timed-out chapters',
    () async {
      final attempts = <int, int>{};
      final client = MockClient((request) async {
        final chapter = _chapterOf(request.body);
        if (chapter == null) {
          // Notation contract / helper completion calls.
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': '- y_t: observation\n- θ_t: latent state',
                  },
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        final attempt = (attempts[chapter] ?? 0) + 1;
        attempts[chapter] = attempt;
        if (attempt == 1 && (chapter == 3 || chapter == 5)) {
          // Stall past the per-chapter timeout so the run must recover it.
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
        return _sectionResponse(chapter);
      });
      final service = ResearchService(
        client: client,
        chapterTimeout: const Duration(milliseconds: 60),
        recoveryChapterTimeout: const Duration(seconds: 2),
      );
      addTearDown(service.close);

      final stages = <String>[];
      final result = await service.executePlan(
        prompt: 'Bayesian Time Series Analysis',
        plan: _plan,
        path: ResearchPath.academic,
        depth: ResearchDepth.high,
        keys: _keys,
        sources: const [],
        onProgress: stages.add,
      );

      expect(
        attempts[3],
        2,
        reason: 'timed-out chapter 3 must be retried once',
      );
      expect(
        attempts[5],
        2,
        reason: 'timed-out chapter 5 must be retried once',
      );
      expect(
        attempts[1],
        1,
        reason: 'completed chapters must not be rewritten',
      );
      expect(attempts[2], 1);
      expect(attempts[4], 1);
      expect(attempts[7], 1);
      expect(
        stages.any(
          (stage) =>
              stage.contains('جولة استكمال تلقائية') ||
              stage.contains('Auto-recovery pass'),
        ),
        isTrue,
        reason: 'the automatic recovery pass must announce itself',
      );
      expect(result.recovery, isNull, reason: 'all 7 chapters finished');
      var lastIndex = -1;
      for (var chapter = 1; chapter <= 7; chapter++) {
        final index = result.text.indexOf('## Section $chapter Title');
        expect(index, greaterThan(lastIndex), reason: 'Section $chapter order');
        lastIndex = index;
      }
    },
  );

  test('resumeMissingChapters regenerates only the missing chapters', () async {
    final requested = <int>[];
    final client = MockClient((request) async {
      final chapter = _chapterOf(request.body);
      if (chapter == null) {
        return http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {
                  'content': '- y_t: observation\n- θ_t: latent state',
                },
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      requested.add(chapter);
      return _sectionResponse(chapter);
    });
    final service = ResearchService(client: client);
    addTearDown(service.close);

    final result = await service.resumeMissingChapters(
      prompt: 'Bayesian Time Series Analysis',
      plan: _plan,
      path: ResearchPath.academic,
      depth: ResearchDepth.high,
      keys: _keys,
      lockedSources: const [],
      completedChapters: const {
        1: '## Section 1 Title\n\nPRESERVED-ONE [1].',
        2: '## Section 2 Title\n\nPRESERVED-TWO [1].',
        4: '## Section 4 Title\n\nPRESERVED-FOUR [1].',
        6: '## Section 6 Title\n\nPRESERVED-SIX [1].',
        7: '## Section 7 Title\n\nPRESERVED-SEVEN [1].',
      },
      missingChapters: const [3, 5],
    );

    expect(requested.toSet(), {3, 5}, reason: 'only the missing chapters run');
    expect(requested.length, 2);
    for (final preserved in [
      'PRESERVED-ONE',
      'PRESERVED-TWO',
      'PRESERVED-FOUR',
      'PRESERVED-SIX',
      'PRESERVED-SEVEN',
    ]) {
      expect(result.text, contains(preserved));
    }
    expect(result.text, contains('## Section 3 Title'));
    expect(result.text, contains('## Section 5 Title'));
    expect(result.recovery, isNull);
  });

  test('recovery state survives JSON round-trip with 1-based chapters', () {
    const state = ResearchRecoveryState(
      missingChapters: [3, 5, 7],
      completedChapters: {
        1: '## Section 1\n\nText one.',
        2: '## Section 2\n\nText two.',
        4: '## Section 4\n\nText four.',
        6: '## Section 6\n\nText six.',
      },
      lockedPlan: '# Locked Plan\n1. First\n2. Second',
      lockedSources: [
        ResearchSource(
          title: 'Hierarchical priors',
          uri: 'https://example.org/priors',
          type: 'academic',
          kind: 'fulltext',
          year: 2025,
        ),
      ],
    );

    final encoded = jsonEncode(state.toJson());
    final decoded = jsonDecode(encoded) as Map<String, dynamic>;
    final restored = ResearchRecoveryState.fromJson(decoded);

    expect(restored.missingChapters, [3, 5, 7]);
    expect(restored.hasMissingChapters, isTrue);
    expect(restored.completedChapters.keys.toList()..sort(), [1, 2, 4, 6]);
    expect(restored.completedChapters[2], '## Section 2\n\nText two.');
    expect(restored.completedCount, 4);
    expect(restored.totalChapters, 7);
    expect(restored.lockedPlan, state.lockedPlan);
    expect(restored.lockedSources.single.uri, 'https://example.org/priors');
    expect(restored.lockedSources.single.year, 2025);
  });

  test(
    'incomplete run reports the missing chapters for a true resume',
    () async {
      final client = MockClient((request) async {
        final chapter = _chapterOf(request.body);
        if (chapter == null) {
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': '- y_t: observation\n- θ_t: latent state',
                  },
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (chapter == 3) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
        return _sectionResponse(chapter);
      });
      final service = ResearchService(
        client: client,
        chapterTimeout: const Duration(milliseconds: 60),
        recoveryChapterTimeout: const Duration(milliseconds: 60),
      );
      addTearDown(service.close);

      final result = await service.executePlan(
        prompt: 'Bayesian Time Series Analysis',
        plan: _plan,
        path: ResearchPath.academic,
        depth: ResearchDepth.high,
        keys: _keys,
        sources: const [],
      );

      final recovery = result.recovery;
      expect(recovery, isNotNull);
      expect(recovery!.missingChapters, [3]);
      expect(recovery.completedChapters.keys.toList()..sort(), [
        1,
        2,
        4,
        5,
        6,
        7,
      ]);
      expect(
        recovery.completedChapters[1],
        contains('## Section 1 Title'),
        reason: 'completed chapters must be kept verbatim for the resume',
      );
      expect(recovery.lockedPlan, _plan);
      expect(
        ResearchRecoveryState.fromJson(
          jsonDecode(jsonEncode(recovery.toJson())) as Map<String, dynamic>,
        ).missingChapters,
        [3],
      );
    },
  );

  testWidgets(
    'persisted recovery card keeps the retry button alive after a restart',
    (tester) async {
      String? action;
      final chapters = <Map<String, dynamic>>[
        for (var index = 0; index < 7; index++)
          {
            'index': index,
            'title': 'Section ${index + 1}',
            'status': index < 2 ? 'done' : 'failed',
            'words': index < 2 ? 400 : 0,
            'provider': 'groq',
            'preview': '',
          },
      ];
      // Exactly what AppStorage reloads from the persisted message JSON.
      final persisted = jsonDecode(
        jsonEncode({
          'role': 'ai',
          'modelId': 'research-mode',
          'text': 'بناء النموذج البايزي',
          'researchPath': 'academic',
          'researchDepth': 'high',
          'researchPhase': 'partial',
          'researchChapters': chapters,
          'researchRecovery': const ResearchRecoveryState(
            missingChapters: [3, 4, 5, 6, 7],
            completedChapters: {1: 'one', 2: 'two'},
            lockedPlan: '# Locked Plan',
            lockedSources: [],
          ).toJson(),
        }),
      ) as Map<String, dynamic>;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              msg: persisted,
              isLastAi: true,
              isLoading: false,
              onEdit: () {},
              onRegenerate: () {},
              onResearchAction: (value) => action = value,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('تمت كتابة 2 من 7 فصول (5 غير مكتمل)'), findsOneWidget);
      final completionButton = find.textContaining('إكمال الفصول الناقصة');
      expect(completionButton, findsOneWidget);
      expect(
        find.text('إكمال الفصول الناقصة (3، 4، 5، 6، 7)'),
        findsOneWidget,
      );

      await tester.tap(completionButton);
      await tester.pumpAndSettle();
      expect(action, 'resume-missing');
    },
  );

  test('a resumed run keeps the figures Engine 4 already captured', () async {
    final client = MockClient(
      (request) async => _sectionResponse(_chapterOf(request.body) ?? 1),
    );
    final service = ResearchService(
      client: client,
      chapterTimeout: const Duration(seconds: 2),
      recoveryChapterTimeout: const Duration(seconds: 2),
    );
    addTearDown(service.close);
    PdfExporter.registerEngineFigures(const {'fig_1.png': 'QUJD'});
    addTearDown(PdfExporter.clearEngineFigures);

    await service.resumeMissingChapters(
      prompt: 'Bayesian Time Series Analysis',
      plan: _plan,
      path: ResearchPath.academic,
      depth: ResearchDepth.high,
      keys: _keys,
      lockedSources: const [],
      completedChapters: {
        for (var chapter = 1; chapter <= 7; chapter++) chapter: chapterStub(chapter),
      },
      missingChapters: const [3],
    );

    expect(
      PdfExporter.engineFigures,
      contains('fig_1.png'),
      reason: 'the experiments station does not re-run for a single chapter',
    );
  });
}
