import '../utils/research_text.dart';

/// One of Engine 1's parallel English retrieval angles.
class ResearchAngle {
  const ResearchAngle({
    required this.id,
    required this.label,
    required this.query,
    this.fromYear,
  });

  /// Stable identifier: `theory`, `empirical`, `critical` or `recent`.
  final String id;

  /// Human readable label used in the trace log.
  final String label;
  final String query;

  /// Publication floor for sources that filter by year (`recent` only).
  final int? fromYear;
}

/// Expands one research topic into four English search angles without spending
/// a single LLM token: the topic's own Latin keywords are combined with fixed
/// methodological suffixes.
///
/// The four angles are fired in parallel by the 10-source harvester, so each
/// one stays short (4–6 words) — academic APIs AND every term and long natural
/// language questions return nothing.
class ResearchQueryAngles {
  const ResearchQueryAngles._();

  static const String theory = 'theory';
  static const String empirical = 'empirical';
  static const String critical = 'critical';
  static const String recent = 'recent';

  static const int recentFromYear = 2024;

  /// English suffix vocabulary per angle. Kept generic on purpose so it works
  /// for any field instead of hard-coding a single domain.
  static const Map<String, List<String>> suffixes = {
    theory: ['mathematical formulation', 'theoretical model'],
    empirical: ['empirical benchmark evaluation', 'simulation study'],
    critical: ['limitations failure modes', 'critical review'],
    recent: ['recent advances', 'state of the art'],
  };

  static List<ResearchAngle> expand(
    String topic, {
    List<String> seeds = const [],
    int maxKeywords = 2,
  }) {
    final base = _keywords(topic, seeds, maxKeywords);
    return [
      for (final id in const [theory, empirical, critical, recent])
        ResearchAngle(
          id: id,
          label: _label(id),
          query: _query(base, suffixes[id]!.first),
          fromYear: id == recent ? recentFromYear : null,
        ),
    ];
  }

  /// The topic's Latin content words, falling back to the caller's English
  /// seeds when the topic itself is Arabic-only.
  static List<String> _keywords(
    String topic,
    List<String> seeds,
    int maxKeywords,
  ) {
    final words = <String>[];
    void addAll(Iterable<String> values) {
      for (final word in values) {
        if (words.length >= maxKeywords) return;
        if (!words.contains(word)) words.add(word);
      }
    }

    addAll(ResearchText.englishKeywords(topic, maxWords: maxKeywords));
    for (final seed in seeds) {
      if (words.length >= maxKeywords) break;
      if (!ResearchText.hasLatin(seed)) continue;
      addAll(ResearchText.englishKeywords(seed, maxWords: maxKeywords));
    }
    if (words.isEmpty) {
      addAll(const ['research', 'analysis']);
    }
    return words;
  }

  static String _query(List<String> base, String suffix) {
    final words = <String>[...base];
    for (final word in suffix.split(' ')) {
      if (word.trim().isEmpty) continue;
      if (!words.any((item) => item.toLowerCase() == word.toLowerCase())) {
        words.add(word);
      }
    }
    return words.take(6).join(' ');
  }

  static String _label(String id) => switch (id) {
    theory => 'المحور النظري/الرياضي',
    empirical => 'المحور التجريبي/القياسي',
    critical => 'المحور النقدي/حدود الصلاحية',
    recent => 'أحدث التطورات (≥ $recentFromYear)',
    _ => id,
  };
}
