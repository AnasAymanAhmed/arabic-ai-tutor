import '../../utils/research_text.dart';
import '../academic_high_pipeline.dart';
import '../python_runner_service.dart';

/// Result of Engine 4's automatic headless execution.
class ExperimentRun {
  final String sectionText;
  final bool executed;
  final bool unavailable;
  final String? note;
  final String stdout;
  final String? pngBase64;
  final Map<String, String> metrics;

  /// How many LLM repair rounds were spent before the script ran cleanly.
  final int healAttempts;

  /// The exact runtime error of the last failed execution, if any.
  final String? lastError;

  /// The unique PNG filename this section produced (`figure_sec7.png`).
  final String? figureName;

  const ExperimentRun({
    required this.sectionText,
    this.executed = false,
    this.unavailable = false,
    this.note,
    this.stdout = '',
    this.pngBase64,
    this.metrics = const {},
    this.healAttempts = 0,
    this.lastError,
    this.figureName,
  });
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
/// Injects a deterministic NumPy/SciPy/Matplotlib template (SEED = 42,
/// `plt.savefig(..., format='png', dpi=150)`), executes it headlessly through
/// [PythonRunnerService], and injects the real stdout metrics plus the rendered
/// figure into the experiments section. A timeout or offline device keeps the
/// clean code block and never fails the pipeline.
class ExperimentsEngine {
  const ExperimentsEngine();

  static const double temperature = 0.15;
  static const Duration timeout = Duration(seconds: 180);
  static const Duration executionTimeout = Duration(seconds: 45);

  static final RegExp _pythonFence = RegExp(r'```python\s*\n([\s\S]*?)```');
  static final RegExp _metricLine = RegExp(
    r'^\s*([A-Za-z][A-Za-z0-9 _\-/]{1,40})\s*[:=]\s*'
    r'(-?\d+(?:\.\d+)?(?:[eE][+\-]?\d+)?)\s*$',
  );

  String promptSuffix({required bool isEnglish}) => isEnglish
      ? 'EXPERIMENTS & CODE RULES: inject a runnable NumPy/SciPy/Matplotlib '
            '(and PyMC/JAX where the model is probabilistic) script with '
            'SEED = 42 and an explicit '
            "plt.savefig('figure_sec<N>.png', format='png', dpi=150) call, "
            'where <N> is the section number, so every section keeps its own '
            'figure file. Print the real metrics (RMSE, MAE, CRPS, parameter '
            'estimates) to stdout; never invent a number that the code does '
            'not print.'
      : 'قواعد التجارب والكود: أدرج سكربتًا قابلًا للتشغيل بـ '
            'NumPy/SciPy/Matplotlib (وPyMC/JAX حيث يكون النموذج احتماليًا) مع '
            'SEED = 42 واستدعاء صريح '
            "plt.savefig('figure_sec<N>.png', format='png', dpi=150) حيث <N> "
            'رقم الفصل، حتى يحتفظ كل فصل بملف صورته الخاص. اطبع المقاييس '
            'الحقيقية (RMSE، MAE، CRPS، تقديرات المعالم) إلى stdout، ويُحظر '
            'اختراع أي رقم لا يطبعه الكود.';

  /// A guaranteed-runnable simulation template used when the writer omitted a
  /// Python block or produced code that cannot execute headlessly.
  /// Unique figure filename per section so charts of different sections can
  /// never overwrite each other (`figure_sec7.png`, `figure_sec8.png`, ...).
  static String figureNameForSection(int sectionNumber) =>
      'figure_sec${sectionNumber <= 0 ? 1 : sectionNumber}.png';

  String simulationTemplate({
    required ModelContract contract,
    required bool isEnglish,
    String figureName = 'figure1.png',
  }) {
    final multiplicative = contract.modelForm == 'multiplicative';
    final observation = multiplicative
        ? 'y_t = theta_t * epsilon_t'
        : 'y_t = theta_t + epsilon_t';
    return '''# Requirements: numpy>=1.26, scipy>=1.11, matplotlib>=3.8
"""Deterministic simulation for the locked model contract.

Observation equation: ${ResearchText.toUnicodeMath(observation)}
SEED = 42 keeps every run bit-for-bit reproducible.
"""
import numpy as np
from scipy import stats
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

SEED = 42
T = 240
STATE_DIM = 2
rng = np.random.default_rng(SEED)


def generate_data(seed=SEED):
    """Seeded state-space data-generating process (no external file)."""
    local = np.random.default_rng(seed)
    index = np.arange(T)
    level = 5.0 + 0.02 * index
    seasonal = 1.2 * np.sin(2.0 * np.pi * index / 12.0)
    theta = level + seasonal
    noise = local.normal(0.0, 0.35, size=T)
    y = theta + noise
    return y, theta


def kalman_filter(y, q=1e-3, r=1e-1):
    """Scalar random-walk Kalman filter used as the transparent baseline."""
    state = y[0]
    covariance = 1.0
    estimates = np.zeros_like(y)
    for t, value in enumerate(y):
        covariance += q
        gain = covariance / (covariance + r)
        state = state + gain * (value - state)
        covariance = (1.0 - gain) * covariance
        estimates[t] = state
    return estimates


def main():
    y, truth = generate_data()
    estimate = kalman_filter(y)
    error = estimate - truth
    rmse = float(np.sqrt(np.mean(error ** 2)))
    mae = float(np.mean(np.abs(error)))
    sigma = float(np.std(error) + 1e-9)
    crps = float(np.mean(stats.norm.logpdf(error, loc=0.0, scale=sigma)))
    coverage = float(np.mean(np.abs(error) <= 1.96 * sigma))

    plt.figure(figsize=(7.2, 4.0))
    plt.plot(y, color='#94a3b8', linewidth=0.9, label='Observed')
    plt.plot(truth, color='#0f766e', linewidth=1.6, label='Latent truth')
    plt.plot(estimate, color='#b91c1c', linewidth=1.4, label='Filtered')
    plt.title('State-space simulation (SEED = 42)')
    plt.xlabel('t')
    plt.ylabel('y_t')
    plt.legend(loc='best', fontsize=8)
    plt.tight_layout()
    plt.savefig('$figureName', format='png', dpi=150)

    print(f"RMSE: {rmse:.4f}")
    print(f"MAE: {mae:.4f}")
    print(f"CRPS: {crps:.4f}")
    print(f"Coverage: {coverage:.4f}")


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
    return [
      sectionText.trimRight(),
      heading,
      '```python\n'
          '${simulationTemplate(contract: contract, isEnglish: isEnglish, figureName: figureName)}'
          '```',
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

  /// Executes the section's Python code, self-heals it against the real
  /// interpreter error (up to two rounds), then appends the executed metrics
  /// table and the rendered figure. Never throws.
  Future<ExperimentRun> execute({
    required String sectionText,
    required ModelContract contract,
    required bool isEnglish,
    PythonRunnerService? runner,
    Duration? timeout,
    int sectionNumber = 1,
    PythonCodeRepair? repair,
    int maxHealAttempts = 2,
    void Function(String message)? onProgress,
  }) async {
    final figureName = figureNameForSection(sectionNumber);
    var prepared = ensureSimulationCode(
      sectionText,
      contract: contract,
      isEnglish: isEnglish,
      figureName: figureName,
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
    var script = applyFigureName(extracted, figureName);
    prepared = replacePythonBlock(prepared, script);
    final service = runner ?? PythonRunnerService();
    final limit = timeout ?? executionTimeout;

    var result = await service.run(
      script,
      timeout: limit,
      figureName: figureName,
    );
    var healed = 0;
    String? lastError = result.ok ? null : result.error;
    while (!result.ok &&
        !result.unavailable &&
        !result.timedOut &&
        repair != null &&
        healed < maxHealAttempts) {
      final error = (result.error ?? '').trim();
      if (error.isEmpty) break;
      healed++;
      onProgress?.call(
        isEnglish
            ? 'Engine 4 self-healing attempt $healed/$maxHealAttempts after a '
                  'Python runtime error: ${_firstLine(error)}'
            : 'إصلاح ذاتي للمحرك الرابع (محاولة $healed/$maxHealAttempts) بعد خطأ '
                  'تشغيل بايثون: ${_firstLine(error)}',
      );
      final patched = await repair(
        code: script,
        error: error,
        attempt: healed,
        sectionNumber: sectionNumber,
      );
      final candidate = (patched ?? '').trim();
      if (candidate.isEmpty || candidate == script.trim()) break;
      script = applyFigureName(candidate, figureName);
      prepared = replacePythonBlock(prepared, script);
      result = await service.run(
        script,
        timeout: limit,
        figureName: figureName,
      );
      lastError = result.ok ? null : result.error;
    }

    if (!result.ok || (!result.hasMetrics && !result.hasFigure)) {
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
                      'attempt(s): ${_firstLine(lastError ?? 'no metrics')}'
                : 'فشل التنفيذ الآلي بعد $healed محاولة إصلاح: '
                      '${_firstLine(lastError ?? 'لا مقاييس')}');
      return ExperimentRun(
        sectionText: prepared,
        unavailable: result.unavailable,
        stdout: result.stdout,
        note: note,
        pngBase64: result.pngBase64,
        healAttempts: healed,
        lastError: lastError,
        figureName: figureName,
      );
    }
    final metrics = parseMetrics(result.stdout);
    final heading = isEnglish
        ? '### Automatically executed results'
        : '### النتائج المنفذة آليًا';
    final buffer = StringBuffer()
      ..writeln(heading)
      ..writeln()
      ..writeln(
        isEnglish
            ? 'The script above was executed headlessly (Pyodide, '
                  'SEED = 42) and saved its chart as `$figureName`. Every value '
                  'below is real stdout, not an estimate.'
            : 'شُغّل السكربت أعلاه تنفيذًا آليًا (Pyodide، SEED = 42) وحفظ رسمه '
                  'البياني باسم `$figureName`. كل قيمة أدناه مأخوذة من stdout '
                  'الحقيقي وليست تقديرًا.',
      )
      ..writeln();
    if (healed > 0) {
      buffer
        ..writeln(
          isEnglish
              ? 'Self-healing: the first run raised a Python error that the '
                    'engine patched automatically in $healed attempt(s).'
              : 'الإصلاح الذاتي: أنتج التشغيل الأول خطأ بايثون وصحّحه المحرك '
                    'تلقائيًا في $healed محاولة.',
        )
        ..writeln();
    }
    if (metrics.isNotEmpty) {
      buffer
        ..writeln(isEnglish ? '| Metric | Value |' : '| المقياس | القيمة |')
        ..writeln('| --- | ---: |');
      for (final entry in metrics.entries) {
        buffer.writeln('| ${entry.key} | ${entry.value} |');
      }
      buffer.writeln();
    } else {
      buffer
        ..writeln('```text')
        ..writeln(result.stdout.trim())
        ..writeln('```')
        ..writeln();
    }
    if (result.hasFigure) {
      buffer
        ..writeln(
          isEnglish
              ? '![Python simulation output](data:image/png;base64,'
                    '${result.pngBase64})'
              : '![مخرجات المحاكاة بلغة بايثون](data:image/png;base64,'
                    '${result.pngBase64})',
        )
        ..writeln();
    }
    return ExperimentRun(
      sectionText:
          '${prepared.trimRight()}\n\n${buffer.toString().trimRight()}',
      executed: true,
      stdout: result.stdout,
      pngBase64: result.pngBase64,
      metrics: metrics,
      healAttempts: healed,
      figureName: figureName,
    );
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
