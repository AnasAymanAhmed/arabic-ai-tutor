import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class ResearchExportService {
  static final RegExp _slideHeading = RegExp(
    r'^#{1,3}\s*(?:slide|الشريحة)\s*(\d+)\s*[:：.\-–—]?\s*(.*)$',
    caseSensitive: false,
    multiLine: true,
  );

  static Future<File> exportWord({
    required String title,
    required String markdown,
  }) async {
    final directory = await getTemporaryDirectory();
    final file = File(path.join(directory.path, '${_safeName(title)}.doc'));
    await file.writeAsString(
      buildWordHtml(title, markdown),
      encoding: utf8,
      flush: true,
    );
    return file;
  }

  static Future<File> exportPdf({
    required String title,
    required String markdown,
    bool landscapeSlides = false,
  }) async {
    final bytes = await buildPdfBytes(
      title: title,
      markdown: markdown,
      landscapeSlides: landscapeSlides,
    );
    final directory = await getTemporaryDirectory();
    final file = File(path.join(directory.path, '${_safeName(title)}.pdf'));
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  static Future<Uint8List> buildPdfBytes({
    required String title,
    required String markdown,
    bool landscapeSlides = false,
  }) async {
    final regular = await _loadCairoFont('Cairo-Regular.ttf');
    final bold = await _loadCairoFont('Cairo-Bold.ttf');
    final document = pw.Document();

    if (landscapeSlides && containsSlides(markdown)) {
      for (final slide in splitSlides(markdown)) {
        final widgets = _markdownWidgets(
          slide.body,
          regular: regular,
          bold: bold,
          slideMode: true,
        );
        document.addPage(
          pw.Page(
            pageFormat: PdfPageFormat.a4.landscape,
            theme: _theme(regular, bold),
            build: (_) => pw.Padding(
              padding: const pw.EdgeInsets.all(26),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  pw.Text(
                    slide.title,
                    textDirection: pw.TextDirection.rtl,
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(
                      font: bold,
                      fontSize: 25,
                      color: PdfColor(.08, .22, .38),
                    ),
                  ),
                  pw.SizedBox(height: 14),
                  pw.Expanded(
                    child: pw.FittedBox(
                      fit: pw.BoxFit.scaleDown,
                      alignment: pw.Alignment.topCenter,
                      child: pw.ConstrainedBox(
                        constraints: const pw.BoxConstraints(maxWidth: 780),
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                          children: widgets,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }
    } else {
      final body = _markdownWidgets(markdown, regular: regular, bold: bold);
      document.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(42, 42, 42, 38),
          theme: _theme(regular, bold),
          textDirection: pw.TextDirection.rtl,
          maxPages: 200,
          header: (context) => context.pageNumber == 1
              ? pw.SizedBox()
              : pw.Align(
                  alignment: pw.Alignment.centerRight,
                  child: pw.Text(
                    title,
                    textDirection: pw.TextDirection.rtl,
                    style: pw.TextStyle(
                      font: regular,
                      fontSize: 8,
                      color: PdfColor(.38, .43, .5),
                    ),
                  ),
                ),
          footer: (context) => pw.Align(
            alignment: pw.Alignment.center,
            child: pw.Text(
              '${context.pageNumber} / ${context.pagesCount}',
              style: pw.TextStyle(font: regular, fontSize: 8),
            ),
          ),
          build: (_) => [
            pw.Text(
              title,
              textDirection: pw.TextDirection.rtl,
              textAlign: pw.TextAlign.right,
              style: pw.TextStyle(
                font: bold,
                fontSize: 22,
                color: PdfColor(.08, .22, .38),
              ),
            ),
            pw.SizedBox(height: 18),
            ...body,
          ],
        ),
      );
    }
    return document.save();
  }

  static bool containsSlides(String markdown) =>
      _slideHeading.hasMatch(markdown);

  static List<({String title, String body})> splitSlides(String markdown) {
    final headings = _slideHeading.allMatches(markdown).toList();
    if (headings.isEmpty) {
      return [(title: 'العرض التقديمي', body: markdown.trim())];
    }
    final slides = <({String title, String body})>[];
    final introduction = markdown.substring(0, headings.first.start).trim();
    if (introduction.isNotEmpty) {
      slides.add((title: 'مقدمة العرض', body: introduction));
    }
    for (var index = 0; index < headings.length; index++) {
      final heading = headings[index];
      final end = index + 1 < headings.length
          ? headings[index + 1].start
          : markdown.length;
      final headingTitle = heading.group(2)?.trim() ?? '';
      slides.add((
        title: headingTitle.isEmpty
            ? 'الشريحة ${heading.group(1)}'
            : headingTitle,
        body: markdown.substring(heading.end, end).trim(),
      ));
    }
    return slides;
  }

  static pw.ThemeData _theme(pw.Font regular, pw.Font bold) =>
      pw.ThemeData.withFont(base: regular, bold: bold);

  static Future<pw.Font> _loadCairoFont(String name) async {
    try {
      final data = await rootBundle.load('assets/fonts/$name');
      return pw.Font.ttf(
        data.buffer.asByteData(data.offsetInBytes, data.lengthInBytes),
      );
    } on FlutterError catch (error) {
      throw StateError('تعذر تحميل خط Cairo المضمّن ($name): $error');
    }
  }

  static List<pw.Widget> _markdownWidgets(
    String markdown, {
    required pw.Font regular,
    required pw.Font bold,
    bool slideMode = false,
  }) {
    final document = md.Document(extensionSet: md.ExtensionSet.gitHubFlavored);
    final nodes = document.parseLines(const LineSplitter().convert(markdown));
    return [
      for (final node in nodes)
        if (node is md.Element)
          ..._elementWidgets(
            node,
            regular: regular,
            bold: bold,
            slideMode: slideMode,
          )
        else if (node is md.Text && node.text.trim().isNotEmpty)
          _paragraph(node.text, regular),
    ];
  }

  static List<pw.Widget> _elementWidgets(
    md.Element element, {
    required pw.Font regular,
    required pw.Font bold,
    required bool slideMode,
  }) {
    final text = _plainText(element).trim();
    if (text.isEmpty && element.tag != 'hr') return const [];
    switch (element.tag) {
      case 'h1':
      case 'h2':
      case 'h3':
        final size = element.tag == 'h1' ? 18.0 : 14.0;
        return [
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 10, bottom: 6),
            child: pw.Text(
              text,
              textDirection: pw.TextDirection.rtl,
              textAlign: pw.TextAlign.right,
              style: pw.TextStyle(
                font: bold,
                fontSize: slideMode ? size * .82 : size,
                color: PdfColor(.1, .27, .43),
              ),
            ),
          ),
        ];
      case 'p':
        return [_paragraph(text, regular, slideMode: slideMode)];
      case 'blockquote':
        return [
          pw.Text(
            text,
            textDirection: pw.TextDirection.rtl,
            textAlign: pw.TextAlign.right,
            style: pw.TextStyle(
              font: regular,
              fontSize: slideMode ? 9 : 10,
              lineSpacing: 4,
              color: PdfColor(.18, .35, .5),
            ),
          ),
        ];
      case 'pre':
        return [
          pw.Text(
            text,
            textDirection: pw.TextDirection.ltr,
            textAlign: pw.TextAlign.left,
            style: pw.TextStyle(
              font: regular,
              fontSize: slideMode ? 7 : 8,
              lineSpacing: 2,
            ),
          ),
        ];
      case 'ul':
      case 'ol':
        final ordered = element.tag == 'ol';
        final items = element.children?.whereType<md.Element>() ?? const [];
        return [
          for (var index = 0; index < items.length; index++)
            if (items.elementAt(index).tag == 'li')
              pw.Text(
                '${ordered ? '${index + 1}.' : '•'}  ${_plainText(items.elementAt(index)).trim()}',
                textDirection: pw.TextDirection.rtl,
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(
                  font: regular,
                  fontSize: slideMode ? 9 : 10,
                  lineSpacing: 3,
                ),
              ),
        ];
      case 'table':
        final table = _tableWidget(element, regular, bold, slideMode);
        return table == null ? [] : [table];
      case 'hr':
        return [
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 8),
            child: pw.Divider(color: PdfColor(.75, .79, .84)),
          ),
        ];
      default:
        return [_paragraph(text, regular, slideMode: slideMode)];
    }
  }

  static pw.Widget _paragraph(
    String text,
    pw.Font font, {
    bool slideMode = false,
  }) => pw.Text(
    text,
    textDirection: pw.TextDirection.rtl,
    textAlign: pw.TextAlign.right,
    style: pw.TextStyle(
      font: font,
      fontSize: slideMode ? 10 : 11,
      lineSpacing: slideMode ? 2 : 4,
    ),
  );

  static pw.Widget? _tableWidget(
    md.Element element,
    pw.Font regular,
    pw.Font bold,
    bool slideMode,
  ) {
    final sections =
        element.children?.whereType<md.Element>().where(
          (child) => child.tag == 'thead' || child.tag == 'tbody',
        ) ??
        const <md.Element>[];
    final rows = <pw.TableRow>[];
    for (final section in sections) {
      final sectionRows =
          section.children?.whereType<md.Element>().where(
            (child) => child.tag == 'tr',
          ) ??
          const <md.Element>[];
      for (final row in sectionRows) {
        final cells =
            row.children?.whereType<md.Element>().where(
              (child) => child.tag == 'th' || child.tag == 'td',
            ) ??
            const <md.Element>[];
        final isHeader = section.tag == 'thead';
        rows.add(
          pw.TableRow(
            decoration: isHeader
                ? pw.BoxDecoration(color: PdfColor(.88, .92, .97))
                : null,
            children: [
              for (final cell in cells)
                pw.Container(
                  padding: const pw.EdgeInsets.all(6),
                  child: pw.Text(
                    _plainText(cell).trim(),
                    textDirection: pw.TextDirection.rtl,
                    textAlign: pw.TextAlign.right,
                    style: pw.TextStyle(
                      font: isHeader ? bold : regular,
                      fontSize: slideMode ? 7 : 8,
                    ),
                  ),
                ),
            ],
          ),
        );
      }
    }
    if (rows.isEmpty) return null;
    return pw.Table(
      defaultColumnWidth: const pw.FlexColumnWidth(),
      border: pw.TableBorder.all(color: PdfColor(.68, .72, .77), width: .5),
      children: rows,
    );
  }

  static String _plainText(md.Node node) {
    if (node is md.Text) return node.text;
    if (node is! md.Element) return '';
    if (node.tag == 'br') return '\n';
    final children = node.children?.map(_plainText).join() ?? '';
    final uri = node.attributes['href'];
    if (node.tag == 'a' && uri is String) {
      return '$children ($uri)';
    }
    return children;
  }

  static String buildWordHtml(String title, String markdown) {
    final parsedBody = md.markdownToHtml(
      markdown,
      extensionSet: md.ExtensionSet.gitHubFlavored,
    );
    final body = parsedBody
        .replaceAll(
          RegExp(r'<script\b[^>]*>[\s\S]*?</script>', caseSensitive: false),
          '',
        )
        .replaceAll(
          RegExp(r'<iframe\b[^>]*>[\s\S]*?</iframe>', caseSensitive: false),
          '',
        )
        .replaceAll(
          RegExp(
            r'''\son[a-z]+\s*=\s*("[^"]*"|'[^']*'|[^\s>]+)''',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(
          RegExp(
            r'''(href|src)\s*=\s*(["'])\s*(?:javascript:|data:text/html)[\s\S]*?\2''',
            caseSensitive: false,
          ),
          r'$1="#"',
        );
    return '''<!doctype html>
<html lang="ar" dir="rtl">
<head>
  <meta charset="utf-8">
  <meta name="ProgId" content="Word.Document">
  <meta name="Generator" content="ذاكرلي">
  <title>${_escapeHtml(title)}</title>
  <style>
    body { direction: rtl; text-align: right; font-family: Cairo, Arial, sans-serif; line-height: 1.8; }
    h1, h2, h3 { color: #17365d; page-break-after: avoid; }
    table { border-collapse: collapse; width: 100%; direction: rtl; }
    th, td { border: 1px solid #8b98a9; padding: 7px 10px; vertical-align: top; }
    th { background: #e8eef5; }
    pre, code { font-family: Consolas, monospace; direction: ltr; text-align: left; }
    blockquote { border-right: 3px solid #527da8; margin-right: 0; padding: 4px 12px; color: #40566f; }
    a { color: #0563c1; }
  </style>
</head>
<body>
<h1>${_escapeHtml(title)}</h1>
$body
</body>
</html>''';
  }

  static String _safeName(String title) {
    final value = title
        .replaceAll(RegExp(r'[<>:"/\\|?*\u0000-\u001F]'), '')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    return value.isEmpty
        ? 'research'
        : value.substring(0, value.length.clamp(0, 80).toInt());
  }

  static String _escapeHtml(String value) => const HtmlEscape().convert(value);
}
