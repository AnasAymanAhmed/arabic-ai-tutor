/// Deterministic claim / evidence ledger (no model call).
///
/// The evidence certificate governs claims of *strength* and the citation
/// auditor governs claims carried by a reference, but a numeric claim with
/// neither a citation nor an executed measurement was still printed as a result.
/// This ledger binds every claim sentence to literature, runtime evidence or an
/// appendix table, and marks the ones that bind to nothing.
library;

/// What a claim sentence is bound to.
enum ClaimBinding {
  literature('literature'),
  runtime('runtime'),
  table('table'),
  none('none');

  const ClaimBinding(this.label);

  final String label;
}

/// One row of the ledger.
class ClaimLedgerEntry {
  const ClaimLedgerEntry({
    required this.chapter,
    required this.claim,
    required this.binding,
    required this.evidenceId,
    required this.numeric,
  });

  final String chapter;
  final String claim;
  final ClaimBinding binding;
  final String evidenceId;

  /// True when the claim carries at least one number.
  final bool numeric;

  bool get passed => binding != ClaimBinding.none;

  String describe() =>
      '[${passed ? 'PASS' : 'FAIL'}] $chapter · ${binding.label}'
      '${evidenceId.isEmpty ? '' : ' · $evidenceId'} — $claim';

  Map<String, dynamic> toJson() => {
    'chapter': chapter,
    'claim': claim,
    'binding': binding.label,
    'evidenceId': evidenceId,
    'numeric': numeric,
    'status': passed ? 'PASS' : 'FAIL',
  };
}

/// The developer-facing outcome of one ledger pass.
class ClaimLedgerReport {
  const ClaimLedgerReport({this.entries = const [], this.repaired = 0});

  static const ClaimLedgerReport empty = ClaimLedgerReport();

  final List<ClaimLedgerEntry> entries;

  /// How many unbound numeric claims received the deterministic marker.
  final int repaired;

  List<ClaimLedgerEntry> get failures =>
      [for (final entry in entries) if (!entry.passed) entry];

  int get boundCount => entries.where((entry) => entry.passed).length;

  int get unboundCount => entries.length - boundCount;

  /// Unbound claims that carry a number: the ones the report may not print as a
  /// result (G7 status page).
  int get unboundNumeric =>
      entries.where((entry) => !entry.passed && entry.numeric).length;

  bool get isClean => unboundCount == 0;

  String summary({required bool isEnglish}) => isEnglish
      ? 'Claim ledger: ${entries.length} claims · $boundCount bound · '
            '$unboundCount unbound · $repaired marked'
      : 'سجل الادعاءات: ${entries.length} ادعاء · $boundCount مربوط · '
            '$unboundCount غير مربوط · $repaired موسوم';

  Map<String, dynamic> toJson() => {
    'claims': entries.length,
    'bound': boundCount,
    'unbound': unboundCount,
    'repaired': repaired,
    'entries': [for (final entry in entries) entry.toJson()],
  };
}

class ClaimEvidenceLedger {
  const ClaimEvidenceLedger({
    this.marker = '(modelled estimate)',
    this.arabicMarker = '(تقدير نموذجي)',
    this.theoreticalMarker = '(theoretical, not executed)',
    this.arabicTheoreticalMarker = '(نظري غير منفّذ)',
    this.closingUnboundThreshold = 3,
  });

  final String marker;
  final String arabicMarker;
  final String theoreticalMarker;
  final String arabicTheoreticalMarker;

  /// A chapter with no bound claim and at least this many unbound ones gets one
  /// deterministic closing sentence.
  final int closingUnboundThreshold;

  static final RegExp _fence = RegExp(r'^\s*```');
  static final RegExp _heading = RegExp(r'^\s{0,3}#{1,2}\s+(.*)$');
  static final RegExp _citation = RegExp(r'\[(\d{1,4})\](?!\()');
  static final RegExp _sentenceBreak = RegExp(r'(?<=[.!?؟])\s+');
  static final RegExp _number = RegExp(r'\d+(?:[.,]\d+)?');
  static final RegExp _tableRow = RegExp(r'^\s*\|');

  static const List<String> metricNames = [
    'rmse',
    'mae',
    'mape',
    'crps',
    'waic',
    'elpd',
    'ess',
    'r2',
    'r²',
    'mase',
    'coverage',
    'p-value',
    'p value',
    'gain',
    'uplift',
    'improvement',
    'reduction',
  ];

  static const List<String> resultVerbs = [
    'shows',
    'show',
    'achieves',
    'achieve',
    'reduces',
    'reduce',
    'improves',
    'improve',
    'outperforms',
    'outperform',
    'proves',
    'prove',
    'demonstrates',
    'confirms',
    'يحقق',
    'يقلل',
    'يحسن',
    'يتفوق',
    'يثبت',
    'يؤكد',
  ];

  /// Canonical form of a printed number (`0.420`, `0.42`, `12`, `12%`, `1,5`).
  static String canonical(String raw) {
    final cleaned = raw.replaceAll(',', '.').replaceAll('%', '').trim();
    final value = double.tryParse(cleaned);
    if (value == null) return raw.trim();
    if (value == value.roundToDouble() && value.abs() < 1e15) {
      return value.toStringAsFixed(0);
    }
    return value
        .toStringAsFixed(6)
        .replaceAll(RegExp(r'0+$'), '')
        .replaceAll(RegExp(r'\.$'), '');
  }

  /// Every canonical number in [text].
  static Set<String> numbersIn(String text) => {
    for (final match in _number.allMatches(text)) canonical(match.group(0)!),
  };

  /// Flattens an executed `__METRICS_JSON__` payload into its numbers.
  static Set<String> payloadNumbers(Object? payload) {
    final numbers = <String>{};
    void walk(Object? value) {
      if (value is num) {
        numbers.add(canonical('$value'));
        return;
      }
      if (value is Map) {
        for (final entry in value.entries) {
          walk(entry.value);
        }
        return;
      }
      if (value is Iterable) {
        for (final item in value) {
          walk(item);
        }
        return;
      }
      if (value is String) numbers.addAll(numbersIn(value));
    }

    walk(payload);
    return numbers;
  }

  bool isClaimSentence(String sentence) {
    if (!sentence.contains(RegExp(r'\d'))) {
      final lower = sentence.toLowerCase();
      final cited = _citation.hasMatch(sentence);
      if (cited) return false;
      return resultVerbs.any(lower.contains);
    }
    if (sentence.contains('%')) return true;
    final lower = sentence.toLowerCase();
    if (metricNames.any(lower.contains)) return true;
    return resultVerbs.any(lower.contains);
  }

  /// Audits [document] and repairs the unbound numeric claims.
  ///
  /// [verifiedCitations] must be the references that survived both the topic
  /// gate and the support score of the citation pass (G3): a marker that points
  /// at an OFF_TOPIC or WEAK_SUPPORT reference binds nothing. [rejectedCitations]
  /// is only read to say *why* a marker did not bind.
  ({String text, ClaimLedgerReport report}) audit(
    String document, {
    required bool isEnglish,
    required bool theoretical,
    Set<int> verifiedCitations = const {},
    Set<String> runtimeNumbers = const {},
    String appendixText = '',
    Set<int> rejectedCitations = const {},
  }) {
    if (document.trim().isEmpty) {
      return (text: document, report: ClaimLedgerReport.empty);
    }
    final tableNumbers = numbersIn(appendixText);
    final entries = <ClaimLedgerEntry>[];
    final lines = document.replaceAll('\r\n', '\n').split('\n');
    var inFence = false;
    var chapter = '';
    var repaired = 0;
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (_fence.hasMatch(line)) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      final heading = _heading.firstMatch(line);
      if (heading != null) {
        chapter = heading.group(1)!.trim();
        continue;
      }
      if (line.trim().isEmpty ||
          _tableRow.hasMatch(line) ||
          line.contains('data:image') ||
          line.trimLeft().startsWith('![')) {
        continue;
      }
      final sentences = line.split(_sentenceBreak);
      final kept = <String>[];
      for (final sentence in sentences) {
        if (!isClaimSentence(sentence)) {
          kept.add(sentence);
          continue;
        }
        final numbers = numbersIn(sentence);
        final markers = [
          for (final match in _citation.allMatches(sentence))
            int.tryParse(match.group(1)!) ?? 0,
        ];
        final citation = markers.firstWhere(
          verifiedCitations.contains,
          orElse: () => 0,
        );
        final rejected = markers.firstWhere(
          rejectedCitations.contains,
          orElse: () => 0,
        );
        ClaimBinding binding;
        var evidenceId = '';
        if (citation > 0) {
          binding = ClaimBinding.literature;
          evidenceId = '[$citation]';
        } else if (rejected > 0 &&
            numbers.isNotEmpty &&
            !numbers.every(runtimeNumbers.contains)) {
          // The only marker this claim carries was refused by the citation
          // gate: it binds nothing, so the claim is unbound (G3).
          binding = ClaimBinding.none;
          evidenceId = 'rejected [$rejected]';
        } else if (numbers.isNotEmpty &&
            numbers.every(runtimeNumbers.contains)) {
          binding = ClaimBinding.runtime;
          evidenceId = 'executed';
        } else if (numbers.isNotEmpty && numbers.every(tableNumbers.contains)) {
          binding = ClaimBinding.table;
          evidenceId = 'appendix table';
        } else {
          binding = ClaimBinding.none;
        }
        final entry = ClaimLedgerEntry(
          chapter: chapter,
          claim: sentence.trim(),
          binding: binding,
          evidenceId: evidenceId,
          numeric: numbers.isNotEmpty,
        );
        entries.add(entry);
        if (entry.passed || !entry.numeric) {
          kept.add(sentence);
          continue;
        }
        final label = theoretical
            ? (isEnglish ? theoreticalMarker : arabicTheoreticalMarker)
            : (isEnglish ? marker : arabicMarker);
        kept.add(_appendMarker(sentence, label));
        repaired++;
      }
      lines[index] = kept.join(' ');
    }
    var text = lines.join('\n');
    text = _closeDesignAnalysisChapters(text, entries, isEnglish: isEnglish);
    return (
      text: text,
      report: ClaimLedgerReport(entries: entries, repaired: repaired),
    );
  }

  /// Inserts [label] at the end of the sentence, before its final punctuation.
  static String _appendMarker(String sentence, String label) {
    if (sentence.contains(label)) return sentence;
    final trimmed = sentence.trimRight();
    final match = RegExp(r'([.!?؟])$').firstMatch(trimmed);
    if (match == null) return '$trimmed $label';
    final body = trimmed.substring(0, trimmed.length - 1).trimRight();
    return '$body $label${match.group(1)}';
  }

  /// Adds one deterministic closing sentence to a chapter that reports design
  /// analysis only.
  String _closeDesignAnalysisChapters(
    String text,
    List<ClaimLedgerEntry> entries, {
    required bool isEnglish,
  }) {
    final chapters = <String, List<ClaimLedgerEntry>>{};
    for (final entry in entries) {
      chapters.putIfAbsent(entry.chapter, () => []).add(entry);
    }
    final closing = isEnglish
        ? 'This section is a design analysis: no measurement reported here was '
              'executed in this run.'
        : 'هذا القسم تحليل تصميمي: لا قياس مذكور فيه نُفّذ في هذه الحملة.';
    if (text.contains(closing)) return text;
    final targets = [
      for (final entry in chapters.entries)
        if (entry.value.every((claim) => !claim.passed) &&
            entry.value.length >= closingUnboundThreshold)
          entry.key,
    ];
    if (targets.isEmpty) return text;
    final lines = text.split('\n');
    final out = <String>[];
    var inFence = false;
    String? current;
    for (final line in lines) {
      if (_fence.hasMatch(line)) {
        inFence = !inFence;
        out.add(line);
        continue;
      }
      final heading = inFence ? null : _heading.firstMatch(line);
      if (heading != null) {
        if (current != null && targets.contains(current)) {
          _appendClosing(out, closing);
        }
        current = heading.group(1)!.trim();
      }
      out.add(line);
    }
    if (current != null && targets.contains(current)) {
      _appendClosing(out, closing);
    }
    return out.join('\n');
  }

  static void _appendClosing(List<String> out, String closing) {
    var index = out.length - 1;
    while (index >= 0 && out[index].trim().isEmpty) {
      index--;
    }
    if (index < 0) return;
    out.insert(index + 1, '\n$closing');
  }
}
