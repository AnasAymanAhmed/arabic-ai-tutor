import 'dart:math' as math;

import 'package:string_similarity/string_similarity.dart';

import 'research_fulltext_harvester.dart';

/// One ranked paragraph of a harvested full text.
class DossierChunk {
  const DossierChunk({
    required this.id,
    required this.channel,
    required this.source,
    required this.text,
    required this.score,
    this.url,
    this.flags = const [],
  });

  final int id;
  final String channel;
  final String source;
  final String text;
  final double score;
  final String? url;

  /// What earned the boost: `quantitative`, `equation`, `comparative`.
  final List<String> flags;

  int get words => text
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .length;

  Map<String, dynamic> toJson() => {
    'id': id,
    'channel': channel,
    'source': source,
    'url': url,
    'score': double.parse(score.toStringAsFixed(4)),
    'words': words,
    'flags': flags,
    'text': text,
  };

  factory DossierChunk.fromJson(Map value) => DossierChunk(
    id: value['id'] as int? ?? 0,
    channel: value['channel'] as String? ?? '',
    source: value['source'] as String? ?? '',
    text: value['text'] as String? ?? '',
    score: (value['score'] as num?)?.toDouble() ?? 0,
    url: value['url'] as String?,
    flags:
        (value['flags'] as List?)?.whereType<String>().toList(growable: false) ??
        const [],
  );
}

/// The `evidence_dossier.json` payload: the top-ranked paragraphs of every
/// harvested full text, ready to be injected into the synthesis prompts.
class EvidenceDossier {
  const EvidenceDossier({
    required this.topic,
    this.queries = const [],
    this.chunks = const [],
    this.paragraphs = 0,
    this.wordsScanned = 0,
    this.documents = 0,
    this.wordsStored = 0,
    this.channels = const [],
    this.errors = const [],
  });

  static const EvidenceDossier empty = EvidenceDossier(topic: '');

  final String topic;
  final List<String> queries;
  final List<DossierChunk> chunks;

  /// Paragraphs segmented before ranking.
  final int paragraphs;

  /// Words read from the harvested corpus.
  final int wordsScanned;

  /// Documents harvested / words that reached `raw_papers/`.
  final int documents;
  final int wordsStored;
  final List<String> channels;
  final List<String> errors;

  bool get isEmpty => chunks.isEmpty;

  int get words => chunks.fold(0, (total, chunk) => total + chunk.words);

  String get summary =>
      '${chunks.length} مقطعًا عالي الصلة من '
      '$paragraphs فقرة ($wordsScanned كلمة مفحوصة، '
      '$wordsStored كلمة محفوظة على القرص)';

  Map<String, dynamic> toJson() => {
    'topic': topic,
    'queries': queries,
    'documents': documents,
    'paragraphs': paragraphs,
    'wordsScanned': wordsScanned,
    'wordsStored': wordsStored,
    'channels': channels,
    'errors': errors,
    'chunks': [for (final chunk in chunks) chunk.toJson()],
  };

  factory EvidenceDossier.fromJson(Map value) => EvidenceDossier(
    topic: value['topic'] as String? ?? '',
    queries:
        (value['queries'] as List?)?.whereType<String>().toList() ?? const [],
    chunks: [
      for (final chunk in (value['chunks'] as List?) ?? const [])
        if (chunk is Map) DossierChunk.fromJson(chunk),
    ],
    paragraphs: value['paragraphs'] as int? ?? 0,
    wordsScanned: value['wordsScanned'] as int? ?? 0,
    documents: value['documents'] as int? ?? 0,
    wordsStored: value['wordsStored'] as int? ?? 0,
    channels:
        (value['channels'] as List?)?.whereType<String>().toList() ?? const [],
    errors: (value['errors'] as List?)?.whereType<String>().toList() ?? const [],
  );

  /// Prompt block handed to the academic stages. Citations stay attached to the
  /// exact harvest source so the writer can ground each claim.
  String toPromptBlock({
    bool isEnglish = true,
    int maxChunks = 12,
    int maxCharsPerChunk = 1100,
  }) {
    if (isEmpty) return '';
    final selected = chunks.take(maxChunks).toList(growable: false);
    final buffer = StringBuffer()
      ..writeln(
        isEnglish
            ? 'FULL-TEXT HARVEST DOSSIER — ${chunks.length} locally ranked '
                  'paragraphs from 10 open sources (${channels.join(', ')}). '
                  'Quote the numbers and findings below instead of inventing '
                  'them; name the harvest source inline when you use it.'
            : 'درج الأدلة من النصوص الكاملة — ${chunks.length} فقرة مرتّبة محليًا '
                  'من 10 مصادر مفتوحة (${channels.join('، ')}). اقتبس الأرقام '
                  'والنتائج أدناه بدل اختلاقها، واذكر مصدر الحصاد عند استخدامه.',
      );
    for (final chunk in selected) {
      final body = _clip(chunk.text, maxCharsPerChunk);
      buffer
        ..writeln()
        ..writeln('[H${chunk.id}] ${chunk.source}'
            '${chunk.flags.isEmpty ? '' : ' (${chunk.flags.join('/')})'}')
        ..writeln(body);
    }
    return buffer.toString().trimRight();
  }

  static String _clip(String text, int limit) {
    final trimmed = text.trim();
    if (trimmed.length <= limit) return trimmed;
    final cut = trimmed.lastIndexOf(' ', limit);
    return '${trimmed.substring(0, cut > limit ~/ 2 ? cut : limit).trimRight()}…';
  }
}

/// Local quantitative + structural paragraph ranker.
///
/// Retrieval cost stays at zero tokens: the harvested corpus is segmented into
/// 200–350 word paragraphs, scored with BM25 plus a similarity term, then
/// boosted for quantitative evidence (`%`, RMSE, `p <`, R²), equations
/// (`=`, `\sum`, `\int`) and comparative findings (`outperforms`, `limitation`).
/// Paragraphs matched by the negative domain filter (clinical or off-topic
/// vocabulary) are dropped outright, and only [topChunks] survive.
class EvidenceRanker {
  const EvidenceRanker();

  static const int minParagraphWords = 200;
  static const int maxParagraphWords = 350;
  static const int minUsableWords = 80;
  static const int topChunks = 35;

  static const double _k1 = 1.5;
  static const double _b = 0.75;

  /// Out-of-domain vocabulary that disqualifies a paragraph no matter how well
  /// it scores lexically.
  static const List<String> negativeTerms = [
    'intravenous',
    'nursing',
    'salmon',
    'fishery',
    'asteroid',
    'cratering',
  ];

  static const Set<String> _stopWords = {
    'the', 'and', 'for', 'with', 'that', 'this', 'these', 'those', 'from',
    'were', 'was', 'are', 'has', 'have', 'had', 'not', 'but', 'its', 'their',
    'they', 'them', 'than', 'then', 'when', 'which', 'while', 'into', 'such',
    'also', 'can', 'may', 'more', 'most', 'using', 'used', 'use', 'one', 'two',
    'our', 'you', 'your', 'all', 'any', 'each', 'per', 'via', 'been', 'both',
    'about', 'over', 'under', 'between', 'shows', 'show', 'shown', 'based',
  };

  static final RegExp _quantitative = RegExp(
    r'(\d+(?:\.\d+)?\s?%)|(rmse|mae|mase|crps|elpd|r\^?2|r²)|\bp\s*[<>]\s*0?\.\d+|'
    r'(confidence interval|standard error|coverage|significan)',
    caseSensitive: false,
  );
  static final RegExp _equation = RegExp(r'=|\\(sum|int|prod)|∑|∫|∂|∇|\btheta\b|\bmu\b');
  static final RegExp _comparative = RegExp(
    r'outperform|outperforms|limitation|limitations|whereas|in contrast|'
    r'challenge|contrary|fails? to|trade-?off',
    caseSensitive: false,
  );
  static final RegExp _numericToken = RegExp(r'^[\d.,]+$');

  EvidenceDossier rank({
    required String topic,
    required List<String> queries,
    required List<HarvestedDocument> documents,
    int top = topChunks,
  }) {
    final paragraphs = <_ScoredParagraph>[];
    var segmentedCount = 0;
    var wordsScanned = 0;
    for (final document in documents) {
      for (final text in segmentIntoParagraphs(document.text)) {
        final words = _words(text);
        if (words.length < minUsableWords) continue;
        segmentedCount++;
        wordsScanned += words.length;
        final lower = text.toLowerCase();
        if (negativeTerms.any(lower.contains)) continue;
        paragraphs.add(
          _ScoredParagraph(
            document: document,
            text: text,
            tokens: _tokenize(text),
            words: words.length,
          ),
        );
      }
    }
    if (paragraphs.isEmpty) {
      return EvidenceDossier(
        topic: topic,
        queries: queries,
        documents: documents.length,
        wordsScanned: wordsScanned,
      );
    }

    final queryText = [topic, ...queries].join(' ');
    final queryTokens = _tokenize(queryText).toSet();
    final corpusTokens = <String, int>{};
    var totalLength = 0;
    for (final paragraph in paragraphs) {
      totalLength += paragraph.tokens.length;
      for (final token in paragraph.tokens.toSet()) {
        corpusTokens[token] = (corpusTokens[token] ?? 0) + 1;
      }
    }
    final averageLength = totalLength / paragraphs.length;
    final neighbours = <String, double?>{};
    for (final paragraph in paragraphs) {
      paragraph.score = _bm25(
        paragraph.tokens,
        queryTokens,
        corpusTokens,
        paragraphs.length,
        averageLength,
      );
      paragraph.score += 1.4 * _similarity(queryText, paragraph.text, neighbours);
      paragraph.flags = _boosts(paragraph);
      paragraph.score += 0.28 * paragraph.flags.length;
    }

    paragraphs.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return (b.document.year ?? 0).compareTo(a.document.year ?? 0);
    });

    final selected = <_ScoredParagraph>[];
    for (final paragraph in paragraphs) {
      if (selected.length >= top) break;
      final duplicate = selected.any(
        (kept) => _jaccard(kept.tokens.toSet(), paragraph.tokens.toSet()) > 0.75,
      );
      if (duplicate) continue;
      selected.add(paragraph);
    }

    return EvidenceDossier(
      topic: topic,
      queries: queries,
      documents: documents.length,
      paragraphs: segmentedCount,
      wordsScanned: wordsScanned,
      channels: <String>{
        for (final document in documents)
          if (document.channel.isNotEmpty) document.channel,
      }.toList(growable: false),
      chunks: [
        for (var index = 0; index < selected.length; index++)
          DossierChunk(
            id: index + 1,
            channel: selected[index].document.channel,
            source: selected[index].document.source,
            url: selected[index].document.url,
            text: selected[index].text,
            score: selected[index].score,
            flags: selected[index].flags,
          ),
      ],
    );
  }

  double _bm25(
    List<String> tokens,
    Set<String> queryTokens,
    Map<String, int> corpusTokens,
    int corpusSize,
    double averageLength,
  ) {
    if (tokens.isEmpty || queryTokens.isEmpty) return 0;
    final frequencies = <String, int>{};
    for (final token in tokens) {
      if (!queryTokens.contains(token)) continue;
      frequencies[token] = (frequencies[token] ?? 0) + 1;
    }
    var score = 0.0;
    for (final entry in frequencies.entries) {
      final df = corpusTokens[entry.key] ?? 0;
      final idf = math.log(1 + (corpusSize - df + 0.5) / (df + 0.5));
      final tf = entry.value.toDouble();
      final denominator =
          tf + _k1 * (1 - _b + _b * tokens.length / averageLength);
      score += idf * tf * (_k1 + 1) / denominator;
    }
    final numeric = tokens.where(_numericToken.hasMatch).length / tokens.length;
    return score + 0.8 * numeric;
  }

  /// `string_similarity` is O(n²) per pair, so each paragraph is compared with
  /// a clipped head of the query string and memoised by text hash.
  double _similarity(
    String query,
    String text,
    Map<String, double?> cache,
  ) {
    final key = text.hashCode.toString();
    final cached = cache[key];
    if (cached != null) return cached;
    final value = StringSimilarity.compareTwoStrings(
      query.toLowerCase(),
      text.toLowerCase().substring(0, math.min(600, text.length)),
    );
    cache[key] = value;
    return value;
  }

  List<String> _boosts(_ScoredParagraph paragraph) => [
    if (_quantitative.hasMatch(paragraph.text)) 'quantitative',
    if (_equation.hasMatch(paragraph.text)) 'equation',
    if (_comparative.hasMatch(paragraph.text)) 'comparative',
  ];

  /// Splits a document into 200–350 word paragraphs, never breaking a sentence
  /// when it fits.
  static List<String> segmentIntoParagraphs(String text) {
    final cleaned = text.replaceAll('\r\n', '\n').trim();
    if (cleaned.isEmpty) return const [];
    final buffer = StringBuffer();
    var bufferWords = 0;
    final paragraphs = <String>[];
    for (final sentence in _sentences(cleaned)) {
      final words = _words(sentence).length;
      if (words == 0) continue;
      if (words > maxParagraphWords) {
        if (bufferWords > 0) {
          paragraphs.add(buffer.toString().trim());
          buffer.clear();
          bufferWords = 0;
        }
        paragraphs.addAll(_split(sentence));
        continue;
      }
      if (bufferWords + words > maxParagraphWords && bufferWords > 0) {
        paragraphs.add(buffer.toString().trim());
        buffer.clear();
        bufferWords = 0;
      }
      if (buffer.isNotEmpty) buffer.write(' ');
      buffer.write(sentence.trim());
      bufferWords += words;
      if (bufferWords >= minParagraphWords) {
        paragraphs.add(buffer.toString().trim());
        buffer.clear();
        bufferWords = 0;
      }
    }
    if (bufferWords > 0) {
      final tail = buffer.toString().trim();
      if (tail.isNotEmpty) {
        if (paragraphs.isNotEmpty && bufferWords < minUsableWords) {
          paragraphs[paragraphs.length - 1] = '${paragraphs.last} $tail';
        } else {
          paragraphs.add(tail);
        }
      }
    }
    return paragraphs.where((item) => item.isNotEmpty).toList(growable: false);
  }

  static List<String> _split(String sentence) {
    final words = _words(sentence);
    final chunks = <String>[];
    for (var start = 0; start < words.length; start += maxParagraphWords) {
      final end = math.min(start + maxParagraphWords, words.length);
      chunks.add(words.sublist(start, end).join(' '));
    }
    return chunks;
  }

  static List<String> _sentences(String text) => text
      .split(RegExp(r'(?<=[.!?؟])\s+|\n{2,}'))
      .map((sentence) => sentence.replaceAll(RegExp(r'\s+'), ' ').trim())
      .where((sentence) => sentence.isNotEmpty)
      .toList(growable: false);

  static List<String> _words(String text) => text
      .split(RegExp(r'\s+'))
      .where((word) => word.trim().isNotEmpty)
      .toList(growable: false);

  static List<String> _tokenize(String text) => [
    for (final raw in text
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+')))
      if (raw.length > 2 && !_stopWords.contains(raw)) raw,
  ];

  static double _jaccard(Set<String> first, Set<String> second) {
    if (first.isEmpty || second.isEmpty) return 0;
    final intersection = first.where(second.contains).length;
    final union = first.length + second.length - intersection;
    return union == 0 ? 0 : intersection / union;
  }
}

class _ScoredParagraph {
  _ScoredParagraph({
    required this.document,
    required this.text,
    required this.tokens,
    required this.words,
  });

  final HarvestedDocument document;
  final String text;
  final List<String> tokens;
  final int words;
  double score = 0;
  List<String> flags = const [];
}
