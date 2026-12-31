import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:arabic_ai_tutor/models/research_mission.dart';
import 'package:arabic_ai_tutor/services/research_service.dart';
import 'package:arabic_ai_tutor/widgets/research_progress_tracker.dart';

void main() {
  group('Five-engine pipeline definition', () {
    test('exposes the five cognitive engines verbatim, in order', () {
      expect(ResearchEngineStage.count, 5);
      expect(ResearchEngineStage.labelOf(0), 'البحث والتوثيق');
      expect(ResearchEngineStage.labelOf(1), 'التأسيس وعقد الرموز');
      expect(ResearchEngineStage.labelOf(2), 'الرياضيات والخوارزميات');
      expect(ResearchEngineStage.labelOf(3), 'التجارب والتنفيذ');
      expect(ResearchEngineStage.labelOf(4), 'التدقيق والإخراج');
      expect(
        ResearchEngineStage.flowLabel,
        'البحث والتوثيق ➔ التأسيس وعقد الرموز ➔ الرياضيات والخوارزميات ➔ '
        'التجارب والتنفيذ ➔ التدقيق والإخراج',
      );
    });

    test('falls back to a station engine when no trace line names one', () {
      expect(ResearchEngineStage.forStation(ResearchStation.discovery), 0);
      expect(ResearchEngineStage.forStation(ResearchStation.contract), 1);
      expect(ResearchEngineStage.forStation(ResearchStation.writing), 2);
      expect(ResearchEngineStage.forStation(ResearchStation.audit), 4);
      expect(ResearchEngineStage.forStation(ResearchStation.delivery), 4);
    });

    test('attributes a live trace line to its engine', () {
      expect(
        ResearchEngineStage.forTrace([
          'OpenAlex queries sent',
          'Skeptical reviewer: 2 issues',
        ]),
        2,
      );
      expect(
        ResearchEngineStage.forTrace(['Pyodide ran figure_sec7.png']),
        3,
      );
      expect(ResearchEngineStage.forTrace(const [], fallback: 1), 1);
    });

    test('every engine carries its own keyword pattern', () {
      for (var index = 0; index < ResearchEngineStage.count; index++) {
        expect(
          ResearchEngineStage.pattern(index).hasMatch(
            ResearchEngineStage.labelOf(index),
          ),
          isTrue,
        );
      }
    });

    test('milestone lines still map to their station', () {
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

  group('Unified mission card', () {
    Future<void> pumpCard(
      WidgetTester tester, {
      required bool isRunning,
      required List<Map<String, dynamic>> trace,
      List<Map> chapters = const [],
      String phase = '',
      VoidCallback? onRetryRemaining,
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
                onRetryRemaining: onRetryRemaining,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('renders only the five-engine tracker, no legacy header', (
      tester,
    ) async {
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

      for (var index = 0; index < ResearchEngineStage.count; index++) {
        expect(find.text(ResearchEngineStage.labelOf(index)), findsOneWidget);
      }
      // The legacy three-engine banner and log cards are gone for good.
      expect(find.text('المحرك الأول — البحث والتوثيق'), findsNothing);
      expect(find.text('المحرك الثاني — الصياغة والتحليل'), findsNothing);
      expect(find.text('المحرك الثالث — التدقيق والإخراج'), findsNothing);
      expect(
        find.text('خط الإنتاج الأوتوماتيكي — 3 محركات متسلسلة'),
        findsNothing,
      );
      // Chapter progress stays reachable under the five-engine strip.
      expect(find.text('1 من 2 فصلًا مكتوبًا'), findsOneWidget);
    });

    testWidgets('a finished run short of chapters offers the completion button', (
      tester,
    ) async {
      var tapped = 0;
      await pumpCard(
        tester,
        isRunning: false,
        phase: 'partial',
        onRetryRemaining: () => tapped++,
        trace: const [],
        chapters: [
          for (var index = 0; index < 11; index++)
            {
              'index': index,
              'title': 'Section ${index + 1}',
              'status': index < 9 ? 'done' : 'failed',
              'words': index < 9 ? 700 : 0,
            },
        ],
      );
      final button = find.text('إكمال الفصول الناقصة (10، 11)');
      expect(button, findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(tapped, 1);
    });

    testWidgets('a fully written run never offers the completion button', (
      tester,
    ) async {
      await pumpCard(
        tester,
        isRunning: false,
        phase: 'completed',
        onRetryRemaining: () {},
        trace: const [],
        chapters: [
          for (var index = 0; index < 3; index++)
            {
              'index': index,
              'title': 'Section ${index + 1}',
              'status': 'done',
              'words': 700,
            },
        ],
      );
      expect(find.textContaining('إكمال الفصول الناقصة'), findsNothing);
    });

    testWidgets('keeps the eleven chapters under the five-engine strip', (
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

      // The finished card starts collapsed; open it and then the chapters.
      await tester.tap(
        find.text('اكتملت المحركات الخمسة وتوليد وثيقة الـ PDF'),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('11 من 11 فصلًا مكتوبًا'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Section 1'), findsOneWidget);
      expect(find.text('Section 11'), findsOneWidget);
    });
  });
}
