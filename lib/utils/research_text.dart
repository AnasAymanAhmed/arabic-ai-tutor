/// Text helpers shared by the research search providers, the evidence drawer
/// and the chat UI.
class ResearchText {
  ResearchText._();

  /// Boilerplate buttons and labels that academic sites inject into scraped
  /// snippets (`Download full-text PDF`, `Copy link`, `Citado por`, `[PDF]`…).
  static final RegExp _scrapeArtifacts = RegExp(
    r'(?:'
    r'download\s+(?:the\s+)?full[\s-]*text(?:\s*pdf)?'
    r'|read\s+(?:the\s+)?full[\s-]*text'
    r'|view\s+(?:the\s+)?full[\s-]*text'
    r'|copy\s+(?:the\s+)?(?:link|url)'
    r'|link\s+copied'
    r'|salvar\s*\)?'
    r'|citar\s*\)?'
    r'|citado\s+por'
    r'|\[+\s*pdf\s*\]*'
    r')',
    caseSensitive: false,
  );

  /// Removes scraping artifacts and collapses redundant whitespace/newlines.
  static String sanitize(String text) {
    if (text.trim().isEmpty) return '';
    var clean = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    clean = clean.replaceAll(RegExp(r'<[^>]+>'), ' ');
    clean = clean.replaceAll(_scrapeArtifacts, ' ');
    clean = clean
        .replaceAll(RegExp(r'\(\s*\)'), ' ')
        .replaceAll(RegExp(r'\[\s*\]'), ' ')
        .replaceAll(RegExp(r'[ \t\f\v]+'), ' ')
        .replaceAll(RegExp(r' *\n *'), '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return clean.trim();
  }

  /// Percent-encoded URLs (especially Arabic ones) are unreadable in the UI.
  /// Decoding is best-effort: malformed input falls back to the raw value.
  static String decodeUrl(String url) {
    try {
      return Uri.decodeFull(url);
    } on Object {
      return url;
    }
  }

  static String domainOf(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return decodeUrl(url);
    return uri.host.replaceFirst(RegExp(r'^www\.'), '');
  }

  /// Single-line friendly label: the decoded URL with its scheme removed.
  static String shortUrl(String url, {int maxLength = 120}) {
    var label = decodeUrl(url)
        .replaceFirst(RegExp(r'^https?://'), '')
        .replaceAll(RegExp(r'\s+'), '');
    if (label.length > maxLength) {
      label = '${label.substring(0, maxLength)}…';
    }
    return label;
  }
}
