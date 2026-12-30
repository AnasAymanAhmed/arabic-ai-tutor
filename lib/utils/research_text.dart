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

  static final RegExp _pythonSignal = RegExp(
    r'^\s*(?:#\s*Requirements:|import\s+\w|from\s+\w+\s+import\s|'
    r'def\s+\w+\s*\(|with\s+pm\.Model|RANDOM_SEED\s*=|np\.random)',
  );

  /// Body lines of an un-fenced Python block. Single-hash comments only
  /// (`#`, never `##`), so the scan stops at the next Markdown heading instead
  /// of swallowing the rest of the report.
  static final RegExp _pythonBodyLine = RegExp(
    r'^(?:\s+|#(?!#)|import\s|from\s|def\s|class\s|'
    r'with\s+[\w.]+\s+as\b|with\s+pm\.|for\s+\w+\s+in\b|'
    r'if\s+[^\n]*:$|elif\s+[^\n]*:$|else\s*:|while\s+[^\n]*:$|'
    r'try\s*:|except\b|return\b|@\w|pm\.|np\.|pytensor|'
    r'az\.|RANDOM_SEED|[A-Za-z_]\w*\s*=\s*\S|print\()',
  );

  /// Wraps an un-fenced Python/PyMC script in one ```python block.
  ///
  /// Models sometimes drop the opening fence and emit raw `# Requirements:` /
  /// `import` lines. Those lines are then parsed as Markdown headings (fake TOC
  /// chapters) and the integrity audit reports "no Stan/PyMC code block found".
  /// Text that already contains a fenced block is returned unchanged.
  static String fenceUnfencedPython(String text) {
    if (RegExp(r'```[a-zA-Z0-9]*[ \t]*\n[\s\S]*?```').hasMatch(text)) {
      return text;
    }
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    var start = -1;
    for (var i = 0; i < lines.length; i++) {
      if (_pythonSignal.hasMatch(lines[i])) {
        start = i;
        break;
      }
    }
    if (start < 0) return text;
    var end = start;
    for (var i = start; i < lines.length; i++) {
      final line = lines[i];
      if (line.trim().isEmpty || _pythonBodyLine.hasMatch(line)) {
        end = i;
        continue;
      }
      break;
    }
    while (end > start && lines[end].trim().isEmpty) {
      end--;
    }
    final head = lines.sublist(0, start).join('\n').trimRight();
    final code = lines.sublist(start, end + 1).join('\n');
    final tail = lines.sublist(end + 1).join('\n').trim();
    return [
      if (head.isNotEmpty) head,
      '```python\n$code\n```',
      if (tail.isNotEmpty) tail,
    ].join('\n\n');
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
