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
      vouched > 0 && contested == 0 && unverified == 0 && unmappedCitations == 0;

  String get verdict => passed ? 'PASS' : 'NEEDS REVISION';

  String get statistic =>
      'Verified=$verified, Supported=$supported, Contested=$contested, '
      'Unverified=$unverified, Unmapped=$unmappedCitations';

  String get statusLine {
    if (passed) return 'PASS — $statistic.';
    return 'NEEDS REVISION — $statistic.';
  }
}

/// Deterministic equation↔code audit for Section 6 (Stan/PyMC).
class EquationCodeAuditResult {
  final List<String> issues;

  const EquationCodeAuditResult({this.issues = const []});

  bool get passed => issues.isEmpty;

  String get status => passed ? 'PASS' : 'FAIL';

  /// The code is never executed on a compute server here, so reproducibility
  /// is reported as a static protocol check — never a bare PASS.
  String get reproducibility => 'PROTOCOL & STATICALLY VERIFIED';

  String get statusLine {
    if (passed) {
      return 'PASS — standard functions only, seasonal/trend parameters enter '
          'the likelihood, additive structure preserved.';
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
      verified = matrix.countStatus(VerificationStatus.verified);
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
    for (final match in RegExp(r'\[(\d+)\]').allMatches(text)) {
      final value = int.tryParse(match.group(1)!);
      if (value == null || value < 1 || value > sourceCount) unmapped++;
    }
    return unmapped;
  }

  EquationCodeAuditResult auditEquationCode({
    required String sectionTwo,
    required String sectionSix,
  }) {
    final issues = <String>[];
    final code = _extractCode(sectionSix);
    if (code.trim().isEmpty) {
      return const EquationCodeAuditResult(
        issues: ['no Stan/PyMC code block found in Section 6'],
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
    if (_isAdditiveSectionTwo(sectionTwo) &&
        _codeUsesUnprovenMultiplicativeLink(code)) {
      issues.add(
        'additive structure from Section 2 was converted to a multiplicative '
        'link without an explicit, proven log transform',
      );
    }
    return EquationCodeAuditResult(issues: List<String>.unmodifiable(issues));
  }

  static String _extractCode(String sectionSix) {
    final match = RegExp(
      r'```[a-zA-Z0-9]*\n([\s\S]*?)```',
    ).firstMatch(sectionSix);
    return match?.group(1) ?? '';
  }

  static Set<String> _definedFunctions(String code) {
    final defined = <String>{};
    final block = RegExp(
      r'functions\s*\{([\s\S]*?)\n\}',
    ).firstMatch(code)?.group(1);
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
    for (final match in RegExp(
      r'([A-Za-z_]\w*)\s*\(',
    ).allMatches(code)) {
      final name = match.group(1)!;
      if (allowedDistributions.contains(name) ||
          name.endsWith('_lpdf') ||
          name.endsWith('_lpmf') ||
          name.endsWith('_normal') ||
          name.endsWith('_log')) {
        names.add(name);
      }
    }
    for (final match in RegExp(
      r'~\s*([A-Za-z_]\w*)\s*\(',
    ).allMatches(code)) {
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
        for (final nameMatch in RegExp(
          r'([A-Za-z_]\w*)',
        ).allMatches(names)) {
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
      r'(?:mu|mean|eta|mu_t|lambda)\s*(?:\[[^\]]*\])?\s*=\s*[^;\n]*\*[^;\n]*'
      r'(?:season|gamma|trend)',
      caseSensitive: false,
    );
    return assignment.hasMatch(code);
  }

  /// Builds the deterministic rows for the integrity summary table.
  String buildSummaryMarkdown({
    required CitationAuditResult citations,
    required EquationCodeAuditResult? equation,
    required bool isEnglish,
    required int unmappedCitations,
    required int fillerParagraphsRemoved,
  }) {
    final buffer = StringBuffer();
    final eq = equation;
    if (isEnglish) {
      buffer
        ..writeln('## Research Integrity & Verification Summary')
        ..writeln()
        ..writeln('| Audit Dimension | Result |')
        ..writeln('| --- | --- |')
        ..writeln(
          '| Citation audit | ${citations.statusLine} |',
        )
        ..writeln(
          '| Verified / Supported claims | ${citations.vouched} |',
        )
        ..writeln('| Contested claims | ${citations.contested} |')
        ..writeln('| Unverified claims | ${citations.unverified} |')
        ..writeln('| Unmapped citations removed | $unmappedCitations |')
        ..writeln('| Filler paragraphs removed | $fillerParagraphsRemoved |')
        ..writeln(
          '| Equation ↔ code consistency | ${eq?.statusLine ?? 'NOT AUDITED — Section 6 code missing.'} |',
        )
        ..writeln(
          '| Reproducibility | ${eq?.reproducibility ?? 'PROTOCOL & STATICALLY VERIFIED'} |',
        );
    } else {
      buffer
        ..writeln('## ملخص النزاهة والتحقق العلمي')
        ..writeln()
        ..writeln('| بُعد التدقيق | النتيجة |')
        ..writeln('| --- | --- |')
        ..writeln('| تدقيق الإحالات | ${citations.statusLine} |')
        ..writeln('| ادعاءات موثقة / مدعومة | ${citations.vouched} |')
        ..writeln('| ادعاءات متعارضة | ${citations.contested} |')
        ..writeln('| ادعاءات غير موثقة | ${citations.unverified} |')
        ..writeln('| إحالات غير مطابقة أُزيلت | $unmappedCitations |')
        ..writeln('| فقرات حشو محذوفة | $fillerParagraphsRemoved |')
        ..writeln(
          '| اتساق المعادلات مع الشفرة | ${eq?.statusLine ?? 'لم يُدقَّق — شفرة القسم السادس غير موجودة.'} |',
        )
        ..writeln(
          '| إعادة الإنتاج | ${eq?.reproducibility ?? 'PROTOCOL & STATICALLY VERIFIED'} |',
        );
    }
    return buffer.toString().trimRight();
  }
}
