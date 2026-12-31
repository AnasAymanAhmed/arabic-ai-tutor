import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:arabic_ai_tutor/models/research_mission.dart';
import 'package:arabic_ai_tutor/services/research_service.dart';
import 'package:arabic_ai_tutor/widgets/research_pipeline_stage_bar.dart';
import 'package:arabic_ai_tutor/widgets/research_progress_tracker.dart';

void main() {
  group('Three-engine pipeline definition', () {
    test('maps the five stations onto the three engines in order', () {
      expect(ResearchEngine.forStation(ResearchStation.discovery), 0);
      expect(ResearchEngine.forStation(ResearchStation.contract), 0);
      expect(ResearchEngine.forStation(ResearchStation.writing), 1);
      expect(ResearchEngine.forStation(ResearchStation.audit), 2);
      expect(ResearchEngine.forStation(ResearchStation.delivery), 2);
    });

    test('exposes the connected stage line verbatim', () {
      expect(
        ResearchEngine.flowLabel,
        'البحث والتوثيق ➔ الصياغة والتحليل ➔ التدقيق والإخراج',
      );
      expect(ResearchEngine.count, 3);
      expect(ResearchEngine.label(ResearchEngine.literature), 'البحث والتوثيق');
      expect(
        ResearchEngine.label(ResearchEngine.synthesis),
        'الصياغة والتحليل',
      );
      expect(
        ResearchEngine.label(ResearchEngine.verification),
        'التدقيق والإخراج',
      );
    });

    test('only the synthesis engine owns the eleven chapters', () {
      expect(ResearchEngine.ownsChapters(ResearchEngine.literature), isFalse);
      expect(ResearchEngine.ownsChapters(ResearchEngine.synthesis), isTrue);
      expect(ResearchEngine.ownsChapters(ResearchEngine.verification), isFalse);
    });

    test('milestone lines map to their engine station', () {
      expect(researchStationForStatus('🔎 المحرك الأول — البحث والتوثيق'), 0);
      expect(
        researchStationForStatus('✍️ المحرك الثاني — الصياغة والتحليل'),
        2,
      );
      expect(
        researchStationForStatus('🔍 المحرك الثالث — التدقيق والإخراج'),
        3,
      );
    });
  });

  group('Automatic academic pipeline decision', () {
    test('academic always runs at the deepest level', () {
      for (final requested in ResearchDepth.values) {
        expect(
          ResearchService.effectiveDepth(ResearchPath.academic, requested),
          ResearchDepth.high,
        );
      }
    });

    test('only non-academic paths keep the approval gate', () {
      expect(
        ResearchService.requiresPlanApproval(
          ResearchPath.academic,
          ResearchDepth.low,
        ),
        isFalse,
      );
      expect(
        ResearchService.requiresPlanApproval(
          ResearchPath.academic,
          ResearchDepth.high,
        ),
        isFalse,
      );
      expect(
        ResearchService.requiresPlanApproval(
          ResearchPath.school,
          ResearchDepth.medium,
        ),
        isTrue,
      );
      expect(
        ResearchService.requiresPlanApproval(
          ResearchPath.school,
          ResearchDepth.low,
        ),
        isFalse,
      );
    });

    test('the school path keeps the requested level untouched', () {
      expect(
        ResearchService.effectiveDepth(
          ResearchPath.school,
          ResearchDepth.medium,
        ),
        ResearchDepth.medium,
      );
    });
  });

  group('Stage bar', () {
    Future<void> pumpBar(WidgetTester tester, int activeEngine) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: Builder(
              builder: (context) => ResearchPipelineStageBar(
                activeEngine: activeEngine,
                isRunning: activeEngine >= 0,
                colorScheme: Theme.of(context).colorScheme,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('lights every stage automatically without any button', (
      tester,
    ) async {
      await pumpBar(tester, 0);
      expect(find.text('البحث والتوثيق'), findsOneWidget);
      expect(find.text('الصياغة والتحليل'), findsOneWidget);
      expect(find.text('التدقيق والإخراج'), findsOneWidget);
      // No interactive control lives in the bar.
      expect(find.byType(InkWell), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);

      await pumpBar(tester, 1);
      expect(find.byIcon(Icons.bolt_rounded), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

      await pumpBar(tester, 2);
      expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(2));
      expect(find.byIcon(Icons.bolt_rounded), findsOneWidget);
    });
  });

  group('Unified mission card engines', () {
    Future<void> pumpCard(
      WidgetTester tester, {
      required bool isRunning,
      required List<Map<String, dynamic>> trace,
      List<Map> chapters = const [],
      String phase = '',
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true),
          home: Scaffold(
            body: Builder(
              builder: (context) => ResearchProgressTracker(
                isRunning: isRunning,
                status: isRunning ? 'جاري صياغة المحور 2...' : '',
                log: const [],
                chapters: chapters,
                startedAtMs: DateTime.now().millisecondsSinceEpoch,
                colorScheme: Theme.of(context).colorScheme,
                isAcademicHigh: true,
                phase: phase,
                trace: trace,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('groups the run under the three engines', (tester) async {
      await pumpCard(
        tester,
        isRunning: true,
        trace: [
          {'t': 1000, 's': 0, 'c': 0, 'x': 'OpenAlex queries'},
          {'t': 9000, 's': 1, 'c': 0, 'x': 'Locked model contract'},
          {'t': 20000, 's': 2, 'c': 2, 'x': 'Drafting Section 2'},
        ],
        chapters: [
          {'index': 0, 'title': 'Introduction', 'status': 'done', 'words': 640},
          {'index': 1, 'title': 'Model Specification', 'status': 'writing'},
        ],
      );

      expect(find.text('المحرك الأول — البحث والتوثيق'), findsOneWidget);
      expect(find.text('المحرك الثاني — الصياغة والتحليل'), findsOneWidget);
      expect(find.text('المحرك الثالث — التدقيق والإخراج'), findsOneWidget);
      // The engine that is writing right now is expanded by itself.
      expect(find.text('Drafting Section 2'), findsOneWidget);
      expect(find.text('Model Specification'), findsOneWidget);
    });

    testWidgets('keeps the eleven chapters under the synthesis engine', (
      tester,
    ) async {
      await pumpCard(
        tester,
        isRunning: false,
        phase: 'completed',
        trace: [
          {'t': 1500, 's': 0, 'c': 0, 'x': 'Queries'},
          {'t': 45000, 's': 3, 'c': 0, 'x': 'Citation audit'},
          {'t': 60000, 's': 4, 'c': 0, 'x': 'PDF ready'},
        ],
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

      // The finished card starts collapsed; open it and then the engine.
      await tester.tap(
        find.text('اكتملت المحركات الثلاثة وتوليد وثيقة الـ PDF'),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('المحرك الثاني — الصياغة والتحليل'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Section 1'), findsOneWidget);
      expect(find.text('Section 11'), findsOneWidget);
    });
  });
}
