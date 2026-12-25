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
}
