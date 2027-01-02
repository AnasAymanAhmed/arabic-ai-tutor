import 'dart:convert';

import 'research_ir_compiler.dart';
import '../constants/research_limits.dart';

/// One deterministic defect reported by the Engine 3 validators.
class MathFormalismIssue {
  const MathFormalismIssue(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => message;
}

/// Result of canonicalising one LaTeX fragment: the repaired text plus the
/// exact list of repairs that were applied.
class LatexCanonicalResult {
  const LatexCanonicalResult({required this.text, this.repairs = const []});

  final String text;
  final List<String> repairs;

  bool get changed => repairs.isNotEmpty;
}

/// Strict LaTeX canonicaliser and glyph normaliser for `Noto Sans Math`.
///
/// Balances `{}` braces and `\left`/`\right` pairs, then rewrites Greek and
/// statistical commands longest-command-first so `\subseteq` is never split
/// into `\subset` + `eq` and `\infty` is never read as `\in` + `fty`.
class LatexCanonicalizer {
  const LatexCanonicalizer();

  /// Command → Unicode glyph. Order is irrelevant: [canonicalize] always
  /// applies the longest command first.
  static const Map<String, String> glyphMap = {
    'alpha': 'α',
    'beta': 'β',
    'gamma': 'γ',
    'delta': 'δ',
    'epsilon': 'ε',
    'varepsilon': 'ε',
    'zeta': 'ζ',
    'eta': 'η',
    'theta': 'θ',
    'vartheta': 'θ',
    'Theta': 'Θ',
    'iota': 'ι',
    'kappa': 'κ',
    'lambda': 'λ',
    'Lambda': 'Λ',
    'mu': 'μ',
    'nu': 'ν',
    'xi': 'ξ',
    'pi': 'π',
    'rho': 'ρ',
    'sigma': 'σ',
    'Sigma': 'Σ',
    'tau': 'τ',
    'upsilon': 'υ',
    'phi': 'φ',
    'varphi': 'φ',
    'Phi': 'Φ',
    'chi': 'χ',
    'psi': 'ψ',
    'omega': 'ω',
    'Omega': 'Ω',
    'Gamma': 'Γ',
    'Delta': 'Δ',
    'Psi': 'Ψ',
    'propto': '∝',
    'subseteq': '⊆',
    'subset': '⊂',
    'infty': '∞',
    'mid': '∣',
    'times': '×',
    'cdot': '·',
    'nabla': '∇',
    'partial': '∂',
    'sum': '∑',
    'prod': '∏',
    'int': '∫',
    'approx': '≈',
    'neq': '≠',
    'leq': '≤',
    'geq': '≥',
    'le': '≤',
    'ge': '≥',
    'forall': '∀',
    'exists': '∃',
    'in': '∈',
    'to': '→',
    'rightarrow': '→',
    'mapsto': '↦',
    'pm': '±',
    'sim': '∼',
    'ell': 'ℓ',
    'mathbb{R}': 'ℝ',
    'mathbb{N}': 'ℕ',
    'mathbb{Z}': 'ℤ',
    'mathcal{L}': 'ℒ',
    'mathcal{O}': '𝒪',
    'mathcal{D}': '𝒟',
    'top': '⊤',
    'perp': '⊥',
    'langle': '⟨',
    'rangle': '⟩',
    'Vert': '‖',
    'lVert': '‖',
    'rVert': '‖',
  };

  static final List<String> _orderedCommands = _sortLongestFirst(glyphMap.keys);

  static final RegExp _hatCommand = RegExp(r'\\hat\{([A-Za-z])\}');
  static final RegExp _barCommand = RegExp(r'\\bar\{([A-Za-z])\}');
  static final RegExp _tildeCommand = RegExp(r'\\tilde\{([A-Za-z])\}');
  static final RegExp _leftRight = RegExp(r'\\(left|right)(?![a-zA-Z])');

  static final RegExp _matrixEnvironment = RegExp(
    r'\\begin\{([bpvVB]?matrix|array)\}([\s\S]*?)\\end\{\1\}',
  );
  static final RegExp _matrixBegin = RegExp(r'\\begin\{[bpvVB]?matrix\}');
  static final RegExp _matrixEnd = RegExp(r'\\end\{[bpvVB]?matrix\}');
  static final RegExp _bareMatrixArtifact = RegExp(
    r'\bpmatrix\b([\s\S]*?)\bpmatrix\b',
    caseSensitive: false,
  );
  static final RegExp _looseMatrixWord = RegExp(
    r'\bpmatrix\b',
    caseSensitive: false,
  );
  static final RegExp _singleMatrixWord = RegExp(
    r'\bpmatrix\b([^\n]*)',
    caseSensitive: false,
  );

  /// Rewrites every matrix environment into bracketed notation
  /// (`\begin{pmatrix} a & b \\ c & d \end{pmatrix}` → `[ a, b ; c, d ]`) and
  /// removes raw `pmatrix` artifacts left by an earlier sanitiser, so the word
  /// `pmatrix` can never leak into the exported PDF.
  static String normalizeMatrices(String text) {
    if (!text.contains('matrix') && !text.contains('array')) return text;
    var changed = false;
    var result = text.replaceAllMapped(_matrixEnvironment, (match) {
      changed = true;
      var body = match.group(2) ?? '';
      // `\begin{array}{cc}` carries a column spec before the first cell.
      if (match.group(1) == 'array') {
        body = body.replaceFirst(RegExp(r'^\s*\{[^}]*\}'), '');
      }
      return _matrixBody(body);
    });
    result = result.replaceAllMapped(_bareMatrixArtifact, (match) {
      changed = true;
      return _matrixBody(match.group(1) ?? '');
    });
    // A single stray `pmatrix` token (no closing one) still owns the rest of
    // its line as the matrix body.
    result = result.replaceAllMapped(_singleMatrixWord, (match) {
      final body = match.group(1) ?? '';
      if (body.trim().isEmpty) return '';
      changed = true;
      return _matrixBody(body);
    });
    if (result.contains('pmatrix')) {
      result = result
          .replaceAll(_matrixBegin, '[')
          .replaceAll(_matrixEnd, ']')
          .replaceAll(_looseMatrixWord, '');
      changed = true;
    }
    if (!changed) return text;
    return result
        .replaceAll(RegExp(r'\[\s*\]'), '')
        .replaceAll(RegExp(r'[ \t]{2,}'), ' ');
  }

  static String _matrixBody(String body) {
    final rows = <String>[];
    for (final row in body.split(RegExp(r'\\\\(?:\[[^\]]*\])?'))) {
      final cells = [
        for (final cell in row.split('&'))
          if (cell.trim().isNotEmpty) cell.trim(),
      ];
      if (cells.isEmpty) continue;
      rows.add(cells.join(', '));
    }
    if (rows.isEmpty) return '';
    return '[ ${rows.join(' ; ')} ]';
  }

  static List<String> _sortLongestFirst(Iterable<String> commands) {
    final sorted = [for (final command in commands) '\\$command'];
    sorted.sort((a, b) {
      final byLength = b.length.compareTo(a.length);
      return byLength != 0 ? byLength : a.compareTo(b);
    });
    return sorted;
  }

  /// Canonicalises every non-fenced line of [text].
  LatexCanonicalResult canonicalize(String text) {
    final repairs = <String>[];
    final output = <String>[];
    final prose = <String>[];
    var inFence = false;
    void flushProse() {
      if (prose.isEmpty) return;
      final normalised = normalizeMatrices(prose.join('\n'));
      for (final line in normalised.split('\n')) {
        output.add(_canonicalizeLine(line, repairs));
      }
      prose.clear();
    }

    for (final line in text.replaceAll('\r\n', '\n').split('\n')) {
      if (line.trimLeft().startsWith('```')) {
        flushProse();
        output.add(line);
        inFence = !inFence;
        continue;
      }
      if (inFence) {
        output.add(line);
        continue;
      }
      prose.add(line);
    }
    flushProse();
    return LatexCanonicalResult(text: output.join('\n'), repairs: repairs);
  }

  String _canonicalizeLine(String line, List<String> repairs) {
    var result = _balanceLeftRight(line, repairs);
    result = _balanceBraces(result, repairs);
    return _normalizeGlyphs(result);
  }

  String _balanceLeftRight(String line, List<String> repairs) {
    final matches = _leftRight.allMatches(line).toList(growable: false);
    if (matches.isEmpty) return line;
    final buffer = StringBuffer();
    var cursor = 0;
    var depth = 0;
    var dropped = 0;
    for (final match in matches) {
      buffer.write(line.substring(cursor, match.start));
      cursor = match.end;
      if (match.group(1) == 'left') {
        depth++;
        buffer.write(match.group(0));
      } else if (depth == 0) {
        dropped++;
      } else {
        depth--;
        buffer.write(match.group(0));
      }
    }
    buffer.write(line.substring(cursor));
    if (dropped > 0) {
      repairs.add('removed $dropped unmatched \\right command(s)');
    }
    if (depth > 0) {
      buffer.write(' ${List.filled(depth, r'\right.').join(' ')}');
      repairs.add('closed $depth unpaired \\left command(s) with \\right.');
    }
    return buffer.toString();
  }

  String _balanceBraces(String line, List<String> repairs) {
    final output = StringBuffer();
    var depth = 0;
    var dropped = 0;
    for (var index = 0; index < line.length; index++) {
      final char = line[index];
      if (char == '\\' && index + 1 < line.length) {
        output.write(char);
        output.write(line[index + 1]);
        index++;
        continue;
      }
      if (char == '{') {
        depth++;
        output.write(char);
        continue;
      }
      if (char == '}') {
        if (depth == 0) {
          dropped++;
          continue;
        }
        depth--;
        output.write(char);
        continue;
      }
      output.write(char);
    }
    if (dropped > 0) {
      repairs.add('removed $dropped unbalanced closing brace(s)');
    }
    if (depth > 0) {
      output.write(List.filled(depth, '}').join());
      repairs.add('closed $depth unclosed "{" brace(s)');
    }
    return output.toString();
  }

  String _normalizeGlyphs(String line) {
    var result = line.replaceAllMapped(
      _hatCommand,
      (match) => '${match.group(1)}\u0302',
    );
    result = result.replaceAllMapped(
      _barCommand,
      (match) => '${match.group(1)}\u0304',
    );
    result = result.replaceAllMapped(
      _tildeCommand,
      (match) => '${match.group(1)}\u0303',
    );
    for (final command in _orderedCommands) {
      final glyph = glyphMap[command.substring(1)];
      if (glyph == null) continue;
      final pattern = RegExp('${RegExp.escape(command)}(?![a-zA-Z])');
      result = result.replaceAll(pattern, glyph);
    }
    return result;
  }
}

/// Cross-checks the variables of a formal section against `ResearchIR.symbols`
/// and verifies matrix/vector dimension compatibility of `@` products.
class TensorDimensionalityChecker {
  const TensorDimensionalityChecker();

  static const int maxIssues = 4;

  static const Set<String> _functionWhitelist = {
    'log',
    'ln',
    'exp',
    'sin',
    'cos',
    'tan',
    'arg',
    'argmax',
    'argmin',
    'max',
    'min',
    'sup',
    'inf',
    'rank',
    'det',
    'tr',
    'diag',
    'vec',
    'var',
    'cov',
    'corr',
    'std',
    'mean',
    'Pr',
    'KL',
    'CRPS',
    'ELPD',
    'MASE',
    'RMSE',
    'MAE',
    'ESS',
    'NUTS',
    'HMC',
    'ADVI',
    'Laplace',
    'MAP',
    'MCMC',
    'MLE',
    'VI',
    'GP',
    'AR',
    'MA',
    'ARIMA',
    'SARIMA',
    'ETS',
    'BSTS',
    'LSTM',
    'RNN',
    'SSM',
    'PyMC',
    'Stan',
    'NumPy',
  };

  List<MathFormalismIssue> check(String text, {required ResearchIr ir}) {
    final issues = <MathFormalismIssue>[];
    if (ir.symbols.isEmpty) return issues;

    final undeclared = <String>{};
    for (final segment in mathSegments(text)) {
      for (final match in RegExp(
        r'\\?[A-Za-z\u0370-\u03FF][A-Za-z0-9\u0370-\u03FF]*',
      ).allMatches(segment)) {
        final token = match.group(0)!;
        if (token.startsWith(r'\')) continue;
        // Plain prose words carry no subscript and are not single capitals; the
        // notation contract enforcer already owns that surface.
        final next = match.end < segment.length ? segment[match.end] : '';
        final hasScript = next == '_' || next == '^';
        final isSingleCapital = RegExp(r'^[A-Z]$').hasMatch(token);
        final isGreek = RegExp(r'^[\u0370-\u03FF]$').hasMatch(token);
        if (!hasScript && !isSingleCapital && !isGreek) continue;
        if (_functionWhitelist.contains(token)) continue;
        if (RegExp(r'^[A-Z]{2,}$').hasMatch(token)) continue;
        if (ir.symbolFor(token) != null) continue;
        undeclared.add(token);
      }
    }
    for (final token in undeclared.take(maxIssues)) {
      issues.add(
        MathFormalismIssue(
          'tensor.undeclared_symbol',
          'symbol "$token" is used but absent from ResearchIR.symbols',
        ),
      );
    }

    for (final symbol in ir.symbols) {
      if (symbol.requiresShape && symbol.dimensions.isEmpty) {
        issues.add(
          MathFormalismIssue(
            'tensor.missing_shape',
            '${symbol.mathType} symbol "${symbol.symbol}" has no explicit shape',
          ),
        );
      }
    }

    issues.addAll(_checkProducts(text, ir));
    return issues.take(maxIssues + maxIssues).toList(growable: false);
  }

  List<MathFormalismIssue> _checkProducts(String text, ResearchIr ir) {
    final issues = <MathFormalismIssue>[];
    final product = RegExp(
      r'([A-Za-z\u0370-\u03FF][A-Za-z0-9_]*)\s*(?:@|·|\\cdot|\\times)\s*'
      r'([A-Za-z\u0370-\u03FF][A-Za-z0-9_]*)',
    );
    final equation = RegExp(
      r'^\s*([A-Za-z\u0370-\u03FF][A-Za-z0-9_]*)\s*=\s*(.+)$',
    );
    for (final segment in mathSegments(text)) {
      final lhs = equation.firstMatch(segment);
      final leftSymbol = lhs == null ? null : ir.symbolFor(lhs.group(1)!);
      for (final match in product.allMatches(segment)) {
        final first = ir.symbolFor(match.group(1)!);
        final second = ir.symbolFor(match.group(2)!);
        if (first == null || second == null) continue;
        final firstDims = first.dimensions;
        final secondDims = second.dimensions;
        if (firstDims.isEmpty || secondDims.isEmpty) continue;
        if (firstDims.last != secondDims.first) {
          issues.add(
            MathFormalismIssue(
              'tensor.shape_mismatch',
              'shape mismatch: ${first.symbol} ${first.shape} @ '
                  '${second.symbol} ${second.shape} — inner dimensions '
                  '${firstDims.last} ≠ ${secondDims.first}',
            ),
          );
          continue;
        }
        if (firstDims.length != 2) continue;
        final expected = secondDims.length >= 2
            ? <String>[firstDims.first, secondDims.last]
            : <String>[firstDims.first];
        if (expected.length < 2) continue;
        final declared = leftSymbol?.dimensions ?? const <String>[];
        if (declared.isEmpty || declared.length != expected.length) continue;
        var agrees = true;
        for (var index = 0; index < expected.length; index++) {
          if (declared[index] != expected[index]) agrees = false;
        }
        if (agrees) continue;
        issues.add(
          MathFormalismIssue(
            'tensor.shape_mismatch',
            'product ${first.symbol} @ ${second.symbol} yields '
                '(${expected.join(', ')}) but ${leftSymbol!.symbol} is declared '
                '${leftSymbol.shape}',
          ),
        );
      }
    }
    return issues
        .take(TensorDimensionalityChecker.maxIssues)
        .toList(growable: false);
  }
}

/// Guards physical-unit homogeneity: quantities with different units may never
/// be added without an explicit conversion factor.
class UnitHomogeneityGuard {
  const UnitHomogeneityGuard();

  static const int maxIssues = 4;

  static const Set<String> _dimensionless = {
    '',
    'unspecified',
    'dimensionless',
    'none',
    'unitless',
    'index',
    'probability',
    'ratio',
    'count',
    'scalar',
  };

  List<MathFormalismIssue> check(String text, {required ResearchIr ir}) {
    final issues = <MathFormalismIssue>[];
    final units = <String, String>{};
    for (final symbol in ir.symbols) {
      units[symbol.symbol.toLowerCase()] = _unitClass(symbol.unitOrDomain);
    }
    if (units.isEmpty) return issues;

    final seen = <String>{};
    for (final segment in mathSegments(text)) {
      final additive = RegExp(
        r'([A-Za-z\u0370-\u03FF][A-Za-z0-9_]*)\s*([+\-])\s*'
        r'([A-Za-z\u0370-\u03FF][A-Za-z0-9_]*)',
      );
      for (final match in additive.allMatches(segment)) {
        final left = _lookup(units, match.group(1)!);
        final right = _lookup(units, match.group(3)!);
        if (left == null || right == null) continue;
        if (left.$2 == right.$2) continue;
        if (_dimensionless.contains(left.$2) ||
            _dimensionless.contains(right.$2)) {
          continue;
        }
        final key = '${left.$1}+${right.$1}';
        if (!seen.add(key)) continue;
        issues.add(
          MathFormalismIssue(
            'unit.inhomogeneous_addition',
            'incompatible units added without a conversion factor: '
                '${left.$1} (${left.$2}) ${match.group(2)} '
                '${right.$1} (${right.$2})',
          ),
        );
      }

      final transcendental = RegExp(
        r'\\?\b(?:log|ln|exp|sin|cos)\s*\(([^()]{1,80})\)',
      );
      for (final match in transcendental.allMatches(segment)) {
        final inner = match.group(1)!;
        for (final entry in units.entries) {
          final unit = entry.value;
          if (_dimensionless.contains(unit)) continue;
          if (!RegExp('\\b${RegExp.escape(entry.key)}\\b').hasMatch(inner)) {
            continue;
          }
          final key = 'log:${entry.key}';
          if (!seen.add(key)) continue;
          issues.add(
            MathFormalismIssue(
              'unit.transcendental_argument',
              'transcendental function applied to the dimensional quantity '
                  '"${entry.key}" ($unit); divide by an explicit reference scale '
                  'first',
            ),
          );
        }
      }
    }
    return issues.take(maxIssues).toList(growable: false);
  }

  static (String, String)? _lookup(Map<String, String> units, String raw) {
    final key = raw.toLowerCase();
    if (units.containsKey(key)) return (raw, units[key]!);
    final base = key.split(RegExp(r'[_^]')).first;
    if (units.containsKey(base)) return (raw, units[base]!);
    return null;
  }

  static String _unitClass(String raw) {
    final value = raw.trim().toLowerCase();
    if (value.isEmpty) return '';
    if (value.contains('second') ||
        value.contains('ثانية') ||
        value == 's' ||
        value.contains('time') ||
        value.contains('زمن')) {
      return 'time';
    }
    if (value.contains('meter') ||
        value.contains('metre') ||
        value.contains('متر') ||
        value.contains('length')) {
      return 'length';
    }
    if (value.contains('kilogram') ||
        value.contains('gram') ||
        value.contains('kg') ||
        value.contains('mass') ||
        value.contains('كتلة')) {
      return 'mass';
    }
    if (value.contains('kelvin') ||
        value.contains('celsius') ||
        value.contains('temperature') ||
        value.contains('حرارة')) {
      return 'temperature';
    }
    if (value.contains('currency') ||
        value.contains('usd') ||
        value.contains('dollar') ||
        value.contains('جنيه') ||
        value.contains('دولار')) {
      return 'currency';
    }
    if (value.contains('variance') || value.contains('تباين')) {
      return 'variance';
    }
    if (value.contains('count') || value.contains('عدد')) return 'count';
    if (_dimensionless.contains(value)) return 'dimensionless';
    return value;
  }
}

/// Ensures every major theorem/objective is tagged `[Supports H1]` / `[Supports
/// H2]` and that each tag names a hypothesis that exists in `ResearchIR`.
class HypothesisTraceability {
  const HypothesisTraceability();

  static const int maxIssues = 5;

  static final RegExp _statement = RegExp(
    r'^\s*(?:#{1,6}\s*)?(?:\*\*|__)?\s*'
    r'(Theorem|Lemma|Proposition|Corollary|Objective|Algorithm|'
    r'مبرهنة|قضية|لمّة|هدف|خوارزمية)\s*([0-9]+)?',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _tag = RegExp(
    r'\[\s*(?:supports?|يدعم)\s+((?:H\d+\s*[,،/&]?\s*)+)\]',
    caseSensitive: false,
  );

  List<MathFormalismIssue> check(
    String text, {
    required ResearchIr ir,
    bool requireTheoremAndLemma = true,
  }) {
    final issues = <MathFormalismIssue>[];
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    var theoremCount = 0;
    var lemmaCount = 0;
    for (var index = 0; index < lines.length; index++) {
      final match = _statement.firstMatch(lines[index]);
      if (match == null) continue;
      final kind = match.group(1)!.toLowerCase();
      final isTheorem = kind == 'theorem' || kind == 'مبرهنة';
      final isLemma = kind == 'lemma' || kind == 'لمّة';
      final isObjective = kind == 'objective' || kind == 'هدف';
      if (isTheorem) theoremCount++;
      if (isLemma) lemmaCount++;
      if (!isTheorem && !isLemma && !isObjective) continue;
      final label = '${match.group(1)}${match.group(2) ?? ''}'.trim();
      String? tag;
      for (
        var cursor = index;
        cursor < index + 15 && cursor < lines.length;
        cursor++
      ) {
        final candidate = _tag.firstMatch(lines[cursor]);
        if (candidate != null) {
          tag = candidate.group(1);
          break;
        }
      }
      if (tag == null) {
        issues.add(
          MathFormalismIssue(
            'trace.missing_hypothesis_tag',
            '$label has no [Supports H#] traceability tag',
          ),
        );
        continue;
      }
      for (final id in RegExp(r'H\d+', caseSensitive: false).allMatches(tag)) {
        final normalised = id.group(0)!.toUpperCase();
        if (ir.hypothesisIds.contains(normalised)) continue;
        issues.add(
          MathFormalismIssue(
            'trace.unknown_hypothesis',
            '$label cites unknown hypothesis $normalised',
          ),
        );
      }
    }
    if (requireTheoremAndLemma) {
      if (theoremCount == 0) {
        issues.add(
          const MathFormalismIssue(
            'trace.missing_theorem',
            'no numbered Theorem statement found (Theorem 1 is mandatory)',
          ),
        );
      }
      if (lemmaCount == 0) {
        issues.add(
          const MathFormalismIssue(
            'trace.missing_lemma',
            'no numbered Lemma statement found (Lemma 1 is mandatory)',
          ),
        );
      }
    }
    return issues.take(maxIssues).toList(growable: false);
  }
}

/// The `MathToCodeSpec.json` contract emitted by Engine 3 Pass 3C.
class MathToCodeSpec {
  const MathToCodeSpec({
    required this.objective,
    this.logPosterior = '',
    this.steps = const [],
    this.timeComplexity = '',
    this.spaceComplexity = '',
    this.stabilityGuards = const [],
    this.seed,
  });

  static const int requiredSeed = 42;
  static const List<String> requiredGuards = [
    'log-sum-exp',
    'cholesky',
    'gradient-clipping',
  ];

  final String objective;
  final String logPosterior;
  final List<String> steps;
  final String timeComplexity;
  final String spaceComplexity;
  final List<String> stabilityGuards;
  final int? seed;

  bool get hasObjective => objective.trim().isNotEmpty;
  bool get hasLogPosterior => logPosterior.trim().isNotEmpty;

  Map<String, dynamic> toJson() => {
    'objective': objective,
    'log_posterior': logPosterior,
    'algorithm_steps': steps,
    'complexity': {'time': timeComplexity, 'space': spaceComplexity},
    'stability_guards': stabilityGuards,
    'seed': seed,
  };

  factory MathToCodeSpec.fromJson(Map value) {
    final complexity = value['complexity'];
    final guards = value['stability_guards'] ?? value['guards'];
    final steps = value['algorithm_steps'] ?? value['steps'];
    return MathToCodeSpec(
      objective: (value['objective'] ?? value['target'] ?? '')
          .toString()
          .trim(),
      logPosterior:
          (value['log_posterior'] ??
                  value['log_posterior_equation'] ??
                  value['objective_equation'] ??
                  '')
              .toString()
              .trim(),
      steps: [
        if (steps is List)
          for (final step in steps)
            if (step != null && step.toString().trim().isNotEmpty)
              step.toString().trim(),
      ],
      timeComplexity:
          (complexity is Map ? complexity['time'] : value['time_complexity'])
              ?.toString()
              .trim() ??
          '',
      spaceComplexity:
          (complexity is Map ? complexity['space'] : value['space_complexity'])
              ?.toString()
              .trim() ??
          '',
      stabilityGuards: [
        if (guards is List)
          for (final guard in guards)
            if (guard != null && guard.toString().trim().isNotEmpty)
              guard.toString().trim(),
      ],
      seed: value['seed'] is num
          ? (value['seed'] as num).toInt()
          : int.tryParse(value['seed']?.toString() ?? ''),
    );
  }

  /// Extracts the first JSON object of [raw]; `null` when it is not parseable.
  static MathToCodeSpec? tryParse(String raw) {
    for (final block in RegExp(
      r'```(?:json)?\s*\n?([\s\S]*?)```',
    ).allMatches(raw)) {
      final spec = _decodeSpec(block.group(1) ?? '');
      if (spec != null) return spec;
    }
    final marker = raw.indexOf('{"');
    if (marker < 0) return _decodeSpec(raw);
    final end = _matchingBrace(raw, marker);
    if (end < 0) return null;
    return _decodeSpec(raw.substring(marker, end + 1));
  }

  static MathToCodeSpec? _decodeSpec(String raw) {
    final text = raw.trim();
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(text.substring(start, end + 1));
    } on FormatException {
      return null;
    }
    if (decoded is! Map) return null;
    final spec = MathToCodeSpec.fromJson(decoded);
    return spec.hasObjective || spec.hasLogPosterior ? spec : null;
  }

  static int _matchingBrace(String text, int start) {
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var index = start; index < text.length; index++) {
      final char = text[index];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (char == r'\') {
          escaped = true;
        } else if (char == '"') {
          inString = false;
        }
        continue;
      }
      if (char == '"') {
        inString = true;
        continue;
      }
      if (char == '{') depth++;
      if (char == '}') {
        depth--;
        if (depth == 0) return index;
      }
    }
    return -1;
  }

  /// Deterministic spec used when the writer omits the artefact.
  static MathToCodeSpec deterministic(ResearchIr ir) {
    final metric = ir.alternatives.isEmpty
        ? 'CRPS'
        : ir.alternatives.first.targetMetric;
    return MathToCodeSpec(
      objective:
          'Minimise the expected posterior predictive loss ($metric) over the '
          'typed state-space parameters θ, σ_e, Q, R declared in ResearchIR.',
      logPosterior:
          'log p(θ, σ_e | y) = Σ_t log N(y_t | H θ_t, R) + '
          'Σ_t log N(θ_t | F θ_{t-1}, Q) + log p(θ_0) + log p(σ_e) − log Z',
      steps: const [
        'Assemble the observation matrix H, the transition matrix F and the '
            'noise covariances Q and R from the typed symbol table.',
        'Run pytensor.scan over t = 1..T to evaluate the latent states in the '
            'topological order of the concept DAG.',
        'Evaluate the log-posterior with log-sum-exp stabilisation and a '
            'Cholesky factorisation of the covariance matrices.',
        'Draw samples with NUTS/HMC using the analytical gradient '
            '∇_θ log p(θ | y) and clip the gradient norm.',
        'Report R̂, ESS_bulk, ELPD-LOO and CRPS with 95% intervals.',
      ],
      timeComplexity: 'O(T p^3) per leapfrog step',
      spaceComplexity: 'O(T p^2)',
      stabilityGuards: const [
        'log-sum-exp',
        'cholesky jitter εI',
        'gradient-clipping',
        'SEED = 42',
      ],
      seed: requiredSeed,
    );
  }
}

/// Validates the `MathToCodeSpec.json` artefact against the 10-pillar contract.
class MathToCodeSpecValidator {
  const MathToCodeSpecValidator();

  List<MathFormalismIssue> validate(MathToCodeSpec? spec) {
    if (spec == null) {
      return const [
        MathFormalismIssue(
          'spec.missing',
          'MathToCodeSpec.json is missing or not parseable',
        ),
      ];
    }
    final issues = <MathFormalismIssue>[];
    if (!spec.hasObjective) {
      issues.add(
        const MathFormalismIssue(
          'spec.missing_objective',
          'MathToCodeSpec has no objective',
        ),
      );
    }
    if (!spec.hasLogPosterior) {
      issues.add(
        const MathFormalismIssue(
          'spec.missing_log_posterior',
          'MathToCodeSpec has no exact log-posterior/objective equation',
        ),
      );
    }
    if (spec.steps.length < 3) {
      issues.add(
        const MathFormalismIssue(
          'spec.missing_steps',
          'Algorithm 1 needs at least three numbered steps',
        ),
      );
    }
    if (spec.timeComplexity.isEmpty || spec.spaceComplexity.isEmpty) {
      issues.add(
        const MathFormalismIssue(
          'spec.missing_complexity',
          'MathToCodeSpec needs both a time and a space O(·) complexity entry',
        ),
      );
    }
    final normalised = [
      for (final guard in spec.stabilityGuards)
        guard.toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), ''),
    ];
    for (final required in MathToCodeSpec.requiredGuards) {
      final needle = required.replaceAll(RegExp(r'[\s_\-]+'), '');
      if (!normalised.any((guard) => guard.contains(needle))) {
        issues.add(
          MathFormalismIssue(
            'spec.missing_guard',
            'MathToCodeSpec is missing the "$required" numerical stability guard',
          ),
        );
      }
    }
    if (spec.seed != MathToCodeSpec.requiredSeed) {
      issues.add(
        MathFormalismIssue(
          'spec.missing_seed',
          'MathToCodeSpec must pin SEED = ${MathToCodeSpec.requiredSeed} '
              '(found ${spec.seed ?? 'none'})',
        ),
      );
    }
    return issues;
  }
}

/// Aggregated Engine 3 verdict.
class MathFormalismReport {
  const MathFormalismReport({
    this.issues = const [],
    this.repairs = const [],
    this.canonicalText = '',
    this.spec,
  });

  final List<MathFormalismIssue> issues;

  /// Canonicalisation repairs that were applied deterministically.
  final List<String> repairs;
  final String canonicalText;
  final MathToCodeSpec? spec;

  bool get passed => issues.isEmpty;

  List<String> get messages => [for (final issue in issues) issue.message];

  String get feedback => [
    for (var index = 0; index < issues.length; index++)
      '${index + 1}. ${issues[index].message}',
  ].join('\n');
}

/// Engine 3 — `الرياضيات والخوارزميات` — 10-pillar mathematical formalism and
/// proof verification, governed by the compiled `ResearchIR`.
class MathFormalismValidator {
  const MathFormalismValidator();

  static const double temperature = 0.10;
  static const int maxTokens = ResearchLimits.maxOutputTokens;
  static const Duration timeout = ResearchLimits.chapterTimeout;

  static const int maxReportedIssues = 8;

  static const List<String> pillars = [
    'P1 measure-theoretic probability space (Ω, ℱ, ℙ) and the random variables',
    'P2 state-space / differential equations solved in concept-DAG order',
    'P3 analytical gradients ∇_θ L and stationarity conditions',
    'P4 Jacobians, Fisher information and the identifiability link',
    'P5 boundary & singularity stress guards (t → 0, t → ∞, σ → 0, jitter εI)',
    'P6 Theorem 1 — identifiability/consistency with assumptions A1–A3',
    'P7 Lemma 1 — convergence rate / error bound',
    'P8 Skeptical Reviewer (Critic–Actor) audit before any proof is locked',
    'P9 inference trade-off table (NUTS/HMC vs ADVI vs Laplace)',
    'P10 Algorithm 1 + O(·) ledger + validated MathToCodeSpec.json',
  ];

  static const LatexCanonicalizer canonicalizer = LatexCanonicalizer();
  static const TensorDimensionalityChecker tensors =
      TensorDimensionalityChecker();
  static const UnitHomogeneityGuard units = UnitHomogeneityGuard();
  static const HypothesisTraceability traceability = HypothesisTraceability();
  static const MathToCodeSpecValidator specValidator =
      MathToCodeSpecValidator();

  /// Runs every deterministic Engine 3 validator over one math section.
  MathFormalismReport validate(
    String text, {
    required ResearchIr ir,
    bool isEnglish = false,
    bool requireTheoremAndLemma = true,
    String mathToCodeSpecJson = '',
  }) {
    final canonical = canonicalizer.canonicalize(text);
    final issues = <MathFormalismIssue>[
      ...tensors.check(canonical.text, ir: ir),
      ...units.check(canonical.text, ir: ir),
      ...traceability.check(
        canonical.text,
        ir: ir,
        requireTheoremAndLemma: requireTheoremAndLemma,
      ),
    ];
    final spec = MathToCodeSpec.tryParse(
      mathToCodeSpecJson.trim().isEmpty ? canonical.text : mathToCodeSpecJson,
    );
    if (spec != null) {
      issues.addAll(specValidator.validate(spec));
    } else if (mathToCodeSpecJson.trim().isNotEmpty) {
      issues.addAll(specValidator.validate(null));
    }
    return MathFormalismReport(
      issues: issues.take(maxReportedIssues).toList(growable: false),
      repairs: canonical.repairs,
      canonicalText: canonical.text,
      spec: spec,
    );
  }

  /// Pass 3A/3B/3C rules injected into the Engine 3 writer prompts.
  String promptSuffix({
    required int chapterIndex,
    required ResearchIr ir,
    bool isEnglish = false,
  }) {
    final pillarSelection = switch (chapterIndex) {
      2 => [0, 1, 3, 4, 5, 6],
      3 => [2, 4, 7, 8, 9],
      4 => [1, 2, 8, 9],
      5 => [7, 8],
      _ => [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
    };
    final hypotheses = ir.hypothesisIds.toList(growable: false)..sort();
    final pillarBlock = [
      for (final index in pillarSelection) '- ${pillars[index]}',
    ].join('\n');
    if (isEnglish) {
      return 'ENGINE 3 — 10-PILLAR MATHEMATICAL FORMALISM '
          '(temperature 0.10, timeout 180s). Obey every active pillar:\n'
          '$pillarBlock\n'
          'Pass 3A: define the measure space, state the state-space or '
          'differential system in concept-DAG order (${ir.conceptOrder.join(' → ')}), '
          'derive ∇_θ L analytically, give the Jacobian and the Fisher '
          'information, and list the boundary/singularity guards '
          '(t → 0, t → ∞, σ → 0, jitter εI).\n'
          'Pass 3B: prove Theorem 1 (identifiability/consistency) and Lemma 1 '
          '(convergence rate/error bound) with assumptions A1–A3 and a complete '
          'proof, then tag each statement with [Supports H#] for one of '
          '${hypotheses.join(', ')}.\n'
          'Pass 3C: compare NUTS/HMC, ADVI and Laplace in a trade-off table, '
          'write Algorithm 1 as numbered steps with an O(·) time and space '
          'ledger, and emit a MathToCodeSpec.json block with the exact '
          'log-posterior/objective, log-sum-exp, Cholesky jitter εI, gradient '
          'clipping and SEED = 42.\n'
          'Use ONLY the typed ResearchIR symbols and their declared shapes.';
    }
    return 'المحرك الثالث — الصياغة الرياضية ذات الركائز العشر '
        '(الحرارة 0.10، المهلة 180 ثانية). التزم بكل ركيزة مفعّلة:\n'
        '$pillarBlock\n'
        'التمريرة 3A: عرّف فضاء القياس، واعرض نظام الحالة أو المعادلات '
        'التفاضلية بترتيب رسم المفاهيم (${ir.conceptOrder.join(' → ')}), '
        'واشتق ∇_θ L تحليليًا، واذكر اليعقوبي ومعلومات فيشر، واسرد حراس '
        'الحدود والشواذ (t → 0، t → ∞، σ → 0، jitter εI).\n'
        'التمريرة 3B: أثبت المبرهنة 1 (قابلية التحديد/الاتساق) واللمّة 1 '
        '(معدل التقارب/حد الخطأ) بالافتراضات A1–A3 وبرهان كامل، ثم ضع لكل '
        'عبارة وسم [Supports H#] لأحد الفرضيات ${hypotheses.join('، ')}.\n'
        'التمريرة 3C: قارن NUTS/HMC وADVI وLaplace في جدول مفاضلات، واكتب '
        'الخوارزمية 1 بخطوات مرقمة مع سجل تعقيد O(·) زمني وذاكري، وأخرج كتلة '
        'MathToCodeSpec.json تتضمن دالة اللوغاريتم اللاحق/الهدف الصريحة، '
        'وlog-sum-exp، وCholesky jitter εI، وتقصيص التدرج، وSEED = 42.\n'
        'لا تستخدم إلا رموز ResearchIR المصنّفة وأبعادها المعلنة.';
  }

  /// Fallback protection for the Critic–Actor pass: a garbled or offline reply
  /// must never overwrite a valid proof.
  bool acceptsCriticRevision({
    required String original,
    required String candidate,
  }) {
    final trimmed = candidate.trim();
    if (trimmed.isEmpty) return false;
    final originalLength = original.trim().length;
    if (originalLength > 0 && trimmed.length * 2 < originalLength) return false;
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) return false;
    if (!RegExp(
      r'theorem|lemma|proposition|proof|corollary|مبرهنة|لمّة|إثبات|قضية',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(trimmed)) {
      return false;
    }
    final letters = trimmed
        .replaceAll(RegExp(r'[^A-Za-z\u0600-\u06FF]'), '')
        .length;
    return letters / trimmed.length >= 0.45;
  }

  /// Deterministic `MathToCodeSpec` used when the writer omits the artefact.
  MathToCodeSpec deterministicSpec({required ResearchIr ir}) =>
      MathToCodeSpec.deterministic(ir);
}

/// Extracts the math-bearing fragments of a section: inline `$…$`, `\(…\)`,
/// display `\[…\]` and any unfenced line carrying an equation or an operator.
List<String> mathSegments(String text) {
  final segments = <String>[];
  final buffer = StringBuffer();
  var inFence = false;
  for (final line in text.replaceAll('\r\n', '\n').split('\n')) {
    if (line.trimLeft().startsWith('```')) {
      inFence = !inFence;
      continue;
    }
    if (inFence) continue;
    buffer.writeln(line);
  }
  final prose = buffer.toString();
  for (final pattern in [
    RegExp(r'\$([^$]{1,400})\$'),
    RegExp(r'\\\((.{1,400}?)\\\)'),
    RegExp(r'\\\[(.{1,400}?)\\\]'),
  ]) {
    for (final match in pattern.allMatches(prose)) {
      segments.add(match.group(1)!);
    }
  }
  for (final line in prose.split('\n')) {
    if (RegExp(r'[=∈→≤≥∑∇∂]').hasMatch(line)) {
      segments.add(line);
    }
  }
  return segments;
}
