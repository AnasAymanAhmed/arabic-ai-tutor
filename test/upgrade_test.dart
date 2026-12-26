import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/models/curriculum.dart';
import 'package:arabic_ai_tutor/models/curriculum_subject.dart';
import 'package:arabic_ai_tutor/models/skill.dart';

void main() {
  test('lists all 7 curriculum subjects with proper pill titles', () {
    expect(CurriculumSubject.all.length, 7);
    expect(CurriculumSubject.science.pillTitle, '🔬 المنهج: Science');
    expect(CurriculumSubject.arabic.displayName, '📖 عربي');
    expect(CurriculumSubject.english.displayName, '🇬🇧 English');
    expect(CurriculumSubject.math.displayName, '📐 Math');
    expect(CurriculumSubject.history.displayName, '🏛️ تاريخ');
    expect(CurriculumSubject.philosophy.displayName, '🧠 فلسفة');
    expect(CurriculumSubject.computer.displayName, '💻 Computer');
  });

  test('isolates local curriculum content strictly per subject', () {
    final content = CurriculumContent.fromJson(
      jsonEncode({
        'schema_version': 1,
        'grade': 'الصف الأول الثانوي',
        'system_instructions': {'tutor': 'تعليمات', 'debate': 'حوار'},
        'lessons': [
          {'subject': 'النحو', 'title': 'كان وأخواتها', 'content': 'ترفع المبتدأ.'},
        ],
        'books': {
          'English.md': '# Unit 1\n| English | Arabic |\n| --- | --- |\n| heritage | تراث |',
          'science.md': '# Hydrosphere\n| Term | Definition |\n| --- | --- |\n| acid rain | مطر حمضي |',
        },
      }),
    );
    AppCurriculum.activate(content);

    final arabicOnly = AppCurriculum.contentForSubject('arabic', 'كان');
    expect(arabicOnly, contains('كان وأخواتها'));
    expect(arabicOnly, isNot(contains('Hydrosphere')));
    expect(arabicOnly, isNot(contains('heritage')));

    final scienceOnly = AppCurriculum.contentForSubject('science', 'acid rain');
    expect(scienceOnly, contains('Hydrosphere'));
    expect(scienceOnly, isNot(contains('كان وأخواتها')));
    expect(scienceOnly, isNot(contains('heritage')));

    final missingMath = AppCurriculum.contentForSubject('math', 'sin x');
    expect(missingMath, isEmpty);
  });

  test('excludes Science textbook entries from offline dictionary lookup', () {
    final content = CurriculumContent.fromJson(
      jsonEncode({
        'schema_version': 1,
        'grade': 'الصف الأول الثانوي',
        'system_instructions': {'tutor': 'تعليمات', 'debate': 'حوار'},
        'lessons': [
          {'subject': 'العلوم المتكاملة', 'title': 'Water', 'content': '| Question | Answer |\n| --- | --- |\n| hydration | إماهة |'},
        ],
        'books': {
          'English.md': '# Vocabulary\n| English | Arabic |\n| --- | --- |\n| heritage | تراث |',
          'science.md': '# Unit 1\n| Concept | Explanation |\n| --- | --- |\n| eutrophication | إثراء غذائي |',
        },
      }),
    );
    AppCurriculum.activate(content);

    expect(AppCurriculum.dictionaryLookup('heritage'), contains('تراث'));
    expect(AppCurriculum.dictionaryLookup('eutrophication'), isNull);
    expect(AppCurriculum.dictionaryLookup('hydration'), isNull);
  });

  test('normalizes escaped newline sequences into real line breaks', () {
    expect(
      AppCurriculum.normalizeEscapedNewlines(r'line1\nline2\\nline3'),
      'line1\nline2\nline3',
    );
  });

  test('serializes and deserializes Skill model for SQLite storage', () {
    const skill = Skill(
      id: 'skill-1',
      name: 'مدرس رياضيات',
      description: 'يشرح خطوة بخطوة',
      instructions: 'حل المسائل بدقة.',
      isPinned: true,
      icon: 'calculate',
    );

    final restored = Skill.fromMap(skill.toMap());
    expect(restored.id, 'skill-1');
    expect(restored.name, 'مدرس رياضيات');
    expect(restored.description, 'يشرح خطوة بخطوة');
    expect(restored.instructions, 'حل المسائل بدقة.');
    expect(restored.isPinned, isTrue);
    expect(restored.icon, 'calculate');
  });
}
