import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../utils/research_text.dart';

class ResearchExportService {
  static final RegExp _slideHeading = RegExp(
    r'^#{1,3}\s*(?:slide|الشريحة)\s*(\d+)\s*[:：.\-–—]?\s*(.*)$',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _chapterHeading = RegExp(
    r'^(#{1,2})\s+(.+)$',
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
      return document.save();
    }

    final chapters = splitChapters(markdown);
    final isEnglishPdf = _isPredominantlyEnglish('$title\n$markdown');
    final pdfDir = isEnglishPdf ? pw.TextDirection.ltr : pw.TextDirection.rtl;
    final pdfAlign = isEnglishPdf ? pw.TextAlign.left : pw.TextAlign.right;
    document.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        theme: _theme(regular, bold),
        build: (_) => pw.Directionality(
          textDirection: pdfDir,
          child: pw.Padding(
            padding: const pw.EdgeInsets.all(56),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              mainAxisAlignment: pw.MainAxisAlignment.center,
              children: [
                pw.Container(
                  padding: const pw.EdgeInsets.all(22),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(
                      color: PdfColor(.12, .29, .46),
                      width: 1.2,
                    ),
                    borderRadius: pw.BorderRadius.circular(10),
                  ),
                  child: pw.Column(
                    children: [
                      pw.Text(
                        sanitizeTextForPdf(title),
                        textDirection: pdfDir,
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(
                          font: bold,
                          fontSize: 28,
                          color: PdfColor(.08, .22, .38),
                          lineSpacing: 6,
                        ),
                      ),
                      pw.SizedBox(height: 18),
                      pw.Text(
                        isEnglishPdf
                            ? 'Prepared by Zakerly Research Engine'
                            : 'بحث موثق من إعداد ذاكرلي',
                        textDirection: pdfDir,
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(
                          font: regular,
                          fontSize: 14,
                          color: PdfColor(.32, .42, .52),
                        ),
                      ),
                      pw.SizedBox(height: 8),
                      pw.Text(
                        _formatDate(DateTime.now()),
                        textDirection: pdfDir,
                        textAlign: pw.TextAlign.center,
                        style: pw.TextStyle(
                          font: regular,
                          fontSize: 11,
                          color: PdfColor(.45, .52, .6),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (chapters.length > 1) {
      document.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(46, 46, 46, 40),
          theme: _theme(regular, bold),
          textDirection: pdfDir,
          maxPages: 20,
          build: (_) => [
            pw.Text(
              isEnglishPdf ? 'Table of Contents' : 'فهرس المحتويات',
              textDirection: pdfDir,
              textAlign: pdfAlign,
              style: pw.TextStyle(
                font: bold,
                fontSize: 20,
                color: PdfColor(.08, .22, .38),
              ),
            ),
            pw.SizedBox(height: 12),
            for (var index = 0; index < chapters.length; index++)
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 7),
                child: pw.Text(
                  '${index + 1}. ${sanitizeTextForPdf(chapters[index].title)}',
                  textDirection: pdfDir,
                  textAlign: pdfAlign,
                  style: pw.TextStyle(font: regular, fontSize: 12),
                ),
              ),
          ],
        ),
      );
    }

    for (var index = 0; index < chapters.length; index++) {
      final chapter = chapters[index];
      final body = _markdownWidgets(chapter.body, regular: regular, bold: bold);
      document.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.fromLTRB(42, 42, 42, 38),
          theme: _theme(regular, bold),
          textDirection: pw.TextDirection.rtl,
          maxPages: 200,
          header: (context) => pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text(
              title,
              textDirection: pw.TextDirection.rtl,
              maxLines: 1,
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
            if (chapters.length > 1)
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 8),
                child: pw.Text(
                  '${index + 1}. ${chapter.title}',
                  textDirection: pw.TextDirection.rtl,
                  textAlign: pw.TextAlign.right,
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 18,
                    color: PdfColor(.1, .27, .43),
                  ),
                ),
              ),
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

  /// Splits a long research document into chapters on level-1/2 headings so
  /// the PDF can start every chapter on a fresh page and build a table of
  /// contents for 20-30+ page documents.
  static List<({String title, String body})> splitChapters(String markdown) {
    final normalized = markdown.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');
    final chapters = <({String title, String body})>[];
    String? currentTitle;
    final currentBody = StringBuffer();
    var inCodeBlock = false;
    final headingLine = RegExp(r'^#{1,2}\s+(.+)$');

    void flush() {
      final content = currentBody.toString().trim();
      currentBody.clear();
      if (content.isEmpty) return;
      final t = (currentTitle ?? '').trim();
      chapters.add((
        title: t.isEmpty
            ? (_isPredominantlyEnglish(content) ? 'Introduction' : 'مقدمة')
            : t,
        body: content,
      ));
    }

    for (final line in lines) {
      final trimmed = line.trimLeft();
      if (trimmed.startsWith('```')) {
        inCodeBlock = !inCodeBlock;
        currentBody.writeln(line);
        continue;
      }
      if (!inCodeBlock) {
        final match = headingLine.firstMatch(line);
        if (match != null) {
          flush();
          currentTitle = match
              .group(1)!
              .replaceAll(RegExp(r'\*\*|__|`'), '')
              .trim();
          continue;
        }
      }
      currentBody.writeln(line);
    }
    flush();
    if (chapters.isEmpty) {
      final fallbackTitle = _isPredominantlyEnglish(normalized)
          ? 'Content'
          : 'المحتوى';
      return [(title: fallbackTitle, body: normalized.trim())];
    }
    return chapters;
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
      case 'h4':
        final size = element.tag == 'h1'
            ? 18.0
            : element.tag == 'h2'
            ? 16.0
            : 13.0;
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
          pw.Container(
            padding: const pw.EdgeInsets.fromLTRB(10, 5, 10, 5),
            decoration: pw.BoxDecoration(
              border: pw.Border(
                right: pw.BorderSide(
                  color: PdfColor(.32, .49, .63),
                  width: 2.5,
                ),
              ),
            ),
            child: pw.Text(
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
          ),
        ];
      case 'pre':
        final codeLines = text.split('\n');
        const chunkSize = 14;
        return [
          for (var i = 0; i < codeLines.length; i += chunkSize)
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: pw.BoxDecoration(
                color: PdfColor(.95, .96, .98),
                borderRadius: pw.BorderRadius.circular(2),
              ),
              child: pw.Text(
                codeLines
                    .sublist(
                      i,
                      (i + chunkSize) < codeLines.length
                          ? (i + chunkSize)
                          : codeLines.length,
                    )
                    .join('\n'),
                textDirection: pw.TextDirection.ltr,
                textAlign: pw.TextAlign.left,
                style: pw.TextStyle(
                  font: regular,
                  fontSize: slideMode ? 7 : 8,
                  lineSpacing: 2,
                ),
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
            child: pw.Container(
              height: 0.7,
              color: PdfColor(.75, .79, .84),
            ),
          ),
        ];
      default:
        return [_paragraph(text, regular, slideMode: slideMode)];
    }
  }

  static bool _isPredominantlyEnglish(String text) {
    final latin = RegExp(r'[A-Za-z]').allMatches(text).length;
    final arabic = RegExp(r'[\u0600-\u06FF]').allMatches(text).length;
    return latin > arabic && latin > 0;
  }

  static String sanitizeTextForPdf(String text) {
    var out = text
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ')
        // Normalize Unicode dashes & non-breaking hyphens that render as ☒ in Cairo
        .replaceAll(RegExp(r'[\u2010\u2011\u2012\u2013\u2014\u2212]'), '-')
        // Normalize non-breaking / zero-width spaces
        .replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'[\u200B\u200C\u200D\uFEFF]'), '')
        // Strip unsupported emoji/pictograph Unicode ranges
        .replaceAll(
          RegExp(r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]', unicode: true),
          '',
        )
        // Strip raw LaTeX delimiters
        .replaceAll(r'$$', '')
        .replaceAll(r'\[', '')
        .replaceAll(r'\]', '')
        .replaceAll(r'\(', '')
        .replaceAll(r'\)', '')
        .replaceAll(r'$', '');
    // Unwrap common LaTeX formatting macros to their inner text
    out = out.replaceAllMapped(
      RegExp(
        r'\\(?:mathbf|boldsymbol|mathrm|text|mathcal|mathbb)\{([^{}]+)\}',
      ),
      (m) => m.group(1) ?? '',
    );
    // Convert \frac{a}{b} -> (a)/(b)
    out = out.replaceAllMapped(
      RegExp(r'\\frac\{([^{}]+)\}\{([^{}]+)\}'),
      (m) => '(${m.group(1)})/(${m.group(2)})',
    );
    // Convert LaTeX Greek letters and math macros to Cairo-safe ASCII
    const latexMap = <String, String>{
      r'\varepsilon': 'eps',
      r'\epsilon': 'eps',
      r'\varphi': 'phi',
      r'\alpha': 'alpha',
      r'\beta': 'beta',
      r'\gamma': 'gamma',
      r'\delta': 'delta',
      r'\zeta': 'zeta',
      r'\theta': 'theta',
      r'\kappa': 'kappa',
      r'\mu': 'mu',
      r'\eta': 'eta',
      r'\tau': 'tau',
      r'\omega': 'omega',
      r'\sigma': 'sigma',
      r'\Sigma': 'Sigma',
      r'\phi': 'phi',
      r'\psi': 'psi',
      r'\pi': 'pi',
      r'\sum': 'Sum',
      r'\int': 'Int',
      r'\infty': 'inf',
      r'\approx': '~=',
      r'\leq': '<=',
      r'\le': '<=',
      r'\geq': '>=',
      r'\ge': '>=',
      r'\neq': '!=',
      r'\sim': '~',
      r'\propto': 'propto',
      r'\cdot': '*',
      r'\otimes': '(x)',
      r'\circ': 'o',
      r'\mid': '|',
      r'^\top': '^T',
      r'\top': 'T',
      r'\times': 'x',
      r'\pm': '+/-',
      r'\in': 'in',
      r'\partial': 'd',
      r'\nabla': 'grad',
      r'\mathcal{O}': 'O',
      r'\hat{R}': 'R_hat',
      r'\left': '',
      r'\right': '',
      r'\quad': ' ',
      r'\ldots': '...',
      r'\dots': '...',
      r'\text{N}': 'N',
      r'\mathbb{I}': 'I',
    };
    latexMap.forEach((latex, ascii) {
      out = out.replaceAll(latex, ascii);
    });
    // Strip any residual unsupported Unicode Greek / math operator glyphs
    out = out
        .replaceAll(RegExp(r'[\u0370-\u03FF]'), '')
        .replaceAll(RegExp(r'[\u2200-\u22FF]'), ' ');
    return out.trim();
  }

  static pw.Widget _paragraph(
    String text,
    pw.Font font, {
    bool slideMode = false,
  }) {
    final clean = sanitizeTextForPdf(text);
    final isLtr = _isPredominantlyEnglish(clean);
    return pw.Text(
      clean,
      textDirection: isLtr ? pw.TextDirection.ltr : pw.TextDirection.rtl,
      textAlign: isLtr ? pw.TextAlign.left : pw.TextAlign.right,
      style: pw.TextStyle(
        font: font,
        fontSize: slideMode ? 10 : 11,
        lineSpacing: slideMode ? 2 : 4,
      ),
    );
  }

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
    final rows = <({bool header, pw.TableRow row})>[];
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
        rows.add((
          header: isHeader,
          row: pw.TableRow(
            decoration: isHeader
                ? pw.BoxDecoration(color: PdfColor(.88, .92, .97))
                : null,
            children: [
              for (final cell in cells)
                () {
                  final cellText = _plainText(cell).trim();
                  final isLtr = _isPredominantlyEnglish(cellText);
                  return pw.Container(
                    padding: const pw.EdgeInsets.all(5),
                    child: pw.Text(
                      cellText,
                      textDirection: isLtr
                          ? pw.TextDirection.ltr
                          : pw.TextDirection.rtl,
                      textAlign: isLtr ? pw.TextAlign.left : pw.TextAlign.right,
                      style: pw.TextStyle(
                        font: isHeader ? bold : regular,
                        fontSize: slideMode ? 7 : 8,
                      ),
                    ),
                  );
                }(),
            ],
          ),
        ));
      }
    }
    if (rows.isEmpty) return null;
    final header = rows.where((row) => row.header).map((row) => row.row).toList();
    final body = rows.where((row) => !row.header).map((row) => row.row).toList();
    final chunks = <pw.Widget>[];
    const perChunk = 9;

    if (body.isEmpty) {
      chunks.add(_pdfTable(header));
    } else {
      for (var start = 0; start < body.length; start += perChunk) {
        final end = (start + perChunk).clamp(0, body.length);
        chunks.add(
          _pdfTable([
            ...header,
            ...body.sublist(start, end),
          ]),
        );
        if (end < body.length) chunks.add(pw.SizedBox(height: 6));
      }
    }
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: chunks,
    );
  }

  static pw.Widget _pdfTable(List<pw.TableRow> rows) => pw.Table(
    defaultColumnWidth: const pw.FlexColumnWidth(),
    border: pw.TableBorder.all(color: PdfColor(.68, .72, .77), width: .5),
    children: rows,
  );

  static String _plainText(md.Node node) {
    if (node is md.Text) return sanitizeTextForPdf(node.text);
    if (node is! md.Element) return '';
    if (node.tag == 'br') return '\n';
    final children = node.children?.map(_plainText).join() ?? '';
    final uri = node.attributes['href'];
    if (node.tag == 'a' && uri is String) {
      final decoded = ResearchText.decodeUrl(uri);
      if (children.contains(decoded) || children.trim() == decoded.trim()) {
        return children;
      }
      return '$children ($decoded)';
    }
    return children;
  }

  static String _formatDate(DateTime date) =>
      '${date.year}/${date.month.toString().padLeft(2, '0')}/'
      '${date.day.toString().padLeft(2, '0')}';


  static String buildWordHtml(String title, String markdown) {
    final cleanMarkdown = sanitizeTextForPdf(markdown);
    final cleanTitle = sanitizeTextForPdf(title);
    final chapters = splitChapters(cleanMarkdown);
    final isEn = _isPredominantlyEnglish('$cleanTitle\n$cleanMarkdown');
    final dir = isEn ? 'ltr' : 'rtl';
    final lang = isEn ? 'en' : 'ar';
    final align = isEn ? 'left' : 'right';
    final borderSide = isEn ? 'border-left' : 'border-right';
    final marginSide = isEn ? 'margin-left' : 'margin-right';
    final body = StringBuffer();
    for (var index = 0; index < chapters.length; index++) {
      final chapter = chapters[index];
      body
        ..writeln('<div style="page-break-before: always;"></div>')
        ..writeln('<h2>${index + 1}. ${_escapeHtml(chapter.title)}</h2>')
        ..writeln(_sanitizeHtml(_markdownToHtml(chapter.body)));
    }
    final contents = StringBuffer()
      ..writeln('<div style="page-break-before: always;"></div>')
      ..writeln('<h1>${isEn ? 'Table of Contents' : 'فهرس المحتويات'}</h1>')
      ..writeln('<ol>');
    for (final chapter in chapters) {
      contents.writeln('<li>${_escapeHtml(chapter.title)}</li>');
    }
    contents.writeln('</ol>');
    return '''<!doctype html>
<html lang="$lang" dir="$dir">
<head>
  <meta charset="utf-8">
  <meta name="ProgId" content="Word.Document">
  <meta name="Generator" content="${isEn ? 'Zakerly Research Engine' : 'ذاكرلي'}">
  <title>${_escapeHtml(cleanTitle)}</title>
  <style>
    @page { size: A4; margin: 2cm; mso-page-orientation: portrait; }
    body { direction: $dir; text-align: $align; font-family: Cairo, Arial, sans-serif; line-height: 1.9; font-size: 12pt; }
    .cover { text-align: center; padding-top: 6cm; page-break-after: always; }
    .cover h1 { font-size: 30pt; color: #17365d; margin-bottom: 12pt; }
    .cover p { color: #475569; font-size: 12pt; }
    h1, h2, h3 { color: #17365d; page-break-after: avoid; }
    h2 { font-size: 18pt; border-bottom: 1pt solid #c7d2fe; padding-bottom: 4pt; }
    table { border-collapse: collapse; width: 100%; direction: $dir; margin: 8pt 0; }
    th, td { border: 1px solid #8b98a9; padding: 7px 10px; vertical-align: top; }
    th { background: #e8eef5; }
    pre, code { font-family: Consolas, monospace; direction: ltr; text-align: left; }
    blockquote { $borderSide: 3px solid #527da8; $marginSide: 0; padding: 4px 12px; color: #40566f; }
    a { color: #0563c1; }
    li { margin-bottom: 4pt; }
  </style>
</head>
<body>
<div class="cover">
  <h1>${_escapeHtml(cleanTitle)}</h1>
  <p>${isEn ? 'Prepared by Zakerly Research Engine' : 'بحث موثق من إعداد ذاكرلي'}</p>
  <p>${_formatDate(DateTime.now())}</p>
</div>
${contents.toString()}
${body.toString()}
</body>
</html>''';
  }

  static String _markdownToHtml(String markdown) => md.markdownToHtml(
    markdown,
    extensionSet: md.ExtensionSet.gitHubFlavored,
  );

  static String _sanitizeHtml(String html) => html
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
