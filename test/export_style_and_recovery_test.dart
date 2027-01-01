import 'package:arabic_ai_tutor/controllers/chat_controller.dart';
import 'package:arabic_ai_tutor/models/research_pdf_style.dart';
import 'package:arabic_ai_tutor/services/pdf_exporter.dart';
import 'package:arabic_ai_tutor/services/research_service.dart';
import 'package:arabic_ai_tutor/widgets/message_bubble.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _researchMessage({Map<String, dynamic>? extra}) => {
  'role': 'ai',
  'modelId': 'research-mode',
  'text': '## 1. Problem\n\nBody text.',
  'researchPrompt': 'Bayesian time series',
  'researchPlan': '# Plan',
  'researchFullMarkdown': '## 1. Problem\n\nBody text.',
  ...?extra,
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Export-time PDF template picker', () {
    test('the controller exposes the remembered template', () async {
      final controller = ChatController();
      addTearDown(controller.dispose);

      expect(controller.pdfStyle, ResearchPdfStyle.standard);

      await controller.rememberPdfStyle(ResearchPdfStyle.luxury);
      expect(controller.pdfStyle, ResearchPdfStyle.luxury);
      expect(controller.settings['researchPdfStyle'], 'luxury');

      await controller.rememberPdfStyle(ResearchPdfStyle.standard);
      expect(controller.pdfStyle, ResearchPdfStyle.standard);
    });

    test('the choice survives a reload through the settings map', () async {
      final controller = ChatController();
      addTearDown(controller.dispose);
      await controller.rememberPdfStyle(ResearchPdfStyle.luxury);

      final restored = Map<String, dynamic>.from(controller.settings);
      expect(ResearchPdfStyle.fromSettings(restored), ResearchPdfStyle.luxury);
    });

    test('an unknown stored value falls back to the standard template', () {
      expect(
        ResearchPdfStyle.fromSettings({'researchPdfStyle': 'nonsense'}),
        ResearchPdfStyle.standard,
      );
    });
  });

  group('Blocking integrity banner', () {
    testWidgets('the research bubble no longer renders the blocking banner', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MessageBubble(
              msg: _researchMessage(
                extra: {
                  'researchIntegrityFailures': ['missing probabilistic code'],
                  'researchIntegrityWarnings': ['weak attribution'],
                },
              ),
              isLastAi: true,
              isLoading: false,
              onEdit: () {},
              onRegenerate: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('تحذير النزاهة'), findsNothing);
      expect(find.textContaining('مشكلة مانعة'), findsNothing);
    });
  });

  group('Missing-chapter recovery', () {
    test('a persisted recovery state is reused as-is', () async {
      final controller = ChatController();
      addTearDown(controller.dispose);
      const state = ResearchRecoveryState(
        missingChapters: [3, 5],
        completedChapters: {
          1: '## 1. One',
          2: '## 2. Two',
          4: '## 4. Four',
        },
        lockedPlan: '# Plan',
      );

      final recovery = await controller.researchRecoveryFor(
        _researchMessage(
          extra: {
            'researchRunId': 'run-persisted',
            'researchRecovery': state.toJson(),
          },
        ),
      );

      expect(recovery.missingChapters, [3, 5]);
      expect(recovery.completedChapters.keys, containsAll(<int>[1, 2, 4]));
      expect(recovery.completedChapters[1], contains('One'));
      expect(recovery.hasMissingChapters, isTrue);
    });

    test('a message without a checkpoint reports nothing to resume', () async {
      final controller = ChatController();
      addTearDown(controller.dispose);

      final recovery = await controller.researchRecoveryFor(
        _researchMessage(),
      );

      expect(recovery.hasMissingChapters, isFalse);
      expect(recovery.completedChapters, isEmpty);
    });
  });
  group('Engine 4 figures reach the chapter', () {
    const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

    test('markers are appended below the chapter text in canonical order', () {
      final section = PdfExporter.attachFigureMarkers(
        '## 6. Experiments\n\nSimulation results.',
        {
          'fig_2_baseline_ablation_bench.png': png,
          'fig_1_forecast_uncertainty.png': png,
        },
        isEnglish: true,
      );

      final first = section.indexOf('fig_1_forecast_uncertainty.png');
      final second = section.indexOf('fig_2_baseline_ablation_bench.png');
      expect(first, greaterThan(section.indexOf('Simulation results.')));
      expect(second, greaterThan(first));
      expect(section, contains('![Forecast with uncertainty'));
    });

    test('a marker the writer already emitted is never duplicated', () {
      final section = PdfExporter.attachFigureMarkers(
        '## 6. Experiments\n\n![Figure 1: Forecast]'
        '(fig_1_forecast_uncertainty.png)',
        {'fig_1_forecast_uncertainty.png': png},
        isEnglish: true,
      );

      expect(
        'fig_1_forecast_uncertainty.png'.allMatches(section).length,
        1,
      );
    });

    test('the appended marker resolves to an inline PNG data URI', () {
      final section = PdfExporter.attachFigureMarkers(
        '## 6. Experiments\n\nSimulation results.',
        {'fig_3_calibration_residuals.png': png},
        isEnglish: true,
      );
      final resolved = PdfExporter.resolveFigureMarkers(
        section,
        figures: {'fig_3_calibration_residuals.png': png},
      );

      expect(resolved, contains('data:image/png;base64,'));
      expect(resolved, isNot(contains('](fig_3_calibration_residuals.png)')));
    });

    test('an empty capture leaves the chapter untouched', () {
      const section = '## 6. Experiments\n\nSimulation results.';
      expect(
        PdfExporter.attachFigureMarkers(section, const {}, isEnglish: false),
        section,
      );
    });
  });
}
