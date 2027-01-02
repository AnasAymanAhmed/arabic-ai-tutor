/// Wall-clock limits, output budgets and the deterministic seed shared by the
/// research pipeline and the on-device model.
///
/// Single source of truth: a value that must stay identical between two
/// services lives here instead of being retyped. Values that only look alike
/// but bound a different operation keep a separate member on purpose.
abstract final class ResearchLimits {
  /// One academic chapter request (Engine 2/3, the math validator, the
  /// mathematics engine). 240 s: a 90 s socket timeout used to be misread as an
  /// exhausted key.
  static const chapterTimeout = Duration(seconds: 240);

  /// A whole generation call, including the retry-free failover budget.
  static const generationTimeout = Duration(seconds: 240);

  /// A single attempt that produces no byte for 90 s is a stall: the run fails
  /// over to the next key of the same provider/tier before any cross-tier
  /// backup is considered.
  static const stallWatchdog = Duration(seconds: 90);

  /// The pre-Engine-5 recovery pass for a defective chapter.
  static const selfHealingTimeout = Duration(seconds: 90);

  /// One headless Pyodide execution of the Engine 4 protocol.
  static const pythonRunTimeout = Duration(seconds: 45);

  /// One Tavily/OpenAlex/CrossRef search request.
  static const searchTimeout = Duration(seconds: 45);

  /// One on-device model operation (install, activate, open a session).
  /// Deliberately its own member: same 45 s wall, a different operation.
  static const offlineOpTimeout = Duration(seconds: 45);

  /// The Engine 4 experiment planning call.
  static const experimentsTimeout = Duration(seconds: 180);

  /// One execution of the generated experiment script.
  static const experimentsExecutionTimeout = Duration(seconds: 45);

  /// The output-token ceiling every academic call asks for.
  static const maxOutputTokens = 8192;

  /// The deterministic seed of the Engine 4 protocol.
  static const seed = 42;
}
