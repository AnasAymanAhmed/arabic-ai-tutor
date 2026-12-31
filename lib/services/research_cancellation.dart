import 'dart:async';

/// Cooperative cancellation for research runs.
///
/// The token is checked between stations and between chapters so an explicit
/// "stop" keeps every chapter that is already written instead of discarding the
/// whole run.
class ResearchCancellation {
  bool _cancelled = false;
  final Completer<void> _cancelledSignal = Completer<void>();

  bool get isCancelled => _cancelled;

  /// Completes the instant [cancel] runs, so a chapter that is waiting on a
  /// slow provider can be released without waiting for its timeout.
  Future<void> get whenCancelled => _cancelledSignal.future;

  void cancel() {
    _cancelled = true;
    if (!_cancelledSignal.isCompleted) _cancelledSignal.complete();
  }

  /// Throws [ResearchCancelledException] when the run has been cancelled.
  void throwIfCancelled() {
    if (_cancelled) throw const ResearchCancelledException();
  }
}

class ResearchCancelledException implements Exception {
  const ResearchCancelledException();

  @override
  String toString() => 'تم إيقاف البحث بأمان.';
}
