import 'dart:math' as math;

import '../models/chat_attachment.dart';
import '../models/research_evidence_drawer.dart';
import '../models/research_topic_profile.dart';
import '../utils/research_text.dart';
import 'curriculum_context_service.dart';
import 'research_search_providers.dart';

typedef ResearchCompletion = Future<String> Function(
  String system,
  String user,
  int keyOffset,
);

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
  final String notationContract;

  const ResearchPlan({
    required this.title,
    required this.pathName,
    required this.depthName,
    this.questions = const [],
    this.chapters = const [],
    this.methodology = '',
    this.temporalScope = '',
    this.notationContract = '',
  });

  List<ResearchQuestion> get researchQuestions => questions;

  bool get isAcademicHigh => pathName == 'academic' && depthName == 'high';

  ResearchPlan copyWith({
    String? title,
    List<ResearchQuestion>? questions,
    List<ResearchChapter>? chapters,
    String? methodology,
    String? temporalScope,
    String? notationContract,
  }) => ResearchPlan(
    title: title ?? this.title,
    pathName: pathName,
    depthName: depthName,
    questions: questions ?? this.questions,
    chapters: chapters ?? this.chapters,
    methodology: methodology ?? this.methodology,
    temporalScope: temporalScope ?? this.temporalScope,
    notationContract: notationContract ?? this.notationContract,
  );

  String toMarkdown({bool includeFocus = true}) {
    final isEn = ResearchPlanner.isEnglishText(
      '$title ${chapters.map((c) => c.title).join(' ')}',
    );
    final buffer = StringBuffer()
      ..writeln(isEn ? '# Research Plan: $title' : '# خطة البحث: $title')
      ..writeln();
    if (isAcademicHigh && questions.isNotEmpty) {
      buffer.writeln(
        isEn ? '## Core Research Questions' : '## الأسئلة البحثية المحورية',
      );
      for (var i = 0; i < questions.length; i++) {
        buffer.writeln('- **RQ${i + 1}:** ${questions[i].text}');
      }
      buffer.writeln();
    }
    if (isAcademicHigh && notationContract.trim().isNotEmpty) {
      buffer
        ..writeln(
          isEn
              ? '## Notation & Deliverables Contract'
              : '## ميثاق الرموز والمخرجات البحثية',
        )
        ..writeln(notationContract.trim())
        ..writeln();
    }
    if (isAcademicHigh) {
      buffer.writeln(
        isEn
            ? '## 11-Section Conference Paper Outline'
            : '## هيكل البحث المحكّم (11 محاور)',
      );
    }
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
    if (notationContract.isNotEmpty) 'notationContract': notationContract,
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
    notationContract: value['notationContract'] as String? ?? '',
  );

  static ResearchPlan fromMarkdown(
    String markdown, {
    required String topic,
    required String pathName,
    required String depthName,
    List<ResearchQuestion> questions = const [],
    List<ResearchChapter> fallbackChapters = const [],
  }) {
    final lines = markdown.replaceAll('\r\n', '\n').split('\n');
    final forbidden = RegExp(
      r'(جدول|تحذير|تنبيه|⚠️|هام|Important|Warning|Table)',
      caseSensitive: false,
    );
    final outlineHeadingPattern = RegExp(
      r'^#{1,4}\s*.*(?:outline|structure|sections|هيكل|محاور|فصول|أقسام)',
      caseSensitive: false,
    );
    final questionsHeadingPattern = RegExp(
      r'^#{1,4}\s*.*(?:research\s+questions?|core\s+questions?|الأسئلة\s+البحثية|أسئلة\s+البحث)',
      caseSensitive: false,
    );
    final notationHeadingPattern = RegExp(
      r'^#{1,4}\s*.*(?:notation|deliverables|contract|ميثاق\s+الرموز|الرموز\s+والمخرجات|المخرجات\s+البحثية)',
      caseSensitive: false,
    );
    final numberedLinePattern = RegExp(r'^(\d{1,2})[.)\-]\s+(.+)$');
    final bulletLinePattern = RegExp(r'^[-*•]\s+(.+)$');
    final rqLinePattern = RegExp(
      r'^(?:\*\*|__)?RQ\s*\d+\b',
      caseSensitive: false,
    );

    final extractedQuestions = <ResearchQuestion>[];
    final notationLines = <String>[];
    final outlineChapters = <ResearchChapter>[];
    final numberedChapters = <ResearchChapter>[];
    final bulletChapters = <ResearchChapter>[];

    ResearchChapter? parseChapterItem(String rawItem) {
      var title = rawItem
          .replaceAll(RegExp(r'\*\*|__|`'), '')
          .replaceAll(RegExp(r'\[[^\]]*\]\([^)]*\)'), '')
          .trim();
      if (title.isEmpty ||
          forbidden.hasMatch(title) ||
          rqLinePattern.hasMatch(title)) {
        return null;
      }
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
      if (title.isEmpty) return null;
      return ResearchChapter(title: title, focus: focus);
    }

    String currentSection = 'none';
    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('|')) continue;
      if (RegExp(r'^[-*_]{3,}$').hasMatch(line)) continue;

      if (line.startsWith('#')) {
        if (questionsHeadingPattern.hasMatch(line)) {
          currentSection = 'questions';
        } else if (notationHeadingPattern.hasMatch(line)) {
          currentSection = 'notation';
        } else if (outlineHeadingPattern.hasMatch(line)) {
          currentSection = 'outline';
        } else if (currentSection == 'outline' && outlineChapters.isNotEmpty) {
          currentSection = 'other';
        } else if (currentSection == 'questions' ||
            currentSection == 'notation') {
          currentSection = 'other';
        }
        continue;
      }

      if (currentSection == 'questions') {
        final rqMatch = RegExp(
          r'^(?:[-*•]|\d{1,2}[.)])\s+(?:\*\*)?(RQ\s*\d+)[:：]?(?:\*\*)?\s*(.+)$',
          caseSensitive: false,
        ).firstMatch(line);
        if (rqMatch != null) {
          final id = rqMatch
              .group(1)!
              .replaceAll(RegExp(r'\s+'), '')
              .toLowerCase();
          final text = rqMatch
              .group(2)!
              .replaceAll(RegExp(r'\*\*|__|`'), '')
              .trim();
          if (text.isNotEmpty) {
            extractedQuestions.add(
              ResearchQuestion(id: id, text: text, focus: ''),
            );
          }
        }
        continue;
      }

      if (currentSection == 'notation') {
        notationLines.add(line);
        continue;
      }

      final numMatch = numberedLinePattern.firstMatch(line);
      if (numMatch != null) {
        final parsed = parseChapterItem(numMatch.group(2)!);
        if (parsed != null) {
          if (currentSection == 'outline') {
            outlineChapters.add(parsed);
          } else {
            numberedChapters.add(parsed);
          }
        }
        continue;
      }

      // Skip bullet items inside the outline section or if they look like RQ items.
      if (currentSection == 'outline') continue;
      final bulletMatch = bulletLinePattern.firstMatch(line);
      if (bulletMatch != null) {
        final itemText = bulletMatch.group(1)!.trim();
        if (rqLinePattern.hasMatch(itemText)) continue;
        final parsed = parseChapterItem(itemText);
        if (parsed != null) {
          bulletChapters.add(parsed);
        }
      }
    }

    final chapters = outlineChapters.length >= 2
        ? outlineChapters
        : numberedChapters.length >= 2
        ? numberedChapters
        : bulletChapters.take(12).toList();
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
      r'^#{1,3}\s*(?:(?:خطة البحث|Research Plan)\s*[:：]?\s*)?(.+)$',
      caseSensitive: false,
      multiLine: true,
    ).firstMatch(markdown)?.group(1);
    final cleanedTitle = heading
        ?.replaceAll(RegExp(r'\*\*|__|`'), '')
        .replaceFirst(
          RegExp(
            r'^(?:خطة البحث|Research Plan)\s*[:：]\s*',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    return ResearchPlan(
      title: cleanedTitle != null && cleanedTitle.length > 4
          ? cleanedTitle
          : topic,
      pathName: pathName,
      depthName: depthName,
      questions: questions.isNotEmpty ? questions : extractedQuestions,
      chapters: effective,
      methodology: 'تحليل الأدلة المتاحة ومقارنتها زمنيًا ونقديًا.',
      temporalScope: 'يركّز على أحدث الأدلة مع سياق تاريخي عند الحاجة.',
      notationContract: notationLines.join('\n').trim(),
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
  final SearchProtocolStats? protocolStats;

  /// Sources Engine 1 threw away as out-of-domain, clinical or non-academic.
  final int discardedSources;

  const ResearchPackage({
    required this.plan,
    required this.cards,
    this.gaps = const [],
    this.conflicts = const [],
    this.curriculum,
    this.round = 1,
    this.queries = const [],
    this.errors = const [],
    this.protocolStats,
    this.discardedSources = 0,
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
    SearchProtocolStats? protocolStats,
    int? discardedSources,
  }) => ResearchPackage(
    plan: plan ?? this.plan,
    cards: cards ?? this.cards,
    gaps: gaps ?? this.gaps,
    conflicts: conflicts ?? this.conflicts,
    curriculum: curriculum ?? this.curriculum,
    round: round ?? this.round,
    queries: queries ?? this.queries,
    errors: errors ?? this.errors,
    protocolStats: protocolStats ?? this.protocolStats,
    discardedSources: discardedSources ?? this.discardedSources,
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
    final index = plan.chapters.indexWhere(
      (item) => item.title == chapter.title,
    );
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
    if (protocolStats != null) 'protocolStats': protocolStats!.toJson(),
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
    queries:
        (value['queries'] as List?)?.whereType<String>().toList() ?? const [],
    errors:
        (value['errors'] as List?)?.whereType<String>().toList() ?? const [],
    protocolStats: value['protocolStats'] is Map
        ? SearchProtocolStats.fromJson(
            (value['protocolStats'] as Map).cast<String, dynamic>(),
          )
        : null,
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

  static const Set<String> _peerReviewedHosts = {
    'doi.org',
    'pubmed.ncbi.nlm.nih.gov',
    'ncbi.nlm.nih.gov',
    'nature.com',
    'science.org',
    'springer.com',
    'link.springer.com',
    'sciencedirect.com',
    'tandfonline.com',
    'wiley.com',
    'onlinelibrary.wiley.com',
    'sagepub.com',
    'jstor.org',
    'ieee.org',
    'acm.org',
    'mdpi.com',
    'frontiersin.org',
    'plos.org',
    'journals.plos.org',
    'cambridge.org',
    'academic.oup.com',
    'neurips.cc',
    'proceedings.mlr.press',
    'aclanthology.org',
    'usenix.org',
    'jmlr.org',
  };

  static const Set<String> _preprintHosts = {
    'arxiv.org',
    'biorxiv.org',
    'medrxiv.org',
    'ssrn.com',
    'researchgate.net',
    'semanticscholar.org',
    'openreview.net',
  };

  static const Set<String> _nonAcademicHosts = {
    'wikipedia.org',
    'wikimedia.org',
    'medium.com',
    'wordpress.com',
    'blogspot.com',
    'blogger.com',
    'quora.com',
    'reddit.com',
    'pinterest.com',
    'facebook.com',
    'twitter.com',
    'x.com',
    'linkedin.com',
    'youtube.com',
    'tiktok.com',
    'instagram.com',
    'investopedia.com',
    'geeksforgeeks.org',
    'towardsdatascience.com',
    'analyticsvidhya.com',
    'wikihow.com',
    'britannica.com',
  };

  /// Multi-dimensional source quality score. Every dimension is normalized to
  /// `[0, 1]` and combined with explicit weights so the ranking reflects
  /// venue quality, recency, methodological relevance, completeness, and
  /// citation impact rather than raw citation count alone.
  ResearchEvidenceCard evaluate(ResearchEvidenceCard card) {
    final venue = _venueQuality(card);
    final recency = _recencyQuality(card.year);
    final relevance = _relevanceQuality(card);
    final completeness = _completenessQuality(card);
    final impact = _citationQuality(card.citationCount);
    final score =
        venue * 0.40 +
        recency * 0.18 +
        relevance * 0.14 +
        completeness * 0.18 +
        impact * 0.10;
    final clamped = score.clamp(0.0, 1.0).toDouble();
    final label = clamped >= 0.72
        ? 'عالية'
        : clamped >= 0.52
        ? 'متوسطة'
        : 'منخفضة';
    return card.copyWith(score: clamped, credibility: label);
  }

  /// `0` for blogs/social pages, `~0.5-0.65` for preprints, `~0.8-1.0` for
  /// peer-reviewed journals, conferences, and official bodies.
  static double _venueQuality(ResearchEvidenceCard card) {
    final host = Uri.tryParse(card.uri ?? '')?.host.toLowerCase() ?? '';
    bool matches(Set<String> hosts) =>
        hosts.any((domain) => host == domain || host.endsWith('.$domain'));
    if (matches(_nonAcademicHosts)) return 0.1;
    final venue = (card.venue ?? '').toLowerCase();
    final claimsJournal =
        venue.isNotEmpty &&
        !venue.contains('arxiv') &&
        !venue.contains('preprint') &&
        !venue.contains('biorxiv') &&
        !venue.contains('medrxiv') &&
        !venue.contains('ssrn');
    if (matches(_peerReviewedHosts)) {
      return claimsJournal ? 1.0 : 0.9;
    }
    if (matches(_preprintHosts)) return claimsJournal ? 0.78 : 0.58;
    if (host.endsWith('.gov') ||
        host.contains('.gov.') ||
        host.endsWith('.int') ||
        host.contains('.ac.') ||
        host.endsWith('.edu') ||
        host.contains('who.int') ||
        host.contains('un.org') ||
        host.contains('unesco.org') ||
        host.contains('worldbank.org')) {
      return 0.82;
    }
    return switch (card.type) {
      'academic' => claimsJournal ? 0.86 : 0.72,
      'official' => 0.7,
      'file' => 0.66,
      _ => 0.32,
    };
  }

  static double _recencyQuality(int? year) {
    if (year == null) return 0.3;
    final age = DateTime.now().year - year;
    if (age <= 1) return 1.0;
    if (age <= 2) return 0.92;
    if (age <= 5) return 0.8;
    if (age <= 10) return 0.6;
    if (age <= 20) return 0.4;
    return 0.25;
  }

  /// Lexical overlap between the originating research question and the source
  /// text, boosted by the presence of methodological vocabulary.
  static double _relevanceQuality(ResearchEvidenceCard card) {
    final query = (card.query ?? '').trim();
    final haystack =
        '${card.title} ${card.excerpt ?? ''} ${card.abstractText ?? ''}'
            .toLowerCase();
    var overlap = 0.45;
    if (query.isNotEmpty) {
      final tokens = _significantTokens(query);
      if (tokens.isEmpty) {
        overlap = 0.6;
      } else {
        final matched = tokens.where(haystack.contains).length;
        overlap = 0.35 + 0.65 * (matched / tokens.length);
      }
    }
    const methodKeywords = [
      'method',
      'model',
      'inference',
      'dataset',
      'experiment',
      'evaluation',
      'statistical',
      'bayesian',
      'algorithm',
      'sample',
      'منهج',
      'نموذج',
      'استدلال',
      'بيانات',
      'تجربة',
      'تقييم',
    ];
    final methodHits = methodKeywords.where(haystack.contains).length;
    final methodBoost = math.min(0.2, methodHits * 0.04);
    return (overlap + methodBoost).clamp(0.0, 1.0).toDouble();
  }

  static double _completenessQuality(ResearchEvidenceCard card) {
    if (card.hasFullText) return 1.0;
    if (card.hasAbstract) return 0.75;
    if ((card.excerpt ?? '').trim().isNotEmpty) return 0.45;
    return 0.15;
  }

  static double _citationQuality(int? citationCount) {
    if (citationCount == null || citationCount < 0) return 0.5;
    return (math.log(1 + citationCount) / math.log(1 + 1000))
        .clamp(0.0, 1.0)
        .toDouble();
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
        final shared = firstTokens
            .where(secondTokens.contains)
            .take(2)
            .toList();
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
  final SearchProtocolStats? stats;

  const EvidenceCollection({
    this.cards = const [],
    this.errors = const [],
    this.queries = const [],
    this.stats,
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
    List<String> openAlexQueries = const [],
    ResearchTopicProfile? topicProfile,
    int targetCards = 12,
    bool deep = true,
    bool includeTavily = true,
    bool includeOpenAlex = true,
    bool includeGoogle = true,
    bool snowball = false,
    bool strictAcademic = false,
    bool academicHigh = false,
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
      openAlexQueriesOverride: openAlexQueries,
      topicProfile: topicProfile,
      targetCards: targetCards,
      deep: deep,
      includeTavily: includeTavily,
      includeOpenAlex: includeOpenAlex,
      includeGoogle: includeGoogle,
      snowball: snowball,
      academicHigh: academicHigh,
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
    var merged = <ResearchEvidenceCard>[
      ...existingCards,
      ...searchCards,
      ..._pdfCards(attachments),
    ];
    if (ReferenceCurator.isStatisticalOrEngineeringTopic(topic)) {
      final clinicalBefore = merged.length;
      merged = merged
          .where((card) => !ReferenceCurator.isClinicalOnlyReference(card))
          .toList(growable: false);
      if (merged.length != clinicalBefore) {
        onProgress?.call(
          '🧪 تصفية التخصص: استُبعدت ${clinicalBefore - merged.length} '
          'ورقة طبية/سريرية صرفة خارج نطاق البحث الإحصائي/الهندسي.',
        );
      }
    }
    if (strictAcademic) {
      final before = merged.length;
      merged = merged
          .where(ReferenceCurator.isEligibleStrictReference)
          .toList(growable: false);
      if (merged.length != before) {
        onProgress?.call(
          '🧾 تدقيق ببليوغرافي صارم: استُبعدت ${before - merged.length} '
          'مرجعًا بلا مؤلفين/سنة أو خارج نطاق السلاسل الزمنية والنماذج '
          'الهرمية والاستدلال البايزي.',
        );
      }
    }
    final existingKeys = existingCards
        .map(ResearchSearchProviders.canonicalKey)
        .where((key) => key.isNotEmpty)
        .toSet();
    final curator = const ReferenceCurator();
    final unique = <ResearchEvidenceCard>[];
    for (final card in merged) {
      final key = ResearchSearchProviders.canonicalKey(card);
      if (key.isEmpty) continue;
      final isExisting = existingKeys.contains(key);
      if (!isExisting &&
          card.type != 'file' &&
          !ReferenceCurator.isUsableTitle(card.title)) {
        continue;
      }
      if (unique.any((kept) => curator.isDuplicate(kept, card))) continue;
      unique.add(evaluator.evaluate(card));
    }
    unique.sort((a, b) {
      if (academicHigh) {
        final byTier = _qualityTier(a).compareTo(_qualityTier(b));
        if (byTier != 0) return byTier;
        final byCitations = (b.citationCount ?? -1).compareTo(
          a.citationCount ?? -1,
        );
        if (byCitations != 0) return byCitations;
      }
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return (b.year ?? 0).compareTo(a.year ?? 0);
    });
    final preserved = unique
        .where((card) {
          return existingKeys.contains(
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
      stats: results.stats,
    );
  }

  static int _qualityTier(ResearchEvidenceCard card) => switch (card.type) {
    'academic' => 0,
    'official' => 1,
    'file' => 2,
    _ => 3,
  };

  List<ResearchEvidenceCard> _pdfCards(List<ChatAttachment> attachments) {
    final cards = <ResearchEvidenceCard>[];
    for (final attachment in attachments.where(
      (item) => item.isPdfText && (item.textContent ?? '').trim().isNotEmpty,
    )) {
      final name = attachment.fileName ?? attachment.pdfName ?? 'ملف PDF مرفق';
      final text = attachment.textContent!
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (text.isEmpty) continue;
      // The full document enters the drawer: a 40-page PDF used to be cut to
      // three ~2,800-character chunks (~1,000 words) which silently dropped the
      // evidence the report needed.
      final chunks = _chunks(
        text,
        researchCardContentBudget,
        maxChunks: maxPdfDocumentChunks,
      );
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

  static const int maxPdfDocumentChunks = 14;

  static List<String> _chunks(
    String text,
    int size, {
    int maxChunks = 4,
  }) {
    final chunks = <String>[];
    var start = 0;
    while (start < text.length && chunks.length < maxChunks) {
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
    List<String> openAlexQueries = const [],
    ResearchTopicProfile? topicProfile,
    int extraCards = 8,
    List<ChatAttachment> attachments = const [],
    bool includeTavily = true,
    bool includeOpenAlex = true,
    bool includeGoogle = true,
    bool snowball = false,
    bool strictAcademic = false,
    bool academicHigh = false,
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
      openAlexQueries: openAlexQueries,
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
      snowball: snowball,
      strictAcademic: strictAcademic,
      academicHigh: academicHigh,
      attachments: attachments,
      existingCards: package.cards,
      onProgress: onProgress,
    );
  }
}

class ResearchPlanner {
  const ResearchPlanner();

  static bool isEnglishText(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('بالإنجليزية') ||
        lower.contains('بالانجليزي') ||
        lower.contains('انجليزي') ||
        lower.contains('إنجليزي') ||
        lower.contains('in english') ||
        lower.contains('english')) {
      return true;
    }
    if (lower.contains('بالعربي') ||
        lower.contains('بالعربية') ||
        lower.contains('in arabic')) {
      return false;
    }
    final latin = RegExp(r'[A-Za-z]').allMatches(text).length;
    final arabic = RegExp(r'[\u0600-\u06FF]').allMatches(text).length;
    final total = latin + arabic;
    if (total == 0) return false;
    return (latin / total) > 0.45;
  }

  List<ResearchQuestion> buildQuestions({
    required String topic,
    required String pathName,
    String depthName = 'medium',
    required CurriculumMatch? curriculum,
  }) {
    if (pathName == 'academic') {
      final isEnglish = isEnglishText(topic);
      if (depthName == 'high') {
        return isEnglish
            ? [
                ResearchQuestion(
                  id: 'q1',
                  text:
                      '$topic mathematical theoretical formulation hierarchical model equations',
                  focus: 'Mathematical & Theoretical Formulation',
                ),
                ResearchQuestion(
                  id: 'q2',
                  text:
                      '$topic posterior inference MCMC HMC variational algorithm computational complexity',
                  focus: 'Inference Algorithms & Computational Complexity',
                ),
                ResearchQuestion(
                  id: 'q3',
                  text:
                      '$topic methodological comparison baseline critique trade-off uncertainty missing data',
                  focus: 'Methodological Comparisons & Critiques',
                ),
                ResearchQuestion(
                  id: 'q4',
                  text:
                      '$topic empirical benchmark simulation CRPS ELPD-LOO MASE coverage evaluation',
                  focus: 'Empirical Benchmarks & Validation Metrics',
                ),
              ]
            : [
                ResearchQuestion(
                  id: 'q1',
                  text:
                      'الصياغة الرياضية والنظرية ومعادلات النموذج الهرمي لموضوع «$topic»',
                  focus: 'الصياغة الرياضية والنظرية',
                ),
                ResearchQuestion(
                  id: 'q2',
                  text:
                      'خوارزميات الاستدلال اللاحق MCMC/HMC/VI والتعقيد الحسابي في «$topic»',
                  focus: 'خوارزميات الاستدلال والتعقيد الحسابي',
                ),
                ResearchQuestion(
                  id: 'q3',
                  text:
                      'المقارنات المنهجية والنقدية مع النماذج المرجعية والتعامل مع البيانات المفقودة في «$topic»',
                  focus: 'المقارنات والنقد المنهجي',
                ),
                ResearchQuestion(
                  id: 'q4',
                  text:
                      'المحاكاة والمقاييس المعيارية التجريبية CRPS وELPD-LOO وMASE وتغطية الفترات في «$topic»',
                  focus: 'المقاييس المعيارية والتقييم التجريبي',
                ),
              ];
      }
      return isEnglish
          ? [
              ResearchQuestion(
                id: 'q1',
                text: '$topic foundational theory survey review definitions',
                focus: 'Foundational Theory & Surveys',
              ),
              ResearchQuestion(
                id: 'q2',
                text:
                    '$topic mathematical formulation inference algorithm complexity',
                focus: 'Mathematical Formulation & Inference Mechanics',
              ),
              ResearchQuestion(
                id: 'q3',
                text:
                    '$topic empirical benchmark comparative study datasets evaluation',
                focus: 'Empirical Benchmarks & Comparative Studies',
              ),
              ResearchQuestion(
                id: 'q4',
                text:
                    '$topic limitations open problems recent advances 2023 2024 2025 2026',
                focus: 'Recent Frontiers & Open Limitations (2023–2026)',
              ),
            ]
          : [
              ResearchQuestion(
                id: 'q1',
                text:
                    'الأساس النظري والمسوحات المرجعية والتعريفات الرسمية لـ«$topic»',
                focus: 'الأساس النظري والمسوحات المرجعية',
              ),
              ResearchQuestion(
                id: 'q2',
                text:
                    'الصياغة الرياضية وخوارزميات الاستدلال والتعقيد الحسابي لـ«$topic»',
                focus: 'الصياغة الرياضية وآليات الاستدلال',
              ),
              ResearchQuestion(
                id: 'q3',
                text:
                    'المقارنات المعيارية والتجريبية ومقاييس التقييم في «$topic»',
                focus: 'المقارنات المعيارية والدراسات التطبيقية',
              ),
              ResearchQuestion(
                id: 'q4',
                text:
                    'التطورات الحديثة والقيود المنهجية والفجوات البحثية 2023-2026 في «$topic»',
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

  /// Expanded retrieval strings for Academic HIGH.
  ///
  /// Research questions stay at four; this method turns the topic into the
  /// short keyword queries that a systematic review would actually run.
  ///
  /// OpenAlex (and most academic APIs) AND every term, so a 9-11 word natural
  /// language question returns zero records. Every query below is English-only
  /// and 3-5 words. [englishSeeds] lets the caller inject the normalizer's
  /// English phrases without leaking Arabic filler into the providers.
  List<String> buildSearchQueries({
    required String topic,
    required String pathName,
    String depthName = 'medium',
    required CurriculumMatch? curriculum,
    List<ResearchQuestion> questions = const [],
    bool forceEnglish = false,
    List<String> englishSeeds = const [],
  }) {
    if (pathName == 'academic' && depthName == 'high') {
      final lower = topic.toLowerCase();
      final queries = <String>[];
      void add(String value) {
        final query = ResearchText.focusedEnglishQuery(value);
        if (query.split(' ').length < 3) return;
        if (!queries.any((item) => item.toLowerCase() == query.toLowerCase())) {
          queries.add(query);
        }
      }

      final seasonalTopic =
          lower.contains('seasonal') ||
          lower.contains('time series') ||
          topic.contains('موسم') ||
          topic.contains('زمني') ||
          topic.contains('سلاسل');
      if (seasonalTopic) {
        queries.add('Bayesian multiple seasonal time series');
        queries.add('multi-seasonal state space Bayesian');
      }
      for (final seed in englishSeeds) {
        if (ResearchText.hasLatin(seed)) add(seed);
      }
      add(topic);
      add(
        '${ResearchText.englishKeywords(topic, maxWords: 3).join(' ')} '
        'systematic review',
      );
      add(
        '${ResearchText.englishKeywords(topic, maxWords: 3).join(' ')} '
        'state space',
      );
      add(
        '${ResearchText.englishKeywords(topic, maxWords: 3).join(' ')} '
        'posterior inference MCMC',
      );
      add(
        '${ResearchText.englishKeywords(topic, maxWords: 3).join(' ')} '
        'identifiability priors',
      );
      add(
        '${ResearchText.englishKeywords(topic, maxWords: 3).join(' ')} '
        'forecasting benchmark',
      );
      for (final query in const [
        'hierarchical Bayesian time series',
        'state space seasonal models',
        'posterior inference MCMC HMC',
        'identifiability prior sensitivity analysis',
        'forecasting benchmark evaluation metrics',
        'CRPS ELPD MASE coverage',
        'reproducible Bayesian software pipeline',
        'recent Bayesian forecasting advances',
      ]) {
        add(query);
      }
      return queries.take(12).toList(growable: false);
    }
    final source = questions.isNotEmpty
        ? questions
        : buildQuestions(
            topic: topic,
            pathName: pathName,
            depthName: depthName,
            curriculum: curriculum,
          );
    return source.map((question) => question.text).toList(growable: false);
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
    bool? isEnglishOverride,
  }) async {
    final subject = (topicProfile?.subject.trim().isNotEmpty ?? false)
        ? topicProfile!.subject.trim()
        : topic;
    final isAcademic = pathName == 'academic';
    final isHigh = isAcademic && depthName == 'high';
    final isMid = isAcademic && depthName == 'medium';
    final isLow = isAcademic && depthName == 'low';
    final isEnglish =
        isEnglishOverride ?? (isEnglishText(topic) || isEnglishText(subject));
    final effectiveChapterCount = isHigh
        ? 11
        : isLow
        ? chapterCount.clamp(3, 4)
        : isMid
        ? chapterCount.clamp(5, 6)
        : chapterCount;
    final questions = buildQuestions(
      topic: subject,
      pathName: pathName,
      depthName: depthName,
      curriculum: curriculum,
    );
    onProgress(
      isEnglish
          ? '📝 Building $effectiveChapterCount-section research plan...'
          : '📝 إعداد خطة $effectiveChapterCount فصلاً',
    );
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
    final school = !isAcademic;
    final system = school
        ? 'أنت مخطط أبحاث مدرسية للصف الأول الثانوي. تكتب عناوين جذابة ومختصرة بالعربية دون مصطلحات جامعية معقدة.'
        : isHigh
        ? (isEnglish
              ? 'You are a senior area chair and peer-reviewed conference paper planner (JASA, IEEE, NeurIPS, Journal of Forecasting). Produce a rigorous 11-section academic outline in formal English.'
              : 'أنت رئيس لجنة علمية ومخطط أبحاث محكّمة للمؤتمرات والمجلات المرموقة (JASA، IEEE، NeurIPS، Journal of Forecasting). ابنِ خطة صارمة من 11 محاور أكاديمية.')
        : isMid
        ? (isEnglish
              ? 'You are an academic research planner. Build a balanced 5-6 section analytical paper outline in formal English with 12-18 word analytical directives per section.'
              : 'أنت مخطط أبحاث أكاديمية. ابنِ خطة تحليلية متوازنة من 5 إلى 6 محاور بتوجيه تحليلي دقيق (12-18 كلمة لكل فصل).')
        : (isEnglish
              ? 'You are an academic research planner. Build a concise 3-4 section focused brief in formal English.'
              : 'أنت مخطط أبحاث أكاديمية. ابنِ خطة مركزة ومختصرة من 3 إلى 4 محاور بالعربية.');

    final tierInstructions = school
        ? 'اجعل العناوين شيقة ومناسبة لطالب في الصف الأول الثانوي دون مصطلحات جامعية معقدة، وآخر فصل خاتمة قوية.'
        : isHigh
        ? (isEnglish
              ? 'Output EXACTLY 11 numbered sections tailored for peer-reviewed venues:\n'
                    '1. Problem Formulation, Literature Gap & Unified Notation\n'
                    '2. Mathematical & Hierarchical Model Specification\n'
                    '3. Identifiability, Prior Specification & Sensitivity Analysis\n'
                    '4. Posterior Inference & Computational Algorithms\n'
                    '5. Computational Complexity & Scalability Analysis\n'
                    '6. Methodological Comparison & Trade-Off Matrix\n'
                    '7. Simulation Design & Empirical Validation Protocol\n'
                    '8. Benchmark Datasets & Evaluation Metrics\n'
                    '9. Robustness, Ablation & Sensitivity Experiments\n'
                    '10. Reproducible Implementation Pipeline\n'
                    '11. Critical Limitations & Open Research Frontiers\n'
                    'Each line format: N. Section Title — 14-20 word rigorous analytical directive specifying deliverables (equations, complexity O(·), metrics such as CRPS/ELPD-LOO/MASE, diagnostics R_hat/ESS, or code).'
              : 'أخرج 11 محاور مرقمة بالضبط مطابقة لمعايير النشر المحكّم:\n'
                    '1. صياغة الإشكالية والفجوة البحثية وميثاق الرموز الموحّد\n'
                    '2. التوصيف الرياضي والهرمي للنموذج وشروط التحديد\n'
                    '3. قابلية التحديد والتوزيعات القبلية وتحليل الحساسية\n'
                    '4. الاستدلال اللاحق والخوارزميات الحسابية والتعقيد O(·)\n'
                    '5. التعقيد الحسابي وقابلية التوسع\n'
                    '6. المقارنة المنهجية ومصفوفة المفاضلات مع النماذج المرجعية\n'
                    '7. تصميم المحاكاة وبروتوكول التحقق التجريبي والمقاييس\n'
                    '8. مجموعات البيانات المعيارية ومقاييس التقييم\n'
                    '9. فحوص المتانة والاستبعاد وتحليل الحساسية\n'
                    '10. مسار التنفيذ البرمجي القابل لإعادة الإنتاج\n'
                    '11. القيود النقدية والآفاق البحثية المفتوحة\n'
                    'كل سطر بالشكل: رقم. عنوان الفصل — توجيه تحليلي صارم من 14 إلى 20 كلمة يحدد المخرجات المطلوبة.')
        : isMid
        ? (isEnglish
              ? 'Output $effectiveChapterCount numbered sections progressing from Theoretical Background -> Methodology & Models -> Comparative Evaluation -> Applied Case -> Limitations & Conclusions. Each line must include a specific 12-18 word analytical directive.'
              : 'أخرج $effectiveChapterCount محاور مرقمة متدرجة: الخلفية النظرية ← المنهجية والنماذج ← التقييم المقارن ← الحالة التطبيقية ← القيود والخاتمة، مع توجيه تحليلي محدد من 12 إلى 18 كلمة لكل فصل.')
        : (isEnglish
              ? 'Output $effectiveChapterCount concise numbered sections: Core Definition & Formulation -> Key Methods Comparison -> Practical Summary & Limitations.'
              : 'أخرج $effectiveChapterCount محاور مرقمة مركزة: التعريف والصياغة الأساسية ← مقارنة الطرق الرئيسية ← الخلاصة العملية والقيود.');

    final user = [
      if (isEnglish)
        'Topic: $subject\nStay strictly locked to this topic. Do not introduce unrelated topics.'
      else
        'الموضوع: $subject\nابقَ ملتزمًا حصريًا بهذا الموضوع: «$subject». لا تكتب أي فصل عن موضوع آخر حتى لو ظهرت أدلة غير مرتبطة.',
      if (curriculum != null) curriculum.promptBlock,
      if (evidencePreview.isNotEmpty)
        isEnglish
            ? 'Available evidence:\n$evidencePreview'
            : 'أدلة متاحة:\n$evidencePreview',
      tierInstructions,
      if (isEnglish)
        'Output ONLY the numbered list. No tables, no warnings, no preambles, no closing remarks.'
      else
        'أخرج القائمة المرقمة فقط. بدون جداول، وبدون تحذيرات، وبدون مقدمات أو شرح، وبدون خاتمة نصية.',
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
      chapterCount: effectiveChapterCount,
      questions: questions,
      isEnglishOverride: isEnglish,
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
    final canonical = isHigh
        ? canonicalizeAcademicHighChapters(locked, isEnglish: isEnglish)
        : locked;
    if (canonical.length < effectiveChapterCount * 0.6 ||
        (isHigh && canonical.length != 11)) {
      return heuristic;
    }
    return parsed.copyWith(
      chapters: canonical,
      questions: questions,
      methodology: heuristic.methodology,
      temporalScope: heuristic.temporalScope,
      notationContract: heuristic.notationContract,
    );
  }

  static const String _implementationTitleEn =
      'Reproducible Implementation Pipeline';
  static const String _implementationTitleAr =
      'مسار التنفيذ البرمجي القابل لإعادة الإنتاج';
  static const String _limitationsTitleEn =
      'Critical Limitations & Open Research Frontiers';
  static const String _limitationsTitleAr =
      'القيود النقدية والآفاق البحثية المفتوحة';

  static final RegExp _implementationTitlePattern = RegExp(
    r'(?:reproducible\s+implementation|implementation\s+pipeline|'
    r'مسار\s+التنفيذ|التنفيذ\s+البرمجي)',
    caseSensitive: false,
  );
  static final RegExp _limitationsTitlePattern = RegExp(
    r'(?:critical\s+limitations|open\s+research\s+frontiers|'
    r'القيود\s+النقدية|الآفاق\s+البحثية)',
    caseSensitive: false,
  );

  /// Keeps the 11-section Academic HIGH outline canonical: duplicate titles are
  /// collapsed and Section 10 / Section 11 are pinned to their exact roles, so
  /// «Reproducible Implementation Pipeline» can never appear twice.
  static List<ResearchChapter> canonicalizeAcademicHighChapters(
    List<ResearchChapter> chapters, {
    required bool isEnglish,
  }) {
    final seen = <String>{};
    final unique = <ResearchChapter>[];
    for (final chapter in chapters) {
      final key = ReferenceCurator.normalizeTitle(chapter.title);
      if (key.isEmpty || !seen.add(key)) continue;
      unique.add(chapter);
    }

    ResearchChapter? implementation;
    ResearchChapter? limitations;
    for (final chapter in unique) {
      if (implementation == null &&
          _implementationTitlePattern.hasMatch(chapter.title)) {
        implementation = chapter;
        continue;
      }
      if (limitations == null &&
          _limitationsTitlePattern.hasMatch(chapter.title)) {
        limitations = chapter;
      }
    }
    if (implementation == null || limitations == null) {
      return unique.length > 11 ? unique.take(11).toList() : unique;
    }

    final body = unique
        .where((chapter) => chapter != implementation && chapter != limitations)
        .take(9)
        .toList(growable: false);
    return [
      ...body,
      implementation.copyWith(
        title: isEnglish ? _implementationTitleEn : _implementationTitleAr,
      ),
      limitations.copyWith(
        title: isEnglish ? _limitationsTitleEn : _limitationsTitleAr,
      ),
    ];
  }

  ResearchPlan heuristicPlan({
    required String topic,
    required String pathName,
    required String depthName,
    required CurriculumMatch? curriculum,
    required int chapterCount,
    required List<ResearchQuestion> questions,
    bool? isEnglishOverride,
  }) {
    final isAcademic = pathName == 'academic';
    final isHigh = isAcademic && depthName == 'high';
    final isMid = isAcademic && depthName == 'medium';
    final isLow = isAcademic && depthName == 'low';
    final isEnglish = isEnglishOverride ?? isEnglishText(topic);

    if (isHigh) {
      final chapters = isEnglish
          ? const [
              ResearchChapter(
                title: 'Problem Formulation, Literature Gap & Unified Notation',
                focus: 'Formalize core research questions, identify unresolved methodological or empirical gaps, and lock canonical notation across all sections.',
              ),
              ResearchChapter(
                title: 'Mathematical & Hierarchical Model Specification',
                focus: 'Specify observation and state equations, parameter spaces, prior distributions, structural assumptions, and formal identifiability conditions.',
              ),
              ResearchChapter(
                title: 'Identifiability, Prior Specification & Sensitivity Analysis',
                focus: 'State necessary and sufficient identifiability conditions, prove posterior propriety, and quantify prior sensitivity and weak-identification risks.',
              ),
              ResearchChapter(
                title: 'Posterior Inference & Computational Algorithms',
                focus: 'Derive conditional distributions, MCMC/HMC or variational inference algorithms, convergence guarantees, and exact computational complexity O(·).',
              ),
              ResearchChapter(
                title: 'Computational Complexity & Scalability Analysis',
                focus: 'Analyze time and memory complexity, scaling with series length and state dimension, and the trade-offs between exact and approximate inference.',
              ),
              ResearchChapter(
                title: 'Methodological Comparison & Trade-Off Matrix',
                focus: 'Contrast competing baseline models across uncertainty quantification, missing data handling, scalability, robustness, and interpretability.',
              ),
              ResearchChapter(
                title: 'Simulation Design & Empirical Validation Protocol',
                focus: 'Define synthetic stress-test scenarios and real-world benchmarks using CRPS, ELPD-LOO, MASE, coverage, R_hat, and ESS diagnostics.',
              ),
              ResearchChapter(
                title: 'Benchmark Datasets & Evaluation Metrics',
                focus: 'Document benchmark datasets, preprocessing, train/test splits, proper scoring rules, and reproducible evaluation protocols.',
              ),
              ResearchChapter(
                title: 'Robustness, Ablation & Sensitivity Experiments',
                focus: 'Specify ablation studies, prior and hyperparameter sensitivity, missing-data stress tests, and out-of-distribution robustness checks.',
              ),
              ResearchChapter(
                title: 'Reproducible Implementation Pipeline',
                focus: 'Provide complete, modular scientific code and preprocessing workflow reflecting the exact mathematical notation from Section 2.',
              ),
              ResearchChapter(
                title: 'Critical Limitations & Open Research Frontiers',
                focus: 'Diagnose explicit methodological weaknesses, approximation biases, identifiability bottlenecks, and concrete future research directions.',
              ),
            ]
          : const [
              ResearchChapter(
                title: 'صياغة الإشكالية والفجوة البحثية وميثاق الرموز الموحّد',
                focus: 'تحديد الأسئلة البحثية المحورية والفجوات المنهجية والتجريبية غير المحلولة وتثبيت ميثاق رموز موحّد لكل الفصول.',
              ),
              ResearchChapter(
                title: 'التوصيف الرياضي والهرمي للنموذج',
                focus: 'تحديد معادلات المشاهدة والحالة وفضاءات المعلمات والتوزيعات القبلية وشروط التحديد الرياضي للنموذج.',
              ),
              ResearchChapter(
                title: 'قابلية التحديد والتوزيعات القبلية وتحليل الحساسية',
                focus: 'صياغة شروط التحديد الضرورية والكافية وإثبات سلامة التوزيع اللاحق وتقدير حساسية النتائج للتوزيعات القبلية.',
              ),
              ResearchChapter(
                title: 'الاستدلال اللاحق والخوارزميات الحسابية',
                focus: 'اشتقاق التوزيعات الشرطية وخوارزميات MCMC/HMC/VI وتحليل التقارب والتعقيد الحسابي O(·) خطوة بخطوة.',
              ),
              ResearchChapter(
                title: 'التعقيد الحسابي وقابلية التوسع',
                focus: 'تحليل تعقيد الزمن والذاكرة والسلوك مع طول السلسلة وأبعاد الحالة والمفاضلات بين الاستدلال الدقيق والتقريبي.',
              ),
              ResearchChapter(
                title: 'المقارنة المنهجية ومصفوفة المفاضلات',
                focus: 'مقارنة صارمة مع النماذج المرجعية عبر تكميم عدم اليقين والبيانات المفقودة وقابلية التوسع وقابلية التفسير.',
              ),
              ResearchChapter(
                title: 'تصميم المحاكاة وبروتوكول التحقق التجريبي',
                focus: 'سيناريوهات بيانات اصطناعية ومقاييس معيارية حقيقية مثل CRPS وELPD-LOO وMASE وتغطية الفترات وR_hat وESS.',
              ),
              ResearchChapter(
                title: 'مجموعات البيانات المعيارية ومقاييس التقييم',
                focus: 'توثيق مجموعات البيانات المعيارية والمعالجة المسبقة وتقسيمات التدريب والاختبار وقواعد التسجيل السليمة وبروتوكول التقييم.',
              ),
              ResearchChapter(
                title: 'فحوص المتانة والاستبعاد وتحليل الحساسية',
                focus: 'تصميم تجارب الاستبعاد وحساسية التوزيعات القبلية والهايبربارامترات واختبارات البيانات المفقودة والمتانة خارج التوزيع.',
              ),
              ResearchChapter(
                title: 'مسار التنفيذ البرمجي القابل لإعادة الإنتاج',
                focus: 'شفرة علمية متكاملة ومنظمة تعكس الرموز الرياضية الدقيقة الواردة في القسم الثاني حرفيًا.',
              ),
              ResearchChapter(
                title: 'القيود النقدية والآفاق البحثية المفتوحة',
                focus: 'تشخيص نقاط الضعف المنهجية وتحيزات التقريب والاتجاهات البحثية المستقبلية المحددة وقابلة الاختبار.',
              ),
            ];
      final notationSummary = isEnglish
          ? '- Canonical scope: "$topic" (11 peer-reviewed sections, unified notation locked after Sections 1–2).\n'
                '- Deliverables: formal equations, identifiability conditions, complexity O(·), comparison matrix, validation protocol (CRPS, ELPD-LOO, MASE, R_hat, ESS), reproducible code.'
          : '- النطاق الموحّد: «$topic» (11 محاور بمعايير نشر محكّم، مع قفل ميثاق الرموز بعد القسمين 1–2).\n'
                '- المخرجات: معادلات رسمية، شروط التحديد، التعقيد O(·)، مصفوفة مقارنة، بروتوكول تحقق (CRPS، ELPD-LOO، MASE، R_hat، ESS)، وكود قابل لإعادة الإنتاج.';
      return ResearchPlan(
        title: topic,
        pathName: pathName,
        depthName: depthName,
        questions: questions,
        chapters: chapters,
        methodology: isEnglish
            ? 'Conference-grade synthesis: formal specification, algorithmic complexity, comparative trade-offs, and reproducible validation.'
            : 'منهجية محكّمة: توصيف رياضي رسمي، تعقيد خوارزمي، مصفوفة مفاضلات، وتحقق قابل لإعادة الإنتاج.',
        temporalScope: isEnglish
            ? 'Peer-reviewed foundational and recent literature (2020–2026) excluding generic web pages.'
            : 'أدبيات محكّمة مرجعية وحديثة (2020–2026) مع استبعاد الصفحات العامة غير الأكاديمية.',
        notationContract: notationSummary,
      );
    }

    if (isLow) {
      final lowChapters = isEnglish
          ? const [
              ResearchChapter(
                title: 'Core Definition & Formulation',
                focus: 'Present direct formal definitions, core notation, and key assumptions without introductory filler.',
              ),
              ResearchChapter(
                title: 'Key Methods Comparison',
                focus: 'Compare primary approaches in a concise structured matrix with verified [N] citations.',
              ),
              ResearchChapter(
                title: 'Practical Summary & Limitations',
                focus: 'Synthesize actionable takeaways alongside core methodological caveats and open constraints.',
              ),
            ]
          : const [
              ResearchChapter(
                title: 'التعريف والصياغة الأساسية',
                focus: 'عرض التعريف الرسمي والصيغ الأساسية والافتراضات بإيجاز ودون حشو.',
              ),
              ResearchChapter(
                title: 'مقارنة الطرق الرئيسية',
                focus:
                    'جدول مقارنة منظم للمناهج الأساسية مع استشهادات [N] موثقة.',
              ),
              ResearchChapter(
                title: 'الخلاصة العملية والقيود',
                focus: 'تلخيص النتائج القابلة للتطبيق وأبرز القيود المنهجية المفتوحة.',
              ),
            ];
      return ResearchPlan(
        title: topic,
        pathName: pathName,
        depthName: depthName,
        questions: questions,
        chapters: lowChapters,
        methodology: isEnglish
            ? 'Concise evidence-backed academic synthesis.'
            : 'تلخيص أكاديمي مركز مسند إلى الأدلة.',
        temporalScope: isEnglish
            ? 'Core and recent verified sources.'
            : 'المصادر الأساسية والحديثة الموثقة.',
      );
    }

    if (isMid) {
      final midChapters = isEnglish
          ? const [
              ResearchChapter(
                title: 'Theoretical Background & Problem Context',
                focus: 'Establish formal definitions, historical evolution, key assumptions, and central analytical scope grounded in verified sources.',
              ),
              ResearchChapter(
                title: 'Methodology & Core Models',
                focus: 'Detail primary modeling frameworks, estimation mechanisms, data requirements, and key algorithmic workflow steps rigorously.',
              ),
              ResearchChapter(
                title: 'Comparative Evaluation & Trade-Offs',
                focus: 'Contrast competing methodologies across accuracy, scalability, interpretability, robustness, and empirical performance evidence directly.',
              ),
              ResearchChapter(
                title: 'Applied Case Study & Implementation',
                focus: 'Illustrate practical deployment, benchmark diagnostics, operational constraints, and reproducible evaluation metrics on concrete scenarios.',
              ),
              ResearchChapter(
                title: 'Limitations & Conclusions',
                focus: 'Synthesize core findings, critically examine unresolved methodological weaknesses, and outline prioritized recommendations for practice.',
              ),
            ]
          : const [
              ResearchChapter(
                title: 'الخلفية النظرية وسياق الإشكالية',
                focus: 'ترسيخ التعريفات الرسمية والتطور التاريخي والافتراضات الأساسية ونطاق التحليل استنادًا إلى المصادر الموثقة.',
              ),
              ResearchChapter(
                title: 'المنهجية والنماذج الأساسية',
                focus: 'تفصيل أطر النمذجة الرئيسية وآليات التقدير ومتطلبات البيانات وخطوات العمل الخوارزمية الأساسية بدقة.',
              ),
              ResearchChapter(
                title: 'التقييم المقارن والمفاضلات',
                focus: 'المقارنة بين المناهج المتنافسة من حيث الدقة وقابلية التوسع والتفسير والمتانة والأدلة التجريبية المباشرة.',
              ),
              ResearchChapter(
                title: 'الحالة التطبيقية والتنفيذ العملي',
                focus: 'عرض التطبيق العملي وتشخيصات الأداء والقيود التشغيلية ومقاييس التقييم القابلة لإعادة الإنتاج بوضوح.',
              ),
              ResearchChapter(
                title: 'القيود والخاتمة والتوصيات',
                focus: 'تركيب أبرز النتائج ونقد نقاط الضعف المنهجية غير المحلولة وتقديم توصيات عملية مرتبة الأولوية.',
              ),
            ];
      return ResearchPlan(
        title: topic,
        pathName: pathName,
        depthName: depthName,
        questions: questions,
        chapters: midChapters,
        methodology: isEnglish
            ? 'Balanced analytical evaluation comparing theory, methodology, applied evidence, and critical limitations.'
            : 'تحليل أكاديمي متوازن يربط بين النظرية والمنهجية والتقييم المقارن والتطبيق والقيود.',
        temporalScope: isEnglish
            ? 'Recent verified evidence with essential historical context.'
            : 'أحدث الأدلة المتاحة مع سياق تاريخي عند الحاجة.',
      );
    }

    // School Track: student-friendly, engaging secondary-school plan
    final concepts = (curriculum?.concepts ?? const <String>[])
        .where((concept) => concept.length <= 60)
        .take(5)
        .toList(growable: false);
    final titles = <String>[];
    void add(String title) {
      if (titles.contains(title)) return;
      titles.add(title);
    }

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

    final conclusionTitle = titles.last;
    final selected = titles.take(chapterCount - 1).toList(growable: true);
    if (!selected.contains(conclusionTitle)) selected.add(conclusionTitle);
    while (selected.length < chapterCount && titles.isNotEmpty) {
      selected.add('محور إضافي ممتع حول $topic');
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
                ? 'تمهيد شيق يوضح أهمية الموضوع بلغة مبسطة'
                : index == selected.length - 1
                ? 'خلاصة واضحة وما تعلمناه دون أسئلة مناقشة'
                : 'شرح ممتع مدعوم بأمثلة حياتية وحقائق موثقة',
          ),
      ],
      methodology: 'عرض مدرسي مشوّق ومبسّط مدعوم بالأمثلة والحقائق الموثقة.',
      temporalScope: 'أحدث المعلومات المبسطة والمناسبة لطلاب المرحلة الثانوية.',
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

  static int _wordCount(String text) =>
      text.split(RegExp(r'\s+')).where((word) => word.trim().isNotEmpty).length;
}
