import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/research_evidence_drawer.dart';
import '../models/research_topic_profile.dart';
import '../utils/research_text.dart';
import '../constants/research_limits.dart';
import '../utils/html_text.dart';

/// The LLM provider pools a research run can draw from. Declared here so the
/// router and the key store share one definition. The first three are the
/// original pool; the last two are additive OpenAI-compatible providers that
/// never reorder the original rotation.
enum ResearchProvider { google, groq, openRouter, sambaNova, mistral }

class SearchQueryStat {
  final String query;
  final String channel;
  final int rawCount;

  const SearchQueryStat({
    required this.query,
    required this.channel,
    required this.rawCount,
  });

  Map<String, dynamic> toJson() => {
    'query': query,
    'channel': channel,
    'raw': rawCount,
  };

  factory SearchQueryStat.fromJson(Map<String, dynamic> json) =>
      SearchQueryStat(
        query: json['query']?.toString() ?? '',
        channel: json['channel']?.toString() ?? '',
        rawCount: (json['raw'] as num?)?.toInt() ?? 0,
      );
}

/// Deterministic audit trail of what the retrieval layer actually executed.
class SearchProtocolStats {
  final List<SearchQueryStat> queryStats;
  final int rawRecords;
  final int deduplicatedRecords;
  final int acceptedRecords;

  const SearchProtocolStats({
    this.queryStats = const [],
    this.rawRecords = 0,
    this.deduplicatedRecords = 0,
    this.acceptedRecords = 0,
  });

  static const empty = SearchProtocolStats();

  Map<String, int> get channelCounts {
    final counts = <String, int>{};
    for (final stat in queryStats) {
      counts[stat.channel] = (counts[stat.channel] ?? 0) + stat.rawCount;
    }
    return counts;
  }

  Map<String, dynamic> toJson() => {
    'queryStats': queryStats.map((stat) => stat.toJson()).toList(),
    'rawRecords': rawRecords,
    'deduplicatedRecords': deduplicatedRecords,
    'acceptedRecords': acceptedRecords,
  };

  factory SearchProtocolStats.fromJson(Map<String, dynamic> json) =>
      SearchProtocolStats(
        queryStats: [
          for (final item in (json['queryStats'] as List? ?? const []))
            if (item is Map)
              SearchQueryStat.fromJson(Map<String, dynamic>.from(item)),
        ],
        rawRecords: (json['rawRecords'] as num?)?.toInt() ?? 0,
        deduplicatedRecords:
            (json['deduplicatedRecords'] as num?)?.toInt() ?? 0,
        acceptedRecords: (json['acceptedRecords'] as num?)?.toInt() ?? 0,
      );
}

class ResearchSearchResults {
  final List<ResearchEvidenceCard> sources;
  final List<String> errors;
  final List<String> queries;
  final SearchProtocolStats? stats;

  const ResearchSearchResults({
    this.sources = const [],
    this.errors = const [],
    this.queries = const [],
    this.stats,
  });

  String get evidence =>
      [for (final source in sources) source.toPromptBlock()].join('\n\n');
}

/// Curates retrieved references before they reach the evidence drawer.
///
/// Providers index the same paper under different identifiers (e.g. PubMed and
/// arXiv return distinct URLs for one work), so URL-only deduplication leaks
/// duplicates into the bibliography. Titles are normalized (diacritics,
/// punctuation, whitespace, casing) and compared with Jaccard similarity over
/// word sets; anything above [similarityThreshold] is treated as the same work.
/// Truncated short titles are dropped, and cards most relevant to the search
/// keywords are preferred when duplicates collapse.
class ReferenceCurator {
  const ReferenceCurator({this.similarityThreshold = 0.80});

  final double similarityThreshold;

  static final RegExp _punctuation = RegExp(r'[^\p{L}\p{N}\s]+', unicode: true);
  static final RegExp _diacritics = RegExp(r'[\u064B-\u0652\u0670\u0640]');
  static final RegExp _whitespace = RegExp(r'\s+');

  static String normalizeTitle(String title) => title
      .toLowerCase()
      .replaceAll(_diacritics, '')
      .replaceAll(RegExp('[إأآ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll(_punctuation, ' ')
      .replaceAll(_whitespace, ' ')
      .trim();

  static List<String> titleTokens(String title) =>
      normalizeTitle(title)
          .split(' ')
          .where((token) => token.isNotEmpty)
          .toList(growable: false);

  /// Rejects truncated/placeholder titles that cannot identify a real work.
  static bool isUsableTitle(String title) {
    final normalized = normalizeTitle(title);
    if (normalized.length < 15) return false;
    return titleTokens(title).length >= 3;
  }

  static double jaccardSimilarity(String first, String second) {
    final a = titleTokens(first).toSet();
    final b = titleTokens(second).toSet();
    if (a.isEmpty || b.isEmpty) return 0;
    final intersection = a.intersection(b).length;
    final union = a.union(b).length;
    return union == 0 ? 0 : intersection / union;
  }

  /// Methodological vocabulary for the Academic HIGH engine: time-series,
  /// hierarchical and Bayesian-inference work. A reference that matches none of
  /// these terms is treated as off-topic and excluded from the bibliography.
  static const List<String> methodologicalKeywords = [
    'time series',
    'time-series',
    'temporal',
    'seasonal',
    'multi-seasonal',
    'multiseasonal',
    'forecast',
    'forecasting',
    'autoregressive',
    'arima',
    'garch',
    'state space',
    'state-space',
    'stochastic volatility',
    'dynamic linear model',
    'kalman',
    'hidden markov',
    'trend',
    'hierarchical',
    'multilevel',
    'multi-level',
    'random effect',
    'mixed effect',
    'mixed-effect',
    'partial pooling',
    'shrinkage',
    'panel data',
    'bayesian',
    'bayes',
    'posterior',
    'prior distribution',
    'mcmc',
    'hmc',
    'gibbs sampler',
    'variational inference',
    'credible interval',
    'identifiability',
    'سلاسل زمنية',
    'سلسلة زمنية',
    'زمني',
    'موسمي',
    'التنبؤ',
    'تنبؤ',
    'هرمي',
    'هرمية',
    'متعدد المستويات',
    'تأثير عشوائي',
    'تأثيرات مختلطة',
    'بايزي',
    'بايزية',
    'التوزيع اللاحق',
    'التوزيع القبلي',
    'استدلال بايزي',
    'قابلية التحديد',
  ];

  /// A reference must expose at least one author and a publication year. Local
  /// user uploads are exempt because their metadata is generated from the file.
  static bool hasVerifiableMetadata(ResearchEvidenceCard card) {
    if (card.type == 'file') return true;
    final authors = card.authors
        .map((author) => author.trim())
        .where((author) => author.isNotEmpty && author != '[بدون مؤلف]')
        .toList(growable: false);
    final year = card.year;
    return authors.isNotEmpty && year != null && year > 0;
  }

  static bool isMethodologicallyRelevant(ResearchEvidenceCard card) {
    if (card.type == 'file') return true;
    final haystack =
        '${card.title} ${card.excerpt ?? ''} ${card.abstractText ?? ''} '
                '${card.venue ?? ''}'
            .toLowerCase();
    return methodologicalKeywords.any(haystack.contains);
  }

  static bool isEligibleStrictReference(ResearchEvidenceCard card) {
    if (card.type == 'file') return true;
    return hasVerifiableMetadata(card) && isMethodologicallyRelevant(card);
  }

  /// Clinical/medical vocabulary used to detect papers that belong to a
  /// different discipline than a statistical, engineering or time-series study.
  static const List<String> clinicalKeywords = [
    'clinical',
    'patient',
    'patients',
    'intravenous',
    'disease',
    'hospital',
    'therapy',
    'treatment',
    'diagnosis',
    'dosage',
    'drug',
    'medication',
    'medical',
    'mortality',
    'epidemiolog',
    'surgery',
    'surgical',
    'nurse',
    'vaccine',
    'infection',
    'cancer',
    'tumor',
    'tumour',
    'randomized controlled trial',
    'placebo',
    'syndrome',
    'pathology',
    'intensive care',
    'مرضى',
    'مريض',
    'سريري',
    'علاج',
    'دواء',
    'طبي',
    'تشخيص',
    'جراح',
    'مستشفى',
    'وباء',
    'لقاح',
    'ورم',
    'سرطان',
    'عدوى',
  ];

  static const List<String> statisticalEngineeringKeywords = [
    'statistic',
    'statistical',
    'probability',
    'probabilistic',
    'estimation',
    'regression',
    'control system',
    'control theory',
    'signal processing',
    'engineering',
    'optimization',
    'numerical',
    'algorithm',
    'simulation',
    'modeling',
    'modelling',
    'forecast',
    'time series',
    'state space',
    'bayesian',
    'احصاء',
    'إحصاء',
    'هندسة',
    'تحكم',
    'إشارة',
    'خوارزمية',
    'محاكاة',
    'نمذجة',
    'تنبؤ',
    'سلاسل زمنية',
    'بايزي',
  ];

  static bool isClinicalReference(ResearchEvidenceCard card) {
    if (card.type == 'file') return false;
    final haystack =
        '${card.title} ${card.excerpt ?? ''} ${card.abstractText ?? ''} '
                '${card.venue ?? ''}'
            .toLowerCase();
    return clinicalKeywords.any(haystack.contains);
  }

  /// True only when the paper is purely medical/clinical: a medical paper that
  /// also develops time-series or statistical methodology stays eligible.
  static bool isClinicalOnlyReference(ResearchEvidenceCard card) =>
      isClinicalReference(card) && !isMethodologicallyRelevant(card);

  /// A statistical/engineering/time-series topic must not inherit medical
  /// papers; a medical topic (e.g. disease prediction) keeps its own sources.
  static bool isStatisticalOrEngineeringTopic(String topic) {
    final lower = topic.toLowerCase();
    if (clinicalKeywords.any(lower.contains)) return false;
    return statisticalEngineeringKeywords.any(lower.contains) ||
        methodologicalKeywords.any(lower.contains);
  }

  bool isDuplicate(ResearchEvidenceCard first, ResearchEvidenceCard second) {
    if (ResearchSearchProviders.canonicalKey(first) ==
        ResearchSearchProviders.canonicalKey(second)) {
      return true;
    }
    final firstTitle = normalizeTitle(first.title);
    final secondTitle = normalizeTitle(second.title);
    if (firstTitle.isEmpty || secondTitle.isEmpty) return false;
    if (firstTitle == secondTitle) return true;
    return jaccardSimilarity(firstTitle, secondTitle) > similarityThreshold;
  }

  /// Number of search-keyword tokens present in the card title/content.
  static int relevanceScore(
    ResearchEvidenceCard card,
    ResearchTopicProfile? profile,
  ) {
    if (profile == null || profile.keywords.isEmpty) return 0;
    final haystack =
        '${card.title} ${card.excerpt ?? ''} ${card.abstractText ?? ''} '
                '${card.query ?? ''}'
            .toLowerCase();
    var score = 0;
    for (final keyword in profile.keywords) {
      for (final token in titleTokens(keyword)) {
        if (token.length >= 3 && haystack.contains(token)) score++;
      }
    }
    return score;
  }

  static int _sourceTier(ResearchEvidenceCard card) => switch (card.type) {
    'academic' => 0,
    'official' => 1,
    'file' => 2,
    _ => 3,
  };

  /// Drops short/duplicate references, preferring keyword-relevant copies.
  /// Local file extracts are exempt from the title-length rule because their
  /// titles are generated from the uploaded filename.
  List<ResearchEvidenceCard> curate(
    Iterable<ResearchEvidenceCard> cards, {
    ResearchTopicProfile? topicProfile,
    int? limit,
    bool requireVerifiableMetadata = false,
    bool requireMethodologicalRelevance = false,
    bool rankByQuality = false,
  }) {
    final candidates = <({ResearchEvidenceCard card, int index})>[];
    var index = 0;
    for (final card in cards) {
      if (card.type != 'file') {
        if (!isUsableTitle(card.title)) continue;
        if (requireVerifiableMetadata && !hasVerifiableMetadata(card)) continue;
        if (requireMethodologicalRelevance &&
            !isMethodologicallyRelevant(card)) {
          continue;
        }
      }
      candidates.add((card: card, index: index++));
    }
    if (topicProfile != null) {
      candidates.sort((a, b) {
        final byRelevance = relevanceScore(
          b.card,
          topicProfile,
        ).compareTo(relevanceScore(a.card, topicProfile));
        return byRelevance != 0 ? byRelevance : a.index.compareTo(b.index);
      });
    }
    if (rankByQuality) {
      candidates.sort((a, b) {
        final byTier = _sourceTier(a.card).compareTo(_sourceTier(b.card));
        if (byTier != 0) return byTier;
        final byCitations = (b.card.citationCount ?? -1).compareTo(
          a.card.citationCount ?? -1,
        );
        if (byCitations != 0) return byCitations;
        final byYear = (b.card.year ?? 0).compareTo(a.card.year ?? 0);
        if (byYear != 0) return byYear;
        return a.index.compareTo(b.index);
      });
    }
    final curated = <ResearchEvidenceCard>[];
    for (final candidate in candidates) {
      final duplicate = curated.any(
        (kept) => isDuplicate(kept, candidate.card),
      );
      if (duplicate) continue;
      curated.add(candidate.card);
      if (limit != null && curated.length >= limit) break;
    }
    return curated;
  }
}

class _TavilyProfile {
  final String label;
  final List<String> domains;
  final String? querySuffix;
  final String? timeRange;

  const _TavilyProfile({
    required this.label,
    this.domains = const [],
    this.querySuffix,
    this.timeRange,
  });
}

/// Live search providers used by the evidence engine.
///
/// Tavily is queried with `search_depth: advanced` and its API keys are
/// distributed over specialities (general / academic / official / recent) so
/// every key contributes a different slice of the evidence drawer. OpenAlex
/// supplies academic abstracts and Google Search Grounding supplies official
/// web sources without spending Tavily credits.
class ResearchSearchProviders {
  ResearchSearchProviders({http.Client? client})
    : _client = client ?? http.Client(),
      _ownsClient = client == null;

  static const List<_TavilyProfile> _tavilyProfiles = [
    _TavilyProfile(label: 'عام'),
    _TavilyProfile(
      label: 'أكاديمي',
      domains: [
        'arxiv.org',
        'nature.com',
        'science.org',
        'springer.com',
        'sciencedirect.com',
        'pubmed.ncbi.nlm.nih.gov',
        'ncbi.nlm.nih.gov',
        'jstor.org',
        'researchgate.net',
        'semanticscholar.org',
        'scholar.google.com',
        'cambridge.org',
        'oxford.org',
        'tandfonline.com',
        'wiley.com',
        'mdpi.com',
        'frontiersin.org',
        'plos.org',
      ],
    ),
    _TavilyProfile(
      label: 'رسمي',
      domains: [
        'who.int',
        'un.org',
        'unesco.org',
        'unicef.org',
        'worldbank.org',
        'oecd.org',
        'europa.eu',
        'nasa.gov',
        'noaa.gov',
        'usgs.gov',
        'cdc.gov',
        'nih.gov',
        'energy.gov',
        'ipcc.ch',
        'iea.org',
      ],
    ),
    _TavilyProfile(
      label: 'حديث',
      querySuffix: 'أحدث الدراسات والتقارير',
      timeRange: 'year',
    ),
  ];

  final http.Client _client;
  final bool _ownsClient;

  void close() {
    if (_ownsClient) _client.close();
  }

  Future<ResearchSearchResults> search({
    required String query,
    List<String> tavilyKeys = const [],
    List<String> googleKeys = const [],
    int maxResults = 6,
  }) => gather(
    topic: query,
    questions: [query],
    tavilyKeys: tavilyKeys,
    googleKeys: googleKeys,
    targetCards: (maxResults * 2).clamp(6, 30),
    includeOpenAlex: true,
    includeGoogle: googleKeys.isNotEmpty,
    includeTavily: tavilyKeys.isNotEmpty,
  );

  Future<ResearchSearchResults> gather({
    required String topic,
    required List<String> questions,
    List<String> tavilyKeys = const [],
    List<String> googleKeys = const [],
    List<String> googleQueries = const [],
    List<String> searchQueries = const [],
    List<String> openAlexQueriesOverride = const [],
    ResearchTopicProfile? topicProfile,
    int targetCards = 12,
    bool deep = true,
    bool includeTavily = true,
    bool includeOpenAlex = true,
    bool includeGoogle = true,
    bool snowball = false,
    bool academicHigh = false,
    void Function(String stage)? onProgress,
  }) async {
    final rawQueries = _uniqueQueries(
      searchQueries.isNotEmpty ? '' : topic,
      searchQueries.isNotEmpty ? searchQueries : questions,
    );
    final queries = academicHigh ? _focusedQueries(rawQueries) : rawQueries;
    if (queries.isEmpty) {
      queries.add(
        academicHigh ? 'Bayesian time series analysis' : topic.trim(),
      );
    }
    final sources = <ResearchEvidenceCard>[];
    final errors = <String>[];
    final queryStats = <SearchQueryStat>[];
    final tasks =
        <
          ({
            String query,
            String channel,
            Future<List<ResearchEvidenceCard>> Function() run,
          })
        >[];

    if (includeTavily && tavilyKeys.isNotEmpty) {
      final requestCount = academicHigh
          ? queries.length.clamp(2, 8)
          : (targetCards / 4).ceil().clamp(2, 7);
      final perRequest = academicHigh
          ? 6
          : (targetCards / requestCount).ceil().clamp(3, 8);
      onProgress?.call(
        '🔎 Tavily (advanced): $requestCount استعلامات موزعة على '
        '${tavilyKeys.length} مفتاح',
      );
      for (var index = 0; index < requestCount; index++) {
        final profile = _tavilyProfiles[index % _tavilyProfiles.length];
        final query = queries[index % queries.length];
        // Academic HIGH never appends the Arabic "latest studies" suffix: it
        // lengthens the query and mixes scripts inside an English AND search.
        final fullQuery = academicHigh || profile.querySuffix == null
            ? query
            : '$query ${profile.querySuffix}';
        tasks.add((
          query: fullQuery,
          channel: 'tavily',
          run: () => _tavilySpecialty(
            key: tavilyKeys[index % tavilyKeys.length],
            query: fullQuery,
            maxResults: perRequest,
            profile: profile,
            topicProfile: topicProfile,
            deep: deep,
            errors: errors,
          ),
        ));
      }
    }

    if (includeOpenAlex) {
      // OpenAlex indexes English metadata; Arabic-only queries return almost
      // nothing. Dedicated English queries are supplied by the caller and are
      // merged in front of the general ones.
      final openAlexQueries = _uniqueQueries(
        openAlexQueriesOverride.isNotEmpty ? '' : topic,
        [...openAlexQueriesOverride, ...queries],
      );
      final effectiveOpenAlexQueries = academicHigh
          ? _focusedQueries(openAlexQueries)
          : openAlexQueries;
      final limitedOpenAlexQueries = effectiveOpenAlexQueries
          .take(academicHigh ? 6 : (deep ? 3 : 2))
          .toList();
      onProgress?.call(
        '🏛️ OpenAlex: ${limitedOpenAlexQueries.length} استعلامات أكاديمية',
      );
      for (final query in limitedOpenAlexQueries) {
        tasks.add((
          query: query,
          channel: 'openalex',
          run: () => _searchOpenAlex(
            query,
            (
              perPage: academicHigh
                  ? 10
                  : (targetCards / limitedOpenAlexQueries.length).ceil().clamp(
                      4,
                      8,
                    ),
            ),
            errors,
            topicProfile,
          ),
        ));
      }
    }

    if (includeGoogle && googleKeys.isNotEmpty) {
      final rawGroundingQueries = googleQueries.isEmpty
          ? <String>[queries.first]
          : googleQueries;
      final groundingQueries = academicHigh
          ? _focusedQueries(rawGroundingQueries)
          : rawGroundingQueries;
      onProgress?.call(
        '🌐 Google Search Grounding: ${groundingQueries.length} استعلامات',
      );
      for (var index = 0; index < groundingQueries.length; index++) {
        final query = groundingQueries[index];
        final rotatedKeys = [
          ...googleKeys.skip(index % googleKeys.length),
          ...googleKeys.take(index % googleKeys.length),
        ];
        tasks.add((
          query: query,
          channel: 'google',
          run: () => _searchGoogle(query, rotatedKeys, errors, topicProfile),
        ));
      }
    }

    const maxConcurrency = 4;
    const perRequestTimeout = Duration(seconds: 25);
    for (var start = 0; start < tasks.length; start += maxConcurrency) {
      final end = (start + maxConcurrency).clamp(0, tasks.length);
      final batch = tasks.sublist(start, end);
      final batchResults = await Future.wait([
        for (final task in batch)
          task
              .run()
              .timeout(
                perRequestTimeout,
                onTimeout: () {
                  errors.add(
                    'Source request timed out after '
                    '${perRequestTimeout.inSeconds}s',
                  );
                  return const <ResearchEvidenceCard>[];
                },
              )
              .then((cards) {
                queryStats.add(
                  SearchQueryStat(
                    query: task.query,
                    channel: task.channel,
                    rawCount: cards.length,
                  ),
                );
                return cards;
              }),
      ]);
      for (final result in batchResults) {
        sources.addAll(result);
      }
    }
    if (snowball && includeOpenAlex && sources.isNotEmpty) {
      final seeds = <ResearchEvidenceCard>[];
      final seenSeeds = <String>{};
      for (final source in sources) {
        final id = source.openAlexId;
        if (id == null || id.isEmpty || !seenSeeds.add(id)) continue;
        seeds.add(source);
        if (seeds.length >= (academicHigh ? 8 : 5)) break;
      }
      if (seeds.isNotEmpty) {
        onProgress?.call(
          '🕸️ تتبّع الاستشهادات: مراجع خلفية + استشهادات أمامية (2024–2026) '
          '+ أعمال ذات صلة لـ ${seeds.length} ورقة محورية...',
        );
        final linked = await snowballCitations(
          seeds: seeds,
          errors: errors,
          topicProfile: topicProfile,
          perPass: academicHigh ? 8 : 6,
        );
        queryStats.add(
          SearchQueryStat(
            query: 'citation snowball (${seeds.length} seeds)',
            channel: 'snowball',
            rawCount: linked.length,
          ),
        );
        if (linked.isNotEmpty) {
          sources.addAll(linked);
          onProgress?.call(
            '🕸️ أُضيفت ${linked.length} ورقة من شبكة الاستشهادات '
            '(أمامية/خلفية/ذات صلة).',
          );
        }
      }
    }
    final unique = const ReferenceCurator().curate(
      sources,
      topicProfile: topicProfile,
      limit: targetCards * 2,
      rankByQuality: academicHigh,
    );
    return ResearchSearchResults(
      sources: [
        for (var index = 0; index < unique.length; index++)
          unique[index].copyWith(number: index + 1),
      ],
      errors: errors.toSet().toList(growable: false),
      queries: queries,
      stats: SearchProtocolStats(
        queryStats: List.unmodifiable(queryStats),
        rawRecords: sources.length,
        deduplicatedRecords: unique.length,
        acceptedRecords: unique.length,
      ),
    );
  }

  Future<List<ResearchEvidenceCard>> _tavilySpecialty({
    required String key,
    required String query,
    required int maxResults,
    required _TavilyProfile profile,
    required bool deep,
    required List<String> errors,
    ResearchTopicProfile? topicProfile,
  }) async {
    try {
      final body = <String, dynamic>{
        'api_key': key,
        'query': query,
        'search_depth': deep ? 'advanced' : 'basic',
        'max_results': maxResults,
        'include_answer': false,
        'include_raw_content': 'text',
        if (profile.domains.isNotEmpty) 'include_domains': profile.domains,
        if (profile.timeRange != null) 'time_range': profile.timeRange,
      };
      final response = await _client
          .post(
            Uri.https('api.tavily.com', '/search'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(ResearchLimits.searchTimeout);
      final payload = _decode(response);
      final results = payload['results'];
      if (results is! List) return const [];
      return [
        for (final item in results.whereType<Map>())
          if (_validUri(item['url']?.toString()) != null)
            if (_relevant(
              topicProfile,
              item['title']?.toString(),
              '${item['content'] ?? ''} ${item['raw_content'] ?? ''}',
            ))
              _tavilyCard(item, query),
      ];
    } on Object catch (error) {
      errors.add('Tavily: $error');
      return const [];
    }
  }

  Future<List<ResearchEvidenceCard>> _searchOpenAlex(
    String query,
    ({int perPage}) options,
    List<String> errors,
    ResearchTopicProfile? topicProfile,
  ) async {
    try {
      final uri = Uri.https('api.openalex.org', '/works', {
        'search': query,
        'filter': 'type:article|book-chapter|preprint,is_paratext:false',
        'per-page': '${options.perPage.clamp(1, 10)}',
        'select':
            'id,doi,title,publication_year,publication_date,authorships,'
            'abstract_inverted_index,primary_location,biblio,cited_by_count,'
            'open_access,type,referenced_works,related_works',
        'sort': 'relevance_score:desc',
      });
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 35));
      final payload = _decode(response);
      final results = payload['results'];
      if (results is! List) return const [];
      return [
        for (final item in results.whereType<Map>())
          if (_validUri(_openAlexUri(item)) != null)
            if (_relevant(
              topicProfile,
              item['title']?.toString(),
              _abstract(item['abstract_inverted_index']),
            ))
              _openAlexCard(item, query),
      ];
    } on Object catch (error) {
      errors.add('OpenAlex: $error');
      return const [];
    }
  }

  /// CrossRef, Semantic Scholar and arXiv are queried with the same 3–5 word
  /// English queries as OpenAlex so Engine 1 can pool four independent indexes
  /// before relevance filtering.
  Future<List<ResearchEvidenceCard>> searchAcademicIndexes({
    required String query,
    List<String>? errors,
    ResearchTopicProfile? topicProfile,
    int perIndex = 6,
    bool includeCrossRef = true,
    bool includeSemanticScholar = true,
    bool includeArxiv = true,
  }) async {
    final sink = errors ?? <String>[];
    final tasks = <Future<List<ResearchEvidenceCard>>>[
      if (includeCrossRef) _searchCrossRef(query, perIndex, sink, topicProfile),
      if (includeSemanticScholar)
        _searchSemanticScholar(query, perIndex, sink, topicProfile),
      if (includeArxiv) _searchArxiv(query, perIndex, sink, topicProfile),
    ];
    if (tasks.isEmpty) return const [];
    final results = await Future.wait(
      tasks.map(
        (task) => task.timeout(
          const Duration(seconds: 30),
          onTimeout: () => const <ResearchEvidenceCard>[],
        ),
      ),
    );
    return [for (final batch in results) ...batch];
  }

  Future<List<ResearchEvidenceCard>> _searchCrossRef(
    String query,
    int perPage,
    List<String> errors,
    ResearchTopicProfile? topicProfile,
  ) async {
    try {
      final uri = Uri.https('api.crossref.org', '/works', {
        'query.bibliographic': query,
        'rows': '${perPage.clamp(1, 10)}',
        'select':
            'DOI,title,author,issued,container-title,abstract,'
            'is-referenced-by-count,type',
        'filter': 'type:journal-article,type:proceedings-article',
      });
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 30));
      final payload = _decode(response);
      final message = payload['message'];
      final items = message is Map ? message['items'] : null;
      if (items is! List) return const [];
      final cards = <ResearchEvidenceCard>[];
      for (final item in items.whereType<Map>()) {
        final titles = item['title'];
        final title = titles is List && titles.isNotEmpty
            ? titles.first.toString().trim()
            : '';
        if (title.isEmpty) continue;
        final doi = item['DOI']?.toString().trim() ?? '';
        final abstract = _clean(
          (item['abstract']?.toString() ?? '')
              .replaceAll(RegExp(r'<[^>]+>'), ' '),
        );
        if (!_relevant(topicProfile, title, abstract)) continue;
        final venues = item['container-title'];
        final venue = venues is List && venues.isNotEmpty
            ? venues.first.toString()
            : null;
        cards.add(
          ResearchEvidenceCard(
            number: 1,
            title: title,
            uri: doi.isEmpty ? null : 'https://doi.org/$doi',
            excerpt: truncateText(_clean(abstract), 1200),
            type: 'academic',
            kind: 'abstract',
            authors: _crossrefAuthors(item['author']),
            year: _crossrefYear(item['issued']),
            venue: venue,
            abstractText: abstract.isEmpty
                ? null
                : truncateText(_clean(abstract), researchCardContentBudget),
            query: query,
            provider: 'crossref',
            citationCount: item['is-referenced-by-count'] is int
                ? item['is-referenced-by-count'] as int
                : null,
          ),
        );
      }
      return cards;
    } on Object catch (error) {
      errors.add('CrossRef: $error');
      return const [];
    }
  }

  Future<List<ResearchEvidenceCard>> _searchSemanticScholar(
    String query,
    int perPage,
    List<String> errors,
    ResearchTopicProfile? topicProfile,
  ) async {
    try {
      final uri = Uri.https('api.semanticscholar.org', '/graph/v1/paper/search', {
        'query': query,
        'limit': '${perPage.clamp(1, 10)}',
        'fields':
            'title,abstract,year,authors,venue,externalIds,citationCount,url',
      });
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 30));
      final payload = _decode(response);
      final data = payload['data'];
      if (data is! List) return const [];
      final cards = <ResearchEvidenceCard>[];
      for (final item in data.whereType<Map>()) {
        final title = item['title']?.toString().trim() ?? '';
        if (title.isEmpty) continue;
        final abstract = _clean(item['abstract']?.toString() ?? '');
        if (!_relevant(topicProfile, title, abstract)) continue;
        final external = item['externalIds'];
        final doi = external is Map ? external['DOI']?.toString() : null;
        final uriValue = (item['url']?.toString().trim().isNotEmpty ?? false)
            ? item['url'].toString()
            : (doi == null ? null : 'https://doi.org/$doi');
        cards.add(
          ResearchEvidenceCard(
            number: 1,
            title: title,
            uri: uriValue,
            excerpt: truncateText(_clean(abstract), 1200),
            type: 'academic',
            kind: 'abstract',
            authors: _semanticScholarAuthors(item['authors']),
            year: item['year'] is int ? item['year'] as int : null,
            venue: item['venue']?.toString(),
            abstractText: abstract.isEmpty
                ? null
                : truncateText(_clean(abstract), researchCardContentBudget),
            query: query,
            provider: 'semanticscholar',
            citationCount: item['citationCount'] is int
                ? item['citationCount'] as int
                : null,
          ),
        );
      }
      return cards;
    } on Object catch (error) {
      errors.add('Semantic Scholar: $error');
      return const [];
    }
  }

  Future<List<ResearchEvidenceCard>> _searchArxiv(
    String query,
    int perPage,
    List<String> errors,
    ResearchTopicProfile? topicProfile,
  ) async {
    try {
      final terms = query
          .split(RegExp(r'\s+'))
          .where((term) => term.trim().length >= 3)
          .take(5)
          .map((term) => 'all:${Uri.encodeQueryComponent(term)}')
          .join('+AND+');
      final uri = Uri.https('export.arxiv.org', '/api/query', {
        'search_query': terms,
        'start': '0',
        'max_results': '${perPage.clamp(1, 10)}',
        'sortBy': 'relevance',
      });
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError('HTTP ${response.statusCode}');
      }
      final body = response.body;
      final cards = <ResearchEvidenceCard>[];
      for (final entry in RegExp(
        r'<entry>([\s\S]*?)</entry>',
      ).allMatches(body)) {
        final block = entry.group(1) ?? '';
        final title = _xmlText(block, 'title');
        if (title.isEmpty) continue;
        final abstract = _clean(_xmlText(block, 'summary'));
        if (!_relevant(topicProfile, title, abstract)) continue;
        final id = _xmlText(block, 'id');
        final published = _xmlText(block, 'published');
        final authors = [
          for (final match in RegExp(
            r'<author>[\s\S]*?<name>([\s\S]*?)</name>[\s\S]*?</author>',
          ).allMatches(block))
            _decodeXml(match.group(1) ?? '').trim(),
        ].where((author) => author.isNotEmpty).toList(growable: false);
        cards.add(
          ResearchEvidenceCard(
            number: 1,
            title: title,
            uri: _validUri(id),
            excerpt: truncateText(_clean(abstract), 1200),
            type: 'academic',
            kind: 'abstract',
            authors: authors,
            year: _yearFromDate(published),
            publishedAt: published.isEmpty ? null : published,
            abstractText: abstract.isEmpty
                ? null
                : truncateText(_clean(abstract), researchCardContentBudget),
            query: query,
            provider: 'arxiv',
          ),
        );
      }
      return cards;
    } on Object catch (error) {
      errors.add('arXiv: $error');
      return const [];
    }
  }

  // Kept local: single block, null on a miss, unlike the harvester's _xmlText.
  static String _xmlText(String block, String tag) => _decodeXml(
    RegExp('<$tag[^>]*>([\\s\\S]*?)</$tag>').firstMatch(block)?.group(1) ?? '',
  ).replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _decodeXml(String value) => value
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'");

  static List<String> _crossrefAuthors(Object? raw) {
    if (raw is! List) return const [];
    final authors = <String>[];
    for (final item in raw.whereType<Map>()) {
      final name = [
        item['given']?.toString() ?? '',
        item['family']?.toString() ?? '',
      ].where((part) => part.trim().isNotEmpty).join(' ').trim();
      if (name.isNotEmpty) authors.add(name);
      if (authors.length >= 12) break;
    }
    return authors;
  }

  static int? _crossrefYear(Object? raw) {
    if (raw is! Map) return null;
    final parts = raw['date-parts'];
    if (parts is! List || parts.isEmpty) return null;
    final first = parts.first;
    if (first is List && first.isNotEmpty && first.first is num) {
      return (first.first as num).toInt();
    }
    return null;
  }

  static List<String> _semanticScholarAuthors(Object? raw) {
    if (raw is! List) return const [];
    return [
      for (final item in raw.whereType<Map>())
        if ((item['name']?.toString() ?? '').trim().isNotEmpty)
          item['name'].toString().trim(),
    ].take(12).toList(growable: false);
  }

  /// Citation snowballing: takes the top academic seeds and runs one targeted
  /// second pass over OpenAlex to collect forward citations (works that cite
  /// the seeds, restricted to 2024–2026), backward references (seminal works
  /// cited by the seeds), and semantically related work computed by OpenAlex.
  Future<List<ResearchEvidenceCard>> snowballCitations({
    required List<ResearchEvidenceCard> seeds,
    required List<String> errors,
    ResearchTopicProfile? topicProfile,
    int perPass = 6,
  }) async {
    final seedIds = <String>[];
    final backward = <String>[];
    final related = <String>[];
    for (final seed in seeds) {
      final id = seed.openAlexId;
      if (id != null && id.isNotEmpty && !seedIds.contains(id)) {
        seedIds.add(id);
      }
      for (final work in seed.referencedWorks) {
        if (!backward.contains(work) && work != id) backward.add(work);
      }
      for (final work in seed.relatedWorks) {
        if (!related.contains(work) && work != id && !backward.contains(work)) {
          related.add(work);
        }
      }
    }
    if (seedIds.isEmpty) return const [];
    final query = seeds.first.query ?? seeds.first.title;
    final passes = <Future<List<ResearchEvidenceCard>>>[
      _searchOpenAlexFiltered(
        filter: 'cites:${seedIds.join('|')},from_publication_date:2024-01-01',
        query: query,
        perPage: perPass,
        sort: 'publication_date:desc',
        label: 'استشهادات أمامية',
        errors: errors,
        topicProfile: topicProfile,
      ),
      if (backward.isNotEmpty)
        _searchOpenAlexFiltered(
          filter: 'openalex:${backward.take(perPass).join('|')}',
          query: query,
          perPage: perPass,
          sort: 'cited_by_count:desc',
          label: 'مراجع خلفية',
          errors: errors,
          topicProfile: topicProfile,
        ),
      if (related.isNotEmpty)
        _searchOpenAlexFiltered(
          filter: 'openalex:${related.take(perPass).join('|')}',
          query: query,
          perPage: perPass,
          label: 'أعمال ذات صلة',
          errors: errors,
          topicProfile: topicProfile,
        ),
    ];
    final results = await Future.wait(
      passes.map((task) async {
        try {
          return await task.timeout(const Duration(seconds: 30));
        } on Object catch (error) {
          errors.add('snowball: $error');
          return const <ResearchEvidenceCard>[];
        }
      }),
    );
    return [for (final batch in results) ...batch];
  }

  Future<List<ResearchEvidenceCard>> _searchOpenAlexFiltered({
    required String filter,
    required String query,
    required int perPage,
    required String label,
    required List<String> errors,
    ResearchTopicProfile? topicProfile,
    String? sort,
  }) async {
    try {
      final uri = Uri.https('api.openalex.org', '/works', {
        'filter': filter,
        'per-page': '${perPage.clamp(1, 10)}',
        'select':
            'id,doi,title,publication_year,publication_date,authorships,'
            'abstract_inverted_index,primary_location,biblio,cited_by_count,'
            'open_access,type,referenced_works,related_works',
        if (sort != null) 'sort': sort,
      });
      final response = await _client
          .get(uri)
          .timeout(const Duration(seconds: 30));
      final payload = _decode(response);
      final results = payload['results'];
      if (results is! List) return const [];
      return [
        for (final item in results.whereType<Map>())
          if (_validUri(_openAlexUri(item)) != null)
            if (_relevant(
              topicProfile,
              item['title']?.toString(),
              _abstract(item['abstract_inverted_index']),
            ))
              _openAlexCard(item, '$query [$label]'),
      ];
    } on Object catch (error) {
      errors.add('OpenAlex ($label): $error');
      return const [];
    }
  }

  Future<List<ResearchEvidenceCard>> _searchGoogle(
    String query,
    List<String> keys,
    List<String> errors,
    ResearchTopicProfile? topicProfile,
  ) async {
    for (final key in keys) {
      try {
        final response = await _client
            .post(
              Uri.https(
                'generativelanguage.googleapis.com',
                '/v1beta/models/gemini-3.5-flash-lite:generateContent',
                {'key': key},
              ),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'contents': [
                  {
                    'role': 'user',
                    'parts': [
                      {
                        'text':
                            'ابحث عن مصادر موثوقة وحديثة حول: $query. '
                            'أعد أهم المصادر الرسمية والأكاديمية فقط.',
                      },
                    ],
                  },
                ],
                'generationConfig': {'temperature': 0.2},
                'tools': [
                  {'google_search': <String, dynamic>{}},
                ],
              }),
            )
            .timeout(const Duration(seconds: 60));
        final payload = _decode(response);
        final candidates = payload['candidates'];
        Object? grounding;
        if (candidates is List &&
            candidates.isNotEmpty &&
            candidates.first is Map) {
          grounding = (candidates.first as Map)['groundingMetadata'];
        }
        final chunks = grounding is Map ? grounding['groundingChunks'] : null;
        if (chunks is! List) continue;
        final sources = <ResearchEvidenceCard>[];
        for (final chunk in chunks) {
          if (chunk is! Map || chunk['web'] is! Map) continue;
          final web = chunk['web'] as Map;
          final uri = _validUri(web['uri']?.toString());
          if (uri == null) continue;
          final title = web['title']?.toString().trim();
          if (!_relevant(topicProfile, title, uri)) continue;
          sources.add(
            ResearchEvidenceCard(
              number: 1,
              title: title?.isNotEmpty == true ? title! : uri,
              uri: uri,
              type: _hostType(uri),
              kind: 'snippet',
              query: query,
              provider: 'google',
            ),
          );
        }
        if (sources.isNotEmpty) return sources;
      } on Object catch (error) {
        errors.add('Google Search: $error');
      }
    }
    return const [];
  }

  ResearchEvidenceCard _tavilyCard(Map item, String query) {
    final url = item['url'].toString();
    final raw = _clean(item['raw_content']?.toString() ?? '');
    final snippet = _clean(item['content']?.toString() ?? '');
    final published = item['published_date']?.toString();
    return ResearchEvidenceCard(
      number: 1,
      title: item['title']?.toString().trim().isNotEmpty == true
          ? item['title'].toString().trim()
          : url,
      uri: url,
      excerpt: truncateText(_clean(snippet.isNotEmpty ? snippet : raw), 1200),
      type: _hostType(url),
      kind: raw.isNotEmpty ? 'fulltext' : 'snippet',
      fullText: raw.isEmpty ? null : truncateText(_clean(raw), researchCardContentBudget),
      publishedAt: published,
      year: _yearFromDate(published),
      query: query,
      provider: 'tavily',
    );
  }

  ResearchEvidenceCard _openAlexCard(Map item, String query) {
    final abstract = _clean(_abstract(item['abstract_inverted_index']));
    final primary = item['primary_location'];
    final venue = primary is Map && primary['source'] is Map
        ? (primary['source'] as Map)['display_name']?.toString()
        : null;
    return ResearchEvidenceCard(
      number: 1,
      title: item['title']?.toString().trim().isNotEmpty == true
          ? item['title'].toString().trim()
          : 'عمل أكاديمي',
      uri: _openAlexUri(item),
      excerpt: truncateText(_clean(abstract), 1200),
      type: 'academic',
      kind: 'abstract',
      authors: _authors(item['authorships']),
      year: item['publication_year'] is int
          ? item['publication_year'] as int
          : _yearFromDate(item['publication_date']?.toString()),
      venue: venue,
      publishedAt: item['publication_date']?.toString(),
      abstractText: abstract.isEmpty
          ? null
          : truncateText(_clean(abstract), researchCardContentBudget),
      query: query,
      provider: 'openalex',
      openAlexId: _openAlexWorkId(item['id']),
      citationCount: item['cited_by_count'] is int
          ? item['cited_by_count'] as int
          : null,
      referencedWorks: _workIdList(item['referenced_works'], 12),
      relatedWorks: _workIdList(item['related_works'], 12),
    );
  }

  String? _openAlexWorkId(Object? value) {
    final raw = value?.toString().trim() ?? '';
    if (raw.isEmpty) return null;
    final match = RegExp(r'(W\d+)').firstMatch(raw);
    return match?.group(1);
  }

  List<String> _workIdList(Object? value, int limit) {
    if (value is! List) return const [];
    final ids = <String>[];
    for (final item in value) {
      final id = _openAlexWorkId(item);
      if (id == null || ids.contains(id)) continue;
      ids.add(id);
      if (ids.length >= limit) break;
    }
    return ids;
  }

  Map<String, dynamic> _decode(http.Response response) {
    final dynamic value = jsonDecode(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError(
        'HTTP ${response.statusCode}: ${value is Map ? value['error'] ?? value : 'request failed'}',
      );
    }
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Invalid search provider response');
    }
    return value;
  }

  List<String> _uniqueQueries(String topic, List<String> questions) {
    final queries = <String>[];
    for (final value in [topic, ...questions]) {
      final query = value.trim();
      if (query.isEmpty) continue;
      if (queries.any(
        (existing) => existing.toLowerCase() == query.toLowerCase(),
      )) {
        continue;
      }
      queries.add(query);
    }
    if (queries.isEmpty && topic.trim().isNotEmpty) queries.add(topic);
    return queries.take(6).toList(growable: false);
  }

  /// Academic HIGH sends only short English keyword queries to the providers.
  /// Long questions (and Arabic filler) make OpenAlex's AND search return 0.
  static List<String> _focusedQueries(Iterable<String> values) {
    final queries = <String>[];
    for (final value in values) {
      if (!ResearchText.hasLatin(value)) continue;
      final query = ResearchText.focusedEnglishQuery(value);
      final words = query.split(' ').where((word) => word.isNotEmpty).length;
      if (words < 3) continue;
      if (queries.any((item) => item.toLowerCase() == query.toLowerCase())) {
        continue;
      }
      queries.add(query);
    }
    return queries;
  }

  String? _validUri(String? value) {
    final uri = value == null ? null : Uri.tryParse(value);
    if (uri == null || !{'https', 'http'}.contains(uri.scheme)) return null;
    return value;
  }

  String? _openAlexUri(Map item) {
    final primary = item['primary_location'];
    final source = primary is Map ? primary['landing_page_url'] : null;
    final doi = item['doi']?.toString();
    return source?.toString() ??
        (doi == null || doi.isEmpty
            ? item['id']?.toString()
            : doi.startsWith('http')
            ? doi
            : 'https://doi.org/$doi');
  }

  List<String> _authors(Object? value) {
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((item) => item['author'])
        .whereType<Map>()
        .map((author) => author['display_name']?.toString() ?? '')
        .where((name) => name.isNotEmpty)
        .take(8)
        .toList(growable: false);
  }

  String _abstract(Object? invertedIndex) {
    if (invertedIndex is! Map) return '';
    final words = <int, String>{};
    for (final entry in invertedIndex.entries) {
      if (entry.value is List) {
        for (final position in entry.value.whereType<int>()) {
          words[position] = entry.key.toString();
        }
      }
    }
    final ordered = words.keys.toList()..sort();
    return ordered.map((position) => words[position]!).join(' ');
  }

  // Kept local: instance-level ResearchText.sanitize used by truncateText.
  String _clean(String text) => ResearchText.sanitize(text);

  bool _relevant(
    ResearchTopicProfile? topicProfile,
    String? title,
    String? body,
  ) {
    if (topicProfile == null) return true;
    return topicProfile.matches('${title ?? ''} ${body ?? ''}');
  }

  String _hostType(String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    if (host.endsWith('.gov') ||
        host.contains('.gov.') ||
        host.endsWith('.int') ||
        host.contains('who.int') ||
        host.contains('un.org') ||
        host.contains('unesco.org') ||
        host.contains('worldbank.org') ||
        host.contains('europa.eu')) {
      return 'official';
    }
    if (host.endsWith('.edu') ||
        host.contains('.ac.') ||
        host.contains('doi.org') ||
        host.contains('arxiv.org') ||
        host.contains('pubmed') ||
        host.contains('ncbi.nlm.nih.gov') ||
        host.contains('nature.com') ||
        host.contains('science.org') ||
        host.contains('springer.com') ||
        host.contains('sciencedirect.com') ||
        host.contains('jstor.org') ||
        host.contains('mdpi.com') ||
        host.contains('frontiersin.org') ||
        host.contains('plos.org') ||
        host.contains('semanticscholar.org')) {
      return 'academic';
    }
    return 'web';
  }

  int? _yearFromDate(String? value) {
    if (value == null) return null;
    final match = RegExp(r'(19|20)\d{2}').firstMatch(value);
    return match == null ? null : int.tryParse(match.group(0)!);
  }

  static String canonicalKey(ResearchEvidenceCard card) {
    final uri = card.uri == null ? null : Uri.tryParse(card.uri!);
    if (uri != null && uri.host.isNotEmpty) {
      final host = uri.host.toLowerCase().replaceFirst('www.', '');
      final path = uri.path.replaceAll(RegExp(r'/+$'), '').toLowerCase();
      return '$host$path';
    }
    return card.title
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
        .trim();
  }
}
