import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../utils/app_log.dart';

/// One detached research execution: it belongs to the application, not to the
/// chat screen that started it.
@immutable
class ResearchBackgroundRun {
  final String runId;
  final String chatId;
  final String title;
  final String stage;
  final int startedAtMs;
  final bool stopRequested;

  const ResearchBackgroundRun({
    required this.runId,
    required this.chatId,
    this.title = '',
    this.stage = '',
    this.startedAtMs = 0,
    this.stopRequested = false,
  });

  String get notificationTitle =>
      title.trim().isEmpty ? 'بحث ذاكرلي' : title.trim();

  /// Body of the persistent progress notification (`إشعار التقدم المستمر`).
  String get notificationText {
    if (stopRequested) return '⏹️ جاري إيقاف البحث بأمان...';
    final trimmed = stage.trim();
    return trimmed.isEmpty ? 'خط إنتاج البحث يعمل في الخلفية...' : trimmed;
  }

  ResearchBackgroundRun copyWith({String? stage, bool? stopRequested}) =>
      ResearchBackgroundRun(
        runId: runId,
        chatId: chatId,
        title: title,
        stage: stage ?? this.stage,
        startedAtMs: startedAtMs,
        stopRequested: stopRequested ?? this.stopRequested,
      );

  Map<String, dynamic> toJson() => {
    'runId': runId,
    'chatId': chatId,
    'title': title,
    'stage': stage,
    'startedAt': startedAtMs,
    'stopRequested': stopRequested,
  };

  factory ResearchBackgroundRun.fromJson(Map value) => ResearchBackgroundRun(
    runId: value['runId']?.toString() ?? '',
    chatId: value['chatId']?.toString() ?? '',
    title: value['title']?.toString() ?? '',
    stage: value['stage']?.toString() ?? '',
    startedAtMs: (value['startedAt'] as num?)?.toInt() ?? 0,
    stopRequested: value['stopRequested'] == true,
  );

  @override
  bool operator ==(Object other) =>
      other is ResearchBackgroundRun &&
      other.runId == runId &&
      other.chatId == chatId &&
      other.title == title &&
      other.stage == stage &&
      other.startedAtMs == startedAtMs &&
      other.stopRequested == stopRequested;

  @override
  int get hashCode => Object.hash(
    runId,
    chatId,
    title,
    stage,
    startedAtMs,
    stopRequested,
  );

  @override
  String toString() =>
      'ResearchBackgroundRun($runId, title: $title, stage: $stage)';
}

/// App-level owner of the detached research execution.
///
/// The Android side runs a foreground service with a persistent progress
/// notification and a partial `WakeLock`, so Xiaomi HyperOS / MIUI keeps the
/// CPU and the network alive while the research pipeline runs with the app in
/// the background. Everything is released in [endRun], on finish, on a manual
/// stop, and whenever the platform reports the service is gone.
///
/// The service is a pure state holder on non-Android platforms: a missing
/// plugin is swallowed, so tests and desktop builds never fail on it.
class ResearchBackgroundService {
  ResearchBackgroundService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'zakerly/research_foreground';

  /// Methods understood by `MainActivity` / `ResearchForegroundService`.
  static const String startMethod = 'startResearchForeground';
  static const String updateMethod = 'updateResearchForeground';
  static const String stopMethod = 'stopResearchForeground';

  /// The single app-level instance. It outlives every screen.
  static final ResearchBackgroundService instance = ResearchBackgroundService();

  final MethodChannel _channel;

  final ValueNotifier<ResearchBackgroundRun?> _run = ValueNotifier(null);

  /// The active run, or `null` when nothing is executing.
  ValueListenable<ResearchBackgroundRun?> get runNotifier => _run;

  ResearchBackgroundRun? get activeRun => _run.value;

  bool get isRunning => _run.value != null;

  /// Every platform call issued so far, in order. Kept for diagnostics and
  /// tests; the channel itself is injected in tests.
  final List<MethodCall> platformCalls = <MethodCall>[];

  /// Starts (or restarts) the detached run and brings up the foreground
  /// service with its wake lock.
  Future<ResearchBackgroundRun?> beginRun({
    required String runId,
    required String chatId,
    String title = '',
    String stage = '',
  }) async {
    final run = ResearchBackgroundRun(
      runId: runId,
      chatId: chatId,
      title: title,
      stage: stage,
      startedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
    _run.value = run;
    await _invoke(startMethod, {
      'runId': run.runId,
      'chatId': run.chatId,
      'title': run.notificationTitle,
      'text': run.notificationText,
    });
    return run;
  }

  /// Pushes a new progress line into the persistent notification.
  Future<void> updateStage(String stage) async {
    final current = _run.value;
    if (current == null) return;
    final next = current.copyWith(stage: stage);
    if (next == current) return;
    _run.value = next;
    await _invoke(updateMethod, {
      'runId': next.runId,
      'title': next.notificationTitle,
      'text': next.notificationText,
    });
  }

  /// Keeps the run alive but flags it as stopping, so the notification shows a
  /// safe-stop message instead of looking stalled.
  Future<void> requestStop() async {
    final current = _run.value;
    if (current == null || current.stopRequested) return;
    final next = current.copyWith(stopRequested: true);
    _run.value = next;
    await _invoke(updateMethod, {
      'runId': next.runId,
      'title': next.notificationTitle,
      'text': next.notificationText,
    });
  }

  /// Ends the run: the wake lock is released and the persistent notification is
  /// dismissed. Safe to call twice.
  Future<void> endRun() async {
    final hadRun = _run.value != null;
    _run.value = null;
    if (!hadRun) return;
    await _invoke(stopMethod, const {});
  }

  Future<void> _invoke(String method, Map<String, Object?> arguments) async {
    platformCalls.add(MethodCall(method, arguments));
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // Non-Android host (tests, desktop): the state machine still runs.
    } on PlatformException catch (error) {
      AppLog.error(
        'research-foreground',
        error,
        message: 'تعذر تحديث خدمة البحث في الخلفية',
      );
    }
  }

  @visibleForTesting
  void reset() {
    platformCalls.clear();
    _run.value = null;
  }
}
