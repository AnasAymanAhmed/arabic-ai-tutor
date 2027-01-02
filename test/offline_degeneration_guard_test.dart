import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/services/offline_ai_service.dart';

void main() {
  group('trimDegeneration', () {
    test('keeps healthy text untouched', () {
      final text = List.generate(
        6,
        (index) => 'الحل الصحيح للسؤال رقم $index هو الخيار b لأنه يعبّر عن الفاعل.',
      ).join('\n');
      expect(OfflineAiService.trimDegeneration(text), isNull);
    });

    test('cuts the same line repeated three times', () {
      const line = 'this is a repeated line long enough to be a real sentence';
      final text = 'intro\n$line\n$line\n$line\nmore';
      final trimmed = OfflineAiService.trimDegeneration(text);
      expect(trimmed, isNotNull);
      expect(trimmed, 'intro\n');
    });

    test('cuts the same sentence repeated three times inside one line', () {
      const sentence = 'The cat sat on the mat and looked at the window again.';
      final text = 'Header.\n$sentence $sentence $sentence tail';
      final trimmed = OfflineAiService.trimDegeneration(text);
      expect(trimmed, isNotNull);
      expect(trimmed!.length, lessThan(text.length));
      expect(trimmed, 'Header.\n');
    });

    test('cuts a short token repeated ten times', () {
      final text = 'answer تكرر ${List.filled(12, 'نفسه').join(' ')}';
      final trimmed = OfflineAiService.trimDegeneration(text);
      expect(trimmed, isNotNull);
      expect(trimmed, 'answer تكرر ');
    });

    test('cuts two long lines alternating A B A B A B', () {
      const a = 'first long alternating line with plenty of characters in it';
      const b = 'second long alternating line with plenty of characters too';
      final text = '$a\n$b\n$a\n$b\n$a\n$b\n';
      final trimmed = OfflineAiService.trimDegeneration(text);
      expect(trimmed, isNotNull);
      expect(trimmed, isEmpty);
    });

    test('stops a long answer that degenerates after a healthy part', () {
      const healthy = 'هذه فقرة سليمة تشرح الحل خطوة بخطوة بالتفصيل المطلوب.';
      final loop = List.filled(3, 'same tail line that keeps repeating itself here').join('\n');
      final trimmed = OfflineAiService.trimDegeneration('$healthy\n$loop');
      expect(trimmed, '$healthy\n');
    });
  });
}
