/// Result of matching the report's mathematics against the locked symbol
/// dictionary (`ModelContract.symbols`).
class NotationReport {
  const NotationReport({
    this.definedCount = 0,
    this.undefinedSymbols = const [],
    this.orphanDefinitions = const [],
    this.checked = false,
  });

  /// Symbols the contract defines.
  final int definedCount;

  /// Symbols the prose uses that the contract never defines.
  final List<String> undefinedSymbols;

  /// Symbols the contract defines that the report never uses.
  final List<String> orphanDefinitions;

  final bool checked;

  bool get passes => undefinedSymbols.isEmpty && orphanDefinitions.isEmpty;

  String get status => !checked
      ? 'N/A'
      : passes
      ? 'PASS'
      : 'WARN';

  String summary({required bool isEnglish}) => isEnglish
      ? '$definedCount defined · ${undefinedSymbols.length} undefined · '
            '${orphanDefinitions.length} unused'
      : '$definedCount معرّف · ${undefinedSymbols.length} غير معرّف · '
            '${orphanDefinitions.length} غير مستخدم';

  List<String> detailLines({required bool isEnglish}) => [
    if (undefinedSymbols.isNotEmpty)
      isEnglish
          ? 'Used but never defined: ${undefinedSymbols.join(', ')}'
          : 'مستخدم دون تعريف: ${undefinedSymbols.join('، ')}',
    if (orphanDefinitions.isNotEmpty)
      isEnglish
          ? 'Defined but never used: ${orphanDefinitions.join(', ')}'
          : 'معرّف دون استخدام: ${orphanDefinitions.join('، ')}',
  ];
}

/// Deterministic notation guard: every symbol in the prose must be declared in
/// the contract, and every declared symbol must appear somewhere.
///
/// Runs after writing and costs no model request. Subscripts are folded so
/// `σ_e`, `σ_{t-1}` and `σ` all resolve to the same declared symbol, while code
/// identifiers count as usage without ever being reported as undefined.
class NotationContractEnforcer {
  const NotationContractEnforcer();

  static final RegExp _subscript = RegExp(r'[_^]\{[^}]*\}');
  static final RegExp _simpleSubscript = RegExp(r'[_^][A-Za-z0-9]+$');
  static final RegExp _greek = RegExp(r'[\u0370-\u03FF]');
  static final RegExp _shortLatin = RegExp(r'^[A-Za-z]{1,2}$');
  static final RegExp _candidate = RegExp(
    r'[A-Za-z\u0370-\u03FF][A-Za-z0-9\u0370-\u03FF]*'
    r'(?:[_^]\{[A-Za-z0-9,+\- ]{1,8}\}|[_^][A-Za-z0-9]{1,4})?',
  );

  static const Set<String> _proseWhitelist = {
    'as',
    'by',
    'in',
    'to',
    'we',
    'if',
    'for',
    'an',
    'it',
    'on',
    'of',
    'or',
    'at',
    'ar',
    'cv',
    'ig',
    'vi',
    'hmc',
    'mcmc',
    'rmse',
    'mae',
    'crps',
    'mase',
    'elpd',
    'loo',
    'lfo',
    'psis',
    'ess',
    'ode',
    'sde',
    'nde',
    'pinn',
    // English function words and every-day prose tokens that the 1–2 letter
    // candidate pattern would otherwise report as "used but never defined".
    'a',
    'ad',
    'al',
    'and',
    'are',
    'be',
    'can',
    'did',
    'do',
    'does',
    'eg',
    'he',
    'ie',
    'is',
    'its',
    'no',
    'not',
    'our',
    'per',
    'so',
    'the',
    'up',
    'us',
    'via',
    'was',
    'were',
    'vs',
  };

  /// Standard set, matrix, metric and space identifiers. They are either
  /// declared by `ModelContract` or denote canonical spaces/operators, so they
  /// are never reported as "used but never defined" by the symbol audit.
  static const Set<String> standardIdentifiers = {
    'A',
    'C',
    'E',
    'F',
    'H',
    'I',
    'K',
    'L',
    'KL',
    'M',
    'N',
    'O',
    'P',
    'Q',
    'R',
    'S',
    'T',
    'V',
    'W',
    'X',
    'Z',
  };

  static bool isStandardIdentifier(String base) =>
      standardIdentifiers.contains(base) ||
      standardIdentifiers.contains(base.toUpperCase());

  NotationReport run({
    required String text,
    required Map<String, String> symbols,
  }) {
    if (symbols.isEmpty) return const NotationReport();
    final bases = <String, String>{};
    for (final symbol in symbols.keys) {
      final base = _base(symbol);
      if (base.isEmpty) continue;
      bases.putIfAbsent(base, () => symbol);
    }
    final prose = StringBuffer();
    final code = StringBuffer();
    var inFence = false;
    for (final line in text.replaceAll('\r\n', '\n').split('\n')) {
      if (line.trimLeft().startsWith('```')) {
        inFence = !inFence;
        continue;
      }
      (inFence ? code : prose).writeln(line);
    }
    final used = <String>{};
    final undefined = <String>{};
    _collect(prose.toString(), bases, used, undefined, reportUndefined: true);
    _collect(code.toString(), bases, used, undefined, reportUndefined: false);
    final orphans = <String>[
      for (final entry in bases.entries)
        if (!used.contains(entry.key)) entry.value,
    ];
    final undefinedList = undefined.toList(growable: false)
      ..sort((a, b) => a.compareTo(b));
    return NotationReport(
      definedCount: symbols.length,
      undefinedSymbols: undefinedList.take(10).toList(growable: false),
      orphanDefinitions: orphans.take(10).toList(growable: false),
      checked: true,
    );
  }

  void _collect(
    String text,
    Map<String, String> bases,
    Set<String> used,
    Set<String> undefined, {
    required bool reportUndefined,
  }) {
    for (final match in _candidate.allMatches(text)) {
      final token = match.group(0)!;
      if (token.length > 12) continue;
      final base = _base(token);
      if (base.isEmpty) continue;
      if (!_greek.hasMatch(base) && !_shortLatin.hasMatch(base)) continue;
      if (bases.containsKey(base)) {
        used.add(base);
        continue;
      }
      if (_proseWhitelist.contains(base.toLowerCase())) continue;
      if (isStandardIdentifier(base)) continue;
      if (reportUndefined) undefined.add(token);
    }
  }

  /// `γ_{j,s}` → `γ`, `σ_e` → `σ`, `F` → `F`.
  static String _base(String symbol) {
    var base = symbol.trim().replaceAll(_subscript, '');
    base = base.replaceAll(_simpleSubscript, '');
    base = base.replaceAll(RegExp(r'[_^{}$]'), '').trim();
    if (base.isEmpty) return '';
    if (_greek.hasMatch(base)) {
      final match = _greek.firstMatch(base);
      return match?.group(0) ?? base;
    }
    return base;
  }
}
