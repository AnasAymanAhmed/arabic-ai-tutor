import 'package:arabic_ai_tutor/controllers/chat_controller.dart';
import 'package:arabic_ai_tutor/models/research_evidence_drawer.dart';
import 'package:arabic_ai_tutor/models/research_export_action.dart';
import 'package:arabic_ai_tutor/models/research_mission.dart';
import 'package:arabic_ai_tutor/services/research_cancellation.dart';
import 'package:arabic_ai_tutor/services/research_evidence_engine.dart';
import 'package:arabic_ai_tutor/services/research_service.dart';
import 'package:arabic_ai_tutor/widgets/message_bubble.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<Map<String, dynamic>> _chapters(int total, Set<int> done) => [
  for (var index = 0; index < total; index++)
    {
      'index': index,
      'title': 'Chapter ${index + 1}',
      'status': done.contains(index + 1) ? 'done' : 'missing',
      'words': done.contains(index + 1) ? 900 : 0,
    },
];

Map<String, dynamic> _researchMessage({Map<String, dynamic>? extra}) => {
  'role': 'ai',
  'modelId': 'research-mode',
  'text': '## 1. Problem\n\nBody.',
  'researchPrompt': 'Bayesian time series',
  'researchPlan': '# Plan',
  'researchFullMarkdown': '## 1. Problem\n\nBody.',
  'researchPath': 'academic',
  'researchDepth': 'high',
  'researchRunId': 'chat-1-run',
  ...?extra,
};

Map<String, dynamic> _chat(List<Map<String, dynamic>> messages) => {
  'id': 'chat-1',
  'title': 'Research',
  'messages': messages,
};

class _RecordingResearchService extends ResearchService {
  final List<Map<String, Object?>> resumeCalls = <Map<String, Object?>>[];

  @override
  Future<ResearchResult> resumeMissingChapters({
    required String prompt,
    required String plan,
    required ResearchPath path,
    required ResearchDepth depth,
    required ResearchKeys keys,
    required List<ResearchSource> lockedSources,
    required Map<int, String> completedChapters,
    required List<int> missingChapters,
    String? evidence,
    List<ResearchEvidenceCard> evidenceCards = const [],
    ResearchPackage? package,
    void Function(String stage)? onProgress,
    void Function(List<Map<String, dynamic>> chapters)? onChaptersUpdate,
    void Function(ResearchTraceEvent event)? onTrace,
    ResearchCancellation? cancellation,
    String? runId,
    Set<int>? onlyChapterIndices,
  }) async {
    resumeCalls.add({
      'onlyChapterIndices': onlyChapterIndices,
      'missingChapters': List<int>.from(missingChapters),
      'completedChapters': Map<int, String>.from(completedChapters),
    });
    return ResearchResult(
      text: '## 1. Problem\n\nRewritten chapter.',
      recovery: const ResearchRecoveryState(),
    );
  }
}

Future<void> _pumpBubble(
  WidgetTester tester,
  Map<String, dynamic> msg, {
  ValueChanged<String>? onResearchAction,
}) async {
  tester.view.physicalSize = const Size(1200, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: MessageBubble(
            msg: msg,
            isLastAi: true,
            isLoading: false,
            onEdit: () {},
            onRegenerate: () {},
            onResearchAction: onResearchAction ?? (_) {},
          ),
        ),
      ),
    ),
  );
}

Finder _retryIcons() => find.byWidgetPredicate(
  (widget) =>
      widget.key is ValueKey<String> &&
      (widget.key! as ValueKey<String>).value.startsWith('retry-chapter-'),
);

/// Expands a stopped mission card and opens its chapter accordion.
Future<void> _openChapters(WidgetTester tester) async {
  if (find.byKey(const ValueKey<String>('mission-collapsed')).evaluate().isNotEmpty) {
    final header = find.textContaining('تمت كتابة').last;
    await tester.ensureVisible(header);
    await tester.pumpAndSettle();
    await tester.tap(header);
    await tester.pumpAndSettle();
  }
  if (_retryIcons().evaluate().isEmpty) {
    final accordion = find.textContaining('فصلًا مكتوبًا').last;
    await tester.ensureVisible(accordion);
    await tester.pumpAndSettle();
    await tester.tap(accordion);
    await tester.pumpAndSettle();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('normaliseInterruptedRuns', () {
    test('a stale running label is normalised to a stopped run', () async {
      final controller = ChatController();
      addTearDown(controller.dispose);
      final message = _researchMessage(
        extra: {
          'researchIsRunning': true,
          'researchStatus': '⏳ المحرك الثاني — الكتابة: الفصل 4 من 8',
          'researchPhase': 'writing',
          'researchChapters': _chapters(8, {1, 2, 3}),
        },
      );
      controller.setActiveChat(_chat([message]));

      await controller.normaliseInterruptedRuns();

      expect(message['researchIsRunning'], isFalse);
      expect(message['researchStatus'], isNull);
      expect(message['researchPhase'], 'interrupted');
      expect(message['researchFinishedAt'], isNotNull);
      final recovery = message['researchRecovery'] as Map;
      expect(recovery['missingChapters'], [4, 5, 6, 7, 8]);
    });

    test('running it twice changes nothing the second time', () async {
      final controller = ChatController();
      addTearDown(controller.dispose);
      final message = _researchMessage(
        extra: {
          'researchIsRunning': true,
          'researchStatus': 'writing',
          'researchPhase': 'writing',
          'researchChapters': _chapters(8, {1, 2, 3}),
        },
      );
      controller.setActiveChat(_chat([message]));

      await controller.normaliseInterruptedRuns();
      final firstSnapshot = Map<String, dynamic>.from(message);
      await controller.normaliseInterruptedRuns();

      expect(message, firstSnapshot);
    });

    test('a message that is already stopped is untouched', () async {
      final controller = ChatController();
      addTearDown(controller.dispose);
      final message = _researchMessage(
        extra: {
          'researchIsRunning': false,
          'researchPhase': 'completed',
          'researchChapters': _chapters(3, {1, 2, 3}),
        },
      );
      controller.setActiveChat(_chat([message]));
      final snapshot = Map<String, dynamic>.from(message);

      await controller.normaliseInterruptedRuns();

      expect(message, snapshot);
    });
  });

  group('research card running signal', () {
    testWidgets('a normalised run offers the completion button and one retry '
        'icon per unfinished chapter', (tester) async {
      await _pumpBubble(
        tester,
        _researchMessage(
          extra: {
            'researchIsRunning': false,
            'researchStatus': null,
            'researchPhase': 'partial',
            'researchChapters': _chapters(8, {1, 2, 3}),
            'researchRecovery': {
              'missingChapters': [4, 5, 6, 7, 8],
            },
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('إكمال الفصول الناقصة'), findsOneWidget);
      await _openChapters(tester);
      expect(_retryIcons(), findsNWidgets(5));
    });

    testWidgets('a live run never shows a retry icon', (tester) async {
      await _pumpBubble(
        tester,
        _researchMessage(
          extra: {
            'researchIsRunning': true,
            'researchStatus': '⏳ writing chapter 4',
            'researchPhase': 'writing',
            'researchChapters': _chapters(8, {1, 2, 3}),
          },
        ),
      );
      // A live card keeps animating, so `pumpAndSettle` never settles.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(_retryIcons(), findsNothing);
    });

    testWidgets('a stale status string no longer hides the missing chapters', (
      tester,
    ) async {
      await _pumpBubble(
        tester,
        _researchMessage(
          extra: {
            'researchStatus': '⏳ الكتابة: الفصل 4 من 8',
            'researchPhase': 'writing',
            'researchChapters': _chapters(8, {1, 2, 3}),
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('إكمال الفصول الناقصة'), findsOneWidget);
    });

    testWidgets('the retry icon emits retry-chapter:<number>', (tester) async {
      final actions = <String>[];
      await _pumpBubble(
        tester,
        _researchMessage(
          extra: {
            'researchIsRunning': false,
            'researchPhase': 'partial',
            'researchChapters': _chapters(8, {1, 2, 3}),
            'researchRecovery': {'missingChapters': [4, 5, 6, 7, 8]},
          },
        ),
        onResearchAction: actions.add,
      );
      await tester.pumpAndSettle();
      await _openChapters(tester);
      await tester.ensureVisible(find.byKey(const ValueKey<String>('retry-chapter-5')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('retry-chapter-5')));
      await tester.pumpAndSettle();

      expect(actions, [ResearchExportAction.retryChapter(5)]);
      expect(ResearchExportAction.retryChapterNumber('retry-chapter:5'), 5);
      expect(ResearchExportAction.retryChapterNumber('export-pdf'), isNull);
    });
  });

  group('retrySingleChapter', () {
    test('sends exactly one chapter index and keeps the other chapters', () async {
      final service = _RecordingResearchService();
      final controller = ChatController(researchService: service);
      addTearDown(controller.dispose);
      final message = _researchMessage(
        extra: {
          'researchIsRunning': false,
          'researchPhase': 'partial',
          'researchChapters': _chapters(8, {1, 2, 3}),
          'researchRecovery': {
            'missingChapters': [4, 5, 6, 7, 8],
            'completedChapters': {
              '1': 'Chapter one body.',
              '2': 'Chapter two body.',
              '3': 'Chapter three body.',
            },
            'lockedPlan': '# Plan',
          },
        },
      );
      controller.setActiveChat(_chat([message]));
      final messages = <String>[];

      await controller.retrySingleChapter(
        message,
        4,
        showMessage: messages.add,
      );

      expect(service.resumeCalls, hasLength(1));
      final call = service.resumeCalls.single;
      expect(call['onlyChapterIndices'], {3});
      expect(call['missingChapters'], [4]);
      expect(call['completedChapters'], {
        1: 'Chapter one body.',
        2: 'Chapter two body.',
        3: 'Chapter three body.',
      });
      expect(message['researchIsRunning'], isFalse);
      expect(messages.join(' | '), contains('الفصل 4'));
    });

    test('refuses while the run is live', () async {
      final service = _RecordingResearchService();
      final controller = ChatController(researchService: service);
      addTearDown(controller.dispose);
      final message = _researchMessage(
        extra: {
          'researchIsRunning': true,
          'researchPhase': 'writing',
          'researchChapters': _chapters(8, {1, 2, 3}),
        },
      );
      controller.setActiveChat(_chat([message]));
      await Future<void>.delayed(Duration.zero);
      // The run is live again after the startup repair settled.
      message['researchIsRunning'] = true;
      final messages = <String>[];

      await controller.retrySingleChapter(
        message,
        4,
        showMessage: messages.add,
      );

      expect(service.resumeCalls, isEmpty);
      expect(messages.single, contains('أثناء تشغيل البحث'));
    });

    test('refuses when the locked plan is missing', () async {
      final service = _RecordingResearchService();
      final controller = ChatController(researchService: service);
      addTearDown(controller.dispose);
      final message = _researchMessage(
        extra: {
          'researchIsRunning': false,
          'researchPhase': 'partial',
          'researchChapters': _chapters(8, {1, 2, 3}),
        },
      )
        ..remove('researchPlan')
        ..remove('text');
      controller.setActiveChat(_chat([message]));
      final messages = <String>[];

      await controller.retrySingleChapter(
        message,
        4,
        showMessage: messages.add,
      );

      expect(service.resumeCalls, isEmpty);
      expect(messages.single, contains('الخطة المحفوظة غير متوفرة'));
    });
  });
}
