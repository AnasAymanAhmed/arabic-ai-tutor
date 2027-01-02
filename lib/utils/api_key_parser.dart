/// Recognised research/AI key providers.
enum ApiKeyProvider {
  gemini('Google Gemini'),
  groq('Groq'),
  openRouter('OpenRouter'),
  sambaNova('SambaNova Cloud'),
  mistral('Mistral AI'),
  tavily('Tavily');

  const ApiKeyProvider(this.label);

  final String label;
}

/// Keys extracted from one blob of pasted text, grouped by provider.
class ParsedApiKeys {
  const ParsedApiKeys([this._byProvider = const {}]);

  final Map<ApiKeyProvider, List<String>> _byProvider;

  List<String> of(ApiKeyProvider provider) =>
      _byProvider[provider] ?? const <String>[];

  int countOf(ApiKeyProvider provider) => of(provider).length;

  Map<ApiKeyProvider, List<String>> get byProvider =>
      Map<ApiKeyProvider, List<String>>.unmodifiable(_byProvider);

  int get total =>
      _byProvider.values.fold(0, (sum, keys) => sum + keys.length);

  bool get isEmpty => total == 0;

  /// `Google 3 · Groq 2 · Mistral 1` — providers without keys are omitted.
  String summary() => [
    for (final provider in ApiKeyProvider.values)
      if (countOf(provider) > 0) '${provider.label} ${countOf(provider)}',
  ].join(' · ');
}

/// Extracts API keys from arbitrary pasted text.
///
/// Users paste whole blocks copied from provider dashboards, chat messages or
/// password managers: labels, bullets, quotes and unrelated prose around the
/// keys. Every provider is recognised by its own token shape, so one paste can
/// fill the Gemini, Groq, OpenRouter, SambaNova, Mistral and Tavily pools at
/// once.
class ApiKeyParser {
  ApiKeyParser._();

  /// Upper bound kept per provider; the pools rotate far fewer keys than this.
  static const int maxKeysPerProvider = 5;

  static const String _geminiPrefixPattern = r'(?:AQ\.[A-Za-z0-9_\-.]+'
      r'|AIza[0-9A-Za-z_\-]{20,})';
  static const String _uuidPattern = r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-'
      r'[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}';

  static final RegExp _candidate = RegExp(
    '(?:$_geminiPrefixPattern'
    r'|gsk_[0-9A-Za-z]{20,}'
    r'|sk-or-[0-9A-Za-z\-]{10,}'
    r'|tvly-[0-9A-Za-z\-]{10,}'
    r'|sk-[0-9A-Za-z]{24,}'
    '|$_uuidPattern'
    // A bare 32-character alphanumeric token is Mistral's classic key shape.
    r'|(?<![0-9A-Za-z_\-])[0-9A-Za-z]{32}(?![0-9A-Za-z_\-]))',
  );

  static final RegExp _uuidOnly = RegExp('^$_uuidPattern\$');
  static final RegExp _bareMistral = RegExp(r'^[0-9A-Za-z]{32}$');

  /// Parses [text] into provider buckets, de-duplicated and order preserving.
  static ParsedApiKeys parse(String text) {
    if (text.trim().isEmpty) return const ParsedApiKeys();
    final buckets = <ApiKeyProvider, List<String>>{};
    final seen = <String>{};
    for (final match in _candidate.allMatches(text)) {
      final key = _clean(match.group(0)!);
      if (key.isEmpty || !seen.add(key)) continue;
      final provider = classify(key);
      if (provider == null) continue;
      final bucket = buckets.putIfAbsent(provider, () => <String>[]);
      if (bucket.length >= maxKeysPerProvider) continue;
      bucket.add(key);
    }
    return ParsedApiKeys(buckets);
  }

  /// The provider a token belongs to, or `null` when it is not a key.
  static ApiKeyProvider? classify(String key) {
    if (key.startsWith('AQ.') || key.startsWith('AIza')) {
      return ApiKeyProvider.gemini;
    }
    if (key.startsWith('gsk_')) return ApiKeyProvider.groq;
    if (key.startsWith('sk-or-')) return ApiKeyProvider.openRouter;
    if (key.startsWith('tvly-')) return ApiKeyProvider.tavily;
    if (_uuidOnly.hasMatch(key)) return ApiKeyProvider.sambaNova;
    if (key.startsWith('sk-') || _bareMistral.hasMatch(key)) {
      return ApiKeyProvider.mistral;
    }
    return null;
  }

  /// Drops sentence punctuation the token regex can capture (`AQ.…abc.`) while
  /// keeping the dots that belong to the key itself.
  // Kept local: key-shape cleaning, unrelated to ResearchText.sanitize.
  static String _clean(String raw) {
    var key = raw.trim();
    while (key.endsWith('.') && key.length > 24) {
      key = key.substring(0, key.length - 1);
    }
    return key;
  }
}
