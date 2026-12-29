import '../models/research_evidence_drawer.dart';
import 'research_evidence_engine.dart';

/// Verification tags used by the Evidence & Verification Matrix. The English
/// brackets are canonical and are kept verbatim in both languages so the
/// integrity audit can reliably count each status.
class VerificationStatus {
  static const verified = 'Verified';
  static const supported = 'Supported';
  static const partial = 'Partial';
  static const contested = 'Contested';
  static const unverified = 'Unverified';
  static const proposed = 'Proposed';
}

class EvidenceMatrixRow {
  final String claim;
  final List<int> sourceNumbers;
  final String status;
  final String basis;

  const EvidenceMatrixRow({
    required this.claim,
    required this.sourceNumbers,
    required this.status,
    required this.basis,
  });

  String get tag => '[$status]';
}

/// Structured synthesis of evidence before drafting: maps every core claim to
/// numbered sources, tags its verification status, records contradictions and
/// validates whether the declared research gap is genuinely unresolved.
class EvidenceMatrix {
  final List<EvidenceMatrixRow> rows;
  final List<String> contradictions;
  final List<String> unresolvedClaims;
  final String gapValidation;
  final String noveltyBoundaries;

  const EvidenceMatrix({
    required this.rows,
    required this.contradictions,
    required this.unresolvedClaims,
    required this.gapValidation,
    required this.noveltyBoundaries,
  });

  int countStatus(String status) =>
      rows.where((row) => row.status == status).length;

  int get verifiedCount =>
      countStatus(VerificationStatus.verified) +
      countStatus(VerificationStatus.supported);
  int get contestedCount => countStatus(VerificationStatus.contested);
  int get unverifiedCount => countStatus(VerificationStatus.unverified);

  String toMarkdown({required bool isEnglish}) {
    final buffer = StringBuffer();
    buffer.writeln(
      isEnglish
          ? '### Evidence & Verification Matrix'
          : '### مصفوفة الأدلة والتحقق',
    );
    buffer.writeln();
    buffer.writeln(
      isEnglish
          ? '| ID | Core Claim | Sources | Status | Evidence Basis |'
          : '| المعرف | الادعاء المحوري | المصادر | الحالة | أساس الدليل |',
    );
    buffer.writeln('| --- | --- | --- | --- | --- |');
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final sources = row.sourceNumbers.isEmpty
          ? (isEnglish ? '—' : '—')
          : row.sourceNumbers.map((n) => '[$n]').join(', ');
      buffer.writeln(
        '| C${i + 1} | ${_cell(row.claim)} | $sources | ${row.tag} '
        '| ${_cell(row.basis)} |',
      );
    }
    buffer.writeln();
    buffer.writeln(
      isEnglish
          ? '**Contradictory evidence:** '
              '${contradictions.isEmpty ? 'none detected among the retrieved sources.' : contradictions.join(' ')}'
          : '**الأدلة المتعارضة:** '
              '${contradictions.isEmpty ? 'لم يُرصد تعارض مباشر بين المصادر المسترجعة.' : contradictions.join(' ')}',
    );
    buffer.writeln();
    buffer.writeln(
      isEnglish
          ? '**Research gap validation:** $gapValidation'
          : '**التحقق من الفجوة البحثية:** $gapValidation',
    );
    buffer.writeln();
    buffer.writeln(
      isEnglish
          ? '**Novelty boundaries:** $noveltyBoundaries'
          : '**حدود الحداثة:** $noveltyBoundaries',
    );
    return buffer.toString().trimRight();
  }

  static String _cell(String value) =>
      value.replaceAll('|', '/').replaceAll(RegExp(r'\s+'), ' ').trim();
}

class EvidenceMatrixBuilder {
  const EvidenceMatrixBuilder();

  static const Set<String> _stopwords = {
    'this',
    'that',
    'with',
    'from',
    'about',
    'what',
    'when',
    'where',
    'which',
    'does',
    'have',
    'into',
    'their',
    'there',
    'these',
    'those',
    'using',
    'based',
    'study',
    'كيف',
    'لماذا',
    'التي',
    'الذي',
    'هذا',
    'هذه',
    'على',
    'في',
    'من',
    'عن',
    'إلى',
    'هل',
    'ما',
    'بين',
  };

  EvidenceMatrix build({
    required ResearchPlan plan,
    required List<ResearchEvidenceCard> cards,
    required bool isEnglish,
    List<String> existingGaps = const [],
    List<String> existingConflicts = const [],
  }) {
    final claims = <String>[
      for (final question in plan.questions) question.text.trim(),
    ].where((claim) => claim.isNotEmpty).toList();
    if (claims.isEmpty) {
      for (final chapter in plan.chapters) {
        final title = chapter.title.trim();
        if (title.isNotEmpty) claims.add(title);
      }
    }
    if (claims.isEmpty) claims.add(plan.title);

    final pairs = _contradictionPairs(cards, existingConflicts);
    final rows = <EvidenceMatrixRow>[];
    for (final claim in claims) {
      final matches = _matchCards(claim, cards);
      final top = matches.take(3).toList();
      final isContested =
          top.isNotEmpty &&
          pairs.any(
            (pair) =>
                pair.$1 == top.first.card.number ||
                pair.$2 == top.first.card.number,
          );
      final status = _statusFor(top, isContested);
      final basis = top.isEmpty
          ? (isEnglish
                ? 'No retrieved source supports this claim yet.'
                : 'لا يوجد مصدر مسترجع يدعم هذا الادعاء بعد.')
          : top
                .map(
                  (match) =>
                      '[${match.card.number}] '
                      '${match.card.credibility ?? match.card.type} '
                      '(${match.card.score.toStringAsFixed(2)})',
                )
                .join('; ');
      rows.add(
        EvidenceMatrixRow(
          claim: claim,
          sourceNumbers: top.map((match) => match.card.number).toList(),
          status: status,
          basis: basis,
        ),
      );
    }
    rows.add(
      EvidenceMatrixRow(
        claim: isEnglish
            ? 'Proposed model/contribution: ${plan.title}'
            : 'النموذج/الإسهام المقترح: ${plan.title}',
        sourceNumbers: const [],
        status: VerificationStatus.proposed,
        basis: isEnglish
            ? 'New contribution framed as a formal protocol; not an executed result.'
            : 'إسهام جديد يُصاغ كبروتوكول رسمي، وليس نتيجة منفذة.',
      ),
    );

    final contradictions = <String>{
      for (final pair in pairs)
        isEnglish
            ? 'Sources [${pair.$1}] and [${pair.$2}] report conflicting directions/'
                  'trade-offs; chapters must address this counter-evidence objectively.'
            : 'المصدران [${pair.$1}] و[${pair.$2}] يبلّغان عن اتجاهات أو مفاضلات '
                  'متعارضة؛ يجب أن تعالج الفصول هذه الأدلة المضادة بموضوعية.',
      ...existingConflicts,
    }.toList();

    final unresolved = <String>[
      for (var i = 0; i < rows.length - 1; i++)
        if (rows[i].status == VerificationStatus.unverified ||
            rows[i].status == VerificationStatus.partial ||
            rows[i].status == VerificationStatus.contested)
          'C${i + 1}: ${rows[i].claim}',
    ];

    final strongCount = rows
        .where(
          (row) =>
              row.status == VerificationStatus.verified ||
              row.status == VerificationStatus.supported,
        )
        .length;
    final coreCount = rows.length - 1;
    final gapValidation = coreCount == 0
        ? (isEnglish
              ? 'No core claims were framed; the gap cannot be validated.'
              : 'لم تُصَغ ادعاءات محورية؛ يتعذر التحقق من الفجوة.')
        : unresolved.isEmpty
        ? (isEnglish
              ? 'All $coreCount framed questions already have strong verified '
                    'support; narrow the declared gap and avoid claiming to solve '
                    'what the cited literature already solves.'
              : 'جميع الأسئلة المحورية ($coreCount) مدعومة بأدلة قوية؛ يجب تضييق '
                    'الفجوة المعلنة وعدم ادعاء حل ما حلّته الأدبيات المستشهد بها.')
        : (isEnglish
              ? 'The gap remains genuinely unresolved for ${unresolved.length} of '
                    '$coreCount claims (${unresolved.map((item) => item.split(':').first).join(', ')}); '
                    'strong support covers $strongCount claims.'
              : 'تظل الفجوة غير محلولة فعليًا في ${unresolved.length} من '
                    '$coreCount ادعاءات (${unresolved.map((item) => item.split(':').first).join('، ')}); '
                    'ويغطي الدعم القوي $strongCount ادعاءات.');

    final noveltyBoundaries = unresolved.isEmpty
        ? (isEnglish
              ? 'Novelty must rest on a new synthesis/protocol, not on restating '
                    'already-supported empirical claims.'
              : 'يجب أن تقوم الحداثة على توليف أو بروتوكول جديد لا على إعادة '
                    'طرح ادعاءات تجريبية مدعومة سلفًا.')
        : (isEnglish
              ? 'Defensible novelty is bounded to the unresolved claims '
                    '${unresolved.map((item) => item.split(':').first).join(', ')}; '
                    'do not extend claims beyond the retrieved [1]..[N] bibliography.'
              : 'تقتصر الحداثة الدفاعية على الادعاءات غير المحلولة '
                    '${unresolved.map((item) => item.split(':').first).join('، ')}؛ '
                    'ولا تتجاوز الادعاءات حدود المراجع المسترجعة [1]..[N].');

    final gapSummary = [
      if (existingGaps.isNotEmpty)
        isEnglish
            ? '${existingGaps.length} detected evidence gaps remain open.'
            : 'تظل ${existingGaps.length} فجوة أدلة مرصودة مفتوحة.',
      gapValidation,
    ].join(' ');

    return EvidenceMatrix(
      rows: rows,
      contradictions: contradictions,
      unresolvedClaims: unresolved,
      gapValidation: gapSummary,
      noveltyBoundaries: noveltyBoundaries,
    );
  }

  static List<({ResearchEvidenceCard card, double overlap})> _matchCards(
    String claim,
    List<ResearchEvidenceCard> cards,
  ) {
    final tokens = _significantTokens(claim);
    if (tokens.isEmpty) return const [];
    final matches = <({ResearchEvidenceCard card, double overlap})>[];
    for (final card in cards) {
      final haystack =
          '${card.title} ${card.excerpt ?? ''} ${card.abstractText ?? ''} '
                  '${card.content}'
              .toLowerCase();
      final matched = tokens.where(haystack.contains).length;
      if (matched == 0) continue;
      final overlap = matched / tokens.length;
      if (overlap < 0.3) continue;
      matches.add((card: card, overlap: overlap));
    }
    matches.sort((a, b) {
      final byOverlap = b.overlap.compareTo(a.overlap);
      if (byOverlap != 0) return byOverlap;
      return b.card.score.compareTo(a.card.score);
    });
    return matches;
  }

  static String _statusFor(
    List<({ResearchEvidenceCard card, double overlap})> matches,
    bool contested,
  ) {
    if (contested) return VerificationStatus.contested;
    if (matches.isEmpty) return VerificationStatus.unverified;
    var best = 0;
    for (final match in matches) {
      final card = match.card;
      final peer = card.type == 'academic' && (card.hasFullText || card.hasAbstract);
      var rank = 0;
      if (peer && card.hasFullText && card.score >= 0.66) {
        rank = 3;
      } else if ((peer && card.score >= 0.5) || card.type == 'official') {
        rank = 2;
      } else if (card.score >= 0.42) {
        rank = 1;
      }
      if (rank > best) best = rank;
    }
    return switch (best) {
      3 => VerificationStatus.verified,
      2 => VerificationStatus.supported,
      1 => VerificationStatus.partial,
      _ => VerificationStatus.unverified,
    };
  }

  static List<(int, int)> _contradictionPairs(
    List<ResearchEvidenceCard> cards,
    List<String> existingConflicts,
  ) {
    final pairs = <(int, int)>[];
    void addPair(int a, int b) {
      if (a == b) return;
      final normalized = a < b ? (a, b) : (b, a);
      if (!pairs.contains(normalized)) pairs.add(normalized);
    }

    final pattern = RegExp(r'\[(\d+)\][^\[]*\[(\d+)\]');
    for (final conflict in existingConflicts) {
      final match = pattern.firstMatch(conflict);
      if (match == null) continue;
      final a = int.tryParse(match.group(1)!);
      final b = int.tryParse(match.group(2)!);
      if (a != null && b != null) addPair(a, b);
    }

    const rise = ['increase', 'rise', 'growth', 'زيادة', 'ارتفاع', 'نمو', 'تحسن'];
    const fall = ['decline', 'decrease', 'drop', 'انخفاض', 'تراجع', 'نقص', 'تدهور'];
    for (var i = 0; i < cards.length && pairs.length < 6; i++) {
      for (var j = i + 1; j < cards.length && pairs.length < 6; j++) {
        final first = cards[i].content.toLowerCase();
        final second = cards[j].content.toLowerCase();
        final opposes =
            (rise.any(first.contains) && fall.any(second.contains)) ||
            (fall.any(first.contains) && rise.any(second.contains));
        if (!opposes) continue;
        final shared = _significantTokens(cards[i].title).intersection(
          _significantTokens(cards[j].title),
        );
        if (shared.isEmpty) continue;
        addPair(cards[i].number, cards[j].number);
      }
    }
    return pairs;
  }

  static Set<String> _significantTokens(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
      .split(RegExp(r'\s+'))
      .where((token) => token.length >= 4)
      .where((token) => !_stopwords.contains(token))
      .toSet();
}

class IntegrityAuditOutcome {
  final String text;
  final String summaryMarkdown;
  final List<String> notes;
  final int unmappedCitationsRemoved;
  final int fillerParagraphsRemoved;

  const IntegrityAuditOutcome({
    required this.text,
    required this.summaryMarkdown,
    required this.notes,
    required this.unmappedCitationsRemoved,
    required this.fillerParagraphsRemoved,
  });
}

/// Single unified 4-perspective peer review and research integrity audit that
/// runs after all chapters are assembled: mathematical, methodological,
/// code/reproducibility, and citation/integrity.
class ResearchIntegrityAuditor {
  const ResearchIntegrityAuditor();

  static const List<String> _fillerOpeners = [
    "in today's rapidly evolving world",
    'in today’s rapidly evolving world',
    'in the modern era',
    'it is important to note that',
    'it goes without saying that',
    'since the dawn of time',
    'في ظل التطور المتسارع',
    'في عالمنا المعاصر',
    'من الجدير بالذكر أن',
    'لا شك أن',
    'على مر العصور',
    'منذ فجر التاريخ',
  ];

  IntegrityAuditOutcome audit({
    required String text,
    required List<String> drafts,
    required int sourceCount,
    required EvidenceMatrix matrix,
    required bool isEnglish,
  }) {
    var unmapped = 0;
    final cleaned = text.replaceAllMapped(RegExp(r'\[(\d+)\]'), (match) {
      final value = int.tryParse(match.group(1)!);
      if (value == null || value < 1 || value > sourceCount) {
        unmapped++;
        return '';
      }
      return match.group(0)!;
    });

    final filler = _stripFiller(cleaned);
    final body = filler.text;
    final codeCheck = _codeTheoreticalConsistency(drafts, body);
    final reproducibility = _reproducibilityChecks(body);
    final mathRigor = _mathRigorCheck(drafts);
    final methodology = _methodologyCheck(body);

    final verified = matrix.verifiedCount;
    final contested = matrix.contestedCount;
    final unverified = matrix.unverifiedCount;
    final citationStatus = unmapped == 0
        ? (isEnglish
              ? 'PASS — every [k] maps to the verified bibliography.'
              : 'ناجح — كل [k] مطابق لقائمة المراجع الموثقة.')
        : (isEnglish
              ? 'FLAGGED — $unmapped unmapped citation(s) removed.'
              : 'مُعلَّم — أُزيلت $unmapped إحالة غير مطابقة.');

    final summary = _summaryTable(
      isEnglish: isEnglish,
      verified: verified,
      contested: contested,
      unverified: unverified,
      citationStatus: citationStatus,
      reproducibility: reproducibility,
      codeConsistency: codeCheck,
      mathRigor: mathRigor,
      methodology: methodology,
    );

    final notes = <String>[
      isEnglish
          ? '🔬 Peer-Review & Integrity Audit: $verified verified/supported, '
                '$contested contested, $unmapped unmapped citations removed, '
                '${filler.removed} filler paragraphs removed.'
          : '🔬 التحكيم العلمي وتدقيق النزاهة: $verified ادعاء موثق/مدعوم، '
                '$contested متعارض، أُزيلت $unmapped إحالة غير مطابقة، '
                'وحُذفت ${filler.removed} فقرة حشو.',
    ];
    return IntegrityAuditOutcome(
      text: body,
      summaryMarkdown: summary,
      notes: notes,
      unmappedCitationsRemoved: unmapped,
      fillerParagraphsRemoved: filler.removed,
    );
  }

  String _summaryTable({
    required bool isEnglish,
    required int verified,
    required int contested,
    required int unverified,
    required String citationStatus,
    required List<String> reproducibility,
    required String codeConsistency,
    required String mathRigor,
    required String methodology,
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
          ? '| Audit Dimension | Result |'
          : '| بُعد التدقيق | النتيجة |',
    );
    buffer.writeln('| --- | --- |');
    buffer.writeln(
      '| ${isEnglish ? 'Verified / Supported claims' : 'ادعاءات موثقة / مدعومة'} | $verified |',
    );
    buffer.writeln(
      '| ${isEnglish ? 'Contested claims' : 'ادعاءات متعارضة'} | $contested |',
    );
    buffer.writeln(
      '| ${isEnglish ? 'Unverified claims' : 'ادعاءات غير موثقة'} | $unverified |',
    );
    buffer.writeln(
      '| ${isEnglish ? 'Citation audit' : 'تدقيق الإحالات'} | $citationStatus |',
    );
    buffer.writeln(
      '| ${isEnglish ? 'Mathematical & proof rigor' : 'الصرامة الرياضية والبرهانية'} | $mathRigor |',
    );
    buffer.writeln(
      '| ${isEnglish ? 'Methodological validation' : 'التحقق المنهجي'} | $methodology |',
    );
    buffer.writeln(
      '| ${isEnglish ? 'Equation ↔ code consistency' : 'اتساق المعادلات مع الشفرة'} | $codeConsistency |',
    );
    for (final item in reproducibility) {
      buffer.writeln(
        '| ${isEnglish ? 'Reproducibility' : 'إعادة الإنتاج'} | $item |',
      );
    }
    return buffer.toString().trimRight();
  }

  ({String text, int removed}) _stripFiller(String text) {
    var removed = 0;
    final kept = <String>[];
    for (final block in text.split(RegExp(r'\n{2,}'))) {
      final trimmed = block.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.startsWith('#') ||
          trimmed.startsWith('```') ||
          trimmed.startsWith('|') ||
          trimmed.startsWith('-') ||
          trimmed.startsWith('>')) {
        kept.add(trimmed);
        continue;
      }
      final lower = trimmed.toLowerCase();
      final words = trimmed.split(RegExp(r'\s+')).length;
      final hasSubstance =
          RegExp(r'\[\d+\]').hasMatch(trimmed) ||
          trimmed.contains('=') ||
          trimmed.contains('≈') ||
          trimmed.contains('≤');
      final isFiller = !hasSubstance &&
          words < 45 &&
          _fillerOpeners.any((opener) => lower.startsWith(opener));
      if (isFiller) {
        removed++;
        continue;
      }
      kept.add(trimmed);
    }
    return (text: kept.join('\n\n'), removed: removed);
  }

  String _mathRigorCheck(List<String> drafts) {
    final joined = drafts.join('\n');
    final hasNumberedStatement = RegExp(
      r'(Proposition|Theorem|Lemma|Corollary)\s*\d',
      caseSensitive: false,
    ).hasMatch(joined);
    final hasProof = RegExp(
      r'(proof sketch|proof\.|البرهان|مسودة برهان)',
      caseSensitive: false,
    ).hasMatch(joined);
    final hasDimensionalCheck = RegExp(
      r'(dimension|dimensional|أبعاد|البعد)',
      caseSensitive: false,
    ).hasMatch(joined);
    final passed = [hasNumberedStatement, hasProof, hasDimensionalCheck]
        .where((value) => value)
        .length;
    if (passed == 3) {
      return 'PASS — numbered statements, proof sketches, and dimensional checks present.';
    }
    return 'FLAG — $passed/3 rigor signals (numbered statements / proof sketches / dimensional checks).';
  }

  String _methodologyCheck(String body) {
    final lower = body.toLowerCase();
    final signals = <String>[
      'identifiab',
      'assumption',
      'prior',
      'calibration',
      'coverage',
      'افتراض',
      'قابلية التحديد',
      'توزيع قبلي',
      'معايرة',
    ];
    final hits = signals.where(lower.contains).length;
    return hits >= 3
        ? 'PASS — assumptions, identifiability, priors, and calibration addressed.'
        : 'FLAG — only $hits methodological signals found.';
  }

  List<String> _reproducibilityChecks(String body) {
    final lower = body.toLowerCase();
    final hasCode = RegExp(r'```(?:python|r|stan|pymc)', caseSensitive: false)
        .hasMatch(body);
    final hasSeed = RegExp(
      r'(seed\s*=|random_seed|rng\s*=)',
      caseSensitive: false,
    ).hasMatch(lower);
    final hasPriors = RegExp(
      r'(prior|~ normal|~ half|~ beta|~ gamma|avec|قبلي)',
      caseSensitive: false,
    ).hasMatch(lower);
    final hasDiagnostics = RegExp(
      r'(r_?hat|r̂|ess|crps|elpd|loo|mase)',
      caseSensitive: false,
    ).hasMatch(lower);
    return [
      '${hasCode ? 'PASS' : 'FLAG'}: self-contained probabilistic code',
      '${hasSeed ? 'PASS' : 'FLAG'}: fixed random seed',
      '${hasPriors ? 'PASS' : 'FLAG'}: explicit priors',
      '${hasDiagnostics ? 'PASS' : 'FLAG'}: convergence/scoring diagnostics',
    ];
  }

  String _codeTheoreticalConsistency(List<String> drafts, String body) {
    final codeBlocks = RegExp(
      r'```[a-zA-Z0-9]*\n([\s\S]*?)```',
    ).allMatches(body).map((match) => match.group(1)!).join('\n');
    if (codeBlocks.trim().isEmpty) {
      return 'FLAG — no code block found for equation cross-check.';
    }
    final symbols = <String>{};
    for (final draft in drafts) {
      for (final match in RegExp(r'\b[a-zA-Z]\w*\b').allMatches(draft)) {
        final token = match.group(0)!;
        if (token.length <= 3) symbols.add(token);
        if (symbols.length >= 20) break;
      }
      if (symbols.length >= 20) break;
    }
    if (symbols.isEmpty) return 'PASS — no conflicting notation detected.';
    final shared = symbols.where(codeBlocks.contains).length;
    final ratio = shared / symbols.length;
    return ratio >= 0.4
        ? 'PASS — Section 2 symbols reappear in code (${(ratio * 100).round()}%).'
        : 'FLAG — only ${(ratio * 100).round()}% of notation symbols appear in code.';
  }
}
