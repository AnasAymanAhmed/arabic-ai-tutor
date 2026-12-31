import 'dart:convert';

import 'package:arabic_ai_tutor/models/research_evidence_drawer.dart';
import 'package:arabic_ai_tutor/models/research_mission.dart';
import 'package:arabic_ai_tutor/services/academic_high_pipeline.dart';
import 'package:arabic_ai_tutor/services/research_cancellation.dart';
import 'package:arabic_ai_tutor/services/research_evidence_engine.dart';
import 'package:arabic_ai_tutor/services/research_integrity_validator.dart';
import 'package:arabic_ai_tutor/services/research_service.dart';
import 'package:arabic_ai_tutor/widgets/research_progress_tracker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

ResearchEvidenceCard _card(
  int number,
  String title, {
  String excerpt = '',
  String type = 'academic',
}) => ResearchEvidenceCard(
  number: number,
  title: title,
  type: type,
  excerpt: excerpt.isEmpty ? '$title abstract text' : excerpt,
);

List<ResearchChapter> _chapters(int count) => [
  for (var index = 0; index < count; index++)
    ResearchChapter(
      title: 'Section ${index + 1} Title',
      focus: 'focus ${index + 1}',
      cardNumbers: const [],
    ),
];

void main() {
  group('Station 1 — Domain Gatekeeper', () {
    test('keeps only the in-domain ids and renumbers the drawer', () async {
      final cards = [
        _card(1, 'Bayesian state-space models for time series'),
        _card(2, 'Clinical trial of a new anticoagulant in cardiology'),
        _card(3, 'Kalman filtering and seasonal decomposition'),
        _card(4, 'Surgical outcomes in paediatric oncology'),
      ];
      final outcome = await const DomainGatekeeperAgent().screen(
        topic: 'Bayesian time series forecasting',
        cards: cards,
        complete: (system, user) async => '{"relevant":[1,3]}',
      );
      expect(outcome.applied, isTrue);
      expect(outcome.removed, 2);
      expect(outcome.cards.map((card) => card.title), [
        'Bayesian state-space models for time series',
        'Kalman filtering and seasonal decomposition',
      ]);
      expect(outcome.cards.map((card) => card.number), [1, 2]);
    });

    test(
      'fails open when the agent answer is not a parsable id list',
      () async {
        final cards = [_card(1, 'Alpha'), _card(2, 'Beta'), _card(3, 'Gamma')];
        final outcome = await const DomainGatekeeperAgent().screen(
          topic: 'topic',
          cards: cards,
          complete: (system, user) async =>
              'I think all of these are great sources, keep everything.',
        );
        expect(outcome.applied, isFalse);
        expect(outcome.cards.length, 3);
        expect(outcome.removed, 0);
      },
    );

    test('fails open when the agent throws', () async {
      final cards = [_card(1, 'Alpha'), _card(2, 'Beta'), _card(3, 'Gamma')];
      final outcome = await const DomainGatekeeperAgent().screen(
        topic: 'topic',
        cards: cards,
        complete: (system, user) async => throw StateError('offline'),
      );
      expect(outcome.applied, isFalse);
      expect(outcome.cards.length, 3);
    });

    test('never runs on a tiny evidence set', () async {
      var calls = 0;
      final outcome = await const DomainGatekeeperAgent().screen(
        topic: 'topic',
        cards: [_card(1, 'Alpha'), _card(2, 'Beta')],
        complete: (system, user) async {
          calls++;
          return '{"relevant":[1]}';
        },
      );
      expect(calls, 0);
      expect(outcome.applied, isFalse);
      expect(outcome.cards.length, 2);
    });
  });

  group('Station 2 — Contract Architect', () {
    test('locks one two-line exclusive scope per section', () {
      final contract = ContractArchitectAgent.deterministic(
        topic: 'Bayesian time series',
        chapters: _chapters(11),
        cards: [
          for (var index = 1; index <= 12; index++) _card(index, 'S$index'),
        ],
      );
      expect(contract.scopes.length, 11);
      for (final scope in contract.scopes) {
        expect(scope.scope.split('\n').length, 2);
        expect(scope.citations, isNotEmpty);
        for (final citation in scope.citations) {
          expect(citation, inInclusiveRange(1, 12));
        }
      }
      expect(contract.symbols.containsKey('θ_t'), isTrue);
      final block = contract.toPromptBlock(chapter: 3, isEnglish: false);
      expect(block, contains('النطاق الحصري'));
      expect(block, contains('أرقام المراجع المسموحة'));
    });

    test('parses the agent JSON and clamps unknown citation ids', () async {
      final contract = await const ContractArchitectAgent().build(
        topic: 'topic',
        chapters: _chapters(3),
        cards: [
          for (var index = 1; index <= 5; index++) _card(index, 'S$index'),
        ],
        complete: (system, user) async => '''
```json
{"form":"state-space",
 "observation_equation":"y_t = θ_t + ε_t",
 "state_equation":"θ_t = F θ_{t-1} + η_t",
 "symbols":[{"symbol":"θ_t","definition":"latent state"}],
 "chapters":[
   {"chapter":1,"scope":"line one\\nline two\\nline three","citations":[1,9]},
   {"chapter":2,"scope":"own two lines","citations":[2]},
   {"chapter":3,"scope":"own two lines","citations":[3]}
 ]}
```
''',
      );
      expect(contract.generatedByModel, isTrue);
      expect(contract.modelForm, 'state-space');
      expect(contract.scopeFor(1)!.scope.split('\n').length, 2);
      // The invented [9] is dropped because only cards 1..5 exist.
      expect(contract.scopeFor(1)!.citations, [1]);
    });

    test('falls back to the deterministic contract on garbage', () async {
      final contract = await const ContractArchitectAgent().build(
        topic: 'topic',
        chapters: _chapters(2),
        cards: [_card(1, 'S1')],
        complete: (system, user) async => 'not json at all',
      );
      expect(contract.generatedByModel, isFalse);
      expect(contract.scopes.length, 2);
    });
  });

  group('Station 3 — Python skeleton', () {
    const validator = AcademicIntegrityValidator();

    test('the Arabic skeleton passes every deterministic PyMC gate', () {
      final skeleton = const PythonSkeletonBuilder().skeleton(
        contract: ContractArchitectAgent.deterministic(
          topic: 'topic',
          chapters: _chapters(11),
          cards: [_card(1, 'S1')],
        ),
        isEnglish: false,
      );
      final dataFlow = validator.auditPyMCDataFlow(skeleton);
      expect(dataFlow.passed, isTrue, reason: dataFlow.issues.join('; '));
      expect(validator.auditStateSpaceMatrix(skeleton).passed, isTrue);
      expect(validator.auditPythonQuality(skeleton), isEmpty);
      expect(skeleton, contains('SEED = 42'));
      expect(skeleton, contains('F_mat'));
      expect(skeleton, contains('Q_cov'));
      expect(skeleton, contains('R_mat'));
      expect(skeleton, contains('sigma_e'));
      expect(skeleton, contains('pytensor.scan'));
    });

    test(
      'ensureCompliant replaces a broken answer with a compliant section',
      () {
        const contract = ModelContract(
          modelForm: 'additive',
          symbols: {'θ_t': 'الحالة الكامنة'},
          scopes: [
            ChapterScope(chapter: 10, scope: 'a\nb', citations: [1]),
          ],
        );
        final compliant = const PythonSkeletonBuilder().ensureCompliant(
          chapterText:
              '## 10. Implementation\n\nWe used PyMC with a normal model.',
          contract: contract,
          sectionTwo: 'y_t = θ_t + ε_t',
          sectionThree: 'assumptions',
          isEnglish: false,
          allowedCitations: const [1],
          chapterNumber: 10,
          title: 'Reproducible Implementation Pipeline',
        );
        expect(compliant, contains('```python'));
        // The writer heading survives; only the model code is replaced.
        expect(compliant, contains('## 10. Implementation'));
        expect(compliant, contains('We used PyMC with a normal model.'));
        expect(
          'Reproducible multi-seasonal state-space pipeline'
              .allMatches(compliant)
              .length,
          1,
        );
        expect(validator.auditPyMCDataFlow(compliant).passed, isTrue);
        expect(validator.auditStateSpaceMatrix(compliant).passed, isTrue);
        final defects = ResearchService.detectPreExportDefects(
          chapterIndex: 9,
          chapterText: compliant,
          sectionTwo: 'y_t = θ_t + ε_t',
          sectionThree: 'assumptions',
          citationBound: 1,
          requireArtifact: true,
          minWords: 500,
          minCitations: 1,
          chapterCount: 11,
        );
        expect(defects, isEmpty, reason: defects.join('; '));
      },
    );

    test('a compliant writer answer is preserved verbatim', () {
      final skeleton = const PythonSkeletonBuilder().skeleton(
        contract: ModelContract.empty,
        isEnglish: false,
        chapterNumber: 10,
        title: 'Reproducible Implementation Pipeline',
      );
      final text = '$skeleton\n\nملاحظة النسبة [1].';
      final compliant = const PythonSkeletonBuilder().ensureCompliant(
        chapterText: text,
        contract: ModelContract.empty,
        sectionTwo: 'y_t = θ_t + ε_t',
        sectionThree: 'y_t = θ_t + ε_t',
        isEnglish: false,
        allowedCitations: const [1],
        chapterNumber: 10,
        title: 'Reproducible Implementation Pipeline',
      );
      // A compliant answer is kept as written: no second preamble is injected.
      expect(compliant, contains('ملاحظة النسبة [1].'));
      expect(
        '### طريقة التنفيذ القابلة للتكرار'.allMatches(compliant).length,
        1,
      );
    });
  });

  group('Station 4 — Deterministic compiler', () {
    test('clamps out-of-range citation markers into the approved list', () {
      final compiled = const DeterministicResearchCompiler().compileChapter(
        chapterText: 'Claim [1], claim [9], claim [2].',
        allowedCitations: const [1, 2, 3],
        isEnglish: false,
      );
      expect(compiled.text, contains('[1]'));
      expect(compiled.text, contains('[3]'));
      expect(compiled.text, isNot(contains('[9]')));
      expect(compiled.repairs, isNotEmpty);
    });

    test('never rewrites a year, a markdown link or a code block', () {
      final compiled = const DeterministicResearchCompiler().compileChapter(
        chapterText:
            'سنة [2024] ومرجع [1](https://example.com).\n'
            '```python\nvalue = x[9]\n```',
        allowedCitations: const [1],
        isEnglish: false,
      );
      expect(compiled.text, contains('[2024]'));
      expect(compiled.text, contains('[1](https://example.com)'));
      expect(compiled.text, contains('value = x[9]'));
    });

    test('unifies section numbering only when every heading is numbered', () {
      final compiled = const DeterministicResearchCompiler().compileDocument(
        document: '## 1. First\n\n## 2. Second\n\n## 4. Third\n\n## References\n\n[1] A',
        chapterCount: 3,
        isEnglish: false,
        allowedCitations: const [1],
      );
      expect(compiled.text, contains('## 3. Third'));
      expect(compiled.text, contains('## References'));
    });

    test('leaves prose headings untouched', () {
      const document = '## Introduction\n\n## Method\n\n## References\n';
      final compiled = const DeterministicResearchCompiler().compileDocument(
        document: document,
        chapterCount: 2,
        isEnglish: false,
      );
      expect(compiled.text, document);
    });

    test('normalises appendix labels and keeps them ordered', () {
      final compiled = const DeterministicResearchCompiler().compileDocument(
        document: '## Appendix 1 — Search\n\n## Appendix 2 — Prompts\n',
        chapterCount: 2,
        isEnglish: false,
      );
      expect(compiled.text, contains('## Appendix A — Search'));
      expect(compiled.text, contains('## Appendix B — Prompts'));
    });

    test('rewrites a stale table of contents from the real headings', () {
      final compiled = const DeterministicResearchCompiler().compileDocument(
        document:
            '## Table of Contents\n\n1. Old one\n2. Old two\n\n'
            '## 1. Fresh one\n\n## 2. Fresh two\n',
        chapterCount: 2,
        isEnglish: true,
      );
      expect(compiled.text, contains('1. Fresh one'));
      expect(compiled.text, contains('2. Fresh two'));
      expect(compiled.text, isNot(contains('Old one')));
    });
  });

  group('Station 5 — Micro-Patcher', () {
    test(
      'repairs only the affected window instead of the whole section',
      () async {
        final preview = List.generate(
          40,
          (index) => 'Line $index of prose.',
        ).join('\n');
        final chapter =
            '## 10. Implementation\n\n$preview\n\nBroken [9] marker.\n';
        var prompt = '';
        final patched = await const MicroPatcher().patch(
          chapterText: chapter,
          defects: ['cites a source outside the approved list: `[9]`'],
          isEnglish: false,
          complete: (system, user) async {
            prompt = user;
            return '```\nFixed citation [1] marker.\n```';
          },
        );
        expect(prompt, contains('[9]'));
        expect(prompt, isNot(contains('Line 0 of prose.')));
        expect(patched, isNotNull);
        expect(patched, contains('Fixed citation [1] marker.'));
        expect(patched, contains('Line 0 of prose.'));
        expect(patched, isNot(contains('[9]')));
      },
    );

    test('returns null when the defect cannot be located', () async {
      var calls = 0;
      final patched = await const MicroPatcher().patch(
        chapterText: '## Section\n\nSome prose.',
        defects: ['chapter has 4 words; the minimum is 900'],
        isEnglish: false,
        complete: (system, user) async {
          calls++;
          return 'irrelevant';
        },
      );
      expect(patched, isNull);
      expect(calls, 0);
    });
  });

  group('Research mission trace', () {
    test('parses persisted events and formats the elapsed stamp', () async {
      final events = ResearchTraceEvent.parseList([
        {'t': 14000, 's': 2, 'c': 4, 'x': 'Drafting Section 4'},
        {'t': 0, 's': 0, 'c': 0},
        'garbage',
      ]);
      expect(events.length, 1);
      expect(events.first.chapter, 4);
      expect(ResearchTraceEvent.formatStamp(events.first.atMs), '[00:14]');
    });

    test('classifies legacy progress lines into the five stations', () async {
      expect(researchStationForStatus('جاري صياغة المحور 3: x'), 2);
      expect(researchStationForStatus('🔬 التحكيم العلمي'), 3);
      expect(researchStationForStatus('توليد وتنسيق وثيقة الـ PDF'), 4);
    });
  });

  group('Unified mission card', () {
    Future<void> pumpCard(
      WidgetTester tester, {
      required bool isRunning,
      required List<Map> chapters,
      List<Map<String, dynamic>> trace = const [],
      int? startedAtMs,
      int? finishedAtMs,
      String phase = '',
      VoidCallback? onStop,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: Builder(
              builder: (context) => ResearchProgressTracker(
                isRunning: isRunning,
                status: isRunning ? 'جاري صياغة المحور 1...' : '',
                log: const [],
                chapters: chapters,
                startedAtMs: startedAtMs,
                finishedAtMs: finishedAtMs,
                colorScheme: Theme.of(context).colorScheme,
                isAcademicHigh: true,
                phase: phase,
                trace: trace,
                onStop: onStop,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('shows the stop button only while running', (tester) async {
      var stopped = false;
      await pumpCard(
        tester,
        isRunning: true,
        chapters: [
          {
            'index': 0,
            'title': 'Problem Formulation',
            'status': 'done',
            'words': 670,
          },
          {'index': 1, 'title': 'Model Specification', 'status': 'writing'},
        ],
        trace: [
          {'t': 14000, 's': 2, 'c': 2, 'x': 'Drafting Section 2'},
        ],
        onStop: () => stopped = true,
      );
      expect(find.byTooltip('إيقاف البحث بأمان'), findsOneWidget);
      await tester.tap(find.byTooltip('إيقاف البحث بأمان'));
      expect(stopped, isTrue);
      expect(find.textContaining('670 كلمة'), findsOneWidget);
    });

    testWidgets('reaches 100% and freezes the timer once finished', (
      tester,
    ) async {
      final start = DateTime.now().millisecondsSinceEpoch;
      await pumpCard(
        tester,
        isRunning: false,
        startedAtMs: start,
        finishedAtMs: start + 92000,
        phase: 'completed',
        chapters: [
          for (var index = 0; index < 11; index++)
            {
              'index': index,
              'title': 'Section ${index + 1}',
              'status': 'done',
              'words': 700,
            },
        ],
      );
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('01:32'), findsOneWidget);
      expect(find.byTooltip('إيقاف البحث بأمان'), findsNothing);
      await tester.tap(
        find.text('اكتملت محطات البحث الخمس وتوليد وثيقة الـ PDF'),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('100%'), findsWidgets);
      expect(find.text('01:32'), findsWidgets);
    });

    testWidgets('renders an accordion trace for a section', (tester) async {
      await pumpCard(
        tester,
        isRunning: true,
        chapters: [
          {'index': 0, 'title': 'Problem Formulation', 'status': 'writing'},
        ],
        trace: [
          {'t': 3000, 's': 2, 'c': 1, 'x': 'Opening queries for Section 1'},
          {'t': 9000, 's': 2, 'c': 1, 'x': 'Drafting Section 1 paragraphs'},
        ],
      );
      // The running section opens by itself so live lines are visible.
      expect(find.text('Opening queries for Section 1'), findsOneWidget);
      expect(find.text('[00:09]'), findsOneWidget);
      await tester.tap(find.text('Problem Formulation'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Opening queries for Section 1'), findsNothing);
      await tester.tap(find.text('Problem Formulation'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Opening queries for Section 1'), findsOneWidget);
    });
  });
  group('Stop request', () {
    test('keeps the finished sections and releases the stalled one', () async {
      final cancellation = ResearchCancellation();
      final completedSections = <int>[];
      final client = MockClient((request) async {
        final decoded = jsonDecode(request.body);
        final content = decoded is Map && decoded['messages'] is List
            ? (decoded['messages'] as List)
                  .whereType<Map>()
                  .map((message) => message['content']?.toString() ?? '')
                  .join('\n')
            : '';
        final match = RegExp(r'الفصل (\d+) من 7').firstMatch(content);
        if (match == null) {
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': '- y_t: observation'},
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        final section = int.parse(match.group(1)!);
        if (section == 1) {
          completedSections.add(section);
          return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content':
                        '## Section 1 Title\n\nAnalysis for Section 1 [1].',
                  },
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        // Section 2 stalls: the stop token must release it without waiting for
        // the chapter timeout.
        await Future<void>.delayed(const Duration(seconds: 3));
        return http.Response('{}', 500);
      });
      final service = ResearchService(
        client: client,
        chapterTimeout: const Duration(seconds: 30),
      );
      addTearDown(service.close);

      final stopwatch = Stopwatch()..start();
      final run = service.executePlan(
        prompt: 'Bayesian Time Series Analysis',
        plan: _stopPlan,
        path: ResearchPath.academic,
        depth: ResearchDepth.high,
        keys: const ResearchKeys(groq: ['gsk-key-1', 'gsk-key-2']),
        sources: const [],
        cancellation: cancellation,
      );
      await Future<void>.delayed(const Duration(milliseconds: 250));
      cancellation.cancel();
      final result = await run;
      stopwatch.stop();

      expect(completedSections, contains(1));
      expect(
        stopwatch.elapsed,
        lessThan(const Duration(seconds: 2)),
        reason: 'the stop must not wait for the chapter timeout',
      );
      expect(result.text, contains('Analysis for Section 1'));
      expect(result.recovery, isNotNull);
      expect(result.recovery!.missingChapters, isNot(contains(1)));
    });
  });
}

const _stopPlan = '''
# Research Plan: Bayesian Time Series

## 7-Section Conference Paper Outline
1. Problem Formulation
2. Model Specification
3. Posterior Inference
4. Methodological Comparison
5. Empirical Validation
6. Reproducible Pipeline
7. Critical Limitations
''';
