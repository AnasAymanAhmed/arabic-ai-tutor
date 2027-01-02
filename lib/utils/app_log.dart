import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

/// One line of the in-app log. Serialised as a JSON object with exactly the
/// fields `t`, `lvl`, `stage`, `provider`, `msg`, `err` and `stack`.
@immutable
class AppLogEntry {
  const AppLogEntry({
    required this.time,
    required this.level,
    required this.stage,
    required this.provider,
    required this.message,
    this.error,
    this.stack,
  });

  final DateTime time;
  final String level;
  final String stage;
  final String provider;
  final String message;
  final String? error;
  final String? stack;

  Map<String, dynamic> toJson() => {
    't': time.toIso8601String(),
    'lvl': level,
    'stage': stage,
    'provider': provider,
    'msg': message,
    if (error != null) 'err': error,
    if (stack != null) 'stack': stack,
  };

  String toLine() => jsonEncode(toJson());

  static AppLogEntry? tryParse(String line) {
    try {
      final decoded = jsonDecode(line);
      if (decoded is! Map) return null;
      return AppLogEntry(
        time:
            DateTime.tryParse(decoded['t'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        level: decoded['lvl'] as String? ?? 'info',
        stage: decoded['stage'] as String? ?? '',
        provider: decoded['provider'] as String? ?? '',
        message: decoded['msg'] as String? ?? '',
        error: decoded['err'] as String?,
        stack: decoded['stack'] as String?,
      );
    } on Object {
      return null;
    }
  }
}

/// Where the buffered lines go. Swapped in tests by [AppLog.debugSetSink].
abstract class AppLogSink {
  Future<void> append(String line);

  Future<String> readAll();

  Future<void> clear();
}

/// Release-APK black box: a JSON-lines file under `<documents>/logs/`, an
/// in-memory ring buffer and redaction of every credential it can recognise.
///
/// Nothing here throws: a log write failing is never allowed to break the app,
/// so an unusable documents directory degrades to memory only.
class AppLog {
  AppLog._();

  static const int maxEntries = 200;
  static const int maxFileBytes = 256 * 1024;
  static const String logDirectoryName = 'logs';
  static const String fileName = 'zakerly.log';
  static const String rotatedFileName = 'zakerly.old.log';
  static const String redactionMark = '***';

  static final List<AppLogEntry> _entries = <AppLogEntry>[];
  static final List<String> _pending = <String>[];
  static AppLogSink? _sinkOverride;
  static AppLogSink? _defaultSink;
  static DirectoryProvider? _directoryProviderOverride;
  static Future<void>? _flushing;
  static bool _lifecycleHooked = false;

  static final RegExp _geminiKey = RegExp(r'AIza[0-9A-Za-z_\-]{20,}');
  static final RegExp _geminiQuotaKey = RegExp(r'AQ\.[A-Za-z0-9_\-.]{10,}');
  static final RegExp _groqKey = RegExp(r'gsk_[0-9A-Za-z]{20,}');
  static final RegExp _openRouterKey = RegExp(r'sk-or-[0-9A-Za-z_\-]{10,}');
  static final RegExp _mistralKey = RegExp(r'\bsk-[0-9A-Za-z]{20,}');
  static final RegExp _tavilyKey = RegExp(r'tvly-[0-9A-Za-z_\-]{10,}');
  static final RegExp _uuidKey = RegExp(
    r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}',
  );
  static final RegExp _bareKey = RegExp(
    r'(?<![0-9A-Za-z_\-])[0-9A-Za-z]{32}(?![0-9A-Za-z_\-])',
  );
  static final RegExp _querySecret = RegExp(
    r'([?&](?:key|api_key|apikey|access_token|token)=)[^&\s\x27\x22>)]+',
    caseSensitive: false,
  );
  static final RegExp _authorizationHeader = RegExp(
    r'(authorization\s*[:=]\s*)(?:bearer\s+)?[^\s\x27\x22,;]+',
    caseSensitive: false,
  );
  static final RegExp _bearerToken = RegExp(
    r'(bearer\s+)[^\s\x27\x22,;]+',
    caseSensitive: false,
  );

  /// Masks every credential shape the parser recognises, plus query-string and
  /// `Authorization` secrets. Applied to the message, the error, the stack and
  /// the provider before anything is written.
  static String redact(String? value) {
    if (value == null || value.isEmpty) return '';
    var text = value;
    text = text.replaceAll(_authorizationHeader, '${redactionMark}header');
    text = text.replaceAllMapped(_bearerToken, (m) => '${m[1]}$redactionMark');
    text = text.replaceAllMapped(
      _querySecret,
      (m) => '${m[1]}$redactionMark',
    );
    for (final pattern in [
      _geminiQuotaKey,
      _geminiKey,
      _groqKey,
      _openRouterKey,
      _tavilyKey,
      _mistralKey,
      _uuidKey,
      _bareKey,
    ]) {
      text = text.replaceAll(pattern, redactionMark);
    }
    return text;
  }

  /// Records a handled error. [stage] names the area (`chat`, `export`, …).
  static void error(
    String stage,
    Object error, {
    StackTrace? stack,
    String? message,
    String? provider,
  }) {
    _add(
      AppLogEntry(
        time: DateTime.now(),
        level: 'error',
        stage: redact(stage),
        provider: redact(provider),
        message: redact(message ?? error.toString()),
        error: redact(error.toString()),
        stack: stack == null ? null : redact(stack.toString()),
      ),
    );
  }

  /// Records a milestone worth seeing next to the errors (a fallback, a
  /// rejected key, a stopped station).
  static void info(String stage, String message, {String? provider}) {
    _add(
      AppLogEntry(
        time: DateTime.now(),
        level: 'info',
        stage: redact(stage),
        provider: redact(provider),
        message: redact(message),
      ),
    );
  }

  /// Newest first.
  static List<AppLogEntry> get recent => List<AppLogEntry>.unmodifiable(
    _entries.reversed.toList(growable: false),
  );

  /// Newest first, one JSON object per line.
  static String exportText() =>
      _entries.reversed.map((entry) => entry.toLine()).join('\n');

  static Future<void> clear() async {
    _entries.clear();
    _pending.clear();
    try {
      final sink = _activeSink();
      if (sink != null) await sink.clear();
    } on Object {
      // Memory is already empty; a failing file must not surface.
    }
  }

  /// Writes every buffered line. Rotation happens here, so one long session
  /// keeps at most two files.
  static Future<void> flush() async {
    // An entry added while a flush is running must not be stranded: wait for
    // the running pass and start another one if new lines arrived meanwhile.
    while (true) {
      final inFlight = _flushing;
      if (inFlight != null) {
        await inFlight;
        continue;
      }
      if (_pending.isEmpty) return;
      final flushing = _flushPending();
      _flushing = flushing;
      try {
        await flushing;
      } finally {
        _flushing = null;
      }
    }
  }

  static Future<void> _flushPending() async {
    if (_pending.isEmpty) return;
    final sink = _activeSink();
    if (sink == null) {
      _pending.clear();
      return;
    }
    final lines = List<String>.of(_pending);
    _pending.clear();
    try {
      for (final line in lines) {
        await sink.append(line);
      }
    } on Object {
      // Degrade silently: the ring buffer still holds the entries.
    }
  }

  /// Flushes whenever the app stops being in the foreground.
  static void attachLifecycle() {
    if (_lifecycleHooked) return;
    _lifecycleHooked = true;
    try {
      WidgetsBinding.instance.addObserver(_LifecycleFlusher());
    } on Object {
      // No binding yet (tests): the caller still flushes manually.
    }
  }

  @visibleForTesting
  static void debugSetSink(AppLogSink? sink) {
    _sinkOverride = sink;
    _defaultSink = null;
    _pending.clear();
  }

  /// Points the file sink at [directory]; pass a throwing provider to exercise
  /// the memory-only degradation.
  @visibleForTesting
  static void debugSetDirectoryProvider(DirectoryProvider? provider) {
    _directoryProviderOverride = provider;
    _defaultSink = null;
    _pending.clear();
  }

  @visibleForTesting
  static void debugReset() {
    _entries.clear();
    _pending.clear();
    _sinkOverride = null;
    _defaultSink = null;
    _directoryProviderOverride = null;
  }

  @visibleForTesting
  static List<String> get pendingLines => List<String>.unmodifiable(_pending);

  static void _add(AppLogEntry entry) {
    _entries.add(entry);
    if (_entries.length > maxEntries) {
      _entries.removeRange(0, _entries.length - maxEntries);
    }
    _pending.add(entry.toLine());
    unawaited(flush());
  }

  static AppLogSink? _activeSink() {
    final override = _sinkOverride;
    if (override != null) return override;
    return _defaultSink ??= _FileLogSink(
      directoryProvider:
          _directoryProviderOverride ?? _defaultLogDirectory,
    );
  }

  static Future<Directory?> _defaultLogDirectory() async {
    try {
      final documents = await getApplicationDocumentsDirectory();
      return Directory('${documents.path}/$logDirectoryName');
    } on Object {
      return null;
    }
  }
}

typedef DirectoryProvider = Future<Directory?> Function();

class _LifecycleFlusher with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(AppLog.flush());
    }
  }
}

class _FileLogSink implements AppLogSink {
  _FileLogSink({required this.directoryProvider});

  final DirectoryProvider directoryProvider;
  bool _unavailable = false;

  Future<File?> _file() async {
    if (_unavailable) return null;
    final directory = await directoryProvider();
    if (directory == null) {
      _unavailable = true;
      return null;
    }
    try {
      if (!await directory.exists()) await directory.create(recursive: true);
    } on Object {
      _unavailable = true;
      return null;
    }
    return File('${directory.path}/${AppLog.fileName}');
  }

  @override
  Future<void> append(String line) async {
    final file = await _file();
    if (file == null) return;
    final payload = utf8.encode('$line\n');
    try {
      final exists = await file.exists();
      final length = exists ? await file.length() : 0;
      if (length + payload.length > AppLog.maxFileBytes) {
        await _rotate(file);
      }
      await file.writeAsBytes(
        payload,
        mode: FileMode.append,
        flush: false,
      );
    } on Object {
      _unavailable = true;
    }
  }

  Future<void> _rotate(File file) async {
    final rotated = File(
      '${file.parent.path}/${AppLog.rotatedFileName}',
    );
    if (await rotated.exists()) await rotated.delete();
    if (await file.exists()) await file.rename(rotated.path);
  }

  @override
  Future<String> readAll() async {
    final file = await _file();
    if (file == null) return '';
    try {
      if (!await file.exists()) return '';
      return await file.readAsString();
    } on Object {
      return '';
    }
  }

  @override
  Future<void> clear() async {
    final file = await _file();
    if (file == null) return;
    for (final target in [file, File('${file.parent.path}/${AppLog.rotatedFileName}')]) {
      try {
        if (await target.exists()) await target.delete();
      } on Object {
        // Nothing else to do: the next append recreates the file.
      }
    }
  }
}
