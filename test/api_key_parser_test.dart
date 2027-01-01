import 'package:arabic_ai_tutor/utils/api_key_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ApiKeyParser', () {
    test('extracts every provider from one messy paste', () {
      const pasted = '''
مرحبا، هذه المفاتيح التي طلبتها:

Google:
  1) AQ.Ab8RN6J8kLmN0pQrStUvWxYz1234567890abcdefg
  2) "AIzaSyD-1234567890abcdefghijklmnopqrstu"
Groq → gsk_1234567890abcdefghijklmnopqrstuvwxyzABCDEF
OpenRouter: sk-or-v1-abcdef0123456789abcdef0123456789
SambaNova: 3f2a9c1e-8b7d-4c6a-9e5f-0123456789ab
Mistral: 'sk-mistraltest0123456789abcdef'
Tavily -> tvly-dev-abcdef1234567890

شكراً!
''';

      final parsed = ApiKeyParser.parse(pasted);

      expect(parsed.countOf(ApiKeyProvider.gemini), 2);
      expect(parsed.countOf(ApiKeyProvider.groq), 1);
      expect(parsed.countOf(ApiKeyProvider.openRouter), 1);
      expect(parsed.countOf(ApiKeyProvider.sambaNova), 1);
      expect(parsed.countOf(ApiKeyProvider.mistral), 1);
      expect(parsed.countOf(ApiKeyProvider.tavily), 1);
      expect(parsed.total, 7);
      expect(parsed.of(ApiKeyProvider.groq).single, startsWith('gsk_'));
      expect(
        parsed.of(ApiKeyProvider.mistral).single,
        'sk-mistraltest0123456789abcdef',
      );
      expect(parsed.of(ApiKeyProvider.tavily).single, startsWith('tvly-'));
    });

    test('never mislabels an OpenRouter key as a Mistral key', () {
      final parsed = ApiKeyParser.parse('sk-or-v1-0123456789abcdef0123456789');
      expect(parsed.countOf(ApiKeyProvider.openRouter), 1);
      expect(parsed.countOf(ApiKeyProvider.mistral), 0);
    });

    test('de-duplicates repeated keys and keeps the first spelling', () {
      const key = 'gsk_abcdefghijklmnopqrstuvwxyz012345';
      final parsed = ApiKeyParser.parse('$key\n$key\n$key,');
      expect(parsed.countOf(ApiKeyProvider.groq), 1);
      expect(parsed.of(ApiKeyProvider.groq).single, key);
    });

    test('keeps at most five keys per provider', () {
      final pasted = [
        for (var i = 0; i < 9; i++)
          'AIzaSyD-1234567890abcdefghijklmnopqrst$i',
      ].join('\n');
      final parsed = ApiKeyParser.parse(pasted);
      expect(
        parsed.countOf(ApiKeyProvider.gemini),
        ApiKeyParser.maxKeysPerProvider,
      );
    });

    test('summarises the counts for the snackbar', () {
      const pasted = 'AQ.Ab8RN6J8kLmN0pQrStUvWxYz1234567890abcdefg\n'
          'gsk_1234567890abcdefghijklmnopqrstuvwxyzABCDEF\n'
          'gsk_0987654321zyxwvutsrqponmlkjihgfedcbaZYXWVU';
      final parsed = ApiKeyParser.parse(pasted);
      expect(parsed.summary(), 'Google Gemini 1 · Groq 2');
    });

    test('ignores prose, URLs and short tokens', () {
      const pasted = '''
انظر https://api.mistral.ai/v1/models و https://api.sambanova.ai/v1
المفتاح غير صالح هنا: abc123
''';
      final parsed = ApiKeyParser.parse(pasted);
      expect(parsed.isEmpty, isTrue);
      expect(parsed.summary(), isEmpty);
    });

    test('handles empty input without throwing', () {
      expect(ApiKeyParser.parse('').isEmpty, isTrue);
      expect(ApiKeyParser.parse('   \n\n ').isEmpty, isTrue);
    });

    test('classify recognises each documented key shape', () {
      expect(ApiKeyParser.classify('AIzaSyD-1234567890abcdefghij'), ApiKeyProvider.gemini);
      expect(ApiKeyParser.classify('AQ.Ab8RN6J8kLmN0pQrStUvWxYz1'), ApiKeyProvider.gemini);
      expect(ApiKeyParser.classify('gsk_1234567890abcdefghijkl'), ApiKeyProvider.groq);
      expect(ApiKeyParser.classify('sk-or-v1-0123456789abcdef'), ApiKeyProvider.openRouter);
      expect(ApiKeyParser.classify('tvly-dev-0123456789abcdef'), ApiKeyProvider.tavily);
      expect(
        ApiKeyParser.classify('3f2a9c1e-8b7d-4c6a-9e5f-0123456789ab'),
        ApiKeyProvider.sambaNova,
      );
      expect(
        ApiKeyParser.classify('sk-mistraltest0123456789abcdef'),
        ApiKeyProvider.mistral,
      );
      expect(ApiKeyParser.classify('not-a-key'), isNull);
    });
  });
}
