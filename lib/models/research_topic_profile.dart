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
    final decoded = _decodeMap(response);
    if (decoded == null) {
      throw const FormatException('normalizer response is not JSON');
    }
    return _fromMap(topic, decoded);
  }

  /// Lenient parser used as a secondary deterministic fallback.
  ///
  /// It first tries strict JSON, then recovers the known fields from a
  /// malformed/quoted response. Returns `null` when nothing usable is found so
  /// callers can fall back to [ResearchTopicProfile.fallback] without throwing.
  static ResearchTopicProfile? tryParse(String topic, String response) {
    try {
      return ResearchTopicProfile.parse(topic, response);
    } on Object {
      // Fall through to the lenient field extractor.
    }
    final decoded = _lenientMap(response);
    if (decoded == null) return null;
    try {
      return _fromMap(topic, decoded);
    } on Object {
      return null;
    }
  }

  static ResearchTopicProfile _fromMap(
    String topic,
    Map<dynamic, dynamic> decoded,
  ) {
    final rawSubject = _read(decoded['subject']);
    final subjectEn = _read(decoded['subject_en']);
    final keywords = _dedupe([
      ..._stringList(decoded['keywords']),
      ..._stringList(decoded['keywords_ar']),
      ..._stringList(decoded['keywords_en']),
    ]);
    final arabicQueries = _dedupe(_stringList(decoded['queries_ar']));
    final englishQueries = _dedupe(_stringList(decoded['queries_en']));
    final looseQueries = _dedupe(_stringList(decoded['queries']));
    if (rawSubject.isEmpty &&
        keywords.isEmpty &&
        arabicQueries.isEmpty &&
        englishQueries.isEmpty &&
        looseQueries.isEmpty) {
      throw const FormatException('normalizer response has no topic');
    }
    final fallback = ResearchTopicProfile.fallback(
      rawSubject.isNotEmpty ? rawSubject : topic,
    );
    final subject = _cleanSubject(
      rawSubject.isNotEmpty ? rawSubject : fallback.subject,
    );
    final effectiveKeywords = keywords.isEmpty ? fallback.keywords : keywords;
    final effectiveArabic = arabicQueries.length >= 2
        ? arabicQueries
        : _dedupe([...arabicQueries, ...fallback.queries]);
    final effectiveEnglish = englishQueries.length >= 2
        ? englishQueries
        : _dedupe([
            ...englishQueries,
            if (subjectEn.isNotEmpty) ...[
              '$subjectEn academic study',
              '$subjectEn theoretical formulation',
            ],
            ...fallback.queries.where(_hasLatin),
          ]);
    final queries = _dedupe([
      ...effectiveArabic,
      ...effectiveEnglish,
      ...looseQueries,
    ]);
    if (queries.isEmpty) {
      queries.addAll(fallback.queries);
    }
    if (queries.every((query) => !_hasLatin(query)) && subjectEn.isNotEmpty) {
      queries.add(subjectEn);
    }
    return ResearchTopicProfile(
      topic: topic.trim(),
      subject: subject.isEmpty ? fallback.subject : subject,
      keywords: effectiveKeywords.take(10).toList(growable: false),
      queries: queries.take(8).toList(growable: false),
      normalized: true,
    );
  }

  static Map<dynamic, dynamic>? _decodeMap(String response) {
    final start = response.indexOf('{');
    final end = response.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    try {
      final decoded = jsonDecode(response.substring(start, end + 1));
      return decoded is Map ? decoded : null;
    } on Object {
      return null;
    }
  }

  static Map<dynamic, dynamic>? _lenientMap(String response) {
    String? field(String name) {
      final match = RegExp(
        '["\']?$name["\']?\\s*[:=]\\s*"([^"]*)"',
        caseSensitive: false,
      ).firstMatch(response);
      return match?.group(1);
    }

    List<String> listField(String name) {
      final match = RegExp(
        '["\']?$name["\']?\\s*[:=]\\s*\\[([^\\]]*)\\]',
        caseSensitive: false,
        dotAll: true,
      ).firstMatch(response);
      if (match == null) return const [];
      return RegExp(
        r'"([^"]*)"',
      ).allMatches(match.group(1)!).map((item) => item.group(1)!).toList();
    }

    final map = <String, Object?>{
      'subject': field('subject'),
      'subject_en': field('subject_en'),
      'keywords': listField('keywords'),
      'queries_ar': listField('queries_ar'),
      'queries_en': listField('queries_en'),
      'queries': listField('queries'),
    };
    final hasAny = map.values.any(
      (value) => value is List ? value.isNotEmpty : _read(value).isNotEmpty,
    );
    return hasAny ? map : null;
  }

  /// Strips casual request filler ("عايز أعرف عن", "tell me about") from the
  /// normalized subject while preserving the technical terms.
  static String _cleanSubject(String value) {
    final cleaned = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return cleaned;
    final keywords = _fallbackKeywords(cleaned);
    if (keywords.isEmpty) return cleaned;
    final joined = keywords.join(' ').trim();
    return joined.length >= 3 ? joined : cleaned;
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
