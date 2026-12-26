class CurriculumSubject {
  final String id;
  final String emoji;
  final String label;
  final String arabicName;
  final List<String> _matchKeywords;

  const CurriculumSubject({
    required this.id,
    required this.emoji,
    required this.label,
    required this.arabicName,
    required List<String> matchKeywords,
  }) : _matchKeywords = matchKeywords;

  String get displayName => '$emoji $label';

  String get pillTitle => '$emoji المنهج: $label';

  bool matchesPath(String path) {
    final normalized = path.toLowerCase();
    final filename = normalized.split('/').last;
    final stem = filename.contains('.')
        ? filename.substring(0, filename.lastIndexOf('.'))
        : filename;
    return _matchKeywords.any(
      (keyword) =>
          stem == keyword ||
          stem.startsWith('${keyword}_') ||
          stem.startsWith('$keyword-') ||
          normalized.contains('/$keyword/'),
    );
  }

  bool matchesLessonSubject(String subject) {
    final normalized = subject.toLowerCase().trim();
    return _matchKeywords.any(
      (keyword) => normalized == keyword || normalized.contains(keyword),
    );
  }

  static const CurriculumSubject arabic = CurriculumSubject(
    id: 'arabic',
    emoji: '📖',
    label: 'عربي',
    arabicName: 'اللغة العربية',
    matchKeywords: [
      'arabic',
      'عربي',
      'العربية',
      'اللغة العربية',
      'النحو',
      'الأدب',
      'البلاغة',
      'النصوص',
      'القراءة',
    ],
  );

  static const CurriculumSubject english = CurriculumSubject(
    id: 'english',
    emoji: '🇬🇧',
    label: 'English',
    arabicName: 'اللغة الإنجليزية',
    matchKeywords: [
      'english',
      'اللغة الإنجليزية',
      'انجليزي',
      'إنجليزي',
    ],
  );

  static const CurriculumSubject math = CurriculumSubject(
    id: 'math',
    emoji: '📐',
    label: 'Math',
    arabicName: 'الرياضيات',
    matchKeywords: [
      'math',
      'mathematics',
      'رياضيات',
      'الرياضيات',
      'جبر',
      'هندسة',
      'مثلثات',
    ],
  );

  static const CurriculumSubject science = CurriculumSubject(
    id: 'science',
    emoji: '🔬',
    label: 'Science',
    arabicName: 'العلوم المتكاملة',
    matchKeywords: [
      'science',
      'integrated science',
      'علوم',
      'العلوم',
      'العلوم المتكاملة',
      'فيزياء',
      'كيمياء',
      'أحياء',
    ],
  );

  static const CurriculumSubject history = CurriculumSubject(
    id: 'history',
    emoji: '🏛️',
    label: 'تاريخ',
    arabicName: 'التاريخ',
    matchKeywords: [
      'history',
      'تاريخ',
      'التاريخ',
    ],
  );

  static const CurriculumSubject philosophy = CurriculumSubject(
    id: 'philosophy',
    emoji: '🧠',
    label: 'فلسفة',
    arabicName: 'الفلسفة والمنطق',
    matchKeywords: [
      'philosophy',
      'فلسفة',
      'الفلسفة',
      'منطق',
      'المنطق',
    ],
  );

  static const CurriculumSubject computer = CurriculumSubject(
    id: 'computer',
    emoji: '💻',
    label: 'Computer',
    arabicName: 'الكمبيوتر وتكنولوجيا المعلومات',
    matchKeywords: [
      'computer',
      'ict',
      'programming',
      'حاسب',
      'كمبيوتر',
      'برمجة',
      'تكنولوجيا',
    ],
  );

  static const List<CurriculumSubject> all = [
    arabic,
    english,
    math,
    science,
    history,
    philosophy,
    computer,
  ];

  static CurriculumSubject byId(String? id) {
    if (id == null || id.isEmpty) return arabic;
    return all.firstWhere(
      (subject) => subject.id == id,
      orElse: () => arabic,
    );
  }
}
