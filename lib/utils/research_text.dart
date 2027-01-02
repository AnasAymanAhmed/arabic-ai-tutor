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
    var out = text.replaceAll(_leakedBracket, ' ').replaceAll(_leakedNote, ' ');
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

  /// Shared macro → glyph table. The registry merges it into its own strip
  /// pass so a Greek letter mapped here can never be dropped there.
  static Map<String, String> get latexGlyphs => _latexUnicode;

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

  /// Precomposed Latin letters, keyed by `base + combining mark`. A PDF extract
  /// or a model reply can deliver `Lévy` decomposed (`e` + U+0301); the export
  /// fonts only carry the precomposed code point, so the mark has to be
  /// recombined before the glyph lookup.
  /// Precomposed Latin letters, keyed by `base + combining mark`. A PDF extract
  /// or a model reply can deliver `Lévy` decomposed (`e` + U+0301); the export
  /// fonts only carry the precomposed code point, so the mark has to be
  /// recombined before the glyph lookup. The marks this app typesets as math
  /// accents (`\hat` U+0302, `\tilde` U+0303, `\bar` U+0304, `\vec` U+20D7) are
  /// deliberately absent: `Ô` is not `Ô`.
  static const Map<String, String> _latinComposition = {
    'à': 'à',
    'À': 'À',
    'á': 'á',
    'Á': 'Á',
    'ä': 'ä',
    'Ä': 'Ä',
    'a̧': 'ą',
    'A̧': 'Ą',
    'ć': 'ć',
    'Ć': 'Ć',
    'č': 'č',
    'Č': 'Č',
    'ç': 'ç',
    'Ç': 'Ç',
    'ď': 'ď',
    'Ď': 'Ď',
    'è': 'è',
    'È': 'È',
    'é': 'é',
    'É': 'É',
    'ë': 'ë',
    'Ë': 'Ë',
    'ę': 'ę',
    'Ę': 'Ę',
    'ě': 'ě',
    'Ě': 'Ě',
    'ǵ': 'ǵ',
    'Ǵ': 'Ǵ',
    'ì': 'ì',
    'Ì': 'Ì',
    'í': 'í',
    'Í': 'Í',
    'ï': 'ï',
    'Ï': 'Ï',
    'į': 'į',
    'Į': 'Į',
    'ĺ': 'ĺ',
    'Ĺ': 'Ĺ',
    'ľ': 'ľ',
    'Ľ': 'Ľ',
    'ǹ': 'ǹ',
    'Ǹ': 'Ǹ',
    'ń': 'ń',
    'Ń': 'Ń',
    'ň': 'ň',
    'Ň': 'Ň',
    'ò': 'ò',
    'Ò': 'Ò',
    'ó': 'ó',
    'Ó': 'Ó',
    'ö': 'ö',
    'Ö': 'Ö',
    'ő': 'ő',
    'Ő': 'Ő',
    'ŕ': 'ŕ',
    'Ŕ': 'Ŕ',
    'ř': 'ř',
    'Ř': 'Ř',
    'ś': 'ś',
    'Ś': 'Ś',
    'š': 'š',
    'Š': 'Š',
    'ş': 'ş',
    'Ş': 'Ş',
    'ť': 'ť',
    'Ť': 'Ť',
    'ţ': 'ţ',
    'Ţ': 'Ţ',
    'ù': 'ù',
    'Ù': 'Ù',
    'ú': 'ú',
    'Ú': 'Ú',
    'ü': 'ü',
    'Ü': 'Ü',
    'ű': 'ű',
    'Ű': 'Ű',
    'ų': 'ų',
    'Ų': 'Ų',
    'ý': 'ý',
    'Ý': 'Ý',
    'ÿ': 'ÿ',
    'Ÿ': 'Ÿ',
    'ź': 'ź',
    'Ź': 'Ź',
    'ž': 'ž',
    'Ž': 'Ž',
    'z̧': 'ż',
    'Z̧': 'Ż',
  };

  /// `e` + U+0301 → `é`. Everything else is left untouched, including the
  /// combining marks the math notation needs (`R̂` is `R` + U+0302).
  static String composeLatinDiacritics(String text) {
    if (text.isEmpty) return text;
    var out = text;
    for (final entry in _latinComposition.entries) {
      if (out.contains(entry.key)) out = out.replaceAll(entry.key, entry.value);
    }
    return out;
  }

  /// Diacritics-free Latin for filesystem slugs: `Lévy` → `Levy`, `Ø` → `O`.
  static String foldLatinAccents(String text) {
    if (text.isEmpty) return text;
    final buffer = StringBuffer();
    for (final rune in composeLatinDiacritics(text).runes) {
      final char = String.fromCharCode(rune);
      buffer.write(_latinFold[char] ?? char);
    }
    return buffer.toString();
  }

  static final RegExp _inTextCitation = RegExp(r'\[(\d{1,4})\](?!\()');

  /// Rewrites the in-text `[n]` markers of [body] to their new numbers.
  ///
  /// A number in [removed] loses its marker (the claim stays, the missing
  /// evidence does not); fenced code and `[n](url)` links are never rewritten,
  /// and a 4-digit year is not a citation.
  static String remapCitations(
    String body,
    Map<int, int> remap, {
    Set<int> removed = const {},
  }) {
    if (remap.isEmpty && removed.isEmpty) return body;
    final lines = body.replaceAll('\r\n', '\n').split('\n');
    var inFence = false;
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (line.trimLeft().startsWith('```')) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      var droppedAny = false;
      final rewritten = line.replaceAllMapped(_inTextCitation, (match) {
        final value = int.tryParse(match.group(1)!) ?? 0;
        if (value >= 1900 && value <= 2100) return match.group(0)!;
        if (removed.contains(value)) {
          droppedAny = true;
          return '';
        }
        final target = remap[value];
        return target == null ? match.group(0)! : '[$target]';
      });
      lines[index] = droppedAny
          ? rewritten.replaceAllMapped(
              RegExp(r'[ \t]+([.,;:])'),
              (match) => match.group(1)!,
            )
          : rewritten;
    }
    return lines.join('\n');
  }

  /// A `[Synthetic]` label the code appends right after a value (`0.1234
  /// [Synthetic]`) is a deliberate marker, unlike a stray internal tag in prose.
  static final RegExp valueAnnotatingSynthetic = RegExp(
    r'(?<=\d)\s*\[\s*(?:synthetic|اصطناعي)\s*\]',
    caseSensitive: false,
    unicode: true,
  );

  static const String _syntheticShield = '\uE200ZKS\uE201';

  /// Drops a stray internal `[Synthetic]` tag but keeps the label that annotates
  /// a value, which [SyntheticNumberLabeller] appended by code.
  static String stripStraySyntheticTags(String text) {
    if (!text.contains('[')) return text;
    return text
        .replaceAll(valueAnnotatingSynthetic, _syntheticShield)
        .replaceAll(
          RegExp(
            r'\[\s*(?:synthetic|اصطناعي)\s*\]',
            caseSensitive: false,
            unicode: true,
          ),
          '',
        )
        .replaceAll(_syntheticShield, ' [Synthetic]');
  }

  /// True when [text] still carries a synthetic tag that is not annotating a
  /// value.
  static bool hasStraySyntheticTag(String text) =>
      text.replaceAll(valueAnnotatingSynthetic, _syntheticShield).contains(
        RegExp(
          r'\[\s*(?:synthetic|اصطناعي)\s*\]',
          caseSensitive: false,
          unicode: true,
        ),
      );

  static final RegExp doiPattern = RegExp(
    r'\b10\.\d{4,9}/[^\s"<>()\[\],;]+',
    caseSensitive: false,
  );

  /// Canonical DOI of a reference (`https://doi.org/10.1000/ABC` →
  /// `10.1000/abc`), or null when the entry carries none.
  static String? referenceDoi(String entry) {
    final match = doiPattern.firstMatch(entry);
    if (match == null) return null;
    var doi = match.group(0)!.toLowerCase().trim();
    doi = doi.replaceFirst(RegExp(r'^[.,;]+'), '');
    doi = doi.replaceFirst(RegExp(r'[.,;]+$'), '');
    return doi.isEmpty ? null : doi;
  }

  static final RegExp _referenceYear = RegExp(r'\((?:1[5-9]|20)\d{2}[a-z]?\)');

  /// The publication title inside a reference entry: the segment after the
  /// `(2020)` year marker, without the trailing URL/DOI or punctuation.
  static String referenceTitle(String entry) {
    var text = entry
        .replaceAll(RegExp(r'https?://\S+'), ' ')
        .replaceAll(doiPattern, ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final year = _referenceYear.firstMatch(text);
    if (year != null) {
      text = text
          .substring(year.end)
          .replaceFirst(RegExp(r'^[\s.,;:–—-]+'), '')
          .trim();
    }
    return text
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]+', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
  }

  /// Jaccard similarity over the word sets of two normalized titles.
  static double titleSimilarity(String first, String second) {
    final a = first.split(' ').where((w) => w.isNotEmpty).toSet();
    final b = second.split(' ').where((w) => w.isNotEmpty).toSet();
    if (a.isEmpty || b.isEmpty) return 0;
    final union = a.union(b).length;
    return union == 0 ? 0 : a.intersection(b).length / union;
  }

  static const Map<String, String> _latinFold = {
    'à': 'a',
    'á': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'å': 'a',
    'ā': 'a',
    'ą': 'a',
    'æ': 'ae',
    'ç': 'c',
    'ć': 'c',
    'č': 'c',
    'ď': 'd',
    'đ': 'd',
    'è': 'e',
    'é': 'e',
    'ê': 'e',
    'ë': 'e',
    'ē': 'e',
    'ę': 'e',
    'ě': 'e',
    'ǵ': 'g',
    'ì': 'i',
    'í': 'i',
    'î': 'i',
    'ï': 'i',
    'ī': 'i',
    'į': 'i',
    'ĺ': 'l',
    'ľ': 'l',
    'ł': 'l',
    'ǹ': 'n',
    'ń': 'n',
    'ñ': 'n',
    'ň': 'n',
    'ò': 'o',
    'ó': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'ø': 'o',
    'ō': 'o',
    'ő': 'o',
    'œ': 'oe',
    'ŕ': 'r',
    'ř': 'r',
    'ś': 's',
    'š': 's',
    'ş': 's',
    'ß': 'ss',
    'ť': 't',
    'ţ': 't',
    'ù': 'u',
    'ú': 'u',
    'û': 'u',
    'ü': 'u',
    'ů': 'u',
    'ű': 'u',
    'ū': 'u',
    'ų': 'u',
    'ý': 'y',
    'ÿ': 'y',
    'ź': 'z',
    'ž': 'z',
    'ż': 'z',
    'À': 'A',
    'Á': 'A',
    'Â': 'A',
    'Ã': 'A',
    'Ä': 'A',
    'Å': 'A',
    'Ā': 'A',
    'Æ': 'AE',
    'Ç': 'C',
    'Ć': 'C',
    'Č': 'C',
    'Ď': 'D',
    'Đ': 'D',
    'È': 'E',
    'É': 'E',
    'Ê': 'E',
    'Ë': 'E',
    'Ē': 'E',
    'Ě': 'E',
    'Ì': 'I',
    'Í': 'I',
    'Î': 'I',
    'Ï': 'I',
    'Ī': 'I',
    'Ĺ': 'L',
    'Ľ': 'L',
    'Ł': 'L',
    'Ń': 'N',
    'Ñ': 'N',
    'Ň': 'N',
    'Ò': 'O',
    'Ó': 'O',
    'Ô': 'O',
    'Õ': 'O',
    'Ö': 'O',
    'Ø': 'O',
    'Ō': 'O',
    'Ő': 'O',
    'Œ': 'OE',
    'Ŕ': 'R',
    'Ř': 'R',
    'Ś': 'S',
    'Š': 'S',
    'Ş': 'S',
    'Ť': 'T',
    'Ţ': 'T',
    'Ù': 'U',
    'Ú': 'U',
    'Û': 'U',
    'Ü': 'U',
    'Ů': 'U',
    'Ű': 'U',
    'Ū': 'U',
    'Ý': 'Y',
    'Ź': 'Z',
    'Ž': 'Z',
    'Ż': 'Z',
  };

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

  static final RegExp _latexEnvironmentMarker = RegExp(
    r'\\begin\{(?:aligned|align|alignedat|equation|gather|split|array|cases|'
    r'[bpvVB]?matrix)\*?\}'
    r'|\\end\{(?:aligned|align|alignedat|equation|gather|split|array|cases|'
    r'[bpvVB]?matrix)\*?\}',
  );

  /// Removes raw LaTeX environment markers (`\begin{aligned}` … `\end{aligned}`),
  /// alignment ampersands, row separators and stray `$` delimiters from prose
  /// and table rows. Fenced code is returned byte-for-byte unchanged.
  static String stripRawLatexEnvironments(String text) {
    if (!text.contains(r'\') && !text.contains(r'$')) return text;
    if (_latexEnvironmentMarker.hasMatch(text) || text.contains(r'$')) {
      final lines = text.replaceAll('\r\n', '\n').split('\n');
      var inFence = false;
      var inEnvironment = false;
      for (var i = 0; i < lines.length; i++) {
        if (RegExp(r'^\s*```').hasMatch(lines[i])) {
          inFence = !inFence;
          continue;
        }
        if (inFence) continue;
        final opensBlock =
            _latexBlockStart.hasMatch(lines[i]) ||
            lines[i].trim() == r'$$' && !inEnvironment;
        if (opensBlock) inEnvironment = true;
        lines[i] = _stripLatexFromLine(lines[i], stripAlignment: inEnvironment);
        final closesBlock =
            _latexBlockEnd.hasMatch(lines[i]) || lines[i].trim() == r'$$';
        if (closesBlock && !opensBlock) inEnvironment = false;
      }
      return lines.join('\n');
    }
    return text;
  }

  static final RegExp _latexBlockStart = RegExp(
    r'\\begin\{(?:aligned|align|alignedat|equation|gather|split|array|cases|'
    r'[bpvVB]?matrix)\*?\}',
  );

  static final RegExp _latexBlockEnd = RegExp(
    r'\\end\{(?:aligned|align|alignedat|equation|gather|split|array|cases|'
    r'[bpvVB]?matrix)\*?\}',
  );

  static String _stripLatexFromLine(
    String line, {
    bool stripAlignment = false,
  }) {
    var out = line
        .replaceAll(_latexEnvironmentMarker, '')
        .replaceAll(RegExp(r'\\quad|\\qquad|\\,|\\;|\\!|\\ '), ' ')
        .replaceAll(RegExp(r'\$+'), '');
    // Alignment ampersands only exist inside a math environment; a lone ` & `
    // in ordinary prose is meaningful and must survive.
    if (stripAlignment && out.contains('&')) {
      out = out.replaceAll(RegExp(r'\s*&\s*'), ' ');
    }
    out = out.replaceAll(RegExp(r'(?<![\w\\])aligned(?![\w])'), '');
    return out.replaceAll(RegExp(r' {2,}'), ' ');
  }

  /// Internal execution-status disclaimers that describe the pipeline instead
  /// of the science. A published paper states its evidence and its limits; it
  /// never tags its own numbers as synthetic or calls its own protocol
  /// unexecuted.
  static final List<RegExp> executionDisclaimerPatterns = [
    RegExp(
      r'\b(?:every|all|each)\s+(?:simulation|reported)?\s*'
      r'(?:numbers?|values?|results?)\s+(?:is|are)\s+synthetic\b',
      caseSensitive: false,
    ),
    RegExp(r'\bsynthetic\s+unless\s+a\s+real\b', caseSensitive: false),
    RegExp(
      r'\bunless\s+a\s+real\s+(?:Open-Meteo|World\s+Bank|open-meteo|world\s+bank)\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(?:the\s+)?protocol\s+(?:is|remains)\s+theoretical\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\btheoretical\s*[—–-]+\s*no\s+empirical\s+results?\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\bno\s+empirical\s+results?\s+(?:are|is)\s+(?:claimed|reported)\b',
      caseSensitive: false,
    ),
    RegExp(r'\bwithout\s+a\s+real\s+series\s+bound\b', caseSensitive: false),
    RegExp(r'كل\s+(?:رقم|قيمة|نتيجة)\s+(?:محاكاة\s+)?تركيب[يى]', unicode: true),
    RegExp(r'ما\s+لم\s+تُربط\s+سلسلة\s+حقيقية', unicode: true),
    RegExp(r'البروتوكول\s+نظري', unicode: true),
    RegExp(r'لا\s+تُدَّعى\s+(?:نتائج\s+)?(?:تجريبية|عملية)', unicode: true),
  ];

  static bool isExecutionDisclaimer(String text) =>
      executionDisclaimerPatterns.any((pattern) => pattern.hasMatch(text));

  /// Drops internal execution-status disclaimers from prose and table cells,
  /// clause by clause, so a sentence that also carries a real limitation keeps
  /// its scientific part. Fenced code is untouched.
  static String stripExecutionDisclaimers(String text) {
    if (text.trim().isEmpty) return text;
    if (!executionDisclaimerPatterns.any((p) => p.hasMatch(text))) return text;
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    var inFence = false;
    final out = <String>[];
    for (final line in lines) {
      if (RegExp(r'^\s*```').hasMatch(line)) {
        inFence = !inFence;
        out.add(line);
        continue;
      }
      if (inFence) {
        out.add(line);
        continue;
      }
      if (line.trimLeft().startsWith('|')) {
        out.add(_stripDisclaimerCells(line));
        continue;
      }
      final cleaned = _stripDisclaimerClauses(line);
      if (cleaned.trim().isEmpty) continue;
      out.add(cleaned);
    }
    return out.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  static String _stripDisclaimerCells(String row) {
    final cells = row.split('|');
    final cleaned = [
      for (final cell in cells) isExecutionDisclaimer(cell) ? ' — ' : cell,
    ];
    return cleaned.join('|');
  }

  static String _stripDisclaimerClauses(String line) {
    if (!isExecutionDisclaimer(line)) return line;
    if (isExecutionDisclaimer(line) &&
        line.trim().split(RegExp(r'[,،;؛]')).length == 1) {
      return '';
    }
    final arabic = hasArabic(line);
    final trailing = line.trimRight().endsWith('.');
    final parts = line.split(RegExp(r'\s*(?:,|،|;|؛)\s*'));
    final kept = <String>[
      for (final part in parts)
        if (part.trim().isNotEmpty && !isExecutionDisclaimer(part)) part.trim(),
    ];
    if (kept.isEmpty) return '';
    var joined = kept.join(arabic ? '، ' : ', ');
    joined = joined.replaceAll(RegExp(r'\.\s*\.'), '.');
    if (trailing && !joined.endsWith('.')) joined = '$joined.';
    if (!trailing) joined = joined.replaceFirst(RegExp(r'\.$'), '');
    return joined;
  }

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
