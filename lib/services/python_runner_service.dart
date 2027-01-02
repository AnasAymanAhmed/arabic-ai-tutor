import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../constants/engine_figures.dart';
import '../constants/research_limits.dart';

/// The three publication figures the 10-pillar protocol must produce.
///
/// Forwarding alias kept for the existing call sites; the names live in
/// [EngineFigures].
const List<String> publicationFigureNames = EngineFigures.publication;

/// Outcome of one headless Pyodide execution.
class PythonExecutionResult {
  final bool ok;
  final String stdout;

  /// Everything the interpreter wrote to `sys.stderr`.
  final String stderr;

  /// The primary figure kept for the legacy single-chart contract.
  final String? pngBase64;

  /// Every captured Matplotlib figure, keyed by its file name.
  final Map<String, String> figures;

  /// The parsed `__METRICS_JSON__` payload printed by the executed script.
  final Map<String, dynamic> metrics;

  final String? error;
  final bool timedOut;
  final bool unavailable;

  const PythonExecutionResult({
    required this.ok,
    this.stdout = '',
    this.stderr = '',
    this.pngBase64,
    this.figures = const {},
    this.metrics = const {},
    this.error,
    this.timedOut = false,
    this.unavailable = false,
  });

  const PythonExecutionResult.unavailable([String? reason])
    : ok = false,
      stdout = '',
      stderr = '',
      pngBase64 = null,
      figures = const {},
      metrics = const {},
      error = reason ?? 'headless execution is unavailable on this platform',
      timedOut = false,
      unavailable = true;

  const PythonExecutionResult.timedOut()
    : ok = false,
      stdout = '',
      stderr = '',
      pngBase64 = null,
      figures = const {},
      metrics = const {},
      error = 'execution timed out',
      timedOut = true,
      unavailable = false;

  bool get hasFigure => (pngBase64 ?? '').trim().isNotEmpty || figures.isNotEmpty;

  bool get hasMetrics => stdout.trim().isNotEmpty;

  bool get hasStructuredMetrics => metrics.isNotEmpty;

  bool get hasStderr => stderr.trim().isNotEmpty;

  /// The combined diagnostics the self-healing loop feeds back to the model.
  String get diagnostics {
    final parts = <String>[
      if ((error ?? '').trim().isNotEmpty) error!.trim(),
      if (stderr.trim().isNotEmpty) stderr.trim(),
    ];
    return parts.join('\n');
  }

  /// Figures in canonical publication order (`fig_1`, `fig_2`, `fig_3`, then
  /// any extra chart the script drew).
  List<MapEntry<String, String>> get orderedFigures {
    final ordered = <MapEntry<String, String>>[];
    for (final name in publicationFigureNames) {
      final data = figures[name];
      if (data != null && data.isNotEmpty) ordered.add(MapEntry(name, data));
    }
    final rest = figures.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    for (final entry in rest) {
      if (ordered.any((candidate) => candidate.key == entry.key)) continue;
      if (entry.value.isEmpty) continue;
      ordered.add(entry);
    }
    return ordered;
  }
}

/// One pre-flight finding produced before a script reaches the interpreter.
class PythonLintIssue {
  const PythonLintIssue(this.code, {this.isBlocking = true});

  /// Stable identifier (`seed`, `shape_assertions`, `stability_guards`,
  /// `stubs`, `figures`, `gradient_check`, `metrics_json`, `significance`,
  /// `baselines`).
  final String code;
  final bool isBlocking;

  bool get isAdvisory => !isBlocking;

  String message({required bool isEnglish}) {
    switch (code) {
      case 'seed':
        return isEnglish
            ? 'The script must pin SEED = 42 before it draws any random number.'
            : 'يجب تثبيت SEED = 42 قبل توليد أي رقم عشوائي.';
      case 'shape_assertions':
        return isEnglish
            ? 'Add explicit shape assertions (assert X.shape == (T,)) so a '
                  'silent broadcasting bug cannot pass as a result.'
            : 'أضف تحققات صريحة للأبعاد (assert X.shape == (T,)) حتى لا يمر خطأ '
                  'البث الصامت كنتيجة صحيحة.';
      case 'stability_guards':
        return isEnglish
            ? 'Guard numerical stability (np.clip / np.logaddexp / an epsilon '
                  'floor) before dividing or taking logarithms.'
            : 'احمِ الاستقرار العددي (np.clip أو np.logaddexp أو حد إبسيلون) '
                  'قبل القسمة أو أخذ اللوغاريتم.';
      case 'stubs':
        return isEnglish
            ? 'Remove every TODO/`pass` stub: an unexecuted branch may not be '
                  'reported as a result.'
            : 'أزل كل TODO أو `pass`: لا يجوز الإبلاغ عن فرع غير منفذ كنتيجة.';
      case 'figures':
        return isEnglish
            ? 'Save every chart explicitly with '
                  "plt.savefig('<name>.png', format='png', dpi=200)."
            : 'احفظ كل رسم صراحةً باستخدام '
                  "plt.savefig('<name>.png', format='png', dpi=200).";
      case 'gradient_check':
        return isEnglish
            ? 'Add scipy.optimize.check_grad against the analytical gradient '
                  'and print the [PASS] line.'
            : 'أضف scipy.optimize.check_grad مقابل التدرج التحليلي واطبع سطر '
                  '[PASS].';
      case 'metrics_json':
        return isEnglish
            ? 'Print a single __METRICS_JSON__ line so the report can quote '
                  'executed numbers instead of estimates.'
            : 'اطبع سطر __METRICS_JSON__ واحدًا لتقتبس الجداول أرقامًا منفذة لا '
                  'تقديرات.';
      case 'significance':
        return isEnglish
            ? 'Test the proposed model against the strongest baseline '
                  '(scipy.stats.wilcoxon or a paired t-test).'
            : 'اختبر النموذج المقترح مقابل أقوى نموذج مرجعي '
                  '(scipy.stats.wilcoxon أو اختبار t المزدوج).';
      case 'baselines':
        return isEnglish
            ? 'Benchmark the locked baseline and ablation variants, not only '
                  'the proposed model.'
            : 'قايس النماذج المرجعية ومتغيرات الاستئصال وليس النموذج المقترح '
                  'وحده.';
      default:
        return code;
    }
  }
}

/// The complete pre-flight verdict for one script.
class PythonLintReport {
  const PythonLintReport([this.issues = const []]);

  static const PythonLintReport clean = PythonLintReport();

  final List<PythonLintIssue> issues;

  bool get passed => issues.isEmpty;

  List<PythonLintIssue> get blocking => [
    for (final issue in issues)
      if (issue.isBlocking) issue,
  ];

  List<PythonLintIssue> get advisory => [
    for (final issue in issues)
      if (!issue.isBlocking) issue,
  ];

  bool get passesBlockingChecks => blocking.isEmpty;

  List<String> messages({required bool isEnglish}) => [
    for (final issue in issues) issue.message(isEnglish: isEnglish),
  ];

  /// Prompt block used to patch a script that failed the pre-flight linter.
  String toPromptBlock({required bool isEnglish}) {
    if (passed) return '';
    return isEnglish
        ? 'PRE-FLIGHT LINTER FINDINGS (fix every one, then re-emit the whole '
              'script):\n${[for (final issue in issues) '- ${issue.message(isEnglish: true)}'].join('\n')}'
        : 'نتائج المدقق القبلي (أصلحها كلها ثم أعد إرسال السكربت كاملًا):\n'
              '${[for (final issue in issues) '- ${issue.message(isEnglish: false)}'].join('\n')}';
  }
}

/// Deterministic pre-flight linter: the script is inspected in Dart before a
/// single line reaches Pyodide, so a dishonest or unstable script is repaired
/// instead of being executed and quoted.
class PythonPreFlightLinter {
  const PythonPreFlightLinter({
    this.requireFigures = true,
    this.requireGradientCheck = false,
  });

  final bool requireFigures;
  final bool requireGradientCheck;

  static final RegExp _seed = RegExp(r'\bSEED\s*=\s*42\b');
  static final RegExp _shapeAssertion = RegExp(
    r'assert\b[^\n]*(?:\.shape|np\.shape)',
  );
  static final RegExp _stability = RegExp(
    r'np\.clip|np\.logaddexp|np\.maximum\(|logsumexp|1e-\d{1,2}|\bEPS\b|\beps\b',
  );
  static final RegExp _todo = RegExp(r'\bTODO\b|\bFIXME\b');
  static final RegExp _barePass = RegExp(r'^[ \t]*pass[ \t]*$', multiLine: true);
  static final RegExp _savefig = RegExp(r'savefig\(');
  static final RegExp _dpi = RegExp(r'dpi\s*=\s*200');
  static final RegExp _checkGrad = RegExp(r'check_grad\(');
  static final RegExp _metrics = RegExp(r'__METRICS_JSON__');
  static final RegExp _significance = RegExp(r'wilcoxon|ttest_rel|ttest_ind');
  static final RegExp _baselines = RegExp(
    r'baseline|ablation',
    caseSensitive: false,
  );

  PythonLintReport lint(String code) {
    final source = code.trim();
    if (source.isEmpty) {
      return const PythonLintReport([PythonLintIssue('stubs')]);
    }
    final issues = <PythonLintIssue>[];
    if (!_seed.hasMatch(source)) issues.add(const PythonLintIssue('seed'));
    if (!_shapeAssertion.hasMatch(source)) {
      issues.add(const PythonLintIssue('shape_assertions'));
    }
    if (!_stability.hasMatch(source)) {
      issues.add(const PythonLintIssue('stability_guards'));
    }
    if (_todo.hasMatch(source) || _barePass.hasMatch(source)) {
      issues.add(const PythonLintIssue('stubs'));
    }
    if (requireFigures &&
        (!_savefig.hasMatch(source) || !_dpi.hasMatch(source))) {
      issues.add(const PythonLintIssue('figures'));
    }
    if (requireGradientCheck && !_checkGrad.hasMatch(source)) {
      issues.add(const PythonLintIssue('gradient_check'));
    }
    if (!_metrics.hasMatch(source)) {
      issues.add(const PythonLintIssue('metrics_json', isBlocking: false));
    }
    if (!_significance.hasMatch(source)) {
      issues.add(const PythonLintIssue('significance', isBlocking: false));
    }
    if (!_baselines.hasMatch(source)) {
      issues.add(const PythonLintIssue('baselines', isBlocking: false));
    }
    return PythonLintReport(issues);
  }
}

/// Asks the model to patch one failing script. Returning `null` or the same
/// script ends the self-healing loop.
typedef PythonRepair =
    Future<String?> Function({
      required String code,
      required String error,
      required int attempt,
    });

/// The result of a (possibly self-healed) execution.
class PythonHealingOutcome {
  const PythonHealingOutcome({
    required this.result,
    required this.code,
    required this.healAttempts,
    this.errors = const [],
    this.lint = PythonLintReport.clean,
  });

  final PythonExecutionResult result;
  final String code;
  final int healAttempts;

  /// The exact traceback of every failed attempt, in order.
  final List<String> errors;
  final PythonLintReport lint;

  bool get ok => result.ok && !result.unavailable;
}

/// Runs Engine 4's generated simulation code inside a headless Pyodide WebView
/// and captures the real stdout/stderr, the `__METRICS_JSON__` payload and up
/// to three base64 Matplotlib PNG figures rendered at 200 DPI.
///
/// The runner is deliberately best-effort: a timeout (>45s), a missing WebView
/// plugin, or an offline device returns [PythonExecutionResult.unavailable] and
/// the pipeline keeps the clean code block without failing.
class PythonRunnerService {
  PythonRunnerService({Duration? timeout})
    : timeout = timeout ?? ResearchLimits.pythonRunTimeout;

  static const String _pyodideVersion = '0.26.4';
  static const String _cdn =
      'https://cdn.jsdelivr.net/pyodide/v$_pyodideVersion/full/';

  /// The 10-pillar contract: up to three retries, 45 s each.
  static const int maxHealAttempts = 3;
  static const int figureDpi = 200;

  /// Mount point used to attach the invisible WebView to the app overlay.
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  final Duration timeout;
  Future<void> _queue = Future<void>.value();

  bool get isSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// True once the app has mounted [navigatorKey]; Engine 4 uses this to tell
  /// "not ready yet" apart from "this device cannot run Pyodide".
  bool get isAttached => navigatorKey.currentState?.overlay != null;

  /// Serialises runs: a second request waits for the first WebView to finish.
  Future<PythonExecutionResult> run(
    String code, {
    Duration? timeout,
    String figureName = 'figure1.png',
    List<String>? figureNames,
  }) {
    final effective = timeout ?? this.timeout;
    final completer = Completer<PythonExecutionResult>();
    _queue = _queue
        .then((_) async {
          final result = await _execute(
            code,
            effective,
            figureName,
            figureNames,
          );
          if (!completer.isCompleted) completer.complete(result);
        })
        .catchError((Object error) {
          if (!completer.isCompleted) {
            completer.complete(
              PythonExecutionResult(ok: false, error: error.toString()),
            );
          }
        });
    return completer.future;
  }

  /// Runs [code], patching it with [repair] on every Python traceback for up to
  /// [maxAttempts] retries. The exact traceback and the failing script are
  /// handed back to the model, and the resulting script is executed again.
  Future<PythonHealingOutcome> runWithHealing(
    String code, {
    PythonRepair? repair,
    int maxAttempts = maxHealAttempts,
    Duration? timeout,
    String figureName = 'figure1.png',
    List<String>? figureNames,
    PythonLintReport? lint,
    void Function(String message)? onProgress,
  }) async {
    final limit = timeout ?? this.timeout;
    var current = code;
    var report = lint ?? const PythonLintReport();
    var result = await run(
      current,
      timeout: limit,
      figureName: figureName,
      figureNames: figureNames,
    );
    var healed = 0;
    final errors = <String>[];
    while (!result.ok &&
        !result.unavailable &&
        !result.timedOut &&
        repair != null &&
        healed < maxAttempts) {
      final error = result.diagnostics.trim();
      if (error.isEmpty) break;
      errors.add(error);
      healed++;
      onProgress?.call('traceback:$healed');
      final patched = await repair(
        code: current,
        error: error,
        attempt: healed,
      );
      final candidate = (patched ?? '').trim();
      if (candidate.isEmpty || candidate == current.trim()) break;
      current = candidate;
      report = const PythonPreFlightLinter(
        requireGradientCheck: true,
      ).lint(current);
      result = await run(
        current,
        timeout: limit,
        figureName: figureName,
        figureNames: figureNames,
      );
    }
    final finalError = result.diagnostics.trim();
    if (!result.ok && finalError.isNotEmpty && !errors.contains(finalError)) {
      errors.add(finalError);
    }
    return PythonHealingOutcome(
      result: result,
      code: current,
      healAttempts: healed,
      errors: errors,
      lint: report,
    );
  }

  /// The headless WebView is attached to the navigator overlay, so a frame may
  /// still be pending when Engine 4 asks for it. Waiting briefly beats failing
  /// the whole execution slot on a cold start or a MIUI window resize.
  Future<OverlayState?> _resolveOverlay() async {
    for (var attempt = 0; attempt < 40; attempt++) {
      final overlay = navigatorKey.currentState?.overlay;
      if (overlay != null) return overlay;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return null;
  }

  Future<PythonExecutionResult> _execute(
    String code,
    Duration limit,
    String figureName,
    List<String>? figureNames,
  ) async {
    if (!isSupported) return const PythonExecutionResult.unavailable();
    final overlay = await _resolveOverlay();
    if (overlay == null) {
      return const PythonExecutionResult.unavailable(
        'no navigator overlay is mounted',
      );
    }
    final requestedNames = (figureNames == null || figureNames.isEmpty)
        ? <String>[figureName]
        : figureNames;
    final controller = WebViewController();
    final figures = <String, String>{};
    final finished = Completer<PythonExecutionResult>();
    OverlayEntry? entry;
    try {
      await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
      await controller.setBackgroundColor(const Color(0x00000000));
      await controller.addJavaScriptChannel(
        'PyRunner',
        onMessageReceived: (message) {
          if (finished.isCompleted) return;
          try {
            final decoded = jsonDecode(message.message);
            if (decoded is! Map) return;
            final kind = decoded['type']?.toString() ?? '';
            if (kind == 'figure') {
              final name = decoded['name']?.toString() ?? '';
              final data = decoded['data']?.toString() ?? '';
              if (name.isNotEmpty && data.isNotEmpty) figures[name] = data;
              return;
            }
            if (kind != 'result') return;
            final metrics = <String, dynamic>{};
            final rawMetrics = decoded['metrics'];
            if (rawMetrics is Map) {
              for (final entry in rawMetrics.entries) {
                metrics[entry.key.toString()] = entry.value;
              }
            }
            finished.complete(
              PythonExecutionResult(
                ok: decoded['ok'] == true,
                stdout: decoded['stdout']?.toString() ?? '',
                stderr: decoded['stderr']?.toString() ?? '',
                pngBase64: _primaryFigure(figures),
                figures: Map<String, String>.unmodifiable(figures),
                metrics: Map<String, dynamic>.unmodifiable(metrics),
                error: (decoded['error']?.toString() ?? '').isEmpty
                    ? null
                    : decoded['error'].toString(),
              ),
            );
          } on FormatException {
            finished.complete(
              const PythonExecutionResult(ok: false, error: 'bad runner reply'),
            );
          }
        },
      );
      // Mounted only for the lifetime of this execution: a fully transparent
      // 1x1 texture keeps the Pyodide WebView alive without painting a second
      // surface, and the entry is removed in `finally` the moment the run ends
      // so HyperOS floating windows never blank the Flutter texture.
      entry = OverlayEntry(
        builder: (_) => Positioned(
          left: 0,
          bottom: 0,
          child: IgnorePointer(
            child: SizedBox(
              width: 1,
              height: 1,
              child: Opacity(
                opacity: 0.0,
                child: WebViewWidget(controller: controller),
              ),
            ),
          ),
        ),
      );
      overlay.insert(entry);
      await controller.loadHtmlString(
        _document(code, requestedNames),
        baseUrl: _cdn,
      );
      return await finished.future.timeout(limit);
    } on TimeoutException {
      return const PythonExecutionResult.timedOut();
    } on Object catch (error) {
      return PythonExecutionResult(
        ok: false,
        error: error.toString(),
        unavailable: error is UnsupportedError,
      );
    } finally {
      entry?.remove();
      entry?.dispose();
    }
  }

  static String? _primaryFigure(Map<String, String> figures) {
    for (final name in publicationFigureNames) {
      final data = figures[name];
      if (data != null && data.isNotEmpty) return data;
    }
    String? largest;
    for (final data in figures.values) {
      if (data.isEmpty) continue;
      if (largest == null || data.length > largest.length) largest = data;
    }
    return largest;
  }

  static String _document(String code, List<String> figureNames) {
    final encodedCode = jsonEncode(code);
    final encodedNames = jsonEncode(figureNames);
    return '''<!doctype html>
<html><head><meta charset="utf-8"></head><body>
<script src="${_cdn}pyodide.js"></script>
<script>
const userCode = $encodedCode;
const figureNames = $encodedNames;
const post = (payload) => {
  if (window.PyRunner) window.PyRunner.postMessage(JSON.stringify(payload));
};
(async () => {
  try {
    const pyodide = await loadPyodide({ indexURL: '$_cdn' });
    await pyodide.loadPackage(['numpy', 'scipy', 'matplotlib']);
    pyodide.runPython(`
import io, sys, base64, os, json
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

_stdout = io.StringIO()
_stderr = io.StringIO()
sys.stdout = _stdout
sys.stderr = _stderr
plt.show = lambda *args, **kwargs: None
_figure_names = []
_figure_dpi = $figureDpi


def _capture_metrics(raw):
    found = {}
    for line in (raw or '').splitlines():
        stripped = line.strip()
        if not stripped.startswith('__METRICS_JSON__'):
            continue
        body = stripped[len('__METRICS_JSON__'):].strip()
        try:
            payload = json.loads(body)
        except Exception:
            continue
        if isinstance(payload, dict):
            for key, value in payload.items():
                found[str(key)] = value
    return found


def _save_figures():
    saved = {}
    try:
        numbers = list(plt.get_fignums())
    except Exception:
        numbers = []
    for position, number in enumerate(numbers):
        try:
            figure = plt.figure(number)
            if not figure.get_axes():
                continue
            figure.tight_layout()
            buffer = io.BytesIO()
            figure.savefig(buffer, format='png', dpi=_figure_dpi,
                           bbox_inches='tight')
            if position < len(_figure_names):
                name = _figure_names[position]
            else:
                stem = os.path.splitext(_figure_names[0])[0] if _figure_names else 'figure'
                name = '%s_%d.png' % (stem, position + 1)
            saved[name] = base64.b64encode(buffer.getvalue()).decode('ascii')
        except Exception:
            continue
    return saved
`);
    pyodide.globals.set('_figure_names', figureNames);
    let error = null;
    let tracebackText = '';
    try {
      pyodide.runPython(userCode);
    } catch (e) {
      error = String(e && e.message ? e.message : e);
      try {
        tracebackText = pyodide.runPython(
          'import traceback as _tb\\n_tb.format_exc()'
        );
      } catch (inner) {
        tracebackText = error;
      }
    }
    const payload = JSON.parse(pyodide.runPython(`
import json as _json
_json.dumps({
    'stdout': _stdout.getvalue(),
    'stderr': _stderr.getvalue(),
    'metrics': _capture_metrics(_stdout.getvalue()),
    'figures': _save_figures(),
})
`));
    const captured = payload.figures || {};
    for (const name of Object.keys(captured)) {
      post({ type: 'figure', name: name, data: captured[name] });
    }
    post({
      type: 'result',
      ok: error === null,
      stdout: payload.stdout || '',
      stderr: payload.stderr || '',
      metrics: payload.metrics || {},
      figures: Object.keys(captured),
      error: error === null ? null : (tracebackText || error),
    });
  } catch (e) {
    post({
      type: 'result',
      ok: false,
      stdout: '',
      stderr: '',
      metrics: {},
      figures: [],
      error: String(e && e.message ? e.message : e),
    });
  }
})();
</script>
</body></html>''';
  }
}
