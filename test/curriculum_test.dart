import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/curriculum.dart';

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
}
