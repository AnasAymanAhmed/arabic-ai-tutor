import 'package:flutter/services.dart';

import '../models/curriculum.dart';

/// A curriculum section (lesson or book section) that matches a research
/// topic. The research engine uses it as a seed and then expands beyond it
/// with external, documented sources.
class CurriculumMatch {
  final String subject;
  final String title;
  final String? unit;
  final List<String> concepts;
  final String excerpt;
  final double relevance;

  const CurriculumMatch({
    required this.subject,
    required this.title,
    this.unit,
    this.concepts = const [],
    this.excerpt = '',
    this.relevance = 0,
  });

  bool get hasConcepts => concepts.isNotEmpty;

  String get label => unit == null || unit!.isEmpty
      ? '$subject — $title'
      : '$subject — $unit / $title';

  String get promptBlock {
    final buffer = StringBuffer()
      ..writeln('ارتبط موضوع البحث بالمنهج المصري للصف الأول الثانوي:')
      ..writeln('- $label');
    if (concepts.isNotEmpty) {
      buffer.writeln('المفاهيم الأساسية المستخرجة من المنهج:');
      for (final concept in concepts.take(10)) {
        buffer.writeln('- $concept');
      }
      buffer.writeln(
        'ابدأ من هذه المفاهيم كأساس، ثم وسّعها بمصادر خارجية موثقة. لا تحشُ البحث بتفاصيل المنهج دون صلة بالسؤال.',
      );
    }
    return buffer.toString().trimRight();
  }

  Map<String, dynamic> toJson() => {
    'subject': subject,
    'title': title,
    if (unit != null) 'unit': unit,
    'concepts': concepts,
    'excerpt': excerpt,
    'relevance': relevance,
  };

  factory CurriculumMatch.fromJson(Map value) => CurriculumMatch(
    subject: value['subject'] as String? ?? 'المنهج',
    title: value['title'] as String? ?? '',
    unit: value['unit'] as String?,
    concepts:
        (value['concepts'] as List?)?.whereType<String>().toList() ?? const [],
    excerpt: value['excerpt'] as String? ?? '',
    relevance: (value['relevance'] as num?)?.toDouble() ?? 0,
  );
}

/// Matches a free research topic against the locally uploaded curriculum
/// books (`books/English.md`, `books/science.md`, ...) and the structured
/// lessons. Matching is bilingual: Arabic research topics are mapped to
/// English science keywords so the English science book still contributes
/// its concepts.
class CurriculumContextService {
  const CurriculumContextService();

  static const List<String> _bookAssets = [
    'books/English.md',
    'books/science.md',
  ];

  static List<_CurriculumSection>? _cachedSections;

  static const Set<String> _stopwords = {
    'من', 'في', 'على', 'عن', 'الى', 'إلى', 'مع', 'هذا', 'هذه', 'ذلك', 'تلك',
    'التي', 'الذي', 'الذين', 'ما', 'هل', 'كيف', 'لماذا', 'متى', 'اين', 'أين',
    'بين', 'بعد', 'قبل', 'خلال', 'عند', 'كل', 'بعض', 'او', 'أو', 'و', 'ثم',
    'كما', 'قد', 'لا', 'ان', 'إن', 'أن', 'هو', 'هي', 'هم', 'كان', 'كانت',
    'يكون', 'دراسة', 'بحث', 'موضوع', 'مقدمة', 'خاتمة', 'the', 'and', 'for',
    'with', 'from', 'this', 'that', 'are', 'was', 'were', 'has', 'have',
    'into', 'about', 'what', 'how', 'why', 'when', 'where', 'which', 'its',
    'their', 'research', 'study', 'introduction', 'chapter', 'unit', 'lesson',
    'overview', 'summary',
  };

  /// Small bilingual glossary used only for matching, never for generating
  /// content. It lets an Arabic topic reach the English science curriculum.
  static const Map<String, List<String>> _glossary = {
    'بيئة': ['environment', 'environmental', 'ecosystem'],
    'بيئي': ['environmental'],
    'نظام': ['system', 'ecosystem'],
    'ماء': ['water'],
    'مياه': ['water'],
    'محيط': ['ocean', 'marine', 'sea'],
    'محيطات': ['ocean', 'marine', 'sea'],
    'بحار': ['sea', 'marine'],
    'بحر': ['sea', 'marine'],
    'تلوث': ['pollution', 'pollutant', 'contamination'],
    'ملوث': ['pollutant', 'pollution'],
    'بلاستيك': ['plastic', 'microplastic'],
    'بلاستيكي': ['plastic', 'microplastic'],
    'مناخ': ['climate'],
    'تغير': ['change'],
    'احتباس': ['greenhouse', 'warming'],
    'حرارة': ['heat', 'temperature', 'thermal'],
    'طاقة': ['energy'],
    'شمسية': ['solar'],
    'متجددة': ['renewable'],
    'تربة': ['soil'],
    'هواء': ['air'],
    'تنفس': ['respiration', 'breathing'],
    'ضوء': ['light', 'photosynthesis'],
    'بناء': ['photosynthesis', 'building'],
    'ضوئي': ['photosynthesis'],
    'خلية': ['cell', 'cellular'],
    'خلايا': ['cells', 'cellular'],
    'تكاثر': ['reproduction'],
    'وراثة': ['genetics', 'heredity'],
    'جينات': ['genes', 'genetics'],
    'دنا': ['dna'],
    'بروتين': ['protein'],
    'انزيم': ['enzyme'],
    'إنزيم': ['enzyme'],
    'تفاعل': ['reaction'],
    'كيمياء': ['chemical', 'chemistry'],
    'كيميائي': ['chemical'],
    'عضوي': ['organic'],
    'مركب': ['compound'],
    'عنصر': ['element'],
    'ذرة': ['atom'],
    'جزيء': ['molecule'],
    'ضغط': ['pressure'],
    'كهرباء': ['electricity', 'electric'],
    'كهربائي': ['electric', 'electrical'],
    'مغناطيس': ['magnet', 'magnetic'],
    'موجة': ['wave'],
    'صوت': ['sound'],
    'جهاز': ['system', 'device'],
    'دورة': ['cycle'],
    'كربون': ['carbon'],
    'نيتروجين': ['nitrogen'],
    'اكسجين': ['oxygen'],
    'أكسجين': ['oxygen'],
    'غذاء': ['food', 'nutrition'],
    'تغذية': ['nutrition'],
    'هضم': ['digestion'],
    'دم': ['blood'],
    'قلب': ['heart'],
    'رئة': ['lung', 'respiratory'],
    'جهاز مناعي': ['immune', 'immunity'],
    'مناعة': ['immunity', 'immune'],
    'بكتيريا': ['bacteria'],
    'فيروس': ['virus', 'viral'],
    'مرض': ['disease'],
    'صحة': ['health'],
    'دواء': ['drug', 'medicine'],
    'تلقيح': ['vaccine', 'vaccination'],
    'سرطان': ['cancer'],
    'وراثي': ['genetic'],
    'تطور': ['evolution'],
    'انقراض': ['extinction'],
    'تنوع': ['diversity', 'biodiversity'],
    'حيوان': ['animal'],
    'حيوانات': ['animals'],
    'نبات': ['plant'],
    'نباتات': ['plants'],
    'زراعة': ['agriculture'],
    'محصول': ['crop'],
    'غذائي': ['food'],
    'سماد': ['fertilizer'],
    'مبيد': ['pesticide'],
    'انسان': ['human'],
    'إنسان': ['human'],
    'مجتمع': ['society', 'community'],
    'سكان': ['population'],
    'نمو': ['growth'],
    'اقتصاد': ['economy', 'economic'],
    'صناعة': ['industry', 'industrial'],
    'تقنية': ['technology', 'technological'],
    'تكنولوجيا': ['technology'],
    'حاسوب': ['computer'],
    'ذكاء': ['intelligence'],
    'اصطناعي': ['artificial'],
    'روبوت': ['robot', 'robotics'],
    'اتصالات': ['communication', 'telecommunications'],
    'شبكة': ['network'],
    'انترنت': ['internet'],
    'أمن': ['security'],
    'بيانات': ['data'],
    'خوارزمية': ['algorithm'],
    'برمجة': ['programming'],
    'لغة': ['language'],
    'انجليزي': ['english'],
    'انجليزية': ['english'],
    'قواعد': ['grammar'],
    'مفردات': ['vocabulary'],
    'قراءة': ['reading'],
    'كتابة': ['writing'],
    'استماع': ['listening'],
    'تحدث': ['speaking'],
    'ادب': ['literature'],
    'شعر': ['poetry'],
    'نثر': ['prose'],
    'رواية': ['novel'],
    'قصة': ['story'],
    'مسرح': ['theatre', 'drama'],
    'نحو': ['grammar'],
    'بلاغة': ['rhetoric'],
    'فلك': ['astronomy', 'space'],
    'فضاء': ['space'],
    'كواكب': ['planets'],
    'نجوم': ['stars'],
    'ارض': ['earth'],
    'أرض': ['earth'],
    'زلازل': ['earthquake'],
    'براكين': ['volcano'],
    'صخور': ['rocks'],
    'معادن': ['minerals'],
    'ماء جوفي': ['groundwater'],
    'ساحل': ['coast', 'coastal'],
    'شعاب': ['reef', 'coral'],
    'مرجانية': ['coral'],
    'اسماك': ['fish'],
    'أسماك': ['fish'],
    'كائنات': ['organisms'],
    'موارد': ['resources'],
    'استدامة': ['sustainability', 'sustainable'],
    'تنمية': ['development'],
    'نفايات': ['waste'],
    'اعادة تدوير': ['recycling'],
    'إعادة تدوير': ['recycling'],
  };

  Future<CurriculumMatch?> find(String topic) async {
    final normalizedTopic = _normalize(topic);
    final tokens = _tokens(normalizedTopic);
    if (tokens.isEmpty) return null;
    final expanded = <String>{...tokens};
    for (final token in tokens) {
      for (final entry in _glossary.entries) {
        final key = _normalize(entry.key);
        if (key == token || key.contains(token) || token.contains(key)) {
          expanded.addAll(entry.value.map(_normalize));
        }
      }
    }
    final sections = await _sections();
    _CurriculumSection? best;
    var bestScore = 0.0;
    for (final section in sections) {
      final score = section.score(normalizedTopic, expanded);
      if (score > bestScore) {
        bestScore = score;
        best = section;
      }
    }
    final threshold = (tokens.length * 1.5).clamp(4.0, 14.0);
    if (best == null || bestScore < threshold) return null;
    final concepts = best.concepts(expanded);
    return CurriculumMatch(
      subject: best.subject,
      title: best.title,
      unit: best.unit,
      concepts: concepts,
      excerpt: best.excerpt,
      relevance: (bestScore / (bestScore + 6)).clamp(0.0, 1.0),
    );
  }

  Future<List<_CurriculumSection>> _sections() async {
    final cached = _cachedSections;
    if (cached != null) return cached;
    final sections = <_CurriculumSection>[];
    for (final lesson in AppCurriculum.lessons) {
      sections.add(
        _CurriculumSection(
          subject: lesson['subject'] ?? 'المنهج',
          title: lesson['title'] ?? 'درس',
          unit: null,
          content: lesson['content'] ?? '',
        ),
      );
    }
    final books = Map<String, String>.from(AppCurriculum.books);
    for (final asset in _bookAssets) {
      if (books.keys.any(
        (key) => key.split('/').last.toLowerCase() == asset.split('/').last,
      )) {
        continue;
      }
      try {
        books[asset] = await rootBundle.loadString(asset);
      } on Object {
        // Assets are unavailable in pure unit tests and on some platforms;
        // matching then relies on the structured lessons only.
      }
    }
    for (final entry in books.entries) {
      sections.addAll(_parseBook(entry.key, entry.value));
    }
    _cachedSections = List.unmodifiable(sections);
    return _cachedSections!;
  }

  static List<_CurriculumSection> _parseBook(String path, String markdown) {
    final name = path.split('/').last.toLowerCase();
    final subject = name.contains('science')
        ? 'العلوم المتكاملة'
        : name.contains('english')
        ? 'اللغة الإنجليزية'
        : 'المنهج';
    final lines = markdown.replaceAll('\r\n', '\n').split('\n');
    final sections = <_CurriculumSection>[];
    String? currentUnit;
    String? currentTitle;
    final buffer = StringBuffer();
    var startLine = 0;

    void flush() {
      if (currentTitle == null) return;
      sections.add(
        _CurriculumSection(
          subject: subject,
          title: currentTitle,
          unit: currentUnit,
          content: buffer.toString(),
          startLine: startLine,
        ),
      );
      buffer.clear();
    }

    final heading = RegExp(r'^(#{1,4})\s+(.+)$');
    for (var index = 0; index < lines.length; index++) {
      final match = heading.firstMatch(lines[index].trim());
      if (match == null) {
        if (currentTitle != null) buffer.writeln(lines[index]);
        continue;
      }
      final level = match.group(1)!;
      final title = match.group(2)!.trim();
      flush();
      if (level.length <= 2) {
        currentUnit = title;
      }
      currentTitle = title;
      startLine = index;
    }
    flush();
    // Deduplicate sections whose content is empty (pure unit headings).
    return sections
        .where(
          (section) =>
              section.content.trim().length > 80 ||
              section.title.split(' ').length > 2,
        )
        .toList(growable: false);
  }

  // Kept local: curriculum folding, unrelated to ResearchText.sanitize.
  static String _normalize(String value) {
    var text = value.toLowerCase().trim();
    text = text.replaceAll(
      RegExp(r'[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]'),
      '',
    );
    text = text
        .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
        .replaceAll(RegExp(r'\s+'), ' ');
    return text;
  }

  static Set<String> _tokens(String normalized) => {
    for (final token in normalized.split(' '))
      if (token.length >= 3 && !_stopwords.contains(token)) token,
  };
}

class _CurriculumSection {
  final String subject;
  final String title;
  final String? unit;
  final String content;
  final int startLine;

  _CurriculumSection({
    required this.subject,
    required this.title,
    required this.unit,
    required this.content,
    this.startLine = 0,
  });

  late final String _normalizedTitle = CurriculumContextService._normalize(
    title,
  );
  late final String _normalizedContent = CurriculumContextService._normalize(
    content,
  );
  late final String _normalizedUnit = CurriculumContextService._normalize(
    unit ?? '',
  );

  double score(String topic, Set<String> tokens) {
    var score = 0.0;
    if (topic.length >= 6 && _normalizedContent.contains(topic)) {
      score += 8;
    }
    if (topic.length >= 6 && _normalizedTitle.contains(topic)) {
      score += 10;
    }
    for (final token in tokens) {
      var hit = false;
      if (_normalizedTitle.contains(token)) {
        score += 4;
        hit = true;
      }
      if (_normalizedUnit.contains(token)) {
        score += 1.5;
        hit = true;
      }
      final occurrences = _countOccurrences(_normalizedContent, token);
      if (occurrences > 0) {
        score += 1.5 * occurrences.clamp(1, 3);
        hit = true;
      }
      if (!hit && token.length >= 5 && _normalizedContent.contains(token)) {
        score += 0.5;
      }
    }
    // Prefer leaf lessons/sections over broad unit headings.
    if (content.length > 600) score += 0.5;
    return score;
  }

  List<String> concepts(Set<String> tokens) {
    final concepts = <String>[];
    void add(String value) {
      var clean = value
          .replaceAll(RegExp(r'\*\*|\*|__|_'), '')
          .replaceAll(RegExp(r'\[[^\]]*\]\([^)]*\)'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      clean = clean.replaceAll(RegExp(r'[:：.]$'), '').trim();
      if (clean.length < 3 || clean.length > 80) return;
      final normalized = CurriculumContextService._normalize(clean);
      if (concepts.any(
        (existing) =>
            CurriculumContextService._normalize(existing) == normalized,
      )) {
        return;
      }
      concepts.add(clean);
    }

    if (unit != null && unit!.trim().isNotEmpty && unit != title) add(unit!);
    add(title);
    for (final match in RegExp(
      r'^#{3,4}\s+(.+)$',
      multiLine: true,
    ).allMatches(content)) {
      add(match.group(1)!);
    }
    for (final match in RegExp(
      r'\*\*([^*\n]{3,70})\*\*',
    ).allMatches(content)) {
      add(match.group(1)!);
    }
    final contentTokens = tokens
        .where((token) => token.length >= 4)
        .where((token) => _normalizedContent.contains(token))
        .take(6);
    for (final token in contentTokens) {
      final match = RegExp(
        '([^\\n.]{0,40}${RegExp.escape(token)}[^\\n.]{0,40})',
        caseSensitive: false,
      ).firstMatch(content);
      if (match != null) add(match.group(1)!);
    }
    return concepts.take(10).toList(growable: false);
  }

  String get excerpt {
    final clean = content
        .replaceAll(RegExp(r'!\[[^\]]*\]\([^)]*\)'), '')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r'\n{2,}'), '\n')
        .trim();
    return clean.length <= 700 ? clean : '${clean.substring(0, 700)}…';
  }

  static int _countOccurrences(String haystack, String needle) {
    if (needle.isEmpty) return 0;
    var count = 0;
    var index = haystack.indexOf(needle);
    while (index >= 0 && count < 5) {
      count++;
      index = haystack.indexOf(needle, index + needle.length);
    }
    return count;
  }
}
