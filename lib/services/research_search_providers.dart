import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/research_evidence_drawer.dart';

class ResearchSearchResults {
  final List<ResearchEvidenceCard> sources;
  final List<String> errors;

  const ResearchSearchResults({this.sources = const [], this.errors = const []});

  String get evidence => [
        for (final source in sources)
          '[${source.number}] ${source.title}'
              '${source.authors.isEmpty ? '' : ' — ${source.authors.join(', ')}'}'
              '${source.year == null ? '' : ' (${source.year})'}'
              '${source.uri == null ? '' : '\n${source.uri}'}'
              '${source.excerpt == null ? '' : '\n${source.excerpt}'}',
      ].join('\n\n');
}

class ResearchSearchProviders {
  ResearchSearchProviders({http.Client? client})
      : _client = client ?? http.Client(),
        _ownsClient = client == null;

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
  }) async {
    final sources = <ResearchEvidenceCard>[];
    final errors = <String>[];
    final tasks = <Future<List<ResearchEvidenceCard>>>[];
    if (tavilyKeys.isNotEmpty) {
      tasks.add(_searchTavily(query, tavilyKeys, maxResults, errors));
    }
    tasks.add(_searchOpenAlex(query, maxResults, errors));
    if (googleKeys.isNotEmpty) {
      tasks.add(_searchGoogle(query, googleKeys, errors));
    }
    for (final result in await Future.wait(tasks)) {
      sources.addAll(result);
    }
    final unique = <ResearchEvidenceCard>[];
    final seen = <String>{};
    for (final source in sources) {
      final key = source.uri ?? '${source.title}:${source.year ?? ''}';
      if (seen.add(key)) unique.add(source);
    }
    return ResearchSearchResults(
      sources: [
        for (var index = 0; index < unique.length; index++)
          ResearchEvidenceCard(
            number: index + 1,
            title: unique[index].title,
            uri: unique[index].uri,
            excerpt: unique[index].excerpt,
            type: unique[index].type,
            authors: unique[index].authors,
            year: unique[index].year,
          ),
      ],
      errors: errors,
    );
  }

  Future<List<ResearchEvidenceCard>> _searchTavily(
    String query,
    List<String> keys,
    int maxResults,
    List<String> errors,
  ) async {
    final requests = <Future<List<ResearchEvidenceCard>>>[];
    final officialKey = keys.first;
    final analysisKey = keys.length > 1 ? keys[1] : keys.first;
    requests.add(_tavilySearch(
      officialKey,
      query,
      maxResults,
      includeDomains: const ['.gov'],
      errors: errors,
    ));
    requests.add(_tavilySearch(
      analysisKey,
      query,
      maxResults,
      errors: errors,
    ));
    return (await Future.wait(requests)).expand((items) => items).toList();
  }

  Future<List<ResearchEvidenceCard>> _tavilySearch(
    String key,
    String query,
    int maxResults, {
    List<String> includeDomains = const [],
    required List<String> errors,
  }) async {
    try {
      final response = await _client
          .post(
            Uri.https('api.tavily.com', '/search'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'api_key': key,
              'query': query,
              'search_depth': 'advanced',
              'max_results': maxResults,
              'include_raw_content': 'text',
              'include_domains': includeDomains,
            }),
          )
          .timeout(const Duration(seconds: 30));
      final payload = _decode(response);
      final results = payload['results'];
      if (results is! List) return const [];
      return [
        for (final item in results.whereType<Map>())
          if (_validUri(item['url']?.toString()) != null)
            ResearchEvidenceCard(
              number: 1,
              title: item['title']?.toString().trim().isNotEmpty == true
                  ? item['title'].toString().trim()
                  : item['url'].toString(),
              uri: _validUri(item['url']?.toString()),
              excerpt: _truncate(
                item['raw_content']?.toString() ??
                    item['content']?.toString() ??
                    '',
                2800,
              ),
            ),
      ];
    } on Object catch (error) {
      errors.add('Tavily: $error');
      return const [];
    }
  }

  Future<List<ResearchEvidenceCard>> _searchOpenAlex(
    String query,
    int maxResults,
    List<String> errors,
  ) async {
    try {
      final uri = Uri.https('api.openalex.org', '/works', {
        'search': query,
        'filter': 'type:article,is_paratext:false',
        'per-page': '${maxResults.clamp(1, 10)}',
        'select':
            'id,doi,title,publication_year,authorships,abstract_inverted_index,primary_location,biblio',
        'sort': 'relevance_score:desc',
      });
      final response =
          await _client.get(uri).timeout(const Duration(seconds: 30));
      final payload = _decode(response);
      final results = payload['results'];
      if (results is! List) return const [];
      return [
        for (final item in results.whereType<Map>())
          if (_validUri(_openAlexUri(item)) != null)
            ResearchEvidenceCard(
              number: 1,
              title: item['title']?.toString().trim().isNotEmpty == true
                  ? item['title'].toString().trim()
                  : 'Academic work',
              uri: _openAlexUri(item),
              excerpt: _truncate(_abstract(item['abstract_inverted_index']), 2800),
              type: 'academic',
              authors: _authors(item['authorships']),
              year: item['publication_year'] is int
                  ? item['publication_year'] as int
                  : null,
            ),
      ];
    } on Object catch (error) {
      errors.add('OpenAlex: $error');
      return const [];
    }
  }

  Future<List<ResearchEvidenceCard>> _searchGoogle(
    String query,
    List<String> keys,
    List<String> errors,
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
                      {'text': 'ابحث عن مصادر موثوقة وحديثة حول: $query'},
                    ],
                  },
                ],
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
        if (chunks is! List) return const [];
        final sources = <ResearchEvidenceCard>[];
        for (final chunk in chunks) {
          if (chunk is! Map || chunk['web'] is! Map) continue;
          final web = chunk['web'] as Map;
          final uri = _validUri(web['uri']?.toString());
          if (uri == null) continue;
          final title = web['title']?.toString().trim();
          sources.add(
            ResearchEvidenceCard(
              number: 1,
              title: title?.isNotEmpty == true ? title! : uri,
              uri: uri,
            ),
          );
        }
        return sources;
      } on Object catch (error) {
        errors.add('Google Search: $error');
      }
    }
    return const [];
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
            : doi.startsWith('http') ? doi : 'https://doi.org/$doi');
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

  String _truncate(String text, int limit) {
    final normalized = text.trim();
    if (normalized.length <= limit) return normalized;
    return '${normalized.substring(0, limit).trimRight()}…';
  }
}
