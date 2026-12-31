import 'package:flutter_test/flutter_test.dart';

import 'package:arabic_ai_tutor/services/academic_high_pipeline.dart';
import 'package:arabic_ai_tutor/services/engines/engine_checkpoint.dart';
import 'package:arabic_ai_tutor/services/engines/experiments_engine.dart';
import 'package:arabic_ai_tutor/services/pdf_exporter.dart';

const String _onePixelPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8'
    'z8DwHwAFAAH/q842iQAAAABJRU5ErkJggg==';

void main() {
  group('PdfExporter', () {
    test('decodes a real PNG and numbers the caption', () {
      final figure = PdfExporter.decode(
        _onePixelPng,
        number: 1,
        caption: 'Kalman filter output',
      );
      expect(figure, isNotNull);
      expect(figure!.number, 1);
      expect(figure.width, 1);
      expect(figure.height, 1);
      expect(figure.dataUri, startsWith('data:image/png;base64,'));
    });

    test('wraps chart images in numbered figure blocks', () {
      final html = PdfExporter.embedFigures(
        '<p><img src="data:image/png;base64,$_onePixelPng" '
        'alt="Filtered states" /></p>',
        isEnglish: true,
      );
      expect(html, contains('<figure class="chart-figure">'));
      expect(html, contains('Figure 1: Filtered states'));
      expect(
        PdfExporter.normalizeFigureParagraphs(html),
        isNot(contains('<p><figure')),
      );
    });

    test('drops an invalid base64 payload instead of a broken image', () {
      final html = PdfExporter.embedFigures(
        '<img src="data:image/png;base64,bm90LWEtcG5n" alt="bad" />',
        isEnglish: true,
      );
      expect(html, isNot(contains('<img')));
      expect(html, isNot(contains('Figure 1')));
    });
  });

  group('EngineCheckpoint', () {
    test('round-trips completed engines, sections and the contract', () {
      final checkpoint =
          EngineCheckpoint.start(
                runId: 'run-42',
                prompt: 'Seasonal state space',
                plan: 'plan',
              )
              .copyWith(
                sections: {0: 'Section one', 3: 'Section four'},
                contract: {
                  'modelForm': 'additive',
                  'symbols': {'θ': 'latent level'},
                },
              )
              .complete(AcademicEngine.literature)
              .complete(AcademicEngine.foundations);

      final restored = EngineCheckpoint.fromJson(checkpoint.toJson());
      expect(restored.runId, 'run-42');
      expect(restored.sections, {0: 'Section one', 3: 'Section four'});
      expect(restored.isComplete(AcademicEngine.literature), isTrue);
      expect(restored.isComplete(AcademicEngine.foundations), isTrue);
      expect(restored.isComplete(AcademicEngine.experiments), isFalse);
      expect(restored.restoreContract()?.modelForm, 'additive');
      expect(restored.restoreContract()?.symbols['θ'], 'latent level');
    });
  });

  group('ExperimentsEngine', () {
    const engine = ExperimentsEngine();

    test('parses real stdout metrics', () {
      final metrics = engine.parseMetrics(
        'RMSE: 0.4123\nMAE = 0.301\nnoise line\nCRPS: -1.25e-03',
      );
      expect(metrics, {'RMSE': '0.4123', 'MAE': '0.301', 'CRPS': '-1.25e-03'});
    });

    test('injects a seeded simulation template when no code exists', () {
      final prepared = engine.ensureSimulationCode(
        '## 7. Experiments\n\nNo code yet.',
        contract: const ModelContract(modelForm: 'additive'),
        isEnglish: true,
      );
      expect(prepared, contains('SEED = 42'));
      expect(prepared, contains("format='png'"));
      expect(prepared, contains('plt.savefig'));
      expect(prepared, contains('```python'));
    });

    test('keeps an existing runnable block untouched', () {
      const section =
          '## 7. Experiments\n\n```python\nimport matplotlib\n'
          "plt.savefig('x.png')\n```";
      expect(
        engine.ensureSimulationCode(
          section,
          contract: const ModelContract(modelForm: 'additive'),
          isEnglish: true,
        ),
        section,
      );
    });
  });
}
