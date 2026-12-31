import 'dart:convert';
import 'dart:io';

import 'package:arabic_ai_tutor/services/research_fulltext_harvester.dart';
import 'package:arabic_ai_tutor/services/research_query_angles.dart';
import 'package:arabic_ai_tutor/services/research_workspace_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _json(Map<String, dynamic> body, {int statusCode = 200}) =>
    http.Response(
      jsonEncode(body),
      statusCode,
      headers: {'content-type': 'application/json'},
    );

http.Response _jsonList(List<Object?> body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
);

http.Response _xml(String body) =>
    http.Response(body, 200, headers: {'content-type': 'application/xml'});

/// One fake endpoint per harvested source. Every payload mirrors the real
/// response shape of that API so the parsing code is exercised end to end.
MockClient _openDataMock({
  List<String>? calls,
  bool failCrossRef = false,
}) => MockClient((request) async {
  final host = request.url.host;
  calls?.add(host);
  switch (host) {
    case 'export.arxiv.org':
      return _xml(
        '<feed><entry>'
        '<id>http://arxiv.org/abs/2401.01234v1</id>'
        '<title>Solar forecasting with state space models</title>'
        '<summary>We forecast solar irradiance with a state space model.</summary>'
        '<published>2024-01-02T00:00:00Z</published>'
        '<author><name>A. Author</name></author>'
        '</entry></feed>',
      );
    case 'ar5iv.labs.arxiv.org':
      return _xml(
        '<html><body><h1>Solar forecasting</h1><p>We model hourly '
        'shortwave radiation with a seasonal state space recursion and report '
        'RMSE 0.42 and a 37% error reduction.</p><p>Second paragraph.</p>'
        '</body></html>',
      );
    case 'www.ebi.ac.uk':
      if (request.url.path.contains('fullTextXML')) {
        return _xml(
          '<article><body><p>Europe PMC open access body about solar power '
          'forecasting with RMSE 0.31.</p></body></article>',
        );
      }
      return _json({
        'resultList': {
          'result': [
            {
              'id': '12345',
              'title': 'Solar forecast evaluation',
              'abstractText': 'An abstract about <i>solar</i> forecasting.',
              'pmcid': 'PMC123',
              'authorString': 'A. Author, B. Author',
              'firstPublicationDate': '2023-04-01',
              'doi': '10.1000/abc',
            },
          ],
        },
      });
    case 'doaj.org':
      return _json({
        'results': [
          {
            'id': 'doaj-1',
            'bibjson': {
              'title': 'Open access solar study',
              'abstract': 'A DOAJ abstract on photovoltaic forecasting.',
              'journal': {'title': 'Journal of Solar Energy'},
              'year': '2022',
              'identifier': [
                {'type': 'doi', 'id': '10.2000/doaj'},
              ],
              'link': [
                {'url': 'https://doaj.org/article/doaj-1'},
              ],
              'author': [
                {'name': 'C. Author'},
              ],
            },
          },
        ],
      });
    case 'api.openalex.org':
      return _json({
        'results': [
          {
            'id': 'https://openalex.org/W1',
            'title': 'OpenAlex solar work',
            'abstract_inverted_index': {
              'Solar': [0],
              'forecasting': [1],
              'improves': [2],
              'accuracy': [3],
            },
            'publication_year': 2021,
            'doi': 'https://doi.org/10.3000/openalex',
            'authorships': [
              {
                'author': {'display_name': 'D. Author'},
              },
            ],
            'primary_location': {'landing_page_url': 'https://example.org/w1'},
          },
        ],
      });
    case 'api.semanticscholar.org':
      return _json({
        'data': [
          {
            'paperId': 'paper-1',
            'title': 'Semantic Scholar solar paper',
            'abstract': 'An influential abstract about solar forecasting.',
            'tldr': {'text': 'Solar forecasting improves with state space.'},
            'year': 2024,
            'citationCount': 42,
            'authors': [
              {'name': 'E. Author'},
            ],
            'externalIds': {'DOI': '10.4000/s2'},
            'openAccessPdf': {'url': 'https://pdf.example/s2'},
          },
        ],
      });
    case 'api.crossref.org':
      if (failCrossRef) {
        return _json({'error': 'boom'}, statusCode: 500);
      }
      return _json({
        'message': {
          'items': [
            {
              'DOI': '10.5000/cross',
              'title': ['Canonical CrossRef record'],
              'abstract': '<jats:p>Abstract verified by CrossRef.</jats:p>',
              'author': [
                {'given': 'F.', 'family': 'Author'},
              ],
              'issued': {
                'date-parts': [
                  [2020, 5, 1],
                ],
              },
              'container-title': ['Journal of Record'],
            },
          ],
        },
      });
    case 'api.worldbank.org':
      return _jsonList([
        {'page': 1},
        [
          {
            'indicator': {'value': 'Renewable energy consumption'},
            'country': {'value': 'World'},
            'date': '2020',
            'value': 18.25,
          },
          {
            'indicator': {'value': 'Renewable energy consumption'},
            'country': {'value': 'Egypt'},
            'date': '2021',
            'value': 12.5,
          },
        ],
      ]);
    case 'archive-api.open-meteo.com':
      return _json({
        'hourly': {
          'time': ['2024-05-01T00:00', '2024-05-01T01:00', '2024-05-02T00:00'],
          'temperature_2m': [25.5, 24.1, 26.0],
          'shortwave_radiation': [0.0, 120.0, 30.0],
          'wind_speed_10m': [3.2, 4.1, 2.8],
          'precipitation': [0.0, 0.0, 0.4],
          'relative_humidity_2m': [40, 42, 39],
        },
      });
    case 'en.wikipedia.org':
      if (request.url.path.contains('rest.php')) {
        return _json({
          'pages': [
            {'title': 'Solar energy'},
          ],
        });
      }
      return _json({
        'query': {
          'pages': {
            '1': {
              'pageid': 1,
              'title': 'Solar energy',
              'extract': 'Solar energy is radiant light and heat from the Sun.',
            },
          },
        },
      });
    case 'www.wikidata.org':
      return _json({
        'search': [
          {
            'id': 'Q1',
            'label': 'Solar energy',
            'description': 'energy from the Sun',
          },
        ],
      });
    case 'openlibrary.org':
      return _json({
        'docs': [
          {
            'title': 'Solar Energy Handbook',
            'author_name': ['G. Author'],
            'first_publish_year': 1999,
            'key': '/works/OL1W',
            'subject': ['solar energy'],
          },
        ],
      });
    default:
      throw StateError('unexpected host $host');
  }
});

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('zakerly_harvest_test_');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test(
    'harvests all ten channels in parallel and stores them on disk',
    () async {
      final calls = <String>[];
      final harvester = FullTextHarvester(
        client: _openDataMock(calls: calls),
        coreApiKey: '',
        clock: () => DateTime(2024, 5, 10),
      );
      addTearDown(harvester.close);
      final workspace = await ResearchWorkspaceService(
        rootDirectory: () async => root,
      ).start('harvest-run');
      const topic = 'solar photovoltaic energy forecasting';

      final report = await harvester.harvest(
        topic: topic,
        angles: ResearchQueryAngles.expand(topic),
        workspace: workspace,
      );

      final channels = {
        for (final document in report.documents) document.channel,
      };
      expect(
        channels,
        containsAll([
          'ar5iv',
          'europepmc',
          'doaj',
          'openalex',
          'semanticscholar',
          'crossref',
          'worldbank',
          'open-meteo',
          'wikipedia',
        ]),
      );
      expect(
        channels.contains('core'),
        isFalse,
        reason: 'CORE needs an API key and must degrade to "skipped"',
      );
      expect(calls, isNot(contains('api.core.ac.uk')));
      expect(report.errors, isEmpty);
      expect(report.fullTextCount, greaterThanOrEqualTo(2));
      expect(report.wordsStored, greaterThan(0));

      final stored = await workspace.rawPapers
          .list()
          .where((entity) => entity is File)
          .length;
      expect(stored, report.documents.length);
      expect(
        await File('${workspace.dataFeeds.path}/harvest_index.json').exists(),
        isTrue,
      );
      final index = await File('${workspace.dataFeeds.path}/harvest_index.json')
          .readAsString();
      expect(index, contains('"ar5iv"'));
      expect(index, contains('"recent"'));
    },
  );

  test(
    'a dead endpoint degrades to an error entry, not a failed harvest',
    () async {
      final harvester = FullTextHarvester(
        client: _openDataMock(failCrossRef: true),
        coreApiKey: '',
        clock: () => DateTime(2024, 5, 10),
      );
      addTearDown(harvester.close);
      const topic = 'solar photovoltaic energy forecasting';

      final report = await harvester.harvest(
        topic: topic,
        angles: ResearchQueryAngles.expand(topic),
      );

      expect(report.errors.any((error) => error.contains('crossref')), isTrue);
      expect(report.documents, isNotEmpty);
    },
  );

  test('parses world bank indicators only for the matching topic family', () {
    expect(
      FullTextHarvester.worldBankIndicatorsFor('renewable energy').first,
      'EG.FEC.RNEW.ZS',
    );
    expect(
      FullTextHarvester.worldBankIndicatorsFor('education outcomes').first,
      'SE.XPD.TOTL.GD.ZS',
    );
    expect(
      FullTextHarvester.worldBankIndicatorLabel('NY.GDP.MKTP.KD.ZG'),
      contains('GDP growth'),
    );
  });

  test('open-meteo is only harvested for physical and energy topics', () {
    expect(FullTextHarvester.isPhysicalTopic('solar irradiance'), isTrue);
    expect(FullTextHarvester.isPhysicalTopic('wind turbine control'), isTrue);
    expect(FullTextHarvester.isPhysicalTopic('labour market policy'), isFalse);
  });

  test('htmlToText strips markup but keeps the numbers', () {
    final text = FullTextHarvester.htmlToText(
      '<html><head><style>p{}</style></head><body><p>RMSE 0.42 &amp; '
      'R&lt;2</p><script>evil()</script></body></html>',
    );

    expect(text, contains('RMSE 0.42 & R<2'));
    expect(text.contains('evil'), isFalse);
    expect(text.contains('<p>'), isFalse);
  });

  test('documents serialise their provenance', () {
    const document = HarvestedDocument(
      channel: 'crossref',
      source: 'CrossRef · 10.1/x',
      title: 'A record',
      text: 'body text here',
      doi: '10.1/x',
      fullText: false,
    );

    expect(document.words, 3);
    expect(document.toJson()['channel'], 'crossref');
    expect(document.toFileContent(), contains('SOURCE: CrossRef'));
    expect(document.toFileContent(), contains('KIND: abstract'));
  });
}
