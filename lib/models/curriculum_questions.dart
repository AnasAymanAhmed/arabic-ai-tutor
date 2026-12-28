class CurriculumQuestions {
  static List<String> fromContent(String content) {
    if (content.trim().isEmpty) return const [];
    final questions = <String>[];
    final seen = <String>{};

    void addQuestion(String raw) {
      final question = raw
          .replaceAll(RegExp(r'[*_`]'), '')
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .replaceAll(RegExp(r'^\s*[-*>]+\s*'), '')
          .trim();
      final key = question.toLowerCase();
      if (question.length < 12 || question.length > 180 || !seen.add(key)) {
        return;
      }
      questions.add(question);
    }

    final lines = content.split('\n');
    for (final line in lines) {
      final trimmed = line.trim();
      final candidates = trimmed.startsWith('|')
          ? trimmed
                .split('|')
                .map((cell) => cell.trim())
                .where((cell) => cell.isNotEmpty)
          : [trimmed];
      for (final candidate in candidates) {
        if (RegExp(r'[?؟]\s*$').hasMatch(candidate)) {
          addQuestion(candidate);
        }
      }
    }
    if (questions.length >= 4) return questions.take(4).toList();

    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.startsWith('|')) {
        final cells = trimmed
            .split('|')
            .map((cell) => cell.trim())
            .where((cell) => cell.isNotEmpty)
            .toList();
        if (cells.length < 2 ||
            cells.every((cell) => RegExp(r'^:?-{2,}:?$').hasMatch(cell)) ||
            _isLabel(cells.first)) {
          continue;
        }
        final term = cells.first.replaceFirst(
          RegExp(r'\s+\((?:n|v|adj|adv|n-v|v-n)\)$'),
          '',
        );
        final meaning = cells[1];
        if (_isArabic(meaning)) {
          addQuestion('What does "$term" mean in Arabic?');
        } else if (RegExp(r'\d').hasMatch(meaning)) {
          addQuestion('What value does the lesson give for "$term"?');
        }
      }

      final definition = RegExp(
        r'^\s*>?\s*(?:[-*]\s*)?\*\*([^*]{2,80})\*\*\s*[:：]\s*(.+)$',
      ).firstMatch(trimmed);
      if (definition != null) {
        final term = definition.group(1)!.trim();
        if (!_isLabel(term)) {
          addQuestion(
            _isArabic(term)
                ? 'ما المقصود بـ «$term» في الدرس؟'
                : 'What is "$term" in this lesson?',
          );
        }
      }
      if (questions.length >= 4) return questions.take(4).toList();
    }

    String? firstTitle;
    for (final line in lines) {
      final trimmed = line.trim();
      final markdownHeading = RegExp(r'^#{1,6}\s+(.+)$').firstMatch(trimmed);
      final isPlainTitle =
          !RegExp(r'^[|#>*-]').hasMatch(trimmed) &&
          trimmed.length <= 90 &&
          !RegExp(r'[.!?؟]$').hasMatch(trimmed) &&
          (_isArabic(trimmed) || trimmed.contains(':'));
      final rawTitle =
          markdownHeading?.group(1) ?? (isPlainTitle ? trimmed : null);
      if (rawTitle == null) continue;
      final title = rawTitle
          .replaceFirst(
            RegExp(
              r'^(?:unit\s+[\w-]+:?\s*|lesson\s+\d+:?\s*)',
              caseSensitive: false,
            ),
            '',
          )
          .trim();
      if (title.isEmpty || _isLabel(title)) continue;
      firstTitle ??= title;
      addQuestion(_questionForTitle(title));
      if (questions.length == 4) return questions;
    }

    for (final line in lines) {
      for (final match in RegExp(
        r'\*\*([^*]{2,80})\*\*',
      ).allMatches(line.trim())) {
        final term = match.group(1)!.trim();
        if (_isLabel(term)) continue;
        firstTitle ??= term;
        addQuestion(
          _isArabic(term)
              ? 'ما المقصود بـ «$term» كما ورد في الدرس؟'
              : 'What does "$term" mean in this lesson?',
        );
        if (questions.length == 4) return questions;
      }
    }

    if (questions.isEmpty) return const [];
    final topic = firstTitle;
    if (topic != null) {
      final followUps = _isArabic(topic)
          ? [
              'ما المثال الذي يورده الدرس عن «$topic»؟',
              'كيف يشرح الدرس «$topic»؟',
              'ما أهمية «$topic» في هذا الدرس؟',
            ]
          : [
              'What example does the lesson give for "$topic"?',
              'How does the lesson explain "$topic"?',
              'Why is "$topic" important in this lesson?',
            ];
      for (final question in followUps) {
        addQuestion(question);
        if (questions.length == 4) break;
      }
    }
    return questions.take(4).toList(growable: false);
  }

  static bool _isArabic(String text) =>
      RegExp(r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]').hasMatch(text);

  static bool _isLabel(String text) => RegExp(
    r'^(?:english|arabic|term|definition|unit|lesson|vocabulary|accumulative vocabulary|key vocabulary|introduction|type of water|---)$',
    caseSensitive: false,
  ).hasMatch(text.trim());

  static String _questionForTitle(String title) {
    final normalized = title.toLowerCase();
    if (_isArabic(title)) {
      if (title.contains('كان وأخواتها')) {
        return 'ما عمل كان وأخواتها الناقصة في الجملة الاسمية؟';
      }
      if (title.contains('إن وأخواتها')) {
        return 'ما أثر إن وأخواتها في إعراب المبتدأ والخبر؟';
      }
      if (title.contains('الشعر الجاهلي')) {
        return 'ما أبرز خصائص الشعر الجاهلي كما يوضح الدرس؟';
      }
      if (title.contains('الأدب في العصر الجاهلي')) {
        return 'ما مظاهر ازدهار الأدب في العصر الجاهلي؟';
      }
      return 'ما الفكرة الرئيسة في درس «$title»؟';
    }
    if (normalized.contains('hydrosphere')) {
      return 'What does the hydrosphere refer to?';
    }
    if (normalized.contains('water cycle')) {
      return 'How does the water cycle move water around Earth?';
    }
    return 'What is the main idea of "$title" in this lesson?';
  }
}
