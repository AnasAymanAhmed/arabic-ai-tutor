import '../models/chat_attachment.dart';
import '../models/research_evidence_drawer.dart';
import '../models/research_topic_profile.dart';
import 'curriculum_context_service.dart';
import 'research_search_providers.dart';

typedef ResearchCompletion =
    Future<String> Function(String system, String user, int keyOffset);

class ResearchQuestion {
  final String id;
  final String text;
  final String focus;

  const ResearchQuestion({
    required this.id,
    required this.text,
    required this.focus,
  });

  Map<String, dynamic> toJson() => {'id': id, 'text': text, 'focus': focus};

  factory ResearchQuestion.fromJson(Map value) => ResearchQuestion(
    id: value['id'] as String? ?? 'q',
    text: value['text'] as String? ?? '',
    focus: value['focus'] as String? ?? '',
  );
}

class ResearchChapter {
  final String title;
  final String focus;
  final List<int> cardNumbers;

  const ResearchChapter({
    required this.title,
    this.focus = '',
    this.cardNumbers = const [],
  });

  ResearchChapter copyWith({
    String? title,
    String? focus,
    List<int>? cardNumbers,
  }) => ResearchChapter(
    title: title ?? this.title,
    focus: focus ?? this.focus,
    cardNumbers: cardNumbers ?? this.cardNumbers,
  );

  Map<String, dynamic> toJson() => {
    'title': title,
    'focus': focus,
    'cardNumbers': cardNumbers,
  };

  factory ResearchChapter.fromJson(Map value) => ResearchChapter(
    title: value['title'] as String? ?? 'فصل',
    focus: value['focus'] as String? ?? '',
    cardNumbers:
        (value['cardNumbers'] as List?)?.whereType<int>().toList() ?? const [],
  );
}

class ResearchPlan {
  final String title;
  final String pathName;
  final String depthName;
  final List<ResearchQuestion> questions;
  final List<ResearchChapter> chapters;
  final String methodology;
  final String temporalScope;

  const ResearchPlan({
    required this.title,
    required this.pathName,
    required this.depthName,
    this.questions = const [],
    this.chapters = const [],
    this.methodology = '',
    this.temporalScope = '',
  });

  ResearchPlan copyWith({
    String? title,
    List<ResearchQuestion>? questions,
    List<ResearchChapter>? chapters,
    String? methodology,
    String? temporalScope,
  }) => ResearchPlan(
    title: title ?? this.title,
    pathName: pathName,
    depthName: depthName,
    questions: questions ?? this.questions,
    chapters: chapters ?? this.chapters,
    methodology: methodology ?? this.methodology,
    temporalScope: temporalScope ?? this.temporalScope,
  );

  String toMarkdown({bool includeFocus = true}) {
    final buffer = StringBuffer()
      ..writeln('# خطة البحث: $title')
      ..writeln();
    for (var index = 0; index < chapters.length; index++) {
      final chapter = chapters[index];
      buffer.write('${index + 1}. ${chapter.title}');
      if (includeFocus && chapter.focus.trim().isNotEmpty) {
        buffer.write(' — ${chapter.focus.trim()}');
      }
      buffer.writeln();
    }
    return buffer.toString().trim();
  }

  Map<String, dynamic> toJson() => {
    'title': title,
    'path': pathName,
    'depth': depthName,
    'questions': questions.map((question) => question.toJson()).toList(),
    'chapters': chapters.map((chapter) => chapter.toJson()).toList(),
    'methodology': methodology,
    'temporalScope': temporalScope,
  };

  factory ResearchPlan.fromJson(Map value) => ResearchPlan(
    title: value['title'] as String? ?? 'بحث',
    pathName: value['path'] as String? ?? 'academic',
    depthName: value['depth'] as String? ?? 'low',
    questions:
        (value['questions'] as List?)
            ?.whereType<Map>()
            .map(ResearchQuestion.fromJson)
            .toList() ??
        const [],
    chapters:
        (value['chapters'] as List?)
            ?.whereType<Map>()
            .map(ResearchChapter.fromJson)
            .toList() ??
        const [],
    methodology: value['methodology'] as String? ?? '',
    temporalScope: value['temporalScope'] as String? ?? '',
  );

  static ResearchPlan fromMarkdown(
    String markdown, {
    required String topic,
    required String pathName,
    required String depthName,
    List<ResearchQuestion> questions = const [],
    List<ResearchChapter> fallbackChapters = const [],
  }) {
    final chapters = <ResearchChapter>[];
    final forbidden = RegExp(
      r'(جدول|تحذير|تنبيه|⚠️|هام|Important|Warning|Table)',
      caseSensitive: false,
    );
    for (final rawLine in markdown.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#') || line.startsWith('|')) {
        continue;
      }
      if (RegExp(r'^[-*_]{3,}$').hasMatch(line)) continue;
      final match = RegExp(
        r'^(?:\d{1,2}[.)\-]|[-*•])\s+(.+)$',
      ).firstMatch(line);
      if (match == null) continue;
      var title = match
          .group(1)!
          .replaceAll(RegExp(r'\*\*|__|`'), '')
          .replaceAll(RegExp(r'\[[^\]]*\]\([^)]*\)'), '')
          .trim();
      if (title.isEmpty || forbidden.hasMatch(title)) continue;
      var focus = '';
      for (final separator in [' — ', ' – ', ' - ', ':', '：']) {
        final index = title.indexOf(separator);
        if (index > 2 && index < title.length - 2) {
          focus = title.substring(index + separator.length).trim();
          title = title.substring(0, index).trim();
          break;
        }
      }
      title = title.replaceAll(RegExp(r'[:：.]$'), '').trim();
      if (title.length > 90) title = '${title.substring(0, 90).trim()}…';
      if (title.isEmpty) continue;
      chapters.add(ResearchChapter(title: title, focus: focus));
      if (chapters.length >= 12) break;
    }
    final effective = chapters.length >= 2
        ? chapters
        : fallbackChapters.isNotEmpty
        ? fallbackChapters
        : const [
            ResearchChapter(title: 'المقدمة والإطار العام'),
            ResearchChapter(title: 'التحليل والمناقشة'),
            ResearchChapter(title: 'الخاتمة والتوصيات'),
          ];
    final heading = RegExp(
      r'^#{1,3}\s*(?:خطة البحث[:：]?\s*)?(.+)$',
      multiLine: true,
    ).firstMatch(markdown)?.group(1);
    return ResearchPlan(
      title: heading != null && heading.trim().length > 4
          ? heading.trim()
          : topic,
      pathName: pathName,
      depthName: depthName,
      questions: questions,
      chapters: effective,
      methodology: 'تحليل الأدلة المتاحة ومقارنتها زمنيًا ونقديًا.',
      temporalScope: 'يركّز على أحدث الأدلة مع سياق تاريخي عند الحاجة.',
    );
  }
}

class ResearchPackage {
  final ResearchPlan plan;
  final List<ResearchEvidenceCard> cards;
  final List<String> gaps;
  final List<String> conflicts;
  final CurriculumMatch? curriculum;
  final int round;
  final List<String> queries;
  final List<String> errors;

  const ResearchPackage({
    required this.plan,
    required this.cards,
    this.gaps = const [],
    this.conflicts = const [],
    this.curriculum,
    this.round = 1,
    this.queries = const [],
    this.errors = const [],
  });

  int get fullTextCount => cards.where((card) => card.hasFullText).length;

  int get abstractCount => cards.where((card) => card.hasAbstract).length;

  ResearchEvidenceDrawer get drawer => ResearchEvidenceDrawer(cards);

  String get evidenceText => drawer.evidence;

  String get evidenceSummary => drawer.evidenceSummary;

  ResearchPackage copyWith({
    ResearchPlan? plan,
    List<ResearchEvidenceCard>? cards,
    List<String>? gaps,
    List<String>? conflicts,
    CurriculumMatch? curriculum,
    int? round,
    List<String>? queries,
    List<String>? errors,
  }) => ResearchPackage(
    plan: plan ?? this.plan,
    cards: cards ?? this.cards,
    gaps: gaps ?? this.gaps,
    conflicts: conflicts ?? this.conflicts,
    curriculum: curriculum ?? this.curriculum,
    round: round ?? this.round,
    queries: queries ?? this.queries,
    errors: errors ?? this.errors,
  );

  List<ResearchChapter> assignCards() {
    if (cards.isEmpty || plan.chapters.isEmpty) return plan.chapters;
    final assigned = <ResearchChapter>[];
    for (var index = 0; index < plan.chapters.length; index++) {
      final chapter = plan.chapters[index];
      final count = _cardsPerChapter(plan.depthName);
      final numbers = <int>[];
      for (var offset = 0; offset < count; offset++) {
        final card = cards[(index * count + offset) % cards.length];
        if (!numbers.contains(card.number)) numbers.add(card.number);
      }
      assigned.add(chapter.copyWith(cardNumbers: numbers));
    }
    return assigned;
  }

  List<ResearchEvidenceCard> cardsFor(ResearchChapter chapter) {
    if (cards.isEmpty) return const [];
    final byNumber = {for (final card in cards) card.number: card};
    final selected = [
      for (final number in chapter.cardNumbers)
        if (byNumber[number] != null) byNumber[number]!,
    ];
    if (selected.isNotEmpty) return selected;
    final count = _cardsPerChapter(plan.depthName);
    final index = plan.chapters.indexWhere((item) => item.title == chapter.title);
    return [
      for (var offset = 0; offset < count; offset++)
        cards[((index < 0 ? 0 : index) * count + offset) % cards.length],
    ];
  }

  static int _cardsPerChapter(String depthName) {
    if (depthName == 'high') return 6;
    if (depthName == 'medium') return 4;
    return 3;
  }

  List<Map<String, dynamic>> toSourceMaps() => [
    for (final card in cards)
      {
        'title': card.title,
        if (card.uri != null) 'uri': card.uri,
        if (card.excerpt != null) 'snippet': _shorten(card.excerpt!, 600),
        'type': card.type,
        'kind': card.kind,
        if (card.authors.isNotEmpty) 'authors': card.authors,
        if (card.year != null) 'year': card.year,
        if (card.venue != null) 'venue': card.venue,
        if (card.provider != null) 'provider': card.provider,
        if (card.credibility != null) 'credibility': card.credibility,
      },
  ];

  Map<String, dynamic> toJson() => {
    'plan': plan.toJson(),
    'cards': cards.map((card) => card.toJson()).toList(),
    'gaps': gaps,
    'conflicts': conflicts,
    if (curriculum != null) 'curriculum': curriculum!.toJson(),
    'round': round,
    'queries': queries,
    'errors': errors,
  };

  factory ResearchPackage.fromJson(Map value) => ResearchPackage(
    plan: ResearchPlan.fromJson(
      (value['plan'] as Map?)?.cast<String, dynamic>() ?? const {},
    ),
    cards:
        (value['cards'] as List?)
            ?.whereType<Map>()
            .map(ResearchEvidenceCard.fromJson)
            .toList(growable: false) ??
        const [],
    gaps: (value['gaps'] as List?)?.whereType<String>().toList() ?? const [],
    conflicts:
        (value['conflicts'] as List?)?.whereType<String>().toList() ?? const [],
    curriculum: value['curriculum'] is Map
        ? CurriculumMatch.fromJson(value['curriculum'] as Map)
        : null,
    round: value['round'] as int? ?? 1,
    queries: (value['queries'] as List?)?.whereType<String>().toList() ?? const [],
    errors: (value['errors'] as List?)?.whereType<String>().toList() ?? const [],
  );

  static String _shorten(String text, int limit) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.length <= limit) return clean;
    return '${clean.substring(0, limit).trimRight()}…';
  }
}

class EvidenceAssessment {
  final List<String> gaps;
  final List<String> conflicts;

  const EvidenceAssessment({this.gaps = const [], this.conflicts = const []});
}

class SourceEvaluator {
  const SourceEvaluator();

  ResearchEvidenceCard evaluate(ResearchEvidenceCard card) {
    var score = 0.3;
    if (card.type == 'academic') score += 0.3;
    if (card.type == 'official') score += 0.18;
    final host = Uri.tryParse(card.uri ?? '')?.host.toLowerCase() ?? '';
    if (host.contains('doi.org') ||
        host.contains('pubmed') ||
        host.contains('ncbi.nlm.nih.gov') ||
        host.contains('nature.com') ||
        host.contains('science.org') ||
        host.contains('arxiv.org') ||
        host.contains('springer.com') ||
        host.contains('sciencedirect.com')) {
      score += 0.18;
    }
    if (host.endsWith('.gov') ||
        host.endsWith('.edu') ||
        host.contains('.ac.') ||
        host.contains('.gov.') ||
        host.contains('who.int') ||
        host.contains('un.org') ||
        host.contains('unesco.org') ||
        host.contains('worldbank.org')) {
      score += 0.12;
    }
    if (card.hasFullText) score += 0.06;
    if (card.hasAbstract) score += 0.03;
    final currentYear = DateTime.now().year;
    final year = card.year;
    if (year == null) {
      score -= 0.15;
    } else {
      final age = currentYear - year;
      if (age <= 2) {
        score += 0.2;
      } else if (age <= 5) {
        score += 0.1;
      } else if (age <= 10) {
        score += 0;
      } else if (age <= 20) {
        score -= 0.05;
      } else {
        score -= 0.12;
      }
    }
    final clamped = score.clamp(0.0, 1.0).toDouble();
    final label = clamped >= 0.72
        ? 'عالية'
        : clamped >= 0.52
        ? 'متوسطة'
        : 'منخفضة';
    return card.copyWith(score: clamped, credibility: label);
  }

  EvidenceAssessment assess({
    required List<ResearchEvidenceCard> cards,
    required List<ResearchQuestion> questions,
    required int targetCards,
    required bool academic,
  }) {
    final gaps = <String>[];
    final conflicts = <String>[];
    final currentYear = DateTime.now().year;
    if (cards.isEmpty) {
      return const EvidenceAssessment(
        gaps: ['🕳️ لم يتم جمع أي أدلة؛ أعد البحث بمصادر إضافية.'],
      );
    }
    final recent = cards.where((card) {
      final year = card.year;
      return year != null && currentYear - year <= 3;
    }).length;
    if (recent == 0) {
      gaps.add('🕳️ فجوة زمنية: لا توجد أدلة منشورة خلال آخر 3 سنوات.');
    }
    if (academic && !cards.any((card) => card.type == 'academic')) {
      gaps.add('🏛️ لا توجد دراسات أكاديمية محكّمة؛ أضف مصادر من OpenAlex.');
    }
    if (!cards.any((card) => card.type == 'official')) {
      gaps.add('🏛️ لا توجد مصادر رسمية (حكومية أو دولية) لدعم الأرقام.');
    }
    final fullText = cards.where((card) => card.hasFullText).length;
    if (fullText < (cards.length / 3).ceil()) {
      gaps.add('📄 أغلب البطاقات ملخصات أو مقتطفات فقط؛ ينقص النص الكامل.');
    }
    if (cards.length < (targetCards * 2 / 3).round()) {
      gaps.add(
        '📚 عدد الأدلة ${cards.length} أقل من المستهدف $targetCards بطاقة.',
      );
    }
    for (final question in questions) {
      final tokens = _significantTokens(question.text);
      if (tokens.isEmpty) continue;
      final covered = cards.any((card) {
        final content = card.content;
        final haystack =
            '${card.title} ${card.query ?? ''} '
            '${content.length > 500 ? content.substring(0, 500) : content}'
                .toLowerCase();
        return tokens.any((token) => haystack.contains(token));
      });
      if (!covered) {
        final text = question.text.length > 70
            ? '${question.text.substring(0, 70)}…'
            : question.text;
        gaps.add('❓ سؤال بلا أدلة كافية: $text');
      }
      if (gaps.length >= 7) break;
    }
    final rise = [
      'زيادة',
      'ارتفاع',
      'نمو',
      'تحسن',
      'increase',
      'rise',
      'growth',
    ];
    final fall = [
      'انخفاض',
      'تراجع',
      'نقص',
      'تدهور',
      'decline',
      'decrease',
      'drop',
    ];
    for (var i = 0; i < cards.length && conflicts.length < 3; i++) {
      for (var j = i + 1; j < cards.length && conflicts.length < 3; j++) {
        final first = cards[i].content.toLowerCase();
        final second = cards[j].content.toLowerCase();
        final firstRise = rise.any(first.contains);
        final firstFall = fall.any(first.contains);
        final secondRise = rise.any(second.contains);
        final secondFall = fall.any(second.contains);
        if (!((firstRise && secondFall) || (firstFall && secondRise))) {
          continue;
        }
        final firstTokens = _significantTokens(cards[i].title);
        final secondTokens = _significantTokens(cards[j].title);
        final shared = firstTokens.where(secondTokens.contains).take(2).toList();
        if (shared.isEmpty) continue;
        conflicts.add(
          '⚖️ تعارض محتمل بين [${cards[i].number}] و[${cards[j].number}] '
          'حول «${shared.join('، ')}»؛ راجع الاتجاه والأرقام في النص.',
        );
      }
    }
    return EvidenceAssessment(gaps: gaps, conflicts: conflicts);
  }

  static List<String> _significantTokens(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
      .split(RegExp(r'\s+'))
      .where((token) => token.length >= 4)
      .where(
        (token) => !{
          'this',
          'that',
          'with',
          'from',
          'about',
          'what',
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
        }.contains(token),
      )
      .toSet()
      .toList(growable: false);
}

class EvidenceCollection {
  final List<ResearchEvidenceCard> cards;
  final List<String> errors;
  final List<String> queries;

  const EvidenceCollection({
    this.cards = const [],
    this.errors = const [],
    this.queries = const [],
  });
}

class EvidenceCollector {
  EvidenceCollector({
    required this.providers,
    this.evaluator = const SourceEvaluator(),
  });

  final ResearchSearchProviders providers;
  final SourceEvaluator evaluator;

  Future<EvidenceCollection> collect({
    required String topic,
    required List<ResearchQuestion> questions,
    List<String> tavilyKeys = const [],
    List<String> googleKeys = const [],
    List<String> googleQueries = const [],
    List<String> searchQueries = const [],
    ResearchTopicProfile? topicProfile,
    int targetCards = 12,
    bool deep = true,
    bool includeTavily = true,
    bool includeOpenAlex = true,
    bool includeGoogle = true,
    List<ChatAttachment> attachments = const [],
    List<ResearchEvidenceCard> existingCards = const [],
    void Function(String stage)? onProgress,
  }) async {
    final results = await providers.gather(
      topic: topic,
      questions: questions.map((question) => question.text).toList(),
      tavilyKeys: tavilyKeys,
      googleKeys: googleKeys,
      googleQueries: googleQueries,
      searchQueries: searchQueries,
      topicProfile: topicProfile,
      targetCards: targetCards,
      deep: deep,
      includeTavily: includeTavily,
      includeOpenAlex: includeOpenAlex,
      includeGoogle: includeGoogle,
      onProgress: onProgress,
    );
    final profile = topicProfile;
    final searchCards = profile == null
        ? results.sources
        : [
            for (final card in results.sources)
              if (profile.matches('${card.title} ${card.content}')) card,
          ];
    if (profile != null && searchCards.length != results.sources.length) {
      onProgress?.call(
        '🧹 تنقية النتائج: أُبقيت ${searchCards.length} من '
        '${results.sources.length} نتيجة مرتبطة بالموضوع',
      );
    }
    final merged = <ResearchEvidenceCard>[
      ...existingCards,
      ...searchCards,
      ..._pdfCards(attachments),
    ];
    final unique = <ResearchEvidenceCard>[];
    final seen = <String>{};
    for (final card in merged) {
      final key = ResearchSearchProviders.canonicalKey(card);
      if (key.isEmpty || !seen.add(key)) continue;
      unique.add(evaluator.evaluate(card));
    }
    unique.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return (b.year ?? 0).compareTo(a.year ?? 0);
    });
    final preservedKeys = existingCards
        .map(ResearchSearchProviders.canonicalKey)
        .where((key) => key.isNotEmpty)
        .toSet();
    final preserved = unique
        .where((card) {
          return preservedKeys.contains(
            ResearchSearchProviders.canonicalKey(card),
          );
        })
        .toList(growable: false);
    final fresh = unique.where((card) => !preserved.contains(card));
    final limited = <ResearchEvidenceCard>[
      ...preserved,
      ...fresh,
    ].take(targetCards).toList(growable: false);
    final drawer = ResearchEvidenceDrawer(limited);
    onProgress?.call('🧪 تقييم المصادر: ${drawer.evidenceSummary}');
    return EvidenceCollection(
      cards: drawer.cards,
      errors: results.errors,
      queries: results.queries,
    );
  }

  List<ResearchEvidenceCard> _pdfCards(List<ChatAttachment> attachments) {
    final cards = <ResearchEvidenceCard>[];
    for (final attachment in attachments.where(
      (item) => item.isPdfText && (item.textContent ?? '').trim().isNotEmpty,
    )) {
      final name =
          attachment.fileName ?? attachment.pdfName ?? 'ملف PDF مرفق';
      final text = attachment.textContent!
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (text.isEmpty) continue;
      final chunks = _chunks(text, researchCardContentBudget).take(3).toList();
      for (var index = 0; index < chunks.length; index++) {
        cards.add(
          ResearchEvidenceCard(
            number: 1,
            title: '$name — مقتطف ${index + 1}',
            excerpt: _shorten(chunks[index], 900),
            type: 'file',
            kind: 'pdf',
            fullText: chunks[index],
            provider: 'pdf',
          ),
        );
      }
    }
    return cards;
  }

  static List<String> _chunks(String text, int size) {
    final chunks = <String>[];
    var start = 0;
    while (start < text.length && chunks.length < 4) {
      if (text.length - start <= size) {
        chunks.add(text.substring(start).trim());
        break;
      }
      var end = start + size;
      final space = text.lastIndexOf(' ', end);
      if (space > start + size ~/ 2) end = space;
      chunks.add(text.substring(start, end).trim());
      start = end + 1;
    }
    return chunks;
  }

  static String _shorten(String text, int limit) {
    if (text.length <= limit) return text;
    return '${text.substring(0, limit).trimRight()}…';
  }
}


class AdaptiveResearcher {
  const AdaptiveResearcher({required this.collector});

  final EvidenceCollector collector;

  Future<EvidenceCollection> expand({
    required String topic,
    required ResearchPackage package,
    List<String> tavilyKeys = const [],
    List<String> googleKeys = const [],
    ResearchTopicProfile? topicProfile,
    int extraCards = 8,
    List<ChatAttachment> attachments = const [],
    bool includeTavily = true,
    bool includeOpenAlex = true,
    bool includeGoogle = true,
    void Function(String stage)? onProgress,
  }) async {
    final subject = topicProfile?.subject ?? topic;
    final queries = <String>[];
    void add(String query) {
      final clean = query.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (clean.length < 6) return;
      if (queries.any((item) => item == clean)) return;
      queries.add(clean);
    }

    for (final gap in package.gaps) {
      if (gap.contains('زمنية')) {
        add('$subject أحدث الدراسات والتقارير 2025 2026');
      } else if (gap.contains('محكّمة') || gap.contains('محكم')) {
        add('$subject systematic review meta-analysis peer reviewed');
      } else if (gap.contains('رسمية')) {
        add('$subject official report statistics');
      } else if (gap.contains('النص الكامل')) {
        add('$subject full text pdf study');
      } else if (gap.contains('سؤال بلا أدلة')) {
        final index = gap.indexOf(':');
        if (index >= 0) add(gap.substring(index + 1).trim());
      } else {
        add('$subject أدلة إضافية ودراسات حديثة');
      }
      if (queries.length >= 4) break;
    }
    final covered = package.cards
        .map((card) => card.query ?? '')
        .join(' ')
        .toLowerCase();
    for (final chapter in package.plan.chapters) {
      if (queries.length >= 5) break;
      final title = chapter.title.toLowerCase();
      if (covered.contains(title)) continue;
      add('$subject ${chapter.title}');
    }
    if (queries.isEmpty) {
      add('$subject أحدث الدراسات والأدلة العلمية');
    }
    onProgress?.call('🧭 الباحث التكيفي: استكمال ${queries.length} استعلامات');
    return collector.collect(
      topic: subject,
      searchQueries: queries,
      topicProfile: topicProfile,
      questions: [
        for (var index = 0; index < queries.length; index++)
          ResearchQuestion(
            id: 'x${index + 1}',
            text: queries[index],
            focus: 'سد النواقص',
          ),
      ],
      tavilyKeys: tavilyKeys,
      googleKeys: googleKeys,
      targetCards: package.cards.length + extraCards,
      deep: true,
      includeTavily: includeTavily,
      includeOpenAlex: includeOpenAlex,
      includeGoogle: includeGoogle,
      attachments: attachments,
      existingCards: package.cards,
      onProgress: onProgress,
    );
  }
}

class ResearchPlanner {
  const ResearchPlanner();

  List<ResearchQuestion> buildQuestions({
    required String topic,
    required String pathName,
    required CurriculumMatch? curriculum,
  }) {
    if (pathName == 'academic') {
      final latin = RegExp(r'[A-Za-z]').allMatches(topic).length;
      final arabic = RegExp(r'[\u0600-\u06FF]').allMatches(topic).length;
      final isEnglish = latin > arabic && latin > 0;
      return isEnglish
          ? [
              ResearchQuestion(
                id: 'q1',
                text: '$topic foundational theory survey review definitions',
                focus: 'Foundational Theory & Surveys',
              ),
              ResearchQuestion(
                id: 'q2',
                text: '$topic mathematical formulation inference algorithm complexity',
                focus: 'Mathematical Formulation & Inference Mechanics',
              ),
              ResearchQuestion(
                id: 'q3',
                text: '$topic empirical benchmark comparative study datasets evaluation',
                focus: 'Empirical Benchmarks & Comparative Studies',
              ),
              ResearchQuestion(
                id: 'q4',
                text: '$topic limitations open problems recent advances 2023 2024 2025 2026',
                focus: 'Recent Frontiers & Open Limitations (2023–2026)',
              ),
            ]
          : [
              ResearchQuestion(
                id: 'q1',
                text: 'الأساس النظري والمسوحات المرجعية والتعريفات الرسمية لـ«$topic»',
                focus: 'الأساس النظري والمسوحات المرجعية',
              ),
              ResearchQuestion(
                id: 'q2',
                text: 'الصياغة الرياضية وخوارزميات الاستدلال والتعقيد الحسابي لـ«$topic»',
                focus: 'الصياغة الرياضية وآليات الاستدلال',
              ),
              ResearchQuestion(
                id: 'q3',
                text: 'المقارنات المعيارية والتجريبية ومقاييس التقييم في «$topic»',
                focus: 'المقارنات المعيارية والدراسات التطبيقية',
              ),
              ResearchQuestion(
                id: 'q4',
                text: 'التطورات الحديثة والقيود المنهجية والفجوات البحثية 2023-2026 في «$topic»',
                focus: 'الحدود الحديثة والفجوات المفتوحة (2023–2026)',
              ),
            ];
    }
    final questions = <ResearchQuestion>[
      ResearchQuestion(
        id: 'q1',
        text: 'ما التعريف الدقيق والأساس العلمي لـ«$topic»؟',
        focus: 'التعريف والإطار النظري',
      ),
      ResearchQuestion(
        id: 'q2',
        text: 'ما أحدث الأدلة والإحصاءات الموثقة حول «$topic»؟',
        focus: 'الأدلة والأرقام الحديثة',
      ),
      ResearchQuestion(
        id: 'q3',
        text: 'ما الدراسات الأكاديمية المحكّمة التي تناولت «$topic»؟',
        focus: 'الأدبيات الأكاديمية',
      ),
      ResearchQuestion(
        id: 'q4',
        text: 'ما التطبيقات والتحديات والآثار العملية لـ«$topic»؟',
        focus: 'التطبيقات والتحديات',
      ),
    ];
    for (final concept in (curriculum?.concepts ?? const []).take(2)) {
      questions.add(
        ResearchQuestion(
          id: 'q${questions.length + 1}',
          text: 'ما علاقة «$concept» بموضوع «$topic»؟',
          focus: 'ربط المنهج بالبحث',
        ),
      );
    }
    return questions.take(6).toList(growable: false);
  }

  Future<ResearchPlan> build({
    required String topic,
    required String pathName,
    required String depthName,
    required CurriculumMatch? curriculum,
    required List<ResearchEvidenceCard> cards,
    required int chapterCount,
    required ResearchCompletion complete,
    required void Function(String stage) onProgress,
    ResearchTopicProfile? topicProfile,
  }) async {
    final subject = (topicProfile?.subject.trim().isNotEmpty ?? false)
        ? topicProfile!.subject.trim()
        : topic;
    final questions = buildQuestions(
      topic: subject,
      pathName: pathName,
      curriculum: curriculum,
    );
    onProgress('📝 إعداد خطة $chapterCount فصلاً');
    final relevantCards = topicProfile == null
        ? cards
        : [
            for (final card in cards)
              if (topicProfile.matches('${card.title} ${card.content}')) card,
          ];
    final evidencePreview = relevantCards
        .take(8)
        .map(
          (card) =>
              '- [${card.number}] ${card.title}'
              '${card.year == null ? '' : ' (${card.year})'}',
        )
        .join('\n');
    final school = pathName == 'school';
    final system = school
        ? 'أنت مخطط أبحاث مدرسية للصف الأول الثانوي. تكتب عناوين جذابة ومختصرة بالعربية.'
        : 'أنت مخطط أبحاث أكاديمية. تبني خطة تحليلية نقدية بالعربية.';
    final user = [
      'الموضوع: $subject',
      'ابقَ ملتزمًا حصريًا بهذا الموضوع: «$subject». '
          'لا تكتب أي فصل عن موضوع آخر حتى لو ظهرت أدلة غير مرتبطة.',
      if (curriculum != null) curriculum.promptBlock,
      if (evidencePreview.isNotEmpty) 'أدلة متاحة:\n$evidencePreview',
      'أخرج قائمة مرقمة فقط بعدد $chapterCount عناوين.',
      'كل سطر بالشكل: رقم. عنوان الفصل — وصف من 5 إلى 8 كلمات.',
      'بدون جداول، وبدون تحذيرات، وبدون مقدمات أو شرح، وبدون خاتمة نصية.',
      school
          ? 'اجعل العناوين شيقة ومناسبة لطالب في الصف الأول الثانوي، وآخر فصل خاتمة قوية.'
          : 'اجعل الفصول متسلسلة منطقيًا من الإطار النظري إلى التحليل ثم الخاتمة والتوصيات.',
    ].join('\n\n');
    String response;
    try {
      response = await complete(system, user, 0);
    } on Object {
      response = '';
    }
    final heuristic = heuristicPlan(
      topic: subject,
      pathName: pathName,
      depthName: depthName,
      curriculum: curriculum,
      chapterCount: chapterCount,
      questions: questions,
    );
    final parsed = ResearchPlan.fromMarkdown(
      response,
      topic: subject,
      pathName: pathName,
      depthName: depthName,
      questions: questions,
      fallbackChapters: heuristic.chapters,
    );
    final locked = topicProfile == null
        ? parsed.chapters
        : [
            for (final chapter in parsed.chapters)
              if (topicProfile.isRelevantChapter(chapter.title)) chapter,
          ];
    if (locked.length < chapterCount * 0.6) {
      return heuristic;
    }
    return parsed.copyWith(chapters: locked, questions: questions);
  }

  ResearchPlan heuristicPlan({
    required String topic,
    required String pathName,
    required String depthName,
    required CurriculumMatch? curriculum,
    required int chapterCount,
    required List<ResearchQuestion> questions,
  }) {
    final concepts = (curriculum?.concepts ?? const <String>[])
        .where((concept) => concept.length <= 60)
        .take(5)
        .toList(growable: false);
    final titles = <String>[];
    void add(String title) {
      if (titles.contains(title)) return;
      titles.add(title);
    }

    if (pathName == 'school') {
      final conceptSlots = chapterCount >= 9 ? 2 : 1;
      add('مقدمة جذابة: لماذا يستحق «$topic» انتباهنا؟');
      add('ما هو «$topic»؟ التعريف والأساس العلمي');
      for (final concept in concepts.take(conceptSlots)) {
        add('مفهوم «$concept» ودوره في الموضوع');
      }
      add('قصص وأمثلة من الحياة اليومية');
      add('حقائق وأرقام مدهشة');
      add('التحديات والمفاهيم الخاطئة');
      add('ماذا يمكننا أن نفعل؟ حلول عملية');
      add('المستقبل: كيف قد يتغير «$topic»؟');
      add('خاتمة قوية: خلاصة ما تعلمناه');
    } else {
      add('المقدمة والإطار النظري');
      add('مراجعة الأدبيات والأدلة السابقة');
      add('المنهجية ومصادر البيانات');
      add('التحليل والنتائج');
      add('المناقشة والتفسير النقدي');
      for (final concept in concepts.take(2)) {
        add('المحور التحليلي: $concept');
      }
      add('التحديات والقيود');
      add('الاتجاهات المستقبلية والفجوات البحثية');
      add('الخاتمة والتوصيات');
    }
    final conclusionTitle = titles.last;
    final selected = titles.take(chapterCount - 1).toList(growable: true);
    if (!selected.contains(conclusionTitle)) selected.add(conclusionTitle);
    while (selected.length < chapterCount && titles.isNotEmpty) {
      selected.add('محور تحليلي إضافي حول $topic');
    }
    return ResearchPlan(
      title: topic,
      pathName: pathName,
      depthName: depthName,
      questions: questions,
      chapters: [
        for (var index = 0; index < selected.length; index++)
          ResearchChapter(
            title: selected[index],
            focus: index == 0
                ? 'تحديد السؤال والهدف وأهمية الموضوع'
                : index == selected.length - 1
                ? 'تلخيص النتائج والتوصيات دون أسئلة مناقشة'
                : 'تحليل موثق ومقارنة بين المصادر',
          ),
      ],
      methodology: 'تحليل الأدلة المتاحة ومقارنتها زمنيًا ونقديًا.',
      temporalScope: 'أحدث الأدلة المتاحة مع سياق تاريخي عند الحاجة.',
    );
  }
}


class ReviewOutcome {
  final String text;
  final List<String> notes;
  final int removedDuplicates;
  final int removedNoise;

  const ReviewOutcome({
    required this.text,
    this.notes = const [],
    this.removedDuplicates = 0,
    this.removedNoise = 0,
  });
}

class CriticalReviewer {
  const CriticalReviewer();

  ReviewOutcome assemble({
    required String topic,
    required ResearchPlan plan,
    required List<String> drafts,
    required List<ResearchEvidenceCard> cards,
  }) {
    var removedDuplicates = 0;
    var removedNoise = 0;
    final paragraphs = <String>{};
    final cleaned = <String>[];

    for (var index = 0; index < drafts.length; index++) {
      var draft = drafts[index];
      final noise = _stripNoise(draft);
      removedNoise += noise.removed;
      draft = noise.text;
      if (draft.trim().isEmpty) continue;
      final chapter = index < plan.chapters.length
          ? plan.chapters[index]
          : ResearchChapter(title: 'فصل');
      draft = _stripPreamble(draft);
      draft = _demoteTopHeadings(draft);
      final firstLine = draft
          .split('\n')
          .firstWhere((line) => line.trim().isNotEmpty, orElse: () => '');
      if (!RegExp(r'^#{2,4}\s+\S').hasMatch(firstLine.trim())) {
        draft = '## ${chapter.title}\n\n$draft';
      }
      final kept = <String>[];
      for (final block in draft.split(RegExp(r'\n{2,}'))) {
        final trimmedBlock = block.trim();
        if (trimmedBlock.isEmpty) continue;
        final isHeading = trimmedBlock.startsWith('#');
        final key = trimmedBlock
            .toLowerCase()
            .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (!isHeading && key.length > 80 && !paragraphs.add(key)) {
          removedDuplicates++;
          continue;
        }
        kept.add(trimmedBlock);
      }
      cleaned.add(kept.join('\n\n'));
    }

    final body = cleaned.where((part) => part.trim().isNotEmpty).join('\n\n');
    final title = plan.title.trim().isEmpty ? topic : plan.title.trim();
    final text = '# $title\n\n$body'.trim();
    final words = _wordCount(text);
    return ReviewOutcome(
      text: text,
      notes: [
        '🧐 المراجعة العلمية: تم ربط ${cleaned.length} فصلاً، '
            'وحذف $removedDuplicates فقرة مكررة، '
            'وتنظيف $removedNoise عبارة غير موثقة.',
        '📊 عدد كلمات البحث: $words كلمة، '
            'والمراجع: ${cards.length} مصدرًا موثقًا.',
      ],
      removedDuplicates: removedDuplicates,
      removedNoise: removedNoise,
    );
  }

  ({String text, int removed}) _stripNoise(String draft) {
    var removed = 0;
    var text = draft;
    final patterns = <RegExp>[
      RegExp(
        r'\n#{1,4}\s*أسئلة\s*(?:للمناقشة|مناقشة|المناقشة)[^\n]*\n[\s\S]*$',
        caseSensitive: false,
      ),
      RegExp(
        r'\n#{1,4}\s*(?:Discussion\s+Questions?)[^\n]*\n[\s\S]*$',
        caseSensitive: false,
      ),
      RegExp(
        r'\n(?:#{1,4}\s*)?(?:أسئلة|سؤال)[^\n]*(?:للمناقشة|المناقشة|للنقاش|النقاش)[^\n]*\n[\s\S]*$',
        caseSensitive: false,
      ),
      RegExp(
        r'\n#{1,4}\s*(?:قائمة\s+)?(?:المراجع|المصادر|References)[^\n]*\n[\s\S]*$',
        caseSensitive: false,
      ),
      RegExp(r'⚠️\s*\*\*مسودة غير موثقة:\*\*[^\n]*', caseSensitive: false),
    ];
    for (final pattern in patterns) {
      if (pattern.hasMatch(text)) {
        text = text.replaceFirst(pattern, '');
        removed++;
      }
    }
    final placeholder = RegExp(r'\[بدون مؤلف\]');
    removed += placeholder.allMatches(text).length;
    text = text.replaceAll(placeholder, '');
    return (text: text.trim(), removed: removed);
  }

  String _stripPreamble(String draft) {
    final lines = draft.split('\n');
    var start = 0;
    while (start < lines.length && start < 4) {
      final line = lines[start].trim();
      if (line.isEmpty) {
        start++;
        continue;
      }
      if (RegExp(
        r'^(بالتأكيد|تمام|إليك|هذا هو|فيما يلي|Here is|Sure|Certainly)[^\n]{0,120}$',
        caseSensitive: false,
      ).hasMatch(line)) {
        start++;
        continue;
      }
      break;
    }
    return lines.sublist(start).join('\n').trim();
  }

  String _demoteTopHeadings(String draft) => draft.replaceAllMapped(
    RegExp(r'^#\s+(.+)$', multiLine: true),
    (match) => '## ${match.group(1)}',
  );

  static int _wordCount(String text) => text
      .split(RegExp(r'\s+'))
      .where((word) => word.trim().isNotEmpty)
      .length;
}

