/// The evidence certificate of one research run.
///
/// A report may never claim more than this level allows: the level is computed
/// once per run in Dart from the facts Engine 4 actually produced
/// (`executed`, `unavailable`, `protocolExecuted`, `lintIssues`, bound data)
/// plus the dataset alignment verdict, and it travels with the run checkpoint,
/// the report model, the experiments chapter heading and the PDF cover.
library;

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
  }) {
    if (!hasRun) {
      return const EvidenceCertificate(
        level: EvidenceLevel.theoretical,
        reason: 'no experiment run was produced',
      );
    }
    if (unavailable) {
      return const EvidenceCertificate(
        level: EvidenceLevel.theoretical,
        reason: 'headless execution is unavailable on this device',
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

  String line({required bool isEnglish}) =>
      level.line(isEnglish: isEnglish);

  /// Inserts the certificate line right below the chapter heading (or at the
  /// top of a heading-less section). Idempotent.
  String applyToChapter(String chapter, {required bool isEnglish}) {
    final text = chapter.trimRight();
    if (text.trim().isEmpty) return chapter;
    final marker = level.line(isEnglish: true);
    final arabic = level.line(isEnglish: false);
    if (text.contains(marker) || text.contains(arabic)) return text;
    final heading = RegExp(r'^#{1,6}[^\n]*\n').firstMatch(text);
    final line = level.line(isEnglish: isEnglish);
    if (heading == null) return '$line\n\n$text';
    final end = heading.end;
    return '${text.substring(0, end)}\n$line\n${text.substring(end)}';
  }

  Map<String, dynamic> toJson() => {
    'level': level.name,
    'label': level.label,
    'rank': level.rank(),
    'dataAligned': dataAligned,
    'reason': reason,
  };
}
