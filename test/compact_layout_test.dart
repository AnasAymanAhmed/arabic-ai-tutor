import 'package:arabic_ai_tutor/utils/responsive_layout.dart';
import 'package:arabic_ai_tutor/widgets/chat_input.dart';
import 'package:arabic_ai_tutor/widgets/research_pipeline_stage_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// MIUI / HyperOS floating windows squeeze the app down to roughly
/// 300–360 dp, where a fixed-width header or composer row overflows.
void main() {
  Future<void> pumpAt(
    WidgetTester tester,
    Size size,
    Widget child,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true, brightness: Brightness.light),
        home: Scaffold(
          body: Align(alignment: Alignment.bottomCenter, child: child),
        ),
      ),
    );
    await tester.pump();
  }

  Widget composerAt(TextEditingController controller) => ChatInput(
    controller: controller,
    isLoading: false,
    isPreparingMessage: false,
    onSend: (_) {},
    onStop: () {},
    isDebateMode: false,
    isOfflineMode: false,
    isOnlineModel: true,
    isGeneralMode: true,
    isResearchMode: false,
    subjectId: 'general',
    skills: const [],
    onSuggestionSelected: (_) {},
  );

  for (final width in const [300.0, 360.0]) {
    testWidgets('the composer survives a ${width.toInt()}dp floating window', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await pumpAt(
        tester,
        Size(width, 640),
        composerAt(controller),
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(TextField), findsOneWidget);
      // The hint never pushes the row past the window: the field is flexible.
      expect(find.text('اكتب سؤالك هنا...'), findsOneWidget);
    });

    testWidgets(
      'the research mode hint and attach button fit at ${width.toInt()}dp',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        await pumpAt(
          tester,
          Size(width, 640),
          ChatInput(
            controller: controller,
            isLoading: false,
            isPreparingMessage: false,
            onSend: (_) {},
            onStop: () {},
            isDebateMode: false,
            isOfflineMode: false,
            isOnlineModel: true,
            isGeneralMode: false,
            isResearchMode: true,
            subjectId: 'research',
            skills: const [],
            onSuggestionSelected: (_) {},
          ),
        );

        expect(tester.takeException(), isNull);
        expect(
          find.byTooltip('إرفاق صورة أو استخدام الكاميرا'),
          findsOneWidget,
        );
        expect(
          find.text('اكتب موضوع البحث أو أرفق مراجعك...'),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets('the five-engine strip scrolls instead of overflowing', (
    tester,
  ) async {
    await pumpAt(
      tester,
      const Size(300, 640),
      ResearchPipelineStageBar(
        activeEngine: 2,
        isRunning: true,
        colorScheme: ThemeData(useMaterial3: true).colorScheme,
      ),
    );

    expect(tester.takeException(), isNull);
    expect(
      find.byType(SingleChildScrollView),
      findsWidgets,
      reason: 'a narrow strip must scroll horizontally',
    );
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(-120, 0),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test('compact budgets keep the AppBar title readable', () {
    expect(ResponsiveLayout.isCompact(300), isTrue);
    expect(ResponsiveLayout.isCompact(360), isFalse);
    expect(ResponsiveLayout.titleBudget(300), greaterThanOrEqualTo(96));
    expect(ResponsiveLayout.titleBudget(300), lessThan(280));
    expect(
      ResponsiveLayout.researchControlsHeight(300),
      lessThan(ResponsiveLayout.researchControlsHeight(411)),
    );
    expect(ResponsiveLayout.composerPadding(300), lessThan(12));
  });
}
