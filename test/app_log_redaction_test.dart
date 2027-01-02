import 'package:arabic_ai_tutor/utils/app_log.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemorySink implements AppLogSink {
  final List<String> lines = <String>[];

  @override
  Future<void> append(String line) async => lines.add(line);

  @override
  Future<void> clear() async => lines.clear();

  @override
  Future<String> readAll() async => lines.join('\n');
}

/// A fake credential built at run time so no literal-looking key is committed.
String _token(String prefix, int length) =>
    '$prefix${List.generate(length, (index) => 'abcdefghijklmnopqrstuvwxyz0123456789'[index % 36]).join()}';

void main() {
  late _MemorySink sink;

  setUp(() {
    AppLog.debugReset();
    sink = _MemorySink();
    AppLog.debugSetSink(sink);
  });

  tearDown(AppLog.debugReset);

  final secrets = <String, String>{
    'google AIza': _token('AIza', 35),
    'google AQ.': _token('AQ.', 30),
    'groq gsk_': _token('gsk_', 30),
    'openrouter sk-or-': _token('sk-or-', 24),
    'mistral sk-': _token('sk-', 30),
    'tavily tvly-': _token('tvly-', 24),
    'sambanova uuid': '123e4567-e89b-42d3-a456-426614174000',
    'bare 32': 'abcdefghijklmnopqrstuvwxyz123456',
  };

  secrets.forEach((label, secret) {
    test('masks a $label credential', () async {
      AppLog.error('provider', 'request failed with $secret inside');
      await AppLog.flush();

      final exported = AppLog.exportText();
      expect(exported, isNot(contains(secret)));
      expect(sink.lines.join('\n'), isNot(contains(secret)));
      expect(exported, contains(AppLog.redactionMark));
    });
  });

  test('masks a query string secret', () async {
    AppLog.info(
      'network',
      'GET https://api.example.com/v1?key=super-secret-value&model=gemini',
    );
    await AppLog.flush();

    final exported = AppLog.exportText();
    expect(exported, isNot(contains('super-secret-value')));
    expect(exported, contains('model=gemini'));
  });

  test('masks every query parameter name it knows', () async {
    for (final name in ['key', 'api_key', 'apikey', 'access_token', 'token']) {
      AppLog.debugReset();
      AppLog.debugSetSink(sink);
      AppLog.info('network', 'https://host/path?$name=hidden-value-123&x=1');
      await AppLog.flush();
      expect(
        AppLog.exportText(),
        isNot(contains('hidden-value-123')),
        reason: name,
      );
    }
  });

  test('masks an Authorization header value', () async {
    AppLog.error(
      'provider',
      'failed',
      message: 'Authorization: Bearer header-secret-987',
    );
    await AppLog.flush();

    expect(AppLog.exportText(), isNot(contains('header-secret-987')));
  });

  test('masks the provider field too', () async {
    AppLog.error(
      'provider',
      'failed',
      provider: secrets['google AIza']!,
    );
    await AppLog.flush();

    expect(AppLog.exportText(), isNot(contains(secrets['google AIza']!)));
  });

  test('exportText keeps no fragment of any secret', () async {
    for (final secret in secrets.values) {
      AppLog.error('provider', 'boom $secret', stack: StackTrace.current);
    }
    await AppLog.flush();

    final exported = AppLog.exportText();
    for (final secret in secrets.values) {
      for (final fragment in [
        secret.substring(0, 4),
        secret.substring(4, 12),
        secret.substring(12),
      ]) {
        expect(exported, isNot(contains(fragment)));
      }
    }
  });
}
