import 'package:arabic_ai_tutor/services/academic_high_pipeline.dart';
import 'package:arabic_ai_tutor/services/engines/experiments_engine.dart';
import 'package:arabic_ai_tutor/services/python_runner_service.dart';
import 'package:arabic_ai_tutor/services/research_fulltext_harvester.dart';
import 'package:arabic_ai_tutor/services/research_ir_compiler.dart';
import 'package:flutter_test/flutter_test.dart';

const String _onePixelPng =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFAAH/'
    'q842iQAAAABJRU5ErkJggg==';

class _ScriptedRunner extends PythonRunnerService {
  _ScriptedRunner(this.results) : super(timeout: const Duration(seconds: 1));

  final List<PythonExecutionResult> results;
  final List<String> codes = <String>[];
  int calls = 0;

  @override
  Future<PythonExecutionResult> run(
    String code, {
    Duration? timeout,
    String figureName = 'figure1.png',
    List<String>? figureNames,
  }) async {
    codes.add(code);
    final index = calls < results.length ? calls : results.length - 1;
    calls++;
    return results[index];
  }
}

ResearchIr _ir() => const ResearchIr(
  topic: 'seasonal state-space forecasting',
  symbols: [
    ResearchSymbol(symbol: 'θ', name: 'latent level', unitOrDomain: '°C'),
    ResearchSymbol(symbol: 'σ', name: 'noise scale'),
  ],
  hypotheses: [
    ResearchHypothesis(
      id: 'H1',
      statement: 'The structural model lowers the test RMSE.',
      targetMetric: 'RMSE',
      expectedEffect: 'lower',
      falsificationCriterion: 'falsified when the RMSE gain is below 5%',
    ),
    ResearchHypothesis(
      id: 'H2',
      statement: 'The predictive intervals are calibrated.',
      targetMetric: 'Coverage',
      expectedEffect: 'higher',
      falsificationCriterion: 'falsified when the coverage gain is below 5%',
    ),
  ],
  baselines: [
    BaselineMethod(name: 'Naive random walk'),
    BaselineMethod(name: 'Seasonal naive'),
    BaselineMethod(name: 'AR(2) OLS'),
  ],
);

Map<String, dynamic> _payload() => {
  'seed': 42,
  'data': {
    'source': 'synthetic regime-shift series (SEED = 42)',
    'real': false,
    'points': 180,
  },
  'gradient_check': {'max_error': 9.103e-8, 'passed': true},
  'metrics': {
    'RMSE': 0.6268,
    'MAE': 0.5510,
    'CRPS': 0.3694,
    'Coverage': 0.9273,
    'MASE': 1.1828,
    'ELPD': -0.9828,
  },
  'baselines': [
    {
      'name': 'Naive random walk',
      'rmse': 0.8512,
      'mae': 0.6620,
      'crps': 0.4951,
      'coverage': 0.7636,
    },
    {
      'name': 'Seasonal naive',
      'rmse': 0.6384,
      'mae': 0.5322,
      'crps': 0.3744,
      'coverage': 0.9091,
    },
    {
      'name': 'AR(2) OLS',
      'rmse': 2.1399,
      'mae': 1.9498,
      'crps': 1.6801,
      'coverage': 0.1636,
    },
  ],
  'ablations': [
    {'name': 'Full Model', 'rmse': 0.6268, 'mae': 0.5510},
    {
      'name': 'Ablation A: w/o Physics/Structural Regularizer',
      'rmse': 0.7950,
      'mae': 0.6438,
    },
    {
      'name': 'Ablation B: Deterministic/Uncalibrated',
      'rmse': 0.7885,
      'mae': 0.6397,
    },
  ],
  'significance': {
    'test': 'wilcoxon',
    'statistic': 725.0,
    'p_value': 0.7061,
    'significant': false,
    'strongest_baseline': 'Seasonal naive',
  },
  'hypotheses': [
    {
      'id': 'H1',
      'metric': 'RMSE',
      'value': 0.6268,
      'reference': 0.6384,
      'relative_improvement': 0.0182,
      'test': 'wilcoxon',
      'statistic': 725.0,
      'p_value': 0.7061,
      'effect_size': 0.0182,
      'alpha': 0.05,
      'verdict': 'FALSIFIED',
      'decision': 'FALSIFIED',
      'statement': 'The structural model lowers the test RMSE.',
    },
    {
      'id': 'H2',
      'metric': 'Coverage',
      'value': 0.9273,
      'reference': 0.9091,
      'relative_improvement': 0.25,
      'test': 'wilcoxon',
      'statistic': 118.0,
      'p_value': 0.021,
      'effect_size': 0.25,
      'alpha': 0.05,
      'verdict': 'CONFIRMED',
      'decision': 'CONFIRMED',
      'statement': 'The predictive intervals are calibrated.',
    },
  ],
};

PythonExecutionResult _executed({String? figure = _onePixelPng}) =>
    PythonExecutionResult(
      ok: true,
      stdout: 'RMSE: 0.6268\n__METRICS_JSON__ 1\n',
      figures: {
        if (figure != null) ...{
          'fig_1_forecast_uncertainty.png': figure,
          'fig_2_baseline_ablation_bench.png': figure,
          'fig_3_calibration_residuals.png': figure,
        },
      },
      pngBase64: figure,
      metrics: _payload(),
    );

const ModelContract _contract = ModelContract(
  modelForm: 'additive state-space',
  observationEquation: r'y_t = \theta_t + \epsilon_t',
  stateEquation: r'\theta_{t+1} = \theta_t + \eta_t',
);

const String _failingProtocol = r'''
import numpy as np
SEED = 42
assert np.zeros(3).shape == (3,)
value = float(np.clip(1.0, 1e-8, None))
# scipy.optimize.check_grad(objective, objective_gradient, params, probe)
# scipy.stats.wilcoxon(proposed, baseline)
print('__METRICS_JSON__ {"metrics": {}}')
plt.savefig('fig_1_forecast_uncertainty.png', format='png', dpi=200)
plt.savefig('fig_2_baseline_ablation_bench.png', format='png', dpi=200)
plt.savefig('fig_3_calibration_residuals.png', format='png', dpi=200)
''';

void main() {
  group('Python pre-flight linter', () {
    const linter = PythonPreFlightLinter(requireGradientCheck: true);

    test('the deterministic protocol passes every blocking pillar', () {
      final script = const ExperimentsEngine().buildProtocolScript(
        contract: _contract,
        isEnglish: true,
        ir: _ir(),
        data: ExperimentDataSource.syntheticSeries,
      );
      final report = linter.lint(script);
      expect(report.blocking, isEmpty);
      expect(report.passesBlockingChecks, isTrue);
    });

    test('a TODO/pass stub and a missing seed are both reported', () {
      final report = linter.lint('''
def train(model):
    pass
''');
      expect(report.passed, isFalse);
      expect(
        report.blocking.map((issue) => issue.code),
        containsAll(['seed', 'shape_assertions', 'stability_guards', 'stubs']),
      );
    });

    test('advisory findings never block execution', () {
      final report = linter.lint('''
SEED = 42
import numpy as np
weights = np.clip(np.ones(4), 1e-8, None)
assert weights.shape == (4,)
# scipy.optimize.check_grad(objective, gradient, params, probe)
plt.savefig('chart.png', format='png', dpi=200)
''');
      expect(report.passesBlockingChecks, isTrue);
      expect(
        report.advisory.map((issue) => issue.code),
        containsAll(['metrics_json', 'significance', 'baselines']),
      );
    });
  });

  group('PythonRunnerService self-healing', () {
    test('45-second timeout, three retries and 200 DPI are the pinned contract', () {
      final runner = PythonRunnerService();
      expect(runner.timeout, const Duration(seconds: 45));
      expect(PythonRunnerService.maxHealAttempts, 3);
      expect(PythonRunnerService.figureDpi, 200);
      expect(PythonRunnerService.navigatorKey, isNotNull);
    });

    test('a traceback is fed back verbatim and the patched script runs', () async {
      final runner = _ScriptedRunner([
        const PythonExecutionResult(
          ok: false,
          error: 'Traceback (most recent call last):\nNameError: plt is not defined',
        ),
        _executed(),
      ]);
      final repaired = <String>[];
      final outcome = await runner.runWithHealing(
        'import numpy as np\nplt.plot([1, 2])\n',
        repair: ({required String code, required String error, required int attempt}) async {
          repaired.add('$attempt|$error');
          return 'import matplotlib.pyplot as plt\nplt.plot([1, 2])\n';
        },
        figureNames: publicationFigureNames,
      );
      expect(outcome.ok, isTrue);
      expect(outcome.healAttempts, 1);
      expect(repaired.single, contains('NameError: plt is not defined'));
      expect(outcome.result.figures, hasLength(3));
      expect(
        outcome.result.orderedFigures.map((entry) => entry.key),
        publicationFigureNames,
      );
      expect(outcome.result.hasStructuredMetrics, isTrue);
      expect(outcome.result.metrics['gradient_check'], isA<Map>());
      expect(runner.calls, 2);
    });

    test('self-healing stops after exactly three failed repairs', () async {
      final runner = _ScriptedRunner([
        for (var attempt = 0; attempt < 4; attempt++)
          PythonExecutionResult(
            ok: false,
            error: 'Traceback: failure $attempt',
          ),
      ]);
      var repairs = 0;
      final outcome = await runner.runWithHealing(
        'value = 0\nprint(value)\n',
        repair: ({required String code, required String error, required int attempt}) async {
          repairs++;
          return 'value = $attempt\nprint(value)\n';
        },
      );
      expect(repairs, 3);
      expect(outcome.healAttempts, 3);
      expect(outcome.errors, hasLength(4));
      expect(outcome.ok, isFalse);
    });

    test('an unavailable runner is never retried', () async {
      final runner = _ScriptedRunner([
        const PythonExecutionResult.unavailable('no overlay'),
      ]);
      var repairs = 0;
      final outcome = await runner.runWithHealing(
        'print(1)\n',
        repair: ({required String code, required String error, required int attempt}) async {
          repairs++;
          return null;
        },
      );
      expect(repairs, 0);
      expect(outcome.result.unavailable, isTrue);
    });
  });

  group('Experiment data binding', () {
    test('Open-Meteo arrays from Engine 1 become a real data source', () {
      final source = ExperimentDataSource.fromDocuments(const [
        HarvestedDocument(
          channel: 'open-meteo',
          source: 'Open-Meteo · Cairo',
          title: 'Cairo reanalysis',
          text: 'mean T 21.4\nmean T 22.1\nmean T 23.7\nmean T 24.2\n'
              'mean T 25.0\nmean T 26.3\nmean T 27.8\nmean T 28.1\n'
              'mean T 29.4\nmean T 30.2\nmean T 31.5\nmean T 32.8\n',
        ),
      ]);
      expect(source, isNotNull);
      expect(source!.real, isTrue);
      expect(source.channel, 'open-meteo');
      expect(source.points, 12);
      expect(source.pythonArray, startsWith('[21.400000, 22.100000'));
    });

    test('World Bank series is the fallback and short feeds are ignored', () {
      final bank = ExperimentDataSource.fromDocuments(const [
        HarvestedDocument(
          channel: 'worldbank',
          source: 'World Bank · EG',
          title: 'GDP',
          text: '(2010): 4.1\n(2011): 4.4\n(2012): 4.7\n(2013): 5.0\n'
              '(2014): 5.3\n(2015): 5.6\n(2016): 5.9\n(2017): 6.2\n'
              '(2018): 6.5\n(2019): 6.8\n(2020): 7.1\n(2021): 7.4\n',
        ),
      ]);
      expect(bank, isNotNull);
      expect(bank!.channel, 'worldbank');
      final tooShort = ExperimentDataSource.fromDocuments(const [
        HarvestedDocument(
          channel: 'open-meteo',
          source: 'Open-Meteo',
          title: 'short',
          text: 'mean T 21.4\nmean T 22.1\n',
        ),
      ]);
      expect(tooShort, isNull);
    });
  });

  group('Engine 4 protocol generation', () {
    test('the script carries every pillar of the locked contract', () {
      final script = const ExperimentsEngine().buildProtocolScript(
        contract: _contract,
        isEnglish: true,
        ir: _ir(),
        data: ExperimentDataSource(
          label: 'Open-Meteo · Cairo',
          real: true,
          values: const [21.4, 22.1, 23.7, 24.2],
          channel: 'open-meteo',
        ),
      );
      expect(script, contains('SEED = 42'));
      expect(script, contains('REAL_DATA = True'));
      expect(script, contains('OBSERVED = [21.400000, 22.100000'));
      expect(script, contains('check_grad'));
      expect(script, contains('stats.wilcoxon'));
      expect(script, contains('np.clip'));
      expect(script, contains('__METRICS_JSON__'));
      expect(script, contains("dpi=200"));
      for (final name in publicationFigureNames) {
        expect(script, contains(name));
      }
      for (final baseline in ['Naive random walk', 'Seasonal naive', 'AR(2) OLS']) {
        expect(script, contains(baseline));
      }
      expect(script, contains('Ablation A: w/o Physics/Structural Regularizer'));
      expect(script, contains('Ablation B: Deterministic/Uncalibrated'));
      expect(script, contains("'id': 'H1'"));
      expect(script, contains("'id': 'H2'"));
    });

    test('each section keeps its own figure filename', () {
      const engine = ExperimentsEngine();
      expect(ExperimentsEngine.figureNameForSection(7), 'figure_sec7.png');
      expect(ExperimentsEngine.figureNameForSection(0), 'figure_sec1.png');
      final renamed = engine.applyFigureName(
        "plt.savefig('a.png')\nplt.savefig('b.png')",
        'figure_sec7.png',
      );
      expect(renamed, contains("'figure_sec7.png'"));
      expect(renamed, contains("'figure_sec7_2.png'"));
    });
  });

  group('Engine 4 execution', () {
    test('executed metrics, baselines, verdicts and three figures are injected', () async {
      final runner = _ScriptedRunner([_executed()]);
      final run = await const ExperimentsEngine().execute(
        sectionText: '## 9. Experiments\n\nWe fit the model.',
        contract: _contract,
        isEnglish: true,
        runner: runner,
        ir: _ir(),
        sectionNumber: 7,
      );
      expect(run.executed, isTrue);
      expect(run.healAttempts, 0);
      expect(run.figures, hasLength(3));
      expect(run.protocolMetrics['metrics'], isA<Map>());
      expect(run.verdicts, {'H1': 'FALSIFIED', 'H2': 'CONFIRMED'});
      expect(run.metrics['RMSE'], '0.6268');
      expect(run.sectionText, contains('Automatically executed results'));
      expect(run.sectionText, contains('Locked baselines'));
      expect(run.sectionText, contains('Ablation study'));
      expect(run.sectionText, contains('Statistical significance'));
      expect(run.sectionText, contains('[FALSIFIED]'));
      expect(run.sectionText, contains('[CONFIRMED]'));
      expect(run.sectionText, contains('data:image/png;base64,'));
      expect(
        RegExp(r'data:image/png;base64,').allMatches(run.sectionText).length,
        3,
      );
      expect(
        RegExp(r'gradient_check|Gradient Check Error').hasMatch(run.sectionText),
        isTrue,
      );
    });

    test('a broken writer script falls back to the executed protocol', () async {
      final runner = _ScriptedRunner([
        const PythonExecutionResult(
          ok: false,
          error: 'Traceback (most recent call last):\nValueError: y_t undefined',
        ),
        _executed(),
      ]);
      final run = await const ExperimentsEngine().execute(
        sectionText: '## 9. Experiments\n\nProse.\n\n```python\n$_failingProtocol```',
        contract: _contract,
        isEnglish: true,
        runner: runner,
        ir: _ir(),
        sectionNumber: 9,
      );
      expect(run.executed, isTrue);
      expect(run.protocolExecuted, isTrue);
      expect(run.figures, hasLength(3));
      expect(run.sectionText, contains('deterministic 10-pillar protocol'));
      expect(runner.calls, 2);
    });

    test('an unavailable interpreter keeps the clean skeleton without failing', () async {
      final runner = _ScriptedRunner([
        const PythonExecutionResult.unavailable('no navigator overlay'),
      ]);
      final run = await const ExperimentsEngine().execute(
        sectionText: '## 9. Experiments\n\nProse only.',
        contract: _contract,
        isEnglish: true,
        runner: runner,
      );
      expect(run.executed, isFalse);
      expect(run.unavailable, isTrue);
      expect(run.note, contains('unavailable'));
      expect(run.sectionText, contains('SEED = 42'));
    });

    test('hypothesis thresholds are parsed from the falsification criterion', () {
      expect(
        engineThreshold('falsified when RMSE gain < 12%'),
        0.12,
      );
      expect(
        engineThreshold('falsified when ELPD gain < 0.03'),
        0.03,
      );
      expect(engineThreshold('falsified when no gain is observed'), 0.05);
    });
  });
}

double engineThreshold(String criterion) => ExperimentsEngine.thresholdFor(
  ResearchHypothesis(
    id: 'H1',
    statement: 'x',
    targetMetric: 'RMSE',
    falsificationCriterion: criterion,
  ),
);
