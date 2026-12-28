import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('builds an RTL Word-compatible HTML document with tables', () {
    final html = ResearchExportService.buildWordHtml(
      'بحث عربي',
      '# خلاصة\n\n| البند | القيمة |\n| --- | --- |\n| مثال | ١ |',
    );

    expect(html, contains('<html lang="ar" dir="rtl">'));
    expect(html, contains('<meta charset="utf-8">'));
    expect(html, contains('خلاصة'));
    expect(html, contains('<table>'));
    expect(html, contains('Cairo'));
  });

  test('escapes title markup and strips executable HTML', () {
    final html = ResearchExportService.buildWordHtml(
      '<title>',
      '<script>alert(1)</script>\n\n[unsafe](javascript:alert(1))',
    );

    expect(html, contains('&lt;title&gt;'));
    expect(html, isNot(contains('<script>')));
    expect(html, isNot(contains('javascript:')));
  });

  test(
    'splits school presentation headings into separate landscape slides',
    () {
      const markdown =
          '## Slide 1: Introduction\n\n- First point\n\n'
          '## Slide 2: Results\n\nSpeaker Notes: Explain the chart.';

      expect(ResearchExportService.containsSlides(markdown), isTrue);
      expect(ResearchExportService.splitSlides(markdown), [
        (title: 'Introduction', body: '- First point'),
        (title: 'Results', body: 'Speaker Notes: Explain the chart.'),
      ]);
    },
  );

  test('creates a real PDF with embedded Cairo Arabic font', () async {
    final bytes = await ResearchExportService.buildPdfBytes(
      title: 'بحث عربي',
      markdown:
          '# خلاصة\n\nنص عربي English مع جدول.\n\n'
          '| بند | قيمة |\n| --- | --- |\n| مثال | ١ |',
    );
    final signature = ascii.decode(bytes.take(5).toList());
    final pdfText = latin1.decode(bytes, allowInvalid: true);

    expect(signature, '%PDF-');
    expect(bytes.length, greaterThan(3000));
    expect(pdfText, contains('/FontFile2'));
  });

  test('creates landscape PDF pages for slide exports', () async {
    final bytes = await ResearchExportService.buildPdfBytes(
      title: 'عرض',
      markdown:
          '## Slide 1: Introduction\n\nPoint one\n\n'
          '## Slide 2: Conclusion\n\nPoint two',
      landscapeSlides: true,
    );
    final pdfText = latin1.decode(bytes, allowInvalid: true);
    final pageBoxes = RegExp(r'/MediaBox\[\s*0 0 ([\d.]+) ([\d.]+)\s*\]')
        .allMatches(pdfText);

    expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
    expect(bytes.length, greaterThan(3000));
    expect(pageBoxes, hasLength(2));
    expect(
      pageBoxes.every(
        (match) =>
            double.parse(match.group(1)!) > double.parse(match.group(2)!),
      ),
      isTrue,
    );
  });
}
