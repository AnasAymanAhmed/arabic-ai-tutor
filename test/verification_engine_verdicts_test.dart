import 'package:arabic_ai_tutor/services/engines/verification_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const engine = VerificationEngine();

  const chapters = {
    0: '## 1. Problem Formulation\n\nThe study asks whether a structural '
        'seasonal model beats the locked baselines on a held-out window [1].',
    5: '## 6. Experiments\n\n| Metric | Value |\n| --- | --- |\n'
        '| RMSE | 0.6268 |\n| MAE | 0.5510 |',
  };

  const protocolMetrics = {
    'gradient_check': {'max_error': 9.103e-8, 'passed': true},
    'significance': {
      'test': 'wilcoxon',
      'statistic': 725.0,
      'p_value': 0.7061,
      'significant': false,
      'strongest_baseline': 'Seasonal naive',
    },
  };

  const verdicts = {'H1': 'FALSIFIED', 'H2': 'CONFIRMED'};

  group('Publication-grade executive summary', () {
    test('is grounded in the executed verdicts without truncation', () {
      final summary = engine.buildExecutiveSummary(
        chapters: chapters,
        cards: const [],
        isEnglish: true,
        verdicts: verdicts,
        protocolMetrics: protocolMetrics,
        dataSource: 'Open-Meteo · Cairo',
        lintIssues: const ['significance'],
      );
      expect(summary, contains('### Executive Summary'));
      expect(summary, contains('H1 FALSIFIED'));
      expect(summary, contains('H2 CONFIRMED'));
      expect(
        summary,
        contains('reported as limitations, not restated as confirmed'),
      );
      expect(summary, contains('not statistically significant'));
      expect(summary, contains('p = 7.061e-1'));
      expect(summary, contains('Open-Meteo · Cairo'));
      expect(summary, contains('SEED = 42'));
      expect(summary, contains('maximum error 9.103e-8'));
      expect(summary, contains('Limitations:'));
      expect(summary, contains('Future work:'));
      expect(summary, isNot(contains('…')));
      expect(summary, isNot(contains('...')));
    });

    test('the abstract sentence is quoted exactly once', () {
      final summary = engine.buildExecutiveSummary(
        chapters: chapters,
        cards: const [],
        isEnglish: true,
      );
      expect(
        RegExp('held-out window').allMatches(summary).length,
        1,
      );
    });

    test('the Arabic summary keeps the verdicts honest', () {
      final summary = engine.buildExecutiveSummary(
        chapters: chapters,
        cards: const [],
        isEnglish: false,
        verdicts: verdicts,
        protocolMetrics: protocolMetrics,
      );
      expect(summary, contains('### الملخص التنفيذي'));
      expect(summary, contains('H1 مكذَّبة'));
      expect(summary, contains('القيود:'));
      expect(summary, contains('العمل المستقبلي:'));
    });
  });

  group('Limitations and future work', () {
    test('falsified hypotheses become a stated limitation', () {
      final section = engine.ensureLimitations(
        '## 6. Experiments\n\nBody text.',
        isEnglish: true,
        verdicts: verdicts,
      );
      expect(section, contains('### Limitations'));
      expect(section, contains('H1'));
      expect(section, contains('were falsified by the executed protocol'));
    });

    test('future work is appended once and is idempotent', () {
      final once = engine.ensureFutureWork(
        '## 6. Experiments\n\nBody text.',
        isEnglish: true,
      );
      expect(once, contains('### Future Work'));
      final twice = engine.ensureFutureWork(once, isEnglish: true);
      expect(RegExp('### Future Work').allMatches(twice).length, 1);
    });
  });
}
