import 'dart:convert';
import 'dart:math';

import 'curriculum_subject.dart';

class CurriculumContent {
  final String basePrompt;
  final String debatePrompt;
  final List<Map<String, String>> lessons;
  final Map<String, String> books;

  const CurriculumContent({
    required this.basePrompt,
    required this.debatePrompt,
    required this.lessons,
    this.books = const {},
  });

  String get englishContent => _bookContent('english');
  String get scienceContent => _bookContent('science');

  String _bookContent(String name) {
    for (final entry in books.entries) {
      final basename = entry.key.split('/').last.toLowerCase();
      if (basename == name || basename == '$name.md') return entry.value;
    }
    return '';
  }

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
    final rawBooks = decoded['books'];
    final books = <String, String>{};
    if (rawBooks is Map) {
      for (final entry in rawBooks.entries) {
        if (entry.key is String && entry.value is String) {
          books[entry.key as String] = entry.value as String;
        }
      }
    }
    for (final entry in books.entries) {
      final subject = _bookSubject(entry.key);
      if (entry.key.toLowerCase().endsWith('.json')) {
        lessons.addAll(_jsonBookLessons(subject, entry.key, entry.value));
      } else {
        lessons.addAll(_markdownLessons(subject, entry.value, fallbackTitle: _bookTitle(entry.key)));
      }
    }
    return CurriculumContent(
      basePrompt: basePrompt,
      debatePrompt: debatePrompt,
      lessons: List.unmodifiable(lessons),
      books: Map.unmodifiable(books),
    );
  }

  String get lessonText => lessons
      .map((lesson) => '[${lesson['subject']} - ${lesson['title']}]:\n${lesson['content']}')
      .join('\n\n');

  static List<Map<String, String>> _markdownLessons(
    String subject,
    String markdown, {
    required String fallbackTitle,
  }) {
    if (markdown.trim().isEmpty) return [];
    final lessons = <Map<String, String>>[];
    var matches = RegExp(r'^#\s+(.+)$', multiLine: true).allMatches(markdown).toList();
    if (matches.isEmpty) {
      matches = RegExp(
        r'^#{1,3}\s+(.+)$',
        multiLine: true,
      ).allMatches(markdown).toList();
    }
    for (var i = 0; i < matches.length; i++) {
      final match = matches[i];
      final title = match.group(1)!.trim();
      final end = i + 1 < matches.length ? matches[i + 1].start : markdown.length;
      final content = markdown.substring(match.end, end).trim();
      if (content.isNotEmpty) lessons.add({'subject': subject, 'title': title, 'content': content});
    }
    return lessons.isEmpty ? [{'subject': subject, 'title': fallbackTitle, 'content': markdown.trim()}] : lessons;
  }

  static List<Map<String, String>> _jsonBookLessons(String subject, String path, String source) {
    final decoded = jsonDecode(source);
    final title = _bookTitle(path);
    if (decoded is List && decoded.isNotEmpty) {
      final lessons = <Map<String, String>>[];
      for (var index = 0; index < decoded.length; index++) {
        final item = decoded[index];
        if (item is Map) {
          final itemTitle = item['title'] ?? item['name'] ?? item['lesson'];
          final itemContent = item['content'] ?? item['text'] ?? item['body'] ?? item['description'];
          if (itemTitle is String && itemContent is String && itemContent.trim().isNotEmpty) {
            lessons.add({
              'subject': subject,
              'title': itemTitle.trim(),
              'content': itemContent.trim(),
            });
            continue;
          }
        }
        lessons.add({
          'subject': subject,
          'title': '$title ${index + 1}',
          'content': const JsonEncoder.withIndent('  ').convert(item),
        });
      }
      return lessons;
    }
    return [
      {
        'subject': subject,
        'title': title,
        'content': const JsonEncoder.withIndent('  ').convert(decoded),
      },
    ];
  }

  static String _bookSubject(String path) {
    final name = _bookTitle(path).toLowerCase();
    if (name == 'english') return 'اللغة الإنجليزية';
    if (name == 'science') return 'العلوم المتكاملة';
    return _bookTitle(path);
  }

  static String _bookTitle(String path) {
    final filename = path.split('/').last;
    final extension = filename.lastIndexOf('.');
    return extension > 0 ? filename.substring(0, extension) : filename;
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
  static Map<String, String> books = const {};
  static List<String> bookNames = const [];
  static String englishContent = '';
  static String scienceContent = '';
  static Map<String, _DictionaryEntry> _dictionary = {};
  static List<String> _dictionaryKeys = [];

  static void activate(
    CurriculumContent content, {
    List<Map<String, Object?>>? dictionaryIndex,
  }) {
    basePrompt = content.basePrompt;
    debatePrompt = content.debatePrompt;
    lessons = content.lessons;
    arabicData = content.lessonText;
    books = content.books;
    bookNames = List.unmodifiable(content.books.keys.toList()..sort());
    englishContent = content.englishContent;
    scienceContent = content.scienceContent;
    if (dictionaryIndex == null || dictionaryIndex.isEmpty) {
      _buildDictionary();
    } else {
      _restoreDictionary(dictionaryIndex);
    }
  }

  static List<Map<String, Object?>> exportDictionaryIndex() => [
        for (final entry in _dictionary.entries)
          {
            'key': entry.key,
            'payload': jsonEncode({
              'word': entry.value.word,
              'translation': entry.value.translation,
              'aliases': entry.value.aliases.toList(),
              'derivatives': entry.value.derivatives.toList(),
              'synonyms': entry.value.synonyms.toList(),
              'antonyms': entry.value.antonyms.toList(),
            }),
          },
      ];

  static void _restoreDictionary(List<Map<String, Object?>> rows) {
    final dictionary = <String, _DictionaryEntry>{};
    for (final row in rows) {
      final key = row['key'];
      final payload = row['payload'];
      if (key is! String || payload is! String) continue;
      final decoded = jsonDecode(payload);
      if (decoded is! Map<String, dynamic> ||
          decoded['word'] is! String ||
          decoded['translation'] is! String) {
        continue;
      }
      final entry = _DictionaryEntry(
        word: decoded['word'] as String,
        translation: decoded['translation'] as String,
      );
      void addValues(String field, Set<String> target) {
        final values = decoded[field];
        if (values is List) {
          target.addAll(values.whereType<String>());
        }
      }

      addValues('aliases', entry.aliases);
      addValues('derivatives', entry.derivatives);
      addValues('synonyms', entry.synonyms);
      addValues('antonyms', entry.antonyms);
      if (entry.aliases.isNotEmpty) dictionary[key] = entry;
    }
    _dictionary = dictionary;
    _dictionaryKeys = dictionary.keys.toList(growable: false);
  }

  static String normalizeEscapedNewlines(String text) {
    if (!text.contains(r'\n')) return text;
    return text.replaceAll(r'\\n', '\n').replaceAll(r'\n', '\n');
  }

  static void _buildDictionary() {
    final entries = <_DictionaryEntry>[];
    final derivativeEntries = <_DictionaryEntry>[];
    var inDerivatives = false;
    var inSynonyms = false;
    var inAntonyms = false;
    final dictionarySources = [
      ...books.entries
          .where((entry) => _isEnglishDictionaryBook(entry.key))
          .map((entry) => normalizeEscapedNewlines(entry.value)),
    ];
    for (final source in dictionarySources) {
      inDerivatives = false;
      inSynonyms = false;
      inAntonyms = false;
      for (final line in source.split('\n')) {
        final heading = RegExp(r'^#{1,6}\s+(.+)$').firstMatch(line.trim());
        if (heading != null) {
          final title = heading.group(1)!.toLowerCase();
          inDerivatives = title.contains('derivative');
          inSynonyms = title.contains('synonym') || title.contains('مرادف');
          inAntonyms = title.contains('antonym') || title.contains('مضاد');
          continue;
        }
        if (!line.trimLeft().startsWith('|')) continue;
        final cells = line.split('|').map((cell) => cell.trim()).where((cell) => cell.isNotEmpty).toList();
        if (cells.length < 2 || cells.every((cell) => RegExp(r'^[-:\s]+$').hasMatch(cell))) continue;
        if (inSynonyms || inAntonyms) {
          final headword = cells.first.replaceAll(RegExp(r'\s*\([^)]*\)'), '').trim();
          if (RegExp(r'^(english|word|term)$', caseSensitive: false).hasMatch(headword)) continue;
          final relation = _DictionaryEntry(word: headword, translation: '');
          relation.addAlias(headword);
          if (inSynonyms) relation.synonyms.addAll(cells.skip(1));
          if (inAntonyms) relation.antonyms.addAll(cells.skip(1));
          entries.add(relation);
          continue;
        }
        final arabicCells = cells.where((cell) => RegExp(r'[\u0600-\u06FF]').hasMatch(cell)).toList();
        final englishCells = cells.where((cell) => !RegExp(r'[\u0600-\u06FF]').hasMatch(cell)).toList();
        if (arabicCells.isEmpty || englishCells.isEmpty) continue;
        final english = _cleanDictionaryTerm(englishCells.last);
        final translation = arabicCells.join(' — ');
        if (RegExp(r'^(english|word|term)$', caseSensitive: false).hasMatch(english) ||
            RegExp(r'^(arabic|translation)$', caseSensitive: false).hasMatch(translation)) {
          continue;
        }
        final entry = _DictionaryEntry(word: english, translation: translation);
        for (final englishCell in englishCells) {
          final termText = _cleanDictionaryTerm(englishCell);
          entry.addAlias(termText);
          for (final term in termText.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))) {
            if (term.length >= 3) entry.addAlias(term);
          }
        }
        for (final arabic in arabicCells) {
          for (final alias in arabic.split(RegExp(r'\s*[-/]\s*'))) {
            entry.addAlias(alias);
            for (final term in alias.split(RegExp(r'\s+'))) {
              if (term.length >= 3) entry.addAlias(term);
            }
          }
        }
        entries.add(entry);
        if (inDerivatives) derivativeEntries.add(entry);
      }
    }
    for (final book in books.entries.where((entry) => entry.key.toLowerCase().endsWith('.json'))) {
      _collectJsonDictionaryEntries(jsonDecode(book.value), entries);
    }

    final derivativeGroups = <String, List<_DictionaryEntry>>{};
    for (final entry in derivativeEntries) {
      final stem = _englishStem(entry.word);
      if (stem.length >= 4) derivativeGroups.putIfAbsent(stem, () => []).add(entry);
    }
    for (final group in derivativeGroups.values) {
      if (group.length < 2) continue;
      for (final entry in group) {
        entry.derivatives.addAll(group.where((other) => !identical(entry, other)).map((other) => other.word));
      }
    }

    final dictionary = <String, _DictionaryEntry>{};
    final entriesByKey = <String, List<_DictionaryEntry>>{};
    for (final entry in entries) {
      for (final alias in entry.aliases) {
        final key = normalizeDictionaryText(alias);
        if (key.isEmpty) continue;
        dictionary.putIfAbsent(key, () => entry);
        entriesByKey.putIfAbsent(key, () => []).add(entry);
      }
    }
    for (final entry in entries) {
      for (final alias in entry.aliases) {
        final primary = dictionary[normalizeDictionaryText(alias)];
        if (primary == null || identical(primary, entry)) continue;
        primary.derivatives.addAll(entry.derivatives);
        primary.synonyms.addAll(entry.synonyms);
        primary.antonyms.addAll(entry.antonyms);
      }
    }

    // Cross-link English entries that share an exact normalized Arabic sub-meaning
    // (skipping generic stop words and pure relation stubs).
    final entriesByArabicSense = <String, List<_DictionaryEntry>>{};
    for (final entry in entries) {
      if (entry.translation.trim().isEmpty) continue;
      for (final segment in entry.translation.split(RegExp(r'\s*[-/—]\s*'))) {
        final senseKey = normalizeDictionaryText(segment);
        if (senseKey.length < 2 || _arabicStopWords.contains(senseKey)) continue;
        entriesByArabicSense.putIfAbsent(senseKey, () => []).add(entry);
      }
    }
    for (final group in entriesByArabicSense.values) {
      if (group.length < 2) continue;
      final englishTerms = <String>{
        for (final item in group)
          if (item.word.trim().isNotEmpty && RegExp(r'[A-Za-z]').hasMatch(item.word))
            item.word.trim(),
      };
      if (englishTerms.length < 2) continue;
      for (final item in group) {
        for (final otherWord in englishTerms) {
          if (normalizeDictionaryText(otherWord) != normalizeDictionaryText(item.word)) {
            item.synonyms.add(otherWord);
          }
        }
        for (final other in group) {
          if (identical(item, other)) continue;
          item.antonyms.addAll(other.antonyms);
        }
      }
    }

    // Also attach related English words from the same normalized key where entries differ.
    for (final pair in entriesByKey.entries) {
      final group = pair.value;
      if (group.length < 2 || !RegExp(r'^[\u0600-\u06FF]').hasMatch(pair.key)) continue;
      final primary = dictionary[pair.key];
      if (primary == null) continue;
      for (final item in group) {
        if (item.word.trim().isEmpty) continue;
        if (normalizeDictionaryText(item.word) != normalizeDictionaryText(primary.word)) {
          primary.synonyms.add(item.word.trim());
        }
        primary.antonyms.addAll(item.antonyms);
        primary.derivatives.addAll(item.derivatives);
      }
    }

    _dictionary = dictionary;
    _dictionaryKeys = dictionary.keys.toList(growable: false);
  }

  static const Set<String> _arabicStopWords = {
    'في', 'من', 'علي', 'على', 'الي', 'إلى', 'عن', 'مع', 'ان', 'أن', 'لا', 'ما', 'هذا',
    'هذه', 'ذلك', 'تلك', 'هو', 'هي', 'هم', 'او', 'أو', 'ثم', 'بين', 'غير', 'قد', 'كل',
    'بعض', 'عند', 'حتي', 'حتى', 'له', 'لها', 'بها', 'به', 'منها', 'منه', 'كان', 'يكون',
  };

  static void _collectJsonDictionaryEntries(dynamic value, List<_DictionaryEntry> entries) {
    if (value is List) {
      for (final item in value) {
        _collectJsonDictionaryEntries(item, entries);
      }
      return;
    }
    if (value is! Map) return;

    dynamic rawField(Iterable<String> names) {
      for (final name in names) {
        dynamic candidate;
        for (final entry in value.entries) {
          if (entry.key is String && (entry.key as String).toLowerCase() == name) {
            candidate = entry.value;
            break;
          }
        }
        if (candidate != null) return candidate;
      }
      return null;
    }

    String? field(Iterable<String> names) {
      final candidate = rawField(names);
      if (candidate is String && candidate.trim().isNotEmpty) {
        return candidate.trim();
      }
      return null;
    }

    List<String> terms(dynamic source) {
      if (source is String) {
        return source
            .split(RegExp(r'[,،;؛|]'))
            .map((item) => item.trim())
            .where((item) => item.isNotEmpty)
            .toList();
      }
      if (source is List) {
        return source.whereType<String>().map((item) => item.trim()).where((item) => item.isNotEmpty).toList();
      }
      return const [];
    }

    final explicitWord = field(['word', 'term', 'headword', 'expression']);
    final english = field(['english', 'en', 'english_word']);
    final arabic = field(['arabic', 'ar', 'arabic_word']);
    final word = explicitWord ?? english ?? arabic;
    final pairedTranslation = english != null && arabic != null
        ? (word == english ? arabic : english)
        : word == arabic
            ? english
            : arabic ?? english;
    final translation = field(['translation', 'meaning', 'definition', 'arabic_translation', 'english_translation']) ??
        pairedTranslation;
    if (word != null && translation != null) {
      final wordIsArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(word);
      final translationIsArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(translation);
      final entryWord = wordIsArabic && !translationIsArabic ? translation : word;
      final entryTranslation = wordIsArabic && !translationIsArabic ? word : translation;
      final entry = _DictionaryEntry(word: entryWord, translation: entryTranslation)..addAlias(word);
      entry.addAlias(entryWord);
      if (english != null) entry.addAlias(english);
      if (arabic != null) entry.addAlias(arabic);
      final synonyms = terms(rawField(['synonyms', 'synonym']));
      entry.synonyms.addAll(synonyms);
      for (final synonym in synonyms) {
        entry.addAlias(synonym);
      }
      entry.antonyms.addAll(terms(rawField(['antonyms', 'antonym'])));
      final derivatives = terms(rawField(['derivatives', 'derivative', 'word_family']));
      entry.derivatives.addAll(derivatives);
      for (final derivative in derivatives) {
        entry.addAlias(derivative);
      }
      entries.add(entry);
    } else if (explicitWord == null) {
      for (final pair in value.entries) {
        if (pair.key is! String || pair.value is! String) continue;
        final key = (pair.key as String).trim();
        final text = (pair.value as String).trim();
        final hasArabicKey = RegExp(r'[\u0600-\u06FF]').hasMatch(key);
        final hasArabicValue = RegExp(r'[\u0600-\u06FF]').hasMatch(text);
        if (key.isEmpty || text.isEmpty || hasArabicKey == hasArabicValue) continue;
        final word = hasArabicKey ? text : key;
        final translation = hasArabicKey ? key : text;
        final entry = _DictionaryEntry(word: word, translation: translation)..addAlias(word);
        entry.addAlias(key);
        entry.addAlias(text);
        entries.add(entry);
      }
    }

    for (final child in value.values) {
      _collectJsonDictionaryEntries(child, entries);
    }
  }

  static String normalizeDictionaryText(String text) {
    var normalized = text.toLowerCase().trim().replaceAll(RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true), '');
    normalized = normalized
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
        .replaceAll(RegExp('[أإآٱ]'), 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
        .trim();
    if (RegExp(r'^[\u0600-\u06FF]').hasMatch(normalized)) {
      normalized = normalized.replaceFirst(RegExp(r'^ال(?=[\u0600-\u06FF])'), '');
    }
    return normalized;
  }

  static String _cleanDictionaryTerm(String term) =>
      term.replaceAll(RegExp(r'\s*\([^)]*\)'), '').replaceAll(RegExp(r'[*_`]'), '').trim();

  static bool _containsNormalizedArabicToken(String text, String tokenKey) {
    if (tokenKey.isEmpty) return false;
    final words = text.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true));
    for (final word in words) {
      if (word.isEmpty) continue;
      if (normalizeDictionaryText(word) == tokenKey) return true;
    }
    return false;
  }

  static String _formatArabicReverseLookup(String query, String key, _DictionaryEntry? seedEntry) {
    final matchedEntries = <_DictionaryEntry>{};
    if (seedEntry != null) matchedEntries.add(seedEntry);

    final uniqueEntries = _dictionary.values.toSet();
    for (final entry in uniqueEntries) {
      final aliasMatches = entry.aliases.any(
        (alias) => normalizeDictionaryText(alias) == key,
      );
      final translationMatches = entry.translation.isNotEmpty &&
          _containsNormalizedArabicToken(entry.translation, key);
      if (aliasMatches || translationMatches) {
        matchedEntries.add(entry);
      }
    }

    if (matchedEntries.isEmpty) return '';

    final displayWord = seedEntry != null
        ? seedEntry.displayForKey(key)
        : query.trim();
    final englishMatches = <String>{};
    final synonyms = <String>{};
    final antonyms = <String>{};
    final derivatives = <String>{};

    for (final entry in matchedEntries) {
      if (entry.word.trim().isNotEmpty && RegExp(r'[A-Za-z]').hasMatch(entry.word)) {
        englishMatches.add(entry.word.trim());
        synonyms.add(entry.word.trim());
      }
      synonyms.addAll(entry.synonyms.where((s) => s.trim().isNotEmpty));
      antonyms.addAll(entry.antonyms.where((a) => a.trim().isNotEmpty));
      derivatives.addAll(entry.derivatives.where((d) => d.trim().isNotEmpty));
    }

    // 1-hop expansion through linked English synonyms/words to pull curriculum relations.
    for (final candidate in {...englishMatches, ...synonyms}) {
      final related = _dictionary[normalizeDictionaryText(candidate)];
      if (related == null) continue;
      synonyms.addAll(related.synonyms.where((s) => s.trim().isNotEmpty));
      antonyms.addAll(related.antonyms.where((a) => a.trim().isNotEmpty));
      derivatives.addAll(related.derivatives.where((d) => d.trim().isNotEmpty));
    }

    // Remove self-reference matching the Arabic query word from synonyms.
    synonyms.removeWhere((s) => normalizeDictionaryText(s) == key);

    final translationList = englishMatches.isNotEmpty
        ? englishMatches.join('، ')
        : (seedEntry?.word ?? '');

    final lines = [
      '**الكلمة / Word:** **$displayWord**',
      '**الترجمة / Translation:** $translationList',
      if (synonyms.isNotEmpty) '**المرادف (Synonyms):** ${synonyms.join('، ')}',
      if (antonyms.isNotEmpty) '**المضاد (Antonyms):** ${antonyms.join('، ')}',
      if (derivatives.isNotEmpty) '**المشتقات (Derivatives):** ${derivatives.join('، ')}',
    ];
    return lines.join('\n\n');
  }

  static bool _isEnglishDictionaryBook(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.json')) return false; // handled separately by _collectJsonDictionaryEntries
    return CurriculumSubject.english.matchesPath(lower) || lower.contains('vocab') || lower.contains('dictionary');
  }

  static String? dictionaryLookup(String query) {
    final key = normalizeDictionaryText(query);
    if (key.isEmpty) return null;
    final isArabicQuery = RegExp(r'[\u0600-\u06FF]').hasMatch(query);
    final entry = _dictionary[key];

    if (isArabicQuery) {
      final reverseResult = _formatArabicReverseLookup(query, key, entry);
      if (reverseResult.isNotEmpty) return normalizeEscapedNewlines(reverseResult);
      final suggestion = _closestDictionaryKey(key);
      if (suggestion == null) return null;
      final suggestedEntry = _dictionary[suggestion]!;
      final suggestedResult = _formatArabicReverseLookup(
        suggestedEntry.displayForKey(suggestion),
        suggestion,
        suggestedEntry,
      );
      return normalizeEscapedNewlines(
        '$suggestedResult\n\n*اقتراح للكلمة: ${suggestedEntry.displayForKey(suggestion)}*',
      );
    }

    if (entry != null) return normalizeEscapedNewlines(entry.toMarkdown(query: query));
    final suggestion = _closestDictionaryKey(key);
    if (suggestion == null) return null;
    return normalizeEscapedNewlines(
      '${_dictionary[suggestion]!.toMarkdown(query: suggestion)}\n\n*اقتراح للكلمة: ${_dictionary[suggestion]!.displayForKey(suggestion)}*',
    );
  }

  static List<String> dictionarySuggestions(String query, {int limit = 8}) {
    final key = normalizeDictionaryText(query);
    if (key.length < 2) return const [];
    final matches = _dictionaryKeys.where((candidate) => candidate.startsWith(key)).toList()
      ..sort((a, b) => a.length.compareTo(b.length));
    if (matches.isEmpty && key.length >= 4) {
      final closest = _closestDictionaryKey(key);
      if (closest != null) return [_dictionary[closest]!.displayForKey(closest)];
    }
    return matches.take(limit).map((match) => _dictionary[match]!.displayForKey(match)).toSet().toList();
  }

  static String? _closestDictionaryKey(String key) {
    String? closest;
    var bestDistance = 3;
    for (final candidate in _dictionaryKeys) {
      if ((candidate.length - key.length).abs() > 2) continue;
      final distance = _levenshteinDistance(key, candidate, bestDistance);
      if (distance < bestDistance) {
        bestDistance = distance;
        closest = candidate;
      }
    }
    return closest;
  }

  static int _levenshteinDistance(String first, String second, int cutoff) {
    if ((first.length - second.length).abs() > cutoff) return cutoff + 1;
    var previous = List<int>.generate(second.length + 1, (index) => index);
    for (var i = 1; i <= first.length; i++) {
      final current = List<int>.filled(second.length + 1, 0)..[0] = i;
      var rowMinimum = current[0];
      for (var j = 1; j <= second.length; j++) {
        current[j] = min(
          min(current[j - 1] + 1, previous[j] + 1),
          previous[j - 1] + (first[i - 1] == second[j - 1] ? 0 : 1),
        );
        rowMinimum = min(rowMinimum, current[j]);
      }
      if (rowMinimum > cutoff) return cutoff + 1;
      previous = current;
    }
    return previous.last;
  }

  static String _englishStem(String word) {
    final normalized = normalizeDictionaryText(word).split(' ').first;
    for (final suffix in ['ational', 'ation', 'ated', 'ment', 'ing', 'ive', 'ity', 'ed', 'er', 'ly', 'al', 'ate', 's']) {
      if (normalized.length > suffix.length + 3 && normalized.endsWith(suffix)) {
        return normalized.substring(0, normalized.length - suffix.length);
      }
    }
    return normalized;
  }

  static String contentForSubject(
    String subjectId,
    String question, {
    String? bookContentOverride,
    int maxCharacters = 9000,
  }) {
    final subject = CurriculumSubject.byId(subjectId);
    final rawBook = (bookContentOverride != null && bookContentOverride.trim().isNotEmpty)
        ? normalizeEscapedNewlines(bookContentOverride)
        : books.entries
            .where((entry) => subject.matchesPath(entry.key))
            .map((entry) => normalizeEscapedNewlines(entry.value))
            .join('\n\n');

    final subjectLessons = lessons
        .where((lesson) => subject.matchesLessonSubject(lesson['subject'] ?? ''))
        .toList();

    final segments = <String>[];
    if (subjectLessons.isNotEmpty) {
      for (final lesson in subjectLessons) {
        segments.add('[${lesson['subject']} - ${lesson['title']}]:\n${lesson['content']}');
      }
    } else if (rawBook.trim().isNotEmpty) {
      segments.addAll(
        rawBook.split(RegExp(r'\n{2,}')).where((part) => part.trim().isNotEmpty),
      );
    }

    if (segments.isEmpty) return '';

    final terms = _searchTerms(question);
    if (terms.isEmpty) return '';
    final scored = segments.map((text) {
      final normalizedText = _normalizeSearchText(text);
      final score = terms.where(normalizedText.contains).length;
      return (score: score, text: text);
    }).where((entry) => entry.score > 0).toList()
      ..sort((a, b) => b.score.compareTo(a.score));

    if (scored.isEmpty) return '';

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
    return output.toString();
  }

  static String relevantContent(String question, {int maxCharacters = 9000}) {
    final terms = _searchTerms(question);
    if (terms.isEmpty) return '';

    final scored = lessons.map((lesson) {
      final text = '[${lesson['subject']} - ${lesson['title']}]:\n${lesson['content']}';
      final normalizedText = _normalizeSearchText(text);
      final score = terms.where(normalizedText.contains).length;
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
    if (output.isEmpty) return '';
    return output.toString();
  }

  static String searchSavedContent(String query) {
    final terms = _searchTerms(query);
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
            return terms.any(normalizedLine.contains);
          })
          .toSet();
      if (matchingLines.isNotEmpty) {
        results.add('**$subject — $title**\n${matchingLines.join('\n')}');
      }
    }

    return results.join('\n\n');
  }

  static const Set<String> _searchStopwords = {
    'what', 'does', 'mean', 'explain', 'tell', 'about', 'the', 'and', 'for',
    'is', 'are', 'a', 'an', 'to', 'in', 'of', 'how', 'why', 'can', 'please',
    'this', 'that', 'with', 'from', 'it', 'as', 'you', 'your', 'was', 'were',
    'be', 'by', 'which', 'who', 'when', 'where',
    'من', 'ما', 'ماذا', 'هل', 'عن', 'اشرح', 'لي', 'معنى', 'يعني', 'كيف',
    'في', 'على', 'الي', 'هذا', 'هذه', 'ذلك', 'تلك', 'هو', 'هي', 'او', 'ثم',
    'قد', 'كل', 'بين', 'بعد', 'قبل', 'عند', 'مع', 'له', 'لها', 'ال',
  };

  static Set<String> searchTerms(String text) => _searchTerms(text);

  static Set<String> _searchTerms(String text) => _normalizeSearchText(text)
      .split(' ')
      .where((term) => term.length > 1 && !_searchStopwords.contains(term))
      .toSet();

  static String normalizeSearchText(String text) => _normalizeSearchText(text);

  static String _normalizeSearchText(String text) {
    final normalized = text
        .toLowerCase()
        .replaceAll(RegExp(r'[\p{M}\u0640]', unicode: true), '')
        .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي')
        .replaceAll('ء', '')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
        .trim();
    if (normalized.isEmpty) return '';

    return normalized.split(' ').map((word) {
      if (word.startsWith('ال') && word.length > 2) return word.substring(2);
      if (word.length > 3 &&
          const ['و', 'ف', 'ب', 'ك'].any(
            (prefix) => word.startsWith('${prefix}ال'),
          )) {
        return word.substring(3);
      }
      if (word.startsWith('لل') && word.length > 3) return word.substring(2);
      return word;
    }).join(' ');
  }

  static const List<String> _techPrompts = [
    'ما هي أحدث تقنيات الذكاء الاصطناعي والحوسبة الكمية حالياً؟',
    'كيف تغيّر الروبوتات الذكية مستقبل الطب والهندسة؟',
    'ما الفرق بين الذكاء الاصطناعي التوليدي وتعلم الآلة التقليدي؟',
    'كيف تعمل تقنية الجيل السادس للاتصالات وما الذي ستضيفه لحياتنا؟',
    'ما أبرز ابتكارات الطاقة المتجددة والبطاريات الحديثة هذا العام؟',
    'كيف تحمي تقنيات التشفير الحديثة بياناتنا على الإنترنت؟',
  ];

  static const List<String> _sciencePrompts = [
    'ما أحدث الاكتشافات العلمية في الفضاء والطب هذا العام؟',
    'كيف ساعدت تلسكوبات الفضاء الحديثة في فهم نشأة الكون؟',
    'ما هي تقنية تعديل الجينات كريسبر وكيف تُستخدم في علاج الأمراض؟',
    'ما أغرب الظواهر الفيزيائية في الثقوب السوداء والزمن؟',
    'كيف يتم اكتشاف الكواكب الصالحة للحياة خارج المجموعة الشمسية؟',
    'ما هي المواد فائقة التوصيل ولماذا تمثل ثورة علمية؟',
  ];

  static const List<String> _naturePrompts = [
    'ما أغرب قدرات الكائنات البحرية والحيوانات المكتشفة حديثاً؟',
    'كيف تتواصل الأشجار والنباتات مع بعضها تحت الأرض؟',
    'ما سر قدرة الطيور المهاجرة على قطع آلاف الكيلومترات دون أن تضل؟',
    'كيف تعيش الكائنات الدقيقة في أعماق المحيطات المظلمة؟',
    'ما هي أغرب التكيّفات الطبيعية للحيوانات في الصحارى والقطبين؟',
    'كيف تنتج بعض الكائنات البحرية ضوءاً طبيعياً في الظلام؟',
  ];

  static String _isolateLatin(String text) {
    if (text.trim().isEmpty) return text;
    return text.replaceAllMapped(
      RegExp(r"[A-Za-z][A-Za-z0-9\-']*(?:\s+[A-Za-z0-9][A-Za-z0-9\-']*)*"),
      (match) => '\u2066${match.group(0)!.trim()}\u2069',
    );
  }

  static String? _firstLatinPhrase(String content) {
    final withoutHeadings = content
        .split('\n')
        .where((line) => !line.trimLeft().startsWith('#'))
        .join(' ');
    final match = RegExp(
      r"[A-Za-z][A-Za-z0-9\-']{2,}",
    ).firstMatch(withoutHeadings);
    return match?.group(0);
  }

  static List<String> randomStarterQuestions({Random? random}) {
    final rng = random ?? Random();
    final candidates = <String>[];
    void add(String question) {
      if (question.trim().isEmpty) return;
      if (candidates.contains(question)) return;
      candidates.add(question);
    }

    for (final lesson in lessons) {
      final title = (lesson['title'] ?? '').trim();
      final content = lesson['content'] ?? '';
      if (title.isNotEmpty) {
        add('اشرح لي ${_isolateLatin(title)}');
      }
      final word = _firstLatinPhrase(content);
      if (word != null) {
        add('ما معنى كلمة ${_isolateLatin(word)}\u200F؟');
      }
      if (candidates.length >= 4) break;
    }

    final questions = <String>[...candidates.take(2)];
    final staticPools = [_techPrompts, _sciencePrompts, _naturePrompts];
    while (questions.length < 3) {
      final pool = staticPools[questions.length % staticPools.length];
      final question = pool[rng.nextInt(pool.length)];
      if (!questions.contains(question)) questions.add(question);
    }
    return questions;
  }
}

class _DictionaryEntry {
  final String word;
  final String translation;
  final Set<String> aliases = {};
  final Set<String> derivatives = {};
  final Set<String> synonyms = {};
  final Set<String> antonyms = {};

  _DictionaryEntry({required this.word, required this.translation});

  void addAlias(String alias) {
    if (AppCurriculum.normalizeDictionaryText(alias).isNotEmpty) aliases.add(alias);
  }

  String displayForKey(String key) {
    return aliases.firstWhere(
      (value) => AppCurriculum.normalizeDictionaryText(value) == key,
      orElse: () => word,
    );
  }

  String toMarkdown({String? query}) {
    final queryKey = query == null ? '' : AppCurriculum.normalizeDictionaryText(query);
    final matchedAlias = aliases.firstWhere(
      (value) => AppCurriculum.normalizeDictionaryText(value) == queryKey,
      orElse: () => '',
    );
    final arabicAlias = RegExp(r'[\u0600-\u06FF]').hasMatch(matchedAlias);
    final displayWord = arabicAlias ? matchedAlias : word;
    final displayTranslation = arabicAlias ? word : translation;
    final lines = [
      '**الكلمة / Word:** **$displayWord**',
      '**الترجمة / Translation:** $displayTranslation',
      if (synonyms.isNotEmpty) '**المرادف (Synonyms):** ${synonyms.join('، ')}',
      if (antonyms.isNotEmpty) '**المضاد (Antonyms):** ${antonyms.join('، ')}',
      if (derivatives.isNotEmpty) '**المشتقات (Derivatives):** ${derivatives.join('، ')}',
    ];
    return lines.join('\n\n');
  }
}
