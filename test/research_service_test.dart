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
      expect(request.url.path, contains('gemini-2.5-flash:generateContent'));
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
}

http.Response httpResponse(Map<String, dynamic> body) => http.Response(
      jsonEncode(body),
      200,
      headers: {'content-type': 'application/json'},
    );
