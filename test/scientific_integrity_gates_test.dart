import 'package:arabic_ai_tutor/services/engines/experiments_engine.dart';
import 'package:arabic_ai_tutor/services/research_fulltext_harvester.dart';
import 'package:flutter_test/flutter_test.dart';

/// One focused case per scientific-integrity gate.
///
/// The gates are deterministic Dart checks: they must decide without a model.

HarvestedDocument _worldBankGdpDocument() => HarvestedDocument(
  channel: 'worldbank',
  source: 'World Bank Open Data · NY.GDP.MKTP.KD.ZG',
  title: 'GDP growth (annual %)',
  text: 'Official World Bank indicator NY.GDP.MKTP.KD.ZG — '
      'GDP growth (annual %).\n'
      '${[
    for (var index = 0; index < 14; index++)
      'World (${2010 + index}): ${(1.5 + index * 0.1).toStringAsFixed(3)}',
  ].join('\n')}',
);

HarvestedDocument _openMeteoSolarDocument() => HarvestedDocument(
  channel: 'open-meteo',
  source: 'Open-Meteo reanalysis · Cairo',
  title: 'Hourly solar, wind and climate time-series — Cairo',
  text: 'Real hourly reanalysis data (ERA5) for Cairo.\n'
      '${[
    for (var index = 0; index < 14; index++)
      '2025-01-${(index + 1).toString().padLeft(2, '0')} — '
          'mean T ${(20.0 + index * 0.3).toStringAsFixed(1)} °C '
          '(min 14.0 / max 28.0), shortwave radiation 5.12 kWh/m², '
          'mean wind 3.4 m/s, precipitation 0.0 mm',
  ].join('\n')}',
);

void main() {
  group('F1 · dataset alignment auditor', () {
    test('a GDP harvest never becomes the energy study real dataset', () {
      const topic = 'Short-horizon microgrid energy load forecasting';
      final refused = ExperimentDataSource.fromDocuments([
        _worldBankGdpDocument(),
      ], topic: topic);

      expect(refused.data, isNotNull);
      expect(refused.data!.real, isFalse);
      expect(refused.data!.dataAligned, isFalse);
      expect(refused.data!.label, contains('misaligned harvest'));
      expect(refused.data!.label, contains('GDP growth'));

      expect(refused.violations, hasLength(1));
      final violation = refused.violations.single;
      expect(violation.indicator, contains('GDP growth'));
      expect(
        violation.topicTerms,
        containsAll(['microgrid', 'energy', 'load', 'forecast']),
      );
      expect(violation.deniedTerm, 'gdp');
      expect(violation.summary, contains('GDP growth'));

      final aligned = ExperimentDataSource.fromDocuments([
        _openMeteoSolarDocument(),
      ], topic: 'Solar irradiance forecasting for a microgrid');

      expect(aligned.violations, isEmpty);
      expect(aligned.data, isNotNull);
      expect(aligned.data!.real, isTrue);
      expect(aligned.data!.dataAligned, isTrue);
      expect(aligned.data!.points, greaterThanOrEqualTo(12));
    });
  });
}
