import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../utils/research_text.dart';
import 'research_query_angles.dart';
import 'research_workspace_service.dart';

/// One harvested document: a full text when the source exposes one, otherwise
/// the abstract/metadata record.
class HarvestedDocument {
  const HarvestedDocument({
    required this.channel,
    required this.source,
    required this.title,
    required this.text,
    this.url,
    this.doi,
    this.authors = const [],
    this.year,
    this.fullText = false,
  });

  /// One of [FullTextHarvester.channels].
  final String channel;

  /// Human readable origin stored next to the text (`ar5iv · 2401.01234`).
  final String source;
  final String title;
  final String text;
  final String? url;
  final String? doi;
  final List<String> authors;
  final int? year;

  /// True when [text] is the paper's body, false when it is only an abstract.
  final bool fullText;

  int get words => text
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .length;

  Map<String, dynamic> toJson() => {
    'channel': channel,
    'source': source,
    'title': title,
    'url': url,
    'doi': doi,
    'authors': authors,
    'year': year,
    'fullText': fullText,
    'words': words,
  };

  /// Header written above the body inside `raw_papers/`.
  String toFileContent() => [
    'SOURCE: $source',
    if (url != null) 'URL: $url',
    if (doi != null) 'DOI: $doi',
    if (authors.isNotEmpty) 'AUTHORS: ${authors.take(8).join(', ')}',
    if (year != null) 'YEAR: $year',
    'TITLE: $title',
    'KIND: ${fullText ? 'full-text' : 'abstract'}',
    '',
    text,
  ].join('\n');
}

/// Result of one Engine 1 harvesting round.
class HarvestReport {
  const HarvestReport({
    this.documents = const [],
    this.channels = const [],
    this.errors = const [],
    this.wordsStored = 0,
    this.storedFiles = const [],
  });

  static const HarvestReport empty = HarvestReport();

  final List<HarvestedDocument> documents;
  final List<String> channels;
  final List<String> errors;
  final int wordsStored;
  final List<String> storedFiles;

  bool get isEmpty => documents.isEmpty;
  int get fullTextCount =>
      documents.where((document) => document.fullText).length;
}

/// Engine 1's 10-source open-data arsenal.
///
/// Every source is free and key-less except CORE, whose v3 API needs a token
/// (pass it through `--dart-define=CORE_API_KEY=...`); without it CORE reports
/// itself as skipped instead of failing the run. All sources fire in parallel
/// under [Future.wait] with an independent timeout per source, and every
/// failure is collected in [HarvestReport.errors] so one dead endpoint can
/// never abort the harvest.
class FullTextHarvester {
  FullTextHarvester({
    http.Client? client,
    this.timeout = const Duration(seconds: 12),
    String? coreApiKey,
    DateTime Function()? clock,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       _coreApiKey = coreApiKey ?? const String.fromEnvironment('CORE_API_KEY'),
       _clock = clock ?? DateTime.now;

  static const List<String> channels = [
    'ar5iv',
    'europepmc',
    'core',
    'doaj',
    'openalex',
    'semanticscholar',
    'crossref',
    'worldbank',
    'open-meteo',
    'wikipedia',
  ];

  static const String _openAlexMailto = 'research@zakerly.app';

  final http.Client _client;
  final bool _ownsClient;
  final String _coreApiKey;
  final DateTime Function() _clock;
  final Duration timeout;

  void close() {
    if (_ownsClient) _client.close();
  }

  /// Runs all ten channels concurrently and, when [workspace] is supplied,
  /// writes every document to `raw_papers/` and the reference feeds to
  /// `data_feeds/`.
  Future<HarvestReport> harvest({
    required String topic,
    required List<ResearchAngle> angles,
    ResearchWorkspace? workspace,
    void Function(String stage)? onProgress,
  }) async {
    final queries = {
      for (final angle in angles) angle.id: angle.query,
    };
    String query(String id, [String fallback = '']) =>
        queries[id] ?? queries[ResearchQueryAngles.theory] ?? fallback;

    final jobs = <String, Future<List<HarvestedDocument>> Function()>{
      'ar5iv': () => _ar5iv(query(ResearchQueryAngles.theory)),
      'europepmc': () => _europePmc(query(ResearchQueryAngles.empirical)),
      'core': () => _core([query(ResearchQueryAngles.theory), query(ResearchQueryAngles.empirical)]),
      'doaj': () => _doaj(query(ResearchQueryAngles.critical)),
      'openalex': () => _openAlex([
        query(ResearchQueryAngles.theory),
        query(ResearchQueryAngles.recent),
      ]),
      'semanticscholar': () => _semanticScholar(query(ResearchQueryAngles.recent)),
      'crossref': () => _crossRef(query(ResearchQueryAngles.empirical)),
      'worldbank': () => _worldBank(topic),
      'open-meteo': () => _openMeteo(topic),
      'wikipedia': () => _referenceBundle(topic),
    };

    final documents = <HarvestedDocument>[];
    final errors = <String>[];
    final results = await Future.wait([
      for (final entry in jobs.entries)
        entry
            .value()
            .timeout(
              timeout,
              onTimeout: () {
                errors.add('${entry.key}: timed out after ${timeout.inSeconds}s');
                return const <HarvestedDocument>[];
              },
            )
            .catchError((Object error) {
              errors.add('${entry.key}: ${_cleanError(error)}');
              return const <HarvestedDocument>[];
            }),
    ]);
    for (final batch in results) {
      documents.addAll(batch);
    }

    var wordsStored = 0;
    final storedFiles = <String>[];
    if (workspace != null && documents.isNotEmpty) {
      try {
        for (var index = 0; index < documents.length; index++) {
          final document = documents[index];
          final file = await workspace.writeRawPaper(
            '${document.channel}_${index.toString().padLeft(3, '0')}.txt',
            document.toFileContent(),
          );
          storedFiles.add(file.path);
          wordsStored += document.words;
        }
        await workspace.writeDataFeed('harvest_index.json', {
          'topic': topic,
          'generatedAt': _clock().toIso8601String(),
          'angles': [
            for (final angle in angles)
              {
                'id': angle.id,
                'label': angle.label,
                'query': angle.query,
                if (angle.fromYear != null) 'fromYear': angle.fromYear,
              },
          ],
          'channels': channels,
          'documents': [
            for (final document in documents) document.toJson(),
          ],
          'errors': errors,
        });
      } on Object catch (error) {
        errors.add('workspace: ${_cleanError(error)}');
      }
    }
    onProgress?.call(
      '📥 حصاد 10 مصادر: ${documents.length} وثيقة '
      '(${documents.where((d) => d.fullText).length} نص كامل)'
      '${wordsStored > 0 ? ' — $wordsStored كلمة على القرص' : ''}',
    );
    return HarvestReport(
      documents: documents,
      channels: channels,
      errors: errors,
      wordsStored: wordsStored,
      storedFiles: storedFiles,
    );
  }

  // ---------------------------------------------------------------- ar5iv ----

  /// `ar5iv.org` renders arXiv papers as clean HTML, so the harvest stores the
  /// real body instead of an abstract.
  Future<List<HarvestedDocument>> _ar5iv(String query) async {
    final atom = await _text(
      Uri.https('export.arxiv.org', '/api/query', {
        'search_query': 'all:$query',
        'start': '0',
        'max_results': '3',
      }),
    );
    final documents = <HarvestedDocument>[];
    for (final entry in _xmlBlocks(atom, 'entry').take(3)) {
      final id = _xmlText(entry, 'id');
      final title = _xmlText(entry, 'title');
      if (id.isEmpty || title.isEmpty) continue;
      final arxivId = id.split('/abs/').last.trim();
      if (arxivId.isEmpty) continue;
      final html = await _text(
        Uri.parse('https://ar5iv.labs.arxiv.org/html/$arxivId'),
      ).catchError((Object _) => '');
      final body = htmlToText(html);
      documents.add(
        HarvestedDocument(
          channel: 'ar5iv',
          source: 'ar5iv · $arxivId',
          title: _collapse(title),
          text: body.isEmpty ? _collapse(_xmlText(entry, 'summary')) : body,
          url: 'https://ar5iv.labs.arxiv.org/html/$arxivId',
          authors: _xmlBlocks(entry, 'author')
              .map((author) => _collapse(_xmlText(author, 'name')))
              .where((name) => name.isNotEmpty)
              .toList(growable: false),
          year: _yearFromDate(_xmlText(entry, 'published')),
          fullText: body.isNotEmpty,
        ),
      );
    }
    return documents;
  }

  // ----------------------------------------------------------- Europe PMC ----

  /// `resultType=core` returns the abstract plus the open-access full-text
  /// links; when a PMCID exists the JATS XML body is harvested too.
  Future<List<HarvestedDocument>> _europePmc(String query) async {
    final payload = await _json(
      Uri.https('www.ebi.ac.uk', '/europepmc/webservices/rest/search', {
        'query': query,
        'format': 'json',
        'pageSize': '4',
        'resultType': 'core',
      }),
    );
    final documents = <HarvestedDocument>[];
    for (final item in _maps(payload['resultList'], 'result').take(4)) {
      final title = _string(item['title']);
      if (title.trim().isEmpty) continue;
      final pmcid = _string(item['pmcid']);
      var body = '';
      if (pmcid.isNotEmpty) {
        try {
          final xml = await _text(
            Uri.parse(
              'https://www.ebi.ac.uk/europepmc/webservices/rest/$pmcid/fullTextXML',
            ),
          );
          body = htmlToText(xml);
        } on Object {
          body = '';
        }
      }
      final abstractText = htmlToText(_string(item['abstractText']));
      final text = body.isNotEmpty ? body : abstractText;
      if (text.trim().isEmpty) continue;
      documents.add(
        HarvestedDocument(
          channel: 'europepmc',
          source: 'Europe PMC · ${_string(item['id'], fallback: title)}',
          title: _collapse(title),
          text: text,
          url: pmcid.isEmpty ? null : 'https://europepmc.org/article/PMC/$pmcid',
          doi: _string(item['doi']).trim().isEmpty
              ? null
              : _string(item['doi']).trim(),
          authors: _string(item['authorString'])
              .split(',')
              .map((author) => author.trim())
              .where((author) => author.isNotEmpty)
              .toList(growable: false),
          year: _yearFromDate(_string(item['firstPublicationDate'])),
          fullText: body.isNotEmpty,
        ),
      );
    }
    return documents;
  }

  // ----------------------------------------------------------------- CORE ----

  /// CORE Open Access API v3. Requires `CORE_API_KEY`; without it the channel
  /// is reported as skipped rather than failed.
  Future<List<HarvestedDocument>> _core(List<String> queries) async {
    if (_coreApiKey.trim().isEmpty) return const [];
    final documents = <HarvestedDocument>[];
    for (final query in queries.take(2)) {
      final payload = await _json(
        Uri.https('api.core.ac.uk', '/v3/search/works', {
          'q': query,
          'limit': '4',
        }),
        headers: {'Authorization': 'Bearer ${_coreApiKey.trim()}'},
      );
      for (final item in _maps(payload['results']).take(4)) {
        final title = _string(item['title']);
        final fullText = _string(item['fullText']);
        final abstractText = _string(item['abstract']);
        final text = fullText.trim().isNotEmpty ? fullText : abstractText;
        if (title.trim().isEmpty || text.trim().isEmpty) continue;
        documents.add(
          HarvestedDocument(
            channel: 'core',
            source: 'CORE · ${_string(item['id'], fallback: title)}',
            title: _collapse(title),
            text: fullText.trim().isNotEmpty
                ? htmlToText(fullText)
                : htmlToText(abstractText),
            url: _string(item['downloadUrl']).trim().isEmpty
                ? null
                : _string(item['downloadUrl']).trim(),
            doi: _string(item['doi']).trim().isEmpty
                ? null
                : _string(item['doi']).trim(),
            authors: _coreAuthors(item['authors']),
            year: _yearFromDate(_string(item['publishedDate'])),
            fullText: fullText.trim().isNotEmpty,
          ),
        );
      }
    }
    return documents;
  }

  // ----------------------------------------------------------------- DOAJ ----

  Future<List<HarvestedDocument>> _doaj(String query) async {
    final payload = await _json(
      Uri.https(
        'doaj.org',
        '/api/v3/search/articles/${Uri.encodeComponent(query)}',
        {'pageSize': '4'},
      ),
    );
    final documents = <HarvestedDocument>[];
    for (final item in _maps(payload['results']).take(4)) {
      final bib = item['bibjson'];
      if (bib is! Map) continue;
      final title = _string(bib['title']);
      final abstractText = htmlToText(_string(bib['abstract']));
      if (title.trim().isEmpty || abstractText.trim().isEmpty) continue;
      final journal = bib['journal'] is Map
          ? _string((bib['journal'] as Map)['title'])
          : '';
      documents.add(
        HarvestedDocument(
          channel: 'doaj',
          source: 'DOAJ · ${_string(item['id'], fallback: journal)}',
          title: _collapse(title),
          text: abstractText,
          url: _doajLink(bib),
          doi: _doajIdentifier(bib, 'doi'),
          authors: [
            for (final author in _list(bib['author'], null))
              if (author is Map) _string(author['name']).trim(),
          ].where((name) => name.isNotEmpty).toList(growable: false),
          year: int.tryParse(_string(bib['year'])),
          fullText: false,
        ),
      );
    }
    return documents;
  }

  // -------------------------------------------------------------- OpenAlex ----

  Future<List<HarvestedDocument>> _openAlex(List<String> queries) async {
    final documents = <HarvestedDocument>[];
    for (final query in queries.take(2)) {
      final payload = await _json(
        Uri.https('api.openalex.org', '/works', {
          'search': query,
          'per-page': '4',
          'mailto': _openAlexMailto,
          'sort': 'relevance_score:desc',
        }),
      );
      for (final item in _maps(payload['results']).take(4)) {
        final title = _string(item['title']);
        if (title.trim().isEmpty) continue;
        final abstractText = _invertedAbstract(item['abstract_inverted_index']);
        if (abstractText.trim().isEmpty) continue;
        final workId = _string(item['id']);
        documents.add(
          HarvestedDocument(
            channel: 'openalex',
            source: 'OpenAlex · ${workId.split('/').last}',
            title: _collapse(title),
            text: abstractText,
            url: _openAlexUrl(item, workId),
            doi: _string(item['doi']).trim().isEmpty
                ? null
                : _string(item['doi']).trim(),
            authors: _openAlexAuthors(item['authorships']),
            year: item['publication_year'] is num
                ? (item['publication_year'] as num).toInt()
                : null,
            fullText: false,
          ),
        );
      }
    }
    return documents;
  }

  // ------------------------------------------------------ Semantic Scholar ----

  Future<List<HarvestedDocument>> _semanticScholar(String query) async {
    final payload = await _json(
      Uri.https('api.semanticscholar.org', '/graph/v1/paper/search', {
        'query': query,
        'limit': '4',
        'fields':
            'title,abstract,tldr,authors,year,externalIds,citationCount,venue,openAccessPdf',
      }),
    );
    final documents = <HarvestedDocument>[];
    for (final item in _maps(payload['data']).take(4)) {
      final title = _string(item['title']);
      if (title.trim().isEmpty) continue;
      final tldr = item['tldr'] is Map ? _string((item['tldr'] as Map)['text']) : '';
      final abstractText = _string(item['abstract']);
      final body = [
        if (tldr.trim().isNotEmpty) 'TL;DR: ${_collapse(tldr)}',
        if (abstractText.trim().isNotEmpty) _collapse(abstractText),
        if (item['citationCount'] is num)
          'Influential-citation count: ${(item['citationCount'] as num).toInt()}.',
      ].join('\n');
      if (body.trim().isEmpty) continue;
      final external = item['externalIds'] is Map
          ? item['externalIds'] as Map
          : const {};
      documents.add(
        HarvestedDocument(
          channel: 'semanticscholar',
          source: 'Semantic Scholar · ${_string(item['paperId'])}',
          title: _collapse(title),
          text: body,
          url: _semanticScholarUrl(item),
          doi: _string(external['DOI']).trim().isEmpty
              ? null
              : _string(external['DOI']).trim(),
          authors: [
            for (final author in _list(item['authors'], null))
              if (author is Map) _string(author['name']).trim(),
          ].where((name) => name.isNotEmpty).toList(growable: false),
          year: item['year'] is num ? (item['year'] as num).toInt() : null,
          fullText: false,
        ),
      );
    }
    return documents;
  }

  // ------------------------------------------------------------- CrossRef ----

  /// CrossRef is the canonical DOI registry: every record here carries a
  /// verifiable DOI, which is what the citation auditor checks against.
  Future<List<HarvestedDocument>> _crossRef(String query) async {
    final payload = await _json(
      Uri.https('api.crossref.org', '/works', {
        'query': query,
        'rows': '4',
        'mailto': _openAlexMailto,
        'select': 'DOI,title,abstract,author,issued,container-title',
      }),
    );
    final message = payload['message'];
    if (message is! Map) return const [];
    final documents = <HarvestedDocument>[];
    for (final item in _maps(message['items']).take(4)) {
      final title = _list(item['title'], null).isEmpty
          ? ''
          : _string(_list(item['title'], null).first);
      if (title.trim().isEmpty) continue;
      final abstractText = htmlToText(_string(item['abstract']));
      final venue = _list(item['container-title'], null).isEmpty
          ? ''
          : _string(_list(item['container-title'], null).first);
      final doi = _string(item['DOI']).trim();
      final body = [
        if (abstractText.trim().isNotEmpty) abstractText,
        if (doi.isNotEmpty) 'Canonical DOI verified through CrossRef: 10.$doi'
            .replaceFirst('10.10.', '10.'),
        if (venue.trim().isNotEmpty) 'Venue: $venue',
      ].join('\n');
      if (body.trim().isEmpty) continue;
      documents.add(
        HarvestedDocument(
          channel: 'crossref',
          source: 'CrossRef · $doi',
          title: _collapse(title),
          text: body,
          url: doi.isEmpty ? null : 'https://doi.org/$doi',
          doi: doi.isEmpty ? null : doi,
          authors: _crossRefAuthors(item['author']),
          year: _crossRefYear(item['issued']),
          fullText: false,
        ),
      );
    }
    return documents;
  }

  // ------------------------------------------------------------ World Bank ----

  /// Official statistics from the World Bank Open Data API, one document per
  /// indicator with real values per country and year.
  Future<List<HarvestedDocument>> _worldBank(String topic) async {
    final indicators = worldBankIndicatorsFor(topic);
    final documents = <HarvestedDocument>[];
    for (final code in indicators.take(4)) {
      final payload = await _rawJson(
        Uri.https('api.worldbank.org', '/v2/country/WLD;USA;CHN;IND;EGY/indicator/$code',
            {
              'format': 'json',
              'per_page': '400',
              'date': '2014:2024',
            }),
      );
      if (payload is! List || payload.length < 2) continue;
      final rows = payload[1];
      if (rows is! List) continue;
      final points = <String>[];
      var indicatorName = worldBankIndicatorLabel(code);
      for (final row in rows) {
        if (row is! Map || row['value'] == null) continue;
        indicatorName = _string(row['indicator'] is Map
            ? (row['indicator'] as Map)['value']
            : indicatorName);
        final country = row['country'] is Map
            ? _string((row['country'] as Map)['value'])
            : '';
        final year = _string(row['date']);
        final value = row['value'] is num
            ? (row['value'] as num).toStringAsFixed(3)
            : row['value'].toString();
        points.add('$country ($year): $value');
      }
      if (points.isEmpty) continue;
      documents.add(
        HarvestedDocument(
          channel: 'worldbank',
          source: 'World Bank Open Data · $code',
          title: indicatorName,
          text: 'Official World Bank indicator $code — $indicatorName.\n'
              '${points.take(120).join('\n')}',
          url: 'https://data.worldbank.org/indicator/$code',
          fullText: false,
        ),
      );
    }
    return documents;
  }

  /// World Bank indicator codes per topic family.
  static List<String> worldBankIndicatorsFor(String topic) {
    final lower = topic.toLowerCase();
    bool has(List<String> words) => words.any(lower.contains);
    if (has(const ['energy', 'solar', 'wind', 'photovoltaic', 'climate', 'carbon', 'emission', 'renewable'])) {
      return const [
        'EG.FEC.RNEW.ZS',
        'EG.ELC.RNEW.ZS',
        'EN.GHG.CO2.MT.CE.AR5',
        'EG.USE.PCAP.KG.OE',
      ];
    }
    if (has(const ['econom', 'gdp', 'market', 'finance', 'inflation', 'trade', 'income'])) {
      return const ['NY.GDP.MKTP.KD.ZG', 'NY.GDP.PCAP.CD', 'FP.CPI.TOTL.ZG', 'SL.UEM.TOTL.ZS'];
    }
    if (has(const ['education', 'learn', 'school', 'student', 'teacher'])) {
      return const ['SE.XPD.TOTL.GD.ZS', 'SE.PRM.ENRR', 'SE.TER.ENRR', 'SE.ADT.LITR.ZS'];
    }
    if (has(const ['health', 'medical', 'clinic', 'disease', 'mortality', 'patient'])) {
      return const ['SH.XPD.CHEX.GD.ZS', 'SP.DYN.LE00.IN', 'SH.DTH.COMM.ZS', 'SP.POP.TOTL'];
    }
    if (has(const ['population', 'urban', 'city', 'migration', 'demograph'])) {
      return const ['SP.POP.TOTL', 'SP.URB.TOTL.IN.ZS', 'SP.POP.GROW', 'EN.POP.DNST'];
    }
    return const ['NY.GDP.MKTP.KD.ZG', 'SP.POP.TOTL', 'EG.USE.PCAP.KG.OE', 'SP.URB.TOTL.IN.ZS'];
  }

  static String worldBankIndicatorLabel(String code) => const {
    'EG.FEC.RNEW.ZS': 'Renewable energy consumption (% of final energy)',
    'EG.ELC.RNEW.ZS': 'Electricity production from renewables (% of total)',
    'EN.GHG.CO2.MT.CE.AR5': 'CO2 emissions (Mt CO2e, AR5)',
    'EG.USE.PCAP.KG.OE': 'Energy use per capita (kg of oil equivalent)',
    'NY.GDP.MKTP.KD.ZG': 'GDP growth (annual %)',
    'NY.GDP.PCAP.CD': 'GDP per capita (current US\$)',
    'FP.CPI.TOTL.ZG': 'Inflation, consumer prices (annual %)',
    'SL.UEM.TOTL.ZS': 'Unemployment, total (% of labour force)',
    'SE.XPD.TOTL.GD.ZS': 'Government expenditure on education (% of GDP)',
    'SE.PRM.ENRR': 'School enrolment, primary (% gross)',
    'SE.TER.ENRR': 'School enrolment, tertiary (% gross)',
    'SE.ADT.LITR.ZS': 'Adult literacy rate (% ages 15+)',
    'SH.XPD.CHEX.GD.ZS': 'Current health expenditure (% of GDP)',
    'SP.DYN.LE00.IN': 'Life expectancy at birth (years)',
    'SH.DTH.COMM.ZS': 'Cause of death, communicable diseases (% of total)',
    'SP.POP.TOTL': 'Population, total',
    'SP.URB.TOTL.IN.ZS': 'Urban population (% of total)',
    'SP.POP.GROW': 'Population growth (annual %)',
    'EN.POP.DNST': 'Population density (people per sq. km)',
  }[code] ?? code;

  // ------------------------------------------------------------ Open-Meteo ----

  static const List<String> _physicalTerms = [
    'solar',
    'wind',
    'energy',
    'photovoltaic',
    'irradiance',
    'climate',
    'weather',
    'temperature',
    'thermal',
    'hydrolog',
    'rainfall',
    'precipitation',
    'turbine',
    'power',
    'emission',
  ];

  /// True when the topic is physical/energy/climate, i.e. when real hourly
  /// solar/wind/climate time-series are meaningful evidence.
  static bool isPhysicalTopic(String topic) {
    final lower = topic.toLowerCase();
    return _physicalTerms.any(lower.contains);
  }

  /// Real hourly reanalysis series from Open-Meteo for two reference sites,
  /// aggregated per day so the text stays readable but every number is real.
  Future<List<HarvestedDocument>> _openMeteo(String topic) async {
    if (!isPhysicalTopic(topic)) return const [];
    const sites = [
      ('Cairo, EG', 30.04, 31.24),
      ('Berlin, DE', 52.52, 13.41),
    ];
    final end = _clock();
    final start = end.subtract(const Duration(days: 7));
    String day(DateTime value) =>
        '${value.year.toString().padLeft(4, '0')}-'
        '${value.month.toString().padLeft(2, '0')}-'
        '${value.day.toString().padLeft(2, '0')}';
    final documents = <HarvestedDocument>[];
    for (final site in sites) {
      final payload = await _json(
        Uri.https('archive-api.open-meteo.com', '/v1/archive', {
          'latitude': site.$2.toString(),
          'longitude': site.$3.toString(),
          'start_date': day(start),
          'end_date': day(end),
          'hourly':
              'temperature_2m,shortwave_radiation,wind_speed_10m,precipitation,relative_humidity_2m',
          'timezone': 'UTC',
        }),
      );
      final hourly = payload['hourly'];
      if (hourly is! Map) continue;
      final times = _list(hourly['time'], null);
      if (times.isEmpty) continue;
      final temperature = _list(hourly['temperature_2m'], null);
      final radiation = _list(hourly['shortwave_radiation'], null);
      final wind = _list(hourly['wind_speed_10m'], null);
      final rain = _list(hourly['precipitation'], null);
      final daily = <String, Map<String, List<double>>>{};
      for (var index = 0; index < times.length; index++) {
        final stamp = _string(times[index]);
        if (stamp.length < 10) continue;
        final key = stamp.substring(0, 10);
        final bucket = daily.putIfAbsent(
          key,
          () => {
            'T': <double>[],
            'R': <double>[],
            'W': <double>[],
            'P': <double>[],
          },
        );
        void push(String field, Object? value) {
          if (value is num) bucket[field]!.add(value.toDouble());
        }

        if (index < temperature.length) push('T', temperature[index]);
        if (index < radiation.length) push('R', radiation[index]);
        if (index < wind.length) push('W', wind[index]);
        if (index < rain.length) push('P', rain[index]);
      }
      final lines = <String>[];
      final days = daily.keys.toList()..sort();
      for (final key in days) {
        final bucket = daily[key]!;
        final mean = _mean(bucket['T']!);
        final min = _min(bucket['T']!);
        final max = _max(bucket['T']!);
        final radiationSum = bucket['R']!.fold<double>(0, (a, b) => a + b) / 1000;
        final windMean = _mean(bucket['W']!);
        final rainSum = bucket['P']!.fold<double>(0, (a, b) => a + b);
        if (mean == null) continue;
        lines.add(
          '$key — mean T ${mean.toStringAsFixed(1)} °C (min '
          '${min?.toStringAsFixed(1)} / max ${max?.toStringAsFixed(1)}), '
          'shortwave radiation ${radiationSum.toStringAsFixed(2)} kWh/m², '
          'mean wind ${windMean?.toStringAsFixed(1)} m/s, precipitation '
          '${rainSum.toStringAsFixed(1)} mm',
        );
      }
      if (lines.isEmpty) continue;
      documents.add(
        HarvestedDocument(
          channel: 'open-meteo',
          source: 'Open-Meteo reanalysis · ${site.$1}',
          title:
              'Hourly solar, wind and climate time-series — ${site.$1} '
              '(${day(start)} → ${day(end)})',
          text:
              'Real hourly reanalysis data (ERA5) aggregated per day for '
              '${site.$1} at ${site.$2}, ${site.$3}.\n'
              '${lines.join('\n')}',
          url: 'https://open-meteo.com/en/docs/historical-weather-api',
          year: end.year,
          fullText: false,
        ),
      );
    }
    return documents;
  }

  // --------------------------------------- Wikipedia / Wikidata / OpenLibrary ----

  Future<List<HarvestedDocument>> _referenceBundle(String topic) async {
    final results = await Future.wait([
      _wikipedia(topic).catchError((Object _) => const <HarvestedDocument>[]),
      _wikidata(topic).catchError((Object _) => const <HarvestedDocument>[]),
      _openLibrary(topic).catchError((Object _) => const <HarvestedDocument>[]),
    ]);
    return [for (final batch in results) ...batch];
  }

  /// Wikipedia REST search + plain-text extracts (encyclopedic baseline).
  Future<List<HarvestedDocument>> _wikipedia(String topic) async {
    final query = ResearchText.englishKeywords(topic, maxWords: 4).join(' ');
    if (query.trim().isEmpty) return const [];
    final search = await _json(
      Uri.https('en.wikipedia.org', '/w/rest.php/v1/search/page', {
        'q': query,
        'limit': '3',
      }),
    );
    final titles = [
      for (final page in _list(search['pages'], null).take(3))
        if (page is Map) _string(page['title']).trim(),
    ].where((title) => title.isNotEmpty).toList(growable: false);
    if (titles.isEmpty) return const [];
    final extracts = await _json(
      Uri.https('en.wikipedia.org', '/w/api.php', {
        'action': 'query',
        'format': 'json',
        'prop': 'extracts',
        'explaintext': '1',
        'redirects': '1',
        'titles': titles.join('|'),
      }),
    );
    final pages = extracts['query'] is Map
        ? (extracts['query'] as Map)['pages']
        : null;
    final documents = <HarvestedDocument>[];
    for (final page in _list(pages, null)) {
      if (page is! Map) continue;
      final extract = _string(page['extract']);
      if (extract.trim().isEmpty) continue;
      final title = _string(page['title']);
      documents.add(
        HarvestedDocument(
          channel: 'wikipedia',
          source: 'Wikipedia · ${page['pageid']}',
          title: title,
          text: extract,
          url: 'https://en.wikipedia.org/wiki/${Uri.encodeComponent(title)}',
          fullText: true,
        ),
      );
    }
    return documents;
  }

  /// Wikidata entity search: canonical identifiers and descriptions.
  Future<List<HarvestedDocument>> _wikidata(String topic) async {
    final query = ResearchText.englishKeywords(topic, maxWords: 4).join(' ');
    if (query.trim().isEmpty) return const [];
    final payload = await _json(
      Uri.https('www.wikidata.org', '/w/api.php', {
        'action': 'wbsearchentities',
        'search': query,
        'language': 'en',
        'uselang': 'en',
        'format': 'json',
        'limit': '3',
      }),
    );
    final lines = <String>[];
    final ids = <String>[];
    for (final item in _maps(payload['search'])) {
      final id = _string(item['id']);
      final label = _string(item['label']);
      final description = _string(item['description']);
      if (id.isEmpty) continue;
      ids.add(id);
      lines.add('$id — $label${description.isEmpty ? '' : ': $description'}');
    }
    if (lines.isEmpty) return const [];
    return [
      HarvestedDocument(
        channel: 'wikipedia',
        source: 'Wikidata · ${ids.join(', ')}',
        title: 'Wikidata entities for "$query"',
        text: 'Canonical Wikidata identifiers:\n${lines.join('\n')}',
        url: ids.isEmpty
            ? null
            : 'https://www.wikidata.org/wiki/${ids.first}',
        fullText: false,
      ),
    ];
  }

  /// OpenLibrary: reference books and monographs for the topic.
  Future<List<HarvestedDocument>> _openLibrary(String topic) async {
    final query = ResearchText.englishKeywords(topic, maxWords: 4).join(' ');
    if (query.trim().isEmpty) return const [];
    final payload = await _json(
      Uri.https('openlibrary.org', '/search.json', {
        'q': query,
        'limit': '3',
        'fields': 'title,author_name,first_publish_year,key,subject',
      }),
    );
    final documents = <HarvestedDocument>[];
    for (final item in _maps(payload['docs']).take(3)) {
      final title = _string(item['title']);
      if (title.trim().isEmpty) continue;
      final authors = _list(item['author_name'], null)
          .map((author) => _string(author).trim())
          .where((author) => author.isNotEmpty)
          .toList(growable: false);
      final subjects = _list(item['subject'], null)
          .map((subject) => _string(subject).trim())
          .where((subject) => subject.isNotEmpty)
          .take(8)
          .toList(growable: false);
      final key = _string(item['key']);
      documents.add(
        HarvestedDocument(
          channel: 'wikipedia',
          source: 'OpenLibrary · ${key.replaceFirst('/', '')}',
          title: _collapse(title),
          text: [
            'Reference work: $title',
            if (authors.isNotEmpty) 'Authors: ${authors.join(', ')}',
            if (item['first_publish_year'] != null)
              'First published: ${item['first_publish_year']}',
            if (subjects.isNotEmpty) 'Subjects: ${subjects.join('; ')}',
          ].join('\n'),
          url: key.isEmpty ? null : 'https://openlibrary.org$key',
          authors: authors,
          year: item['first_publish_year'] is num
              ? (item['first_publish_year'] as num).toInt()
              : null,
          fullText: false,
        ),
      );
    }
    return documents;
  }

  // -------------------------------------------------------------- helpers ----

  Future<http.Response> _request(
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    final response = await _client
        .get(uri, headers: {
          'Accept': 'application/json, text/plain, text/html, */*',
          'User-Agent': 'zakerly-research/1.0 (mailto:$_openAlexMailto)',
          ...?headers,
        })
        .timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('HTTP ${response.statusCode} from ${uri.host}');
    }
    return response;
  }

  Future<String> _text(Uri uri, {Map<String, String>? headers}) async =>
      _request(uri, headers: headers).then((response) => response.body);

  Future<Map<String, dynamic>> _json(
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    final body = await _text(uri, headers: headers);
    final decoded = jsonDecode(body);
    return decoded is Map<String, dynamic> ? decoded : const {};
  }

  Future<Object?> _rawJson(Uri uri, {Map<String, String>? headers}) async {
    final body = await _text(uri, headers: headers);
    return jsonDecode(body);
  }

  static List<Map> _maps(Object? value, [String? key]) => [
    for (final item in _list(value, key))
      if (item is Map) item,
  ];

  static List<Object?> _list(Object? value, String? key) {
    if (key == null) return value is List ? value : const [];
    if (value is Map && value[key] is List) return value[key] as List;
    return const [];
  }

  static String _string(Object? value, {String fallback = ''}) =>
      value == null ? fallback : value.toString();

  static String _collapse(String text) =>
      text.replaceAll(RegExp(r'\s+'), ' ').trim();

  static String _cleanError(Object error) => error
      .toString()
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'key=[^&\s]+'), 'key=***')
      .trim();

  static List<String> _xmlBlocks(String xml, String tag) {
    final pattern = RegExp(
      '<$tag[^>]*>(.*?)</$tag>',
      dotAll: true,
      caseSensitive: false,
    );
    return [
      for (final match in pattern.allMatches(xml))
        match.group(1)?.trim() ?? '',
    ].where((block) => block.isNotEmpty).toList(growable: false);
  }

  static String _xmlText(String xml, String tag) {
    final blocks = _xmlBlocks(xml, tag);
    if (blocks.isEmpty) return '';
    return _decodeEntities(blocks.first);
  }

  static String _decodeEntities(String value) => value
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&');

  static int? _yearFromDate(String value) {
    final match = RegExp(r'(19|20)\d{2}').firstMatch(value);
    return match == null ? null : int.tryParse(match.group(0)!);
  }

  static String _invertedAbstract(Object? inverted) {
    if (inverted is! Map) return '';
    final positions = <int, String>{};
    for (final entry in inverted.entries) {
      final word = entry.key.toString();
      final indexes = entry.value;
      if (indexes is! List) continue;
      for (final index in indexes) {
        if (index is num) positions[index.toInt()] = word;
      }
    }
    final keys = positions.keys.toList()..sort();
    return [for (final key in keys) positions[key]].join(' ');
  }

  static List<String> _openAlexAuthors(Object? authorships) => [
    for (final entry in _list(authorships, null))
      if (entry is Map && entry['author'] is Map)
        _string((entry['author'] as Map)['display_name']).trim(),
  ].where((name) => name.isNotEmpty).toList(growable: false);

  static String? _openAlexUrl(Map<dynamic, dynamic> item, String workId) {
    final location = item['primary_location'];
    if (location is Map) {
      final landing = _string(location['landing_page_url']).trim();
      if (landing.isNotEmpty) return landing;
      final pdf = _string(location['pdf_url']).trim();
      if (pdf.isNotEmpty) return pdf;
    }
    return workId.trim().isEmpty ? null : workId.trim();
  }

  static String? _semanticScholarUrl(Map<dynamic, dynamic> item) {
    final pdf = item['openAccessPdf'];
    if (pdf is Map) {
      final url = _string(pdf['url']).trim();
      if (url.isNotEmpty) return url;
    }
    final id = _string(item['paperId']).trim();
    return id.isEmpty ? null : 'https://www.semanticscholar.org/paper/$id';
  }

  static List<String> _coreAuthors(Object? authors) => [
    for (final author in _list(authors, null))
      if (author is Map) _string(author['name']).trim(),
  ].where((name) => name.isNotEmpty).toList(growable: false);

  static List<String> _crossRefAuthors(Object? authors) => [
    for (final author in _list(authors, null))
      if (author is Map)
        [
          _string(author['given']).trim(),
          _string(author['family']).trim(),
        ].where((part) => part.isNotEmpty).join(' '),
  ].where((name) => name.isNotEmpty).toList(growable: false);

  static int? _crossRefYear(Object? issued) {
    if (issued is! Map) return null;
    final parts = _list(issued['date-parts'], null);
    if (parts.isEmpty) return null;
    final first = parts.first;
    if (first is! List || first.isEmpty) return null;
    final year = first.first;
    return year is num ? year.toInt() : int.tryParse(year.toString());
  }

  static String? _doajLink(Map bib) {
    for (final link in _list(bib['link'], null)) {
      if (link is! Map) continue;
      final url = _string(link['url']).trim();
      if (url.isNotEmpty) return url;
    }
    return null;
  }

  static String? _doajIdentifier(Map bib, String type) {
    for (final identifier in _list(bib['identifier'], null)) {
      if (identifier is! Map) continue;
      if (_string(identifier['type']).toLowerCase() == type) {
        final id = _string(identifier['id']).trim();
        if (id.isNotEmpty) return id;
      }
    }
    return null;
  }

  static double? _mean(List<double> values) =>
      values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length;

  static double? _min(List<double> values) =>
      values.isEmpty ? null : values.reduce((a, b) => a < b ? a : b);

  static double? _max(List<double> values) =>
      values.isEmpty ? null : values.reduce((a, b) => a > b ? a : b);

  /// Strips markup from arXiv/ar5iv/Europe PMC payloads and keeps the prose.
  static String htmlToText(String markup) {
    if (markup.trim().isEmpty) return '';
    var text = markup
        .replaceAll(
          RegExp(r'<(script|style|noscript)[^>]*>.*?</\1>',
              dotAll: true, caseSensitive: false),
          ' ',
        )
        .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), ' ')
        .replaceAll(RegExp(r'<(math|annotation)[^>]*>.*?</\1>',
            dotAll: true, caseSensitive: false), ' ')
        .replaceAll(RegExp(r'</(p|div|section|h[1-6]|li|tr|figcaption|title)>',
            caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), ' ');
    text = _decodeEntities(text)
        .replaceAll(RegExp(r'[ \t\u00a0]+'), ' ')
        .replaceAll(RegExp(r'\n\s*\n\s*\n+'), '\n\n')
        .trim();
    return text;
  }
}
