/// The evidence certificate of one research run.
///
/// A report may never claim more than this level allows: the level is computed
/// once per run in Dart from the facts Engine 4 actually produced
/// (`executed`, `unavailable`, `protocolExecuted`, `lintIssues`, bound data)
/// plus the dataset alignment verdict, and it travels with the run checkpoint,
/// the report model, the experiments chapter heading and the PDF cover.
library;

/// Why a run did not reach a runtime certificate.
///
/// "Theoretical (no executed run)" hid eight different causes: a station that
/// was never requested, a device without Pyodide, a WebView that never mounted,
/// a 45 s timeout, an exhausted self-healing loop, a blocking linter, a harvest
/// with no aligned series and a writer that shipped no script. The reason is
/// computed in Dart with the level and printed next to it.
enum EvidenceReasonCode {
  notRequested(
    code: 'NOT_REQUESTED',
    english: 'no execution was requested for this run',
    arabic: 'لم يُطلب تنفيذ لهذه الحملة',
  ),
  pyodideUnavailable(
    code: 'PYODIDE_UNAVAILABLE',
    english: 'the Pyodide runtime is unavailable on this device',
    arabic: 'محرك Pyodide غير متاح على هذا الجهاز',
  ),
  webViewUnavailable(
    code: 'WEBVIEW_UNAVAILABLE',
    english: 'the headless WebView could not be mounted',
    arabic: 'تعذّر تركيب عارض WebView غير المرئي',
  ),
  timeout(
    code: 'TIMEOUT',
    english: 'execution exceeded its wall-clock limit',
    arabic: 'تجاوز التنفيذ حده الزمني',
  ),
  healExhausted(
    code: 'HEAL_EXHAUSTED',
    english: 'the self-healing loop exhausted its repairs',
    arabic: 'استُنفدت محاولات الإصلاح الذاتي',
  ),
  lintBlocked(
    code: 'LINT_BLOCKED',
    english: 'the pre-flight linter blocked the script',
    arabic: 'أوقف المدقق القبلي السكربت',
  ),
  noAlignedData(
    code: 'NO_ALIGNED_DATA',
    english: 'no harvested series was aligned to the topic',
    arabic: 'لا توجد سلسلة بيانات محاذية للموضوع',
  ),
  scriptMissing(
    code: 'SCRIPT_MISSING',
    english: 'the writer produced no runnable script',
    arabic: 'لم يُنتج الكاتب سكربتًا قابلًا للتشغيل',
  );

  const EvidenceReasonCode({
    required this.code,
    required this.english,
    required this.arabic,
  });

  /// The stable token printed next to the level (`reason: TIMEOUT`).
  final String code;
  final String english;
  final String arabic;

  String describe({required bool isEnglish}) => isEnglish ? english : arabic;
}

enum EvidenceLevel {
  theoretical(
    label: 'Theoretical',
    arabicLabel: 'نظري',
    definition: 'A design analysis: no script was executed for this report.',
  ),
  staticallyVerified(
    label: 'Statically Verified',
    arabicLabel: 'تحقق ثابت',
    definition:
        'The protocol passed the deterministic pre-flight linter but was '
        'never executed.',
  ),
  runtimeVerified(
    label: 'Runtime Verified',
    arabicLabel: 'تحقق بالتنفيذ',
    definition:
        'The protocol ran headlessly (Pyodide, SEED = 42) and printed its own '
        'metrics.',
  ),
  empiricallyValidated(
    label: 'Empirically Validated',
    arabicLabel: 'مثبت تجريبيا',
    definition:
        'The protocol ran on harvested data that passed the topic alignment '
        'audit.',
  );

  const EvidenceLevel({
    required this.label,
    required this.arabicLabel,
    required this.definition,
  });

  final String label;
  final String arabicLabel;

  /// One-line definition of what this level licenses.
  final String definition;

  int rank() => index;

  bool allows(EvidenceLevel other) => other.rank() <= rank();

  /// Parses the English or Arabic label printed in a document.
  static EvidenceLevel? tryParse(String? raw) {
    final value = (raw ?? '').trim().toLowerCase();
    if (value.isEmpty) return null;
    for (final level in values) {
      if (level.name.toLowerCase() == value) return level;
      if (level.label.toLowerCase() == value) return level;
      if (level.arabicLabel == value) return level;
    }
    return null;
  }

  /// The English words that certify this level's qualifier.
  String qualifier({required bool isEnglish}) => switch (this) {
    EvidenceLevel.theoretical => isEnglish
        ? 'no executed run'
        : 'لا يوجد تنفيذ',
    EvidenceLevel.staticallyVerified => isEnglish
        ? 'pre-flight linter passed, not executed'
        : 'اجتاز المدقق القبلي دون تنفيذ',
    EvidenceLevel.runtimeVerified => 'SEED = 42, Pyodide',
    EvidenceLevel.empiricallyValidated => isEnglish
        ? 'SEED = 42, Pyodide, aligned real data'
        : 'SEED = 42، Pyodide، بيانات حقيقية محاذية',
  };

  /// `Evidence level: Runtime Verified (SEED = 42, Pyodide)`.
  String line({required bool isEnglish}) => isEnglish
      ? 'Evidence level: $label (${qualifier(isEnglish: true)})'
      : 'مستوى الدليل: $arabicLabel (${qualifier(isEnglish: false)})';
}

/// The certificate a run carries: the level plus the facts it was derived from.
class EvidenceCertificate {
  const EvidenceCertificate({
    required this.level,
    this.dataAligned = false,
    this.reason = '',
    this.reasonCode,
  });

  /// No run at all: the strictest level, used by an export that carries no
  /// certificate.
  static const EvidenceCertificate theoretical = EvidenceCertificate(
    level: EvidenceLevel.theoretical,
  );

  final EvidenceLevel level;
  final bool dataAligned;

  /// Developer-facing explanation of the transition (never reader-facing).
  final String reason;

  /// Why the run stopped below a runtime certificate (G4). Printed next to the
  /// level, so the reader knows which of the eight causes applies.
  final EvidenceReasonCode? reasonCode;

  /// The single deterministic computation of the certificate:
  ///
  /// * no run, `unavailable` or `!executed` → [EvidenceLevel.theoretical]
  /// * the linter passed but nothing ran → [EvidenceLevel.staticallyVerified]
  /// * `executed` → [EvidenceLevel.runtimeVerified]
  /// * `executed` on aligned real data → [EvidenceLevel.empiricallyValidated]
  factory EvidenceCertificate.fromFacts({
    required bool hasRun,
    required bool unavailable,
    required bool executed,
    required bool dataAligned,
    required bool lintPassed,
    EvidenceReasonCode? reasonCode,
  }) {
    if (!hasRun) {
      return EvidenceCertificate(
        level: EvidenceLevel.theoretical,
        reason: 'no experiment run was produced',
        reasonCode: reasonCode ?? EvidenceReasonCode.notRequested,
      );
    }
    if (unavailable) {
      return EvidenceCertificate(
        level: EvidenceLevel.theoretical,
        reason: 'headless execution is unavailable on this device',
        reasonCode: reasonCode ?? EvidenceReasonCode.pyodideUnavailable,
      );
    }
    if (!executed) {
      return EvidenceCertificate(
        level: lintPassed
            ? EvidenceLevel.staticallyVerified
            : EvidenceLevel.theoretical,
        reason: lintPassed
            ? 'the protocol passed the pre-flight linter and never executed'
            : 'the protocol failed the pre-flight linter and never executed',
        reasonCode:
            reasonCode ??
            (lintPassed
                ? EvidenceReasonCode.notRequested
                : EvidenceReasonCode.lintBlocked),
      );
    }
    if (!dataAligned) {
      return const EvidenceCertificate(
        level: EvidenceLevel.runtimeVerified,
        reason: 'the executed protocol ran on a synthetic or unaligned series',
      );
    }
    return const EvidenceCertificate(
      level: EvidenceLevel.empiricallyValidated,
      dataAligned: true,
      reason: 'the executed protocol ran on harvested data aligned to the topic',
    );
  }

  /// The single deterministic derivation of [EvidenceReasonCode] from the facts
  /// Engine 4 records. `null` means the run reached a runtime certificate.
  static EvidenceReasonCode? reasonFromFacts({
    required bool hasRun,
    required bool unavailable,
    required bool executed,
    required bool lintPassed,
    required bool scriptPresent,
    required bool misalignedHarvest,
    int healAttempts = 0,
    int maxHealAttempts = 3,
    String note = '',
  }) {
    if (!hasRun) return EvidenceReasonCode.notRequested;
    if (executed) return null;
    if (unavailable) {
      final lower = note.toLowerCase();
      if (lower.contains('webview')) return EvidenceReasonCode.webViewUnavailable;
      return EvidenceReasonCode.pyodideUnavailable;
    }
    final lower = note.toLowerCase();
    if (lower.contains('timeout') || lower.contains('timed out')) {
      return EvidenceReasonCode.timeout;
    }
    if (healAttempts >= maxHealAttempts) return EvidenceReasonCode.healExhausted;
    if (!lintPassed) return EvidenceReasonCode.lintBlocked;
    if (misalignedHarvest) return EvidenceReasonCode.noAlignedData;
    if (!scriptPresent) return EvidenceReasonCode.scriptMissing;
    return EvidenceReasonCode.notRequested;
  }

  /// `Evidence level: Theoretical (no executed run) — reason: NO_ALIGNED_DATA`.
  String line({required bool isEnglish}) {
    final base = level.line(isEnglish: isEnglish);
    final code = reasonCode;
    if (code == null) return base;
    return isEnglish
        ? '$base — reason: ${code.code}'
        : '$base — السبب: ${code.code}';
  }

  /// Inserts the certificate line right below the chapter heading (or at the
  /// top of a heading-less section). Idempotent.
  String applyToChapter(String chapter, {required bool isEnglish}) {
    final text = chapter.trimRight();
    if (text.trim().isEmpty) return chapter;
    final marker = line(isEnglish: true);
    final arabic = line(isEnglish: false);
    if (text.contains(marker) || text.contains(arabic)) return text;
    final heading = RegExp(r'^#{1,6}[^\n]*\n').firstMatch(text);
    final certificateLine = line(isEnglish: isEnglish);
    if (heading == null) return '$certificateLine\n\n$text';
    final end = heading.end;
    return '${text.substring(0, end)}\n$certificateLine\n${text.substring(end)}';
  }

  Map<String, dynamic> toJson() => {
    'level': level.name,
    'label': level.label,
    'rank': level.rank(),
    'dataAligned': dataAligned,
    'reason': reason,
    'reasonCode': reasonCode?.code,
    'reasonDetail': reasonCode == null
        ? null
        : reasonCode!.describe(isEnglish: true),
  };
}
