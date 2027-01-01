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

  /// Parenthetical notes the writer model sometimes echoes back from its own
  /// prompt (`(Note: this bracketed conflict marker is retained verbatim…)`).
  static final RegExp _leakedNote = RegExp(
    r'\(\s*(?:note|notes|nb|ملاحظة|تنبيه|ملحوظة)\s*:[^()]{4,600}\)',
    caseSensitive: false,
  );

  static final RegExp _leakedBracket = RegExp(
    r'[\(\[]\s*[^()\[\]]{0,600}?'
    r'(?:retained\s+verbatim|keep\s+this\s+verbatim|verbatim'
    r'|system\s+prompt|system\s+instruction|prompt\s+instruction'
    r'|internal\s+instruction|as\s+an\s+ai\s+language\s+model'
    r'|bracketed\s+conflict\s+marker|placeholder\s+marker'
    r'|يُحتفظ\s+به\s+حرفيًا|تعليمة\s+النظام|موجّه\s+النظام|علامة\s+تعارض)'
    r'[^()\[\]]{0,600}?[\)\]]',
    caseSensitive: false,
  );

  /// Removes leaked prompt instructions from generated prose. Provided text is
  /// returned untouched when no leak marker is present.
  static String stripLeakedPromptNotes(String text) {
    if (!text.contains('(') && !text.contains('[')) return text;
    var out = text
        .replaceAll(_leakedBracket, ' ')
        .replaceAll(_leakedNote, ' ');
    out = out
        .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
        // `replaceAll` inserts the replacement verbatim, so `$1` used to be
        // printed literally after every ` ;` — the source of the `b$1 c`
        // garbage inside matrices.
        .replaceAllMapped(RegExp(r' +([.,;:،؛])'), (match) => match.group(1)!)
        .replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return out;
  }

  /// Removes scraping artifacts and collapses redundant whitespace/newlines.
  static String sanitize(String text) {
    if (text.trim().isEmpty) return '';
    var clean = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    clean = clean.replaceAll(RegExp(r'<[^>]+>'), ' ');
    clean = clean.replaceAll(_scrapeArtifacts, ' ');
    clean = stripLeakedPromptNotes(clean);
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

  /// Rewrites raw LaTeX math inside fenced code comments into Unicode.
  ///
  /// Section 10 code is preserved verbatim in the PDF/Word export, so LaTeX
  /// leaking into `#` comments (`R^{T×p}`, `\approx`, `\times`) reaches the
  /// reader unchanged. Only comment text is touched; executable code is left
  /// byte-for-byte intact.
  static String sanitizeMathInCodeComments(String text) {
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    var inFence = false;
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].trimLeft().startsWith('```')) {
        inFence = !inFence;
        continue;
      }
      if (!inFence) continue;
      final hash = lines[i].indexOf('#');
      if (hash < 0) continue;
      lines[i] =
          '${lines[i].substring(0, hash)}${toUnicodeMath(lines[i].substring(hash))}';
    }
    return lines.join('\n');
  }

  static const Map<String, String> _latexUnicode = {
    r'\approx': '≈',
    r'\neq': '≠',
    r'\leq': '≤',
    r'\geq': '≥',
    r'\times': '×',
    r'\cdot': '·',
    r'\odot': '⊙',
    r'\parallel': '∥',
    r'\triangle': '△',
    r'\sim': '∼',
    r'\infty': '∞',
    r'\partial': '∂',
    r'\nabla': '∇',
    r'\sum': '∑',
    r'\prod': '∏',
    r'\int': '∫',
    r'\pm': '±',
    r'\to': '→',
    r'\rightarrow': '→',
    r'\leftarrow': '←',
    r'\in': '∈',
    r'\forall': '∀',
    r'\exists': '∃',
    r'\alpha': 'α',
    r'\beta': 'β',
    r'\gamma': 'γ',
    r'\delta': 'δ',
    r'\epsilon': 'ε',
    r'\varepsilon': 'ε',
    r'\zeta': 'ζ',
    r'\eta': 'η',
    r'\theta': 'θ',
    r'\Theta': 'Θ',
    r'\kappa': 'κ',
    r'\lambda': 'λ',
    r'\Lambda': 'Λ',
    r'\mu': 'μ',
    r'\nu': 'ν',
    r'\xi': 'ξ',
    r'\pi': 'π',
    r'\rho': 'ρ',
    r'\sigma': 'σ',
    r'\Sigma': 'Σ',
    r'\tau': 'τ',
    r'\phi': 'φ',
    r'\Phi': 'Φ',
    r'\chi': 'χ',
    r'\psi': 'ψ',
    r'\omega': 'ω',
    r'\Omega': 'Ω',
    r'\Delta': 'Δ',
    r'\Gamma': 'Γ',
    r'\Pi': 'Π',
    r'\Psi': 'Ψ',
    r'\Xi': 'Ξ',
    r'\Upsilon': 'Υ',
    r'\vartheta': 'θ',
    r'\varphi': 'φ',
    r'\upsilon': 'υ',
    r'\iota': 'ι',
    r'\varrho': 'ρ',
    r'\varsigma': 'σ',
    r'\ell': 'ℓ',
    // Relations that must never be dropped from an equation.
    r'\propto': '∝',
    r'\mid': '∣',
    r'\subset': '⊂',
    r'\subseteq': '⊆',
    r'\supset': '⊃',
    r'\supseteq': '⊇',
    r'\notin': '∉',
    r'\cup': '∪',
    r'\cap': '∩',
    r'\emptyset': '∅',
    r'\varnothing': '∅',
    r'\otimes': '⊗',
    r'\oplus': '⊕',
    r'\equiv': '≡',
    r'\ll': '≪',
    r'\gg': '≫',
    r'\perp': '⊥',
    r'\vdash': '⊢',
    r'\models': '⊨',
    r'\lfloor': '⌊',
    r'\rfloor': '⌋',
    r'\lceil': '⌈',
    r'\rceil': '⌉',
    r'\langle': '⟨',
    r'\rangle': '⟩',
    r'\ldots': '…',
    r'\cdots': '⋯',
    r'\vdots': '⋮',
    r'\ddots': '⋱',
    r'\blacksquare': '■',
    r'\square': '□',
    r'\dagger': '†',
    r'\ast': '∗',
    r'\star': '⋆',
    r'\circ': '∘',
    r'\prime': '′',
  };

  /// Converts a LaTeX fragment into readable Unicode (`R^{T×p}` → `ℝᵀˣᵖ`).
  static String toUnicodeMath(String text) {
    var out = text.replaceAll(r'\≈', '≈');
    out = out.replaceAllMapped(
      RegExp(r'\\text\{([^{}]*)\}'),
      (match) => match.group(1)!.trim(),
    );
    out = out.replaceAllMapped(
      RegExp(
        r'\\(?:mathrm|operatorname|mathbf|boldsymbol|mathcal)\{([^{}]*)\}',
      ),
      (match) => match.group(1)!,
    );
    out = out.replaceAllMapped(
      RegExp(r'\\hat\{([^{}]*)\}'),
      (match) => '${match.group(1)}\u0302',
    );
    out = out.replaceAllMapped(
      RegExp(r'\\(?:bar|overline)\{([^{}]*)\}'),
      (match) => '${match.group(1)}\u0305',
    );
    out = out.replaceAllMapped(
      RegExp(r'\\vec\{([^{}]*)\}'),
      (match) => '${match.group(1)}\u20D7',
    );
    out = out.replaceAllMapped(
      RegExp(r'\\frac\{([^{}]*)\}\{([^{}]*)\}'),
      (match) => '${match.group(1)}/${match.group(2)}',
    );
    // Real coordinate spaces: R^p and R^{T×p} are typeset as ℝᵖ / ℝᵀˣᵖ.
    out = out
        .replaceAll(RegExp(r'R\s*\^\s*\{?\s*T\s*[×x]\s*p\s*\}?'), 'ℝᵀˣᵖ')
        .replaceAll(RegExp(r'R\s*\^\s*\{?\s*p\s*\}?'), 'ℝᵖ');
    // Longest command first: `\subseteq` must never be eaten by `\subset`.
    for (final command in _sortedCommands()) {
      out = out.replaceAll(command, _latexUnicode[command]!);
    }
    out = out
        .replaceAll(r'\begin{bmatrix}', '[')
        .replaceAll(r'\end{bmatrix}', ']')
        .replaceAll(r'\begin{pmatrix}', '[')
        .replaceAll(r'\end{pmatrix}', ']')
        .replaceAll(r'\begin{matrix}', '[')
        .replaceAll(r'\end{matrix}', ']')
        .replaceAll(RegExp(r'\bpmatrix\b'), '')
        .replaceAll(r'\\', '؛ ')
        .replaceAll(RegExp(r'\\([A-Za-z]+)'), '')
        .replaceAllMapped(
          RegExp(r'\\[^\sA-Za-z]'),
          (match) => match[0]!.substring(1),
        )
        .replaceAll(r'$$', '')
        .replaceAll(r'$', '')
        .replaceAll(r'\[', '')
        .replaceAll(r'\]', '')
        .replaceAll(r'\(', '')
        .replaceAll(r'\)', '')
        .replaceAll('{', '')
        .replaceAll('}', '');
    return out.replaceAll(RegExp(r'[ \t]{2,}'), ' ').trimRight();
  }

  static List<String>? _commandOrder;

  /// Command keys ordered longest-first so prefix collisions resolve safely.
  static List<String> _sortedCommands() {
    final cached = _commandOrder;
    if (cached != null) return cached;
    final keys = _latexUnicode.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    return _commandOrder = keys;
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

  static final RegExp _arabicScript = RegExp(r'[\u0600-\u06FF]');
  static final RegExp _latinScript = RegExp(r'[A-Za-z]');

  static const Set<String> _queryStopWords = {
    'a',
    'an',
    'the',
    'of',
    'for',
    'and',
    'or',
    'in',
    'on',
    'with',
    'using',
    'based',
    'via',
    'to',
    'from',
    'by',
    'as',
    'at',
    'is',
    'are',
    'be',
    'this',
    'that',
    'these',
    'those',
    'about',
    'into',
    'over',
    'under',
    'between',
    'through',
    'study',
    'studies',
    'paper',
    'article',
    'approach',
    'approaches',
    'method',
    'methods',
  };

  static bool hasArabic(String text) => _arabicScript.hasMatch(text);

  static bool hasLatin(String text) => _latinScript.hasMatch(text);

  /// Latin content words of [text], lower-cased and stripped of filler.
  static List<String> englishKeywords(String text, {int maxWords = 5}) {
    final seen = <String>{};
    final words = <String>[];
    for (final raw
        in text
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9\-\s]'), ' ')
            .split(RegExp(r'\s+'))) {
      final word = raw.trim();
      if (word.length < 2 || _queryStopWords.contains(word)) continue;
      if (seen.add(word)) words.add(word);
      if (words.length >= maxWords) break;
    }
    return words;
  }

  /// Builds a focused English retrieval query of 3-5 words.
  ///
  /// Search engines AND every term, so long natural-language questions return
  /// zero records. The topic supplies the content words, [suffix] adds a
  /// methodological angle, and generic academic terms pad the query only when
  /// the source text has no usable Latin keywords.
  static String focusedEnglishQuery(
    String text, {
    List<String> suffix = const [],
    int minWords = 3,
    int maxWords = 5,
  }) {
    final extra = <String>[];
    for (final part in suffix) {
      for (final word in englishKeywords(part, maxWords: maxWords)) {
        if (!extra.contains(word)) extra.add(word);
      }
    }
    final baseBudget = (maxWords - extra.length).clamp(1, maxWords);
    final result = <String>[
      ...englishKeywords(text, maxWords: baseBudget),
      ...extra,
    ];
    for (final filler in const ['Bayesian', 'time', 'series', 'analysis']) {
      if (result.length >= minWords) break;
      if (!result.any((word) => word.toLowerCase() == filler.toLowerCase())) {
        result.add(filler);
      }
    }
    return result.take(maxWords).join(' ').trim();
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
