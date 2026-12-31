import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Outcome of one headless Pyodide execution.
class PythonExecutionResult {
  final bool ok;
  final String stdout;
  final String? pngBase64;
  final String? error;
  final bool timedOut;
  final bool unavailable;

  const PythonExecutionResult({
    required this.ok,
    this.stdout = '',
    this.pngBase64,
    this.error,
    this.timedOut = false,
    this.unavailable = false,
  });

  const PythonExecutionResult.unavailable([String? reason])
    : ok = false,
      stdout = '',
      pngBase64 = null,
      error = reason ?? 'headless execution is unavailable on this platform',
      timedOut = false,
      unavailable = true;

  const PythonExecutionResult.timedOut()
    : ok = false,
      stdout = '',
      pngBase64 = null,
      error = 'execution timed out',
      timedOut = true,
      unavailable = false;

  bool get hasFigure => (pngBase64 ?? '').trim().isNotEmpty;

  bool get hasMetrics => stdout.trim().isNotEmpty;
}

/// Runs Engine 4's generated simulation code inside a headless Pyodide WebView
/// and captures the real stdout metrics plus a base64 Matplotlib PNG.
///
/// The runner is deliberately best-effort: a timeout (>45s), a missing WebView
/// plugin, or an offline device returns [PythonExecutionResult.unavailable] and
/// the pipeline keeps the clean code block without failing.
class PythonRunnerService {
  PythonRunnerService({Duration? timeout})
    : timeout = timeout ?? const Duration(seconds: 45);

  static const String _pyodideVersion = '0.26.4';
  static const String _cdn =
      'https://cdn.jsdelivr.net/pyodide/v$_pyodideVersion/full/';

  /// Mount point used to attach the invisible WebView to the app overlay.
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  final Duration timeout;
  Future<void> _queue = Future<void>.value();

  bool get isSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Serialises runs: a second request waits for the first WebView to finish.
  Future<PythonExecutionResult> run(String code, {Duration? timeout}) {
    final effective = timeout ?? this.timeout;
    final completer = Completer<PythonExecutionResult>();
    _queue = _queue
        .then((_) async {
          final result = await _execute(code, effective);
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

  Future<PythonExecutionResult> _execute(String code, Duration limit) async {
    if (!isSupported) return const PythonExecutionResult.unavailable();
    final overlay = navigatorKey.currentState?.overlay;
    if (overlay == null) {
      return const PythonExecutionResult.unavailable(
        'no navigator overlay is mounted',
      );
    }
    final controller = WebViewController();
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
            finished.complete(
              PythonExecutionResult(
                ok: decoded['ok'] == true,
                stdout: decoded['stdout']?.toString() ?? '',
                pngBase64: (decoded['png']?.toString() ?? '').isEmpty
                    ? null
                    : decoded['png'].toString(),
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
      entry = OverlayEntry(
        builder: (_) => Positioned(
          left: 0,
          bottom: 0,
          width: 1,
          height: 1,
          child: IgnorePointer(
            child: Opacity(
              opacity: 0.01,
              child: WebViewWidget(controller: controller),
            ),
          ),
        ),
      );
      overlay.insert(entry);
      await controller.loadHtmlString(_document(code), baseUrl: _cdn);
      final result = await finished.future.timeout(limit);
      return result;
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

  static String _document(String code) {
    final encoded = jsonEncode(code);
    return '''<!doctype html>
<html><head><meta charset="utf-8"></head><body>
<script src="${_cdn}pyodide.js"></script>
<script>
const userCode = $encoded;
const post = (payload) => {
  if (window.PyRunner) window.PyRunner.postMessage(JSON.stringify(payload));
};
(async () => {
  try {
    const pyodide = await loadPyodide({ indexURL: '$_cdn' });
    await pyodide.loadPackage(['numpy', 'scipy', 'matplotlib']);
    pyodide.runPython(`
import io, sys, base64
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
_stdout = io.StringIO()
_original_stdout = sys.stdout
sys.stdout = _stdout
plt.show = lambda *args, **kwargs: None
`);
    let error = null;
    try {
      pyodide.runPython(userCode);
    } catch (e) {
      error = String(e && e.message ? e.message : e);
    }
    const stdout = pyodide.runPython(`
import io, base64, sys
sys.stdout = _original_stdout
_png = ''
try:
    _fig = plt.gcf()
    if _fig.get_axes():
        _fig.tight_layout()
        _buf = io.BytesIO()
        _fig.savefig(_buf, format='png', dpi=150, bbox_inches='tight')
        _png = base64.b64encode(_buf.getvalue()).decode('ascii')
except Exception:
    _png = ''
_stdout.getvalue()
`);
    const png = pyodide.runPython('_png');
    post({ ok: error === null, stdout: stdout || '', png: png || '', error: error });
  } catch (e) {
    post({ ok: false, stdout: '', png: '', error: String(e && e.message ? e.message : e) });
  }
})();
</script>
</body></html>''';
  }
}
