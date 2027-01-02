import 'dart:async';
import 'dart:io';

import 'package:diff_match_patch/diff_match_patch.dart';
import 'package:string_similarity/string_similarity.dart';

import '../storage/app_storage.dart';
import '../utils/research_text.dart';
import 'evidence_dossier.dart';
import 'research_ir_compiler.dart';
import 'research_lessons.dart';

/// One silent claim-to-evidence finding. Flags are run diagnostics only: the
/// main body prose is never tagged, and the published document never lists them.
class ClaimAuditFlag {
  const ClaimAuditFlag({
    required this.kind,
    required this.detail,
    this.section = 0,
    this.excerpt = '',
  });

  static const String weakAttribution = 'weak_attribution';
  static const String unverifiedMetric = 'unverified_metric';
  static const String orphanCitation = 'orphan_citation';

  final String kind;
  final String detail;
  final int section;
  final String excerpt;

  String line({required bool isEnglish}) {
    final prefix = section > 0
        ? (isEnglish ? 'Section $section' : 'القسم $section')
        : (isEnglish ? 'Document' : 'الوثيقة');
    final quoted = excerpt.isEmpty ? detail : '“$excerpt” — $detail';
    return '$prefix: $quoted';
  }

  Map<String, dynamic> toJson() => {
    'kind': kind,
    'detail': detail,
    'section': section,
    'excerpt': excerpt,
  };
}

/// The complete silent audit of every quantitative claim in the report.
class ClaimAuditReport {
  const ClaimAuditReport({
    this.flags = const [],
    this.claimsChecked = 0,
    this.metricsBound = 0,
  });

  static const ClaimAuditReport empty = ClaimAuditReport();

  final List<ClaimAuditFlag> flags;
  final int claimsChecked;

  /// Claims that matched an executed `__METRICS_JSON__` value.
  final int metricsBound;

  bool get passed => flags.isEmpty;

  int get weak => [
    for (final flag in flags)
      if (flag.kind == ClaimAuditFlag.weakAttribution) flag,
  ].length;

  /// Diagnostic bullets for the run log. Never injected into the report body.
  List<String> appendixLines({required bool isEnglish}) => [
    for (final flag in flags) '- ${flag.line(isEnglish: isEnglish)}',
  ];

  String summary({required bool isEnglish}) => isEnglish
      ? '${flags.length} unsupported claim(s) of $claimsChecked audited; '
            '$metricsBound claim(s) bound to executed metrics.'
      : '${flags.length} ادعاءً غير مدعوم من أصل $claimsChecked مدقَّقًا؛ '
            '$metricsBound ادعاءً مرتبطًا بمقاييس منفذة.';

  Map<String, dynamic> toJson() => {
    'claims_checked': claimsChecked,
    'metrics_bound': metricsBound,
    'flags': [for (final flag in flags) flag.toJson()],
  };
}

/// The math-variable audit against `ResearchIR.symbols`.
class SymbolGuardReport {
  const SymbolGuardReport({this.undefinedSymbols = const []});

  static const SymbolGuardReport clean = SymbolGuardReport();

  final List<String> undefinedSymbols;

  bool get passed => undefinedSymbols.isEmpty;

  List<String> appendixLines({required bool isEnglish}) => [
    if (undefinedSymbols.isNotEmpty)
      isEnglish
          ? '- Undefined math variables (not in `ResearchIR.symbols`): '
                '${undefinedSymbols.join(', ')}.'
          : '- متغيرات رياضية بلا تعريف في `ResearchIR.symbols`: '
                '${undefinedSymbols.join('، ')}.',
  ];
}

/// Engine 5 — the publication-grade chief editor.
///
/// Every guard here is deterministic and zero-LLM: it audits quantitative
/// claims without touching the body prose, patches only the affected lines,
/// whitelists standard English words/acronyms/symbols, synchronises the table
/// of contents and cross-references, removes duplicated paragraphs and notation
/// tables, strips leaked prompt artifacts, records three episodic lessons and
/// purges the temporary workspace in the background.
class VerificationEditorService {
  const VerificationEditorService();

  /// The standard English words the symbol guard never reports.
  static const List<String> whitelistedWords = [
    'Ac',
    'Ad',
    'As',
    'By',
    'In',
    'To',
    'We',
    'If',
    'For',
    'An',
    'It',
    'On',
    'Of',
    'Or',
    'At',
    'A',
    'I',
  ];

  /// The standard acronyms the symbol guard never reports.
  static const List<String> whitelistedAcronyms = [
    'AR',
    'BMA',
    'BSTS',
    'SARIMA',
    'WAIC',
    'AIC',
    'BIC',
    'CV',
    'IG',
    'VI',
    'HMC',
    'MCMC',
    'RMSE',
    'MAE',
    'CRPS',
    'MASE',
    'ELPD',
    'LOO',
    'LFO',
    'PSIS',
    'ESS',
    'ODE',
    'SDE',
    'NDE',
    'PINN',
    'KL',
  ];

  /// Standard single-letter sets and matrices.
  static const List<String> whitelistedSingleLetters = [
    'A',
    'C',
    'E',
    'F',
    'H',
    'I',
    'K',
    'L',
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
  ];

  /// Mathematical function names that are never variables.
  static const List<String> mathFunctionNames = [
    'log',
    'ln',
    'exp',
    'max',
    'min',
    'sin',
    'cos',
    'tan',
    'sum',
    'prod',
    'mean',
    'var',
    'cov',
    'det',
    'diag',
    'sqrt',
    'argmax',
    'argmin',
    'softmax',
    'logit',
    'clip',
    'tr',
  ];

  /// Up to three concise audit lessons are saved per run.
  static const int maxLessonsPerRun = 3;

  static final RegExp _heading = RegExp(r'^(#{1,4})\s+(.*)$');
  static final RegExp _fence = RegExp(r'^\s*```');
  static final RegExp _citation = RegExp(r'\[(\d{1,3})\](?!\()');
  static final RegExp _numberToken = RegExp(
    r'-?\d+(?:[.,]\d+)?(?:\s*%|\s*×\s*10\^?-?\d+)?',
  );
  static final RegExp _endOfSection = RegExp(
    r'^\s*-{2,}\s*(?:End of (?:Chapter|Section)|نهاية (?:الفصل|القسم))\s*-{2,}\s*$',
    caseSensitive: false,
    multiLine: true,
  );
  static final RegExp _promptNote = RegExp(
    r'\(\s*(?:Note|ملاحظة)\s*:[^)]*\)',
    caseSensitive: false,
  );
  static final RegExp _auditTag = RegExp(
    r'\s*\[(?:Weak Attribution|Audit:[^\]]*)\]',
    caseSensitive: false,
  );

  /// Internal hypothesis markers the writer copies from the locked contract
  /// (`[H1]`, `[H2]`, `[Supports H1]`, `[يدعم H1]`). They are run bookkeeping,
  /// never part of the published prose.
  static final RegExp _hypothesisTag = RegExp(
    r'\s*\[\s*(?:supports?|contradicts?|refutes?|falsifies?|confirms?|'
    r'يدعم|يناقض|يدحض|يكذّب|يؤكد)?\s*H[0-9]{1,2}\s*\]',
    caseSensitive: false,
  );
  static final RegExp _notationHeading = RegExp(
    r'\|\s*(?:Symbol|الرمز|Notation|الترميز)\s*\|',
    caseSensitive: false,
  );

  // ------------------------------------------------------------ claim audit --

  /// Silently audits every quantitative claim against Engine 1's
  /// [EvidenceDossier] and Engine 4's `__METRICS_JSON__` payload. It returns
  /// diagnostics and never edits the chapter prose.
  ClaimAuditReport auditClaims({
    required Map<int, String> chapters,
    EvidenceDossier dossier = EvidenceDossier.empty,
    Map<String, dynamic> protocolMetrics = const {},
    int citationBound = 0,
    bool isEnglish = true,
    int maxFlags = 12,
  }) {
    final metricTokens = _metricTokens(protocolMetrics);
    final evidenceText = [
      for (final chunk in dossier.chunks) chunk.text,
    ].join('\n').toLowerCase();
    final flags = <ClaimAuditFlag>[];
    var claims = 0;
    var bound = 0;
    for (final section in chapters.keys.toList()..sort()) {
      final text = chapters[section] ?? '';
      for (final sentence in _proseSentences(text)) {
        if (!_isQuantitativeClaim(sentence)) continue;
        claims++;
        final tokens = _numberToken
            .allMatches(sentence)
            .map((match) => match.group(0)!)
            .where((token) => !_isYear(token))
            .toList(growable: false);
        if (tokens.isEmpty) continue;
        if (_supportedByMetrics(tokens, metricTokens)) {
          bound++;
          continue;
        }
        final citations = _citation.allMatches(sentence).toList();
        if (citations.any((match) {
          final value = int.tryParse(match.group(1)!);
          return value != null && value >= 1 && value <= citationBound;
        })) {
          continue;
        }
        if (citations.isNotEmpty && citationBound > 0) {
          flags.add(
            ClaimAuditFlag(
              kind: ClaimAuditFlag.orphanCitation,
              detail: isEnglish
                  ? 'citation marker points outside the approved bibliography.'
                  : 'رقم إحالة خارج نطاق المراجع المعتمدة.',
              section: section + 1,
              excerpt: _excerpt(sentence),
            ),
          );
          if (flags.length >= maxFlags) return _report(flags, claims, bound);
          continue;
        }
        if (_supportedByEvidence(tokens, evidenceText)) continue;
        flags.add(
          ClaimAuditFlag(
            kind: ClaimAuditFlag.weakAttribution,
            detail: isEnglish
                ? 'no [n] source and no executed metric supports this number.'
                : 'لا مصدر [n] ولا مقياس منفذ يدعم هذا الرقم.',
            section: section + 1,
            excerpt: _excerpt(sentence),
          ),
        );
        if (flags.length >= maxFlags) return _report(flags, claims, bound);
      }
    }
    return _report(flags, claims, bound);
  }

  ClaimAuditReport _report(List<ClaimAuditFlag> flags, int claims, int bound) =>
      ClaimAuditReport(
        flags: List<ClaimAuditFlag>.unmodifiable(flags),
        claimsChecked: claims,
        metricsBound: bound,
      );

  /// Every number printed by the executed protocol, at every precision a claim
  /// could reasonably quote.
  static Set<String> _metricTokens(Map<String, dynamic> payload) {
    final tokens = <String>{};
    void visit(Object? value) {
      if (value is num) {
        final number = value.toDouble();
        tokens.add(number.toString());
        for (final digits in const [1, 2, 3, 4, 6]) {
          tokens.add(number.toStringAsFixed(digits));
        }
        if (number.abs() < 1 && number != 0) {
          tokens.add((number * 100).toStringAsFixed(1));
          tokens.add((number * 100).toStringAsFixed(0));
        }
        return;
      }
      if (value is Map) {
        for (final entry in value.values) {
          visit(entry);
        }
        return;
      }
      if (value is Iterable) {
        for (final entry in value) {
          visit(entry);
        }
      }
    }

    visit(payload);
    return tokens;
  }

  static bool _supportedByMetrics(Iterable<String> tokens, Set<String> metrics) {
    for (final token in tokens) {
      final normalised = token.replaceAll('%', '').replaceAll(',', '.').trim();
      if (metrics.contains(normalised)) return true;
      final value = double.tryParse(normalised);
      if (value == null) continue;
      if (metrics.contains(value.toString())) return true;
      for (final digits in const [1, 2, 3]) {
        if (metrics.contains(value.toStringAsFixed(digits))) return true;
      }
    }
    return false;
  }

  static bool _supportedByEvidence(Iterable<String> tokens, String evidence) {
    if (evidence.isEmpty) return false;
    for (final token in tokens) {
      final normalised = token.replaceAll('%', '').replaceAll(',', '.').trim();
      if (normalised.isEmpty) continue;
      if (evidence.contains(normalised)) return true;
    }
    return false;
  }

  static bool _isYear(String token) {
    final value = int.tryParse(token.replaceAll(RegExp(r'[^0-9]'), ''));
    return value != null && value >= 1900 && value <= 2100 &&
        !token.contains('.') &&
        !token.contains('%');
  }

  static bool _isQuantitativeClaim(String sentence) {
    final words = sentence
        .split(RegExp(r'\s+'))
        .where((word) => RegExp(r'[A-Za-z\u0600-\u06FF]').hasMatch(word))
        .length;
    if (words < 4) return false;
    if (!_numberToken.hasMatch(sentence)) return false;
    return true;
  }

  static Iterable<String> _proseSentences(String text) sync* {
    var inFence = false;
    for (final raw in text.split(RegExp(r'\r?\n'))) {
      if (_fence.hasMatch(raw)) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#') ||
          line.startsWith('|') ||
          line.startsWith('![') ||
          line.startsWith('```') ||
          line.startsWith('[^')) {
        continue;
      }
      for (final sentence in line.split(RegExp(r'(?<=[.!؟؛])\s+'))) {
        final trimmed = sentence.trim();
        if (trimmed.isNotEmpty) yield trimmed;
      }
    }
  }

  static String _excerpt(String sentence) {
    final collapsed = sentence.replaceAll(RegExp(r'\s+'), ' ').trim();
    return collapsed.length <= 140
        ? collapsed
        : '${collapsed.substring(0, 140)}…';
  }

  // ------------------------------------------------- surgical diff repair --

  /// Applies a `diff_match_patch` patch so only the repaired lines of the
  /// original section change. Returns `null` when the patch cannot be applied
  /// cleanly.
  String? applySurgicalPatch({
    required String original,
    required String repairedExcerpt,
  }) {
    if (original.trim().isEmpty || repairedExcerpt.trim().isEmpty) return null;
    if (original.trim() == repairedExcerpt.trim()) return null;
    final patches = patchMake(original, b: repairedExcerpt);
    if (patches.isEmpty) return null;
    final applied = patchApply(patches, original);
    if (applied.length < 2) return null;
    final flags = applied[1];
    if (flags is! List || flags.any((flag) => flag != true)) return null;
    final text = applied[0];
    if (text is! String || text.trim().isEmpty) return null;
    return text;
  }

  // ---------------------------------------------------------- symbol guard --

  /// Math variables used in [text] that `ResearchIR.symbols` never defines,
  /// ignoring the standard English words, acronyms and single-letter sets.
  List<String> undefinedSymbols({required String text, ResearchIr? ir}) {
    final report = checkSymbols(chapters: {0: text}, ir: ir);
    return report.undefinedSymbols;
  }

  SymbolGuardReport checkSymbols({
    required Map<int, String> chapters,
    ResearchIr? ir,
  }) {
    final undefined = <String>{};
    for (final text in chapters.values) {
      for (final token in _mathTokens(text)) {
        if (_isWhitelisted(token, ir)) continue;
        undefined.add(token);
      }
    }
    final sorted = undefined.toList()..sort();
    return SymbolGuardReport(undefinedSymbols: List<String>.unmodifiable(sorted));
  }

  bool _isWhitelisted(String token, ResearchIr? ir) {
    final base = _baseSymbol(token);
    if (base.isEmpty) return true;
    if (whitelistedSingleLetters.contains(base)) return true;
    if (whitelistedWords.contains(token) || whitelistedWords.contains(base)) {
      return true;
    }
    if (whitelistedAcronyms.contains(token.toUpperCase())) return true;
    if (mathFunctionNames.contains(token.toLowerCase())) return true;
    if (ir != null &&
        (ir.symbolFor(token) != null || ir.symbolFor(base) != null)) {
      return true;
    }
    return false;
  }

  // Kept local: returns the first Latin/Greek letter, unlike
  // stripSymbolDecorations which returns the whole base.
  static String _baseSymbol(String token) {
    final cleaned = token.replaceAll(RegExp(r'[${}\\]'), '').trim();
    if (cleaned.isEmpty) return '';
    final match = RegExp(r'^[A-Za-zΑ-Ωα-ω]').firstMatch(cleaned);
    return match?.group(0) ?? '';
  }

  /// Single-letter Latin and Greek variables that appear inside explicit math
  /// segments, plus any Greek letter used in prose.
  static Iterable<String> _mathTokens(String text) sync* {
    var inFence = false;
    final mathSegments = <String>[];
    for (final raw in text.split(RegExp(r'\r?\n'))) {
      if (_fence.hasMatch(raw)) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      mathSegments.addAll(
        RegExp(r'\$([^$]{1,160})\$').allMatches(raw).map((m) => m.group(1)!),
      );
      mathSegments.addAll(
        RegExp(r'\\\((.{1,160}?)\\\)').allMatches(raw).map((m) => m.group(1)!),
      );
      for (final match in RegExp(r'[\u0370-\u03FF]').allMatches(raw)) {
        yield match.group(0)!;
      }
    }
    for (final segment in mathSegments) {
      for (final match in RegExp(
        r'[A-Za-z][A-Za-z0-9]*',
      ).allMatches(segment)) {
        final token = match.group(0)!;
        if (token.length == 1 || token.contains('_')) {
          yield token;
          continue;
        }
        for (final part in token.split('_')) {
          if (part.length == 1) yield part;
        }
      }
    }
  }

  // -------------------------------------------------------- artifact scrub --

  /// Removes every leaked prompt delimiter and parenthetical prompt note.
  String sanitizePromptArtifacts(String text) {
    if (text.isEmpty) return text;
    var output = text.replaceAll(_endOfSection, '');
    output = output.replaceAll(
      RegExp(
        r'-{2,}\s*(?:End of (?:Chapter|Section)|نهاية (?:الفصل|القسم))\s*-{2,}',
        caseSensitive: false,
      ),
      '',
    );
    output = output.replaceAll(_promptNote, '');
    output = output.replaceAll(_auditTag, '');
    output = output.replaceAll(_hypothesisTag, '');
    output = output.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return output.trim();
  }

  /// Keeps audit flags out of the body prose: inline `[Weak Attribution]` tags
  /// are stripped because the audit is run diagnostics, not published prose.
  String stripInlineAuditTags(String text) => text.replaceAll(_auditTag, '');

  // ------------------------------------------------- publication sanitizer --

  /// Titles of the internal audit appendix. `Appendix C — Extended Derivations`
  /// stays a legitimate appendix; only the verification/audit variant is
  /// publication noise.
  static final RegExp _internalAuditTitle = RegExp(
    r'^(?:appendix\s+c\b[\s\S]{0,80}?(?:verification|audit|integrity|rigor|reproducib|checklist)'
    r'|internal\s+(?:verification|audit|pipeline)'
    r'|verification\s*(?:&|and)\s*rigor\s*audit'
    r'|rigor\s+audit'
    r'|reproducibility\s*(?:&|and)\s*integrity\s*checklist'
    r'|الملحق\s+[جح][\s\S]{0,80}?(?:تدقيق|نزاهة|تحقق|صرامة|قائمة|إعادة\s+الإنتاج))',
    caseSensitive: false,
  );

  /// True when [title] names the internal audit appendix.
  static bool isInternalAuditTitle(String title) =>
      _internalAuditTitle.hasMatch(title.trim());

  /// Headings that are pure pipeline bookkeeping and never belong to a paper.
  static final RegExp _pipelineLogTitle = RegExp(
    r'(?:audit\s+log|pipeline\s+(?:log|run)|rigor\s+signals?|verification\s+log'
    r'|سجل\s+التدقيق|سجل\s+خط\s+الأنابيب|إشارات\s+الصرامة)',
    caseSensitive: false,
  );

  /// Every AI self-reference, pipeline meta-commentary and apologetic
  /// source-limitation disclaimer the report must never print.
  static const List<String> selfReferencePhrases = [
    r'\bas an ai\b',
    r'\bas a (?:large )?language model\b',
    r'\bai[- ](?:generated|assisted|written)\b',
    r'\bgenerated (?:by|with) (?:an? )?(?:ai|artificial intelligence|llm)\b',
    r'\bartificial intelligence\b',
    r'\b(?:large )?language models?\b',
    r'\bllms?\b',
    r'\bautomated (?:pipeline|verification|audit|generation)\b',
    r'\bpipeline (?:run|log|execution|executed|generated|produced|assembled)\b',
    r'\b(?:two|three|four|five|multi)[- ]engines?\b',
    r'\bengines?\s+pipeline\b',
    r'\baudit logs?\b',
    r'\brigor signals?\b',
    r'\bverification engines?\b',
    r'\binternal (?:verification|audit)\b',
    r'\bintegrity audit\b',
    r'\bzero-llm\b',
    r'\bautomatically generated\b',
    r'\bthis (?:report|document|paper|study) was (?:generated|produced|assembled|written) (?:automatically|by (?:an? )?(?:ai|machine))\b',
    r'\binsufficient sources?\b',
    r'\blimited (?:available )?sources?\b',
    r'\bnot enough sources?\b',
    r'\bfew sources?\b',
    r'\bcould not (?:retrieve|access|obtain) (?:the )?full[- ]?text\b',
    r'\bfull[- ]?text (?:was )?(?:not available|unavailable|could not be retrieved)\b',
    r'\bno live data (?:was |is )?available\b',
    r'\blive data (?:was |is )?(?:not available|unavailable)\b',
    r'\bsynthetic (?:fallback|placeholder|data due to|series due to)\b',
    r'\bfallback (?:data|sources?|series)\b',
    r'\bdue to (?:a )?lack of (?:available )?(?:sources|data)\b',
    r'\bwe (?:could|were) not able to (?:retrieve|access|obtain)\b',
    r'\bdata (?:scarcity|unavailability)\b',
    r'كذكاء\s+اصطناعي',
    r'بصفتي\s+(?:نموذج|ذكاء)',
    r'نموذج\s+لغوي',
    r'نماذج\s+لغوية',
    r'الذكاء\s+الاصطناعي',
    r'تم\s+إنشاء\s+هذا\s+(?:التقرير|المستند|البحث)\s+(?:آليًا|تلقائيًا)',
    r'مولّد\s+آليًا',
    r'خط\s+أنابيب\s+آلي',
    r'خط\s+الأنابيب',
    r'المحركات\s+الخمسة',
    r'محرك\s+(?:البحث|التحقق|التوليد)',
    r'سجل\s+التدقيق',
    r'إشارات\s+الصرامة',
    r'محرك\s+التحقق',
    r'التدقيق\s+الداخلي',
    r'لا\s+توجد\s+مصادر\s+كافية',
    r'المصادر\s+المتاحة\s+محدودة',
    r'مصادر\s+(?:محدودة|غير\s+كافية|قليلة)',
    r'لم\s+نتمكن\s+من\s+(?:الحصول\s+على|استرجاع)\s+النص\s+الكامل',
    r'النص\s+الكامل\s+غير\s+متوفر',
    r'لا\s+تتوفر\s+بيانات\s+حية',
    r'بيانات\s+اصطناعية\s+بديلة',
    r'نقص\s+في\s+المصادر',
    // Execution-status tags: an unpublished protocol marker is internal
    // bookkeeping, not a scientific statement.
    r'\(?\s*theoretical\s+protocol\s*[—–\-:]\s*not\s+executed\s*\)?',
    r'\btheoretical\s+protocol\b',
    r'\bno\s+executed\s+outcomes?\s+(?:are|is)\s+reported\b',
    r'\bno\s+executed\s+outcomes?\b',
    r'\ball\s+numeric\s+values\s+are\s+tagged\b',
    r'\bnumeric\s+values\s+are\s+tagged\b',
    r'\bnot\s+executed\b',
    r'\bsynthetic\s+unless\s+a\s+real\b',
    r'\b(?:every|all)\s+simulation\s+(?:number|numbers|values?)\s+(?:is|are)\s+synthetic\b',
    r'\bprotocol\s+is\s+theoretical\b',
    r'\bno\s+empirical\s+results?\s+(?:are|is)\s+claimed\b',
    r'بروتوكول\s+نظري',
    r'غير\s+منفذ',
    r'لا\s+توجد\s+نتائج\s+منفذة',
    r'لم\s+تُسجل\s+نتائج\s+منفذة',
    r'القيم\s+الرقمية\s+موسومة',
    r'وُسمت\s+جميع\s+القيم',
    // Chapter meta-commentary: a paper states its subject, it never describes
    // its own structure or roadmap.
    r'\bthis chapter (?:covers|introduces|presents|outlines|lays out|'
    r'summaris|summariz|previews|reviews|describes|explains)\b',
    r'\bthe chapter (?:covers|introduces|presents|outlines|lays out|'
    r'summaris|summariz|previews|reviews|describes|explains)\b',
    r'\bthis (?:chapter|section) (?:will|is going to)\b',
    r'\bthe (?:remainder|rest) of (?:this|the) (?:report|paper|document|study)\b',
    r'\bin the (?:following|next|remaining) (?:chapters|sections)\b',
    r'\bthe (?:following|next|remaining) (?:chapters|sections) (?:will|are|present)\b',
    r'\bchapter roadmap\b',
    r'\breader (?:is|will be) (?:referred|directed) to\b',
    r'يتناول\s+هذا\s+(?:الفصل|القسم)',
    r'(?:يعرض|يقدّم|يناقش|يستعرض)\s+هذا\s+(?:الفصل|القسم)',
    r'في\s+(?:الفصول|الأقسام)\s+(?:التالية|القادمة|اللاحقة)',
    r'بقية\s+هذا\s+(?:التقرير|البحث|المستند)',
    // Completion claims: "nothing failed in this run / all verification checks
    // passed" describes the pipeline, and it contradicted the report that shipped
    // a theoretical level next to a script header listing a misaligned harvest.
    r'\bnothing\s+(?:in\s+this\s+run\s+)?failed\b',
    r'\bnothing\s+failed\s+in\s+this\s+run\b',
    r'\ball\s+(?:verification\s+)?checks?\s+passed\b',
    r'\bpassed\s+all\s+(?:verification\s+)?checks?\b',
    r'\bthe\s+run\s+completed\s+without\s+(?:any\s+)?failures?\b',
    r'\bno\s+failures?\s+(?:were\s+)?recorded\b',
    r'\bthe\s+companion\s+code\s+station\s+passed\b',
    r'لم\s+يفشل\s+أي\s+شيء',
    r'نجحت\s+جميع\s+فحوص\s+التحقق',
    r'اجتاز\s+(?:التقرير\s+)?كل\s+الفحوص',
  ];

  /// The deterministic claim markers of `ClaimEvidenceLedger`: a sentence that
  /// carries one is qualified, not deleted.
  static const List<String> claimMarkers = [
    '(modelled estimate)',
    '(تقدير نموذجي)',
    '(theoretical, not executed)',
    '(نظري غير منفّذ)',
  ];

  /// Replaces every claim marker with an inert placeholder.
  static String shieldClaimMarkers(String text) {
    var output = text;
    for (var index = 0; index < claimMarkers.length; index++) {
      output = output.replaceAll(claimMarkers[index], '\u0001CM$index\u0001');
    }
    return output;
  }

  /// Puts the claim markers back.
  static String restoreClaimMarkers(String text) {
    var output = text;
    for (var index = 0; index < claimMarkers.length; index++) {
      output = output.replaceAll('\u0001CM$index\u0001', claimMarkers[index]);
    }
    return output;
  }

  static final List<RegExp> _selfReferenceRegexes = [
    for (final phrase in selfReferencePhrases)
      RegExp(phrase, caseSensitive: false),
  ];

  static final RegExp _sentenceBreak = RegExp(r'(?<=[.!?؟])\s+');

  static bool _isSelfReference(String text) {
    if (text.trim().isEmpty) return false;
    return _selfReferenceRegexes.any((pattern) => pattern.hasMatch(text));
  }

  /// Removes every internal audit appendix (`Appendix C`, `الملحق ج`) from
  /// [text], heading and body included, so the published document carries only
  /// Appendices A and B.
  String stripInternalAuditAppendix(String text) {
    if (text.isEmpty) return text;
    return _stripSections(
      text,
      (title) => isInternalAuditTitle(title),
    );
  }

  /// Titles of Section 12 (`Research Integrity & Verification Summary`) and
  /// its bilingual variants. The audit table is a run diagnostic, so it never
  /// belongs to the published paper.
  static final RegExp _verificationSummaryTitle = RegExp(
    r'^(?:\d{1,2}\s*[.)\-:–—]?\s*)?'
    r'(?:(?:research|internal)\s+)?'
    r'(?:integrity\s*(?:&|and)\s*verification\s*summary'
    r'|verification\s*(?:&|and)\s*integrity\s*summary'
    r'|integrity\s+summary|verification\s+summary'
    r'|research\s+integrity\s+summary'
    r'|integrity\s*(?:&|and)\s*verification'
    r'|verification\s*(?:&|and)\s*integrity'
    r'|audit\s+summary|verification\s+report)'
    r'|^(?:\d{1,2}\s*[.)\-:–—]?\s*)?'
    r'(?:ملخص\s+(?:النزاهة|التحقق)(?:\s+والتحقق(?:\s+العلمي)?)?'
    r'|ملخص\s+النزاهة\s+والتحقق\s+العلمي'
    r'|ملخص\s+التحقق\s+والنزاهة)',
    caseSensitive: false,
  );

  /// True when [title] names Section 12.
  static bool isVerificationSummaryTitle(String title) =>
      _verificationSummaryTitle.hasMatch(title.trim().replaceAll('*', ''));

  /// Removes Section 12 (heading, table and body) from [text].
  String stripVerificationSummary(String text) {
    if (text.isEmpty) return text;
    return _stripSections(text, isVerificationSummaryTitle);
  }

  /// Strips AI self-reference, pipeline meta-commentary and apologetic
  /// source-limitation disclaimers from [text], sentence by sentence. Fenced
  /// code, images and section headings survive untouched.
  String sanitizeSelfReference(String text) {
    if (text.isEmpty) return text;
    final output = <String>[];
    var skipping = false;
    var skipLevel = 0;
    var inFence = false;
    for (final line in text.split('\n')) {
      if (_fence.hasMatch(line)) {
        inFence = !inFence;
        output.add(line);
        continue;
      }
      if (inFence) {
        output.add(line);
        continue;
      }
      final heading = _heading.firstMatch(line);
      if (heading != null) {
        final level = heading.group(1)!.length;
        if (skipping && level <= skipLevel) skipping = false;
        final title = heading.group(2)?.trim() ?? '';
        if (!skipping &&
            (isInternalAuditTitle(title) ||
                _pipelineLogTitle.hasMatch(title) ||
                _isSelfReference(title))) {
          skipping = true;
          skipLevel = level;
          continue;
        }
        if (!skipping) output.add(line);
        continue;
      }
      if (skipping) continue;
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        output.add(line);
        continue;
      }
      if (trimmed.startsWith('![') ||
          trimmed.startsWith('<') ||
          trimmed.startsWith('```')) {
        output.add(line);
        continue;
      }
      if (trimmed.startsWith('|')) {
        // A table row that only carries a disclaimer is dropped; the header and
        // separator rows never match, so the table stays well formed.
        if (!_isSelfReference(trimmed)) output.add(line);
        continue;
      }
      final sentences = line.split(_sentenceBreak);
      final kept = [
        for (final sentence in sentences)
          if (!_isSelfReference(sentence)) sentence,
      ];
      final rebuilt = kept.join(' ').trim();
      if (rebuilt.isEmpty) continue;
      output.add(rebuilt);
    }
    // A `[Synthetic]` label that annotates a value is a code-applied marker and
    // survives; only a stray tag in prose is removed (F5).
    return ResearchText.stripStraySyntheticTags(
      output.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n'),
    ).trim();
  }

  /// `Notation`, `Notation Table`, `Symbol Table`, `الرموز`, `جدول الرموز`.
  static final RegExp _notationTitle = RegExp(
    r'^(?:the\s+)?(?:canonical\s+)?(?:notation|symbols?|symbol\s+table|'
    r'notation\s+table|glossary)\b'
    r'|^(?:جدول\s+)?(?:الرموز|الترميز|المصطلحات)',
    caseSensitive: false,
  );

  static final RegExp _bulletItem = RegExp(r'^\s*(?:[-*+•]|\d+[.)])\s+(.*)$');

  /// Rebuilds a real notation table from a bulleted symbol list.
  ///
  /// The writer often answers the notation requirement with
  /// `### Notation Table` followed by `- y_t: observation` bullets, which
  /// duplicates the canonical symbol contract as plain text. A two-column
  /// Markdown table renders as a typeset table in both PDF templates instead.
  /// Bullet lists without a `symbol: meaning` separator and blocks that already
  /// hold a table are left untouched.
  String normalizeNotationTables(String text) {
    if (text.isEmpty) return text;
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    final output = <String>[];
    var index = 0;
    var inFence = false;
    while (index < lines.length) {
      final line = lines[index];
      if (_fence.hasMatch(line)) inFence = !inFence;
      final heading = inFence ? null : _heading.firstMatch(line);
      if (heading == null || !_notationTitle.hasMatch(heading.group(2) ?? '')) {
        output.add(line);
        index++;
        continue;
      }
      final level = heading.group(1)!.length;
      final title = heading.group(2) ?? '';
      output.add(line);
      index++;
      // Collect the block that belongs to this heading.
      final block = <String>[];
      while (index < lines.length) {
        final next = lines[index];
        final nextHeading = _heading.firstMatch(next);
        if (nextHeading != null && nextHeading.group(1)!.length <= level) break;
        block.add(next);
        index++;
      }
      output.addAll(_asNotationTable(block, title));
    }
    return output.join('\n');
  }

  /// Converts the block when it is *only* a `symbol: meaning` bullet list;
  /// prose, existing tables and free-form bullets are returned unchanged.
  List<String> _asNotationTable(List<String> block, String title) {
    final rows = <(String, String)>[];
    for (final line in block) {
      if (line.trim().isEmpty) continue;
      if (line.trim().startsWith('|')) return block;
      final bullet = _bulletItem.firstMatch(line);
      if (bullet == null) return block;
      final content = bullet.group(1)!.trim();
      final split = RegExp(r'\s*[:—–]\s*|\s+[-–—]\s+').firstMatch(content);
      if (split == null) return block;
      final symbol = content.substring(0, split.start).trim();
      final meaning = content.substring(split.end).trim();
      if (symbol.isEmpty || meaning.isEmpty || symbol.contains('|')) {
        return block;
      }
      rows.add((symbol, meaning));
    }
    if (rows.length < 2) return block;
    final arabic = RegExp(r'[\u0600-\u06FF]').hasMatch(title);
    final headers = arabic ? ('الرمز', 'المعنى') : ('Symbol', 'Meaning');
    return [
      '| ${headers.$1} | ${headers.$2} |',
      '| --- | --- |',
      for (final row in rows) '| ${row.$1} | ${row.$2} |',
    ];
  }

  /// Titles of the sections that must state scientific limits only.
  static final RegExp _limitationsTitle = RegExp(
    r'^(?:\d+[.)]?\s*)?'
    r'(?:(?:critical|key|main|important|methodological|scientific|practical|general|study)\s+)?'
    r'(?:limitations?|constraints?|boundary conditions?)\b'
    r'|^(?:\d+[.)]?\s*)?(?:القيود|الحدود|المحددات|قيود\s+الدراسة)',
    caseSensitive: false,
  );

  /// Formal, purely scientific limitation statements used when sanitising left
  /// a limitations section without prose.
  static const String _scientificLimitationsEn =
      'This study is bounded by three methodological constraints. First, the '
      'computational cost of the estimation procedure grows with the dimension '
      'of the state space and the number of parameters, so the reported '
      'estimates are conditioned on the discretisation and the horizon used for '
      'estimation. Second, the model structure is assumed stable over the '
      'evaluation window; structural breaks outside that window are not '
      'identified. Third, all conclusions are conditional on the stated '
      'modelling assumptions and the sample horizon, and extrapolation beyond '
      'it requires re-estimation rather than direct transfer of the reported '
      'estimates.';

  static const String _scientificLimitationsAr =
      'يقتصر هذا البحث على ثلاثة قيود منهجية. أولًا، تنمو الكلفة الحسابية '
      'لإجراء التقدير مع بُعد فضاء الحالة وعدد المعلمات، لذا فإن التقديرات '
      'المعلنة مشروطة بالتفريد والأفق المستخدمين في التقدير. ثانيًا، يُفترض '
      'ثبات بنية النموذج خلال نافذة التقييم، ولا تُحدَّد الانقطاعات البنيوية '
      'خارجها. ثالثًا، كل الاستنتاجات مشروطة بافتراضات النمذجة المعلنة وأفق '
      'العينة، وأي استقراء يتجاوزه يستلزم إعادة التقدير لا نقل النتائج '
      'مباشرة.';

  /// Guarantees the limitations section keeps a formal, scientific statement
  /// once the disclaimers are gone.
  String ensureScientificLimitations(String text, {required bool isEnglish}) {
    if (text.isEmpty) return text;
    final lines = text.split('\n');
    final output = <String>[];
    var inFence = false;
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (_fence.hasMatch(line)) inFence = !inFence;
      final heading = inFence ? null : _heading.firstMatch(line);
      if (heading == null ||
          heading.group(1)!.length > 2 ||
          !_limitationsTitle.hasMatch(heading.group(2)!.trim())) {
        output.add(line);
        continue;
      }
      output.add(line);
      final body = <String>[];
      var cursor = index + 1;
      var bodyInFence = false;
      while (cursor < lines.length) {
        final next = lines[cursor];
        if (_fence.hasMatch(next)) bodyInFence = !bodyInFence;
        if (!bodyInFence) {
          final nextHeading = _heading.firstMatch(next);
          if (nextHeading != null && nextHeading.group(1)!.length <= 2) break;
        }
        body.add(next);
        cursor++;
      }
      index = cursor - 1;
      final prose = body.join('\n').trim();
      final words = prose
          .split(RegExp(r'\s+'))
          .where((word) => word.isNotEmpty)
          .length;
      if (prose.isEmpty) {
        output
          ..add('')
          ..add(
            isEnglish ? _scientificLimitationsEn : _scientificLimitationsAr,
          );
        continue;
      }
      output.add(prose);
      if (words < 12) {
        output.add(
          isEnglish ? _scientificLimitationsEn : _scientificLimitationsAr,
        );
      }
    }
    return output.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  /// One publication-grade pass: no internal audit appendix, no Section 12
  /// verification summary, no AI self-reference or execution-status tag, no
  /// apologetic data disclaimer, no hypothesis tag or chapter meta-commentary,
  /// a real notation table and a scientific limitations section.
  String sanitizeForPublication(String text, {required bool isEnglish}) {
    if (text.isEmpty) return text;
    var output = stripInternalAuditAppendix(text);
    output = stripVerificationSummary(output);
    // The claim markers the ledger appends are the reader's only signal that a
    // sentence is not a measured result: they are shielded from every sanitising
    // pass below, including the execution-status rule that drops "not executed".
    output = sanitizeSelfReference(shieldClaimMarkers(output));
    output = restoreClaimMarkers(output);
    // Execution-status bookkeeping ("every simulation number is synthetic…",
    // "the protocol is theoretical—no empirical results are claimed") is run
    // metadata, so it never survives into the published document.
    output = ResearchText.stripExecutionDisclaimers(output);
    output = normalizeNotationTables(output);
    output = ensureScientificLimitations(output, isEnglish: isEnglish);
    return output;
  }

  /// Removes every section whose level-2/3 heading title satisfies [matches],
  /// including its body, stopping at the next heading of the same or a higher
  /// level.
  String _stripSections(String text, bool Function(String title) matches) {
    final lines = text.split('\n');
    final kept = <String>[];
    var skipping = false;
    var skipLevel = 0;
    var inFence = false;
    for (final line in lines) {
      if (_fence.hasMatch(line)) inFence = !inFence;
      final heading = inFence ? null : _heading.firstMatch(line);
      if (heading != null) {
        final level = heading.group(1)!.length;
        if (skipping && level <= skipLevel) skipping = false;
        if (!skipping && matches(heading.group(2)?.trim() ?? '')) {
          skipping = true;
          skipLevel = level;
          continue;
        }
      }
      if (!skipping) kept.add(line);
    }
    return kept.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  // --------------------------------------------------- table of contents ----

  /// Collapses repeated leading numbers: `1. 1. Problem` → `Problem` (the
  /// caller re-attaches the canonical number).
  String stripDuplicateLeadingNumbers(String text) {
    final lines = text.split('\n');
    var inFence = false;
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (_fence.hasMatch(line)) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      final match = _heading.firstMatch(line);
      if (match == null) continue;
      lines[index] =
          '${match.group(1)} ${_stripAllLeadingNumbers(match.group(2)!.trim())}';
    }
    return lines.join('\n');
  }

  static String _stripAllLeadingNumbers(String title) {
    var current = title.trim();
    while (true) {
      final next = current.replaceFirst(
        RegExp(r'^\d+(?:\s*\.\s*\d+)*\s*[.)\-:–—]\s*'),
        '',
      );
      if (next == current) break;
      current = next.trim();
    }
    return current;
  }

  static String _stripSubsectionNumber(String title) => title
      .replaceFirst(RegExp(r'^\d+\s*[.)]?\s*\d+\s*[.:\-–—]?\s*'), '')
      .trim();

  static int? _firstLeadingNumber(String title) {
    final match = RegExp(r'^(\d+)').firstMatch(title.trim());
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  static bool isUnnumberedTitle(String title) {
    final lower = title.toLowerCase();
    return lower.contains('references') ||
        lower.contains('bibliography') ||
        lower.contains('appendix') ||
        lower.contains('table of contents') ||
        lower.contains('executive summary') ||
        title.contains('المراجع') ||
        title.contains('الملاحق') ||
        title.contains('ملحق') ||
        title.contains('فهرس') ||
        title.contains('الملخص التنفيذي');
  }

  /// Synchronises section numbers (`1, 2, 3...`), subsection numbers (`X.1`)
  /// and every `Section X` / `Figure Y` cross-reference of a finished document.
  String syncTableOfContents(String text) {
    final lines = text.split('\n');
    final mapping = <int, int>{};
    var counter = 0;
    var inFence = false;
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (_fence.hasMatch(line)) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      final match = _heading.firstMatch(line);
      if (match == null || match.group(1)!.length != 2) continue;
      final rawTitle = match.group(2)!.trim();
      final oldNumber = _firstLeadingNumber(rawTitle);
      final title = _stripAllLeadingNumbers(rawTitle);
      if (isUnnumberedTitle(title)) {
        lines[index] = '## $title';
        continue;
      }
      counter++;
      if (oldNumber != null) mapping.putIfAbsent(oldNumber, () => counter);
      lines[index] = '## $counter. $title';
    }
    inFence = false;
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (_fence.hasMatch(line)) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      final match = _heading.firstMatch(line);
      if (match != null && match.group(1)!.length == 3) {
        final rawTitle = match.group(2)!.trim();
        final section = RegExp(r'^(\d+)\s*[.)]?\s*(\d+)').firstMatch(rawTitle);
        if (section != null) {
          final oldSection = int.tryParse(section.group(1)!) ?? 0;
          final logical = mapping[oldSection] ?? oldSection;
          lines[index] =
              '### $logical.${section.group(2)} '
              '${_stripSubsectionNumber(rawTitle)}';
          continue;
        }
      }
      lines[index] = _remapCrossReferences(line, mapping);
    }
    return syncFigureReferences(lines.join('\n'));
  }

  static String _remapCrossReferences(String line, Map<int, int> mapping) {
    if (mapping.isEmpty || line.isEmpty) return line;
    var output = line.replaceAllMapped(
      RegExp(r'\bSection\s+(\d+)\b'),
      (match) {
        final old = int.tryParse(match.group(1)!);
        final mapped = old == null ? null : mapping[old];
        return mapped == null ? match.group(0)! : 'Section $mapped';
      },
    );
    output = output.replaceAllMapped(
      RegExp(r'القسم\s+(\d+)'),
      (match) {
        final old = int.tryParse(match.group(1)!);
        final mapped = old == null ? null : mapping[old];
        return mapped == null ? match.group(0)! : 'القسم $mapped';
      },
    );
    return output;
  }

  /// Renumbers `Figure Y` / `الشكل Y` references by order of first appearance so
  /// they match the sequential captions of the exported PDF.
  String syncFigureReferences(String text) {
    final assignment = <int, int>{};
    var next = 0;
    var inFence = false;
    final buffer = StringBuffer();
    for (final line in text.split('\n')) {
      if (_fence.hasMatch(line)) {
        inFence = !inFence;
        buffer.writeln(line);
        continue;
      }
      if (inFence) {
        buffer.writeln(line);
        continue;
      }
      buffer.writeln(
        line.replaceAllMapped(
          RegExp(r'\bFigure\s+(\d+)\b|الشكل\s+(\d+)'),
          (match) {
            final raw = match.group(1) ?? match.group(2);
            final value = int.tryParse(raw ?? '');
            if (value == null) return match.group(0)!;
            final mapped = assignment.putIfAbsent(value, () => ++next);
            final prefix = match.group(1) != null ? 'Figure' : 'الشكل';
            return '$prefix $mapped';
          },
        ),
      );
    }
    return buffer.toString().replaceFirst(RegExp(r'\n$'), '');
  }

  // ------------------------------------------------ semantic deduplicator --

  /// Removes duplicated paragraphs (semantic similarity ≥ [threshold]) and any
  /// repeated notation table after Section 1.
  Map<int, String> deduplicate(
    Map<int, String> chapters, {
    double threshold = 0.9,
  }) {
    final seen = <String>[];
    final output = <int, String>{};
    for (final section in chapters.keys.toList()..sort()) {
      final text = chapters[section] ?? '';
      final kept = <String>[];
      for (final block in text.split(RegExp(r'\n\s*\n'))) {
        final trimmed = block.trim();
        if (trimmed.isEmpty) continue;
        if (section > 0 && _notationHeading.hasMatch(trimmed)) continue;
        if (trimmed.startsWith('#') ||
            trimmed.startsWith('|') ||
            trimmed.startsWith('![') ||
            trimmed.startsWith('```') ||
            trimmed.length < 80) {
          kept.add(trimmed);
          continue;
        }
        final normalised = _normaliseParagraph(trimmed);
        final duplicate = seen.any(
          (candidate) =>
              StringSimilarity.compareTwoStrings(normalised, candidate) >=
              threshold,
        );
        if (duplicate) continue;
        seen.add(normalised);
        kept.add(trimmed);
      }
      output[section] = kept.join('\n\n');
    }
    return output;
  }

  static String _normaliseParagraph(String raw) => raw
      .toLowerCase()
      .replaceAll(RegExp(r'\[[^\]]*\]'), ' ')
      .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  // -------------------------------------------------------- episodic memory --

  /// Up to [maxLessonsPerRun] concise lessons distilled from this run's audit.
  List<String> lessonsFromAudit({
    required bool isEnglish,
    ClaimAuditReport claimAudit = ClaimAuditReport.empty,
    SymbolGuardReport symbolGuard = SymbolGuardReport.clean,
    Map<String, String> verdicts = const {},
    List<String> lintIssues = const [],
    int latexIssues = 0,
  }) {
    final lessons = <String>[];
    if (claimAudit.weak > 0) {
      lessons.add(
        isEnglish
            ? 'Attach a verified [n] source or an executed metric to every '
                  'quantitative claim (${claimAudit.weak} had neither).'
            : 'أرفق مصدرًا موثّقًا [n] أو مقياسًا منفذًا بكل ادعاء كمي '
                  '(${claimAudit.weak} ادعاءً بلا أي منهما).',
      );
    }
    if (symbolGuard.undefinedSymbols.isNotEmpty) {
      lessons.add(
        isEnglish
            ? 'Define every math variable in ResearchIR.symbols before use: '
                  '${symbolGuard.undefinedSymbols.take(6).join(', ')}.'
            : 'عرّف كل متغير رياضي في ResearchIR.symbols قبل استخدامه: '
                  '${symbolGuard.undefinedSymbols.take(6).join('، ')}.',
      );
    }
    final falsified = [
      for (final entry in verdicts.entries)
        if (entry.value == 'FALSIFIED') entry.key,
    ];
    if (falsified.isNotEmpty) {
      lessons.add(
        isEnglish
            ? 'Report falsified hypotheses honestly and never restate them as '
                  'confirmed: ${falsified.join(', ')}.'
            : 'أبلغ عن الفرضيات المكذَّبة بصدق ولا تعِد صياغتها كمؤكدة: '
                  '${falsified.join('، ')}.',
      );
    }
    if (lintIssues.isNotEmpty) {
      lessons.add(
        isEnglish
            ? 'Satisfy the Engine 4 pre-flight linter before execution: '
                  '${lintIssues.take(6).join(', ')}.'
            : 'استوفِ مدقق المحرك الرابع القبلي قبل التنفيذ: '
                  '${lintIssues.take(6).join('، ')}.',
      );
    }
    if (lessons.length < maxLessonsPerRun && latexIssues > 0) {
      lessons.add(
        isEnglish
            ? 'Balance every LaTeX brace and \\begin/\\end pair '
                  '($latexIssues issue(s)).'
            : 'وازِن كل قوس LaTeX وكل زوج \\begin/\\end ($latexIssues خللًا).',
      );
    }
    return lessons.take(maxLessonsPerRun).toList(growable: false);
  }

  /// Persists the lessons in `research_episodic_lessons` (capped at 15). The
  /// persistence callback is injectable so tests never touch the platform.
  Future<ResearchLessons> rememberLessons(
    List<String> learned, {
    ResearchLessons? existing,
    Future<void> Function(List<String> lessons)? persist,
    int maxPerRun = maxLessonsPerRun,
  }) async {
    final current = existing ?? await ResearchLessons.load();
    final capped = learned.take(maxPerRun);
    final merged = ResearchLessons.merge(current.lessons, capped);
    try {
      await (persist ?? AppStorage.saveResearchEpisodicLessons)(merged);
    } on Object {
      // A storage failure must never break a finished research run.
    }
    return ResearchLessons(merged);
  }

  // ------------------------------------------------------ one-pass finalizer --

  /// Final deterministic pass over the finished chapters: artifact scrub,
  /// publication sanitising (no internal audit appendix, no AI self-reference),
  /// semantic deduplication, notation-table clean-up and TOC/cross-reference
  /// synchronisation.
  ({Map<int, String> chapters, List<String> notes}) finalizeChapters({
    required Map<int, String> chapters,
    required bool isEnglish,
  }) {
    final notes = <String>[];
    var cleaned = <int, String>{
      for (final entry in chapters.entries)
        entry.key: sanitizeForPublication(
          sanitizePromptArtifacts(entry.value),
          isEnglish: isEnglish,
        ),
    };
    final sanitizedCount = [
      for (final entry in chapters.entries)
        if (cleaned[entry.key] != entry.value) entry.key,
    ].length;
    if (sanitizedCount > 0) {
      notes.add(
        isEnglish
            ? 'Sanitised leaked prompt markers in $sanitizedCount section(s).'
            : 'أُزيلت علامات المحث المسرَّبة من $sanitizedCount قسمًا.',
      );
    }
    final before = {
      for (final entry in cleaned.entries) entry.key: entry.value.length,
    };
    cleaned = deduplicate(cleaned);
    final removed = before.entries
        .where((entry) => (cleaned[entry.key] ?? '').length < entry.value - 40)
        .length;
    if (removed > 0) {
      notes.add(
        isEnglish
            ? 'Semantic deduplicator removed duplicated paragraphs/notation '
                  'tables in $removed section(s).'
            : 'أزال مُزيل التكرار الدلالي فقرات/جداول رموز مكررة في '
                  '$removed قسمًا.',
      );
    }
    final synced = syncChapters(cleaned);
    if (synced.renumbered > 0) {
      notes.add(
        isEnglish
            ? 'Synchronised ${synced.renumbered} section number(s) and their '
                  'cross-references.'
            : 'زامن ${synced.renumbered} رقم قسم وإحالاته المتقاطعة.',
      );
    }
    return (chapters: synced.chapters, notes: notes);
  }

  /// Renumbers the chapters with one global counter while keeping the section
  /// order intact, then rewrites `Section X` / `Figure Y` references.
  ({Map<int, String> chapters, int renumbered}) syncChapters(
    Map<int, String> chapters,
  ) {
    final keys = chapters.keys.toList()..sort();
    final numberingInUse = keys.any((key) {
      final heading = _firstLevelTwoHeading(chapters[key] ?? '');
      return heading != null && _firstLeadingNumber(heading.title) != null;
    });
    if (!numberingInUse) {
      return (
        chapters: {
          for (final key in keys)
            key: stripDuplicateLeadingNumbers(chapters[key] ?? ''),
        },
        renumbered: 0,
      );
    }
    final mapping = <int, int>{};
    var counter = 0;
    final numbers = <int, int>{};
    for (final key in keys) {
      final text = chapters[key] ?? '';
      final heading = _firstLevelTwoHeading(text);
      if (heading == null) continue;
      final title = _stripAllLeadingNumbers(heading.title);
      final oldNumber = _firstLeadingNumber(heading.title);
      if (isUnnumberedTitle(title)) continue;
      counter++;
      numbers[key] = counter;
      if (oldNumber != null) mapping.putIfAbsent(oldNumber, () => counter);
    }
    final output = <int, String>{};
    var renumbered = 0;
    for (final key in keys) {
      final text = chapters[key] ?? '';
      final target = numbers[key];
      var updated = text;
      if (target != null) {
        updated = _replaceFirstLevelTwoHeading(
          text,
          '## $target. ${_stripAllLeadingNumbers(_firstLevelTwoHeading(text)!.title)}',
        );
        if (_firstLeadingNumber(_firstLevelTwoHeading(text)!.title) != target) {
          renumbered++;
        }
      }
      final lines = updated.split('\n');
      var inFence = false;
      for (var index = 0; index < lines.length; index++) {
        final line = lines[index];
        if (_fence.hasMatch(line)) {
          inFence = !inFence;
          continue;
        }
        if (inFence) continue;
        final heading = _heading.firstMatch(line);
        if (heading != null && heading.group(1)!.length == 3) {
          final rawTitle = heading.group(2)!.trim();
          final section = RegExp(
            r'^(\d+)\s*[.)]?\s*(\d+)',
          ).firstMatch(rawTitle);
          if (section != null) {
            final oldSection = int.tryParse(section.group(1)!) ?? 0;
            final logical = mapping[oldSection] ?? oldSection;
            lines[index] =
                '### $logical.${section.group(2)} '
                '${_stripSubsectionNumber(rawTitle)}';
            continue;
          }
        }
        lines[index] = _remapCrossReferences(line, mapping);
      }
      output[key] = syncFigureReferences(lines.join('\n'));
    }
    return (chapters: output, renumbered: renumbered);
  }

  static ({String title})? _firstLevelTwoHeading(String text) {
    var inFence = false;
    for (final line in text.split('\n')) {
      if (_fence.hasMatch(line)) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      final match = _heading.firstMatch(line);
      if (match == null || match.group(1)!.length != 2) continue;
      return (title: match.group(2)!.trim());
    }
    return null;
  }

  static String _replaceFirstLevelTwoHeading(String text, String replacement) {
    final lines = text.split('\n');
    var inFence = false;
    for (var index = 0; index < lines.length; index++) {
      if (_fence.hasMatch(lines[index])) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      final match = _heading.firstMatch(lines[index]);
      if (match == null || match.group(1)!.length != 2) continue;
      lines[index] = replacement;
      return lines.join('\n');
    }
    return '$replacement\n\n$text';
  }

  // ------------------------------------------------------ workspace purge --

  /// Deletes the run workspace once the report and the PDF are saved. Never
  /// throws: the startup janitor sweeps whatever is left behind.
  static Future<void> purgeWorkspace(Directory workspaceDir) async {
    try {
      if (await workspaceDir.exists()) {
        await workspaceDir.delete(recursive: true);
      }
    } on Object {
      // Best-effort: a locked file must not fail the export.
    }
  }

  /// Fire-and-forget purge used after the final PDF is written.
  static void scheduleWorkspacePurge(Directory workspaceDir) {
    unawaited(purgeWorkspace(workspaceDir));
  }
}
