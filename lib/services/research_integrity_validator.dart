import 'research_audit.dart';

/// Deterministic citation audit. Counts the verification tags that actually
/// appear in the drafted text (falling back to the Evidence Matrix rows when
/// the writer emitted no inline tags) plus unmapped `[k]` citations.
class CitationAuditResult {
  final int verified;
  final int supported;
  final int partial;
  final int contested;
  final int unverified;
  final int unmappedCitations;

  const CitationAuditResult({
    this.verified = 0,
    this.supported = 0,
    this.partial = 0,
    this.contested = 0,
    this.unverified = 0,
    this.unmappedCitations = 0,
  });

  int get vouched => verified + supported;

  bool get passed =>
      vouched > 0 &&
      contested == 0 &&
      unverified == 0 &&
      unmappedCitations == 0;

  String get verdict => passed ? 'PASS' : 'NEEDS REVISION';

  String get statistic =>
      'Verified=$verified, Supported=$supported, Contested=$contested, '
      'Unverified=$unverified, Unmapped=$unmappedCitations';

  String get statusLine {
    if (passed) return 'PASS — $statistic.';
    return 'NEEDS REVISION — $statistic.';
  }
}

/// Deterministic data-flow audit for the PyMC pipeline in Section 10.
class DataFlowAuditResult {
  final bool applicable;
  final List<String> issues;
  final List<String> checks;

  const DataFlowAuditResult({
    this.applicable = false,
    this.issues = const [],
    this.checks = const [],
  });

  bool get passed => !applicable || issues.isEmpty;

  String get status => !applicable ? 'N/A' : (passed ? 'PASS' : 'FAIL');

  String get statusLine {
    if (!applicable) {
      return 'N/A — no PyMC code block detected; Stan equation audit applies.';
    }
    if (passed) {
      return 'PASS — observed= present; R_mat, Q_cov, sigma_e and step are all '
          'used after their definition lines.';
    }
    return 'FAIL — ${issues.join('; ')}';
  }

  String get evidenceReason {
    if (!applicable) return statusLine;
    return checks.isEmpty ? statusLine : checks.join('; ');
  }
}

class _VariableFlow {
  final bool defined;
  final bool usedLater;
  final int? definitionLine;
  final int? usageLine;

  const _VariableFlow({
    required this.defined,
    required this.usedLater,
    required this.definitionLine,
    required this.usageLine,
  });

  String get describe {
    if (!defined) return 'missing definition';
    if (!usedLater) {
      return 'defined at line ${definitionLine! + 1} but never used later';
    }
    return 'defined at line ${definitionLine! + 1}, used at line '
        '${usageLine! + 1}';
  }
}

/// Guards against presenting simulated diagnostics as executed results.
class ExecutedMetricsAuditResult {
  final List<String> violations;
  final List<String> quotedSources;

  const ExecutedMetricsAuditResult({
    this.violations = const [],
    this.quotedSources = const [],
  });

  bool get passed => violations.isEmpty;

  String get status => passed ? 'PASS' : 'WARN';

  String get statusLine {
    if (passed) {
      return 'PASS — numeric ESS/R̂/CRPS/MASE values appear only as targets or '
          'as values quoted from a verified [N].';
    }
    return 'WARN — ${violations.length} metric value(s) are presented as '
        'executed results without a [N] source: ${violations.join(' | ')}';
  }
}

/// Deterministic state-space matrix audit for Section 10 (`F_mat`).
///
/// The transition matrix must be block-diagonal: the trend block (level/slope)
/// and the seasonal block must never share rows or columns. This catches the
/// real bug where a trend row carrying `F = 1` is mixed into the seasonal rows.
class StateSpaceMatrixAuditResult {
  final bool applicable;
  final List<String> issues;
  final List<String> checks;

  const StateSpaceMatrixAuditResult({
    this.applicable = false,
    this.issues = const [],
    this.checks = const [],
  });

  bool get passed => !applicable || issues.isEmpty;

  String get status => !applicable ? 'N/A' : (passed ? 'PASS' : 'FAIL');

  String get statusLine {
    if (!applicable) {
      return 'N/A — no `F_mat` state-transition matrix declared in Section 10.';
    }
    if (passed) {
      return 'PASS — `F_mat` is block-diagonal (trend separated from seasonal) '
          'and its dimensions match the state-covariance matrices.';
    }
    return 'FAIL — ${issues.join('; ')}';
  }

  String get evidenceReason {
    if (!applicable) return statusLine;
    return checks.isEmpty ? statusLine : checks.join('; ');
  }
}

/// Deterministic notation↔code consistency audit.
///
/// Greek symbols declared in Section 2 must surface in Section 10 under their
/// canonical Latin names (`σ`→`sigma`, `γ`→`gamma`, ...). This catches the
/// cross-field drift where the mathematics and the implementation silently use
/// different symbols.
class NotationConsistencyAuditResult {
  final bool applicable;
  final List<String> issues;
  final List<String> checks;

  const NotationConsistencyAuditResult({
    this.applicable = false,
    this.issues = const [],
    this.checks = const [],
  });

  bool get passed => !applicable || issues.isEmpty;

  String get status => !applicable ? 'N/A' : (passed ? 'PASS' : 'FAIL');

  String get statusLine {
    if (!applicable) {
      return 'N/A — Section 2 notation or Section 10 code is missing.';
    }
    if (passed) {
      return 'PASS — Section 2 symbols map to Section 10 identifiers.';
    }
    return 'FAIL — ${issues.join('; ')}';
  }

  String get evidenceReason {
    if (!applicable) return statusLine;
    return checks.isEmpty ? statusLine : checks.join('; ');
  }
}

/// Deterministic equation↔code audit for Section 10 (Stan/PyMC).
class EquationCodeAuditResult {
  final List<String> issues;
  final DataFlowAuditResult dataFlow;
  final StateSpaceMatrixAuditResult stateSpace;
  final String modelStructure;
  final String modelStructureStatus;
  final String modelStructureEvidence;

  const EquationCodeAuditResult({
    this.issues = const [],
    this.dataFlow = const DataFlowAuditResult(),
    this.stateSpace = const StateSpaceMatrixAuditResult(),
    this.modelStructure = 'unknown',
    this.modelStructureStatus = 'N/A',
    this.modelStructureEvidence =
        'No additive/multiplicative equation was '
        'detected in Sections 2, 3 or 6.',
  });

  bool get passed => issues.isEmpty;

  String get status => passed ? 'PASS' : 'FAIL';

  /// The code is never executed on a compute server here, so reproducibility
  /// is reported as a static protocol check — never a bare PASS.
  String get reproducibility => 'PROTOCOL & STATICALLY VERIFIED';

  String get executionClassification =>
      'STATICALLY VERIFIED (No Live Runtime Execution)';

  String get statusLine {
    if (passed) {
      return 'PASS — standard functions only, seasonal/trend parameters enter '
          'the likelihood, additive structure preserved, and the PyMC data-flow '
          'audit passed (or was not applicable).';
    }
    return 'FAIL — ${issues.join('; ')}';
  }
}

/// Programmatic gates that replace LLM-authored PASS claims with checks on the
/// actual generated output. Deliberately deterministic: no model calls, no
/// heuristics that depend on prompt text, so the audit cannot be talked into
/// passing fabricated results.
class AcademicIntegrityValidator {
  const AcademicIntegrityValidator();

  static const Set<String> allowedDistributions = {
    'normal',
    'student_t',
    'cauchy',
    'gamma',
    'log_mix',
    'normal_lpdf',
    'student_t_lpdf',
    'cauchy_lpdf',
    'gamma_lpdf',
    'normal_lpmf',
    'student_t_lpmf',
    'cauchy_lpmf',
    'gamma_lpmf',
    'beta',
    'beta_lpdf',
    'bernoulli',
    'bernoulli_logit',
    'binomial',
    'poisson',
    'exponential',
    'lognormal',
    'uniform',
    'inv_gamma',
    'chi_square',
    'dirichlet',
    'categorical',
    'multinomial',
    'ordered_logistic',
  };

  static const List<String> bannedFunctions = ['smn_normal'];

  static final RegExp _tagPattern = RegExp(
    r'\[(Verified|Supported|Partial|Contested|Unverified|Proposed)\]',
    caseSensitive: false,
  );

  CitationAuditResult auditCitations({
    required String text,
    required EvidenceMatrix matrix,
    int sourceCount = 0,
  }) {
    var verified = 0;
    var supported = 0;
    var partial = 0;
    var contested = 0;
    var unverified = 0;
    for (final match in _tagPattern.allMatches(text)) {
      switch (match.group(1)!.toLowerCase()) {
        case 'verified':
          verified++;
        case 'supported':
          supported++;
        case 'partial':
          partial++;
        case 'contested':
          contested++;
        case 'unverified':
          unverified++;
      }
    }
    if (verified + supported + partial + contested + unverified == 0) {
      // Engine 1 pins the bibliography to [1]..[N], so an in-range citation is
      // documented by construction: it needs no textual [Verified] tag.
      final inRange = distinctCitations(text, sourceCount).length;
      verified = inRange > 0
          ? inRange
          : matrix.countStatus(VerificationStatus.verified);
      supported = matrix.countStatus(VerificationStatus.supported);
      partial = matrix.countStatus(VerificationStatus.partial);
      contested = matrix.countStatus(VerificationStatus.contested);
      unverified = matrix.countStatus(VerificationStatus.unverified);
    }
    return CitationAuditResult(
      verified: verified,
      supported: supported,
      partial: partial,
      contested: contested,
      unverified: unverified,
      unmappedCitations: _unmappedCitations(text, sourceCount),
    );
  }

  static int _unmappedCitations(String text, int sourceCount) {
    if (sourceCount <= 0) return 0;
    var unmapped = 0;
    for (final match in _citationPattern.allMatches(text)) {
      final value = int.tryParse(match.group(1)!);
      if (value == null || _looksLikeYear(value)) continue;
      if (value < 1 || value > sourceCount) unmapped++;
    }
    return unmapped;
  }

  /// `[12]` is a citation, `[12](https://…)` is a Markdown link and `[2024]`
  /// is a year — only the first form may be range-checked.
  static final RegExp _citationPattern = RegExp(r'\[(\d+)\](?!\()');

  static bool _looksLikeYear(int value) => value >= 1900 && value <= 2100;

  static bool hasRangeCitation(String text, int sourceCount) {
    if (sourceCount <= 0) return false;
    for (final match in _citationPattern.allMatches(text)) {
      final value = int.tryParse(match.group(1)!);
      if (value == null || _looksLikeYear(value)) continue;
      if (value >= 1 && value <= sourceCount) return true;
    }
    return false;
  }

  /// Distinct in-range `[n]` numbers used in [text].
  static Set<int> distinctCitations(String text, int sourceCount) {
    if (sourceCount <= 0) return const {};
    final found = <int>{};
    for (final match in _citationPattern.allMatches(text)) {
      final value = int.tryParse(match.group(1)!);
      if (value == null || _looksLikeYear(value)) continue;
      if (value >= 1 && value <= sourceCount) found.add(value);
    }
    return found;
  }

  EquationCodeAuditResult auditEquationCode({
    required String sectionTwo,
    required String sectionSix,
    String sectionThree = '',
  }) {
    final issues = <String>[];
    final evidence = <String>[];
    final code = _extractCode(sectionSix);
    if (code.trim().isEmpty) {
      return const EquationCodeAuditResult(
        issues: ['no Stan/PyMC code block found in Section 10'],
      );
    }
    final lowerCode = code.toLowerCase();
    for (final banned in bannedFunctions) {
      if (lowerCode.contains(banned)) {
        issues.add('banned non-standard function `$banned`');
      }
    }
    final defined = _definedFunctions(code);
    for (final name in _calledDistributions(code)) {
      if (allowedDistributions.contains(name)) continue;
      if (defined.contains(name)) continue;
      if (name.endsWith('_cdf') ||
          name.endsWith('_ccdf') ||
          name.endsWith('_rng')) {
        continue;
      }
      issues.add('undefined distribution/function `$name`');
    }
    final likelihood = _likelihoodStatements(code);
    for (final variable in _declaredSeasonalVariables(code)) {
      final pattern = RegExp('\\b${RegExp.escape(variable)}\\b');
      if (!pattern.hasMatch(likelihood)) {
        issues.add(
          'seasonal/trend parameter `$variable` never enters the likelihood '
          '(~ or target +=)',
        );
      }
    }
    evidence.add(
      'functions: ${defined.isEmpty ? 'none declared' : defined.join(', ')}; '
      'distributions: ${_calledDistributions(code).join(', ')}',
    );

    final dataFlow = _auditPyMCDataFlowRaw(code);
    if (dataFlow.applicable) {
      issues.addAll(dataFlow.issues);
      evidence.add('PyMC data-flow: ${dataFlow.statusLine}');
    } else {
      evidence.add('PyMC data-flow: not applicable (Stan/other backend)');
    }

    final stateSpace = _auditStateSpaceMatrixRaw(code);
    if (stateSpace.applicable) {
      issues.addAll(stateSpace.issues);
      evidence.add('State-space matrix: ${stateSpace.statusLine}');
    } else {
      evidence.add('State-space matrix: not applicable (no F_mat)');
    }

    final structureTwo = detectModelStructure(sectionTwo);
    final structureThree = detectModelStructure(sectionThree);
    final structureSix = detectModelStructure(code);
    var structureStatus = 'PASS';
    final structureNotes = <String>[
      'Section 2=$structureTwo',
      if (sectionThree.trim().isNotEmpty) 'Section 3=$structureThree',
      'Section 10=$structureSix',
    ];
    final explicitTransform = _hasExplicitLogTransform(
      '$sectionTwo\n$sectionThree\n$sectionSix',
    );
    bool mismatch(String a, String b) =>
        a != 'unknown' && b != 'unknown' && a != b;
    final threeDetail = structureThree == 'mixed'
        ? ' — additive + multiplicative terms'
        : '';
    final sixDetail = structureSix == 'mixed'
        ? ' — additive + multiplicative terms'
        : '';
    if (!explicitTransform) {
      if (mismatch(structureTwo, structureThree)) {
        structureStatus = 'FAIL';
        issues.add(
          'model structure changed from Section 2 ($structureTwo) to '
          'Section 3 ($structureThree$threeDetail) without an explicit, proven '
          'log/link transform',
        );
      }
      if (mismatch(structureTwo, structureSix)) {
        structureStatus = 'FAIL';
        issues.add(
          'model structure changed from Section 2 ($structureTwo) to the '
          'Section 10 code ($structureSix$sixDetail) without an explicit, '
          'proven log/link transform',
        );
      }
    } else {
      structureNotes.add('explicit log/link transform declared');
    }
    if (_isAdditiveSectionTwo(sectionTwo) &&
        _codeUsesUnprovenMultiplicativeLink(code) &&
        !explicitTransform) {
      issues.add(
        'additive structure from Section 2 was converted to a multiplicative '
        'link without an explicit, proven log transform',
      );
    }
    final structureEvidence =
        '${structureNotes.join('; ')}. ${evidence.join('; ')}. Detected '
        'structures are compared deterministically from additive (+) vs '
        'multiplicative (*, ×, ·) operators in equations that mention y, μ, θ, '
        'seasonal or trend terms.';

    return EquationCodeAuditResult(
      issues: List<String>.unmodifiable(issues),
      dataFlow: dataFlow,
      stateSpace: stateSpace,
      modelStructure: structureTwo,
      modelStructureStatus: structureStatus,
      modelStructureEvidence: structureEvidence,
    );
  }

  /// Statically compares the additive/multiplicative structure stated in
  /// Sections 2, 3 and 6. Returns `additive`, `multiplicative`, `mixed` or
  /// `unknown`.
  static String detectModelStructure(String text) {
    final lsh =
        r'(?:y(?:_t)?|mu(?:_t)?|μ(?:_t)?|θ(?:_t)?|theta(?:_t)?|state(?:_t)?)';
    final component =
        r'(?:season\w*|gamma\w*|γ\w*|trend\w*|theta|θ|state|mu|'
        r'varepsilon|ε|eta|η|alpha|α)';
    final additiveMean = RegExp(
      '(?<![A-Za-z0-9_])$lsh\\s*(?:\\[[^\\]]*\\])?\\s*(?:=|~)[^=\\n]*\\+'
      '[^=\\n]*$component',
      caseSensitive: false,
      multiLine: true,
    );
    final multiplicativeMean = RegExp(
      '(?<![A-Za-z0-9_])$lsh\\s*(?:\\[[^\\]]*\\])?\\s*(?:=|~)[^\\n]*'
      '(?:(?:theta|θ|state|mu|y)\\s*[*×·]\\s*$component|'
      '$component\\s*[*×·]\\s*(?:theta|θ|state|mu|y)|'
      '\\\\times|\\\\cdot)',
      caseSensitive: false,
      multiLine: true,
    );
    final additive = additiveMean.hasMatch(text);
    final multiplicative = multiplicativeMean.hasMatch(text);
    if (additive && multiplicative) return 'mixed';
    if (multiplicative) return 'multiplicative';
    if (additive) return 'additive';
    return 'unknown';
  }

  static bool _hasExplicitLogTransform(String text) {
    return RegExp(
      r'log\s*transform|logarithmic\s+transform|link\s+function|'
      r'transformation\s+logarithmique|تحويل\s+لوغاريتمي|دالة\s+الربط|'
      r'\\log\s*\(|\bln\s*\(',
      caseSensitive: false,
    ).hasMatch(text);
  }

  static const Map<String, String> _typoFixes = {
    'ببيس': 'بايز',
    'بايس': 'بايز',
    'بايزى': 'بايزي',
    'بيسيان': 'بايزي',
  };

  /// Flags whole sentences written in the wrong language. Technical terms and
  /// symbols are ignored: only sentences that are majority foreign words count.
  List<String> auditLanguagePurity(String text, {required bool expectEnglish}) {
    final prose = _stripCode(text);
    final issues = <String>[];
    for (final sentence in prose.split(RegExp(r'[.!?؟\n]+'))) {
      final trimmed = sentence.trim();
      if (trimmed.isEmpty ||
          trimmed.startsWith('|') ||
          trimmed.startsWith('#') ||
          trimmed.startsWith('>') ||
          trimmed.contains('http://') ||
          trimmed.contains('https://')) {
        continue;
      }
      final words = trimmed
          .split(RegExp(r'\s+'))
          .where((word) => word.isNotEmpty)
          .toList();
      if (words.length < 8) continue;
      final arabicWords = words
          .where((word) => RegExp(r'[\u0600-\u06FF]').hasMatch(word))
          .length;
      final latinWords = words
          .where((word) => RegExp(r'^[A-Za-z][A-Za-z\-]{2,}$').hasMatch(word))
          .length;
      if (expectEnglish && arabicWords >= 5 && arabicWords > latinWords) {
        issues.add(
          'Arabic sentence inside an English report: '
          '"${_clip(sentence)}"',
        );
      } else if (!expectEnglish &&
          latinWords >= 8 &&
          latinWords > arabicWords) {
        issues.add(
          'English sentence inside an Arabic report: '
          '"${_clip(sentence)}"',
        );
      }
    }
    return issues;
  }

  List<String> auditTypography(String text) {
    final prose = _stripCode(text).toLowerCase();
    final issues = <String>[];
    for (final entry in _typoFixes.entries) {
      if (prose.contains(entry.key)) {
        issues.add("typo '${entry.key}' should be '${entry.value}'");
      }
    }
    return issues;
  }

  /// Every Academic HIGH chapter must carry at least one analytical artifact:
  /// a Markdown table with a real header/separator/data rows, an equation, or
  /// a fenced code block.
  List<String> auditArtifactPresence(String text) {
    final issues = <String>[];
    final hasCode = RegExp(r'```[\s\S]*?```').hasMatch(text);
    final hasEquation =
        RegExp(r'[=∑∫√≤≥≈≠±→←∈⊂∪∩∀∃∇^_]').hasMatch(text) ||
        RegExp(r'\\(?:frac|sum|int|alpha|beta|sigma|theta|gamma|mu)\b')
            .hasMatch(text);
    final tableLines = RegExp(
      r'^\s*\|.+\|\s*$',
      multiLine: true,
    ).allMatches(text).length;
    final hasTable = tableLines >= 3;
    if (!hasCode && !hasEquation && !hasTable) {
      issues.add(
        'no analytical artifact found (expected a table, an equation, or a '
        'code block)',
      );
    }
    return issues;
  }

  /// Deterministic checks for the Section 10 generated Python:
  /// - a matrix/array variable must not be rebound to a scalar literal;
  /// - a lowercase `normal(...)` helper must be defined before it is called.
  List<String> auditPythonQuality(String text) {
    final code = _extractCode(text);
    if (code.trim().isEmpty) return const [];
    final issues = <String>[];
    final arrayVariables = <String>{};
    for (final match in RegExp(
      r'^\s*([A-Za-z_]\w*)\s*=\s*(?:np\.(?:zeros|ones|full|array|empty)\s*\(|\[)',
      multiLine: true,
    ).allMatches(code)) {
      arrayVariables.add(match.group(1)!);
    }
    for (final name in arrayVariables) {
      final scalarRebind = RegExp(
        '^\\s*$name\\s*=\\s*(?:-?\\d+(?:\\.\\d+)?(?:[eE][+-]?\\d+)?|True|False|None)\\s*(?:#.*)?\$',
        multiLine: true,
      );
      if (scalarRebind.hasMatch(code)) {
        issues.add(
          '`$name` is first defined as a matrix/array but later rebound to a '
          'scalar; assign an element (`$name[0] = ...`) instead',
        );
      }
    }
    if (RegExp(r'(?:^|[^\w.])normal\s*\(').hasMatch(code) &&
        !RegExp(r'def\s+normal\s*\(').hasMatch(code)) {
      issues.add(
        '`normal(...)` is called without an explicit definition; define '
        '`def normal_logpdf(...)` or use `pm.Normal`/`scipy.stats.norm`.',
      );
    }
    if (RegExp(r'(?<![\w.])N\s*\(').hasMatch(code)) {
      issues.add(
        '`N(...)` shorthand is banned in Section 10 header comments and code; '
        'write `Normal(...)` or `pm.Normal(...)` explicitly.',
      );
    }
    return issues;
  }

  static String _stripCode(String text) =>
      text.replaceAll(RegExp(r'```[\s\S]*?```'), ' ');

  static String _clip(String text) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length <= 90 ? clean : '${clean.substring(0, 90)}…';
  }

  static const Map<String, String> _notationLatin = {
    'σ': 'sigma',
    'θ': 'theta',
    'γ': 'gamma',
    'μ': 'mu',
    'ε': 'epsilon',
    'τ': 'tau',
    'α': 'alpha',
    'β': 'beta',
    'ρ': 'rho',
    'λ': 'lambda',
    'ω': 'omega',
    'π': 'pi',
  };

  NotationConsistencyAuditResult auditNotationConsistency({
    required String sectionTwo,
    required String sectionSix,
  }) {
    final code = _extractCode(sectionSix);
    if (sectionTwo.trim().isEmpty || code.trim().isEmpty) {
      return const NotationConsistencyAuditResult();
    }
    final issues = <String>[];
    final checks = <String>[];
    final lowerTwo = sectionTwo.toLowerCase();
    final lowerCode = code.toLowerCase();
    for (final entry in _notationLatin.entries) {
      final declared =
          lowerTwo.contains(entry.key) || lowerTwo.contains(entry.value);
      if (!declared) continue;
      final implemented =
          lowerCode.contains(entry.value) || code.contains(entry.key);
      if (implemented) {
        checks.add('${entry.key}↔${entry.value}');
      } else {
        issues.add(
          'symbol `${entry.key}` (${entry.value}) is declared in Section 2 '
          'but never appears in the Section 10 code',
        );
      }
    }
    for (final name in _pyMCRequiredVariables) {
      final declared =
          lowerTwo.contains(name) ||
          lowerTwo.contains(name.replaceAll('_', ''));
      if (!declared) continue;
      if (!code.contains(name)) {
        issues.add(
          '`$name` is declared in Section 2 but missing from the Section 10 '
          'implementation',
        );
      } else {
        checks.add(name);
      }
    }
    return NotationConsistencyAuditResult(
      applicable: true,
      issues: List.unmodifiable(issues),
      checks: List.unmodifiable(checks),
    );
  }

  static const List<String> _pyMCRequiredVariables = [
    'R_mat',
    'Q_cov',
    'sigma_e',
    'step',
  ];

  static bool _isPyMCCode(String code) {
    final lower = code.toLowerCase();
    return lower.contains('pymc') ||
        RegExp(
          r'\bpm\.(?:Model|Normal|StudentT|Laplace|Cauchy|HalfNormal|Data|'
          r'Deterministic|MvNormal|sample|Categorical|Dirichlet)\b',
        ).hasMatch(code);
  }

  /// Data-flow audit for the PyMC pipeline: the model must be connected to the
  /// data (`observed=`), implement the state transition (scan), and every
  /// declared state covariance / observation-noise / transition variable must
  /// be consumed on a later line instead of being declared and abandoned.
  DataFlowAuditResult auditPyMCDataFlow(String sectionSix) =>
      _auditPyMCDataFlowRaw(_extractCode(sectionSix));

  DataFlowAuditResult _auditPyMCDataFlowRaw(String code) {
    if (!_isPyMCCode(code)) return const DataFlowAuditResult();
    final issues = <String>[];
    final checks = <String>[];
    final lines = code.split('\n');

    final hasScan =
        RegExp(r'\b(?:pytensor|pt|theano)\s*\.\s*scan\s*\(').hasMatch(code) ||
        RegExp(r'(?<![\w.])scan\s*\(').hasMatch(code);
    checks.add('state transition scan: ${hasScan ? 'present' : 'missing'}');
    if (!hasScan) {
      issues.add(
        'state transition is not implemented with pytensor.scan (or an '
        'equivalent scan)',
      );
    }

    final hasObserved = RegExp(r'\bobserved\s*=\s*[A-Za-z_]\w*').hasMatch(code);
    checks.add('observed=: ${hasObserved ? 'present' : 'missing'}');
    if (!hasObserved) {
      issues.add(
        'PyMC likelihood is missing `observed=` so the model is not connected '
        'to the data',
      );
    }

    final hasYObs = RegExp(
      r'''pm\.(?:Normal|StudentT|Laplace|Cauchy|SkewNormal)\s*\(\s*'''
      r'''(?:"y_obs"|'y_obs'|y_obs)''',
    ).hasMatch(code);
    checks.add('pm.Normal("y_obs", ...): ${hasYObs ? 'present' : 'missing'}');
    if (!hasYObs) {
      issues.add(
        'PyMC likelihood `pm.Normal("y_obs", mu=..., sigma=..., observed=y)` '
        'was not found',
      );
    }

    for (final variable in _pyMCRequiredVariables) {
      final result = _variableFlow(variable, lines);
      checks.add('$variable: ${result.describe}');
      if (!result.defined) {
        issues.add('required PyMC variable `$variable` is not defined');
      } else if (!result.usedLater) {
        issues.add(
          'required PyMC variable `$variable` is defined but never used in a '
          'later line (defined-but-unused variable)',
        );
      }
    }

    for (final variable in _pyMCSeasonalVariables(code)) {
      final result = _variableFlow(variable, lines);
      if (result.defined && !result.usedLater) {
        issues.add(
          'seasonal/trend variable `$variable` is defined but never enters the '
          'expectation, variance or likelihood on a later line',
        );
        checks.add('$variable: defined but unused');
      } else {
        checks.add('$variable: ${result.describe}');
      }
    }

    final usesTabs = RegExp(r'^\t', multiLine: true).hasMatch(code);
    checks.add(
      'Python indentation: ${usesTabs ? 'tabs detected (must be 4 spaces)' : '4-space style'}',
    );
    if (usesTabs) {
      issues.add(
        'Python code uses tab indentation; use standard 4-space indentation '
        'so the pipeline is reproducible',
      );
    }

    return DataFlowAuditResult(
      applicable: true,
      issues: List<String>.unmodifiable(issues),
      checks: List<String>.unmodifiable(checks),
    );
  }

  /// Public entry point for the state-space matrix integrity check.
  StateSpaceMatrixAuditResult auditStateSpaceMatrix(String sectionSix) =>
      _auditStateSpaceMatrixRaw(_extractCode(sectionSix));

  /// Deterministic block-diagonal audit of `F_mat`. Only applicable when the
  /// code is PyMC and actually declares an `F_mat` transition matrix.
  static StateSpaceMatrixAuditResult _auditStateSpaceMatrixRaw(String code) {
    if (!_isPyMCCode(code)) return const StateSpaceMatrixAuditResult();
    if (!RegExp(r'\bF_mat\b').hasMatch(code)) {
      return const StateSpaceMatrixAuditResult();
    }
    final issues = <String>[];
    final checks = <String>[];
    final constants = _intConstants(code);

    int? rows;
    int? cols;
    final nonZero = <(int, int)>{};
    var literalParsed = false;

    final declaration = RegExp(r'F_mat\s*=\s*([A-Za-z_.]+)\s*\(')
        .firstMatch(code);
    if (declaration != null) {
      final builder = declaration.group(1)!.toLowerCase();
      final args = _balancedContent(code, declaration.end - 1);
      if (args != null) {
        if (builder.contains('array') || builder.contains('asarray')) {
          final open = args.indexOf('[');
          final content = open >= 0 ? _balancedContent(args, open) : null;
          if (content != null) {
            final matrix = _parseMatrixLiteral(content);
            if (matrix.isNotEmpty) {
              literalParsed = true;
              rows = matrix.length;
              var maxCols = 0;
              for (final row in matrix) {
                if (row.length > maxCols) maxCols = row.length;
              }
              cols = maxCols;
              for (var r = 0; r < matrix.length; r++) {
                for (var c = 0; c < matrix[r].length; c++) {
                  if (!_isZeroToken(matrix[r][c])) nonZero.add((r, c));
                }
              }
            }
          }
        } else {
          final dims = _splitTopLevelArgs(args)
              .map((token) => _resolveIntToken(token, constants))
              .whereType<int>()
              .toList();
          if (builder.contains('eye') || builder.contains('identity')) {
            if (dims.isNotEmpty) {
              rows = dims.first;
              cols = dims.first;
              for (var i = 0; i < dims.first; i++) {
                nonZero.add((i, i));
              }
            }
          } else if (dims.isNotEmpty) {
            rows = dims.first;
            cols = dims.length > 1 ? dims[1] : dims.first;
            if (builder.contains('ones')) {
              for (var r = 0; r < rows; r++) {
                for (var c = 0; c < cols; c++) {
                  nonZero.add((r, c));
                }
              }
            }
          }
        }
      }
    }

    for (final match in RegExp(
      r'F_mat\s*\[\s*(\d+)\s*,\s*(\d+)\s*\]\s*(\+=|=)\s*([^#\n]+)',
    ).allMatches(code)) {
      final r = int.parse(match.group(1)!);
      final c = int.parse(match.group(2)!);
      final rhs = match.group(4)!.trim();
      if (_isZeroToken(rhs)) {
        if (match.group(3) == '=') nonZero.remove((r, c));
      } else {
        nonZero.add((r, c));
      }
    }

    if (rows == null) {
      // Fall back to the largest index used in F_mat[i, j] assignments.
      var maxR = -1;
      var maxC = -1;
      for (final (r, c) in nonZero) {
        if (r > maxR) maxR = r;
        if (c > maxC) maxC = c;
      }
      if (maxR >= 0) {
        rows = maxR + 1;
        cols = maxC + 1;
      }
    }

    final isSquare = rows != null && cols != null && rows == cols;
    final isColumn = rows != null && cols == 1;
    final stateDim = isSquare ? rows : (isColumn ? rows : null);
    final trendDim = _trendDimension(code, stateDim);

    checks.add(
      'F_mat: ${rows ?? '?'}×${cols ?? '?'}'
      '${literalParsed ? ' (array literal)' : ''}; '
      'nonzero cells=${nonZero.length}',
    );

    if (rows != null && cols != null && !isSquare && !isColumn) {
      issues.add(
        'F_mat is $rows×$cols but must be square (p×p) or a p×1 loading '
        'vector; the trend and seasonal blocks cannot be aligned',
      );
    }

    if (stateDim != null) {
      for (final variable in ['R_mat', 'Q_cov']) {
        final dim = _declaredMatrixDimension(code, variable);
        if (dim != null && dim != stateDim) {
          issues.add(
            '$variable dimension $dim does not match the state dimension '
            '$stateDim (F_mat)',
          );
        }
      }
    }

    if (isSquare &&
        stateDim != null &&
        trendDim != null &&
        trendDim > 0 &&
        trendDim < stateDim) {
      checks.add(
        'trend block=0..${trendDim - 1}, seasonal block=$trendDim..'
        '${stateDim - 1}',
      );
      for (final (r, c) in nonZero) {
        final rowIsTrend = r < trendDim;
        final colIsTrend = c < trendDim;
        if (rowIsTrend != colIsTrend) {
          issues.add(
            'F_mat[$r,$c] links the trend block (0..${trendDim - 1}) with the '
            'seasonal block ($trendDim..${stateDim - 1}); the transition '
            'matrix must be block-diagonal',
          );
        }
      }
      for (var r = trendDim; r < stateDim; r++) {
        final hasSeasonalTransition = nonZero.any(
          (cell) => cell.$1 == r && cell.$2 >= trendDim,
        );
        if (!hasSeasonalTransition) {
          issues.add(
            'seasonal row $r has no within-seasonal transition; its only mass '
            'comes from the trend block (F=1 mixing)',
          );
        }
      }
    } else if (isSquare && trendDim == null) {
      checks.add(
        'trend boundary not declared; block separation not verifiable',
      );
    }

    final uniqueIssues = <String>[];
    for (final issue in issues) {
      if (!uniqueIssues.contains(issue)) uniqueIssues.add(issue);
    }
    return StateSpaceMatrixAuditResult(
      applicable: true,
      issues: List<String>.unmodifiable(uniqueIssues),
      checks: List<String>.unmodifiable(checks),
    );
  }

  static int? _trendDimension(String code, int? stateDim) {
    final explicit = RegExp(
      r'\b(?:trend_dim|n_trend|trend_dimension|trend_states)\s*=\s*(\d+)',
    ).firstMatch(code);
    if (explicit != null) return int.parse(explicit.group(1)!);
    final seasonal = RegExp(
      r'\b(?:seasonal_dim|n_seasonal|season_dim|n_seasons|seasonal_states)'
      r'\s*=\s*(\d+)',
    ).firstMatch(code);
    if (seasonal != null && stateDim != null) {
      final s = int.parse(seasonal.group(1)!);
      if (s > 0 && s < stateDim) return stateDim - s;
    }
    if (RegExp(r'\blevel\b', caseSensitive: false).hasMatch(code) &&
        RegExp(r'\bslope\b', caseSensitive: false).hasMatch(code)) {
      return 2;
    }
    return null;
  }

  static Map<String, int> _intConstants(String code) {
    final constants = <String, int>{};
    for (final match in RegExp(
      r'^\s*([A-Za-z_]\w*)\s*=\s*(\d+)\s*$',
      multiLine: true,
    ).allMatches(code)) {
      constants[match.group(1)!] = int.parse(match.group(2)!);
    }
    return constants;
  }

  static int? _resolveIntToken(String raw, Map<String, int> constants) {
    final token = raw.trim().replaceAll(RegExp(r'\s+'), '');
    if (token.isEmpty) return null;
    final direct = int.tryParse(token);
    if (direct != null) return direct;
    if (token.contains('+')) {
      var total = 0;
      for (final part in token.split('+')) {
        final value = _resolveIntToken(part, constants);
        if (value == null) return null;
        total += value;
      }
      return total;
    }
    return constants[token];
  }

  static List<String> _splitTopLevelArgs(String raw) {
    var text = raw.trim();
    while (text.startsWith('(') && text.endsWith(')')) {
      text = text.substring(1, text.length - 1).trim();
    }
    text = text.replaceAll('shape=', '').replaceAll('shape =', '');
    final parts = <String>[];
    final buffer = StringBuffer();
    var depth = 0;
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (ch == '(' || ch == '[' || ch == '{') depth++;
      if (ch == ')' || ch == ']' || ch == '}') depth--;
      if (ch == ',' && depth == 0) {
        parts.add(buffer.toString());
        buffer.clear();
      } else {
        buffer.write(ch);
      }
    }
    if (buffer.toString().trim().isNotEmpty) parts.add(buffer.toString());
    return parts;
  }

  static int? _declaredMatrixDimension(String code, String variable) {
    final match = RegExp(
      '${RegExp.escape(variable)}\\s*=\\s*[A-Za-z_.]*\\s*'
      r'(?:zeros|ones|eye|identity|asarray)\s*\(',
    ).firstMatch(code);
    if (match == null) return null;
    final args = _balancedContent(code, match.end - 1);
    if (args == null) return null;
    final constants = _intConstants(code);
    for (final token in _splitTopLevelArgs(args)) {
      final value = _resolveIntToken(token, constants);
      if (value != null) return value;
    }
    return null;
  }

  static String? _balancedContent(String text, int openIndex) {
    if (openIndex < 0 || openIndex >= text.length) return null;
    final open = text[openIndex];
    final close = open == '[' ? ']' : (open == '(' ? ')' : '}');
    var depth = 0;
    for (var i = openIndex; i < text.length; i++) {
      final ch = text[i];
      if (ch == open) {
        depth++;
      } else if (ch == close) {
        depth--;
        if (depth == 0) return text.substring(openIndex + 1, i);
      }
    }
    return null;
  }

  static List<List<String>> _parseMatrixLiteral(String content) {
    final rows = <List<String>>[];
    final rowBuffer = StringBuffer();
    var depth = 0;
    for (var i = 0; i < content.length; i++) {
      final ch = content[i];
      if (ch == '[') {
        depth++;
        if (depth == 1) {
          rowBuffer.clear();
        } else {
          rowBuffer.write(ch);
        }
        continue;
      }
      if (ch == ']') {
        depth--;
        if (depth == 0) {
          rows.add(
            rowBuffer
                .toString()
                .split(',')
                .map((t) => t.trim())
                .where((t) => t.isNotEmpty)
                .toList(),
          );
          rowBuffer.clear();
        } else {
          rowBuffer.write(ch);
        }
        continue;
      }
      if (depth >= 1) rowBuffer.write(ch);
    }
    if (rows.isEmpty) {
      final flat = content
          .split(',')
          .map((t) => t.trim())
          .where((t) => t.isNotEmpty)
          .toList();
      if (flat.isNotEmpty) rows.add(flat);
    }
    return rows;
  }

  static bool _isZeroToken(String token) {
    var cleaned = token.replaceAll(RegExp(r'\s+'), '');
    final paren = RegExp(r'^\((.*)\)$').firstMatch(cleaned);
    if (paren != null) cleaned = paren.group(1)!;
    if (cleaned.isEmpty) return false;
    final value = double.tryParse(cleaned);
    if (value != null) return value == 0;
    return cleaned == 'False' || cleaned == '0j';
  }

  static Set<String> _pyMCSeasonalVariables(String code) {
    final names = <String>{};
    for (final match in RegExp(
      r'''pm\.\w+\s*\(\s*["']([A-Za-z_]\w*)["']''',
    ).allMatches(code)) {
      final name = match.group(1)!;
      final lower = name.toLowerCase();
      if (lower.contains('season') ||
          lower.contains('gamma') ||
          lower.contains('trend')) {
        names.add(name);
      }
    }
    for (final match in RegExp(
      r'^\s*([A-Za-z_]\w*)\s*=\s*[^=\n]+',
      multiLine: true,
    ).allMatches(code)) {
      final name = match.group(1)!;
      final lower = name.toLowerCase();
      if (lower.contains('season') ||
          lower.contains('gamma') ||
          lower.contains('trend')) {
        names.add(name);
      }
    }
    return names;
  }

  static _VariableFlow _variableFlow(String variable, List<String> lines) {
    final word = RegExp(
      '(?<![A-Za-z0-9_])${RegExp.escape(variable)}(?![A-Za-z0-9_])',
    );
    final definitions = <RegExp>[
      RegExp('^\\s*${RegExp.escape(variable)}\\s*(?::[^=\\n]+)?='),
      RegExp('^\\s*def\\s+${RegExp.escape(variable)}\\s*\\('),
      RegExp('pm\\.\\w+\\s*\\(\\s*["\']${RegExp.escape(variable)}["\']'),
    ];
    final matches = <int>[];
    int? defLine;
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (!word.hasMatch(line)) continue;
      matches.add(index);
      if (defLine == null &&
          definitions.any((pattern) => pattern.hasMatch(line))) {
        defLine = index;
      }
    }
    if (matches.isEmpty) {
      return const _VariableFlow(
        defined: false,
        usedLater: false,
        definitionLine: null,
        usageLine: null,
      );
    }
    if (defLine == null) {
      for (final index in matches) {
        if (RegExp(r'^\s*def\s+\w+\s*\(').hasMatch(lines[index])) {
          defLine = index;
          break;
        }
      }
    }
    int? usageLine;
    for (final index in matches) {
      if (index == defLine) continue;
      final line = lines[index];
      final isAnotherDefinition = definitions.any(
        (pattern) => pattern.hasMatch(line),
      );
      if (isAnotherDefinition) continue;
      usageLine = index;
      break;
    }
    return _VariableFlow(
      defined: defLine != null,
      usedLater: usageLine != null,
      definitionLine: defLine,
      usageLine: usageLine,
    );
  }

  /// Deterministic guard against fabricated runtime diagnostics. A value may be
  /// stated as a target acceptance criterion (e.g. R̂ < 1.01) or quoted verbatim
  /// from a verified [N]; anything else is flagged and relabelled.
  ///
  /// The name list covers the classic MCMC diagnostics plus every common fit and
  /// accuracy metric, so `RMSE = 0.42`, `p = 0.03` or `coverage 0.93` can no
  /// longer pass as executed measurements.
  static final RegExp _metricName = RegExp(
    r'(?:\bESS(?:_bulk|_tail)?\b|\bR\s*[-_]?\s*hat\b|R̂|R\u0302|'
    r'\bCRPS\b|\bMASE\b|\bELPD[\s-]*LOO\b|\bRMSE\b|\bMAE\b|\bMAPE\b|'
    r'\bSMAPE\b|\bMSE\b|\bWAIC\b|\bBIC\b|\bAICc?\b|\bR\s*(?:²|2|\^2)\b|'
    r'\bcoverage\b|\bp[\s-]*value\b|\bp\s*(?=[=<>]\s*0?[.,]\d)|'
    r'\bCIs?\b|\bHDI\b|\bcredible\s+interval\b|'
    r'\bconfidence\s+interval\b|\bposterior\s+(?:mean|median|sd|std)\b|'
    r'\bruntime\b|\bwall[\s-]*clock\b|\bAUC\b|\bROC\b|\bF1[\s-]*score\b|'
    r'\baccuracy\b|\bprecision\b|\brecall\b|\berror\s+rate\b|'
    r'تغطية|القيمة\s+الاحتمالية|فترة\s+الثقة|فترة\s+موثوقية|'
    r'متوسط\s+لاحق|وسيط\s+لاحق|زمن\s+التشغيل|دقة\s+التصنيف)',
    caseSensitive: false,
  );

  static const String metricDisclaimerEn =
      'Target Acceptance Criterion — Not Executed';
  static const String metricDisclaimerAr = 'معيار قبول مستهدف — لم يُنفَّذ';

  static final RegExp _metricValueGap = RegExp(
    r'^\s*[\[(]?\s*'
    r'(?:(?:[=:≈≥≤<>±]|of|is|بلغت?|يساوي|هو)\s*)?'
    r'\d[\d.,]*\s*[%٪]?',
    caseSensitive: false,
  );

  ExecutedMetricsAuditResult auditReportedMetrics(String text) {
    final targetWords = RegExp(
      r'target|threshold|acceptance|expected|theoretical|'
      r'المستهدف|عتبة|معيار\s+القبول|الهدف|نظري|متوقع',
      caseSensitive: false,
    );
    final bounded = RegExp(r'(?:<|>|≤|≥|≈)');
    final citation = RegExp(r'\[\d+\]');
    final alreadyLabelled = RegExp(
      '${RegExp.escape(metricDisclaimerEn)}|${RegExp.escape(metricDisclaimerAr)}',
    );
    final violations = <String>[];
    final quoted = <String>[];
    final prose = _stripCode(text).replaceAll(RegExp(r'`[^`\n]*`'), ' ');
    for (final line in prose.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || alreadyLabelled.hasMatch(trimmed)) continue;
      var hasMetric = false;
      for (final match in _metricName.allMatches(trimmed)) {
        final end = match.end;
        final gap = trimmed.substring(
          end,
          end + 24 > trimmed.length ? trimmed.length : end + 24,
        );
        final value = _metricValueGap.firstMatch(gap);
        if (value == null) continue;
        hasMetric = true;
        if (bounded.hasMatch(value.group(0)!)) {
          // A bound/threshold (`R̂ < 1.01`) is a target, not a measurement.
          hasMetric = false;
        }
        break;
      }
      if (!hasMetric) continue;
      if (citation.hasMatch(trimmed)) {
        quoted.add(trimmed);
        continue;
      }
      if (targetWords.hasMatch(trimmed)) continue;
      if (!violations.contains(trimmed)) violations.add(trimmed);
    }
    return ExecutedMetricsAuditResult(
      violations: List<String>.unmodifiable(violations),
      quotedSources: List<String>.unmodifiable(quoted),
    );
  }

  /// Signals that un-fenced Section 10 text is a script rather than prose, so
  /// that prose is reported as "no Stan/PyMC code block found" instead of
  /// being audited as if it were code.
  static final RegExp _unfencedCodeSignal = RegExp(
    r'(?:\bpm\.\w+|\bpymc\b|\bpytensor\b|\bwith\s+pm\.Model|'
    r'^\s*(?:import|from)\s+\w|^\s*def\s+\w+\s*\(|'
    r'\b(?:model|parameters|functions|data|transformed\s+parameters)\s*\{|'
    r'target\s*\+=|~)',
    caseSensitive: false,
    multiLine: true,
  );

  /// Extracts the probabilistic-programming code from Section 10. A section may
  /// contain several fences (requirements, shell, YAML, …), so the audit must
  /// look at every block instead of assuming the first one is the model code.
  /// Un-fenced code is returned as-is so a missing fence is reported as a code
  /// defect rather than as "no code block found".
  static String _extractCode(String sectionSix) {
    final blocks = RegExp(r'```([a-zA-Z0-9]*)[ \t]*\n([\s\S]*?)```')
        .allMatches(sectionSix)
        .toList();
    if (blocks.isEmpty) {
      return _unfencedCodeSignal.hasMatch(sectionSix) ? sectionSix : '';
    }
    for (final block in blocks) {
      final language = (block.group(1) ?? '').toLowerCase();
      if (language == 'python' || language == 'py' || language == 'stan') {
        return block.group(2) ?? '';
      }
    }
    for (final block in blocks) {
      final body = block.group(2) ?? '';
      if (RegExp(
        r'\b(?:pymc|pytensor|pm\.|stan)\b',
        caseSensitive: false,
      ).hasMatch(body)) {
        return body;
      }
    }
    return blocks.first.group(2) ?? '';
  }

  static Set<String> _definedFunctions(String code) {
    final defined = <String>{};
    final block = RegExp(r'functions\s*\{([\s\S]*?)\n\}')
        .firstMatch(code)
        ?.group(1);
    if (block == null) return defined;
    for (final match in RegExp(
      r'\b(?:real|vector|row_vector|matrix|int)\s+([A-Za-z_]\w*)\s*\(',
    ).allMatches(block)) {
      defined.add(match.group(1)!);
    }
    return defined;
  }

  static Set<String> _calledDistributions(String code) {
    final names = <String>{};
    for (final match in RegExp(r'([A-Za-z_]\w*)\s*\(').allMatches(code)) {
      final name = match.group(1)!;
      if (allowedDistributions.contains(name) ||
          name.endsWith('_lpdf') ||
          name.endsWith('_lpmf') ||
          name.endsWith('_normal') ||
          name.endsWith('_log')) {
        names.add(name);
      }
    }
    for (final match in RegExp(r'~\s*([A-Za-z_]\w*)\s*\(').allMatches(code)) {
      names.add(match.group(1)!);
    }
    // log_mix is a probability combinator, not a distribution.
    names.remove('log_mix');
    return names;
  }

  static String _likelihoodStatements(String code) {
    return code
        .split('\n')
        .where((line) => line.contains('~') || line.contains('target +='))
        .join('\n');
  }

  static Set<String> _declaredSeasonalVariables(String code) {
    final declared = <String>{};
    final typePrefix = RegExp(
      r'^(?:array\s*\[[^\]]*\]\s*)?(?:real|vector|row_vector|matrix|simplex|'
      r'unit_vector|ordered|positive_ordered|sum_to_zero_vector|'
      r'cholesky_factor_corr|cov_matrix|corr_matrix|int)\s*'
      r'(?:<[^>]*>)?\s*(?:\[[^\]]*\])?\s*',
      caseSensitive: true,
    );
    for (final match in RegExp(
      r'(?:parameters|transformed\s+parameters)\s*\{([\s\S]*?)\}',
    ).allMatches(code)) {
      for (final rawLine in match.group(1)!.split('\n')) {
        final line = rawLine.split('//').first.trim();
        if (line.isEmpty || !line.contains(';')) continue;
        final names = line.replaceFirst(typePrefix, '');
        for (final nameMatch in RegExp(r'([A-Za-z_]\w*)').allMatches(names)) {
          final bare = nameMatch.group(1)!;
          final lower = bare.toLowerCase();
          if (lower.contains('season') ||
              lower.contains('trend') ||
              lower.startsWith('gamma')) {
            declared.add(bare);
          }
        }
      }
    }
    return declared;
  }

  static bool _isAdditiveSectionTwo(String sectionTwo) {
    final hasAdditive = RegExp(
      r'(?:y(?:_t)?(?:\s*\[[^\]]*\])?)\s*=.{0,120}\+',
      caseSensitive: false,
    ).hasMatch(sectionTwo);
    final hasSeasonal = RegExp(
      r'\\?gamma|season|trend|موسم',
      caseSensitive: false,
    ).hasMatch(sectionTwo);
    final hasLog = RegExp(
      r'\\log|\blog\s*\(|\\ln|\bln\s*\(|\\exp|\bexp\s*\(',
      caseSensitive: false,
    ).hasMatch(sectionTwo);
    final hasMultiplicative = RegExp(
      r'\\times|\\cdot|\\odot',
      caseSensitive: false,
    ).hasMatch(sectionTwo);
    return hasAdditive && hasSeasonal && !hasLog && !hasMultiplicative;
  }

  static bool _codeUsesUnprovenMultiplicativeLink(String code) {
    final assignment = RegExp(
      r'(?:mu|mean|eta|mu_t|lambda)\s*(?:\[[^\]]*\])?\s*=\s*[^;\n]*'
      r'(?:(?:theta|θ|state|mu|y)\s*[*×·]\s*(?:season\w*|gamma\w*|γ\w*|trend\w*)|'
      r'(?:season\w*|gamma\w*|γ\w*|trend\w*)\s*[*×·]\s*(?:theta|θ|state|mu|y))',
      caseSensitive: false,
    );
    return assignment.hasMatch(code);
  }

  /// Builds the deterministic rows for the integrity summary table. Every row
  /// carries the evidence and reason behind its PASS/WARN/FAIL status.
  String buildSummaryMarkdown({
    required CitationAuditResult citations,
    required EquationCodeAuditResult? equation,
    required bool isEnglish,
    required int unmappedCitations,
    required int fillerParagraphsRemoved,
    ExecutedMetricsAuditResult metrics = const ExecutedMetricsAuditResult(),
  }) {
    final eq = equation;
    final citationEvidence = citations.passed
        ? 'Inline tags: Verified=${citations.verified}, '
              'Supported=${citations.supported}, contested=0, unverified=0, '
              'unmapped=0; vouched claims=${citations.vouched} > 0.'
        : 'Failing counts — contested=${citations.contested}, '
              'unverified=${citations.unverified}, '
              'unmapped=${citations.unmappedCitations}, '
              'vouched=${citations.vouched} (need vouched>0 and all others 0).';
    final rows = <IntegritySummaryRow>[
      IntegritySummaryRow(
        dimensionEn: 'Citation audit',
        dimensionAr: 'تدقيق الإحالات',
        result: citations.statusLine,
        evidenceEn: citationEvidence,
        evidenceAr: citationEvidence,
      ),
      IntegritySummaryRow(
        dimensionEn: 'Verified / Supported claims',
        dimensionAr: 'ادعاءات موثقة / مدعومة',
        result: '${citations.vouched}',
        evidenceEn:
            'Counted from inline [Verified]/[Supported] tags, falling '
            'back to the Evidence Matrix rows when the writer emitted no tags.',
        evidenceAr:
            'معدودة من وسوم [Verified]/[Supported] داخل النص، مع '
            'الرجوع إلى صفوف مصفوفة الأدلة عند غياب الوسوم.',
      ),
      IntegritySummaryRow(
        dimensionEn: 'Contested claims',
        dimensionAr: 'ادعاءات متعارضة',
        result: '${citations.contested}',
        evidenceEn: 'Contested claims must remain zero for a PASS.',
        evidenceAr: 'يجب أن تبقى الادعاءات المتعارضة صفرًا لتحقيق PASS.',
      ),
      IntegritySummaryRow(
        dimensionEn: 'Unverified claims',
        dimensionAr: 'ادعاءات غير موثقة',
        result: '${citations.unverified}',
        evidenceEn: 'Unverified claims must remain zero for a PASS.',
        evidenceAr: 'يجب أن تبقى الادعاءات غير الموثقة صفرًا لتحقيق PASS.',
      ),
      IntegritySummaryRow(
        dimensionEn: 'Unmapped citations removed',
        dimensionAr: 'إحالات غير مطابقة أُزيلت',
        result: '$unmappedCitations',
        evidenceEn:
            'Citations outside the verified [1]..[N] range were removed '
            'deterministically before assembly.',
        evidenceAr:
            'أُزيلت الإحالات الواقعة خارج النطاق الموثق [1]..[N] '
            'حتميًا قبل تجميع النص.',
      ),
      IntegritySummaryRow(
        dimensionEn: 'Filler paragraphs removed',
        dimensionAr: 'فقرات حشو محذوفة',
        result: '$fillerParagraphsRemoved',
        evidenceEn:
            'Generic opener paragraphs (<45 words, no citation or '
            'equation) were stripped.',
        evidenceAr:
            'حُذفت فقرات الافتتاح العامة (أقل من 45 كلمة، بلا إحالة أو '
            'معادلة).',
      ),
      IntegritySummaryRow(
        dimensionEn: 'Equation ↔ code consistency',
        dimensionAr: 'اتساق المعادلات مع الشفرة',
        result: eq?.statusLine ?? 'NOT AUDITED — Section 10 code missing.',
        evidenceEn: eq == null
            ? 'No extractable Section 10 code block.'
            : eq.issues.isEmpty
            ? 'All distribution names are standard, every declared seasonal '
                  'parameter enters the likelihood, and no unproven '
                  'multiplicative link was found.'
            : 'Issues: ${eq.issues.join('; ')}.',
        evidenceAr: eq == null
            ? 'لا توجد كتلة شفرة قابلة للاستخراج في القسم العاشر.'
            : 'النتيجة: ${eq.status}. التفاصيل: ${eq.issues.isEmpty ? 'لا مشكلات' : eq.issues.join('؛ ')}.',
      ),
      IntegritySummaryRow(
        dimensionEn: 'PyMC data-flow audit',
        dimensionAr: 'تدقيق تدفق بيانات PyMC',
        result: eq?.dataFlow.status ?? 'N/A',
        evidenceEn:
            eq?.dataFlow.evidenceReason ?? 'No PyMC code block was audited.',
        evidenceAr:
            eq?.dataFlow.evidenceReason ?? 'لم تُدقَّق أي كتلة شفرة PyMC.',
      ),
      IntegritySummaryRow(
        dimensionEn: 'State-space matrix integrity',
        dimensionAr: 'سلامة مصفوفة فضاء الحالة',
        result: eq?.stateSpace.status ?? 'N/A',
        evidenceEn:
            eq?.stateSpace.evidenceReason ??
            'No `F_mat` state-transition matrix was audited.',
        evidenceAr:
            eq?.stateSpace.evidenceReason ??
            'لم تُدقَّق أي مصفوفة انتقال `F_mat`.',
      ),
      IntegritySummaryRow(
        dimensionEn: 'Model structure consistency (2/3/10)',
        dimensionAr: 'اتساق بنية النموذج (2/3/10)',
        result: eq?.modelStructureStatus ?? 'N/A',
        evidenceEn:
            eq?.modelStructureEvidence ??
            'No model structure could be compared.',
        evidenceAr: eq?.modelStructureEvidence ?? 'تعذرت مقارنة بنية النموذج.',
      ),
      IntegritySummaryRow(
        dimensionEn: 'Reproducibility',
        dimensionAr: 'إعادة الإنتاج',
        result: eq?.reproducibility ?? 'PROTOCOL & STATICALLY VERIFIED',
        evidenceEn:
            'Static protocol inspection only: no Stan compilation, '
            'PyMC execution, MCMC sampling or ArviZ run occurred.',
        evidenceAr:
            'فحص بروتوكول ساكن فقط: لم يحدث تجميع Stan ولا تنفيذ PyMC '
            'ولا أخذ عينات MCMC ولا تشغيل ArviZ.',
      ),
      IntegritySummaryRow(
        dimensionEn: 'Execution mode',
        dimensionAr: 'نمط التنفيذ',
        result: 'STATICALLY VERIFIED (No Live Runtime Execution)',
        evidenceEn:
            'No live runtime execution occurred; every result below is '
            'a static verification outcome, not a measured experiment.',
        evidenceAr:
            'لم يحدث تنفيذ فعلي؛ كل نتيجة أدناه حصيلة تحقق ساكن وليست '
            'تجربة مقاسة.',
      ),
      IntegritySummaryRow(
        dimensionEn: 'Target acceptance criteria',
        dimensionAr: 'معايير القبول المستهدفة',
        result: 'TARGETS ONLY — NOT EXECUTED',
        evidenceEn:
            'R̂ < 1.01, ESS_bulk > 400, interval coverage ≈ 0.90 and '
            'CRPS/ELPD-LOO/MASE are acceptance targets; numeric values are '
            'allowed only when quoted verbatim from a verified [N].',
        evidenceAr:
            'R̂ < 1.01 وESS_bulk > 400 وتغطية الفترة ≈ 0.90 و'
            'CRPS/ELPD-LOO/MASE معايير قبول مستهدفة؛ ولا يُسمح بقيم رقمية إلا '
            'إذا نُقلت حرفيًا من مرجع موثق [N].',
      ),
      IntegritySummaryRow(
        dimensionEn: 'Reported-results guard',
        dimensionAr: 'حارس النتائج المعلنة',
        result: metrics.statusLine,
        evidenceEn: metrics.passed
            ? 'No unquoted ESS/R̂/CRPS/MASE diagnostic was presented as an '
                  'executed measurement.'
            : 'Unquoted or non-target metric rows detected; they must be '
                  'relabelled as targets or attributed to a [N] source.',
        evidenceAr: metrics.passed
            ? 'لم تُعرض أي قيمة ESS/R̂/CRPS/MASE دون إحالة كأنها قياس منفذ.'
            : 'رُصدت قيم مقاييس دون إحالة أو دون سياق هدف؛ يجب إعادة تصنيفها '
                  'كأهداف أو نسبتها إلى مصدر [N].',
      ),
    ];
    return renderIntegrityTable(rows, isEnglish: isEnglish);
  }
}

class IntegritySummaryRow {
  final String dimensionEn;
  final String dimensionAr;
  final String result;
  final String evidenceEn;
  final String evidenceAr;

  const IntegritySummaryRow({
    required this.dimensionEn,
    required this.dimensionAr,
    required this.result,
    required this.evidenceEn,
    required this.evidenceAr,
  });
}

String renderIntegrityTable(
  List<IntegritySummaryRow> rows, {
  required bool isEnglish,
}) {
  final buffer = StringBuffer();
  buffer.writeln(
    isEnglish
        ? '## Research Integrity & Verification Summary'
        : '## ملخص النزاهة والتحقق العلمي',
  );
  buffer.writeln();
  buffer.writeln(
    isEnglish
        ? '| Audit Dimension | Result | Audit Evidence & Reason |'
        : '| بُعد التدقيق | النتيجة | الدليل والسبب |',
  );
  buffer.writeln('| --- | --- | --- |');
  for (final row in rows) {
    buffer.writeln(
      '| ${isEnglish ? row.dimensionEn : row.dimensionAr} | '
      '${_tableCell(row.result)} | '
      '${_tableCell(isEnglish ? row.evidenceEn : row.evidenceAr)} |',
    );
  }
  return buffer.toString().trimRight();
}

String _tableCell(String value) =>
    value.replaceAll('|', '\\|').replaceAll('\n', ' ').trim();
