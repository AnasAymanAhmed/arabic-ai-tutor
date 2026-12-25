import 'dart:convert';

class CurriculumContent {
  final String basePrompt;
  final String debatePrompt;
  final List<Map<String, String>> lessons;

  const CurriculumContent({
    required this.basePrompt,
    required this.debatePrompt,
    required this.lessons,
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
    return CurriculumContent(
      basePrompt: basePrompt,
      debatePrompt: debatePrompt,
      lessons: List.unmodifiable(lessons),
    );
  }

  String get lessonText => lessons
      .map((lesson) => '[${lesson['subject']} - ${lesson['title']}]:\n${lesson['content']}')
      .join('\n\n');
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

  static void activate(CurriculumContent content) {
    basePrompt = content.basePrompt;
    debatePrompt = content.debatePrompt;
    lessons = content.lessons;
    arabicData = content.lessonText;
  }
}
