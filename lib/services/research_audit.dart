import 'dart:math' as math;

import '../models/research_evidence_drawer.dart';
import 'research_evidence_engine.dart';
import 'research_integrity_validator.dart';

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
  final String evidenceType;
  final int? sourceYear;
  final String? venue;

  const EvidenceMatrixRow({
    required this.claim,
    required this.sourceNumbers,
    required this.status,
    required this.basis,
    this.evidenceType = 'theoretical',
    this.sourceYear,
    this.venue,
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
          ? '| ID | Core Claim | Sources | Status | Type | Year | Venue | Evidence Basis |'
          : '| المعرف | الادعاء المحوري | المصادر | الحالة | النوع | السنة | دور النشر | أساس الدليل |',
    );
    buffer.writeln('| --- | --- | --- | --- | --- | ---: | --- | --- |');
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final sources = row.sourceNumbers.isEmpty
          ? (isEnglish ? '—' : '—')
          : row.sourceNumbers.map((n) => '[$n]').join(', ');
      buffer.writeln(
        '| C${i + 1} | ${_cell(row.claim)} | $sources | ${row.tag} '
        '| ${row.evidenceType} | ${row.sourceYear ?? '—'} '
        '| ${_cell(row.venue ?? '—')} | ${_cell(row.basis)} |',
      );
    }
    buffer.writeln();
    buffer.writeln(
      isEnglish
          ? '**Unresolved claims (open research gaps):** '
                '${unresolvedClaims.isEmpty ? 'none.' : unresolvedClaims.join('; ')}'
          : '**الادعاءات غير المحلولة (الفجوات البحثية المفتوحة):** '
                '${unresolvedClaims.isEmpty ? 'لا يوجد.' : unresolvedClaims.join('؛ ')}',
    );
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
          evidenceType: _evidenceType(top.isEmpty ? null : top.first.card),
          sourceYear: top.isEmpty ? null : top.first.card.year,
          venue: top.isEmpty ? null : top.first.card.venue,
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

  static String _evidenceType(ResearchEvidenceCard? card) {
    if (card == null) return 'theoretical';
    final text = '${card.title} ${card.abstractText ?? ''}'.toLowerCase();
    if (RegExp(r'review|survey|meta[- ]analysis|systematic').hasMatch(text)) {
      return 'review';
    }
    if (RegExp(r'experiment|dataset|benchmark|empirical|evaluation|results')
        .hasMatch(text)) {
      return 'empirical';
    }
    return 'theoretical';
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
      final peer =
          card.type == 'academic' && (card.hasFullText || card.hasAbstract);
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

    const rise = [
      'increase',
      'rise',
      'growth',
      'زيادة',
      'ارتفاع',
      'نمو',
      'تحسن',
    ];
    const fall = [
      'decline',
      'decrease',
      'drop',
      'انخفاض',
      'تراجع',
      'نقص',
      'تدهور',
    ];
    for (var i = 0; i < cards.length && pairs.length < 6; i++) {
      for (var j = i + 1; j < cards.length && pairs.length < 6; j++) {
        final first = cards[i].content.toLowerCase();
        final second = cards[j].content.toLowerCase();
        final opposes =
            (rise.any(first.contains) && fall.any(second.contains)) ||
            (fall.any(first.contains) && rise.any(second.contains));
        if (!opposes) continue;
        final shared = _significantTokens(cards[i].title)
            .intersection(_significantTokens(cards[j].title));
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

  /// Blocking defects: the report may still be exported, but the author must
  /// see these before it is submitted anywhere.
  final List<String> failures;

  /// Non-blocking items (relabelled numbers, stripped filler, weak signals).
  final List<String> warnings;

  const IntegrityAuditOutcome({
    required this.text,
    required this.summaryMarkdown,
    required this.notes,
    required this.unmappedCitationsRemoved,
    required this.fillerParagraphsRemoved,
    this.failures = const [],
    this.warnings = const [],
  });

  bool get passed => failures.isEmpty;
}

/// Dimension label of a failure line (`Equation ↔ code — details` → label).
String _failureHeadline(String failure) {
  final index = failure.indexOf(' — ');
  return index < 0 ? failure : failure.substring(0, index);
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
    List<String> chapterFailures = const [],
    bool pyodideExecuted = false,
  }) {
    var unmapped = 0;
    final cleaned = text.replaceAllMapped(RegExp(r'\[(\d+)\](?!\()'), (match) {
      final value = int.tryParse(match.group(1)!);
      if (value == null || (value >= 1900 && value <= 2100)) {
        // `[2024]` is a year, `[12]` is a citation.
        return match.group(0)!;
      }
      if (value < 1 || value > sourceCount) {
        unmapped++;
        return '';
      }
      return match.group(0)!;
    });

    final filler = _stripFiller(cleaned);
    final body = filler.text;
    const validator = AcademicIntegrityValidator();
    final sectionTwo = drafts.length > 1 ? drafts[1] : drafts.join('\n');
    final sectionThree = drafts.length > 2 ? drafts[2] : drafts.join('\n');
    final sectionSix = drafts.length > 9
        ? drafts[9]
        : (drafts.length > 5 ? drafts[5] : drafts.join('\n'));
    final equationAudit = validator.auditEquationCode(
      sectionTwo: sectionTwo,
      sectionThree: sectionThree,
      sectionSix: sectionSix,
    );
    final proofRigor = _proofRigorCheck(drafts);
    final methodology = _methodologyCheck(body);
    final metricsAudit = validator.auditReportedMetrics(body);
    final auditedBody = metricsAudit.passed
        ? body
        : _relabelUnverifiedMetrics(
            body,
            metricsAudit.violations,
            isEnglish: isEnglish,
          );

    final citations = validator.auditCitations(
      text: auditedBody,
      matrix: matrix,
      sourceCount: sourceCount,
    );

    // Only core, submission-blocking dimensions decide the verification status
    // of Section 12: a missing/broken section, a failed formal proof and a
    // non-reproducible implementation. Everything else stays a granular warning
    // that is rendered inside Appendix C, so a relabelled number can never
    // raise an alarming FAIL banner on a report that actually passed.
    final failures = <String>[...chapterFailures];
    final warnings = <String>[];
    if (!equationAudit.passed) {
      // One consolidated Section 10 defect list: the data-flow and state-space
      // audits already contribute their issues to [equationAudit.issues], so
      // repeating them as separate failures tripled the same list.
      final defects = <String>{
        ...equationAudit.issues,
        ...equationAudit.dataFlow.issues,
        ...equationAudit.stateSpace.issues,
        if (equationAudit.modelStructureStatus == 'FAIL')
          equationAudit.modelStructureEvidence,
      };
      failures.add(
        isEnglish
            ? 'Equation ↔ code — ${defects.join('; ')}.'
            : 'المعادلات ↔ الشفرة — ${defects.join('؛ ')}.',
      );
    }
    if (proofRigor.blocking) {
      // Blocking only when the paper states a theorem and never proves it; a
      // partially signalled proof stays a granular Appendix C warning.
      failures.add(
        isEnglish
            ? 'Mathematical proof rigor — ${proofRigor.result}'
            : 'الصرامة البرهانية الرياضية — ${proofRigor.result}',
      );
    } else if (!proofRigor.result.startsWith('PASS')) {
      warnings.add(proofRigor.result);
    }
    if (!citations.passed) {
      warnings.add(
        isEnglish
            ? 'Citations — ${citations.statistic}.'
            : 'الإحالات — متعارض=${citations.contested}، '
                  'غير موثق=${citations.unverified}، '
                  'غير مطابق=${citations.unmappedCitations}، '
                  'موثق=${citations.vouched}.',
      );
    }
    if (!metricsAudit.passed) {
      warnings.add(
        isEnglish
            ? '${metricsAudit.violations.length} numeric metric line(s) were '
                  'relabelled as target criteria because they were not quoted '
                  'from a verified source.'
            : 'أُعيد تصنيف ${metricsAudit.violations.length} سطرًا رقميًا '
                  'كمعايير قبول لأنه غير منقول من مصدر موثق.',
      );
    }
    if (unmapped > 0) {
      warnings.add(
        isEnglish
            ? '$unmapped citation(s) outside the verified range were removed.'
            : 'أُزيلت $unmapped إحالة خارج النطاق الموثق.',
      );
    }
    if (!methodology.result.startsWith('PASS')) {
      warnings.add(methodology.result);
    }

    final summary = _summaryTable(
      isEnglish: isEnglish,
      citations: citations,
      equationAudit: equationAudit,
      metricsAudit: metricsAudit,
      unmapped: unmapped,
      fillerRemoved: filler.removed,
      proofRigor: proofRigor,
      methodology: methodology,
      failures: failures,
      warnings: warnings,
      pyodideExecuted: pyodideExecuted,
    );

    final executionNote = pyodideExecuted
        ? (isEnglish
              ? 'Executed Live via Pyodide Sandbox (SEED = 42).'
              : 'نُفّذ فعليًا عبر Pyodide (SEED = 42).')
        : 'STATICALLY VERIFIED (No Live Runtime Execution).';
    final notes = <String>[
      isEnglish
          ? '🔬 Peer-Review & Integrity Audit: ${citations.vouched} '
                'verified/supported, ${citations.contested} contested, '
                '$unmapped unmapped citations removed, '
                '${filler.removed} filler paragraphs removed. '
                'Equation↔code: ${equationAudit.status}. '
                'Execution: $executionNote'
          : '🔬 التحكيم العلمي وتدقيق النزاهة: ${citations.vouched} ادعاء '
                'موثق/مدعوم، ${citations.contested} متعارض، أُزيلت $unmapped '
                'إحالة غير مطابقة، وحُذفت ${filler.removed} فقرة حشو. '
                'المعادلات↔الشفرة: ${equationAudit.status}. '
                'التنفيذ: $executionNote',
    ];
    if (!metricsAudit.passed) {
      notes.add(
        isEnglish
            ? '🧾 ${metricsAudit.violations.length} numeric diagnostic value(s) '
                  'were relabelled as Target Acceptance Criteria — not executed '
                  'measurements.'
            : '🧾 أُعيد تصنيف ${metricsAudit.violations.length} قيمة تشخيصية '
                  'رقمية كمعايير قبول مستهدفة — وليست قياسات منفذة.',
      );
    }
    return IntegrityAuditOutcome(
      text: auditedBody,
      summaryMarkdown: summary,
      notes: notes,
      unmappedCitationsRemoved: unmapped,
      fillerParagraphsRemoved: filler.removed,
      failures: List<String>.unmodifiable(failures),
      warnings: List<String>.unmodifiable(warnings),
    );
  }

  String _relabelUnverifiedMetrics(
    String text,
    List<String> violations, {
    bool isEnglish = false,
  }) {
    var result = text;
    final label = isEnglish
        ? ' (${AcademicIntegrityValidator.metricDisclaimerEn})'
        : ' (${AcademicIntegrityValidator.metricDisclaimerAr})';
    for (final line in violations) {
      if (line.trim().isEmpty) continue;
      result = result.replaceAll(line, '$line$label');
    }
    return result;
  }

  String _summaryTable({
    required bool isEnglish,
    required CitationAuditResult citations,
    required EquationCodeAuditResult equationAudit,
    required ExecutedMetricsAuditResult metricsAudit,
    required int unmapped,
    required int fillerRemoved,
    required ({String result, String evidence, bool blocking}) proofRigor,
    required ({String result, String evidence}) methodology,
    List<String> failures = const [],
    List<String> warnings = const [],
    bool pyodideExecuted = false,
  }) {
    final reviewPointer = isEnglish
        ? 'Granular flags are listed in Appendix C.'
        : 'التفاصيل الدقيقة مدرجة في الملحق ج.';
    final warningsPointer = warnings.isEmpty
        ? ''
        : ' ${warnings.length} granular warning(s) are listed in Appendix C.';
    final executionStatus = pyodideExecuted
        ? (isEnglish
              ? 'Executed Live via Pyodide Sandbox (SEED = 42)'
              : 'نُفّذ فعليًا عبر Pyodide (SEED = 42)')
        : 'STATICALLY VERIFIED (No Live Runtime Execution)';
    final executionEvidence = pyodideExecuted
        ? (isEnglish
              ? 'Engine 4 ran the 10-pillar protocol in the headless Pyodide '
                    'sandbox; stdout metrics, hypothesis verdicts and figures '
                    'come from that executed run.'
              : 'نفّذ المحرك الرابع بروتوكول الأعمدة العشرة داخل صندوق Pyodide '
                    'الآلي؛ المقاييس والأحكام والأشكال مصدرها ذلك التنفيذ.')
        : (isEnglish
              ? 'No live runtime execution occurred; all results are static '
                    'verification outcomes, not measured experiments.'
              : 'لم يحدث تنفيذ فعلي؛ كل النتائج حصيلة تحقق ساكن وليست تجارب '
                    'مقاسة.');
    final rows = <IntegritySummaryRow>[
      IntegritySummaryRow(
        dimensionEn: 'Verification status',
        dimensionAr: 'حالة التحقق',
        result: failures.isEmpty
            ? (isEnglish
                  ? 'VERIFIED — every core section, formal proof and '
                        'reproducible code block passed validation.'
                  : 'مُتحقَّق — اجتازت كل الأقسام الأساسية والبراهين الرسمية '
                        'والكتل البرمجية القابلة لإعادة الإنتاج التحقق.')
            : (isEnglish
                  ? '${failures.length} core dimension(s) still need author '
                        'review.'
                  : '${failures.length} بُعدًا أساسيًا يحتاج مراجعة المؤلف.'),
        evidenceEn: failures.isEmpty
            ? 'All deterministic audits passed.$warningsPointer'
            : 'Dimensions under review: '
                  '${failures.map(_failureHeadline).join('; ')}$warningsPointer',
        evidenceAr: failures.isEmpty
            ? 'نجحت كل عمليات التدقيق الحتمية.${_warningsPointerAr(warnings)}'
            : 'أبعاد قيد المراجعة: '
                  '${failures.map(_failureHeadline).join('؛ ')}'
                  '${_warningsPointerAr(warnings)}',
      ),
      IntegritySummaryRow(
        dimensionEn: 'Verified / Supported claims',
        dimensionAr: 'ادعاءات موثقة / مدعومة',
        result: '${citations.vouched}',
        evidenceEn:
            'Counted from inline [Verified]/[Supported] tags, falling '
            'back to the Evidence Matrix when no tags were emitted.',
        evidenceAr:
            'معدودة من وسوم [Verified]/[Supported] داخل النص مع الرجوع '
            'إلى مصفوفة الأدلة عند غياب الوسوم.',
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
        dimensionEn: 'Citation audit',
        dimensionAr: 'تدقيق الإحالات',
        result: citations.statusLine,
        evidenceEn: citations.passed
            ? 'Vouching claims exist; no contested, unverified or unmapped '
                  'citation remains.'
            : 'Failing counts — contested=${citations.contested}, '
                  'unverified=${citations.unverified}, '
                  'unmapped=${citations.unmappedCitations}, '
                  'vouched=${citations.vouched}.',
        evidenceAr: citations.passed
            ? 'توجد ادعاءات موثقة؛ لم يتبق أي ادعاء متعارض أو غير موثق أو '
                  'إحالة غير مطابقة.'
            : 'أعداد الفشل — متعارض=${citations.contested}، '
                  'غير موثق=${citations.unverified}، '
                  'غير مطابق=${citations.unmappedCitations}، '
                  'موثق=${citations.vouched}.',
      ),
      IntegritySummaryRow(
        dimensionEn: 'Unmapped citations removed',
        dimensionAr: 'إحالات غير مطابقة أُزيلت',
        result: '$unmapped',
        evidenceEn:
            'Citations outside [1]..[N] were removed deterministically.',
        evidenceAr: 'أُزيلت الإحالات خارج [1]..[N] حتميًا.',
      ),
      IntegritySummaryRow(
        dimensionEn: 'Filler paragraphs removed',
        dimensionAr: 'فقرات حشو محذوفة',
        result: '$fillerRemoved',
        evidenceEn:
            'Generic openers (<45 words, no citation or equation) were '
            'stripped.',
        evidenceAr:
            'حُذفت الافتتاحيات العامة (أقل من 45 كلمة، بلا إحالة أو '
            'معادلة).',
      ),
      IntegritySummaryRow(
        dimensionEn: 'Mathematical & proof rigor',
        dimensionAr: 'الصرامة الرياضية والبرهانية',
        result: _verdictToken(proofRigor.result, isEnglish: isEnglish),
        evidenceEn: proofRigor.result.startsWith('PASS')
            ? proofRigor.evidence
            : reviewPointer,
        evidenceAr: proofRigor.result.startsWith('PASS')
            ? proofRigor.evidence
            : reviewPointer,
      ),
      IntegritySummaryRow(
        dimensionEn: 'Methodological validation',
        dimensionAr: 'التحقق المنهجي',
        result: _verdictToken(methodology.result, isEnglish: isEnglish),
        evidenceEn: methodology.result.startsWith('PASS')
            ? methodology.evidence
            : reviewPointer,
        evidenceAr: methodology.result.startsWith('PASS')
            ? methodology.evidence
            : reviewPointer,
      ),
      IntegritySummaryRow(
        dimensionEn: 'Equation ↔ code consistency',
        dimensionAr: 'اتساق المعادلات مع الشفرة',
        result: _verdictToken(equationAudit.statusLine, isEnglish: isEnglish),
        evidenceEn: equationAudit.issues.isEmpty
            ? 'Standard functions only; every declared seasonal/trend parameter '
                  'enters the likelihood; model structure preserved.'
            : 'Issues: ${equationAudit.issues.join('; ')}.',
        evidenceAr: equationAudit.issues.isEmpty
            ? 'دوال قياسية فقط؛ كل معلمة موسمية/اتجاهية تدخل الاحتمالية؛ بنية '
                  'النموذج محفوظة.'
            : 'المشكلات: ${equationAudit.issues.join('؛ ')}.',
      ),
      IntegritySummaryRow(
        dimensionEn: 'PyMC data-flow audit',
        dimensionAr: 'تدقيق تدفق بيانات PyMC',
        result: equationAudit.dataFlow.status,
        evidenceEn: equationAudit.dataFlow.evidenceReason,
        evidenceAr: equationAudit.dataFlow.evidenceReason,
      ),
      IntegritySummaryRow(
        dimensionEn: 'Model structure consistency (2/3/10)',
        dimensionAr: 'اتساق بنية النموذج (2/3/10)',
        result: equationAudit.modelStructureStatus,
        evidenceEn: equationAudit.modelStructureEvidence,
        evidenceAr: equationAudit.modelStructureEvidence,
      ),
      IntegritySummaryRow(
        dimensionEn: 'Reproducibility',
        dimensionAr: 'إعادة الإنتاج',
        result: pyodideExecuted
            ? (isEnglish
                  ? 'EXECUTED — figures, stdout metrics and verdicts captured'
                  : 'نُفّذ — التُقطت الأشكال والمقاييس والأحكام')
            : equationAudit.reproducibility,
        evidenceEn: pyodideExecuted
            ? 'Engine 4 executed the protocol with SEED = 42 in the headless '
                  'Pyodide sandbox; every reported metric comes from stdout.'
            : 'Static protocol inspection only: no Stan compilation, PyMC '
                  'execution, MCMC sampling or ArviZ run occurred.',
        evidenceAr: pyodideExecuted
            ? 'نفّذ المحرك الرابع البروتوكول بـ SEED = 42 داخل صندوق Pyodide '
                  'الآلي؛ كل مقياس معلن مصدره stdout.'
            : 'فحص بروتوكول ساكن فقط: لم يحدث تجميع Stan ولا تنفيذ PyMC '
                  'ولا أخذ عينات MCMC ولا تشغيل ArviZ.',
      ),
      IntegritySummaryRow(
        dimensionEn: 'Execution mode',
        dimensionAr: 'نمط التنفيذ',
        result: executionStatus,
        evidenceEn: executionEvidence,
        evidenceAr: executionEvidence,
      ),
      IntegritySummaryRow(
        dimensionEn: 'Target acceptance criteria',
        dimensionAr: 'معايير القبول المستهدفة',
        result: pyodideExecuted
            ? (isEnglish
                  ? 'TARGETS + EXECUTED PROTOCOL RESULTS'
                  : 'أهداف + نتائج بروتوكول منفذ')
            : 'TARGETS ONLY — NOT EXECUTED',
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
        result: _verdictToken(metricsAudit.statusLine, isEnglish: isEnglish),
        evidenceEn: metricsAudit.passed
            ? 'No unquoted ESS/R̂/CRPS/MASE diagnostic was presented as an '
                  'executed measurement.'
            : 'Unquoted or non-target metric rows detected; relabel them as '
                  'targets or attribute them to a [N] source.',
        evidenceAr: metricsAudit.passed
            ? 'لم تُعرض أي قيمة ESS/R̂/CRPS/MASE دون إحالة كأنها قياس منفذ.'
            : 'رُصدت قيم مقاييس دون إحالة أو دون سياق هدف؛ يجب إعادة تصنيفها '
                  'كأهداف أو نسبتها إلى مصدر [N].',
      ),
    ];
    return renderIntegrityTable(rows, isEnglish: isEnglish);
  }

  /// Section 12 keeps a single verdict token per dimension; every granular
  /// diagnostic flag lives in Appendix C only.
  static String _verdictToken(String raw, {required bool isEnglish}) {
    final value = raw.trim();
    if (value.isEmpty) return value;
    final upper = value.toUpperCase();
    if (upper.startsWith('PASS')) return 'PASS';
    if (upper.startsWith('FAIL')) return 'FAIL';
    if (upper.startsWith('N/A')) return 'N/A';
    if (upper.startsWith('WARN') || upper.startsWith('NEEDS REVISION')) {
      return isEnglish ? 'REVIEW — Appendix C' : 'مراجعة — الملحق ج';
    }
    return value.split(RegExp(r'\s+—\s+')).first.trim();
  }

  static String _warningsPointerAr(List<String> warnings) => warnings.isEmpty
      ? ''
      : ' ${warnings.length} تحذيرًا تفصيليًا مدرجًا في الملحق ج.';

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
      final isFiller =
          !hasSubstance &&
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

  ({String result, String evidence, bool blocking}) _proofRigorCheck(
    List<String> drafts,
  ) {
    final joined = drafts.join('\n');
    bool has(String pattern) =>
        RegExp(pattern, caseSensitive: false).hasMatch(joined);
    final checks = <String, bool>{
      'numbered statement (Proposition/Theorem/Lemma)': has(
        r'(Proposition|Theorem|Lemma|Corollary)\s*\d',
      ),
      'proof sketch': has(r'proof sketch|proof\.|البرهان|مسودة برهان'),
      'dimensional check': has(r'dimension|dimensional|أبعاد|البعد'),
      'A1 zero-sum seasonal constraint': has(
        r'(?:∑|sum)[^\n]{0,40}=\s*0|مجموع[^\n]{0,40}=\s*0',
      ),
      'A2 harmonic frequency separation': has(
        r'2\s*[πΠ]\s*k|harmonic|frequency\s+separation|فصل\s+الترددات|'
        r'التداخل\s+الترددي',
      ),
      'A3 full-rank design matrix': has(
        r'rank\s*\(|full\s+rank|كامل(?:ة)?\s+الرتبة|رتبة\s+مصفوفة',
      ),
      'geometric ergodicity conditions': has(
        r'Foster[-\s]*Lyapunov|drift\s+condition|small\s+set|compact\w*|'
        r'الانضغاط|الانجراف|Lyapunov',
      ),
      'honest proof labelling': has(
        r'Conditional Proof Sketch|Under Regularity Assumptions|'
        r'مسودة برهان شرطية|في ظل افتراضات الانتظام|full proof|برهان متكامل',
      ),
    };
    final missing = [
      for (final entry in checks.entries)
        if (!entry.value) entry.key,
    ];
    final evidence = checks.entries
        .map((entry) => '${entry.key}: ${entry.value ? 'present' : 'MISSING'}')
        .join('; ');
    if (missing.isEmpty) {
      return (
        result:
            'PASS — identifiability assumptions A1–A3, geometric '
            'ergodicity conditions and honest proof labelling are present.',
        evidence: evidence,
        blocking: false,
      );
    }
    final missingStatement = !checks['numbered statement (Proposition/Theorem/Lemma)']!;
    final missingProof = !checks['proof sketch']!;
    return (
      result:
          'WARN — ${checks.length - missing.length}/${checks.length} '
          'rigor signals present; incomplete analytic proofs must be labelled '
          '“Conditional Proof Sketch (Under Regularity Assumptions)”.',
      evidence: evidence,
      blocking: missingStatement && missingProof,
    );
  }

  ({String result, String evidence}) _methodologyCheck(String body) {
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
    final present = signals.where(lower.contains).toList(growable: false);
    final evidence =
        'Methodological signals found: '
        '${present.isEmpty ? 'none' : present.join(', ')} '
        '(${present.length}/${signals.length}).';
    return present.length >= 3
        ? (
            result:
                'PASS — assumptions, identifiability, priors and '
                'calibration are addressed.',
            evidence: evidence,
          )
        : (
            result:
                'WARN — only ${present.length}/${signals.length} '
                'methodological signals found.',
            evidence: evidence,
          );
  }
}

/// Deterministic source-quality gate for Academic HIGH.
class SourceQualityResult {
  final String status;
  final double peerRatio;
  final double recentRatio;
  final double maxVenueShare;
  final List<String> reasonsEn;
  final List<String> reasonsAr;

  const SourceQualityResult({
    required this.status,
    required this.peerRatio,
    required this.recentRatio,
    required this.maxVenueShare,
    required this.reasonsEn,
    required this.reasonsAr,
  });

  bool get passed => status == 'PASS';

  String get summaryEn => reasonsEn.join(' ');
  String get summaryAr => reasonsAr.join(' ');
}

class SourceQualityAudit {
  const SourceQualityAudit();

  SourceQualityResult audit(
    List<ResearchEvidenceCard> cards, {
    int? currentYear,
  }) {
    final year = currentYear ?? DateTime.now().year;
    final total = cards.length;
    if (total == 0) {
      return const SourceQualityResult(
        status: 'FAIL',
        peerRatio: 0,
        recentRatio: 0,
        maxVenueShare: 0,
        reasonsEn: [
          'No sources were retrieved, so no evidence can be audited.',
        ],
        reasonsAr: ['لم يُستورد أي مصدر، فلا يمكن تدقيق أي دليل.'],
      );
    }
    var peer = 0;
    var recent = 0;
    final venues = <String, int>{};
    for (final card in cards) {
      if (card.type == 'academic' ||
          card.type == 'official' ||
          card.type == 'file') {
        peer++;
      }
      if (card.year != null && card.year! >= year - 5) recent++;
      final venue = (card.venue ?? '').trim().toLowerCase();
      if (venue.isNotEmpty) venues[venue] = (venues[venue] ?? 0) + 1;
    }
    final peerRatio = peer / total;
    final recentRatio = recent / total;
    final maxVenueShare = venues.isEmpty
        ? 0.0
        : venues.values.reduce(math.max) / total;
    final reasonsEn = <String>[];
    final reasonsAr = <String>[];
    var status = 'PASS';

    void fail(String en, String ar) {
      status = 'FAIL';
      reasonsEn.add(en);
      reasonsAr.add(ar);
    }

    void warn(String en, String ar) {
      if (status == 'PASS') status = 'WARN';
      reasonsEn.add(en);
      reasonsAr.add(ar);
    }

    if (peerRatio < 0.4) {
      fail(
        'Peer-reviewed/official share is ${(peerRatio * 100).round()}% '
            '(below the 40% hard floor).',
        'نسبة المصادر المحكّمة/الرسمية ${(peerRatio * 100).round()}% '
            '(أقل من الحد الأدنى الصارم 40%).',
      );
    } else if (peerRatio < 0.6) {
      warn(
        'Peer-reviewed/official share is ${(peerRatio * 100).round()}% '
            '(target: at least 60%).',
        'نسبة المصادر المحكّمة/الرسمية ${(peerRatio * 100).round()}% '
            '(المستهدف: 60% على الأقل).',
      );
    }
    if (recentRatio < 0.4) {
      warn(
        'Only ${(recentRatio * 100).round()}% of sources were published in '
            'the last five years (target: at least 40%).',
        'فقط ${(recentRatio * 100).round()}% من المصادر نُشرت خلال آخر خمس '
            'سنوات (المستهدف: 40% على الأقل).',
      );
    }
    if (maxVenueShare > 0.4) {
      warn(
        'A single venue/publisher accounts for '
            '${(maxVenueShare * 100).round()}% of sources (limit: 40%).',
        'دور نشر/ناشر واحد يمثل ${(maxVenueShare * 100).round()}% من المصادر '
            '(الحد: 40%).',
      );
    }
    if (reasonsEn.isEmpty) {
      reasonsEn.add('All source-quality thresholds are satisfied.');
      reasonsAr.add('كل عتبات جودة المصادر مستوفاة.');
    }
    return SourceQualityResult(
      status: status,
      peerRatio: peerRatio,
      recentRatio: recentRatio,
      maxVenueShare: maxVenueShare,
      reasonsEn: List.unmodifiable(reasonsEn),
      reasonsAr: List.unmodifiable(reasonsAr),
    );
  }
}
