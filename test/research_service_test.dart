import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:arabic_ai_tutor/services/research_service.dart';

void main() {
  test('classifies provider keys by their prefixes', () {
    expect(
      ResearchKeys.providerForKey('AQ.example'),
      ResearchProvider.google,
    );
    expect(
      ResearchKeys.providerForKey('AIza123'),
      ResearchProvider.google,
    );
    expect(ResearchKeys.providerForKey('gsk_secret'), ResearchProvider.groq);
    expect(
      ResearchKeys.providerForKey('sk-or-secret'),
      ResearchProvider.openRouter,
    );
    expect(ResearchKeys.providerForKey('unknown'), isNull);
  });

  test('uses isolated research keys and falls back to primary Google keys', () {
    final isolated = ResearchKeys.fromSettings({
      'researchGoogleKeys': 'AQ.one, AIzaTwo',
      'researchGroqKeys': 'gsk.one;gsk.two',
      'researchOpenRouterKeys': 'sk-or.one',
      'geminiGeneralKey': 'AIzaPrimary',
    });
    expect(isolated.google, ['AQ.one', 'AIzaTwo']);
    expect(isolated.groq, ['gsk.one', 'gsk.two']);
    expect(isolated.openRouter, ['sk-or.one']);

    final fallback = ResearchKeys.fromSettings({
      'researchGoogleKeys': '',
      'geminiGeneralKey': 'AIzaPrimary',
      'geminiCurriculumKey1': 'AQ.backup',
    });
    expect(fallback.google, ['AIzaPrimary', 'AQ.backup']);
  });

  test('preserves grounding sources and inserts citation markers', () async {
    final client = MockClient((request) async {
      expect(request.url.host, 'generativelanguage.googleapis.com');
      expect(
        request.url.path,
        contains('gemini-3.5-flash-lite:generateContent'),
      );
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['tools'], isNotEmpty);
      return httpResponse({
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': 'Evidence here.'},
              ],
            },
            'groundingMetadata': {
              'groundingChunks': [
                {
                  'web': {
                    'title': 'Verified source',
                    'uri': 'https://example.org/source',
                  },
                },
              ],
              'groundingSupports': [
                {
                  'segment': {'endIndex': 14},
                  'groundingChunkIndices': [0],
                },
              ],
            },
          },
        ],
      });
    });
    final service = ResearchService(client: client);
    addTearDown(service.close);

    final result = await service.answer(
      prompt: 'Research this',
      path: ResearchPath.academic,
      depth: ResearchDepth.low,
      keys: const ResearchKeys(google: ['AIzaResearch']),
    );

    expect(result.verified, isTrue);
    expect(result.text, contains('Evidence here.[1]'));
    expect(result.sources.single.uri, 'https://example.org/source');
  });

  test('tries the next Google key when the first key is rejected', () async {
    final usedKeys = <String>[];
    final client = MockClient((request) async {
      usedKeys.add(request.url.queryParameters['key']!);
      if (usedKeys.length == 1) {
        return httpResponse(
          {'error': {'message': 'Invalid key'}},
          statusCode: 401,
        );
      }
      return httpResponse({
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': 'Evidence here.'},
              ],
            },
            'groundingMetadata': {
              'groundingChunks': [
                {
                  'web': {
                    'title': 'Verified source',
                    'uri': 'https://example.org/source',
                  },
                },
              ],
            },
          },
        ],
      });
    });
    final service = ResearchService(client: client);
    addTearDown(service.close);

    final result = await service.answer(
      prompt: 'Research this',
      path: ResearchPath.academic,
      depth: ResearchDepth.low,
      keys: const ResearchKeys(google: ['AIzaInvalid', 'AIzaWorking']),
    );

    expect(usedKeys, ['AIzaInvalid', 'AIzaWorking']);
    expect(result.provider, 'google');
  });

  test('tries Groq models before falling back to the next provider', () async {
    final requests = <String>[];
    final client = MockClient((request) async {
      final model = request.url.host == 'generativelanguage.googleapis.com'
          ? 'google'
          : (jsonDecode(request.body) as Map)['model'] as String;
      requests.add('${request.url.host}:$model');
      if (model == 'google' || model == 'llama-3.3-70b-versatile') {
        return httpResponse(
          {'error': {'message': 'Unavailable'}},
          statusCode: 401,
        );
      }
      return httpResponse({
        'choices': [
          {
            'message': {'content': 'Research response'},
          },
        ],
      });
    });
    final service = ResearchService(client: client);
    addTearDown(service.close);

    await service.answer(
      prompt: 'Research this',
      path: ResearchPath.academic,
      depth: ResearchDepth.low,
      keys: const ResearchKeys(
        google: ['AIzaInvalid'],
        groq: ['gsk-working'],
        openRouter: ['sk-or-unused'],
      ),
    );

    expect(requests, [
      'generativelanguage.googleapis.com:google',
      'generativelanguage.googleapis.com:google',
      'api.groq.com:llama-3.3-70b-versatile',
      'api.groq.com:llama-3.1-8b-instant',
    ]);
  });

  test('falls through unavailable OpenRouter free models', () async {
    final models = <String>[];
    final client = MockClient((request) async {
      final model = (jsonDecode(request.body) as Map)['model'] as String;
      models.add(model);
      if (model == 'openrouter/free') {
        return httpResponse(
          {'error': {'message': 'Unavailable'}},
          statusCode: 404,
        );
      }
      return httpResponse({
        'choices': [
          {
            'message': {'content': 'Research response'},
          },
        ],
      });
    });
    final service = ResearchService(client: client);
    addTearDown(service.close);

    final result = await service.answer(
      prompt: 'Research this',
      path: ResearchPath.academic,
      depth: ResearchDepth.low,
      keys: const ResearchKeys(openRouter: ['sk-or-working']),
    );

    expect(models, ['openrouter/free', 'google/gemma-3-27b-it:free']);
    expect(result.text, contains('Research response'));
  });
}

http.Response httpResponse(
  Map<String, dynamic> body, {
  int statusCode = 200,
}) =>
    http.Response(
      jsonEncode(body),
      statusCode,
      headers: {'content-type': 'application/json'},
    );
