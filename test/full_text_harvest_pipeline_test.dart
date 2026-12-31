import 'dart:convert';

import 'package:arabic_ai_tutor/services/research_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'research_service_test.dart'
    show httpResponse, isNormalizerBody, normalizerHttpResponse;

void main() {
  test(
    'Google synthesis requests raise the ceiling to 8192 output tokens',
    () async {
      final bodies = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        if (isNormalizerBody(body)) return normalizerHttpResponse(request);
        bodies.add(body);
        return httpResponse({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': 'Evidence here [1].'},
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
      final service = ResearchService(
        client: client,
        enableFullTextHarvest: false,
      );
      addTearDown(service.close);

      await service.answer(
        prompt: 'Research this',
        path: ResearchPath.academic,
        depth: ResearchDepth.low,
        keys: const ResearchKeys(google: ['AIzaResearch']),
      );

      expect(bodies, isNotEmpty);
      for (final body in bodies) {
        final config = body['generationConfig'] as Map<String, dynamic>;
        expect(config['maxOutputTokens'], ResearchService.maxOutputTokens);
        expect(ResearchService.maxOutputTokens, 8192);
      }
    },
  );

  test('OpenAI-compatible writers ask for 8192 max_tokens', () async {
    final bodies = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      if (request.url.host != 'api.groq.com') {
        return httpResponse({'error': 'unexpected host'}, statusCode: 500);
      }
      bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
      return httpResponse({
        'choices': [
          {
            'message': {'content': '## Section\n\nGrounded analysis [1].'},
          },
        ],
      });
    });
    final service = ResearchService(
      client: client,
      enableFullTextHarvest: false,
    );
    addTearDown(service.close);

    await service.executePlan(
      prompt: 'أثر التغير المناخي',
      plan: '# خطة البحث\n1. الإطار النظري\n2. التحليل\n3. الخاتمة',
      path: ResearchPath.academic,
      depth: ResearchDepth.medium,
      keys: const ResearchKeys(groq: ['gsk-working']),
      sources: const [],
    );

    expect(bodies, isNotEmpty);
    for (final body in bodies) {
      expect(body['max_tokens'], 8192);
    }
  });

  test(
    'the harvested dossier is injected into the academic writer prompt',
    () async {
      final prompts = <String>[];
      final client = MockClient((request) async {
        if (request.url.host != 'api.groq.com') {
          return httpResponse({'error': 'unexpected host'}, statusCode: 500);
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final messages = body['messages'] as List;
        for (final message in messages) {
          if (message is Map && message['role'] == 'user') {
            prompts.add(message['content'] as String);
          }
        }
        return httpResponse({
          'choices': [
            {
              'message': {'content': '## Section\n\nGrounded analysis [1].'},
            },
          ],
        });
      });
      final service = ResearchService(
        client: client,
        enableFullTextHarvest: false,
      );
      addTearDown(service.close);

      await service.executePlan(
        prompt: 'أثر التغير المناخي',
        plan: '# خطة البحث\n1. الإطار النظري\n2. التحليل\n3. الخاتمة',
        path: ResearchPath.academic,
        depth: ResearchDepth.medium,
        keys: const ResearchKeys(groq: ['gsk-working']),
        sources: const [],
        evidence:
            'FULL-TEXT HARVEST DOSSIER (ar5iv, worldbank)\n'
            '3 ranked paragraphs · 12 segmented · 2600 words scanned\n\n'
            '[H1] ar5iv · 2401.01234\nRMSE 0.42 with a 37% reduction.',
      );

      expect(prompts, isNotEmpty);
      expect(
        prompts.any(
          (prompt) =>
              prompt.contains('أدلة النصوص الكاملة المحصودة') &&
              prompt.contains('RMSE 0.42 with a 37% reduction.') &&
              prompt.contains('[H1] ar5iv'),
        ),
        isTrue,
      );
    },
  );

  test(
    'a rejected max_tokens ceiling retries the same model without it',
    () async {
      final bodies = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        if (request.url.host != 'api.groq.com') {
          return httpResponse({'error': 'unexpected host'}, statusCode: 500);
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        bodies.add(body);
        if (body['max_tokens'] != null) {
          return httpResponse({
            'error': {'message': 'max_tokens is too large for this model'},
          }, statusCode: 400);
        }
        return httpResponse({
          'choices': [
            {
              'message': {'content': '## Section\n\nAnalysis [1].'},
            },
          ],
        });
      });
      final service = ResearchService(
        client: client,
        enableFullTextHarvest: false,
      );
      addTearDown(service.close);

      final result = await service.executePlan(
        prompt: 'أثر التغير المناخي',
        plan: '# خطة البحث\n1. الإطار النظري\n2. الخاتمة',
        path: ResearchPath.academic,
        depth: ResearchDepth.medium,
        keys: const ResearchKeys(groq: ['gsk-working']),
        sources: const [],
      );

      expect(bodies.first['max_tokens'], 8192);
      expect(bodies.any((body) => body['max_tokens'] == null), isTrue);
      expect(result.text, contains('Analysis'));
    },
  );
}
