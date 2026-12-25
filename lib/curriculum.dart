import 'dart:convert';
import 'dart:math';

class CurriculumContent {
  final String basePrompt;
  final String debatePrompt;
  final List<Map<String, String>> lessons;
  final String englishContent;
  final String scienceContent;

  const CurriculumContent({
    required this.basePrompt,
    required this.debatePrompt,
    required this.lessons,
    this.englishContent = '',
    this.scienceContent = '',
  });

  factory CurriculumContent.fromJson(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('يجب أن يكون المنهج كائن JSON.');
    }
    if (decoded['schema_version'] != 1 || decoded['grade'] is! String) {
      throw const FormatException('إصدار المنهج أو صفه الدراسي غير مدعوم.');
    }

    final instructions = decoded['system_instructions'];
    final rawLessons = decoded['lessons'];
    if (instructions is! Map<String, dynamic> ||
        instructions['tutor'] is! String ||
        instructions['debate'] is! String ||
        rawLessons is! List ||
        rawLessons.isEmpty) {
      throw const FormatException('بيانات تعليمات المدرس أو الدروس غير مكتملة.');
    }

    final lessons = <Map<String, String>>[];
    for (final rawLesson in rawLessons) {
      if (rawLesson is! Map<String, dynamic> ||
          rawLesson['subject'] is! String ||
          rawLesson['title'] is! String ||
          rawLesson['content'] is! String) {
        throw const FormatException('صيغة أحد دروس المنهج غير صالحة.');
      }
      final subject = (rawLesson['subject'] as String).trim();
      final title = (rawLesson['title'] as String).trim();
      final content = (rawLesson['content'] as String).trim();
      if (subject.isEmpty || title.isEmpty || content.isEmpty) {
        throw const FormatException('لا يمكن أن يكون عنوان الدرس أو محتواه فارغًا.');
      }
      lessons.add({'subject': subject, 'title': title, 'content': content});
    }

    final basePrompt = (instructions['tutor'] as String).trim();
    final debatePrompt = (instructions['debate'] as String).trim();
    if (basePrompt.isEmpty || debatePrompt.isEmpty) {
      throw const FormatException('تعليمات المدرس لا يمكن أن تكون فارغة.');
    }
    final books = decoded['books'];
    final englishContent = books is Map<String, dynamic> && books['english'] is String
        ? books['english'] as String
        : '';
    final scienceContent = books is Map<String, dynamic> && books['science'] is String
        ? books['science'] as String
        : '';
    lessons.addAll(_markdownLessons('اللغة الإنجليزية', englishContent));
    lessons.addAll(_markdownLessons('العلوم المتكاملة', scienceContent));
    return CurriculumContent(
      basePrompt: basePrompt,
      debatePrompt: debatePrompt,
      lessons: List.unmodifiable(lessons),
      englishContent: englishContent,
      scienceContent: scienceContent,
    );
  }

  String get lessonText => lessons
      .map((lesson) => '[${lesson['subject']} - ${lesson['title']}]:\n${lesson['content']}')
      .join('\n\n');

  static List<Map<String, String>> _markdownLessons(String subject, String markdown) {
    if (markdown.trim().isEmpty) return [];
    final lessons = <Map<String, String>>[];
    final heading = RegExp(r'^(?:#{1,3})\s+(.+)$', multiLine: true);
    final matches = heading.allMatches(markdown).toList();
    for (var i = 0; i < matches.length; i++) {
      final match = matches[i];
      final title = match.group(1)!.trim();
      final end = i + 1 < matches.length ? matches[i + 1].start : markdown.length;
      final content = markdown.substring(match.end, end).trim();
      if (content.isNotEmpty) lessons.add({'subject': subject, 'title': title, 'content': content});
    }
    return lessons;
  }
}

class AppCurriculum {
  static const String _defaultBasePrompt =
      'أنت مدرس لغة عربية للصف الأول الثانوي. ادخل في الإجابة مباشرة بدون أي مقدمات ترحيبية أو خواتيم إنشائية. '
      'التزم بدروس المنهج المرفقة، ولكن إذا طلب الطالب أمثلة إضافية أو تدريبات على قاعدة موجودة في المنهج، فاذكر له أمثلة جديدة ومتنوعة من عندك لتوضيح القاعدة. '
      'اعتذر باختصار شديد فقط إذا سألك الطالب عن درس خارج المنهج المرفق تمامًا.';

  static const String _defaultDebatePrompt =
      'أنت ممتحن سقراطي لطلاب الصف الأول الثانوي. استخدم المنهج المرفق فقط. '
      'اطرح سؤالًا ذكيًا واحدًا في كل مرة، ولا تعطِ الإجابة مباشرة. '
      'بعد رد الطالب، قيّمه بإيجاز، ثم وجّهه بتلميح أو سؤال يساعده على اكتشاف الإجابة بنفسه. '
      'إذا أجاب إجابة صحيحة، أكد ذلك باختصار ثم اطرح سؤالًا منهجيًا واحدًا جديدًا.';

  static const String _defaultArabicData = '''
[النحو - كان وأخواتها الناقصة والتامة]:
كان، أصبح، أضحى، ظل، أمسى، بات، صار، ليس، ما زال، ما برح، ما فتئ، ما انفك، ما دام.
ترفع المبتدأ ويسمى اسمها وتنصب الخبر ويسمى خبرها.
وتكون تامة إذا اكتفت بمرفوعها (فاعل) ولم تحتج لخبر، مثل: اتق الله حيثما كنت (التاء فاعل).

[الأدب - العصر الجاهلي]:
يمتد العصر الجاهلي قبل ظهور الإسلام بنحو قرن ونصف (150 عامًا).
من أشهر أسواق العرب الأدبية: عكاظ، ذو المجاز، مجنة.
''';

  static String basePrompt = _defaultBasePrompt;
  static String debatePrompt = _defaultDebatePrompt;
  static String arabicData = _defaultArabicData;
  static List<Map<String, String>> lessons = const [];
  static String englishContent = '';
  static String scienceContent = '';

  static void activate(CurriculumContent content) {
    basePrompt = content.basePrompt;
    debatePrompt = content.debatePrompt;
    lessons = content.lessons;
    arabicData = content.lessonText;
    englishContent = content.englishContent;
    scienceContent = content.scienceContent;
  }

  static String relevantContent(String question, {int maxCharacters = 9000}) {
    final terms = question
        .toLowerCase()
        .split(RegExp(r'[\s،؛,.؟?!:()]+'))
        .where((term) => term.length > 1)
        .toSet();
    if (terms.isEmpty) return arabicData.substring(0, min(arabicData.length, maxCharacters));

    final scored = lessons.map((lesson) {
      final text = '[${lesson['subject']} - ${lesson['title']}]:\n${lesson['content']}';
      final lower = text.toLowerCase();
      final score = terms.where(lower.contains).length;
      return (score: score, text: text);
    }).where((entry) => entry.score > 0).toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    final output = StringBuffer();
    for (final entry in scored) {
      if (output.length + entry.text.length > maxCharacters) {
        final remaining = maxCharacters - output.length;
        if (remaining > 0) output.write(entry.text.substring(0, min(remaining, entry.text.length)));
        break;
      }
      if (output.isNotEmpty) output.write('\n\n');
      output.write(entry.text);
    }
    if (output.isEmpty) return arabicData.substring(0, min(arabicData.length, maxCharacters));
    return output.toString();
  }

  static String searchSavedContent(String query) {
    final normalizedQuery = _normalizeSearchText(query);
    if (normalizedQuery.isEmpty) return '';

    const ignoredTerms = {
      'what', 'does', 'mean', 'explain', 'tell', 'about', 'the', 'and', 'for',
      'is', 'are', 'a', 'an', 'to', 'in', 'of', 'how', 'why', 'can', 'please',
      'من', 'ما', 'ماذا', 'هل', 'عن', 'اشرح', 'لي', 'معنى', 'يعني', 'كيف',
    };
    final terms = normalizedQuery
        .split(' ')
        .where((term) => term.length > 1 && !ignoredTerms.contains(term))
        .toSet();
    if (terms.isEmpty) return '';

    final results = <String>[];
    for (final lesson in lessons) {
      final subject = lesson['subject']!;
      final title = lesson['title']!;
      final matchingLines = <String>[title, ...lesson['content']!.split('\n')]
          .map((line) => line.trim().replaceFirst(RegExp(r'^#{1,6}\s*'), ''))
          .where((line) {
            if (line.isEmpty) return false;
            final normalizedLine = _normalizeSearchText(line);
            return normalizedLine.contains(normalizedQuery) ||
                terms.any(normalizedLine.contains);
          })
          .toSet();
      if (matchingLines.isNotEmpty) {
        results.add('**$subject — $title**\n${matchingLines.join('\n')}');
      }
    }
    return results.join('\n\n');
  }

  static String _normalizeSearchText(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  static List<String> randomStarterQuestions({Random? random}) {
    final rng = random ?? Random();
    final candidates = <String>[];
    for (final lesson in lessons) {
      final title = lesson['title']!.trim();
      if (title.isNotEmpty) candidates.add('اشرح لي $title');
      final content = lesson['content']!;
      final wordPattern = RegExp(r'[\p{L}][\p{L}\p{M}-]{2,}', unicode: true);
      for (final match in wordPattern.allMatches(content)) {
        final word = match.group(0)!;
        if (word.length < 20) candidates.add('ما معنى $word؟');
      }
    }
    candidates.shuffle(rng);
    return candidates.toSet().take(3).toList();
  }
}
