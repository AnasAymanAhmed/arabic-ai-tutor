import 'dart:convert';

/// Normalized, topic-locked search profile.
///
/// The user prompt may be colloquial or broad, so the raw text is never sent
/// to Tavily/OpenAlex. A fast model rewrites it into a core subject plus 2-3
/// focused Arabic/English academic queries, and the resulting [keywords] are
/// used to discard off-topic results before they reach the evidence bundle.
class ResearchTopicProfile {
  final String topic;
  final String subject;
  final List<String> keywords;
  final List<String> queries;

  /// True when the profile was produced by the normalizer model.
  final bool normalized;

  const ResearchTopicProfile({
    required this.topic,
    required this.subject,
    required this.keywords,
    required this.queries,
    this.normalized = false,
  });

  factory ResearchTopicProfile.fallback(String topic) {
    final cleaned = topic.replaceAll(RegExp(r'\s+'), ' ').trim();
    final keywords = _fallbackKeywords(cleaned);
    final subject = keywords.isNotEmpty ? keywords.join(' ') : cleaned;
    return ResearchTopicProfile(
      topic: cleaned,
      subject: subject,
      keywords: keywords,
      queries: _fallbackQueries(subject, keywords),
    );
  }

  factory ResearchTopicProfile.parse(String topic, String response) {
    final start = response.indexOf('{');
    final end = response.lastIndexOf('}');
    if (start < 0 || end <= start) {
      throw const FormatException('normalizer response is not JSON');
    }
    final decoded = jsonDecode(response.substring(start, end + 1));
    if (decoded is! Map) {
      throw const FormatException('normalizer response is not an object');
    }
    final subject = _read(decoded['subject']);
    final subjectEn = _read(decoded['subject_en']);
    final keywords = _dedupe([
      ..._stringList(decoded['keywords']),
      ..._stringList(decoded['keywords_ar']),
      ..._stringList(decoded['keywords_en']),
    ]);
    final queries = _dedupe([
      ..._stringList(decoded['queries_ar']),
      ..._stringList(decoded['queries_en']),
      ..._stringList(decoded['queries']),
    ]);
    if (subject.isEmpty && keywords.isEmpty) {
      throw const FormatException('normalizer response has no topic');
    }
    final fallback = ResearchTopicProfile.fallback(
      subject.isNotEmpty ? subject : topic,
    );
    final effectiveKeywords = keywords.isEmpty ? fallback.keywords : keywords;
    final effectiveQueries = queries.isEmpty
        ? [...fallback.queries]
        : queries;
    if (effectiveQueries.every((query) => !_hasLatin(query)) &&
        subjectEn.isNotEmpty) {
      effectiveQueries.add(subjectEn);
    }
    return ResearchTopicProfile(
      topic: topic.trim(),
      subject: subject.isNotEmpty ? subject : fallback.subject,
      keywords: effectiveKeywords.take(10).toList(growable: false),
      queries: effectiveQueries.take(6).toList(growable: false),
      normalized: true,
    );
  }

  /// Lenient relevance test: a result survives when its title or abstract
  /// contains the normalized subject or enough of its core keywords.
  bool matches(String text) {
    if (keywords.isEmpty) return true;
    final haystack = _fold(text);
    if (haystack.isEmpty) return false;
    final haystackTokens = haystack
        .split(' ')
        .map(_bare)
        .where((token) => token.isNotEmpty)
        .toSet();
    for (final keyword in keywords) {
      final needle = _fold(keyword);
      if (needle.isEmpty) continue;
      if (haystack.contains(needle)) return true;
      final tokens = needle
          .split(' ')
          .where((token) => token.length >= 3)
          .map(_bare)
          .where((token) => token.isNotEmpty)
          .toList(growable: false);
      if (tokens.isEmpty) continue;
      final hits = tokens.where(haystackTokens.contains).length;
      final required = tokens.length == 1 ? 1 : (tokens.length / 2).ceil();
      if (hits >= required) return true;
    }
    return false;
  }

  /// Keeps topic-locked chapters and the usual structural sections.
  bool isRelevantChapter(String title) {
    if (matches(title)) return true;
    final folded = _fold(title);
    if (folded.isEmpty) return false;
    return _genericChapterMarkers.any(folded.contains);
  }

  static const Set<String> _stopWords = {
    'عايز',
    'عاوز',
    'عايزه',
    'ممكن',
    'اعرف',
    'أعرف',
    'معرفه',
    'حاجه',
    'حاجة',
    'شيء',
    'شىء',
    'كيف',
    'لماذا',
    'التي',
    'الذي',
    'هذا',
    'هذه',
    'على',
    'في',
    'من',
    'عن',
    'الى',
    'إلى',
    'حول',
    'كل',
    'اي',
    'أي',
    'ايه',
    'إيه',
    'ما',
    'هو',
    'هي',
    'اشرح',
    'اشرحلي',
    'ابحث',
    'ابحثلي',
    'بحث',
    'اكتب',
    'اريد',
    'أريد',
    'معلومات',
    'please',
    'tell',
    'show',
    'give',
    'want',
    'need',
    'know',
    'about',
    'explain',
    'write',
    'research',
    'information',
    'everything',
    'anything',
    'what',
    'why',
    'how',
    'the',
    'and',
    'for',
    'with',
    'from',
    'this',
    'that',
    'these',
    'those',
    'is',
    'are',
    'was',
    'were',
    'of',
    'on',
    'in',
    'to',
    'a',
    'an',
    'do',
    'does',
    'can',
    'could',
    'would',
    'should',
    'i',
    'my',
    'we',
    'our',
  };

  static final List<String> _fillerPhrases = [
    'عايز اعرف',
    'عاوز اعرف',
    'عايزه اعرف',
    'ممكن تعرفني',
    'ممكن تشرحلي',
    'كل حاجه عن',
    'كل حاجة عن',
    'كل شيء عن',
    'معلومات عن',
    'ابحث لي عن',
    'ابحثلي عن',
    'حدثني عن',
    'احكي لي عن',
    'tell me about',
    'what is',
    'what are',
    'give me',
    'i want to know',
    'i need to know',
    'can you',
    'explain to me',
  ].map(_fold).toList(growable: false);

  static final List<String> _genericChapterMarkers = [
    'مقدمة',
    'خاتمة',
    'توصيات',
    'منهجية',
    'مراجعة الأدبيات',
    'تحليل',
    'مناقشة',
    'نتائج',
    'فجوات',
    'اتجاهات',
    'تعريف',
    'تحديات',
    'ملخص',
    'إطار نظري',
    'introduction',
    'conclusion',
    'methodology',
    'literature',
    'analysis',
    'discussion',
    'results',
    'recommendations',
    'future',
    'challenges',
    'overview',
    'definition',
    'background',
    'theoretical',
    'empirical',
  ].map(_fold).toList(growable: false);

  static String _read(Object? value) => value?.toString().trim() ?? '';

  static List<String> _stringList(Object? value) {
    if (value is String) {
      return [
        for (final part in value.split(RegExp(r'[,\n;]+')))
          if (part.trim().isNotEmpty) part.trim(),
      ];
    }
    if (value is List) {
      return [
        for (final item in value.whereType<Object>())
          if (item.toString().trim().isNotEmpty) item.toString().trim(),
      ];
    }
    return const [];
  }

  static List<String> _dedupe(Iterable<String> values) {
    final seen = <String>{};
    final result = <String>[];
    for (final value in values) {
      final clean = value.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (clean.length < 2) continue;
      if (seen.add(clean.toLowerCase())) result.add(clean);
    }
    return result;
  }

  static List<String> _fallbackKeywords(String topic) {
    var folded = _fold(topic);
    for (final phrase in _fillerPhrases) {
      if (phrase.isEmpty) continue;
      folded = folded.replaceAll(phrase, ' ');
    }
    final kept = folded
        .split(' ')
        .where(
          (token) =>
              token.length >= 3 &&
              !_stopWords.contains(token) &&
              !_stopWords.contains(_bare(token)),
        )
        .toSet();
    final originals = <String>[];
    for (final raw in topic.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))) {
      final clean = raw.trim();
      if (clean.isEmpty) continue;
      final token = _fold(clean);
      if (!kept.contains(token)) continue;
      if (originals.any((item) => _fold(item) == token)) continue;
      originals.add(clean);
    }
    if (originals.isNotEmpty) {
      return originals.take(8).toList(growable: false);
    }
    final whole = topic.trim();
    return whole.isEmpty ? const [] : [whole];
  }

  static List<String> _fallbackQueries(String topic, List<String> keywords) {
    final core = keywords.join(' ').trim();
    final queries = <String>[];
    void add(String value) {
      final clean = value.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (clean.length < 3) return;
      if (queries.any((item) => item.toLowerCase() == clean.toLowerCase())) {
        return;
      }
      queries.add(clean);
    }

    if (topic.isNotEmpty) add(topic);
    if (core.isNotEmpty) {
      add('$core دراسة أكاديمية');
      add('$core academic study');
    }
    return queries.take(3).toList(growable: false);
  }

  static bool _hasLatin(String value) => RegExp('[A-Za-z]').hasMatch(value);

  static String _fold(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[\u064B-\u0652\u0670\u0640]'), '')
      .replaceAll(RegExp('[إأآ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String _bare(String token) =>
      token.startsWith('ال') && token.length > 3
      ? token.substring(2)
      : token;
}
