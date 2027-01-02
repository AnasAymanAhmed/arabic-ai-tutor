/// Deterministic `[Synthetic]` labelling of Engine 4's executed numbers.
///
/// The experiments prompt asks the model to tag every simulated number; nothing
/// verified that it did. When the bound series is synthetic this labeller walks
/// the assembled chapter and marks every numeric row of a results table and
/// every inline metric sentence that carries a number — in code, never by the
/// model.
library;

abstract final class SyntheticNumberLabeller {
  /// The literal marker the prompt already asks for.
  static const String marker = '[Synthetic]';

  /// Metric names that turn a sentence into a result sentence.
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
    'gain',
    'uplift',
    'improvement',
    'reduction',
  ];

  static final RegExp _fence = RegExp(r'^\s*```');
  static final RegExp _heading = RegExp(r'^\s{0,3}#{1,6}\s');
  static final RegExp _separatorRow = RegExp(r'^\s*\|[\s\-:|]+\|\s*$');
  static final RegExp _number = RegExp(r'-?\d+(?:[.,]\d+)?\s*%?');
  static final RegExp _sentenceBreak = RegExp(r'(?<=[.!?؟])\s+');

  /// Returns [chapter] with the marker appended to every numeric results row and
  /// every inline metric sentence. Never touches a fenced code block, a
  /// data-URI image line, or text that already carries the marker.
  static String label(
    String chapter, {
    required bool isSynthetic,
  }) {
    if (!isSynthetic || chapter.trim().isEmpty) return chapter;
    final lines = chapter.replaceAll('\r\n', '\n').split('\n');
    var inFence = false;
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (_fence.hasMatch(line)) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      if (line.trim().isEmpty || line.contains('data:image')) continue;
      if (line.contains(marker) || _heading.hasMatch(line)) continue;
      if (line.trimLeft().startsWith('|')) {
        if (_separatorRow.hasMatch(line)) continue;
        final isHeader =
            index + 1 < lines.length && _separatorRow.hasMatch(lines[index + 1]);
        if (isHeader || !_number.hasMatch(line)) continue;
        lines[index] = _markRow(line);
        continue;
      }
      lines[index] = _markSentences(line);
    }
    return lines.join('\n');
  }

  /// `| RMSE | 0.1234 |` → `| RMSE | 0.1234 [Synthetic] |`.
  static String _markRow(String row) {
    final trimmed = row.trimRight();
    if (!trimmed.endsWith('|')) return '$trimmed $marker';
    return '${trimmed.substring(0, trimmed.length - 1).trimRight()} '
        '$marker |';
  }

  static String _markSentences(String line) {
    final sentences = line.split(_sentenceBreak);
    final marked = <String>[];
    for (final sentence in sentences) {
      marked.add(
        _isMetricSentence(sentence) ? _markAfterValue(sentence) : sentence,
      );
    }
    return marked.join(' ');
  }

  static bool _isMetricSentence(String sentence) {
    if (!_number.hasMatch(sentence)) return false;
    final lower = sentence.toLowerCase();
    return sentence.contains('%') ||
        metricNames.any((name) => lower.contains(name));
  }

  /// Puts the marker right after the first value, where it annotates the number
  /// itself (and where the publication gate keeps it).
  static String _markAfterValue(String sentence) {
    if (sentence.contains(marker)) return sentence;
    final match = _number.firstMatch(sentence);
    if (match == null) return sentence;
    return sentence.replaceRange(match.end, match.end, ' $marker');
  }
}
