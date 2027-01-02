import 'research_text.dart';

/// Single-pass HTML entity decoding (`&amp;` is decoded last, so
/// `&amp;lt;` becomes `&lt;` and never `<`).
String decodeHtmlEntities(String value) => value
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&');

/// Escapes the four characters that can break an HTML attribute or a text run.
String escapeHtmlText(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// Number of whitespace-separated words.
int countWords(String text) =>
    text.trim().split(RegExp(r'\s+')).where((word) => word.isNotEmpty).length;

/// One markdown table cell: diacritics composed, whitespace collapsed, pipes
/// escaped, then truncated on runes so a surrogate pair is never split.
String htmlCellText(String value, int limit) {
  final compact = ResearchText.composeLatinDiacritics(
    value.replaceAll(RegExp(r'\s+'), ' ').replaceAll('|', r'\|').trim(),
  );
  final runes = compact.runes.toList();
  if (runes.length <= limit) return compact;
  return '${String.fromCharCodes(runes.take(limit - 1)).trimRight()}…';
}

/// Cuts [text] to [limit] characters at a word boundary when one is available
/// past 70 % of the budget, and appends an ellipsis.
String truncateText(String text, int limit) {
  if (text.length <= limit) return text;
  final cut = text.substring(0, limit);
  final lastSpace = cut.lastIndexOf(' ');
  final safeCut = lastSpace > limit * 0.7 ? cut.substring(0, lastSpace) : cut;
  return '${safeCut.trimRight()}…';
}
