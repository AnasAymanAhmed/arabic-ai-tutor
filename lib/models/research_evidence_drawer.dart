import '../utils/research_text.dart';
import '../utils/html_text.dart';

/// Default character budget kept for each evidence card. Each card should
/// hold a rich passage (2,500-3,000 characters) so chapters can be written
/// from the drawer without re-querying the providers.
const int researchCardContentBudget = 2800;

/// A single evidence card stored in the research drawer and in SQLite.
///
/// [kind] distinguishes a full text passage (`fulltext`), an academic
/// abstract (`abstract`), a search snippet (`snippet`) or a user PDF extract
/// (`pdf`). Keeping this distinction explicit prevents the writer from
/// treating an abstract as if it were a full paper.
class ResearchEvidenceCard {
  final int number;
  final String title;
  final String? uri;
  final String? excerpt;
  final String type;

  /// fulltext | abstract | snippet | pdf
  final String kind;
  final List<String> authors;
  final int? year;
  final String? venue;
  final String? publishedAt;
  final String? fullText;
  final String? abstractText;

  /// The research question that produced this card.
  final String? query;
  final String? provider;
  final double score;
  final String? credibility;

  /// OpenAlex work identifier (`https://openalex.org/W...`) when available so
  /// the citation-graph snowball pass can query forward/backward citations.
  final String? openAlexId;
  final int? citationCount;
  final List<String> referencedWorks;
  final List<String> relatedWorks;

  const ResearchEvidenceCard({
    required this.number,
    required this.title,
    this.uri,
    this.excerpt,
    this.type = 'web',
    this.kind = 'snippet',
    this.authors = const [],
    this.year,
    this.venue,
    this.publishedAt,
    this.fullText,
    this.abstractText,
    this.query,
    this.provider,
    this.score = 0,
    this.credibility,
    this.openAlexId,
    this.citationCount,
    this.referencedWorks = const [],
    this.relatedWorks = const [],
  });

  bool get hasFullText => (fullText ?? '').trim().isNotEmpty;

  bool get hasAbstract => (abstractText ?? '').trim().isNotEmpty;

  String get content {
    final text = hasFullText
        ? fullText!
        : hasAbstract
        ? abstractText!
        : excerpt ?? '';
    return _normalize(text);
  }

  String get kindLabel => switch (kind) {
    'fulltext' => 'نص كامل',
    'abstract' => 'ملخص دراسة',
    'pdf' => 'ملف مرفوع',
    _ => 'مقتطف',
  };

  String get typeLabel => switch (type) {
    'academic' => 'مصدر أكاديمي',
    'official' => 'مصدر رسمي',
    'file' => 'ملف المستخدم',
    _ => 'مصدر إلكتروني',
  };

  ResearchEvidenceCard copyWith({
    int? number,
    String? title,
    String? uri,
    String? excerpt,
    String? type,
    String? kind,
    List<String>? authors,
    int? year,
    String? venue,
    String? publishedAt,
    String? fullText,
    String? abstractText,
    String? query,
    String? provider,
    double? score,
    String? credibility,
    String? openAlexId,
    int? citationCount,
    List<String>? referencedWorks,
    List<String>? relatedWorks,
  }) => ResearchEvidenceCard(
    number: number ?? this.number,
    title: title ?? this.title,
    uri: uri ?? this.uri,
    excerpt: excerpt ?? this.excerpt,
    type: type ?? this.type,
    kind: kind ?? this.kind,
    authors: authors ?? this.authors,
    year: year ?? this.year,
    venue: venue ?? this.venue,
    publishedAt: publishedAt ?? this.publishedAt,
    fullText: fullText ?? this.fullText,
    abstractText: abstractText ?? this.abstractText,
    query: query ?? this.query,
    provider: provider ?? this.provider,
    score: score ?? this.score,
    credibility: credibility ?? this.credibility,
    openAlexId: openAlexId ?? this.openAlexId,
    citationCount: citationCount ?? this.citationCount,
    referencedWorks: referencedWorks ?? this.referencedWorks,
    relatedWorks: relatedWorks ?? this.relatedWorks,
  );

  Map<String, dynamic> toJson() => {
    'number': number,
    'title': title,
    if (uri != null) 'uri': uri,
    if (excerpt != null) 'excerpt': excerpt,
    'type': type,
    'kind': kind,
    if (authors.isNotEmpty) 'authors': authors,
    if (year != null) 'year': year,
    if (venue != null) 'venue': venue,
    if (publishedAt != null) 'publishedAt': publishedAt,
    if (fullText != null) 'fullText': fullText,
    if (abstractText != null) 'abstractText': abstractText,
    if (query != null) 'query': query,
    if (provider != null) 'provider': provider,
    'score': score,
    if (credibility != null) 'credibility': credibility,
    if (openAlexId != null) 'openAlexId': openAlexId,
    if (citationCount != null) 'citationCount': citationCount,
    if (referencedWorks.isNotEmpty) 'referencedWorks': referencedWorks,
    if (relatedWorks.isNotEmpty) 'relatedWorks': relatedWorks,
  };

  factory ResearchEvidenceCard.fromJson(Map value) => ResearchEvidenceCard(
    number: value['number'] as int? ?? 1,
    title: (value['title'] as String?)?.trim().isNotEmpty == true
        ? (value['title'] as String).trim()
        : 'مصدر',
    uri: value['uri'] as String?,
    excerpt: value['excerpt'] as String?,
    type: value['type'] as String? ?? 'web',
    kind: value['kind'] as String? ?? 'snippet',
    authors:
        (value['authors'] as List?)?.whereType<String>().toList() ?? const [],
    year: value['year'] as int?,
    venue: value['venue'] as String?,
    publishedAt: value['publishedAt'] as String?,
    fullText: value['fullText'] as String?,
    abstractText: value['abstractText'] as String?,
    query: value['query'] as String?,
    provider: value['provider'] as String?,
    score: (value['score'] as num?)?.toDouble() ?? 0,
    credibility: value['credibility'] as String?,
    openAlexId: value['openAlexId'] as String?,
    citationCount: (value['citationCount'] as num?)?.toInt(),
    referencedWorks:
        (value['referencedWorks'] as List?)?.whereType<String>().toList() ??
        const [],
    relatedWorks:
        (value['relatedWorks'] as List?)?.whereType<String>().toList() ??
        const [],
  );

  String toPromptBlock({int budget = researchCardContentBudget}) {
    final buffer = StringBuffer()
      ..writeln('[$number] $title')
      ..writeln('النوع: $typeLabel • $kindLabel');
    final cleanAuthors = authors
        .map((author) => author.trim())
        .where((author) => author.isNotEmpty)
        .take(8)
        .toList(growable: false);
    if (cleanAuthors.isNotEmpty) {
      buffer.writeln('المؤلف/الجهة: ${cleanAuthors.join('، ')}');
    }
    if (venue != null && venue!.trim().isNotEmpty) {
      buffer.writeln('المصدر: ${venue!.trim()}');
    }
    if (year != null) buffer.writeln('سنة النشر: $year');
    if (uri != null && uri!.trim().isNotEmpty) buffer.writeln('الرابط: $uri');
    final body = truncateText(_normalize(content), budget);
    if (body.isNotEmpty) buffer.writeln('المحتوى:\n$body');
    return buffer.toString().trimRight();
  }

  /// Deterministic reference line built only from stored metadata, following
  /// the unified format `[N] Authors (Year). Title. Venue. DOI/arXiv/URL`.
  /// It never invents an author or a placeholder such as `[بدون مؤلف]`.
  String toReference({bool markdownLink = false}) {
    final cleanAuthors = authors
        .map((author) => author.trim())
        .where((author) => author.isNotEmpty && author != '[بدون مؤلف]')
        .take(8)
        .toList(growable: false);
    var cleanTitle = title.trim().replaceAll('[بدون مؤلف]', '').trim();
    if (cleanTitle.isEmpty) cleanTitle = 'مصدر موثق';
    final latin = RegExp(r'[A-Za-z]')
        .allMatches('${cleanAuthors.join(' ')} $cleanTitle')
        .length;
    final arabic = RegExp(r'[\u0600-\u06FF]')
        .allMatches('${cleanAuthors.join(' ')} $cleanTitle')
        .length;
    final isEnglishEntry = latin > arabic && latin > 0;

    final parts = <String>[];
    if (cleanAuthors.isNotEmpty) {
      parts.add(
        '${cleanAuthors.join(isEnglishEntry ? ', ' : '، ')} ${year == null ? '' : '($year).'}'
            .trim(),
      );
    } else if (type == 'file') {
      parts.add(
        isEnglishEntry ? 'Uploaded user file' : 'ملف المستخدم المرفوع',
      );
      if (year != null) parts.add('($year).');
    } else if (year != null) {
      parts.add('($year).');
    }
    if (!cleanTitle.endsWith('.') &&
        !cleanTitle.endsWith('؟') &&
        !cleanTitle.endsWith('!')) {
      cleanTitle = '$cleanTitle.';
    }
    parts.add(cleanTitle);
    if (venue != null && venue!.trim().isNotEmpty) {
      parts.add('${venue!.trim()}.');
    }
    var line = '[$number] ${parts.join(' ')}'.trim();
    if (uri != null && uri!.trim().isNotEmpty) {
      final link = uri!.trim();
      final decoded = ResearchText.decodeUrl(link);
      final idType = link.contains('doi.org')
          ? 'DOI'
          : link.contains('arxiv.org')
          ? 'arXiv'
          : 'URL';
      if (markdownLink && !isEnglishEntry) {
        line = '$line [$idType]($link)';
      } else {
        line = '$line $idType: $decoded';
      }
    } else if (type == 'file') {
      line = '$line (ملف المستخدم المرفوع: ${title.trim()})';
    }
    return line;
  }

  // Kept local: ResearchText.sanitize, unlike CurriculumContextService._normalize.
  static String _normalize(String text) => ResearchText.sanitize(text);

}

/// The research evidence drawer: an ordered, re-numbered collection of cards
/// used by the writers, the UI and the deterministic bibliography.
class ResearchEvidenceDrawer {
  final List<ResearchEvidenceCard> cards;

  ResearchEvidenceDrawer(Iterable<ResearchEvidenceCard> sources)
    : cards = List.unmodifiable(_numberSources(sources.toList()));

  static List<ResearchEvidenceCard> _numberSources(
    List<ResearchEvidenceCard> sources,
  ) => [
    for (var index = 0; index < sources.length; index++)
      sources[index].copyWith(number: index + 1),
  ];

  int get fullTextCount => cards.where((card) => card.hasFullText).length;

  int get abstractCount => cards.where((card) => card.hasAbstract).length;

  List<Map<String, dynamic>> toJson() =>
      cards.map((card) => card.toJson()).toList(growable: false);

  String get references => cards.map((card) => card.toReference()).join('\n');

  /// Rich evidence passed to the writer models. The per-card budget keeps the
  /// request size predictable while preserving full text where available.
  String get evidence => [
    for (final card in cards) card.toPromptBlock(),
  ].join('\n\n');

  String get evidenceSummary {
    if (cards.isEmpty) return 'لا توجد بطاقات أدلة.';
    return '${cards.length} بطاقة • $fullTextCount نص كامل • '
        '$abstractCount ملخص دراسة';
  }

  /// Bibliography generated from the curated cards.
  ///
  /// Source language is never a filter: an English report may legitimately
  /// cite Arabic-language papers. Only known non-academic hosts are dropped,
  /// and if that would empty the list every curated card is kept, so valid
  /// sources are never wiped out.
  /// The bibliography in print order plus the body-number remap.
  ///
  /// [onlyNumbers] restricts the list to the cited entries (F7); the survivors
  /// are renumbered `1..k`, and a citation of a duplicate URL or of a filtered
  /// host is remapped onto the entry that is actually printed.
  ({List<ResearchEvidenceCard> entries, Map<int, int> remap}) bibliographyPlan({
    required bool isEnglish,
    Set<int>? onlyNumbers,
  }) {
    if (cards.isEmpty) {
      return (entries: const [], remap: const {});
    }
    final cited = (onlyNumbers == null || onlyNumbers.isEmpty)
        ? null
        : onlyNumbers;
    final base = cited == null
        ? (isEnglish
              ? cards.where((card) => !_isLowQualityHost(card.uri)).toList()
              : [...cards])
        : [
            for (final card in cards)
              if (cited.contains(card.number)) card,
          ];
    final pool = base.isEmpty ? cards : base;
    final entries = <ResearchEvidenceCard>[];
    final remap = <int, int>{};
    final seenUrls = <String, int>{};
    for (final card in pool) {
      final url = (card.uri ?? '').trim().toLowerCase();
      if (url.isNotEmpty) {
        final kept = seenUrls[url];
        if (kept != null) {
          remap[card.number] = kept;
          continue;
        }
      }
      final number = entries.length + 1;
      if (url.isNotEmpty) seenUrls[url] = number;
      if (number != card.number) remap[card.number] = number;
      entries.add(card.copyWith(number: number));
    }
    return (entries: entries, remap: remap);
  }

  /// Bibliography generated from the curated cards.
  ///
  /// Source language is never a filter: an English report may legitimately
  /// cite Arabic-language papers. Only known non-academic hosts are dropped,
  /// and if that would empty the list every curated card is kept, so valid
  /// sources are never wiped out.
  String bibliographyFor({required bool isEnglish, Set<int>? onlyNumbers}) {
    final plan = bibliographyPlan(
      isEnglish: isEnglish,
      onlyNumbers: onlyNumbers,
    );
    if (plan.entries.isEmpty) return '';
    final lines = [
      for (final card in plan.entries)
        card.toReference(markdownLink: !isEnglish),
    ];
    final heading = isEnglish
        ? '## References & Verified Sources'
        : '## 📚 قائمة المصادر والمراجع الموثقة';
    return '$heading\n\n${lines.join('\n\n')}';
  }

  static const Set<String> _lowQualityHosts = {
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
    'geeksforgeeks.org',
    'wikihow.com',
  };

  static bool _isLowQualityHost(String? uri) {
    final host = Uri.tryParse(uri ?? '')?.host.toLowerCase() ?? '';
    if (host.isEmpty) return false;
    return _lowQualityHosts.any(
      (domain) => host == domain || host.endsWith('.$domain'),
    );
  }

  String get bibliography => bibliographyFor(isEnglish: false);

  /// Removes any model-written references/bibliography section from [text].
  /// Call this before the deterministic appendices are appended: a stray
  /// `## References` heading must never swallow Appendices A–C.
  String stripReferences(String text) => _stripReferences(text);

  String appendReferences(
    String text, {
    bool stripExisting = true,
    Set<int>? onlyNumbers,
  }) {
    if (cards.isEmpty) return text.trimRight();
    final scoped = stripExisting ? _stripReferences(text) : text.trimRight();
    final latin = RegExp(r'[A-Za-z]').allMatches(scoped).length;
    final arabic = RegExp(r'[\u0600-\u06FF]').allMatches(scoped).length;
    final total = latin + arabic;
    final isEn = total > 0 && (latin / total) > 0.60;
    final plan = bibliographyPlan(isEnglish: isEn, onlyNumbers: onlyNumbers);
    if (plan.entries.isEmpty) return scoped.trimRight();
    final withoutReferences = plan.remap.isEmpty
        ? scoped
        : ResearchText.remapCitations(scoped, plan.remap);
    final lines = [
      for (final card in plan.entries)
        card.toReference(markdownLink: !isEn),
    ];
    final heading = isEn
        ? '## References & Verified Sources'
        : '## 📚 قائمة المصادر والمراجع الموثقة';
    return '${withoutReferences.trimRight()}\n\n---\n\n'
        '$heading\n\n${lines.join('\n\n')}\n';
  }

  /// The reference numbers a finished document cites (`[n]`, fenced code and
  /// `[n](url)` links excluded, a 4-digit year is not a citation).
  static Set<int> citedNumbersIn(String text) {
    final numbers = <int>{};
    var inFence = false;
    for (final line in text.replaceAll('\r\n', '\n').split('\n')) {
      if (line.trimLeft().startsWith('```')) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      for (final match in RegExp(r'\[(\d{1,4})\](?!\()').allMatches(line)) {
        final value = int.tryParse(match.group(1)!) ?? 0;
        if (value >= 1900 && value <= 2100) continue;
        numbers.add(value);
      }
    }
    return numbers;
  }

  /// The strip is anchored to a real heading (`#` required) and stops at the
  /// next heading of level 1–3, so appendices that follow stay intact.
  static String _stripReferences(String text) {
    final pattern = RegExp(
      r'\n{1,3}#{1,4}\s*(?:📚\s*)?(?:قائمة\s+)?(?:المصادر\s+والمراجع|المراجع\s+والمصادر|المصادر|المراجع|References|Bibliography|Works\s+Cited)[^\n]*\n(?:(?!\n#{1,3}\s)[\s\S])*',
      caseSensitive: false,
    );
    return text.replaceFirst(pattern, '').trimRight();
  }
}
