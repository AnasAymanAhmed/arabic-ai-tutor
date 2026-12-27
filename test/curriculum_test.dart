import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/models/curriculum.dart';

void main() {
  test('loads structured lesson content and system instructions', () {
    final content = CurriculumContent.fromJson(
      jsonEncode({
        'schema_version': 1,
        'grade': 'الصف الأول الثانوي',
        'system_instructions': {'tutor': 'تعليمات المدرس', 'debate': 'تعليمات الحوار'},
        'lessons': [
          {'subject': 'النحو', 'title': 'المبتدأ والخبر', 'content': 'الجملة الاسمية.'},
        ],
      }),
    );

    AppCurriculum.activate(content);

    expect(AppCurriculum.basePrompt, 'تعليمات المدرس');
    expect(AppCurriculum.debatePrompt, 'تعليمات الحوار');
    expect(AppCurriculum.arabicData, '[النحو - المبتدأ والخبر]:\nالجملة الاسمية.');
  });

  test('rejects an unsupported curriculum schema', () {
    expect(
      () => CurriculumContent.fromJson(
        jsonEncode({
          'schema_version': 2,
          'grade': 'الصف الأول الثانوي',
          'system_instructions': {'tutor': 'تعليمات', 'debate': 'تعليمات'},
          'lessons': [
            {'subject': 'النحو', 'title': 'درس', 'content': 'محتوى'},
          ],
        }),
      ),
      throwsFormatException,
    );
  });

  test('ingests English and science book Markdown as curriculum lessons', () {
    final content = CurriculumContent.fromJson(
      jsonEncode({
        'schema_version': 1,
        'grade': 'الصف الأول الثانوي',
        'system_instructions': {'tutor': 'تعليمات المدرس', 'debate': 'تعليمات الحوار'},
        'lessons': [
          {'subject': 'النحو', 'title': 'الدرس العربي', 'content': 'محتوى عربي.'},
        ],
        'books': {
          'english': '# Unit 1\n## Vocabulary\nheritage means تراث',
          'science': '# Unit 1\n## Water\nWater is a universal solvent.',
        },
      }),
    );

    final englishLesson = content.lessons.firstWhere((lesson) => lesson['subject'] == 'اللغة الإنجليزية');
    final scienceLesson = content.lessons.firstWhere((lesson) => lesson['subject'] == 'العلوم المتكاملة');
    expect(englishLesson['title'], 'Unit 1');
    expect(englishLesson['content'], '## Vocabulary\nheritage means تراث');
    expect(scienceLesson['title'], 'Unit 1');
    expect(scienceLesson['content'], '## Water\nWater is a universal solvent.');
    expect(content.englishContent, contains('heritage means تراث'));
    expect(content.scienceContent, contains('universal solvent'));
  });

  test('searches cached curriculum in both English and Arabic', () {
    final content = CurriculumContent.fromJson(
      jsonEncode({
        'schema_version': 1,
        'grade': 'الصف الأول الثانوي',
        'system_instructions': {'tutor': 'تعليمات المدرس', 'debate': 'تعليمات الحوار'},
        'lessons': [
          {'subject': 'اللغة العربية', 'title': 'الأفعال', 'content': 'يحقق الطالب هدفه.'},
        ],
        'books': {
          'english': '# Vocabulary\nachieve means يحقق or ينجز',
          'science': '# Matter\nMatter is a universal solvent.',
        },
      }),
    );
    AppCurriculum.activate(content);

    expect(AppCurriculum.searchSavedContent('ACHIEVE'), contains('achieve means يحقق'));
    expect(AppCurriculum.searchSavedContent('يحقق'), contains('achieve means يحقق'));
    expect(AppCurriculum.searchSavedContent('يحقق'), contains('يحقق الطالب هدفه'));
    expect(AppCurriculum.searchSavedContent('SOLVENT'), contains('Matter is a universal solvent.'));
    expect(AppCurriculum.searchSavedContent('not-in-the-curriculum'), isEmpty);
  });

  test('normalizes Arabic lesson searches and ignores stopwords', () {
    final content = CurriculumContent.fromJson(
      jsonEncode({
        'schema_version': 1,
        'grade': 'الصف الأول الثانوي',
        'system_instructions': {'tutor': 'تعليمات المدرس', 'debate': 'تعليمات الحوار'},
        'lessons': [
          {
            'subject': 'اللغة العربية',
            'title': 'الطالبة',
            'content': 'إِنَّ الطَّالِبَةَ تَسْعَى إلى الهُدَى.',
          },
        ],
      }),
    );
    AppCurriculum.activate(content);

    expect(AppCurriculum.searchSavedContent('الطالبه تسعى الهدى'), contains('إِنَّ الطَّالِبَةَ'));
    expect(AppCurriculum.searchSavedContent('the من هل'), isEmpty);
    expect(AppCurriculum.relevantContent(''), isEmpty);
    expect(AppCurriculum.relevantContent('unrelated query'), isEmpty);
    expect(AppCurriculum.contentForSubject('arabic', ''), isEmpty);
    expect(
      AppCurriculum.contentForSubject('arabic', 'الطالبه'),
      contains('إِنَّ الطَّالِبَةَ'),
    );
  });

  test('indexes dynamically named Markdown and JSON books', () {
    final content = CurriculumContent.fromJson(
      jsonEncode({
        'schema_version': 1,
        'grade': 'الصف الأول الثانوي',
        'system_instructions': {'tutor': 'تعليمات المدرس', 'debate': 'تعليمات الحوار'},
        'lessons': [
          {'subject': 'اللغة العربية', 'title': 'درس', 'content': 'محتوى عربي.'},
        ],
        'books': {
          'biology/new-topics.md': '# Cell Biology\nCells contain genetic material.',
          'vocabulary.json': jsonEncode([
            {
              'word': 'adaptation',
              'translation': 'تكيف',
              'synonyms': ['adjustment'],
              'antonyms': ['rigidity'],
            },
          ]),
        },
      }),
    );
    AppCurriculum.activate(content);

    expect(AppCurriculum.searchSavedContent('genetic material'), contains('Cells contain genetic material.'));
    expect(AppCurriculum.dictionaryLookup('adjustment'), contains('**الكلمة / Word:** **adaptation**'));
    expect(AppCurriculum.dictionaryLookup('adaptation'), contains('rigidity'));
    expect(AppCurriculum.bookNames, ['biology/new-topics.md', 'vocabulary.json']);
  });

  test('normalizes bilingual dictionary terms and corrects close spelling', () {
    final content = CurriculumContent.fromJson(
      jsonEncode({
        'schema_version': 1,
        'grade': 'الصف الأول الثانوي',
        'system_instructions': {'tutor': 'تعليمات المدرس', 'debate': 'تعليمات الحوار'},
        'lessons': [
          {'subject': 'اللغة العربية', 'title': 'كلمات', 'content': 'محتوى.'},
        ],
        'books': {
          'english': '''
# Vocabulary
| English | Arabic |
| --- | --- |
| motivate (v) | مُحَفِّز |
## Derivatives
| motivated | motivate (v) | مُحَفِّز |
| | motivation (n) | دافع |
| | motivational (adj) | تحفيزي |
| | motivated (adj) | مُحَفِّز |
## Synonyms
| Word | Synonym |
| motivate | inspire |
## Antonyms
| Word | Antonym |
| motivate | discourage |
''',
          'science': '',
        },
      }),
    );
    AppCurriculum.activate(content);

    expect(AppCurriculum.dictionaryLookup('MOTIVATE!'), contains('**الكلمة / Word:** **motivate**'));
    expect(AppCurriculum.dictionaryLookup('المحفذ'), contains('**الكلمة / Word:** **مُحَفِّز**'));
    expect(AppCurriculum.dictionaryLookup('motivat'), contains('اقتراح للكلمة: motivate'));
    expect(AppCurriculum.dictionaryLookup('motivate'), contains('motivation'));
    expect(AppCurriculum.dictionaryLookup('motivate'), contains('inspire'));
    expect(AppCurriculum.dictionaryLookup('motivate'), contains('discourage'));
    expect(AppCurriculum.dictionaryLookup('motivated'), contains('motivation'));
    expect(AppCurriculum.dictionarySuggestions('mo'), contains('motivate'));
    expect(AppCurriculum.dictionarySuggestions('مح'), contains('مُحَفِّز'));
    expect(AppCurriculum.dictionarySuggestions('محفذ'), contains('مُحَفِّز'));
  });

  test('restores a previously persisted offline dictionary index', () {
    final content = CurriculumContent.fromJson(
      jsonEncode({
        'schema_version': 1,
        'grade': 'الصف الأول الثانوي',
        'system_instructions': {'tutor': 'تعليمات المدرس', 'debate': 'تعليمات الحوار'},
        'lessons': [
          {'subject': 'اللغة العربية', 'title': 'درس', 'content': 'محتوى.'},
        ],
        'books': {
          'vocabulary.json': jsonEncode([
            {'word': 'heritage', 'translation': 'تراث', 'synonyms': ['legacy']},
          ]),
        },
      }),
    );

    AppCurriculum.activate(content);
    final persistedIndex = AppCurriculum.exportDictionaryIndex();
    AppCurriculum.activate(content, dictionaryIndex: persistedIndex);

    expect(AppCurriculum.dictionaryLookup('legacy'), contains('تراث'));
    expect(AppCurriculum.dictionarySuggestions('he'), contains('heritage'));
  });

  test('collects matching English words, synonyms, and antonyms on Arabic reverse lookup', () {
    final content = CurriculumContent.fromJson(
      jsonEncode({
        'schema_version': 1,
        'grade': 'الصف الأول الثانوي',
        'system_instructions': {'tutor': 'تعليمات المدرس', 'debate': 'تعليمات الحوار'},
        'lessons': [
          {'subject': 'اللغة العربية', 'title': 'درس', 'content': 'محتوى.'},
        ],
        'books': {
          'english': '''
# Vocabulary
| English | Arabic |
| --- | --- |
| stay with ... forever | يبقى مع ... إلى الأبد |
| eternal (adj) | أبدي - إلى الأبد |
| heritage (n) | تُراث |
| legacy (n) | إرث - تراث |
## Synonyms
| Word | Synonym |
| eternal | lasting |
## Antonyms
| Word | Antonym |
| eternal | temporary |
''',
        },
      }),
    );

    AppCurriculum.activate(content);

    final foreverResult = AppCurriculum.dictionaryLookup('الأبد')!;
    expect(foreverResult, contains('stay with ... forever'));
    expect(foreverResult, contains('eternal'));
    expect(foreverResult, contains('lasting'));
    expect(foreverResult, contains('temporary'));
    expect(foreverResult, contains('**المرادف (Synonyms):**'));
    expect(foreverResult, contains('**المضاد (Antonyms):**'));
    expect(foreverResult, isNot(contains('—')));

    final heritageResult = AppCurriculum.dictionaryLookup('تراث')!;
    expect(heritageResult, contains('heritage'));
    expect(heritageResult, contains('legacy'));
    expect(heritageResult, contains('**المرادف (Synonyms):**'));
  });

  test('formats Latin words in Arabic starter questions with BiDi isolation and RTL question mark', () {
    final content = CurriculumContent.fromJson(
      jsonEncode({
        'schema_version': 1,
        'grade': 'الصف الأول الثانوي',
        'system_instructions': {'tutor': 'تعليمات المدرس', 'debate': 'تعليمات الحوار'},
        'lessons': [
          {'subject': 'اللغة الإنجليزية', 'title': 'Unit 1', 'content': 'higher'},
        ],
      }),
    );

    AppCurriculum.activate(content);
    final questions = AppCurriculum.randomStarterQuestions();

    expect(questions, contains('اشرح لي \u2066Unit 1\u2069'));
    expect(questions, contains('ما معنى كلمة \u2066higher\u2069\u200F؟'));
  });
}
