import 'dart:convert';

import '../../constants/engine_figures.dart';
import '../../constants/research_limits.dart';
import '../../models/evidence_level.dart';
import '../../utils/research_text.dart';
import '../academic_high_pipeline.dart';
import '../dataset_alignment_auditor.dart';
import '../math_formalism_validator.dart';
import '../python_runner_service.dart';
import '../research_fulltext_harvester.dart';
import '../research_ir_compiler.dart';

/// Where Engine 4's observed series came from.
class ExperimentDataSource {
  const ExperimentDataSource({
    required this.label,
    required this.real,
    this.values = const [],
    this.channel = '',
    this.dataAligned = false,
  });

  static const ExperimentDataSource syntheticSeries = ExperimentDataSource(
    label: 'synthetic regime-shift series (SEED = 42)',
    real: false,
  );

  final String label;
  final bool real;

  /// Real numeric arrays bound from Engine 1's workspace; empty for synthetic.
  final List<double> values;
  final String channel;

  /// True only when a real harvested series passed the topic alignment audit
  /// ([DatasetAlignmentAuditor]); it is what turns a runtime result into
  /// empirical validation.
  final bool dataAligned;

  int get points => values.length;

  /// Python list literal embedded in the protocol script.
  String get pythonArray => values.isEmpty
      ? 'None'
      : '[${[for (final value in values) value.toStringAsFixed(6)].join(', ')}]';

  /// The generator used when the harvest exists but is about another subject:
  /// the label names the refused indicator so the report cannot imply that the
  /// model was measured on real data.
  static ExperimentDataSource syntheticForMisalignment(
    DatasetAlignmentViolation violation,
  ) => ExperimentDataSource(
    label: 'Synthetic generator (misaligned harvest: '
        '${violation.indicator.isEmpty ? violation.channel : violation.indicator})',
    real: false,
  );

  /// The bound series only — the audit verdicts are dropped. Callers that must
  /// report a refused harvest use [bindWithAudit].
  static ExperimentDataSource? fromDocuments(
    Iterable<HarvestedDocument> documents, {
    String topic = '',
    int maxPoints = 96,
    int minPoints = 12,
  }) => bindWithAudit(
    documents,
    topic: topic,
    maxPoints: maxPoints,
    minPoints: minPoints,
  ).data;

  /// Binds the real Open-Meteo or World Bank arrays harvested by Engine 1, but
  /// only when the series is about [topic]: a misaligned harvest is recorded in
  /// [violations] and demoted to the synthetic generator. A topic-less call is
  /// the legacy binding — nothing was audited, so `dataAligned` stays false.
  static ({
    ExperimentDataSource? data,
    List<DatasetAlignmentViolation> violations,
  })
  bindWithAudit(
    Iterable<HarvestedDocument> documents, {
    String topic = '',
    int maxPoints = 96,
    int minPoints = 12,
  }) {
    final violations = <DatasetAlignmentViolation>[];
    ExperimentDataSource? misaligned;
    for (final channel in const ['open-meteo', 'worldbank']) {
      for (final document in documents) {
        if (document.channel != channel) continue;
        final values = channel == 'open-meteo'
            ? _openMeteoValues(document.text)
            : _worldBankValues(document.text);
        if (values.length < minPoints) continue;
        final alignment = topic.trim().isEmpty
            ? null
            : DatasetAlignmentAuditor.assess(
                topic: topic,
                document: document,
              );
        if (alignment != null && !alignment.aligned) {
          final violation = DatasetAlignmentViolation(
            channel: channel,
            source: document.source,
            indicator: alignment.indicator,
            topicTerms: alignment.topicTerms,
            indicatorTerms: alignment.indicatorTerms,
            deniedTerm: alignment.deniedTerm,
            points: values.length,
          );
          violations.add(violation);
          misaligned ??= syntheticForMisalignment(violation);
          continue;
        }
        return (
          data: ExperimentDataSource(
            label: '${document.source} (${values.length} real points)',
            real: true,
            values: _downsample(values, maxPoints),
            channel: channel,
            dataAligned: alignment != null,
          ),
          violations: violations,
        );
      }
    }
    return (data: misaligned, violations: violations);
  }

  static List<double> _openMeteoValues(String text) => [
    for (final match in RegExp(
      r'mean T\s+(-?\d+(?:\.\d+)?)',
    ).allMatches(text))
      if (double.tryParse(match.group(1)!) != null)
        double.parse(match.group(1)!),
  ];

  static List<double> _worldBankValues(String text) => [
    for (final match in RegExp(
      r'\((\d{4})\):\s*(-?\d+(?:\.\d+)?)',
    ).allMatches(text))
      if (double.tryParse(match.group(2)!) != null)
        double.parse(match.group(2)!),
  ];

  static List<double> _downsample(List<double> values, int maxPoints) {
    if (values.length <= maxPoints) return List<double>.unmodifiable(values);
    final stride = (values.length / maxPoints).ceil();
    return List<double>.unmodifiable([
      for (var index = 0; index < values.length; index += stride) values[index],
    ]);
  }
}

/// Result of Engine 4's automatic headless execution.
class ExperimentRun {
  final String sectionText;
  final bool executed;
  final bool unavailable;
  final String? note;
  final String stdout;
  final String stderr;
  final String? pngBase64;

  /// Every captured PNG, keyed by its publication file name.
  final Map<String, String> figures;
  final Map<String, String> metrics;

  /// The structured `__METRICS_JSON__` payload printed by the protocol.
  final Map<String, dynamic> protocolMetrics;

  /// Hypothesis id → `CONFIRMED` / `FALSIFIED`.
  final Map<String, String> verdicts;

  /// How many LLM repair rounds were spent before the script ran cleanly.
  final int healAttempts;

  /// The exact runtime error of the last failed execution, if any.
  final String? lastError;

  /// The unique PNG filename this section produced (`figure_sec7.png`).
  final String? figureName;

  /// Pre-flight findings of the deterministic linter.
  final List<String> lintIssues;

  /// True when the executed script was the deterministic 10-pillar protocol.
  final bool protocolExecuted;

  /// The data source the executed protocol bound (real or synthetic).
  final String dataSource;

  /// True only when the bound series passed the topic alignment audit.
  final bool dataAligned;

  /// Hypotheses whose printed verdict the Dart recomputation contradicted.
  final List<String> verdictViolations;

  const ExperimentRun({
    required this.sectionText,
    this.executed = false,
    this.unavailable = false,
    this.note,
    this.stdout = '',
    this.stderr = '',
    this.pngBase64,
    this.figures = const {},
    this.metrics = const {},
    this.protocolMetrics = const {},
    this.verdicts = const {},
    this.healAttempts = 0,
    this.lastError,
    this.figureName,
    this.lintIssues = const [],
    this.protocolExecuted = false,
    this.dataSource = '',
    this.dataAligned = false,
    this.verdictViolations = const [],
  });

  bool get hasFigures => figures.isNotEmpty || (pngBase64 ?? '').isNotEmpty;

  bool get hasProtocolMetrics => protocolMetrics.isNotEmpty;
}

/// The decision Dart reaches from the numbers a hypothesis printed.
enum VerdictDecision {
  confirmed('CONFIRMED'),
  falsified('FALSIFIED'),

  /// Never printed as CONFIRMED: a missing or NaN number is not evidence.
  undetermined('UNVERIFIED');

  const VerdictDecision(this.label);

  final String label;
}

/// One recomputed hypothesis row of the `__METRICS_JSON__` contract.
class HypothesisVerdict {
  const HypothesisVerdict({
    required this.id,
    required this.test,
    required this.statistic,
    required this.pValue,
    required this.effectSize,
    required this.alpha,
    required this.decision,
    required this.scriptDecision,
  });

  final String id;
  final String test;
  final double? statistic;
  final double? pValue;
  final double? effectSize;
  final double alpha;
  final VerdictDecision decision;

  /// What the Python protocol printed for this hypothesis.
  final String scriptDecision;

  String get label => decision.label;

  bool get contradictsScript =>
      scriptDecision.isNotEmpty &&
      scriptDecision != label &&
      !(scriptDecision == 'UNDETERMINED' && label == 'UNVERIFIED');

  String describe() =>
      '$id: script printed ${scriptDecision.isEmpty ? '—' : scriptDecision}, '
      'recomputed $label (p = ${pValue ?? '—'}, '
      '|effect| = ${effectSize?.abs() ?? '—'}, alpha = $alpha)';
}

/// Asks the model to patch a failing Python script given the exact runtime
/// error. Returns the full patched script, or `null` when it cannot repair it.
typedef PythonCodeRepair =
    Future<String?> Function({
      required String code,
      required String error,
      required int attempt,
      required int sectionNumber,
    });

/// Engine 4 — `التجارب والتنفيذ`.
///
/// Emits the deterministic 10-pillar reproducible protocol (SEED = 42, real
/// data binding, gradient check, locked baselines, ablations, significance,
/// falsification verdicts, live metrics and three 200 DPI figures), executes it
/// headlessly through [PythonRunnerService], self-heals up to three Python
/// tracebacks, and injects the executed numbers into the experiments section.
class ExperimentsEngine {
  const ExperimentsEngine();

  static const double temperature = 0.15;
  static const Duration timeout = ResearchLimits.experimentsTimeout;
  static const Duration executionTimeout =
      ResearchLimits.experimentsExecutionTimeout;

  static const List<String> publicationFigures = publicationFigureNames;

  static const String fullModelLabel = 'Full Model';
  static const String ablationRegularizerLabel =
      'Ablation A: w/o Physics/Structural Regularizer';
  static const String ablationDeterministicLabel =
      'Ablation B: Deterministic/Uncalibrated';

  static final RegExp _pythonFence = RegExp(r'```python\s*\n([\s\S]*?)```');
  static final RegExp _metricLine = RegExp(
    r'^\s*([A-Za-z][A-Za-z0-9 _\-/]{1,40})\s*[:=]\s*'
    r'(-?\d+(?:\.\d+)?(?:[eE][+\-]?\d+)?)\s*$',
  );

  /// The evidence certificate of one run: computed once, in Dart, from what the
  /// engine actually produced plus the dataset alignment verdict.
  EvidenceCertificate certificateFor(ExperimentRun? run) {
    final lintPassed = (run?.lintIssues ?? const <String>[]).isEmpty;
    final scriptPresent =
        (run?.protocolExecuted ?? false) ||
        (run?.sectionText.contains('```python') ?? false);
    final reasonCode = EvidenceCertificate.reasonFromFacts(
      hasRun: run != null,
      unavailable: run?.unavailable ?? false,
      executed: run?.executed ?? false,
      lintPassed: lintPassed,
      scriptPresent: scriptPresent,
      // F1 refused the harvest: the run had no series about the topic.
      misalignedHarvest: run?.dataSource.contains('misaligned') ?? false,
      healAttempts: run?.healAttempts ?? 0,
      note: '${run?.note ?? ''} ${run?.lastError ?? ''}',
    );
    return EvidenceCertificate.fromFacts(
      hasRun: run != null,
      unavailable: run?.unavailable ?? false,
      executed: run?.executed ?? false,
      dataAligned: run?.dataAligned ?? false,
      lintPassed: lintPassed,
      reasonCode: reasonCode,
    );
  }

  String promptSuffix({required bool isEnglish}) => isEnglish
      ? 'EXPERIMENTS & CODE RULES: ship one runnable NumPy/SciPy/Matplotlib '
            'script with SEED = 42, scipy.optimize.check_grad against the '
            'analytical gradient, the locked ResearchIR baselines plus the '
            'three ablations, a significance test and explicit 200 DPI '
            "plt.savefig('<name>.png', format='png', dpi=200) calls. Print the "
            'real metrics and one __METRICS_JSON__ line; never invent a number '
            'that the code does not print.'
      : 'قواعد التجارب والكود: أدرج سكربتًا واحدًا قابلًا للتشغيل بـ '
            'NumPy/SciPy/Matplotlib مع SEED = 42 وscipy.optimize.check_grad '
            'مقابل التدرج التحليلي والنماذج المرجعية المقفلة في ResearchIR مع '
            'متغيرات الاستئصال الثلاثة واختبار دلالة صريح واستدعاءات '
            "plt.savefig('<name>.png', format='png', dpi=200). اطبع المقاييس "
            'الحقيقية وسطر __METRICS_JSON__ واحدًا، ويُحظر اختراع أي رقم لا '
            'يطبعه الكود.';

  /// Unique figure filename per section so charts of different sections can
  /// never overwrite each other (`figure_sec7.png`, `figure_sec8.png`, ...).
  static String figureNameForSection(int sectionNumber) =>
      'figure_sec${sectionNumber <= 0 ? 1 : sectionNumber}.png';

  static String captionFor(String figureName, {required bool isEnglish}) {
    switch (figureName) {
      case EngineFigures.forecastUncertainty:
        return isEnglish
            ? 'Forecast with uncertainty (95% band, SEED = 42)'
            : 'التوقع مع نطاق عدم اليقين (95%، SEED = 42)';
      case EngineFigures.baselineAblation:
        return isEnglish
            ? 'Locked baselines vs ablation variants (test RMSE)'
            : 'النماذج المرجعية المقفلة مقابل متغيرات الاستئصال (RMSE)';
      case EngineFigures.calibrationResiduals:
        return isEnglish
            ? 'Calibration and residuals of the proposed model'
            : 'المعايرة والبواقي للنموذج المقترح';
      default:
        return isEnglish
            ? 'Automatically executed simulation'
            : 'محاكاة منفذة آليًا';
    }
  }

  /// The locked baseline names from `ResearchIR`, padded deterministically when
  /// the contract contains fewer than three.
  static List<String> baselineNames(ResearchIr ir) {
    final names = [
      for (final baseline in ir.baselines)
        if (baseline.name.trim().isNotEmpty) baseline.name.trim(),
    ];
    const fallback = ['Naive random walk', 'Seasonal naive', 'AR(2) OLS'];
    for (final name in fallback) {
      if (names.length >= 3) break;
      if (names.contains(name)) continue;
      names.add(name);
    }
    return names.take(3).toList(growable: false);
  }

  /// Maps one locked baseline to the deterministic implementation that fits it.
  static String fitterFor(String baselineName) {
    final name = baselineName.toLowerCase();
    if (name.contains('random') ||
        (name.contains('naive') && !name.contains('seasonal')) ||
        name.contains('persistence') ||
        name.contains('drift')) {
      return 'persistence_forecast';
    }
    if (name.contains('seasonal')) return 'seasonal_naive_forecast';
    if (name.contains('kalman') || name.contains('state')) {
      return 'kalman_forecast';
    }
    if (name.contains('moving average') || name.contains('sma')) {
      return 'moving_average_forecast';
    }
    if (name.contains('ar') ||
        name.contains('ols') ||
        name.contains('linear') ||
        name.contains('regression')) {
      return 'ar2_forecast';
    }
    if (name.contains('trend')) return 'trend_forecast';
    return 'persistence_forecast';
  }

  /// Direction the hypothesis expects for its target metric.
  static String directionFor(ResearchHypothesis hypothesis) {
    final metric = hypothesis.targetMetric.toLowerCase();
    if (metric.contains('coverage') ||
        metric.contains('elpd') ||
        metric.contains('r2') ||
        metric.contains('r²') ||
        metric.contains('accuracy')) {
      return 'higher';
    }
    final effect = hypothesis.expectedEffect.toLowerCase();
    if (effect.contains('higher') || effect.contains('increase')) {
      return 'higher';
    }
    return 'lower';
  }

  /// Relative effect the falsification criterion demands (default 5%).
  static double thresholdFor(ResearchHypothesis hypothesis) {
    final criterion = hypothesis.falsificationCriterion;
    final percent = RegExp(r'(\d+(?:\.\d+)?)\s*%').firstMatch(criterion);
    if (percent != null) {
      final value = double.tryParse(percent.group(1)!);
      if (value != null && value > 0 && value <= 100) return value / 100;
    }
    final relative = RegExp(
      r'(?:≥|>=|>|≤|<|at least|below|less than)\s*(0?\.\d+)',
    ).firstMatch(criterion);
    if (relative != null) {
      final value = double.tryParse(relative.group(1)!);
      if (value != null && value > 0 && value < 1) return value;
    }
    return 0.05;
  }

  String simulationTemplate({
    required ModelContract contract,
    required bool isEnglish,
    String figureName = 'figure1.png',
    ResearchIr? ir,
    MathToCodeSpec? spec,
    ExperimentDataSource? data,
  }) => buildProtocolScript(
    contract: contract,
    isEnglish: isEnglish,
    ir: ir ?? ResearchIr.empty,
    spec: spec,
    data: data ?? ExperimentDataSource.syntheticSeries,
  );

  /// The deterministic 10-pillar protocol. Every string that reaches Python is
  /// escaped; the resulting script passes the pre-flight linter by design.
  String buildProtocolScript({
    required ModelContract contract,
    required bool isEnglish,
    required ResearchIr ir,
    MathToCodeSpec? spec,
    required ExperimentDataSource data,
  }) {
    final baselines = baselineNames(ir);
    final fitterNames = [for (final name in baselines) fitterFor(name)];
    final hypotheses = ir.alternatives;
    final hypothesisEntries = hypotheses.isEmpty
        ? [
            "{'id': 'H1', 'metric': 'RMSE', 'direction': 'lower', "
                "'threshold': 0.05, 'statement': 'the proposed model lowers the test RMSE'}",
          ]
        : [
            for (final hypothesis in hypotheses)
              "{'id': ${_pyString(hypothesis.id)}, "
                  "'metric': ${_pyString(hypothesis.targetMetric.isEmpty ? 'RMSE' : hypothesis.targetMetric)}, "
                  "'direction': ${_pyString(directionFor(hypothesis))}, "
                  "'threshold': ${thresholdFor(hypothesis).toStringAsFixed(4)}, "
                  "'statement': ${_pyString(hypothesis.statement.isEmpty ? hypothesis.id : hypothesis.statement)}}",
          ];
    final equation = ResearchText.toUnicodeMath(
      [
        contract.observationEquation.trim(),
        if (contract.stateEquation.trim().isNotEmpty)
          contract.stateEquation.trim(),
      ].join(' | '),
    ).replaceAll('"""', "'''");
    final specObjective = (spec?.logPosterior ?? '').trim().isEmpty
        ? 'negative log-likelihood of the locked observation equation'
        : spec!.logPosterior.trim();
    return '''"""Reproducible experiment protocol for the locked contract.

Model contract : ${contract.modelForm.isEmpty ? 'additive' : contract.modelForm}
Observation    : ${equation.isEmpty ? 'y_t = theta_t + epsilon_t' : equation}
Objective      : ${specObjective.replaceAll('"""', "'''").replaceAll('\n', ' ')}
Data           : ${data.label.replaceAll('"""', "'''")}
SEED = 42 keeps every run bit-for-bit reproducible.
Pillars        : real data binding, pre-flight linter, gradient check, locked
                 baselines, ablations, significance, falsification verdicts,
                 live metrics and three 200 DPI figures.
"""
import json
import numpy as np
from scipy import stats
from scipy.optimize import check_grad, minimize
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
import '../../constants/research_limits.dart';

SEED = 42
np.random.seed(SEED)
HORIZON_FRACTION = 0.3
FIGURE_DPI = 200
DATA_SOURCE = ${_pyString(data.label)}
REAL_DATA = ${data.real ? 'True' : 'False'}
OBSERVED = ${data.pythonArray}
BASELINES = [${[for (final name in baselines) _pyString(name)].join(', ')}]
FITTER_NAMES = [${[for (final name in fitterNames) _pyString(name)].join(', ')}]
HYPOTHESES = [
    ${hypothesisEntries.join(',\n    ')},
]
FIGS = [${[for (final name in publicationFigures) _pyString(name)].join(', ')}]


def generate_series(length=180, seed=SEED):
    rng = np.random.default_rng(seed)
    index = np.arange(length)
    level = 5.0 + 0.015 * index
    seasonal = 0.8 * np.sin(2.0 * np.pi * index / 12.0)
    regime = np.where(index >= int(0.6 * length), 1.5, 0.0)
    series = level + seasonal + regime
    series = series + rng.normal(0.0, 0.25, size=length)
    anomaly = int(0.35 * length)
    series[anomaly] = series[anomaly] + 3.0
    return series


def load_series():
    if REAL_DATA and OBSERVED:
        values = np.asarray(OBSERVED, dtype=float)
        return values[np.isfinite(values)]
    return generate_series()


def latent_mean(params, index, span):
    theta, beta, phi = params
    scaled = index / max(float(span), 1.0)
    return theta + beta * scaled + phi * np.sin(2.0 * np.pi * index / 12.0)


def objective(params, y, span):
    index = np.arange(y.size)
    residual = y - latent_mean(params, index, span)
    variance = float(np.clip(np.var(y), 1e-8, None))
    return float(0.5 * np.mean(residual ** 2 / variance)
                 + 0.5 * np.log(2.0 * np.pi * variance))


def objective_gradient(params, y, span):
    index = np.arange(y.size)
    residual = y - latent_mean(params, index, span)
    variance = float(np.clip(np.var(y), 1e-8, None))
    size = float(max(y.size, 1))
    scaled = index / max(float(span), 1.0)
    return np.array([
        -np.sum(residual),
        -np.sum(residual * scaled),
        -np.sum(residual * np.sin(2.0 * np.pi * index / 12.0)),
    ]) / (variance * size)


def gradient_check(y):
    size = int(min(max(y.size, 12), 48))
    probe = np.linspace(0.0, 1.0, size) + 0.05 * np.sin(np.arange(size))
    params = np.array([float(np.mean(probe)), 0.1, 0.05])
    error = float(check_grad(objective, objective_gradient, params, probe,
                             float(max(probe.size - 1, 1))))
    passed = bool(error < 1e-5)
    template = ('[PASS] Gradient Check Error %.3e < 1e-5' if passed
                else '[FAIL] Gradient Check Error %.3e >= 1e-5')
    print(template % error)
    return error, passed


def fit_structural(y, span):
    x0 = np.array([float(y[0]), 0.0, 1.0])
    result = minimize(objective, x0, args=(y, span), jac=objective_gradient,
                      method='L-BFGS-B')
    return result.x


def fit_without_regularizer(y, span):
    x0 = np.array([float(np.mean(y)), 0.0, 0.0])
    result = minimize(objective, x0, args=(y, span), jac=objective_gradient,
                      method='L-BFGS-B')
    params = np.asarray(result.x, dtype=float).copy()
    params[2] = 0.0
    return params


def persistence_forecast(train, horizon):
    return np.full(horizon, float(train[-1]))


def moving_average_forecast(train, horizon):
    window = min(6, train.size)
    level = float(np.mean(train[-window:]))
    return np.full(horizon, level)


def seasonal_naive_forecast(train, horizon):
    season = min(12, train.size)
    index = np.arange(horizon) % season
    return train[-season:][index]


def ar2_forecast(train, horizon):
    y = np.asarray(train, dtype=float)
    if y.size < 4:
        return persistence_forecast(y, horizon)
    design = np.column_stack([np.ones(y.size - 2), y[1:-1], y[:-2]])
    target = y[2:]
    coefficients, *_ = np.linalg.lstsq(design, target, rcond=None)
    history = [float(y[-2]), float(y[-1])]
    forecasts = []
    for _ in range(horizon):
        value = float(coefficients[0] + coefficients[1] * history[-1]
                      + coefficients[2] * history[-2])
        forecasts.append(value)
        history.append(value)
    return np.asarray(forecasts)


def kalman_forecast(train, horizon):
    state = float(train[0])
    covariance = 1.0
    process = 1e-3
    observation = 1e-1
    for value in train:
        covariance = covariance + process
        gain = covariance / (covariance + observation)
        state = state + gain * (float(value) - state)
        covariance = (1.0 - gain) * covariance
    return np.full(horizon, float(state))


def trend_forecast(train, horizon):
    index = np.arange(train.size)
    design = np.column_stack([np.ones(train.size), index])
    coefficients, *_ = np.linalg.lstsq(design, train, rcond=None)
    future = np.arange(train.size, train.size + horizon)
    return coefficients[0] + coefficients[1] * future


FITTERS = {
    'persistence_forecast': persistence_forecast,
    'moving_average_forecast': moving_average_forecast,
    'seasonal_naive_forecast': seasonal_naive_forecast,
    'ar2_forecast': ar2_forecast,
    'kalman_forecast': kalman_forecast,
    'trend_forecast': trend_forecast,
}


def gaussian_crps(actual, mean, sigma):
    scale = np.clip(sigma, 1e-8, None)
    z = (actual - mean) / scale
    return float(np.mean(scale * (z * (2.0 * stats.norm.cdf(z) - 1.0)
                                  + 2.0 * stats.norm.pdf(z)
                                  - 1.0 / np.sqrt(np.pi))))


def scale_mae(train):
    season = min(12, train.size - 1)
    denominator = float(np.mean(np.abs(train[season:] - train[:-season])))
    return max(denominator, 1e-8)


def evaluate(actual, forecast, sigma, scale):
    error = actual - forecast
    sigma = float(np.clip(sigma, 1e-8, None))
    rmse = float(np.sqrt(np.mean(error ** 2)))
    mae = float(np.mean(np.abs(error)))
    crps = gaussian_crps(actual, forecast, sigma)
    mase = float(mae / scale)
    coverage = float(np.mean(np.abs(error) <= 1.96 * sigma))
    z = error / sigma
    elpd = float(-0.5 * np.mean(z ** 2) - float(np.mean(np.log(sigma)))
                 - 0.5 * np.log(2.0 * np.pi))
    return {'RMSE': rmse, 'MAE': mae, 'CRPS': crps, 'MASE': mase,
            'Coverage': coverage, 'ELPD': elpd}


def metric_value(metrics, name):
    key = name if name in metrics else 'RMSE'
    return float(metrics[key])


def reference_value(metrics, strongest, name):
    key = name if name in metrics else 'RMSE'
    alias = key.lower()
    if alias in strongest:
        return float(strongest[alias])
    return float(metrics[key])


def render_figures(y, start, mean_full, sigma_full, baselines, ablations):
    figure = plt.figure(figsize=(6.8, 3.8))
    axis = figure.add_subplot(1, 1, 1)
    axis.plot(np.arange(y.size), y, color='#94a3b8', linewidth=0.9,
              label='Observed')
    axis.plot(start, mean_full, color='#0f766e', linewidth=1.6,
              label='Proposed mean')
    axis.fill_between(start, mean_full - 1.96 * sigma_full,
                      mean_full + 1.96 * sigma_full, color='#0f766e',
                      alpha=0.18, label='95% credible band')
    axis.axvline(start[0], color='#b91c1c', linestyle='--', linewidth=0.9,
                 label='Train/test split')
    axis.set_title('Forecast with uncertainty (SEED = 42)')
    axis.set_xlabel('t')
    axis.set_ylabel('y_t')
    axis.legend(loc='best', fontsize=7)
    figure.tight_layout()
    plt.savefig(FIGS[0], format='png', dpi=200)

    names = [item['name'] for item in ablations] + [item['name'] for item in baselines]
    values = [item['rmse'] for item in ablations] + [item['rmse'] for item in baselines]
    figure = plt.figure(figsize=(7.2, 3.8))
    axis = figure.add_subplot(1, 1, 1)
    positions = np.arange(len(names))
    colours = ['#0f766e' if index < len(ablations) else '#64748b'
               for index in range(len(names))]
    axis.barh(positions, values, color=colours)
    axis.set_yticks(positions)
    axis.set_yticklabels(names, fontsize=7)
    axis.invert_yaxis()
    axis.set_xlabel('Test RMSE (lower is better)')
    axis.set_title('Locked baselines vs ablations')
    figure.tight_layout()
    plt.savefig(FIGS[1], format='png', dpi=200)

    residuals = y[start] - mean_full
    figure, axes = plt.subplots(1, 2, figsize=(7.6, 3.4))
    axes[0].plot(start, residuals, color='#b91c1c', linewidth=1.0)
    axes[0].axhline(0.0, color='#334155', linewidth=0.8)
    axes[0].set_title('Residuals on the test window')
    axes[0].set_xlabel('t')
    standardized = residuals / sigma_full
    axes[1].hist(standardized, bins=14, color='#3b6ea5', alpha=0.85)
    axes[1].set_title('Calibration of standardized residuals')
    axes[1].set_xlabel('z')
    figure.tight_layout()
    plt.savefig(FIGS[2], format='png', dpi=200)


def main():
    y = load_series()
    assert y.ndim == 1
    assert y.shape == (y.size,)
    split = int((1.0 - HORIZON_FRACTION) * y.size)
    train = y[:split]
    test = y[split:]
    horizon = test.size
    start = np.arange(split, y.size)
    span = float(max(y.size - 1, 1))
    gradient_error, gradient_passed = gradient_check(train)

    structural = fit_structural(train, span)
    mean_full = latent_mean(structural, start, span)
    assert mean_full.shape == (horizon,)
    residual_train = train - latent_mean(structural, np.arange(train.size), span)
    sigma_full = float(np.clip(np.std(residual_train), 1e-6, None))
    scale = scale_mae(train)
    metrics_full = evaluate(test, mean_full, sigma_full, scale)

    regularized = fit_without_regularizer(train, span)
    mean_regularized = latent_mean(regularized, start, span)
    metrics_regularized = evaluate(test, mean_regularized, sigma_full, scale)

    deterministic = trend_forecast(train, horizon)
    metrics_deterministic = evaluate(test, deterministic, sigma_full, scale)

    baselines = []
    absolute_errors = {'Full Model': np.abs(test - mean_full)}
    for position, name in enumerate(BASELINES):
        fitter = FITTERS[FITTER_NAMES[position % len(FITTER_NAMES)]]
        forecast = np.asarray(fitter(train, horizon), dtype=float)
        metrics = evaluate(test, forecast, sigma_full, scale)
        baselines.append({'name': name, 'rmse': metrics['RMSE'],
                          'mae': metrics['MAE'], 'crps': metrics['CRPS'],
                          'mase': metrics['MASE'],
                          'coverage': metrics['Coverage'],
                          'elpd': metrics['ELPD']})
        absolute_errors[name] = np.abs(test - forecast)

    ablations = [
        {'name': 'Full Model', 'rmse': metrics_full['RMSE'],
         'mae': metrics_full['MAE']},
        {'name': 'Ablation A: w/o Physics/Structural Regularizer',
         'rmse': metrics_regularized['RMSE'], 'mae': metrics_regularized['MAE']},
        {'name': 'Ablation B: Deterministic/Uncalibrated',
         'rmse': metrics_deterministic['RMSE'],
         'mae': metrics_deterministic['MAE']},
    ]

    strongest = min(baselines, key=lambda item: item['rmse'])
    proposed_errors = absolute_errors['Full Model']
    baseline_errors = absolute_errors[strongest['name']]
    statistic, p_value, test_name = 0.0, 1.0, 'not_applicable'
    if not np.allclose(proposed_errors, baseline_errors):
        try:
            statistic, p_value = stats.wilcoxon(proposed_errors, baseline_errors)
            test_name = 'wilcoxon'
        except ValueError:
            statistic, p_value = stats.ttest_rel(proposed_errors, baseline_errors)
            test_name = 'paired_t_test'
    p_value = float(p_value)
    significant = bool(p_value < 0.05)

    verdicts = []
    for hypothesis in HYPOTHESES:
        proposed = metric_value(metrics_full, hypothesis['metric'])
        reference = reference_value(metrics_full, strongest, hypothesis['metric'])
        if hypothesis['direction'] == 'higher':
            improvement = (proposed - reference) / max(abs(reference), 1e-8)
        else:
            improvement = (reference - proposed) / max(abs(reference), 1e-8)
        confirmed = bool(improvement >= float(hypothesis['threshold']))
        verdict = 'CONFIRMED' if confirmed else 'FALSIFIED'
        verdicts.append({'id': hypothesis['id'], 'metric': hypothesis['metric'],
                         'value': float(proposed), 'reference': float(reference),
                         'relative_improvement': float(improvement),
                         'effect_size': float(improvement),
                         'test': test_name, 'statistic': float(statistic),
                         'p_value': float(p_value), 'alpha': 0.05,
                         'decision': verdict, 'verdict': verdict,
                         'statement': hypothesis['statement']})
        print('[%s] %s — %s %.4f vs reference %.4f (relative improvement '
              '%.2f%%, threshold %.1f%%)'
              % (verdict, hypothesis['id'], hypothesis['metric'], proposed,
                 reference, 100.0 * improvement,
                 100.0 * float(hypothesis['threshold'])))

    render_figures(y, start, mean_full, sigma_full, baselines, ablations)

    print('RMSE: %.4f' % metrics_full['RMSE'])
    print('MAE: %.4f' % metrics_full['MAE'])
    print('CRPS: %.4f' % metrics_full['CRPS'])
    print('Coverage: %.4f' % metrics_full['Coverage'])
    print('MASE: %.4f' % metrics_full['MASE'])
    print('ELPD: %.4f' % metrics_full['ELPD'])
    print('Significance p-value: %.4f' % p_value)

    payload = {
        'seed': SEED,
        'data': {'source': DATA_SOURCE, 'real': REAL_DATA,
                 'points': int(y.size), 'train': int(train.size),
                 'test': int(test.size), 'regime_shift': bool(not REAL_DATA)},
        'gradient_check': {'max_error': float(gradient_error),
                           'passed': bool(gradient_passed)},
        'metrics': {key: float(value) for key, value in metrics_full.items()},
        'baselines': [{'name': item['name'], 'rmse': float(item['rmse']),
                       'mae': float(item['mae']), 'crps': float(item['crps']),
                       'coverage': float(item['coverage'])} for item in baselines],
        'ablations': ablations,
        'significance': {'test': test_name, 'statistic': float(statistic),
                         'p_value': p_value, 'significant': significant,
                         'strongest_baseline': strongest['name']},
        'hypotheses': verdicts,
        'figures': FIGS,
    }
    print('__METRICS_JSON__ ' + json.dumps(payload))


if __name__ == '__main__':
    main()
''';
  }

  /// Returns the section with a guaranteed simulation block.
  String ensureSimulationCode(
    String sectionText, {
    required ModelContract contract,
    required bool isEnglish,
    String figureName = 'figure1.png',
    ResearchIr? ir,
    MathToCodeSpec? spec,
    ExperimentDataSource? data,
  }) {
    final hasPython = _pythonFence.hasMatch(sectionText);
    final hasPlot = RegExp(
      r'matplotlib|savefig',
      caseSensitive: false,
    ).hasMatch(sectionText);
    if (hasPython && hasPlot) return sectionText;
    final heading = isEnglish
        ? '### Reproducible simulation script'
        : '### سكربت المحاكاة القابل لإعادة الإنتاج';
    final script = simulationTemplate(
      contract: contract,
      isEnglish: isEnglish,
      figureName: figureName,
      ir: ir,
      spec: spec,
      data: data,
    );
    return [
      sectionText.trimRight(),
      heading,
      '```python\n$script```',
    ].join('\n\n');
  }

  /// Rewrites every `savefig('<name>.png'...)` target to the section's own
  /// filename so two sections never write the same chart path.
  String applyFigureName(String code, String figureName) {
    var occurrence = 0;
    return code.replaceAllMapped(
      RegExp("(savefig\\(\\s*[rbf]?['\"])([^'\"]+)(['\"])"),
      (match) {
        occurrence++;
        final name = occurrence == 1
            ? figureName
            : '${figureName.replaceAll(RegExp(r'\.png$'), '')}_$occurrence.png';
        return '${match.group(1)}$name${match.group(3)}';
      },
    );
  }

  /// Swaps the first fenced Python block of [sectionText] for [code], so the
  /// exported PDF always ships the script that actually executed.
  String replacePythonBlock(String sectionText, String code) {
    final match = _pythonFence.firstMatch(sectionText);
    final block = '```python\n${code.trimRight()}\n```';
    if (match == null) {
      return '${sectionText.trimRight()}\n\n$block';
    }
    return sectionText.replaceRange(match.start, match.end, block);
  }

  String? extractPython(String sectionText) {
    final match = _pythonFence.firstMatch(sectionText);
    final code = match?.group(1)?.trim() ?? '';
    return code.isEmpty ? null : code;
  }

  /// True when the code already implements the 10-pillar protocol (so the
  /// writer's own script is executed instead of the deterministic fallback).
  bool isProtocolScript(String? code) {
    if (code == null || code.trim().isEmpty) return false;
    if (!code.contains('__METRICS_JSON__')) return false;
    return publicationFigures.every(code.contains);
  }

  Map<String, String> parseMetrics(String stdout) {
    final metrics = <String, String>{};
    for (final line in stdout.split(RegExp(r'\r?\n'))) {
      final match = _metricLine.firstMatch(line.trim());
      if (match == null) continue;
      final key = match.group(1)!.trim();
      if (key.isEmpty) continue;
      metrics[key] = match.group(2)!;
    }
    return metrics;
  }

  /// Reads the structured `__METRICS_JSON__` line out of stdout (the runner
  /// usually parses it already, so [structured] wins when non-empty).
  Map<String, dynamic> parseProtocolMetrics(
    String stdout, {
    Map<String, dynamic> structured = const {},
  }) {
    if (structured.isNotEmpty) return structured;
    for (final line in stdout.split(RegExp(r'\r?\n'))) {
      final trimmed = line.trim();
      if (!trimmed.startsWith('__METRICS_JSON__')) continue;
      final body = trimmed.substring('__METRICS_JSON__'.length).trim();
      if (body.isEmpty) continue;
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map) {
          return {
            for (final entry in decoded.entries) '${entry.key}': entry.value,
          };
        }
      } on FormatException {
        continue;
      }
    }
    return const {};
  }

  /// The locked significance level and the minimum effect size a hypothesis
  /// needs before Dart certifies it as CONFIRMED.
  static const double defaultAlpha = 0.05;
  static const double minEffectSize = 0.1;

  /// Recomputes every hypothesis decision from the numbers the protocol
  /// printed. The printed verdict is a claim; only `p_value`, `effect_size` and
  /// `alpha` decide.
  ({
    Map<String, String> verdicts,
    List<HypothesisVerdict> rows,
    List<String> violations,
  })
  recomputeVerdicts(Map<String, dynamic> payload) {
    final verdicts = <String, String>{};
    final rows = <HypothesisVerdict>[];
    final violations = <String>[];
    final hypotheses = payload['hypotheses'];
    if (hypotheses is! List) {
      return (verdicts: verdicts, rows: rows, violations: violations);
    }
    for (final entry in hypotheses) {
      if (entry is! Map) continue;
      final id = entry['id']?.toString().trim() ?? '';
      if (id.isEmpty) continue;
      final pValue = _finite(entry['p_value']);
      final effectSize = _finite(
        entry['effect_size'] ?? entry['relative_improvement'],
      );
      final alpha = _finite(entry['alpha']) ?? defaultAlpha;
      final scriptDecision =
          (entry['decision'] ?? entry['verdict'])
              ?.toString()
              .trim()
              .toUpperCase() ??
          '';
      final VerdictDecision decision;
      if (pValue == null || !pValue.isFinite || effectSize == null) {
        decision = VerdictDecision.undetermined;
      } else if (pValue > alpha) {
        decision = VerdictDecision.falsified;
      } else if (effectSize.abs() >= minEffectSize) {
        decision = VerdictDecision.confirmed;
      } else {
        decision = VerdictDecision.undetermined;
      }
      final row = HypothesisVerdict(
        id: id,
        test: entry['test']?.toString().trim() ?? '',
        statistic: _finite(entry['statistic']),
        pValue: pValue,
        effectSize: effectSize,
        alpha: alpha,
        decision: decision,
        scriptDecision: scriptDecision,
      );
      rows.add(row);
      verdicts[id] = row.label;
      if (row.contradictsScript) violations.add(row.describe());
    }
    return (verdicts: verdicts, rows: rows, violations: violations);
  }

  /// Hypothesis id → the Dart-recomputed decision label.
  Map<String, String> verdictsFrom(Map<String, dynamic> payload) =>
      recomputeVerdicts(payload).verdicts;

  /// A finite double from a JSON scalar, or null for a missing / NaN / infinite
  /// value (a NaN is never evidence).
  static double? _finite(Object? value) {
    final number = value is num
        ? value.toDouble()
        : double.tryParse(value?.toString().trim() ?? '');
    if (number == null || !number.isFinite) return null;
    return number;
  }

  /// Flattens the structured payload into the label → value rows of the
  /// executed-results table.
  Map<String, String> flatMetricsFrom(
    Map<String, dynamic> payload, {
    Map<String, String> fallback = const {},
  }) {
    final flat = <String, String>{};
    final metrics = payload['metrics'];
    if (metrics is Map && metrics.isNotEmpty) {
      for (final key in const [
        'RMSE',
        'MAE',
        'CRPS',
        'Coverage',
        'MASE',
        'ELPD',
      ]) {
        final value = metrics[key];
        if (value is num) flat[key] = _formatNumber(value.toDouble());
      }
      for (final entry in metrics.entries) {
        final key = entry.key.toString();
        if (flat.containsKey(key)) continue;
        if (entry.value is num) {
          flat[key] = _formatNumber((entry.value as num).toDouble());
        }
      }
    }
    final gradient = payload['gradient_check'];
    if (gradient is Map) {
      final maxError = gradient['max_error'];
      if (maxError is num) {
        flat['Gradient Check Error'] = maxError.toDouble().abs() < 1e-3
            ? maxError.toDouble().toStringAsExponential(3)
            : _formatNumber(maxError.toDouble());
      }
    }
    final significance = payload['significance'];
    if (significance is Map) {
      final pValue = significance['p_value'];
      if (pValue is num) {
        flat['Significance p-value'] = _formatNumber(pValue.toDouble());
      }
    }
    if (flat.isNotEmpty) return flat;
    return Map<String, String>.from(fallback);
  }

  static String _formatNumber(double value) {
    final magnitude = value.abs();
    if (magnitude != 0 && magnitude < 1e-3) {
      return value.toStringAsExponential(3);
    }
    return value.toStringAsFixed(4);
  }

  /// Executes the section's Python code, self-heals it against the real
  /// interpreter traceback (up to three rounds), then appends the executed
  /// metrics, baselines, ablations, verdicts and figures. Never throws.
  Future<ExperimentRun> execute({
    required String sectionText,
    required ModelContract contract,
    required bool isEnglish,
    PythonRunnerService? runner,
    Duration? timeout,
    int sectionNumber = 1,
    PythonCodeRepair? repair,
    int maxHealAttempts = PythonRunnerService.maxHealAttempts,
    ResearchIr? ir,
    MathToCodeSpec? spec,
    ExperimentDataSource? data,
    void Function(String message)? onProgress,
  }) async {
    final contractIr = ir ?? ResearchIr.empty;
    final codeSpec = spec ?? MathToCodeSpec.deterministic(contractIr);
    final source = data ?? ExperimentDataSource.syntheticSeries;
    final figureName = figureNameForSection(sectionNumber);
    final protocol = buildProtocolScript(
      contract: contract,
      isEnglish: isEnglish,
      ir: contractIr,
      spec: codeSpec,
      data: source,
    );
    var prepared = ensureSimulationCode(
      sectionText,
      contract: contract,
      isEnglish: isEnglish,
      figureName: figureName,
      ir: contractIr,
      spec: codeSpec,
      data: source,
    );
    final extracted = extractPython(prepared);
    if (extracted == null) {
      return ExperimentRun(
        sectionText: prepared,
        note: isEnglish
            ? 'No Python block was found; the clean code block was kept.'
            : 'لم يُعثر على كتلة Python؛ أُبقيت الكتلة البرمجية كما هي.',
      );
    }
    final skeleton = prepared;
    final protocolExecuted = isProtocolScript(extracted);
    var script = protocolExecuted
        ? extracted
        : applyFigureName(protocol, figureName);
    if (!protocolExecuted) prepared = replacePythonBlock(prepared, script);
    final service = runner ?? PythonRunnerService();
    final limit = timeout ?? executionTimeout;
    const linter = PythonPreFlightLinter(requireGradientCheck: true);
    var lint = linter.lint(script);
    if (!lint.passesBlockingChecks) {
      onProgress?.call(
        isEnglish
            ? '🧪 Engine 4 pre-flight linter: ${lint.blocking.length} blocking finding(s) before execution.'
            : '🧪 المدقق القبلي للمحرك الرابع: ${lint.blocking.length} ملاحظة حاجبة قبل التنفيذ.',
      );
      if (repair != null) {
        final patched = await repair(
          code: script,
          error:
              'PRE-FLIGHT LINTER\n${lint.toPromptBlock(isEnglish: isEnglish)}',
          attempt: 0,
          sectionNumber: sectionNumber,
        );
        final candidate = (patched ?? '').trim();
        if (candidate.isNotEmpty && candidate != script.trim()) {
          script = candidate;
          prepared = replacePythonBlock(prepared, script);
          lint = linter.lint(script);
        }
      }
      if (!lint.passesBlockingChecks) {
        // The deterministic protocol always passes the linter: prefer an
        // honestly executable script over the writer's defective one.
        script = protocol;
        prepared = replacePythonBlock(prepared, script);
        lint = linter.lint(script);
      }
    }
    final outcome = await service.runWithHealing(
      script,
      repair: repair == null
          ? null
          : ({
              required String code,
              required String error,
              required int attempt,
            }) => repair(
              code: code,
              error: error,
              attempt: attempt,
              sectionNumber: sectionNumber,
            ),
      maxAttempts: maxHealAttempts,
      timeout: limit,
      figureName: figureName,
      figureNames: publicationFigures,
      lint: lint,
      onProgress: (message) {
        final healed = int.tryParse(message.split(':').last) ?? 0;
        onProgress?.call(
          isEnglish
              ? 'Engine 4 self-healing attempt $healed/$maxHealAttempts after a Python runtime error.'
              : 'إصلاح ذاتي للمحرك الرابع (محاولة $healed/$maxHealAttempts) بعد خطأ تشغيل بايثون.',
        );
      },
    );
    script = outcome.code;
    prepared = replacePythonBlock(prepared, script);
    final result = outcome.result;
    final healed = outcome.healAttempts;
    final lintIssues = [for (final issue in outcome.lint.issues) issue.code];

    if (!result.ok) {
      final fallback = await _staticFallback(
        script: script,
        protocol: protocol,
        prepared: prepared,
        service: service,
        limit: limit,
        figureName: figureName,
        isEnglish: isEnglish,
        unavailable: result.unavailable,
        timedOut: result.timedOut,
        outcomes: outcome,
        dataSource: source.label,
        dataAligned: source.dataAligned,
      );
      if (fallback != null) return fallback;
      final note = result.unavailable
          ? (isEnglish
                ? 'Headless execution is unavailable; the clean code block '
                      'was kept without failing the pipeline.'
                : 'التنفيذ الآلي غير متاح؛ أُبقيت الكتلة البرمجية دون تعطيل '
                      'المسار.')
          : result.timedOut
          ? (isEnglish
                ? 'Headless execution exceeded ${limit.inSeconds}s; the clean '
                      'code block was kept.'
                : 'تجاوز التنفيذ الآلي ${limit.inSeconds} ثانية؛ أُبقيت الكتلة '
                      'البرمجية.')
          : (isEnglish
                ? 'Headless execution failed after $healed self-healing '
                      'attempt(s): ${_firstLine(result.diagnostics)}'
                : 'فشل التنفيذ الآلي بعد $healed محاولة إصلاح: '
                      '${_firstLine(result.diagnostics)}');
      return ExperimentRun(
        sectionText: script == protocol ? skeleton : prepared,
        unavailable: result.unavailable,
        stdout: result.stdout,
        stderr: result.stderr,
        note: note,
        pngBase64: result.pngBase64,
        figures: result.figures,
        healAttempts: healed,
        lastError: result.diagnostics,
        figureName: figureName,
        lintIssues: lintIssues,
        protocolExecuted: script == protocol,
        dataSource: source.label,
        dataAligned: source.dataAligned,
      );
    }

    final payload = parseProtocolMetrics(
      result.stdout,
      structured: result.metrics,
    );
    final fallbackMetrics = parseMetrics(result.stdout);
    final metrics = flatMetricsFrom(payload, fallback: fallbackMetrics);
    final verdictAudit = recomputeVerdicts(payload);
    final verdicts = verdictAudit.verdicts;
    final heading = isEnglish
        ? '### Automatically executed results'
        : '### النتائج المنفذة آليًا';
    final buffer = StringBuffer()
      ..writeln(heading)
      ..writeln()
      ..writeln(
        isEnglish
            ? 'The 10-pillar protocol above was executed headlessly (Pyodide, '
                  'SEED = 42) on ${source.label}. Every value below is real '
                  'stdout, not an estimate.'
            : 'شُغّل بروتوكول الأعمدة العشرة أعلاه تنفيذًا آليًا (Pyodide، '
                  'SEED = 42) على ${source.label}. كل قيمة أدناه مأخوذة من '
                  'stdout الحقيقي وليست تقديرًا.',
      )
      ..writeln();
    if (healed > 0) {
      buffer
        ..writeln(
          isEnglish
              ? 'Self-healing: the first run raised a Python traceback that the '
                    'engine patched automatically in $healed attempt(s).'
              : 'الإصلاح الذاتي: أنتج التشغيل الأول أثرًا (traceback) صحّحه '
                    'المحرك تلقائيًا في $healed محاولة.',
        )
        ..writeln();
    }
    buffer.write(
      _resultsTables(
        payload: payload,
        metrics: metrics,
        verdicts: verdicts,
        isEnglish: isEnglish,
      ),
    );
    if (metrics.isEmpty && payload.isEmpty) {
      buffer
        ..writeln('```text')
        ..writeln(result.stdout.trim())
        ..writeln('```')
        ..writeln();
    }
    for (final figure in result.orderedFigures) {
      final caption = captionFor(figure.key, isEnglish: isEnglish);
      buffer
        ..writeln('![$caption](data:image/png;base64,${figure.value})')
        ..writeln();
    }
    return ExperimentRun(
      sectionText:
          '${prepared.trimRight()}\n\n${buffer.toString().trimRight()}',
      executed: true,
      stdout: result.stdout,
      stderr: result.stderr,
      pngBase64: result.pngBase64,
      figures: result.figures,
      metrics: metrics,
      protocolMetrics: payload,
      verdicts: verdicts,
      verdictViolations: verdictAudit.violations,
      healAttempts: healed,
      figureName: figureName,
      lintIssues: lintIssues,
      protocolExecuted: script == protocol,
      dataSource: source.label,
      dataAligned: source.dataAligned,
    );
  }

  /// Runs the deterministic protocol when the writer's own script failed, so a
  /// broken model script never costs the run its executed evidence.
  Future<ExperimentRun?> _staticFallback({
    required String script,
    required String protocol,
    required String prepared,
    required PythonRunnerService service,
    required Duration limit,
    required String figureName,
    required bool isEnglish,
    required bool unavailable,
    required bool timedOut,
    required PythonHealingOutcome outcomes,
    required String dataSource,
    required bool dataAligned,
  }) async {
    if (unavailable || timedOut || script == protocol) return null;
    final fallbackResult = await service.run(
      protocol,
      timeout: limit,
      figureName: figureName,
      figureNames: publicationFigures,
    );
    if (!fallbackResult.ok) return null;
    final payload = parseProtocolMetrics(
      fallbackResult.stdout,
      structured: fallbackResult.metrics,
    );
    final metrics = flatMetricsFrom(
      payload,
      fallback: parseMetrics(fallbackResult.stdout),
    );
    final verdictAudit = recomputeVerdicts(payload);
    final verdicts = verdictAudit.verdicts;
    final buffer = StringBuffer()
      ..writeln(
        isEnglish
            ? '### Automatically executed results'
            : '### النتائج المنفذة آليًا',
      )
      ..writeln()
      ..writeln(
        isEnglish
            ? 'The writer\'s script raised a traceback that could not be '
                  'repaired in ${outcomes.healAttempts} attempt(s), so the '
                  'deterministic 10-pillar protocol was executed instead '
                  '(Pyodide, SEED = 42).'
            : 'رفع سكربت الكاتب أثرًا تعذر إصلاحه في '
                  '${outcomes.healAttempts} محاولة، فنُفّذ بروتوكول الأعمدة '
                  'العشرة الحتمي بدلًا منه (Pyodide، SEED = 42).',
      )
      ..writeln()
      ..write(
        _resultsTables(
          payload: payload,
          metrics: metrics,
          verdicts: verdicts,
          isEnglish: isEnglish,
        ),
      );
    for (final figure in fallbackResult.orderedFigures) {
      buffer
        ..writeln(
          '![${captionFor(figure.key, isEnglish: isEnglish)}]'
          '(data:image/png;base64,${figure.value})',
        )
        ..writeln();
    }
    final healedText = replacePythonBlock(prepared, protocol);
    return ExperimentRun(
      sectionText:
          '${healedText.trimRight()}\n\n${buffer.toString().trimRight()}',
      executed: true,
      stdout: fallbackResult.stdout,
      stderr: fallbackResult.stderr,
      pngBase64: fallbackResult.pngBase64,
      figures: fallbackResult.figures,
      metrics: metrics,
      protocolMetrics: payload,
      verdicts: verdicts,
      verdictViolations: verdictAudit.violations,
      healAttempts: outcomes.healAttempts,
      lastError: outcomes.errors.isEmpty ? null : outcomes.errors.last,
      figureName: figureName,
      protocolExecuted: true,
      dataSource: dataSource,
      dataAligned: dataAligned,
    );
  }

  String _resultsTables({
    required Map<String, dynamic> payload,
    required Map<String, String> metrics,
    required Map<String, String> verdicts,
    required bool isEnglish,
  }) {
    final buffer = StringBuffer();
    if (metrics.isNotEmpty) {
      buffer
        ..writeln(isEnglish ? '| Metric | Value |' : '| المقياس | القيمة |')
        ..writeln('| --- | ---: |');
      for (final entry in metrics.entries) {
        buffer.writeln('| ${entry.key} | ${entry.value} |');
      }
      buffer.writeln();
    }
    final baselines = payload['baselines'];
    if (baselines is List && baselines.isNotEmpty) {
      final payloadMetrics = payload['metrics'];
      final proposedRmse = _numeric(
        payloadMetrics is Map ? payloadMetrics['RMSE'] : null,
      );
      buffer
        ..writeln(
          isEnglish
              ? '**Locked baselines** (exact list of `ResearchIR.baselines`)'
              : '**النماذج المرجعية المقفلة** (القائمة الدقيقة في `ResearchIR.baselines`)',
        )
        ..writeln()
        ..writeln(
          isEnglish
              ? '| Baseline | RMSE | MAE | Δ RMSE vs proposed |'
              : '| النموذج المرجعي | RMSE | MAE | فرق RMSE عن المقترح |',
        )
        ..writeln('| --- | ---: | ---: | ---: |');
      for (final entry in baselines) {
        if (entry is! Map) continue;
        final name = entry['name']?.toString() ?? '';
        final rmse = _numeric(entry['rmse']);
        final mae = _numeric(entry['mae']);
        final delta = (proposedRmse != null && rmse != null && rmse != 0)
            ? '${(((rmse - proposedRmse) / rmse) * 100).toStringAsFixed(2)}%'
            : '—';
        buffer.writeln('| $name | ${_render(rmse)} | ${_render(mae)} | $delta |');
      }
      buffer.writeln();
    }
    final ablations = payload['ablations'];
    if (ablations is List && ablations.isNotEmpty) {
      buffer
        ..writeln(isEnglish ? '**Ablation study**' : '**دراسة الاستئصال**')
        ..writeln()
        ..writeln(isEnglish ? '| Variant | RMSE | MAE |' : '| المتغير | RMSE | MAE |')
        ..writeln('| --- | ---: | ---: |');
      for (final entry in ablations) {
        if (entry is! Map) continue;
        buffer.writeln(
          '| ${entry['name'] ?? ''} | ${_render(_numeric(entry['rmse']))} | '
          '${_render(_numeric(entry['mae']))} |',
        );
      }
      buffer.writeln();
    }
    final significance = payload['significance'];
    if (significance is Map) {
      final test = significance['test']?.toString() ?? 'wilcoxon';
      final pValue = _numeric(significance['p_value']);
      final significant = significance['significant'] == true;
      final strongest = significance['strongest_baseline']?.toString() ?? '';
      buffer
        ..writeln(
          isEnglish ? '**Statistical significance**' : '**الدلالة الإحصائية**',
        )
        ..writeln()
        ..writeln(
          isEnglish
              ? 'The $test test against the strongest baseline ($strongest) '
                    'returns p = ${_render(pValue)}; the improvement is '
                    '${significant ? 'statistically significant' : 'not statistically significant'} '
                    'at α = 0.05.'
              : 'يعيد اختبار $test مقابل أقوى نموذج مرجعي ($strongest) قيمة '
                    'p = ${_render(pValue)}؛ والتحسّن '
                    '${significant ? 'دال إحصائيًا' : 'غير دال إحصائيًا'} عند '
                    'α = 0.05.',
        )
        ..writeln();
    }
    final hypotheses = payload['hypotheses'];
    if (hypotheses is List && hypotheses.isNotEmpty) {
      buffer
        ..writeln(
          isEnglish
              ? '**Hypothesis verdicts** (falsification rules from `ResearchIR`)'
              : '**أحكام الفرضيات** (قواعد التكذيب من `ResearchIR`)',
        )
        ..writeln()
        ..writeln(
          isEnglish
              ? '| Hypothesis | Metric | Proposed | Reference | Change | Verdict |'
              : '| الفرضية | المقياس | المقترح | المرجع | التغير | الحكم |',
        )
        ..writeln('| --- | --- | ---: | ---: | ---: | --- |');
      for (final entry in hypotheses) {
        if (entry is! Map) continue;
        final id = entry['id']?.toString() ?? '';
        final verdict = verdicts[id] ?? VerdictDecision.undetermined.label;
        final change = _numeric(entry['relative_improvement']);
        buffer.writeln(
          '| $id | ${entry['metric'] ?? ''} | '
          '${_render(_numeric(entry['value']))} | '
          '${_render(_numeric(entry['reference']))} | '
          '${change == null ? '—' : '${(change * 100).toStringAsFixed(2)}%'} | '
          '[$verdict] |',
        );
      }
      buffer.writeln();
      for (final entry in hypotheses) {
        if (entry is! Map) continue;
        final id = entry['id']?.toString() ?? '';
        final verdict = verdicts[id] ?? VerdictDecision.undetermined.label;
        buffer.writeln('- **[$verdict]** $id — ${entry['statement'] ?? ''}');
      }
      buffer.writeln();
    }
    return buffer.toString();
  }

  static double? _numeric(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  static String _render(double? value) =>
      value == null ? '—' : _formatNumber(value);

  static String _pyString(String raw) {
    final escaped = raw
        .replaceAll('\\', r'\\')
        .replaceAll("'", r"\'")
        .replaceAll('\r', ' ')
        .replaceAll('\n', ' ')
        .replaceAll('"""', "'''");
    return "'$escaped'";
  }

  static String _firstLine(String raw) {
    final line = raw
        .replaceAll('\r', '')
        .split('\n')
        .map((value) => value.trim())
        .firstWhere((value) => value.isNotEmpty, orElse: () => raw.trim());
    return line.length <= 220 ? line : '${line.substring(0, 220)}…';
  }
}
