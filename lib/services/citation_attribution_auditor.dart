import '../models/research_evidence_drawer.dart';

/// One citation whose sentence shares almost no vocabulary with the source it
/// points at — the only failure mode the deterministic compiler cannot see,
/// because the number itself is in range.
class WeakAttribution {
  const WeakAttribution({
    required this.chapter,
    required this.source,
    required this.score,
    required this.sentence,
  });

  /// 1-based section number.
  final int chapter;

  /// Citation number as printed, inside `[1]..[N]`.
  final int source;

  /// Share of the sentence's content words found in the source text.
  final double score;

  final String sentence;
}

class AttributionReport {
  const AttributionReport({
    this.strong = 0,
    this.weak = 0,
    this.unchecked = 0,
    this.samples = const [],
  });

  final int strong;
  final int weak;
  final int unchecked;
  final List<WeakAttribution> samples;

  int get total => strong + weak + unchecked;

  /// A tenth of the citations may be borderline before the gate complains;
  /// anything above that is a rewrite, not a review note.
  bool get passes => total == 0 || weak / total <= 0.1;

  String get status => passes ? 'PASS' : 'WARN';

  String summary({required bool isEnglish}) => isEnglish
      ? '$strong strong, $weak weak, $unchecked unjudged of $total citations'
      : '$strong قوي، $weak ضعيف، $unchecked غير محكوم من $total استشهاد';

  /// The diagnostic rows of the internal audit (never printed in the PDF).
  List<String> detailLines({required bool isEnglish}) => [
    for (final sample in samples)
      isEnglish
          ? '[Weak Attribution] Section ${sample.chapter} · [${sample.source}] '
                'lexical overlap ${(sample.score * 100).round()}% — '
                '${_clip(sample.sentence)}'
          : '[Weak Attribution] القسم ${sample.chapter} · [${sample.source}] '
                'تقاطع لفظي ${(sample.score * 100).round()}% — '
                '${_clip(sample.sentence)}',
  ];

  static String _clip(String text) {
    final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return flat.length <= 150 ? flat : '${flat.substring(0, 149)}…';
  }
}

/// Flags sentences whose citation cannot be supported by its source.
///
/// The comparison is lexical and fully deterministic: the content words of the
/// sentence are matched against the title and abstract already stored in the
/// evidence drawer, so no model request is spent and the result is reproducible
/// for the same report.
class CitationAttributionAuditor {
  const CitationAttributionAuditor();

  static const String weakTag = '[Weak Attribution]';

  /// Below this share of matched content words the citation is treated as
  /// unsupported: it is not a paraphrase, it is a different claim.
  static const double weakThreshold = 0.16;

  static final RegExp _citation = RegExp(r'\[(\d+)\](?!\()');
  static final RegExp _word = RegExp(
    r'[\u0621-\u064A\u0660-\u0669]+|[A-Za-z][A-Za-z0-9\u0300-\u036F]*',
  );
  static final RegExp _diacritics = RegExp(r'[\u064B-\u0652\u0670]');
  static final RegExp _sentenceBreak = RegExp(r'[.!?؟।\n]');

  static const Set<String> _stopWords = {
    // Arabic function words, already normalized by `_normalizeToken`.
    'في', 'من', 'علي', 'الي', 'عن', 'مع', 'هذا', 'هذه', 'ذلك', 'تلك',
    'التي', 'الذي', 'كان', 'كانت', 'قد', 'ما', 'لا', 'او', 'ثم', 'بين',
    'كل', 'بعض', 'حتي', 'كما', 'بل', 'وهو', 'وهي', 'به', 'له', 'انه',
    'بعد', 'قبل', 'خلال', 'وفق', 'حيث', 'لكن', 'ايضا', 'غير', 'دون',
    'عند', 'ضمن', 'اذ', 'اي', 'هو', 'هي', 'هم', 'نحن', 'انت', 'ان',
    'و', 'ف', 'ب', 'ل', 'ك', 'اذا', 'كي', 'سوف', 'ليس',
    // English function words.
    'the', 'and', 'for', 'with', 'that', 'this', 'these', 'those', 'from',
    'are', 'was', 'were', 'has', 'have', 'had', 'been', 'being', 'not',
    'but', 'its', 'our', 'their', 'which', 'such', 'into', 'than', 'then',
    'also', 'more', 'most', 'can', 'may', 'might', 'will', 'would',
    'should', 'they', 'there', 'where', 'when', 'what', 'while', 'about',
    'between', 'across', 'using', 'used', 'use', 'based', 'however',
    'therefore', 'thus', 'both', 'each', 'other', 'same', 'only', 'very',
  };

  /// Rewrites [chapters] (0-based index → text) so every unsupported citation
  /// carries [weakTag], and returns the audit summary.
  ({Map<int, String> chapters, AttributionReport report}) audit({
    required Map<int, String> chapters,
    required List<ResearchEvidenceCard> cards,
    required bool isEnglish,
  }) {
    final vocabulary = <int, Set<String>>{};
    for (final card in cards) {
      final source = _sourceText(card);
      if (source.isEmpty) continue;
      final tokens = _contentTokens(source);
      if (tokens.isEmpty) continue;
      vocabulary[card.number] = tokens;
    }
    final tally = _Tally();
    final audited = <int, String>{};
    final indices = chapters.keys.toList()..sort();
    for (final index in indices) {
      audited[index] = _auditChapter(
        index: index,
        text: chapters[index] ?? '',
        vocabulary: vocabulary,
        tally: tally,
      );
    }
    return (
      chapters: audited,
      report: AttributionReport(
        strong: tally.strong,
        weak: tally.weak,
        unchecked: tally.unchecked,
        samples: tally.samples,
      ),
    );
  }

  String _auditChapter({
    required int index,
    required String text,
    required Map<int, Set<String>> vocabulary,
    required _Tally tally,
  }) {
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    var inFence = false;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.trimLeft().startsWith('```')) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      // Table rows are numeric data, not prose claims.
      if (line.trimLeft().startsWith('|')) continue;
      lines[i] = _auditLine(
        line,
        chapter: index + 1,
        vocabulary: vocabulary,
        tally: tally,
      );
    }
    return lines.join('\n');
  }

  String _auditLine(
    String line, {
    required int chapter,
    required Map<int, Set<String>> vocabulary,
    required _Tally tally,
  }) {
    if (!_citation.hasMatch(line)) return line;
    final output = StringBuffer();
    final judged = <int>{};
    var cursor = 0;
    for (final match in _citation.allMatches(line)) {
      output.write(line.substring(cursor, match.end));
      cursor = match.end;
      if (line.startsWith(weakTag, cursor)) continue;
      final source = int.tryParse(match.group(1)!);
      if (source == null || source < 1) continue;
      final reference = vocabulary[source];
      final start = _sentenceStart(line, match.start);
      final end = _sentenceEnd(line, match.end);
      if (!judged.add(start)) continue;
      final sentence = line.substring(start, end);
      if (reference == null || reference.length < 8) {
        tally.unchecked++;
        continue;
      }
      final score = _overlap(sentence, reference);
      if (score >= weakThreshold) {
        tally.strong++;
        continue;
      }
      tally.weak++;
      tally.samples.add(
        WeakAttribution(
          chapter: chapter,
          source: source,
          score: score,
          sentence: sentence,
        ),
      );
    }
    output.write(line.substring(cursor));
    return output.toString();
  }

  static int _sentenceStart(String line, int offset) {
    for (var i = offset - 1; i >= 0; i--) {
      if (_sentenceBreak.hasMatch(line[i])) return i + 1;
    }
    return 0;
  }

  static int _sentenceEnd(String line, int offset) {
    for (var i = offset; i < line.length; i++) {
      if (_sentenceBreak.hasMatch(line[i])) return i;
    }
    return line.length;
  }

  static double _overlap(String sentence, Set<String> reference) {
    final tokens = _contentTokens(sentence);
    if (tokens.isEmpty) return 1;
    var hits = 0;
    for (final token in tokens) {
      if (reference.contains(token)) hits++;
    }
    return hits / tokens.length;
  }

  static Set<String> _contentTokens(String text) {
    final tokens = <String>{};
    for (final match in _word.allMatches(text)) {
      final token = _normalizeToken(match.group(0)!);
      if (token == null || token.length < 3) continue;
      if (_stopWords.contains(token)) continue;
      tokens.add(token);
    }
    return tokens;
  }

  static String? _normalizeToken(String raw) {
    var token = raw.toLowerCase().replaceAll('\u0640', '');
    token = token.replaceAll(_diacritics, '');
    token = token
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه');
    for (final prefix in const ['وال', 'بال', 'كال', 'فال', 'لل', 'ال']) {
      if (token.length > prefix.length + 2 && token.startsWith(prefix)) {
        token = token.substring(prefix.length);
        break;
      }
    }
    for (final suffix in const ['ات', 'ون', 'ين', 'يه', 'ها', 'هم', 's']) {
      if (token.length > suffix.length + 2 && token.endsWith(suffix)) {
        token = token.substring(0, token.length - suffix.length);
        break;
      }
    }
    return token.isEmpty ? null : token;
  }

  static String _sourceText(ResearchEvidenceCard card) {
    final abstract = (card.abstractText ?? '').trim();
    final excerpt = (card.excerpt ?? '').trim();
    final body = abstract.isNotEmpty
        ? abstract
        : (excerpt.isNotEmpty ? excerpt : '');
    final joined = '${card.title} $body'.trim();
    return joined.length <= 2400 ? joined : joined.substring(0, 2400);
  }
}

class _Tally {
  int strong = 0;
  int weak = 0;
  int unchecked = 0;
  final List<WeakAttribution> samples = [];
}
