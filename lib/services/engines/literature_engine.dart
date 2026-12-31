import 'package:string_similarity/string_similarity.dart';

import '../../models/research_evidence_drawer.dart';
import '../../models/research_topic_profile.dart';
import '../../utils/research_text.dart';
import '../research_search_providers.dart';

/// Outcome of Engine 1 — Literature & Evidence.
class LiteratureOutcome {
  final List<ResearchEvidenceCard> cards;
  final List<String> queries;
  final List<String> errors;
  final int discarded;

  const LiteratureOutcome({
    this.cards = const [],
    this.queries = const [],
    this.errors = const [],
    this.discarded = 0,
    this.negativeFiltered = 0,
  });

  /// Sources removed by the domain negative-keyword filter alone.
  final int negativeFiltered;

  int get evaluated => cards.length + discarded;
}

/// Engine 1 — `البحث والتوثيق`.
///
/// Pools OpenAlex, CrossRef, Semantic Scholar and arXiv using 3–5 word English
/// queries, then scores every retrieved title/abstract with
/// `string_similarity` plus domain-keyword matching so off-domain citations are
/// discarded before the verified bibliography is locked.
class LiteratureEngine {
  const LiteratureEngine();

  static const double minRelevance = 0.10;
  static const double offDomainFloor = 0.06;

  /// Domain terms that have nothing to do with the statistical/engineering
  /// scope of the pipeline. A retrieved paper is rejected whenever one of them
  /// appears in its title/abstract unless the user asked for that domain.
  static const List<String> negativeDomainKeywords = [
    'intravenous',
    'medicines',
    'nursing',
    'clinical',
    'cratering',
    'asteroid',
    'salmon',
    'fishery',
    'stock assessment',
  ];

  /// True when [card] belongs to an unrelated domain the user never asked for.
  static bool isNegativeDomain(
    ResearchEvidenceCard card, {
    required Iterable<String> requested,
  }) {
    if (card.type == 'file') return false;
    final haystack =
        '${card.title} ${card.abstractText ?? ''} ${card.excerpt ?? ''}'
            .toLowerCase();
    final wanted = requested
        .map((value) => value.toLowerCase())
        .where((value) => value.trim().isNotEmpty)
        .toList(growable: false);
    for (final keyword in negativeDomainKeywords) {
      if (!haystack.contains(keyword)) continue;
      final explicitlyAsked = wanted.any(
        (value) => value.contains(keyword),
      );
      if (!explicitlyAsked) return true;
    }
    return false;
  }

  /// Normalises arbitrary prompts into 3–5 word English retrieval queries.
  List<String> englishQueries({
    required String topic,
    Iterable<String> seeds = const [],
    int maxQueries = 6,
  }) {
    final queries = <String>[];
    void add(String value) {
      final clean = value.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (clean.isEmpty) return;
      if (queries.any((query) => query.toLowerCase() == clean.toLowerCase())) {
        return;
      }
      queries.add(clean);
    }

    for (final seed in seeds) {
      if (!ResearchText.hasLatin(seed)) continue;
      add(ResearchText.focusedEnglishQuery(seed));
      if (queries.length >= maxQueries) break;
    }
    if (queries.isEmpty || queries.length < maxQueries) {
      add(ResearchText.focusedEnglishQuery(topic));
    }
    const angles = [
      ['Bayesian', 'inference'],
      ['state', 'space', 'model'],
      ['hierarchical', 'time', 'series'],
      ['simulation', 'evaluation', 'metrics'],
    ];
    for (final angle in angles) {
      if (queries.length >= maxQueries) break;
      add(ResearchText.focusedEnglishQuery(topic, suffix: angle));
    }
    return queries.take(maxQueries).toList(growable: false);
  }

  /// Queries CrossRef, Semantic Scholar and arXiv for one 3–5 word query.
  /// OpenAlex is queried by [EvidenceCollector] with the same query list.
  Future<LiteratureOutcome> collectIndexes({
    required String query,
    required ResearchSearchProviders providers,
    ResearchTopicProfile? topicProfile,
    List<String> errors = const [],
    int perIndex = 6,
  }) async {
    final cards = await providers.searchAcademicIndexes(
      query: query,
      errors: errors.isEmpty ? null : errors,
      topicProfile: topicProfile,
      perIndex: perIndex,
    );
    return LiteratureOutcome(cards: cards, queries: [query]);
  }

  /// Scores and filters the pooled bibliography.
  ///
  /// A card survives when it is a user file, matches a domain keyword, or its
  /// title/abstract is lexically close enough to one of the executed queries.
  LiteratureOutcome scoreAndFilter({
    required Iterable<ResearchEvidenceCard> cards,
    required Iterable<String> queries,
    String? topic,
    ResearchTopicProfile? topicProfile,
    int? limit,
  }) {
    final queryList = queries
        .map((query) => query.trim())
        .where((query) => query.isNotEmpty)
        .toList(growable: false);
    final requested = <String>[
      ...queryList,
      if (topic != null) topic,
    ];
    final domainHints = <String>[
      ...ReferenceCurator.methodologicalKeywords,
      if (topicProfile != null) ...topicProfile.keywords,
      if (topic != null) ..._words(topic),
    ].map((value) => value.toLowerCase()).toList(growable: false);

    final scored = <({ResearchEvidenceCard card, double score, int index})>[];
    var discarded = 0;
    var negativeFiltered = 0;
    var index = 0;
    for (final card in cards) {
      final position = index++;
      if (card.type == 'file') {
        scored.add((card: card, score: 1, index: position));
        continue;
      }
      if (card.title.trim().isEmpty) {
        discarded++;
        continue;
      }
      if (ReferenceCurator.isClinicalOnlyReference(card)) {
        discarded++;
        continue;
      }
      if (isNegativeDomain(card, requested: requested)) {
        discarded++;
        negativeFiltered++;
        continue;
      }
      final haystack =
          '${card.title} ${card.abstractText ?? ''} ${card.excerpt ?? ''}'
              .toLowerCase();
      final hits = domainHints
          .where((hint) => hint.length >= 3 && haystack.contains(hint))
          .length;
      var similarity = 0.0;
      for (final query in queryList) {
        final value = StringSimilarity.compareTwoStrings(
          query.toLowerCase(),
          '${card.title} ${card.abstractText ?? card.excerpt ?? ''}'
              .toLowerCase(),
        );
        if (value > similarity) similarity = value;
      }
      final profileMatch =
          topicProfile?.matches('${card.title} ${card.content}') ?? false;
      final score =
          (similarity * 0.65) +
          (hits.clamp(0, 4) * 0.09) +
          (profileMatch ? 0.12 : 0);
      final offDomain =
          !profileMatch && hits == 0 && similarity < offDomainFloor;
      if (offDomain ||
          (similarity < minRelevance && hits == 0 && card.type != 'academic')) {
        discarded++;
        continue;
      }
      scored.add((card: card, score: score, index: position));
    }
    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.index.compareTo(b.index);
    });
    final filtered = [for (final entry in scored) entry.card];
    return LiteratureOutcome(
      cards: limit == null
          ? filtered
          : filtered.take(limit).toList(growable: false),
      queries: queryList,
      discarded: discarded,
      negativeFiltered: negativeFiltered,
    );
  }

  static Iterable<String> _words(String text) => text
      .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
      .where((word) => word.trim().length >= 4)
      .take(24);
}
