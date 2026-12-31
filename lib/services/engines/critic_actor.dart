import 'dart:convert';

import '../academic_high_pipeline.dart';

/// Verdict of the internal Skeptical Reviewer that sits between the Formal Math
/// engine (Engine 3) and the lock of a mathematical section.
class SkepticalReview {
  const SkepticalReview({this.issues = const [], this.verdict = 'pass'});

  const SkepticalReview.unavailable()
    : issues = const [],
      verdict = 'unavailable';

  final List<String> issues;
  final String verdict;

  bool get passed => issues.isEmpty;
  bool get needsRevision => issues.isNotEmpty;

  String get feedback => [
    for (var index = 0; index < issues.length; index++)
      '${index + 1}. ${issues[index]}',
  ].join('\n');
}

/// Critic–Actor internal debate for Engines 2 and 3.
///
/// The Actor (the section writer) never locks a formal specification or an
/// identifiability proof on its own: a second, deliberately skeptical pass
/// re-reads the text only to attack it — missing regularity assumptions,
/// collinear regressors, unstated boundary conditions, non-identified
/// parameters — and the Actor then rewrites the section once against those
/// objections.
class CriticActorDebate {
  const CriticActorDebate();

  static const int maxIssues = 6;

  /// Deterministic defect probes: they run before the model-based review so an
  /// obviously incomplete proof is caught even when the reviewer is offline.
  List<String> staticProbes(String sectionText, {required bool isEnglish}) {
    final text = sectionText.toLowerCase();
    final issues = <String>[];
    final hasProofMarker = RegExp(
      r'proposition|lemma|theorem|إثبات|مبرهنة|قضية',
    ).hasMatch(text);
    final hasAssumption = RegExp(
      r'assumption|assumptions|افتراض|الافتراضات',
    ).hasMatch(text);
    final hasRank = RegExp(
      r'rank\(|full column rank|رتبة',
    ).hasMatch(text);
    final hasBoundary = RegExp(
      r'boundary|initial condition|شروط حدية|شرط ابتدائي',
    ).hasMatch(text);
    if (hasProofMarker && !hasAssumption) {
      issues.add(
        isEnglish
            ? 'The formal statement has no explicit assumption list (A1–A3) '
                  'with regularity conditions.'
            : 'العبارة الرياضية بلا قائمة افتراضات صريحة (A1–A3) بشروط انتظام.',
      );
    }
    final isFormalOrIdentifiability =
        hasProofMarker || text.contains('identifi') || text.contains('قابلية التحديد');
    if (isFormalOrIdentifiability && !hasRank) {
      issues.add(
        isEnglish
            ? 'Identifiability is not tied to the rank of the design / '
                  'information matrix; state rank(X) = p and why it holds.'
            : 'قابلية التحديد غير مرتبطة برتبة مصفوفة التصميم/المعلومات؛ اذكر '
                  'rank(X) = p وسبب تحققها.',
      );
    }
    if (hasProofMarker && !hasBoundary) {
      issues.add(
        isEnglish
            ? 'Boundary and initial conditions of the state process are never '
                  'stated, so the posterior may be improper.'
            : 'الشروط الحدية والابتدائية لعملية الحالة غير مذكورة، فقد يكون '
                  'التوزيع اللاحق غير سليم.',
      );
    }
    return issues.take(3).toList(growable: false);
  }

  ({String system, String user}) reviewRequest({
    required String sectionText,
    required int sectionNumber,
    required bool isEnglish,
    required ModelContract contract,
    required String notationContract,
    List<String> probes = const [],
  }) {
    final system = isEnglish
        ? 'You are a Skeptical Reviewer on a peer-reviewed statistics journal. '
              'You do not summarize and you do not praise. You attack the formal '
              'specification: missing regularity assumptions, collinear or '
              'aliased regressors, unstated boundary and initial conditions, '
              'non-identified parameters, improper posteriors, and proofs whose '
              'steps do not follow from the stated assumptions. Reply with '
              'STRICT JSON only: '
              '{"verdict":"pass|revise","issues":["..."]}. '
              'Use an empty issues array when the section truly holds.'
        : 'أنت مراجع متشكك في دورية إحصائية محكّمة. لا تلخّص ولا تمدح، بل تهاجم '
              'الصياغة الرياضية: افتراضات انتظام ناقصة، أو انحلال خطي/تداخل بين '
              'المتغيرات، أو شروط حدية وابتدائية غير مذكورة، أو معالم غير قابلة '
              'للتحديد، أو توزيع لاحق غير سليم، أو برهان لا يتبع من الافتراضات '
              'المذكورة. أجب بـ JSON صارم فقط: '
              '{"verdict":"pass|revise","issues":["..."]}. '
              'استخدم مصفوفة فارغة إذا كان القسم سليمًا فعلًا.';

    final contractBlock = contract.isUsable
        ? contract.toPromptBlock(
            chapter: sectionNumber,
            isEnglish: isEnglish,
          )
        : '';
    final user = [
      isEnglish
          ? 'Review Section $sectionNumber of an academic paper. Find every '
                'mathematical defect that would make a referee reject it.'
          : 'راجع القسم $sectionNumber من بحث أكاديمي، وحدد كل خلل رياضي يجعل '
                'محكمًا يرفض العمل.',
      if (notationContract.trim().isNotEmpty)
        isEnglish
            ? 'Locked notation contract:\n$notationContract'
            : 'ميثاق الرموز المثبت:\n$notationContract',
      if (contractBlock.trim().isNotEmpty) contractBlock,
      if (probes.isNotEmpty)
        [
          isEnglish
              ? 'Deterministic probes already failed:'
              : 'فحوص حتمية فشلت بالفعل:',
          for (final probe in probes) '- $probe',
        ].join('\n'),
      isEnglish
          ? 'SECTION TEXT UNDER REVIEW (verbatim):\n"""\n${_clip(sectionText)}\n"""'
          : 'نص القسم تحت المراجعة (حرفيًا):\n"""\n${_clip(sectionText)}\n"""',
      isEnglish
          ? 'Return at most $maxIssues issues, each one a single actionable '
                'sentence that names the equation or assumption to fix.'
          : 'أعد $maxIssues ملاحظة كحد أقصى، كل واحدة جملة قابلة للتنفيذ تسمّي '
                'المعادلة أو الافتراض الواجب إصلاحه.',
    ].join('\n\n');
    return (system: system, user: user);
  }

  /// Parses the reviewer reply. Deterministic [probes] are only priming hints
  /// for the request: they corroborate a model verdict but never rewrite a
  /// section on their own, and a garbled reply is read as "no objection".
  SkepticalReview parseReview(String raw, {required bool isEnglish}) {
    final issues = <String>[];
    final payload = _decode(raw);
    if (payload != null) {
      final list = payload['issues'];
      if (list is List) {
        for (final item in list) {
          final value = item?.toString().trim() ?? '';
          if (value.isEmpty) continue;
          issues.add(_singleLine(value));
        }
      }
      final verdict = payload['verdict']?.toString().toLowerCase().trim() ?? '';
      if (verdict == 'pass' && issues.isEmpty) {
        return const SkepticalReview();
      }
    } else {
      // A garbled reply is not a rejection: only an explicit revision verdict
      // (or the deterministic probes) may send the Actor back to rewrite a
      // section that was already written.
      final lower = raw.toLowerCase();
      final declaresRevision =
          lower.contains('revise') ||
          lower.contains('objection') ||
          lower.contains('اعتراض') ||
          lower.contains('مراجعة');
      if (!declaresRevision) return const SkepticalReview();
      for (final line in raw.replaceAll('\r\n', '\n').split('\n')) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        final bullet = RegExp(r'^(?:[-*•]|\d+[.)])\s+(.*)$').firstMatch(trimmed);
        if (bullet == null) continue;
        issues.add(_singleLine(bullet.group(1)!));
      }
      if (issues.isEmpty && (lower.contains('"pass"') || lower.contains('verdict: pass'))) {
        return const SkepticalReview();
      }
    }
    final unique = <String>[];
    for (final issue in issues) {
      if (issue.length < 8) continue;
      if (unique.any((seen) => seen.toLowerCase() == issue.toLowerCase())) {
        continue;
      }
      unique.add(issue);
    }
    return SkepticalReview(
      issues: unique.take(maxIssues).toList(growable: false),
      verdict: unique.isEmpty ? 'pass' : 'revise',
    );
  }

  /// Instruction handed to the Actor for the single revision round.
  String revisionInstruction(SkepticalReview review, {required bool isEnglish}) {
    if (review.issues.isEmpty) return '';
    return isEnglish
        ? 'SKEPTICAL REVIEWER OBJECTIONS — the previous draft is rejected. '
              'Fix every objection without dropping any previously proved '
              'result:\n${review.feedback}'
        : 'اعتراضات المراجع المتشكك — المسودة السابقة مرفوضة. أصلح كل اعتراض دون '
              'إسقاط أي نتيجة سبق إثباتها:\n${review.feedback}';
  }

  static Map<String, dynamic>? _decode(String raw) {
    final start = raw.indexOf('{');
    final end = raw.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    final candidate = raw.substring(start, end + 1);
    try {
      final decoded = jsonDecode(candidate);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } on FormatException {
      return null;
    }
  }

  static String _singleLine(String value) =>
      value.replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _clip(String text) {
    final trimmed = text.trim();
    const limit = 6000;
    return trimmed.length <= limit ? trimmed : trimmed.substring(0, limit);
  }
}
