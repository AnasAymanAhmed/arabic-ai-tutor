import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../models/research_pdf_style.dart';
import '../utils/research_text.dart';
import 'math_formalism_validator.dart';
import 'pdf_exporter.dart';
import 'scientific_integrity_gate.dart';
import 'topic_alignment.dart';
import 'research_error_registry.dart';
import 'research_pdf_template.dart';
import 'research_quality_rules.dart';

/// The bundled KaTeX payload, inlined into the export head (Q14/Q15).
class KatexBundle {
  const KatexBundle({
    required this.css,
    required this.js,
    required this.autoRender,
    this.fonts = const {},
  });

  final String css;
  final String js;
  final String autoRender;

  /// Base64 woff2 payloads by file name (`KaTeX_Main-Regular.woff2` → base64).
  /// The KaTeX stylesheet references them through `url(fonts/…)`; inlining the
  /// bytes is the only way the HTML renderer can reach them (Q35).
  final Map<String, String> fonts;
}

class ResearchExportService {
  static final RegExp _slideHeading = RegExp(
    r'^#{1,3}\s*(?:slide|الشريحة)\s*(\d+)\s*[:：.\-–—]?\s*(.*)$',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _arabicChars = RegExp(r'[\u0600-\u06FF]');

  static Future<File> exportWord({
    required String title,
    required String markdown,
    String? fileName,
    String? outputDirectory,
    IntegrityContext? integrity,
  }) async {
    // Word and both PDF templates share the same post-render gate, and the
    // assembly runs in a background isolate so the UI never freezes; nothing is
    // written before the rendered stream passed the audit.
    final fontBytes = await loadMathFontBytes();
    final assembled = await _assembleInBackground(
      title: title,
      markdown: markdown,
      landscapeSlides: false,
      style: ResearchPdfStyle.standard,
      fontBytes: fontBytes,
      figures: PdfExporter.engineFigures,
      integrity: integrity,
    );
    final html = assembled.html;
    final directory = outputDirectory == null
        ? await getTemporaryDirectory()
        : Directory(outputDirectory);
    // A fresh export never carries a numeric suffix: only a real name collision
    // adds the `_<yyyyMMdd_HHmm>` stamp.
    final name =
        fileName ??
        exportFileName(
          title: title,
          word: true,
          exists: (candidate) =>
              File(path.join(directory.path, candidate)).existsSync(),
        );
    final file = File(path.join(directory.path, name));
    await file.writeAsString(html, encoding: utf8, flush: true);
    return file;
  }

  static Future<File> exportPdf({
    required String title,
    required String markdown,
    bool landscapeSlides = false,
    ResearchPdfStyle style = ResearchPdfStyle.standard,
    String? fileName,
    String? outputDirectory,
    IntegrityContext? integrity,
  }) async {
    final bytes = await buildPdfBytes(
      title: title,
      markdown: markdown,
      landscapeSlides: landscapeSlides,
      style: style,
      integrity: integrity,
    );
    final directory = outputDirectory == null
        ? await getTemporaryDirectory()
        : Directory(outputDirectory);
    final name =
        fileName ??
        exportFileName(
          title: title,
          style: style,
          exists: (candidate) =>
              File(path.join(directory.path, candidate)).existsSync(),
        );
    final file = File(path.join(directory.path, name));
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  /// Longest topic slug kept in an exported file name.
  static const int maxFileNameSlug = 65;

  /// How many significant words of the topic reach the file name.
  static const int maxFileWords = 8;

  /// Function words of both report languages: they carry no topic.
  static const Set<String> fileNameStopWords = {
    // English
    'a', 'an', 'and', 'are', 'as', 'at', 'be', 'been', 'being', 'both', 'but',
    'by', 'can', 'could', 'did', 'do', 'does', 'for', 'from', 'had', 'has',
    'have', 'how', 'if', 'in', 'into', 'is', 'it', 'its', 'may', 'might',
    'more', 'most', 'must', 'no', 'not', 'of', 'on', 'or', 'our', 'over',
    'should', 'so', 'than', 'that', 'the', 'their', 'then', 'there', 'these',
    'this', 'those', 'through', 'to', 'under', 'up', 'via', 'was', 'were',
    'what', 'when', 'where', 'which', 'while', 'who', 'why', 'will', 'with',
    'within', 'without', 'would', 'about', 'after', 'against', 'among',
    'before', 'between', 'during', 'toward', 'towards', 'upon', 'across',
    'also', 'such', 'per', 'versus', 'using', 'based',
    // Academic filler
    'research', 'report', 'paper', 'study', 'studies',
    // Arabic
    'في', 'من', 'إلى', 'الى', 'على', 'عن', 'مع', 'بين', 'خلال', 'بعد', 'قبل',
    'عند', 'لدى', 'هذا', 'هذه', 'ذلك', 'تلك', 'التي', 'الذي', 'الذين', 'ما',
    'لا', 'لم', 'لن', 'إن', 'أن', 'و', 'أو', 'ثم', 'كما', 'كل', 'بعض', 'غير',
    'حول', 'نحو', 'دون', 'ضد', 'عبر', 'هو', 'هي', 'هم', 'كان', 'كانت', 'يكون',
    'تكون', 'يمكن', 'قد', 'تم', 'يتم', 'وقد', 'وهو', 'وهي', 'وتم', 'دراسة',
    'بحث', 'تقرير',
  };

  /// Topic-based export file name, derived from the locked research topic:
  /// `Hierarchical_Bayesian_Tensor_Forecasting_Standard.pdf`,
  /// `…_Luxury.pdf`, `….doc`.
  ///
  /// A fresh export never carries a numeric suffix. When [exists] reports that
  /// the candidate name is already taken, the name gets `_<yyyyMMdd_HHmm>`; a
  /// title with no usable word falls back to `Research_Report_<yyyyMMdd_HHmmss>`
  /// and a single-word topic to `<Domain>_<Year>`.
  @visibleForTesting
  static String exportFileName({
    required String title,
    ResearchPdfStyle? style,
    bool word = false,
    DateTime? now,
    bool Function(String name)? exists,
  }) {
    final time = now ?? DateTime.now();
    final variant = word
        ? ''
        : style == ResearchPdfStyle.luxury
        ? '_Luxury'
        : '_Standard';
    final extension = word ? 'doc' : 'pdf';
    if (significantWords(title).isEmpty) {
      // Nothing usable in the title: the timestamped report name is the only
      // name left, and it never carries a template suffix.
      return 'Research_Report_${_timestamp(time)}.$extension';
    }
    final stem = _tidyName(topicStem(title, now: time));
    final candidate = '$stem$variant.$extension';
    if (exists == null || !exists(candidate)) return candidate;
    return '${stem}_${_minuteStamp(time)}$variant.$extension';
  }

  /// The stem of an export name: the significant words of the topic, or the
  /// `<Domain>_<Year>` fallback, or the timestamped report name.
  @visibleForTesting
  static String topicStem(String title, {DateTime? now}) {
    final words = significantWords(title);
    if (words.isEmpty) {
      return 'Research_Report_${_timestamp(now ?? DateTime.now())}';
    }
    if (words.length < 2) {
      // Fewer than two usable words cannot name a report: the discipline and the
      // year do, which keeps every export of a run distinguishable.
      final domain = TopicAlignment.classify(title).label;
      return '${domain.isEmpty ? 'Research' : domain}_'
          '${(now ?? DateTime.now()).year}';
    }
    return _fitSlug(words);
  }

  /// The significant words of [title], in order, at most [maxFileWords]:
  /// markdown, LaTeX and HTML are stripped, the stop words of both languages are
  /// dropped, Latin words are Title_Cased (acronyms, mixed case and numeral
  /// tokens keep their shape) and Arabic words are kept as they are.
  @visibleForTesting
  static List<String> significantWords(String title) {
    final tokens = _slugWord
        .allMatches(_normaliseTopic(title))
        .map((match) => match.group(0)!)
        .where((word) => !fileNameStopWords.contains(word.toLowerCase()))
        .take(maxFileWords)
        .toList();
    return [for (final word in tokens) _titleCase(word)];
  }

  /// The topic with every markup layer removed.
  static String _normaliseTopic(String title) {
    var text = title;
    // A duplicate download marker carried by the title (`… Model_1`) is not a
    // word of the topic.
    text = text.replaceFirst(_duplicateMarker, '');
    // Fenced code, HTML and HTML entities.
    text = text.replaceAll(RegExp(r'```[\s\S]*?```'), ' ');
    text = text.replaceAll(RegExp(r'<[^>]*>'), ' ');
    text = text.replaceAll(RegExp(r'&[a-zA-Z]{2,8};|&#\d{1,5};'), ' ');
    // LaTeX: display math, inline math, commands and the leftover delimiters.
    text = text.replaceAll(RegExp(r'\$\$[\s\S]*?\$\$'), ' ');
    text = text.replaceAll(RegExp(r'\\\[[\s\S]*?\\\]'), ' ');
    text = text.replaceAll(RegExp(r'\\\([\s\S]*?\\\)'), ' ');
    text = text.replaceAll(RegExp(r'\$[^$]*\$'), ' ');
    text = text.replaceAll(RegExp(r'\\[a-zA-Z]+\*?'), ' ');
    // Markdown emphasis, links (`[text](url)` keeps `text`) and table pipes.
    text = text.replaceAllMapped(
      RegExp(r'!?\[([^\]]*)\]\([^)]*\)'),
      (match) => match.group(1) ?? ' ',
    );
    text = text.replaceAll(RegExp(r'[*_`#>|{}\\^~$]+'), ' ');
    // Arabic diacritics and tatweel never belong in a file name.
    text = text.replaceAll(RegExp(r'[\u064B-\u0652\u0640]'), '');
    // Characters Android and Windows refuse, plus the non-breaking space.
    text = ResearchText.foldLatinAccents(
      text.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F\u00A0]'), ' '),
    );
    return text;
  }

  static final RegExp _slugWord = RegExp(r'[\p{L}\p{N}]+', unicode: true);

  /// `_1`, `_2` … `_9` left at the end of a slug by a duplicate download.
  static final RegExp _duplicateMarker = RegExp(r'(?<=[^\W_])_[1-9]$',
      unicode: true);

  static final RegExp _windowsReservedName = RegExp(
    r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])$',
    caseSensitive: false,
  );

  /// Title_Case for Latin, unchanged for anything that already carries meaning:
  /// acronyms (`MCMC`, `PV`, `GDP`), mixed case (`PyMC`) and numerals.
  static String _titleCase(String word) {
    if (word.isEmpty) return word;
    final runes = word.runes.toList();
    // Numerals, acronyms and mixed case keep the shape that carries meaning.
    if (RegExp(r'[0-9]').hasMatch(word)) return word;
    if (word == word.toUpperCase()) return word;
    final innerCapital = runes.skip(1).any((rune) {
      final char = String.fromCharCode(rune);
      return char != char.toLowerCase();
    });
    if (innerCapital) return word;
    final first = String.fromCharCode(runes.first).toUpperCase();
    final rest = String.fromCharCodes(runes.skip(1)).toLowerCase();
    return '$first$rest';
  }

  /// Joins the words with one `_`, capped at [maxFileNameSlug] on a word
  /// boundary; a single word longer than the cap is the only exception, and it
  /// is truncated at a rune boundary so no surrogate pair is split.
  static String _fitSlug(List<String> words) {
    if (words.isEmpty) return '';
    final kept = <String>[];
    var length = 0;
    for (final word in words) {
      final next = kept.isEmpty ? word.length : length + 1 + word.length;
      if (next > maxFileNameSlug) break;
      kept.add(word);
      length = next;
    }
    if (kept.isNotEmpty) return kept.join('_');
    final runes = words.first.runes.toList();
    return String.fromCharCodes(
      runes.length > maxFileNameSlug ? runes.sublist(0, maxFileNameSlug) : runes,
    );
  }

  /// Filesystem-safe slug of [title]: `Levy` for `Lévy`, Arabic letters kept,
  /// one `_` per separator run, no leading or trailing `_`.
  @visibleForTesting
  static String topicSlug(String title) =>
      _tidyName(_fitSlug(significantWords(title)));

  /// Removes what a filesystem refuses and collapses the separators.
  static String _tidyName(String name) {
    var output = name
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '')
        .replaceAll(RegExp(r'_{2,}'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    // `CON`, `PRN`, `NUL` … are device names on Windows, never files.
    final dot = output.indexOf('.');
    final base = dot < 0 ? output : output.substring(0, dot);
    if (_windowsReservedName.hasMatch(base)) output = 'Report_$output';
    return output;
  }

  /// `<yyyyMMdd_HHmm>`, the only suffix a collision may add.
  static String _minuteStamp(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${time.year}${two(time.month)}${two(time.day)}_'
        '${two(time.hour)}${two(time.minute)}';
  }

  static String _timestamp(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${time.year}${two(time.month)}${two(time.day)}_'
        '${two(time.hour)}${two(time.minute)}${two(time.second)}';
  }

  @visibleForTesting
  static Future<Uint8List> Function({
    required String html,
    required PdfPageFormat format,
  })?
  htmlToPdfConverter;

  /// Generates standard PDF bytes silently in the background via
  /// `Printing.convertHtml` using the exact same HTML/CSS template as
  /// [buildWordHtml] (no print dialog).
  static Future<Uint8List> buildPdfBytes({
    required String title,
    required String markdown,
    bool landscapeSlides = false,
    ResearchPdfStyle style = ResearchPdfStyle.standard,
    Uint8List? mathFontBytes,
    IntegrityContext? integrity,
  }) async {
    final (htmlDocument, _) = await prepareDocumentHtml(
      title: title,
      markdown: markdown,
      landscapeSlides: landscapeSlides,
      style: style,
      mathFontBytes: mathFontBytes,
      integrity: integrity,
    );
    final format = landscapeSlides
        ? PdfPageFormat.a4.landscape
        : PdfPageFormat.a4;
    final converter = htmlToPdfConverter;
    if (converter != null) {
      return converter(html: htmlDocument, format: format);
    }
    return Printing.convertHtml(html: htmlDocument, format: format);
  }

  /// The single pre-render pipeline shared by the standard PDF, the luxury
  /// HTML/CSS PDF and the Word export: publication sanitiser → figure
  /// embedding → post-render self-healing audit
  /// ([ResearchErrorRegistry.healUntilClean] + `verifyBeforeWrite`).
  ///
  /// The whole pipeline runs in a background isolate: a ~200 KB, 60-page report
  /// blocks the UI thread long enough for Android to show its "isn't
  /// responding" dialog, so the button that starts an export must never wait
  /// for it on the main isolate.
  @visibleForTesting
  static Future<(String, ResearchGuardReport)> prepareDocumentHtml({
    required String title,
    required String markdown,
    bool landscapeSlides = false,
    ResearchPdfStyle style = ResearchPdfStyle.standard,
    Uint8List? mathFontBytes,
    IntegrityContext? integrity,
  }) async {
    // `rootBundle` is a platform service and only exists on the main isolate.
    final fontBytes = mathFontBytes ?? await loadMathFontBytes();
    final textFont = await loadTextFontBytes();
    final boldFont = await loadBoldFontBytes();
    final katex = await loadKatexBundle();
    final result = await _assembleInBackground(
      title: title,
      markdown: markdown,
      landscapeSlides: landscapeSlides,
      style: style,
      fontBytes: fontBytes,
      textFontBytes: textFont,
      boldFontBytes: boldFont,
      katex: katex,
      figures: PdfExporter.engineFigures,
      integrity: integrity,
    );
    return (result.html, result.report);
  }

  /// Pure, synchronous document assembly. Runs inside the export isolate, so it
  /// may only touch plain Dart state: the figure registry is re-seeded from the
  /// [figures] map instead of being read from the main isolate's static field.
  @visibleForTesting
  static ({String html, ResearchGuardReport report}) assembleExportDocument({
    required String title,
    required String markdown,
    required bool landscapeSlides,
    required ResearchPdfStyle style,
    required Uint8List? fontBytes,
    required Map<String, String> figures,
    Uint8List? textFontBytes,
    Uint8List? boldFontBytes,
    KatexBundle? katex,
    IntegrityContext? integrity,
  }) {
    if (figures.isNotEmpty) PdfExporter.registerEngineFigures(figures);
    if (katex != null) {
      ResearchPdfTemplate.registerKatex(
        css: katex.css,
        js: katex.js,
        autoRender: katex.autoRender,
        fonts: katex.fonts,
      );
      ResearchQualityRules.registerKatexFonts(katex.fonts);
    }
    ResearchQualityRules.registerFontBytes(
      text: textFontBytes,
      bold: boldFontBytes,
      math: fontBytes,
    );
    // Engine 4 figures are embedded for both templates: the pipeline below is
    // style-independent and only the wrapping stylesheet changes.
    final assembled = PdfExporter.softWrapReferences(
      PdfExporter.injectEmbeddedFonts(
        PdfExporter.normalizeFigureParagraphs(
          PdfExporter.embedFigures(
            buildDocumentHtml(
              title,
              ResearchQualityRules.renderInlineMath(markdown),
              landscapeSlides: landscapeSlides,
              style: style,
              figures: figures,
            ),
            isEnglish: isEnglishReport(markdown),
          ),
        ),
        mathFontBytes: fontBytes,
        textFontBytes: textFontBytes,
        boldFontBytes: boldFontBytes,
      ),
    );
    final healed = ResearchErrorRegistry.healUntilClean(
      assembled,
      figures: figures,
    ).html;
    final wrapped = ResearchErrorRegistry.enforceFigures(
      healed,
      figures: figures,
    ).html;
    final verified = ResearchErrorRegistry.verifyBeforeWrite(
      wrapped,
      figures: figures,
    );
    // G7 — the assembled document is audited once more against the verified set
    // of the report it belongs to. The export is never refused: a run that
    // waited ten minutes for its report gets its file. The audit is a developer
    // diagnostic, and the reader gets one deterministic status page at the end
    // of the document, before the References section.
    final context = integrity ?? ScientificIntegrityGate.current;
    final audit = ScientificIntegrityGate.audit(wrapped, context: context);
    var report = verified;
    if (audit.isNotEmpty) {
      report = ResearchGuardReport(
        checkedRuleIds: [
          ...verified.checkedRuleIds,
          for (final id in ScientificIntegrityGate.strictRuleIds)
            if (!verified.checkedRuleIds.contains(id)) id,
        ],
        violations: [
          ...verified.violations,
          for (final finding in audit)
            ResearchViolation(finding.ruleId, finding.describe()),
        ],
        healPasses: verified.healPasses,
      );
    }
    ResearchErrorRegistry.lastReport = report;
    final documented = ScientificIntegrityGate.attach(wrapped, context: context);
    return (html: documented, report: report);
  }

  /// Runs [assembleExportDocument] off the UI isolate and mirrors the resulting
  /// diagnostics back into [ResearchErrorRegistry.lastReport], which lives per
  /// isolate and would otherwise stay empty on the main one.
  static Future<({String html, ResearchGuardReport report})>
  _assembleInBackground({
    required String title,
    required String markdown,
    required bool landscapeSlides,
    required ResearchPdfStyle style,
    required Uint8List? fontBytes,
    required Map<String, String> figures,
    Uint8List? textFontBytes,
    Uint8List? boldFontBytes,
    KatexBundle? katex,
    IntegrityContext? integrity,
  }) async {
    // The registered context lives on the main isolate; it crosses into the
    // worker as plain data.
    final context = integrity ?? ScientificIntegrityGate.current;
    ({String html, ResearchGuardReport report, String? error}) work() {
      try {
        final assembled = assembleExportDocument(
          title: title,
          markdown: markdown,
          landscapeSlides: landscapeSlides,
          style: style,
          fontBytes: fontBytes,
          figures: figures,
          textFontBytes: textFontBytes,
          boldFontBytes: boldFontBytes,
          katex: katex,
          integrity: context,
        );
        return (html: assembled.html, report: assembled.report, error: null);
      } on Object catch (error) {
        // A failure inside the isolate would surface as an opaque RemoteError;
        // the message travels back as data instead.
        return (
          html: '',
          report: const ResearchGuardReport.empty(),
          error: '$error',
        );
      }
    }

    ({String html, ResearchGuardReport report, String? error})? result;
    if (kIsWeb) {
      result = work();
    } else {
      try {
        result = await Isolate.run(work);
      } on IsolateSpawnException {
        result = work();
      }
    }
    // `Isolate.run` only rethrows its own spawn failure, which is already
    // handled; anything else leaves [result] null and is retried inline.
    final outcome = result ?? work();
    final error = outcome.error;
    if (error != null) throw ResearchExportException(error);
    ResearchErrorRegistry.lastReport = outcome.report;
    return (html: outcome.html, report: outcome.report);
  }

  static Uint8List? _cachedMathFont;

  static Uint8List? _cachedTextFont;
  static Uint8List? _cachedBoldFont;
  static KatexBundle? _cachedKatex;

  /// Loads the bundled Cairo body font once so the PDF can embed it: the
  /// renderer is an HTML engine and cannot see Flutter assets (Q12).
  static Future<Uint8List?> loadTextFontBytes() async {
    if (_cachedTextFont != null) return _cachedTextFont;
    _cachedTextFont = await _loadAsset('assets/fonts/Cairo-Regular.ttf');
    return _cachedTextFont;
  }

  static Future<Uint8List?> loadBoldFontBytes() async {
    if (_cachedBoldFont != null) return _cachedBoldFont;
    _cachedBoldFont = await _loadAsset('assets/fonts/Cairo-Bold.ttf');
    return _cachedBoldFont;
  }

  /// Reads the bundled KaTeX payload so the luxury export never loads a
  /// network resource (Q14) and can render math before the capture (Q15).
  static Future<KatexBundle?> loadKatexBundle() async {
    if (_cachedKatex != null) return _cachedKatex;
    try {
      final css = await rootBundle.loadString('assets/katex/katex.min.css');
      final js = await rootBundle.loadString('assets/katex/katex.min.js');
      final autoRender = await rootBundle.loadString(
        'assets/katex/auto-render.min.js',
      );
      final fonts = <String, String>{};
      for (final name in ResearchPdfTemplate.katexFontFiles) {
        final bytes = await _loadAsset('assets/katex/fonts/$name');
        if (bytes != null && bytes.isNotEmpty) {
          fonts[name] = base64Encode(bytes);
        }
      }
      _cachedKatex = KatexBundle(
        css: css,
        js: js,
        autoRender: autoRender,
        fonts: fonts,
      );
      return _cachedKatex;
    } on Object {
      return null;
    }
  }

  static Future<Uint8List?> _loadAsset(String path) async {
    try {
      final data = await rootBundle.load(path);
      return data.buffer.asUint8List();
    } on Object {
      return null;
    }
  }

  /// Loads the bundled Noto Sans Math font once so the PDF can embed it and
  /// render every mathematical glyph instead of a missing-glyph box.
  static Future<Uint8List?> loadMathFontBytes() async {
    if (_cachedMathFont != null) return _cachedMathFont;
    try {
      final data = await rootBundle.load(
        'assets/fonts/NotoSansMath-Regular.ttf',
      );
      _cachedMathFont = data.buffer.asUint8List();
      return _cachedMathFont;
    } on Object {
      return null;
    }
  }

  /// Detects whether the generated report body is predominantly English
  /// (`Latin / (Latin + Arabic) > 0.60`), ignoring the initial user prompt.
  static bool isEnglishReport(String markdown) {
    final latin = RegExp(r'[A-Za-z]').allMatches(markdown).length;
    final arabic = _arabicChars.allMatches(markdown).length;
    final total = latin + arabic;
    if (total == 0) return false;
    return (latin / total) > 0.60;
  }

  /// Resolves the document title. When the report body is English, extracts
  /// the first `# ` H1 heading (outside fenced code blocks) and strips any
  /// stray Arabic characters instead of falling back to an Arabic prompt title.
  static String resolveReportTitle(String fallbackTitle, String markdown) {
    final isEn = isEnglishReport(markdown);
    final strippedFallback = fallbackTitle
        .replaceFirst(
          RegExp(
            r'^(?:خطة البحث|Research Plan)\s*[:：]\s*',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    if (isEn) {
      final h1 = _firstTopLevelHeading(markdown);
      if (h1 != null) {
        final cleaned = h1
            .replaceAll(_arabicChars, '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (cleaned.length >= 3 &&
            cleaned.toLowerCase() != 'academic research report') {
          return sanitizeTextForPdf(cleaned);
        }
      }
      final fallbackClean = strippedFallback
          .replaceAll(_arabicChars, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (fallbackClean.isNotEmpty) return sanitizeTextForPdf(fallbackClean);
      // An Arabic-only topic still names the report better than the generic
      // placeholder: `topicSlug` keeps Arabic letters, so the file name follows
      // the research topic instead of `Academic_Research_Report_Luxury.pdf`.
      if (strippedFallback.isNotEmpty) {
        return sanitizeTextForPdf(strippedFallback);
      }
      return 'Academic Research Report';
    }
    final fallback = sanitizeTextForPdf(strippedFallback);
    final generic = fallback.trim().isEmpty ||
        fallback.trim().toLowerCase() == 'academic research report';
    if (!generic) return fallback;
    // A body that is not English still names itself: the first H1 is the
    // report title, and the generic placeholder is never a title.
    final h1 = _firstTopLevelHeading(markdown)?.trim() ?? '';
    if (h1.isNotEmpty && h1.toLowerCase() != 'academic research report') {
      return sanitizeTextForPdf(h1);
    }
    return fallback.trim().isEmpty ? 'Academic Research Report' : fallback;
  }

  /// A leading chapter number, Latin or Arabic-Indic, with or without a space
  /// after the separator (`1. Introduction`, `4.Results`, `٣. منهجية`).
  static final RegExp _leadingSectionNumber = RegExp(
    r'^\s*(?:Section|القسم|الفصل|الباب)?\s*'
    r'([0-9٠-٩۰-۹]+(?:[.٫][0-9٠-٩۰-۹]+)*)'
    r'(?:\s*[.)\-–—:]\s*|\s+)',
  );

  /// `2020` at the start of a title is a year, never a chapter number.
  static bool _isYearToken(String token) {
    final value = int.tryParse(token);
    return value != null && value >= 1900 && value <= 2100;
  }

  static final RegExp _subsectionHeadingNumber = RegExp(
    r'^(#{3,5}\s*)(\d+)((?:\.\d+)+)',
    multiLine: true,
  );

  static final RegExp _sectionReference = RegExp(
    r'\b(Section|القسم|الفصل|Subsection|subsection)\s+(\d+)((?:\.\d+)*)\b',
  );

  static int? _inferredSectionNumber(String body) {
    final match = _subsectionHeadingNumber.firstMatch(body);
    return int.tryParse(match?.group(2) ?? '');
  }

  static int? _leadingSectionNumberOf(String title) {
    final raw = _leadingSectionNumber.firstMatch(title)?.group(1) ?? '';
    return int.tryParse(raw.split('.').first);
  }

  static String _stripLeadingSectionNumber(String title) {
    // A writer that already numbered inside its own title ("1. 1. Problem
    // Formulation") must never produce "1. 1. ..." in the Table of Contents,
    // so every leading number is stripped, not just the first one.
    var result = title.trim();
    for (var pass = 0; pass < 4; pass++) {
      final stripped = result
          // A single character class instead of `(?:[…]+\\s*)+`: the nested
          // quantifier backtracked exponentially on a long bullet/emphasis run
          // and froze the exporter on large reports.
          .replaceFirst(RegExp(r'^[\s#*_`>•\-–—]+'), '')
          .trim();
      if (stripped.isNotEmpty && stripped != result) {
        result = stripped;
        continue;
      }
      final match = _leadingSectionNumber.firstMatch(result);
      if (match == null) break;
      if (_isYearToken(match.group(1) ?? '')) break;
      final rest = result.substring(match.end).trim();
      if (rest.isEmpty) break;
      result = rest;
    }
    return result;
  }

  /// The single label the Table of Contents and the body heading both print.
  /// `_stripLeadingSectionNumber` already unwraps `1. 1. Problem`, so the extra
  /// pass only catches the writers that number as `1 . Problem` or `1- Problem`.
  static String _tocLabel(String title) {
    final stripped = _stripLeadingSectionNumber(title);
    final again = stripped
        .replaceFirst(RegExp(r'^\s*[0-9٠-٩۰-۹]+\s*[.)\-–—:]\s*'), '')
        .trim();
    return again.isEmpty ? stripped : again;
  }

  /// Numbers the sub-headings of one chapter consistently (`4.1`, `4.2`, …)
  /// instead of leaving the writer's own `1.`, `2.` counters inside chapter 4.
  static String _numberSubheadings(String body, int chapterNumber) {
    if (chapterNumber <= 0) return body;
    final lines = body.replaceAll('\r\n', '\n').split('\n');
    final mask = _fenceMask(lines);
    final heading = RegExp(r'^(#{3,5})\s+(.+)$');
    final prefixed = RegExp('^$chapterNumber\\.(\\d+)(?![\\d])');
    final dotted = RegExp(r'^(\d{1,2})\.(\d+)(?![\d])\s*[.:\-–—]?\s*(.*)$');
    final bare = RegExp(r'^(\d{1,2})\s*[.)\-–—:]\s*(.+)$');
    var sequence = 0;
    for (var i = 0; i < lines.length; i++) {
      if (mask[i]) continue;
      final match = heading.firstMatch(lines[i].trimLeft());
      if (match == null) continue;
      final hashes = match.group(1)!;
      final title = match.group(2)!.trim();
      final already = prefixed.firstMatch(title);
      if (already != null) {
        sequence = int.tryParse(already.group(1)!) ?? sequence;
        continue;
      }
      final dottedMatch = dotted.firstMatch(title);
      if (dottedMatch != null) {
        sequence = int.tryParse(dottedMatch.group(2)!) ?? (sequence + 1);
        lines[i] =
            '$hashes $chapterNumber.$sequence ${dottedMatch.group(3)!.trim()}';
        continue;
      }
      final bareMatch = bare.firstMatch(title);
      if (bareMatch == null) continue;
      sequence++;
      lines[i] =
          '$hashes $chapterNumber.$sequence ${bareMatch.group(2)!.trim()}';
    }
    return lines.join('\n');
  }

  /// Rewrites stale subsection prefixes (`8.1`) and `Section 8` references to
  /// the final sequential number the section received after assembly.
  static String _renumberChapterBody(
    String body, {
    required int newNumber,
    required int? oldNumber,
    required Map<int, int> numbering,
  }) {
    var out = body;
    if (oldNumber != null && oldNumber != newNumber) {
      out = out.replaceAllMapped(_subsectionHeadingNumber, (match) {
        final number = int.tryParse(match.group(2) ?? '');
        return number == oldNumber
            ? '${match.group(1)}$newNumber${match.group(3)}'
            : match.group(0)!;
      });
    }
    return out.replaceAllMapped(_sectionReference, (match) {
      final number = int.tryParse(match.group(2) ?? '');
      final mapped = numbering[number];
      if (mapped == null || mapped == number) return match.group(0)!;
      return '${match.group(1)} $mapped${match.group(3)}';
    });
  }

  static String? _firstTopLevelHeading(String markdown) {
    final lines = markdown.replaceAll('\r\n', '\n').split('\n');
    final mask = _fenceMask(lines);
    for (var i = 0; i < lines.length; i++) {
      if (mask[i]) continue;
      final match = RegExp(r'^#\s+(.+)$').firstMatch(lines[i].trimLeft());
      if (match != null) {
        return match
            .group(1)!
            .replaceAll(RegExp(r'\*\*|__|`'), '')
            .replaceAll(
              RegExp(r'^Research Plan\s*[:：]\s*', caseSensitive: false),
              '',
            )
            .trim();
      }
    }
    return null;
  }

  /// Ensures the assembled markdown starts with a level-1 title so the PDF and
  /// Word cover pages never fall back to the generic "Academic Research
  /// Report". If an H1 already exists it is preserved untouched.
  static String ensureTitleHeading(String markdown, String title) {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) return markdown;
    if (_firstTopLevelHeading(markdown) != null) return markdown;
    final body = markdown.trimLeft();
    return '# $cleanTitle\n\n$body';
  }

  /// Estimates page count for display badges (~320 words per formatted A4 page).
  static int estimatePageCount(String markdown) {
    final words = markdown
        .split(RegExp(r'\s+'))
        .where((w) => w.trim().isNotEmpty)
        .length;
    if (words == 0) return 1;
    final bodyPages = (words / 320).ceil();
    return bodyPages + 2; // cover + table of contents
  }

  /// Extracts a concise 150–220 word executive abstract from the report body
  /// for quick reading inside the chat card without dumping the full paper.
  static String extractExecutiveAbstract(
    String markdown, {
    int maxWords = 200,
  }) {
    final cleaned = sanitizeTextForPdf(
      markdown
          .replaceAll(RegExp(r'```[\s\S]*?```'), ' ')
          .replaceAll(RegExp(r'\|[^\n]+\|'), ' '),
    );
    final lines = cleaned.split('\n');
    final paragraphs = <String>[];
    var inAbstract = false;
    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      if (RegExp(
        r'^#{1,4}\s*(?:.*abstract|.*ملخص)',
        caseSensitive: false,
      ).hasMatch(line)) {
        inAbstract = true;
        continue;
      }
      if (line.startsWith('#')) {
        if (inAbstract && paragraphs.isNotEmpty) break;
        continue;
      }
      if (line.startsWith('---') ||
          RegExp(r'^\[\d+\]\s').hasMatch(line) ||
          line.startsWith('>')) {
        continue;
      }
      paragraphs.add(line);
      final currentWords = paragraphs
          .join(' ')
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .length;
      if (currentWords >= maxWords) break;
    }
    final combined = paragraphs.join(' ').trim();
    if (combined.isEmpty) return '';
    final words = combined
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.length <= maxWords) return words.join(' ');
    return '${words.take(maxWords).join(' ')}…';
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

  /// Matches an opening fenced-code marker. Any leading whitespace is allowed
  /// so fences nested inside Markdown lists are still shielded.
  static final RegExp _fenceStart = RegExp(r'^\s*(`{3,}|~{3,})(.*)$');

  /// Returns a per-line mask that is `true` for every line belonging to a
  /// fenced code block (opening fence, body, and closing fence). This is the
  /// "Code-Fence Shield": a Python `#` comment must never be parsed as a
  /// heading. Supports ``` and ~~~ fences of arbitrary length.
  static List<bool> _fenceMask(List<String> lines) {
    final mask = List<bool>.filled(lines.length, false);
    String? fenceChar;
    var fenceLength = 0;
    for (var i = 0; i < lines.length; i++) {
      final match = _fenceStart.firstMatch(lines[i]);
      if (fenceChar == null) {
        if (match == null) continue;
        final marker = match.group(1)!;
        fenceChar = marker[0];
        fenceLength = marker.length;
        mask[i] = true;
        continue;
      }
      mask[i] = true;
      if (match == null) continue;
      final marker = match.group(1)!;
      final isClosing = match.group(2)!.trim().isEmpty;
      if (isClosing && marker[0] == fenceChar && marker.length >= fenceLength) {
        fenceChar = null;
        fenceLength = 0;
      }
    }
    _maskIndentedCode(lines, mask);
    _maskPythonCommentHeadings(lines, mask);
    return mask;
  }

  static final RegExp _pythonCommentLine = RegExp(r'^\s{0,3}#(?!#)\s*\S');

  static final RegExp _pythonCodeLine = RegExp(
    r'^\s*(?:import\s+\w|from\s+\w+\s+import\s|def\s+\w+\s*\(|class\s+\w+|'
    r'with\s+pm\.Model|@\w|pm\.\w|np\.\w|pytensor|RANDOM_SEED\s*=|print\()',
  );

  /// A lone `# Requirements: ...` comment at the head of an un-fenced Python
  /// dump looks exactly like a Markdown H1. It is shielded only when the next
  /// line is real code, so genuine `#` headings stay untouched.
  static void _maskPythonCommentHeadings(List<String> lines, List<bool> mask) {
    for (var i = 0; i + 1 < lines.length; i++) {
      if (mask[i] || !_pythonCommentLine.hasMatch(lines[i])) continue;
      if (_pythonCodeLine.hasMatch(lines[i + 1])) mask[i] = true;
    }
  }

  /// A line that belongs to an indented Python block: four spaces (or a tab)
  /// followed by a comment, an import, a definition or a statement. A nested
  /// Markdown list item never matches, so lists are not swallowed.
  static final RegExp _indentedCodeLine = RegExp(
    r'^(?: {4}|\t)\s*(?:#(?!\s*$)|import\s+\w|from\s+\w+\s+import\s|'
    r'def\s+\w+\s*\(|class\s+\w+|with\s+pm\.Model|for\s+\w+|if\s+|'
    r'elif\s+|else\s*:|return\b|while\s+|try\s*:|except\b|@\w+|'
    r'pm\.\w|np\.\w|pytensor)',
  );

  /// Extends the shield to indented code blocks. A block needs at least two
  /// consecutive code lines, so a single nested list item cannot be mistaken
  /// for code.
  static void _maskIndentedCode(List<String> lines, List<bool> mask) {
    var runStart = -1;
    for (var i = 0; i <= lines.length; i++) {
      final isCode =
          i < lines.length && !mask[i] && _indentedCodeLine.hasMatch(lines[i]);
      if (isCode) {
        if (runStart < 0) runStart = i;
        continue;
      }
      if (runStart >= 0 && i - runStart >= 2) {
        for (var j = runStart; j < i; j++) {
          mask[j] = true;
        }
      }
      runStart = -1;
    }
  }

  /// Blanks out every fenced code block while preserving character offsets and
  /// line breaks, so regex-based heading/reference detection can never match
  /// text that lives inside code.
  static String _maskFencedBlocks(String text) {
    final lines = text.split('\n');
    final mask = _fenceMask(lines);
    final buffer = StringBuffer();
    for (var i = 0; i < lines.length; i++) {
      if (i > 0) buffer.write('\n');
      buffer.write(mask[i] ? _blankLine(lines[i]) : lines[i]);
    }
    return buffer.toString();
  }

  /// Blanks a line while preserving its exact UTF-16 length (so offsets into
  /// the masked text stay aligned with the original).
  static String _blankLine(String line) {
    final buffer = StringBuffer();
    for (final rune in line.runes) {
      buffer.write(rune > 0xFFFF ? '  ' : ' ');
    }
    return buffer.toString();
  }

  /// Splits a long research document into chapters on level-1/2 headings so
  /// the document can start every chapter on a fresh page and build a clean
  /// Table of Contents. The "Code-Fence Shield" keeps every fenced code line
  /// (including `#` comments) out of both the chapter split and the TOC.
  static List<({String title, String body})> splitChapters(String markdown) {
    final normalized = markdown.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');
    final mask = _fenceMask(lines);
    _maskPythonCommentHeadings(lines, mask);
    _maskDependencyHeadings(lines, mask);
    final numbered = _hasNumberedHeadings(lines, mask);
    final chapters = <({String title, String body})>[];
    String? currentTitle;
    final currentBody = StringBuffer();
    final headingLine = RegExp(r'^#{1,2}\s+(.+)$');

    void flush() {
      final content = currentBody.toString().trim();
      currentBody.clear();
      if (content.isEmpty) return;
      final t = (currentTitle ?? '').trim();
      chapters.add((
        title: t.isEmpty
            ? (isEnglishReport(content) ? 'Introduction' : 'مقدمة')
            : t,
        body: content,
      ));
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (mask[i]) {
        currentBody.writeln(line);
        continue;
      }
      final match = headingLine.firstMatch(line.trimLeft());
      if (match != null) {
        final rawTitle = match
            .group(1)!
            .replaceAll(RegExp(r'\*\*|__|`'), '')
            .trim();
        // Once the document numbers its chapters, an unnumbered heading is an
        // in-chapter artefact (`# Requirements: pymc>=5.10…`), never a new
        // chapter: appending one produced a phantom chapter 11 and a blank
        // page. The document title, appendices, references and the TOC keep
        // their own headings.
        final isDocumentTitle =
            chapters.isEmpty && currentTitle == null && currentBody.isEmpty;
        final structural =
            !numbered ||
            isDocumentTitle ||
            _leadingSectionNumber.hasMatch(rawTitle) ||
            _isUnnumberedHeading(rawTitle);
        if (!structural) {
          currentBody.writeln(line);
          continue;
        }
        flush();
        currentTitle = rawTitle;
        continue;
      }
      currentBody.writeln(line);
    }
    flush();
    if (chapters.isEmpty) {
      final fallbackTitle = isEnglishReport(normalized) ? 'Content' : 'المحتوى';
      return [(title: fallbackTitle, body: normalized.trim())];
    }
    return chapters;
  }

  /// True when at least one heading carries a chapter number, Latin or
  /// Arabic-Indic (`## 4. Results`, `## التاسع`).
  static bool _hasNumberedHeadings(List<String> lines, List<bool> mask) {
    final heading = RegExp(r'^#{1,2}\s+(.+)$');
    for (var i = 0; i < lines.length; i++) {
      if (mask[i]) continue;
      final match = heading.firstMatch(lines[i].trimLeft());
      if (match == null) continue;
      final title = match.group(1)!.replaceAll(RegExp(r'\*\*|__|`'), '');
      if (_leadingSectionNumber.hasMatch(title.trim())) return true;
    }
    return false;
  }

  /// A heading that never takes a chapter number but still starts a section.
  static bool _isUnnumberedHeading(String title) {
    final clean = title.trim();
    return _isAppendixTitle(clean) ||
        _isTocTitle(clean) ||
        _referencesTitle.hasMatch(clean) ||
        RegExp(
          r'^[#*\s]*(?:Appendix|الملحق|ملحق|References|Bibliography|'
          r'Works\s+Cited|المصادر|المراجع|Abstract|Executive\s+Summary|'
          r'Keywords|Introduction|Preamble|Foreword|الملخص|المقدمة|تمهيد)\b',
          caseSensitive: false,
        ).hasMatch(clean);
  }

  /// Dependency/installation lines dumped by the writer look like Markdown H1
  /// headings (`# Requirements: pymc>=5.10`). They are code, never chapters.
  static final RegExp _dependencyHeading = RegExp(
    r'^#{1,2}\s*(?:Requirements?|Dependencies|Installation|Setup|'
    r'Imports?|Outputs?|Environment|Pip|المتطلبات|التثبيت|التبعيات|المخرجات)\b',
    caseSensitive: false,
  );

  static final RegExp _dependencySpecifier = RegExp(
    r'[><=~!]=|\bpip\s+install\b|\bconda\s+install\b|\bpython\s+-m\s+pip\b',
    caseSensitive: false,
  );

  static final RegExp _dependencyItem = RegExp(
    r'^\s*(?:[-*+]|\d+[.)])?\s*[A-Za-z][\w.\-]*\s*(?:[><=~!]=|$)',
  );

  static void _maskDependencyHeadings(List<String> lines, List<bool> mask) {
    for (var i = 0; i < lines.length; i++) {
      if (mask[i] || !_dependencyHeading.hasMatch(lines[i].trimLeft())) {
        continue;
      }
      final next = i + 1 < lines.length ? lines[i + 1] : '';
      if (_dependencySpecifier.hasMatch(lines[i]) ||
          _dependencyItem.hasMatch(next)) {
        mask[i] = true;
      }
    }
  }

  static const Set<String> _codeBlockLanguages = {
    'python',
    'py',
    'r',
    'stan',
    'sql',
    'dart',
    'js',
    'javascript',
    'ts',
    'typescript',
    'json',
    'yaml',
    'yml',
    'bash',
    'sh',
    'shell',
    'zsh',
    'c',
    'cpp',
    'java',
    'kotlin',
    'swift',
    'go',
    'rust',
    'html',
    'css',
    'xml',
    'matlab',
    'julia',
    'latex',
    'tex',
    'pseudocode',
    'algo',
    'chart',
    'svg-chart',
  };

  /// Cleans LaTeX math to readable Unicode outside programming code blocks,
  /// and also cleans ASCII diagram blocks (fenced blocks without a code
  /// language tag). Processes `\left` / `\right` BEFORE `\le` and `\top`
  /// BEFORE `\to`.
  static String sanitizeTextForPdf(String text) {
    final fencePattern = RegExp(r'```([^\n`]*)\n([\s\S]*?)```');
    final buffer = StringBuffer();
    var cursor = 0;
    for (final match in fencePattern.allMatches(text)) {
      if (match.start > cursor) {
        buffer.write(
          _sanitizeProseSegment(text.substring(cursor, match.start)),
        );
      }
      final rawLang = (match.group(1) ?? '').trim().toLowerCase();
      final body = (match.group(2) ?? '')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&amp;', '&');
      if (rawLang.isNotEmpty && _codeBlockLanguages.contains(rawLang)) {
        // Preserve programming code block content verbatim.
        buffer.write('```$rawLang\n$body```');
      } else {
        // Clean Unicode math symbols inside ASCII diagram blocks while
        // preserving line breaks and alignment spacing.
        final cleanedBody = _sanitizeMathSymbols(body);
        buffer.write('```$rawLang\n$cleanedBody```');
      }
      cursor = match.end;
    }
    if (cursor < text.length) {
      buffer.write(_sanitizeProseSegment(text.substring(cursor)));
    }
    return buffer.toString().trim();
  }

  /// Encodes `\frac{a}{b}` outside fenced code into a private-use marker that
  /// survives markdown-to-HTML conversion, so the template can render a
  /// stacked vertical fraction instead of `(a)/(b)`.
  static String _encodeFractions(String text) {
    final fence = RegExp(r'```[\s\S]*?```');
    final fraction = RegExp(r'\\[dt]?frac\{([^{}]+)\}\{([^{}]+)\}');
    final buffer = StringBuffer();
    var cursor = 0;
    void writeProse(String prose) {
      buffer.write(
        prose.replaceAllMapped(
          fraction,
          (m) => '\uE000FRAC\uE001${m.group(1)}\uE001${m.group(2)}\uE002',
        ),
      );
    }

    for (final match in fence.allMatches(text)) {
      writeProse(text.substring(cursor, match.start));
      buffer.write(match.group(0));
      cursor = match.end;
    }
    writeProse(text.substring(cursor));
    return buffer.toString();
  }

  static final RegExp _delimiterArtifact = RegExp(
    r'^[ \t]*(?:[-–—_=*]{2,}[ \t]*)?(?:end\s+of\s+(?:chapter|section|document|part)|نهاية\s+(?:الفصل|القسم|الوثيقة))[ \t]*(?:[-–—_=*]{2,})?[ \t]*$',
    caseSensitive: false,
    multiLine: true,
  );

  static String _sanitizeProseSegment(String text) {
    // Matrix environments become `[ a, b ; c, d ]` before any delimiter is
    // stripped, so a raw `pmatrix` artifact can never reach the PDF.
    var out = LatexCanonicalizer.normalizeMatrices(text);
    // `\begin{aligned}`/`\end{aligned}` blocks and stray `$` markers are
    // internal writer artefacts; the rows survive as `… ; …` prose.
    out = ResearchText.stripRawLatexEnvironments(out);
    out = ResearchText.stripExecutionDisclaimers(out)
        .replaceAll(_delimiterArtifact, '')
        .replaceAll('&quot;', '"')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ')
        // Normalize zero-width spaces and BOM
        .replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'[\u200B\u200C\u200D\uFEFF]'), '')
        // Convert matrix environments cleanly before stripping delimiters
        .replaceAll(RegExp(r'\\begin\{[bpvVB]?matrix\}'), '[')
        .replaceAll(RegExp(r'\\end\{[bpvVB]?matrix\}'), ']')
        .replaceAll(RegExp(r'\\begin\{cases\}'), '{')
        .replaceAll(RegExp(r'\\end\{cases\}'), '}')
        .replaceAll(
          RegExp(
            r'\\begin\{(?:align|aligned|alignedat|equation|gather|split|array)\*?\}',
          ),
          '',
        )
        .replaceAll(
          RegExp(
            r'\\end\{(?:align|aligned|alignedat|equation|gather|split|array)\*?\}',
          ),
          '',
        )
        // Strip raw LaTeX delimiters
        .replaceAll(r'$$', '')
        .replaceAll(r'\[', '')
        .replaceAll(r'\]', '')
        .replaceAll(r'\(', '')
        .replaceAll(r'\)', '')
        .replaceAll(r'$', '');
    // Normalize recurring Arabic typographic confusions that break the
    // Bayesian terminology (e.g. «ببيس» instead of «بايز»).
    out = out.replaceAll('ببيس', 'بايز').replaceAll('باييس', 'بايز');
    // A decomposed `e` + U+0301 is the same letter as `é` but has no glyph in
    // the export fonts, so `Lévy` used to print as `L vy`.
    out = ResearchText.composeLatinDiacritics(out);
    // Leaked prompt notes never reach the PDF/Word export.
    out = ResearchText.stripLeakedPromptNotes(out);
    return _sanitizeMathSymbols(out);
  }

  static final RegExp _fractionOrRoot = RegExp(
    r'\\(?:sqrt|frac|dfrac|tfrac)\b',
  );

  /// Expands `\frac{a}{b}` → `(a)/(b)` and `\sqrt{a}` / `\sqrt[n]{a}` →
  /// `√(a)` / `ⁿ√(a)` with balanced-brace arguments, so nested fractions and
  /// roots (`\sqrt{\frac{1}{T}\sum_{t}(y_t-\hat{y}_t)^2}`) render instead of
  /// leaving a `{(1)/(T)…}` residue.
  static String expandFractionsAndRoots(String text) {
    var out = text;
    for (var pass = 0; pass < 4; pass++) {
      final next = _expandFractionsAndRootsOnce(out);
      if (next == out) break;
      out = next;
    }
    return out;
  }

  static String _expandFractionsAndRootsOnce(String text) {
    final buffer = StringBuffer();
    var cursor = 0;
    var changed = false;
    for (final match in _fractionOrRoot.allMatches(text)) {
      if (match.start < cursor) continue;
      final command = match.group(0)!;
      var index = match.end;
      String root = '';
      if (command == r'\sqrt') {
        final open = _skipSpaces(text, index);
        if (open < text.length && text[open] == '[') {
          final close = text.indexOf(']', open);
          if (close < 0) continue;
          root = text.substring(open + 1, close).trim();
          index = close + 1;
        }
      }
      final first = _readBracedGroup(text, index);
      if (first == null) continue;
      buffer.write(text.substring(cursor, match.start));
      if (command == r'\sqrt') {
        buffer.write('$root√(${first.$1})');
        cursor = first.$2;
      } else {
        final second = _readBracedGroup(text, first.$2);
        if (second == null) {
          buffer.write(text.substring(match.start, first.$2));
          cursor = first.$2;
          continue;
        }
        buffer.write('(${first.$1})/(${second.$1})');
        cursor = second.$2;
      }
      changed = true;
    }
    if (!changed) return text;
    buffer.write(text.substring(cursor));
    return buffer.toString();
  }

  static const List<String> _subscriptDigitsMap = [
    '₀',
    '₁',
    '₂',
    '₃',
    '₄',
    '₅',
    '₆',
    '₇',
    '₈',
    '₉',
  ];

  /// `1` → `₁`, so a tensor mode survives as a real subscript.
  static String _subscriptDigits(String digits) => [
    for (final rune in digits.runes)
      if (rune >= 0x30 && rune <= 0x39)
        _subscriptDigitsMap[rune - 0x30]
      else
        String.fromCharCode(rune),
  ].join();

  static int _skipSpaces(String text, int start) {
    var index = start;
    while (index < text.length && (text[index] == ' ' || text[index] == '\t')) {
      index++;
    }
    return index;
  }

  /// Reads one balanced `{…}` group at [start]; returns its content and the
  /// index right after the closing brace.
  static (String, int)? _readBracedGroup(String text, int start) {
    final open = _skipSpaces(text, start);
    if (open >= text.length || text[open] != '{') return null;
    var depth = 0;
    for (var index = open; index < text.length; index++) {
      final char = text[index];
      if (char == '\\') {
        index++;
        continue;
      }
      if (char == '{') depth++;
      if (char == '}') {
        depth--;
        if (depth == 0) return (text.substring(open + 1, index), index + 1);
      }
    }
    return null;
  }

  static String _sanitizeMathSymbols(String text) {
    var out = text
        // Process \left and \right BEFORE \le / \ge so `<=ft(` never occurs!
        .replaceAll(r'\left', '')
        .replaceAll(r'\right', '')
        // Sizing delimiters \bigl(, \bigr), \Bigl(, \Bigr), \big(, \big), etc.
        .replaceAll(r'\Biggl', '')
        .replaceAll(r'\Biggr', '')
        .replaceAll(r'\biggl', '')
        .replaceAll(r'\biggr', '')
        .replaceAll(r'\Bigl', '')
        .replaceAll(r'\Bigr', '')
        .replaceAll(r'\bigl', '')
        .replaceAll(r'\bigr', '')
        .replaceAll(r'\Bigg', '')
        .replaceAll(r'\bigg', '')
        .replaceAll(r'\Big', '')
        .replaceAll(r'\big', '');

    // Convert \underbrace{A}_{B} or \underbrace{A}{B} -> A [B]
    out = out.replaceAllMapped(
      RegExp(r'\\underbrace\{([^{}]+)\}_?\{([^{}]+)\}'),
      (m) => '${m.group(1)} [${m.group(2)}]',
    );

    // Explicit operator macros
    out = out
        .replaceAll(r'\operatorname{diag}', 'diag')
        .replaceAll(r'\operatorname{Var}', 'Var')
        .replaceAll(r'\operatorname{Cov}', 'Cov');

    // Mathematical alphabets that have direct Unicode code points. These are
    // handled before the generic macro unwrapping and stay inside the Basic
    // Multilingual Plane: the PDF font stack has no glyph for the
    // supplementary-plane script letters, so they rendered as blank boxes and
    // took the `N` of a `~ N(0, Q)` law with them.
    out = out
        .replaceAll(r'\mathcal{N}', 'N')
        .replaceAll(r'\mathcal{O}', 'O')
        .replaceAll(r'\mathbb{R}', 'ℝ')
        // 𝔼 (U+1D53C) lives outside the Basic Multilingual Plane and has no
        // glyph in the embedded PDF fonts, so it printed as a blank box; the
        // ASCII `E` keeps `E[x]` readable.
        .replaceAll(r'\mathbb{E}', 'E')
        .replaceAll(r'\mathbb{P}', 'ℙ')
        .replaceAll(r'\mathbb{N}', 'ℕ')
        .replaceAll(r'\mathbb{Z}', 'ℤ');

    // Unwrap common LaTeX formatting macros to their inner text
    for (var pass = 0; pass < 2; pass++) {
      out = out.replaceAllMapped(
        RegExp(
          r'\\(?:mathbf|boldsymbol|mathrm|text|mathcal|mathbb|operatorname|widehat|widetilde|hat|tilde|bar|vec|overline|underline)\{([^{}]+)\}',
        ),
        (m) {
          final full = m.group(0) ?? '';
          final inner = m.group(1) ?? '';
          if (full.startsWith(r'\widehat{R}') || full.startsWith(r'\hat{R}')) {
            return 'R̂';
          }
          if (full.startsWith(r'\widehat{') || full.startsWith(r'\hat{')) {
            return '$inner\u0302';
          }
          if (full.startsWith(r'\widetilde{') || full.startsWith(r'\tilde{')) {
            return '$inner\u0303';
          }
          if (full.startsWith(r'\bar{')) return '$inner\u0304';
          if (full.startsWith(r'\overline{')) return '$inner\u0304';
          return inner;
        },
      );
    }

    // Convert \frac{a}{b} -> (a)/(b) and \sqrt[n]{a} / \sqrt{a} -> √(a).
    // A regex cannot match balanced braces, so a nested argument such as
    // \sqrt{\frac{1}{T}\sum…} is expanded by a brace-aware scanner instead of
    // leaving `{`/`}` residue in the PDF.
    out = expandFractionsAndRoots(out);

    // n-mode tensor products (`\times_1 X`, `\times_{2} G`) keep their mode as
    // a subscript digit instead of degrading to `×_1` or losing the mode.
    out = out.replaceAllMapped(
      RegExp(r'\\times_\{?([0-9]+)\}?'),
      (match) => '×${_subscriptDigits(match.group(1)!)}',
    );

    // Ordered replacement list: longer commands MUST precede shorter prefixes!
    const latexReplacements = <(String, String)>[
      // Greek letters (longer names first)
      (r'\varepsilon', 'ε'),
      (r'\vartheta', 'θ'),
      (r'\varphi', 'φ'),
      (r'\epsilon', 'ε'),
      (r'\lambda', 'λ'),
      (r'\Lambda', 'Λ'),
      (r'\alpha', 'α'),
      (r'\beta', 'β'),
      (r'\gamma', 'γ'),
      (r'\Gamma', 'Γ'),
      (r'\delta', 'δ'),
      (r'\Delta', 'Δ'),
      (r'\theta', 'θ'),
      (r'\Theta', 'Θ'),
      (r'\kappa', 'κ'),
      (r'\sigma', 'σ'),
      (r'\Sigma', 'Σ'),
      (r'\omega', 'ω'),
      (r'\Omega', 'Ω'),
      (r'\zeta', 'ζ'),
      (r'\eta', 'η'),
      (r'\tau', 'τ'),
      (r'\phi', 'φ'),
      (r'\Phi', 'Φ'),
      (r'\psi', 'ψ'),
      (r'\Psi', 'Ψ'),
      (r'\rho', 'ρ'),
      (r'\mu', 'μ'),
      (r'\nu', 'ν'),
      (r'\xi', 'ξ'),
      (r'\pi', 'π'),
      (r'\Pi', 'Π'),
      (r'\chi', 'χ'),
      // Elementary functions (longer names first)
      (r'\arcsin', 'arcsin'),
      (r'\arccos', 'arccos'),
      (r'\arctan', 'arctan'),
      (r'\sinh', 'sinh'),
      (r'\cosh', 'cosh'),
      (r'\tanh', 'tanh'),
      (r'\sin', 'sin'),
      (r'\cos', 'cos'),
      (r'\tan', 'tan'),
      // Transpose MUST precede \to so \top never turns into →p!
      (r'^\top', 'ᵀ'),
      (r'\top', 'ᵀ'),
      (r'^T', 'ᵀ'),
      // Relations & operators (longer commands first)
      (r'\notin', '∉'),
      (r'\subseteq', '⊆'),
      (r'\subset', '⊂'),
      (r'\supseteq', '⊇'),
      (r'\supset', '⊃'),
      (r'\approx', '≈'),
      (r'\equiv', '≡'),
      (r'\propto', '∝'),
      (r'\infty', '∞'),
      (r'\otimes', '⊗'),
      (r'\odot', '⊙'),
      (r'\oplus', '⊕'),
      (r'\partial', '∂'),
      (r'\nabla', '∇'),
      (r'\forall', '∀'),
      (r'\exists', '∃'),
      (r'\ldots', '…'),
      (r'\cdots', '⋯'),
      (r'\vdots', '⋮'),
      (r'\ddots', '⋱'),
      (r'\dots', '…'),
      (r'\lfloor', '⌊'),
      (r'\rfloor', '⌋'),
      (r'\lceil', '⌈'),
      (r'\rceil', '⌉'),
      (r'\cap', '∩'),
      (r'\cup', '∪'),
      (r'\quad', ' '),
      (r'\qquad', '  '),
      (r'\times', '×'),
      (r'\cdot', '·'),
      (r'\circ', '∘'),
      (r'\prod', '∏'),
      (r'\sum', '∑'),
      (r'\int', '∫'),
      (r'\leq', '≤'),
      (r'\geq', '≥'),
      (r'\neq', '≠'),
      (r'\ll', '≪'),
      (r'\gg', '≫'),
      (r'\le', '≤'),
      (r'\ge', '≥'),
      (r'\ne', '≠'),
      (r'\pm', '±'),
      (r'\mp', '∓'),
      (r'\in', '∈'),
      (r'\rightarrow', '→'),
      (r'\leftarrow', '←'),
      (r'\Rightarrow', '⇒'),
      (r'\Leftrightarrow', '⇔'),
      (r'\to', '→'),
      (r'\sim', '∼'),
      (r'\mid', '∣'),
      (r'\mathcal{O}', 'O'),
      (r'\hat{R}', 'R̂'),
      // Proof / math operators
      (r'\blacksquare', '■'),
      (r'\square', '□'),
      (r'\log', 'log'),
      (r'\ln', 'ln'),
      (r'\exp', 'exp'),
      (r'\argmax', 'argmax'),
      (r'\argmin', 'argmin'),
      (r'\det', 'det'),
      (r'\max', 'max'),
      (r'\min', 'min'),
      (r'\lim', 'lim'),
      // `\arg\min` used to collapse into `\argmin` and be deleted wholesale by
      // the safety net, losing the operator of every estimator definition.
      (r'\arg\min', 'arg min'),
      (r'\arg\max', 'arg max'),
      (r'\arg', 'arg'),
      (r'\Upsilon', 'Υ'),
      (r'\upsilon', 'υ'),
      (r'\ell', 'ℓ'),
      (r'\hbar', 'ℏ'),
    ];
    // Longest pattern first: `\subseteq` must never be swallowed by
    // `\subset`, and `\leq` must never become `<eq`.
    final ordered = latexReplacements.toList()
      ..sort((a, b) => b.$1.length.compareTo(a.$1.length));
    for (final (latex, unicode) in ordered) {
      out = out.replaceAll(latex, unicode);
    }
    // Final safety net: any remaining raw LaTeX command outside code blocks is
    // stripped so exported PDF/Word never shows `\foo` tokens.
    out = out.replaceAllMapped(
      RegExp(r'\\([A-Za-z]+)\s*'),
      (m) =>
          const {
            'blacksquare': '■',
            'square': '□',
            'log': 'log',
            'ln': 'ln',
            'exp': 'exp',
            'sum': '∑',
            'gamma': 'γ',
            'epsilon': 'ε',
            'times': '×',
          }[m.group(1)!] ??
          '',
    );
    // `\gamma^j,k,t` leaves a raw caret after the command replacement. Fold
    // comma-separated scripts into one readable exponent so no `^j,k,t`
    // fragment leaks into the PDF.
    out = out.replaceAllMapped(
      RegExp(
        r'([A-Za-z\u0370-\u03FF])\^([A-Za-z0-9\u0370-\u03FF]+(?:,[A-Za-z0-9\u0370-\u03FF]+)+)',
      ),
      (m) => '${m.group(1)}^(${m.group(2)})',
    );
    // Alignment markers and explicit LaTeX line breaks inside aligned/align
    // environments become clean visual line breaks after the delimiters are
    // stripped.
    out = out.replaceAll('&=', '=');
    out = out.replaceAll('\\\\', '<br/>');
    return out;
  }

  static final RegExp _referencesHeadingPattern = RegExp(
    r'^#{1,4}\s*(?:📚\s*)?(?:قائمة\s+)?(?:المصادر\s+والمراجع|'
    r'المراجع\s+والمصادر|المصادر|المراجع|References\s*&\s*Verified\s*Sources|'
    r'References|Bibliography|Works\s+Cited)[^\n]*$',
    caseSensitive: false,
    multiLine: true,
  );

  /// The real bibliography is the last references heading that is not
  /// followed by an appendix, so a model-written "## References" in the middle
  /// of the report can never swallow Appendices A–C.
  static RegExpMatch? _referencesHeading(String masked) {
    final appendixHeading = RegExp(
      r'^#{1,4}\s*(?:Appendix\s+[A-C]\b|الملحق\s+[أ-ج])',
      caseSensitive: false,
      multiLine: true,
    );
    for (final match
        in _referencesHeadingPattern.allMatches(masked).toList().reversed) {
      if (appendixHeading.hasMatch(masked.substring(match.start))) continue;
      return match;
    }
    return null;
  }

  static const Set<String> _lowQualityReferenceHosts = {
    'wikipedia.org',
    'wikimedia.org',
    'medium.com',
    'wordpress.com',
    'blogspot.com',
    'blogger.com',
    'quora.com',
    'reddit.com',
    'pinterest.com',
    'facebook.com',
    'twitter.com',
    'x.com',
    'linkedin.com',
    'youtube.com',
    'tiktok.com',
    'instagram.com',
    'geeksforgeeks.org',
    'wikihow.com',
  };

  /// Drops an entry only when it points at a known non-academic aggregator.
  /// Source language is never a reason to drop a curated source.
  static bool _isLowQualityReference(String entry) {
    final match = RegExp(r'https?://([^/\s)]+)').firstMatch(entry);
    if (match == null) return false;
    final host = match.group(1)!.toLowerCase();
    return _lowQualityReferenceHosts.any(
      (domain) => host == domain || host.endsWith('.$domain'),
    );
  }

  /// Cleans and normalizes the bibliography section inside Markdown before
  /// rendering HTML/PDF/Word. Entries are re-numbered from `[1]`, each URL is
  /// rendered once, and only known non-academic hosts are dropped (source
  /// language is never a filter). When the host filter would empty the list,
  /// every entry is kept.
  static String normalizeReferencesSection(
    String markdown, {
    required bool isEnglish,
  }) {
    final masked = _maskFencedBlocks(markdown);
    final match = _referencesHeading(masked);
    if (match == null) return markdown;

    final body = markdown
        .substring(0, match.start)
        .replaceFirst(RegExp(r'\n{0,2}-{3,}[ \t]*\n?$'), '')
        .trimRight();
    final rawRefs = markdown.substring(match.end).trim();
    if (rawRefs.isEmpty) return body;

    final entryBlocks = rawRefs
        .split(RegExp(r'\n{2,}'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    var curated = _parseReferenceEntries(
      entryBlocks,
      filterLowQuality: isEnglish,
    );
    if (curated.entries.isEmpty) {
      curated = _parseReferenceEntries(entryBlocks, filterLowQuality: false);
    }

    if (curated.entries.isEmpty) return body;
    final heading = isEnglish
        ? '## References & Verified Sources'
        : '## قائمة المصادر والمراجع الموثقة';
    final guardedBody = _guardCitationBounds(
      _remapCitations(body, curated.remap),
      curated.entries.length,
    );
    return '$guardedBody\n\n---\n\n$heading\n\n${curated.entries.join('\n\n')}';
  }

  /// Similarity above which two reference titles are the same publication.
  static const double referenceTitleSimilarityThreshold = 0.90;

  /// Splits the writer's reference block into final entries.
  ///
  /// One paper can arrive twice (OpenAlex and Tavily return the same DOI with
  /// different author formatting, a model reprints an entry with another
  /// capitalisation). Before the final `[N]` indices are assigned, an entry is
  /// merged into the canonical one when its normalized DOI matches or its
  /// normalized title is more than [referenceTitleSimilarityThreshold] similar;
  /// [remap] carries the surviving index of every original marker so the body
  /// citations can be rewritten by [_remapCitations].
  static ({List<String> entries, Map<int, int> remap}) _parseReferenceEntries(
    List<String> entryBlocks, {
    required bool filterLowQuality,
  }) {
    final entries = <String>[];
    final remap = <int, int>{};
    final byDoi = <String, int>{};
    final byUrl = <String, int>{};
    final titles = <int, String>{};
    var position = 0;

    for (final block in entryBlocks) {
      // Split single-line markdown list if multiple entries share one block
      final rawLines = block.split('\n');
      final normalizedLines = <String>[];
      for (final line in rawLines) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        normalizedLines.add(trimmed);
      }
      var joined = normalizedLines.join(' ').trim();
      if (joined.isEmpty) continue;
      position++;
      final marker = int.tryParse(
        RegExp(r'^\s*\[(\d{1,3})\]').firstMatch(joined)?.group(1) ?? '',
      );
      final originalNumber = marker ?? position;

      if (filterLowQuality && _isLowQualityReference(joined)) continue;

      // Strip leading numbering `[1]`, `- `, `1.`
      joined = joined
          .replaceFirst(RegExp(r'^(?:\[\d+\]|\d+[.)]|[-*•])\s*'), '')
          .trim();

      // Extract URL once
      String? url;
      final mdLinkMatch = RegExp(r'\[([^\]]*)\]\((https?://[^)\s]+)\)')
          .firstMatch(joined);
      if (mdLinkMatch != null) {
        url = ResearchText.decodeUrl(mdLinkMatch.group(2)!.trim());
        joined = joined
            .replaceAll(RegExp(r'\[([^\]]*)\]\(https?://[^)\s]+\)'), '')
            .trim();
      } else {
        final plainUrlMatch = RegExp(r'\(?(https?://[^\s)]+)\)?')
            .firstMatch(joined);
        if (plainUrlMatch != null) {
          url = ResearchText.decodeUrl(plainUrlMatch.group(1)!.trim());
          joined = joined
              .replaceAll(RegExp(r'\(?https?://[^\s)]+\)?'), '')
              .trim();
        }
      }

      joined = joined.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (joined.isEmpty && url == null) continue;

      final doi = referenceDoi(joined) ?? referenceDoi(url ?? '') ?? '';
      final title = referenceTitle(joined);

      // Merge into the canonical entry when the work is already listed.
      var canonical = doi.isEmpty ? null : byDoi[doi];
      canonical ??= url == null ? null : byUrl[url.toLowerCase()];
      if (canonical == null && title.isNotEmpty) {
        for (final entry in titles.entries) {
          if (ResearchText.titleSimilarity(entry.value, title) >
              referenceTitleSimilarityThreshold) {
            canonical = entry.key;
            break;
          }
        }
      }
      if (canonical != null) {
        remap[originalNumber] = canonical;
        continue;
      }

      final num = entries.length + 1;
      entries.add(url != null ? '[$num] $joined\n$url' : '[$num] $joined');
      remap[originalNumber] = num;
      if (doi.isNotEmpty) byDoi[doi] = num;
      if (url != null) byUrl[url.toLowerCase()] = num;
      if (title.isNotEmpty) titles[num] = title;
    }
    return (entries: entries, remap: remap);
  }

  /// Canonical DOI of a reference (`https://doi.org/10.1000/ABC` →
  /// `10.1000/abc`), or null when the entry carries none.
  @visibleForTesting
  static String? referenceDoi(String entry) => ResearchText.referenceDoi(entry);

  /// The publication title inside a reference entry, normalized for
  /// comparison.
  @visibleForTesting
  static String referenceTitle(String entry) =>
      ResearchText.referenceTitle(entry);

  /// Rewrites `[old]` markers to the index their reference survived under.
  /// Fenced code blocks and markdown links (`[1](https://…)`) are untouched.
  static String _remapCitations(String text, Map<int, int> remap) {
    if (remap.isEmpty) return text;
    final fence = RegExp(r'```[\s\S]*?```|~~~[\s\S]*?~~~');
    final buffer = StringBuffer();
    var cursor = 0;
    void rewrite(String prose) {
      buffer.write(
        prose.replaceAllMapped(RegExp(r'\[(\d{1,3})\](?!\()'), (m) {
          final old = int.tryParse(m.group(1)!);
          final next = old == null ? null : remap[old];
          return next == null ? m.group(0)! : '[$next]';
        }),
      );
    }

    for (final match in fence.allMatches(text)) {
      rewrite(text.substring(cursor, match.start));
      buffer.write(match.group(0));
      cursor = match.end;
    }
    rewrite(text.substring(cursor));
    return buffer.toString();
  }

  /// Removes any `[k]` citation whose index falls outside the pinned
  /// bibliography `[1]..[sourceCount]`, without touching fenced code blocks.
  /// This is the "Citation Bounds Guard": no body text may cite a reference
  /// number that does not exist in the final pinned list.
  static String _guardCitationBounds(String text, int sourceCount) {
    final fence = RegExp(r'```[\s\S]*?```|~~~[\s\S]*?~~~');
    final buffer = StringBuffer();
    var cursor = 0;
    void guard(String prose) {
      buffer.write(
        prose.replaceAllMapped(RegExp(r'\[(\d+)\](?!\()'), (m) {
          final value = int.tryParse(m.group(1)!);
          return value != null && value >= 1 && value <= sourceCount
              ? m.group(0)!
              : '';
        }),
      );
    }

    for (final match in fence.allMatches(text)) {
      guard(text.substring(cursor, match.start));
      buffer.write(match.group(0));
      cursor = match.end;
    }
    guard(text.substring(cursor));
    return buffer
        .toString()
        .replaceAllMapped(RegExp(r'[ \t]+([.,;:،؛])'), (m) => m.group(1)!)
        .trimRight();
  }

  /// Matches a bibliography chapter title exactly (after trimming) so the
  /// bibliography can be pinned as the final chapter without hijacking a
  /// content chapter that merely mentions «المصادر».
  static final RegExp _referencesTitle = RegExp(
    r'^\s*(?:📚\s*)?'
    r'(?:(?:قائمة\s+)?(?:المصادر\s+والمراجع(?:\s+الموثقة)?|'
    r'المراجع\s+والمصادر|المصادر|المراجع)(?:\s+الموثقة)?'
    r'|References(?:\s*(?:&|and)?\s*Verified\s+Sources)?|Bibliography|'
    r'Works\s+Cited)'
    r'\s*$',
    caseSensitive: false,
  );

  /// Appendix headings carry their own letter (Appendix A, الملحق أ) and must
  /// not receive a numeric chapter prefix in the TOC or the PDF body.
  static final RegExp _appendixTitle = RegExp(
    r'^\s*(?:Appendix\s+[A-Z]\b|الملحق\s+[أ-ي]\b)',
    caseSensitive: false,
  );

  /// A model-written table of contents is replaced by the canonical one the
  /// exporter generates, so it never numbers itself or repeats `1. 1. …`.
  static final RegExp _tocTitle = RegExp(
    r'^\s*(?:(?:Table\s+of\s+)?Contents|(?:فهرس|جدول|قائمة)\s+المحتويات)\s*$',
    caseSensitive: false,
  );

  static bool _isTocTitle(String title) => _tocTitle.hasMatch(title.trim());

  static bool _isAppendixTitle(String title) => _appendixTitle.hasMatch(title);

  /// Appendices, the bibliography and a model-written table of contents carry
  /// their own heading, so they never receive a numeric chapter prefix in the
  /// TOC or the PDF body.
  static bool _isUnnumberedTitle(String title) =>
      _isAppendixTitle(title) ||
      _isTocTitle(title) ||
      _referencesTitle.hasMatch(title);

  /// Pins the bibliography to the very end of the document, merging any
  /// duplicate reference chapters. Guarantees references never disappear from
  /// the last pages of the exported PDF.
  static void _pinReferencesLast(List<({String title, String body})> chapters) {
    if (chapters.length < 2) return;
    final indexes = <int>[
      for (var i = 0; i < chapters.length; i++)
        if (_referencesTitle.hasMatch(chapters[i].title)) i,
    ];
    if (indexes.isEmpty) return;
    if (indexes.length == 1 && indexes.first == chapters.length - 1) return;
    final pinned = (
      title: chapters[indexes.first].title,
      body: [
        for (final i in indexes)
          if (chapters[i].body.trim().isNotEmpty) chapters[i].body.trim(),
      ].join('\n\n'),
    );
    final rest = <({String title, String body})>[
      for (var i = 0; i < chapters.length; i++)
        if (!indexes.contains(i)) chapters[i],
    ];
    chapters
      ..clear()
      ..addAll(rest)
      ..add(pinned);
  }

  static String buildWordHtml(String title, String markdown) =>
      ResearchErrorRegistry.healUntilClean(
        ResearchErrorRegistry.enforceFigures(
          buildDocumentHtml(title, markdown, landscapeSlides: false),
          figures: PdfExporter.engineFigures,
        ).html,
        figures: PdfExporter.engineFigures,
      ).html;

  static final RegExp _figureMarkerInProse = RegExp(
    r'!\[[^\]]*\]\((?:fig_\d[^)\s]*\.png|data:image/[a-z+]+;base64,[^)\s]+)\)',
    caseSensitive: false,
  );

  /// The report is locked to Chapters 1–11 plus Appendices A/B and References.
  /// A phantom chapter produced by a code comment or an over-eager writer is
  /// folded into the last real chapter instead of becoming Chapter 12 and an
  /// extra blank page.
  static void _lockChapterStructure(
    List<({String title, String body})> chapters,
  ) {
    final kept = <({String title, String body})>[];
    final folded = <String>[];
    var numbered = 0;
    for (final chapter in chapters) {
      if (_isUnnumberedTitle(chapter.title)) {
        kept.add(chapter);
        continue;
      }
      numbered++;
      if (numbered <= ResearchErrorRegistry.lockedChapterCount) {
        kept.add(chapter);
        continue;
      }
      folded.add(
        '### ${_stripLeadingSectionNumber(chapter.title)}\n\n${chapter.body}',
      );
    }
    if (folded.isEmpty) return;
    var target = kept.length - 1;
    while (target >= 0 && _isUnnumberedTitle(kept[target].title)) {
      target--;
    }
    if (target < 0) return;
    kept[target] = (
      title: kept[target].title,
      body: '${kept[target].body.trimRight()}\n\n${folded.join('\n\n')}',
    );
    chapters
      ..clear()
      ..addAll(kept);
  }

  /// Engine 4 figures belong to Chapter 7 (results). A marker the writer left
  /// in the methods or the appendix is moved into the results chapter so the
  /// chart, its caption and the text that discusses it stay together.
  static void _pinFiguresToResultsChapter(
    List<({String title, String body})> chapters,
  ) {
    if (chapters.length < ResearchErrorRegistry.resultsChapterNumber) return;
    var target = -1;
    final numberedIndexes = <int>[];
    for (var i = 0; i < chapters.length; i++) {
      if (_isUnnumberedTitle(chapters[i].title)) continue;
      numberedIndexes.add(i);
    }
    for (final i in numberedIndexes) {
      final title = _stripLeadingSectionNumber(chapters[i].title).toLowerCase();
      if (title.contains('result') ||
          title.contains('experiment') ||
          title.contains('evaluation') ||
          title.contains('النتائج') ||
          title.contains('التجارب') ||
          title.contains('التقييم')) {
        target = i;
        break;
      }
    }
    if (target < 0) {
      final position = ResearchErrorRegistry.resultsChapterNumber - 1;
      if (position < numberedIndexes.length) target = numberedIndexes[position];
    }
    if (target < 0 || target == 0) return;
    final moved = <String>[];
    for (final i in numberedIndexes) {
      if (i == target) continue;
      final chapter = chapters[i];
      final lines = chapter.body.split('\n');
      final keptLines = <String>[];
      final removedHere = <String>[];
      for (final line in lines) {
        if (_figureMarkerInProse.hasMatch(line)) {
          removedHere.add(line.trim());
          continue;
        }
        keptLines.add(line);
      }
      if (removedHere.isEmpty) continue;
      moved.addAll(removedHere);
      chapters[i] = (
        title: chapter.title,
        body: keptLines.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim(),
      );
    }
    if (moved.isEmpty) return;
    chapters[target] = (
      title: chapters[target].title,
      body: '${chapters[target].body.trimRight()}\n\n${moved.join('\n\n')}',
    );
  }

  static final RegExp _notationContractHeading = RegExp(
    r'^#{2,5}\s*(?:Canonical\s+Notation|Notation\s*(?:&|and)\s*Dimensionality|'
    r'Symbol\s+Dictionary|عقد\s*الرموز|جدول\s*الرموز)',
    caseSensitive: false,
    unicode: true,
  );

  /// Header test of the locked contract table: a `Symbol`/`الرمز` column plus
  /// a shape/type column. The heading is optional, so a copy the writer emitted
  /// without its heading is still recognised as a duplicate.
  static bool _isNotationHeaderRow(String line) {
    if (!line.trimLeft().startsWith('|')) return false;
    final lower = line.toLowerCase();
    final hasSymbol = lower.contains('symbol') || lower.contains('الرمز');
    final hasShape =
        lower.contains('shape') ||
        lower.contains('dimension') ||
        lower.contains('math type') ||
        lower.contains('البعد') ||
        lower.contains('النوع');
    return hasSymbol && hasShape;
  }

  /// Keeps exactly one copy of the locked `ResearchIR` notation table (the
  /// first one, in Chapter 1) and drops later duplicates together with their
  /// heading, so the reader never sees the same contract twice.
  static String stripDuplicateNotationTables(String markdown) {
    final lines = markdown.replaceAll('\r\n', '\n').split('\n');
    final mask = _fenceMask(lines);
    final tables = <int>[
      for (var i = 0; i < lines.length; i++)
        if (!mask[i] && _isNotationHeaderRow(lines[i])) i,
    ];
    if (tables.length < 2) return markdown;
    final drop = List<bool>.filled(lines.length, false);
    for (final start in tables.skip(1)) {
      var end = start;
      for (var i = start; i < lines.length; i++) {
        if (!mask[i] && !lines[i].trimLeft().startsWith('|')) break;
        end = i;
      }
      var from = start;
      for (var j = start - 1; j >= 0; j--) {
        final trimmed = lines[j].trim();
        if (trimmed.isEmpty || _notationContractHeading.hasMatch(trimmed)) {
          from = j;
          continue;
        }
        break;
      }
      for (var i = from; i <= end; i++) {
        drop[i] = true;
      }
    }
    return [
      for (var i = 0; i < lines.length; i++)
        if (!drop[i]) lines[i],
    ].join('\n');
  }

  /// Unified HTML/CSS template shared by both PDF (`Printing.convertHtml`)
  /// and Word (`.doc`) exports.
  ///
  /// Every document passes through
  /// [ResearchErrorRegistry.enforceDocument], the automated enforcement of
  /// `docs/RESEARCH_ERRORS_AND_PREVENTION.md`, before it can become a file.
  static String buildDocumentHtml(
    String title,
    String markdown, {
    bool landscapeSlides = false,
    ResearchPdfStyle style = ResearchPdfStyle.standard,
    Map<String, String>? figures,
  }) {
    final html = _buildDocumentHtml(
      title,
      markdown,
      landscapeSlides: landscapeSlides,
      style: style,
      figures: figures,
    );
    return ResearchErrorRegistry.enforceDocument(
      html,
      figures: {...PdfExporter.engineFigures, ...?figures},
    ).html;
  }

  static String _buildDocumentHtml(
    String title,
    String markdown, {
    bool landscapeSlides = false,
    ResearchPdfStyle style = ResearchPdfStyle.standard,
    Map<String, String>? figures,
  }) {
    final isEn = isEnglishReport(markdown);
    final resolvedTitle = resolveReportTitle(title, markdown);
    // The published document never carries the internal audit appendix or any
    // AI/pipeline self-reference, whichever path produced the markdown.
    final publishable = PdfExporter.sanitizeForPublication(
      PdfExporter.resolveFigureMarkers(markdown, figures: figures),
      isEnglish: isEn,
    );
    final titled = ensureTitleHeading(publishable, resolvedTitle);
    // Un-fenced Python `#` comments would otherwise be parsed as chapters and
    // pollute the Table of Contents.
    final fenced = ResearchText.fenceUnfencedPython(titled);
    final cleanMarkdown = sanitizeTextForPdf(
      // Tables are repaired before the LaTeX `$` delimiters are stripped, so a
      // pipe that belongs to inline math (`|\delta|`) is still recognisable and
      // can be escaped inside its own cell.
      normalizeTables(
        normalizeReferencesSection(
          _encodeFractions(stripDuplicateNotationTables(fenced)),
          isEnglish: isEn,
        ),
      ),
    );
    final dir = isEn ? 'ltr' : 'rtl';
    final lang = isEn ? 'en' : 'ar';
    final align = isEn ? 'left' : 'right';
    final borderSide = isEn ? 'border-left' : 'border-right';
    final marginSide = isEn ? 'margin-left' : 'margin-right';
    final pageSize = landscapeSlides ? 'A4 landscape' : 'A4';

    if (landscapeSlides && containsSlides(cleanMarkdown)) {
      final slidesHtml = StringBuffer();
      for (final slide in splitSlides(cleanMarkdown)) {
        slidesHtml
          ..writeln('<section class="slide">')
          ..writeln('<h1>${_escapeHtml(slide.title)}</h1>')
          ..writeln(
            _postProcessHtml(_sanitizeHtml(_markdownToHtml(slide.body))),
          )
          ..writeln('</section>');
      }
      return _wrapHtmlDocument(
        lang: lang,
        dir: dir,
        align: align,
        borderSide: borderSide,
        marginSide: marginSide,
        pageSize: pageSize,
        title: resolvedTitle,
        isEn: isEn,
        bodyContent: slidesHtml.toString(),
        style: style,
      );
    }

    final chapters = splitChapters(cleanMarkdown);
    // The exporter always renders its own canonical Table of Contents, so a
    // model-written one is dropped instead of repeating (and double-numbering)
    // the chapter list inside the body.
    chapters.removeWhere((chapter) => _isTocTitle(chapter.title));
    _lockChapterStructure(chapters);
    _pinFiguresToResultsChapter(chapters);
    _pinReferencesLast(chapters);
    final numbering = <int, int>{};
    var chapterNumber = 0;
    for (final chapter in chapters) {
      if (_isUnnumberedTitle(chapter.title)) continue;
      chapterNumber++;
      final oldNumber =
          _leadingSectionNumberOf(chapter.title) ??
          _inferredSectionNumber(chapter.body);
      if (oldNumber != null) numbering[oldNumber] = chapterNumber;
    }
    final body = StringBuffer();
    chapterNumber = 0;
    for (final chapter in chapters) {
      final isUnnumbered = _isUnnumberedTitle(chapter.title);
      if (!isUnnumbered) chapterNumber++;
      final oldNumber =
          _leadingSectionNumberOf(chapter.title) ??
          _inferredSectionNumber(chapter.body);
      final cleanTitle = _tocLabel(chapter.title);
      final renumberedBody = isUnnumbered
          ? _renumberChapterBody(
              chapter.body,
              newNumber: chapterNumber,
              oldNumber: oldNumber,
              numbering: numbering,
            )
          : _numberSubheadings(
              _renumberChapterBody(
                chapter.body,
                newNumber: chapterNumber,
                oldNumber: oldNumber,
                numbering: numbering,
              ),
              chapterNumber,
            );
      body
        ..writeln('<div class="chapter-break"></div>')
        ..writeln(
          '<h2${isUnnumbered ? ' class="appendix-heading"' : ''}>'
          '${isUnnumbered ? _escapeHtml(cleanTitle) : '$chapterNumber. ${_escapeHtml(cleanTitle)}'}</h2>',
        )
        ..writeln(
          _postProcessHtml(_sanitizeHtml(_markdownToHtml(renumberedBody))),
        );
    }

    final contents = StringBuffer();
    if (chapters.length > 1) {
      contents
        ..writeln('<div class="toc-block">')
        ..writeln('<h1>${isEn ? 'Table of Contents' : 'فهرس المحتويات'}</h1>')
        ..writeln('<ol class="toc">');
      var tocNumber = 0;
      for (final chapter in chapters) {
        final isAppendix = _isAppendixTitle(chapter.title);
        final isUnnumbered = _isUnnumberedTitle(chapter.title);
        if (!isUnnumbered) tocNumber++;
        final cleanTitle = _tocLabel(chapter.title);
        contents.writeln(
          '<li${isAppendix ? ' class="appendix"' : (isUnnumbered ? ' class="unnumbered"' : '')} dir="auto">'
          '${isUnnumbered ? '' : '$tocNumber. '}${_escapeHtml(cleanTitle)}</li>',
        );
      }
      contents
        ..writeln('</ol>')
        ..writeln('</div>');
    }

    final cover =
        '''
<div class="cover">
  <div class="cover-card">
    <h1>${_escapeHtml(resolvedTitle)}</h1>
    <p class="subtitle">${isEn ? 'Prepared by Zakerly Research Engine' : 'بحث موثق من إعداد ذاكرلي'}</p>
    ${_coverCertificate(markdown, isEn: isEn)}
    <p class="date">${_formatDate(DateTime.now())}</p>
  </div>
</div>
''';

    return _wrapHtmlDocument(
      lang: lang,
      dir: dir,
      align: align,
      borderSide: borderSide,
      marginSide: marginSide,
      pageSize: pageSize,
      title: resolvedTitle,
      isEn: isEn,
      bodyContent: '$cover\n${contents.toString()}\n${body.toString()}',
      style: style,
    );
  }

  /// The evidence certificate line printed on the cover, taken from the
  /// certificate the experiments chapter already declares (F2). A document
  /// without a certificate prints nothing extra.
  static String _coverCertificate(String markdown, {required bool isEn}) {
    final level = ResearchQualityRules.declaredLevel(markdown);
    if (level == null) return '';
    return '<p class="evidence-level">'
        '${_escapeHtml(level.line(isEnglish: isEn))}</p>';
  }

  static String _wrapHtmlDocument({
    required String lang,
    required String dir,
    required String align,
    required String borderSide,
    required String marginSide,
    required String pageSize,
    required String title,
    required bool isEn,
    required String bodyContent,
    ResearchPdfStyle style = ResearchPdfStyle.standard,
  }) {
    final css = ResearchPdfTemplate.stylesheetFor(
      style,
      isEn: isEn,
      dir: dir,
      align: align,
      pageSize: pageSize,
    );
    // The luxury sheet adds KaTeX and shades theorem/hypothesis blocks; the
    // standard sheet keeps the classic monochrome academic typesetting.
    final headAssets = style.isLuxury
        ? ResearchPdfTemplate.luxuryHeadAssets()
        : '';
    final bodyClass = style.isLuxury
        ? ' class="${ResearchPdfTemplate.luxuryBodyClass}"'
        : ' class="standard"';
    // Q15: the readiness marker the capture gate waits for. The bootstrap below
    // renders synchronously, so the flag is honest by the time layout runs.
    final readiness = bodyContent.contains('class="math')
        ? ' data-math-ready="1"'
        : '';
    final styledBody = style.isLuxury
        ? _luxuryCallouts(bodyContent)
        : bodyContent;
    // Both sheets run the same synchronous readiness gate: the standard sheet
    // has no KaTeX, so the script only sets the flag the capture waits for.
    final tailScripts = bodyContent.contains('class="math')
        ? ResearchPdfTemplate.luxuryMathBootstrap()
        : '';
    return """<!doctype html>
<html lang="$lang" dir="$dir">
<head>
  <meta charset="utf-8">
  <meta name="ProgId" content="Word.Document">
  <meta name="Generator" content="${isEn ? 'Zakerly Research Engine' : 'ذاكرلي'}">
  <title>${_escapeHtml(title)}</title>$headAssets
  <style>
$css  </style>
</head>
<body$bodyClass$readiness>
$styledBody
</body>
$tailScripts
</html>""";
  }

  static final RegExp _blockquoteBlock = RegExp(
    r'<blockquote[^>]*>([\s\S]*?)</blockquote>',
  );

  static final RegExp _tagPattern = RegExp(r'<[^>]+>');

  /// Wraps quotes and theorem-like statements in the shaded luxury callouts.
  /// Only block-level `<blockquote>` blocks are rewritten, so inline markup and
  /// fenced code stay untouched.
  static String _luxuryCallouts(String html) {
    if (!html.contains('<blockquote')) return html;
    return html.replaceAllMapped(_blockquoteBlock, (match) {
      final inner = match.group(1) ?? '';
      final kind = _calloutKind(inner);
      final title = kind == null
          ? ''
          : '<span class="callout-title">'
                '${_escapeHtml(_calloutLabel(kind))}</span>';
      return '<div class="callout callout-${kind ?? 'note'}">$title$inner</div>';
    });
  }

  /// Classifies a quote by its leading word once the inline markup is gone; an
  /// ordinary quotation stays an unlabelled note.
  static String? _calloutKind(String inner) {
    final text = inner
        .replaceAll(_tagPattern, ' ')
        .replaceAll(RegExp(r'[*_#>`]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
    final word = text
        .split(RegExp(r'[^a-z\u0600-\u06FF]+'))
        .firstWhere((part) => part.isNotEmpty, orElse: () => '');
    return switch (word) {
      'theorem' ||
      'lemma' ||
      'proposition' ||
      'corollary' ||
      'axiom' ||
      'نظرية' ||
      'مبرهنة' ||
      'مقولة' ||
      'بديهية' => 'theorem',
      'hypothesis' || 'فرضية' => 'hypothesis',
      'definition' || 'تعريف' => 'definition',
      _ => null,
    };
  }

  static String _calloutLabel(String kind) => switch (kind) {
    'hypothesis' => 'Hypothesis',
    'definition' => 'Definition',
    _ => 'Theorem',
  };

  /// Placeholders for the math tokens that must reach the PDF unchanged.
  /// `∝` and the `N` of a `~ N(0, Q)` law are masked before parsing and
  /// restored after the post-process, so no cleaning pass can drop them.
  static const String _proportionalGuard = '\uE010PROP\uE011';
  static const String _normalLawGuard = '\uE010NORM\uE011';
  static final RegExp _normalLawPattern = RegExp(r'([~∼≈]\s*)N(?=\s*\()');

  static String _maskMathTokens(String markdown) => markdown
      .replaceAll('∝', _proportionalGuard)
      .replaceAllMapped(
        _normalLawPattern,
        (match) => '${match.group(1)!}$_normalLawGuard',
      );

  static String _unmaskMathTokens(String html) =>
      html.replaceAll(_proportionalGuard, '∝').replaceAll(_normalLawGuard, 'N');

  static String _markdownToHtml(String markdown) {
    // Preserve literal <br> / <br/> tags inside Markdown table cells before
    // the markdown parser escapes them.
    const brToken = 'ZAKERLY_BR_TOKEN';
    final preprocessed = _maskMathTokens(
      normalizeTables(
        markdown.replaceAll(
          RegExp(r'<br\s*/?>', caseSensitive: false),
          brToken,
        ),
      ),
    );
    final rawHtml = md.markdownToHtml(
      preprocessed,
      extensionSet: md.ExtensionSet.gitHubFlavored,
    );
    return rawHtml.replaceAll(brToken, '<br/>');
  }

  static final RegExp _tableDelimiterRow = RegExp(
    r'^\s*\|?\s*:?-{2,}:?\s*(?:\|\s*:?-{2,}:?\s*)*\|?\s*$',
  );

  static bool _looksLikeTableRow(String line) {
    final trimmed = line.trim();
    return trimmed.length > 1 && trimmed.contains('|');
  }

  /// Rewrites a conditional bar inside inline math (`$KL(\pi_0 | \pi_\delta)$`)
  /// into `\mid` so the pipe can never be read as a Markdown column separator.
  /// Fenced code is untouched.
  static String protectMathPipes(String markdown) {
    if (!markdown.contains(r'$')) return markdown;
    final lines = markdown.replaceAll('\r\n', '\n').split('\n');
    final fences = _fenceMask(lines);
    for (var i = 0; i < lines.length; i++) {
      if (fences[i] || !lines[i].contains(r'$')) continue;
      lines[i] = _protectPipesInLine(lines[i]);
    }
    return lines.join('\n');
  }

  static String _protectPipesInLine(String line) {
    final buffer = StringBuffer();
    var inMath = false;
    var index = 0;
    while (index < line.length) {
      final char = line[index];
      if (char == r'\' && index + 1 < line.length) {
        final next = line[index + 1];
        if (inMath && next == '|') {
          buffer.write(r'\mid');
          index += 2;
          continue;
        }
        buffer.write(char);
        buffer.write(next);
        index += 2;
        continue;
      }
      if (char == r'$') {
        inMath = !inMath;
        buffer.write(char);
        index++;
        continue;
      }
      if (char == '|' && inMath) {
        buffer.write(r'\mid');
        index++;
        continue;
      }
      buffer.write(char);
      index++;
    }
    return buffer.toString();
  }

  /// Repairs Markdown tables so GFM parses them into real `<table>` markup
  /// instead of raw pipe text or a code block:
  ///
  /// * a delimiter row whose column count differs from the header is rebuilt,
  ///   otherwise the whole table degrades to a paragraph of pipes;
  /// * pipes that belong to inline math (`|\delta|`) or escaped pipes are kept
  ///   inside their cell instead of splitting the row;
  /// * rows separated by a blank line are merged into one table;
  /// * a fenced block that only contains a table is un-fenced.
  static String normalizeTables(String markdown) {
    if (!markdown.contains('|')) return markdown;
    // `KL(\pi_0 | \pi_\delta)` must never shift a table's columns: every pipe
    // inside inline math becomes `\mid` before a row is split.
    final protected = protectMathPipes(markdown);
    if (!protected.contains('|')) return protected;
    final lines = protected.replaceAll('\r\n', '\n').split('\n');
    final fences = _fenceMask(lines);
    final out = <String>[];
    var i = 0;
    while (i < lines.length) {
      if (fences[i]) {
        if (_fenceStart.hasMatch(lines[i])) {
          var end = i + 1;
          while (end < lines.length && !_fenceStart.hasMatch(lines[end])) {
            end++;
          }
          final closed = end < lines.length;
          final bodyEnd = closed ? end : lines.length;
          final unwrapped = _unwrapFencedTable(lines.sublist(i + 1, bodyEnd));
          if (unwrapped != null) {
            out.addAll(unwrapped);
          } else {
            out.addAll(lines.sublist(i, closed ? end + 1 : lines.length));
          }
          i = closed ? end + 1 : lines.length;
          continue;
        }
        out.add(lines[i]);
        i++;
        continue;
      }
      if (_looksLikeTableRow(lines[i]) &&
          i + 1 < lines.length &&
          !fences[i + 1] &&
          _tableDelimiterRow.hasMatch(lines[i + 1])) {
        final block = <String>[lines[i], lines[i + 1]];
        var j = i + 2;
        while (j < lines.length && !fences[j]) {
          if (_looksLikeTableRow(lines[j])) {
            block.add(lines[j]);
            j++;
            continue;
          }
          if (lines[j].trim().isEmpty &&
              j + 1 < lines.length &&
              !fences[j + 1] &&
              _looksLikeTableRow(lines[j + 1])) {
            // A blank line followed by a new header + delimiter row starts a
            // second table; merging it into the first turned the second
            // delimiter row into a row of `---` cells and swallowed the
            // notation contract table.
            if (_startsNewTable(lines, fences, j + 1)) break;
            j++;
            continue;
          }
          break;
        }
        out.addAll(_rebuildTable(block));
        i = j;
        continue;
      }
      out.add(lines[i]);
      i++;
    }
    return out.join('\n');
  }

  /// True when the pipe line at [start] opens its own table, i.e. the next pipe
  /// line is a delimiter row.
  static bool _startsNewTable(
    List<String> lines,
    List<bool> fences,
    int start,
  ) {
    final next = start + 1;
    if (next >= lines.length || fences[next]) return false;
    return _tableDelimiterRow.hasMatch(lines[next]);
  }

  /// Rebuilds one table block with a consistent column count.
  static List<String> _rebuildTable(List<String> block) {
    if (block.length < 2) return block;
    // A delimiter row can only ever be the second line; anything deeper is a
    // leaked separator and would render as a row of `---` cells.
    if (block.length > 2) {
      block = [
        block[0],
        block[1],
        ...block.skip(2).where((line) => !_tableDelimiterRow.hasMatch(line)),
      ];
    }
    final header = _splitTableRow(block[0]);
    final delimiter = _splitTableRow(block[1]);
    var columns = header.length > delimiter.length
        ? header.length
        : delimiter.length;
    if (columns < 1) columns = 1;
    final rows = <String>[
      _formatTableRow(_fitCells(header, columns)),
      '| ${[for (var index = 0; index < columns; index++) _formatDelimiterCell(index < delimiter.length ? delimiter[index] : '---')].join(' | ')} |',
    ];
    for (final row in block.skip(2)) {
      if (row.trim().isEmpty) continue;
      rows.add(_formatTableRow(_fitCells(_splitTableRow(row), columns)));
    }
    return rows;
  }

  static String _formatDelimiterCell(String raw) {
    final cell = raw.trim();
    final left = cell.startsWith(':');
    final right = cell.endsWith(':');
    if (left && right) return ':---:';
    if (left) return ':---';
    if (right) return '---:';
    return '---';
  }

  static List<String> _fitCells(List<String> cells, int columns) {
    final fitted = <String>[
      for (var index = 0; index < columns; index++)
        index < cells.length ? cells[index] : '',
    ];
    if (cells.length > columns) {
      // Extra segments came from a pipe we could not attribute to a cell; keep
      // the text rather than dropping it.
      final extra = cells.skip(columns).where((c) => c.trim().isNotEmpty);
      if (extra.isNotEmpty) {
        fitted[columns - 1] = [
          fitted[columns - 1],
          ...extra,
        ].where((c) => c.trim().isNotEmpty).join(' / ');
      }
    }
    return fitted;
  }

  static String _formatTableRow(List<String> cells) =>
      '| '
      '${cells.map((cell) => cell.replaceAll(RegExp(r'(?<!\\)\|'), r'\|')).join(' | ')}'
      ' |';

  /// Splits one Markdown table row into raw cell contents. A pipe only acts as
  /// a separator when it is escaped nowhere, sits outside inline math or code
  /// and is separated by whitespace, so `$|\delta| < 0.1$` stays one cell.
  static List<String> _splitTableRow(String row) {
    var text = row.trim();
    if (text.startsWith('|')) text = text.substring(1);
    if (text.endsWith('|') && !text.endsWith(r'\|')) {
      text = text.substring(0, text.length - 1);
    }
    final cells = <String>[];
    final buffer = StringBuffer();
    var inDollar = false;
    var inCode = false;
    var index = 0;
    while (index < text.length) {
      final char = text[index];
      if (char == '\\' && index + 1 < text.length && text[index + 1] == '|') {
        buffer.write('|');
        index += 2;
        continue;
      }
      if (char == r'$' && !inCode) {
        inDollar = !inDollar;
        buffer.write(char);
        index++;
        continue;
      }
      if (char == '`' && !inDollar) {
        inCode = !inCode;
        buffer.write(char);
        index++;
        continue;
      }
      if (char == '|') {
        if (inDollar || inCode) {
          buffer.write(r'\|');
          index++;
          continue;
        }
        final cell = buffer.toString();
        final next = index + 1 < text.length ? text[index + 1] : '';
        final leftSpace = cell.isEmpty || cell.endsWith(' ');
        final rightSpace = next.isEmpty || next == ' ';
        if (leftSpace || rightSpace) {
          cells.add(cell.trim());
          buffer.clear();
          index++;
          continue;
        }
        buffer.write(r'\|');
        index++;
        continue;
      }
      buffer.write(char);
      index++;
    }
    cells.add(buffer.toString().trim());
    return cells;
  }

  static List<String>? _unwrapFencedTable(List<String> body) {
    final rows = [
      for (final line in body)
        if (line.trim().isNotEmpty) line,
    ];
    if (rows.length < 2) return null;
    if (!rows.every(_looksLikeTableRow)) return null;
    if (!_tableDelimiterRow.hasMatch(rows[1])) return null;
    return _rebuildTable(rows);
  }

  /// Adds `dir="auto"` to text blocks and table cells, forces `<pre>` to
  /// `dir="ltr"` with `white-space: pre-wrap`, renders inline SVG charts from
  /// structured `chart` blocks, and applies math typography (stacked
  /// fractions, sub/superscripts, Proposition/Theorem callout boxes).
  static String _postProcessHtml(String html) {
    var out = _replaceChartBlocks(html);
    for (final tag in ['p', 'li', 'td', 'th', 'blockquote']) {
      out = out.replaceAllMapped(
        RegExp('<$tag(\\s[^>]*)?>', caseSensitive: false),
        (m) {
          final attrs = m.group(1) ?? '';
          if (attrs.toLowerCase().contains('dir=')) return m.group(0)!;
          return '<$tag dir="auto"$attrs>';
        },
      );
    }
    out = out.replaceAllMapped(
      RegExp(r'<pre(\s[^>]*)?>', caseSensitive: false),
      (m) {
        final attrs = m.group(1) ?? '';
        if (attrs.toLowerCase().contains('dir=')) return m.group(0)!;
        return '<pre dir="ltr"$attrs>';
      },
    );
    out = _applyMathTypography(out);
    out = _wrapMathStatements(out);
    out = _markShortTables(out);
    out = _markCodeBlocks(out);
    return _unmaskMathTokens(out);
  }

  /// Keeps ASCII diagrams and short code blocks intact on a single PDF page.
  /// Blocks longer than 45 lines keep paginating normally.
  static String _markCodeBlocks(String html) => html.replaceAllMapped(
    RegExp(r'<pre\b[^>]*>[\s\S]*?</pre>', caseSensitive: false),
    (match) {
      final block = match.group(0)!;
      final text = block.replaceAll(RegExp(r'<[^>]+>'), '');
      if (text.split('\n').length > 45) return block;
      return '<div class="code-block">$block</div>';
    },
  );

  /// Short tables (up to 6 rows) must never be split across two PDF pages.
  /// Long tables keep `page-break-inside: auto` so they can paginate with the
  /// repeated header from `thead { display: table-header-group }`.
  static String _markShortTables(String html) => html.replaceAllMapped(
    RegExp(r'<table([^>]*)>([\s\S]*?)</table>', caseSensitive: false),
    (match) {
      final rows = RegExp(
        r'<tr\b',
        caseSensitive: false,
      ).allMatches(match.group(2) ?? '').length;
      if (rows == 0 || rows > 6) return match.group(0)!;
      return '<div class="short-table">${match.group(0)!}</div>';
    },
  );

  static final RegExp _chartBlock = RegExp(
    r'<pre[^>]*>\s*<code[^>]*class="[^"]*language-(?:chart|svg-chart)[^"]*"[^>]*>([\s\S]*?)</code>\s*</pre>',
    caseSensitive: false,
  );

  static String _replaceChartBlocks(String html) =>
      html.replaceAllMapped(_chartBlock, (match) {
        final svg = buildSvgChartFromJson(
          _decodeHtmlEntities(match.group(1) ?? ''),
        );
        return svg.isEmpty
            ? match.group(0)!
            : '<figure class="chart-figure">$svg</figure>';
      });

  /// Converts a structured JSON chart specification (bar or line) into a
  /// lightweight inline SVG. Returns an empty string for invalid input.
  static String buildSvgChartFromJson(String json) {
    try {
      final value = jsonDecode(json.trim());
      if (value is! Map) return '';
      return buildSvgChart(Map<String, dynamic>.from(value));
    } on Object {
      return '';
    }
  }

  /// Builds an inline SVG bar or line chart from a structured specification:
  /// `{"type":"bar|line","title":"...","labels":[...],"values":[...]}`.
  static String buildSvgChart(Map<String, dynamic> spec) {
    final type = (spec['type']?.toString() ?? 'bar').toLowerCase();
    final title = (spec['title']?.toString() ?? '').trim();
    final labels =
        (spec['labels'] as List?)?.map((item) => item.toString()).toList() ??
        const <String>[];
    final values =
        (spec['values'] as List?)
            ?.map((item) => num.tryParse(item.toString())?.toDouble())
            .whereType<double>()
            .toList() ??
        const <double>[];
    if (values.isEmpty) return '';
    final width = (spec['width'] as num?)?.toDouble() ?? 640;
    final height = (spec['height'] as num?)?.toDouble() ?? 320;
    const left = 62.0;
    const right = 22.0;
    const top = 46.0;
    const bottom = 54.0;
    final plotW = width - left - right;
    final plotH = height - top - bottom;
    final maxValue = values.reduce((a, b) => a > b ? a : b);
    final scaleMax = maxValue <= 0 ? 1.0 : maxValue * 1.15;
    double yOf(double value) => top + plotH - (value / scaleMax) * plotH;
    final n = values.length;
    final step = plotW / n;
    final buffer = StringBuffer()
      ..write(
        '<svg xmlns="http://www.w3.org/2000/svg" class="chart" '
        'viewBox="0 0 ${width.toStringAsFixed(0)} ${height.toStringAsFixed(0)}" '
        'width="${width.toStringAsFixed(0)}" height="${height.toStringAsFixed(0)}" '
        'role="img" aria-label="${_escapeHtml(title.isEmpty ? 'chart' : title)}">',
      );
    if (title.isNotEmpty) {
      buffer.write(
        '<text x="${(width / 2).toStringAsFixed(1)}" y="24" text-anchor="middle" '
        'font-size="15" font-weight="700" fill="#143252">${_escapeHtml(title)}</text>',
      );
    }
    // Gridlines and Y tick labels.
    for (var tick = 0; tick <= 4; tick++) {
      final value = scaleMax * tick / 4;
      final y = yOf(value);
      buffer.write(
        '<line x1="${left.toStringAsFixed(1)}" y1="${y.toStringAsFixed(1)}" '
        'x2="${(left + plotW).toStringAsFixed(1)}" y2="${y.toStringAsFixed(1)}" '
        'stroke="#e2e8f0" stroke-width="1"/>',
      );
      buffer.write(
        '<text x="${(left - 8).toStringAsFixed(1)}" y="${(y + 4).toStringAsFixed(1)}" '
        'text-anchor="end" font-size="10" fill="#64748b">'
        '${value.toStringAsFixed(value >= 10 ? 0 : 1)}</text>',
      );
    }
    // Axes.
    buffer
      ..write(
        '<line x1="${left.toStringAsFixed(1)}" y1="${top.toStringAsFixed(1)}" '
        'x2="${left.toStringAsFixed(1)}" y2="${(top + plotH).toStringAsFixed(1)}" '
        'stroke="#94a3b8" stroke-width="1.2"/>',
      )
      ..write(
        '<line x1="${left.toStringAsFixed(1)}" y1="${(top + plotH).toStringAsFixed(1)}" '
        'x2="${(left + plotW).toStringAsFixed(1)}" y2="${(top + plotH).toStringAsFixed(1)}" '
        'stroke="#94a3b8" stroke-width="1.2"/>',
      );
    if (type == 'line') {
      final points = <String>[];
      for (var i = 0; i < n; i++) {
        final cx = left + step * (i + 0.5);
        final cy = yOf(values[i]);
        points.add('${cx.toStringAsFixed(1)},${cy.toStringAsFixed(1)}');
      }
      buffer.write(
        '<polyline points="${points.join(' ')}" fill="none" '
        'stroke="#3b6ea5" stroke-width="2.4" stroke-linejoin="round"/>',
      );
      for (var i = 0; i < n; i++) {
        final cx = left + step * (i + 0.5);
        final cy = yOf(values[i]);
        buffer.write(
          '<circle cx="${cx.toStringAsFixed(1)}" cy="${cy.toStringAsFixed(1)}" '
          'r="3.4" fill="#3b6ea5"/>',
        );
      }
    } else {
      final barWidth = step * 0.62;
      for (var i = 0; i < n; i++) {
        final x = left + step * i + (step - barWidth) / 2;
        final y = yOf(values[i]);
        buffer.write(
          '<rect x="${x.toStringAsFixed(1)}" y="${y.toStringAsFixed(1)}" '
          'width="${barWidth.toStringAsFixed(1)}" '
          'height="${(top + plotH - y).toStringAsFixed(1)}" '
          'rx="2" fill="#3b6ea5"/>',
        );
      }
    }
    // Category labels.
    for (var i = 0; i < n; i++) {
      final label = i < labels.length ? labels[i] : '${i + 1}';
      final cx = left + step * (i + 0.5);
      buffer.write(
        '<text x="${cx.toStringAsFixed(1)}" y="${(top + plotH + 18).toStringAsFixed(1)}" '
        'text-anchor="middle" font-size="10" fill="#334155">'
        '${_escapeHtml(label.length > 12 ? '${label.substring(0, 11)}…' : label)}</text>',
      );
      buffer.write(
        '<text x="${cx.toStringAsFixed(1)}" y="${(yOf(values[i]) - 6).toStringAsFixed(1)}" '
        'text-anchor="middle" font-size="9.5" fill="#0f2942">'
        '${values[i].toStringAsFixed(values[i] >= 10 ? 0 : 1)}</text>',
      );
    }
    buffer.write('</svg>');
    return buffer.toString();
  }

  /// Applies stacked-fraction markers and clean sub/superscript HTML to text
  /// nodes only, leaving `<pre>` / `<code>` content byte-for-byte intact.
  static String _applyMathTypography(String html) {
    final tagPattern = RegExp(r'<[^>]+>');
    final buffer = StringBuffer();
    var cursor = 0;
    var skipDepth = 0;
    void writeSegment(String text) {
      buffer.write(skipDepth > 0 ? text : _transformMathText(text));
    }

    for (final match in tagPattern.allMatches(html)) {
      writeSegment(html.substring(cursor, match.start));
      final tag = match.group(0)!;
      buffer.write(tag);
      final lower = tag.toLowerCase();
      if (RegExp(r'<(pre|code)\b').hasMatch(lower)) {
        skipDepth++;
      } else if (RegExp(r'</(pre|code)>').hasMatch(lower)) {
        if (skipDepth > 0) skipDepth--;
      }
      cursor = match.end;
    }
    writeSegment(html.substring(cursor));
    return buffer.toString();
  }

  static String _transformMathText(String text) {
    var out = text.replaceAllMapped(
      RegExp('\uE000FRAC\uE001([^\uE001]*)\uE001([^\uE002]*)\uE002'),
      (m) =>
          '<span class="frac"><span class="num">${m.group(1)}</span>'
          '<span class="den">${m.group(2)}</span></span>',
    );
    out = _applyScripts(out);
    return _stripResidualMathMarkup(out);
  }

  static bool _isScriptBase(String ch) =>
      ch.isNotEmpty &&
      RegExp(r'[A-Za-z0-9\u0370-\u03FF)\]∑∏∫√∂∇′″]').hasMatch(ch);

  static bool _isWordChar(String ch) =>
      ch.isNotEmpty && RegExp(r'[A-Za-z0-9\u0370-\u03FF]').hasMatch(ch);

  /// Converts `x_{t,i}`, `σ^2_ε`, `R^d` and `∑_{s=1}^{S}` into `<sub>`/`<sup>`
  /// chains. A base character is followed through several scripts, so
  /// `σ^2_ε` yields both a superscript and a subscript instead of leaking the
  /// raw `_`, `^` and braces into the PDF.
  static String _applyScripts(String text) {
    final out = StringBuffer();
    var i = 0;
    while (i < text.length) {
      final ch = text[i];
      final base = i > 0 ? text[i - 1] : '';
      final beforeBase = i > 1 ? text[i - 2] : '';
      final isScript =
          (ch == '_' || ch == '^') &&
          _isScriptBase(base) &&
          (i < 2 || !_isWordChar(beforeBase));
      if (isScript) {
        final scripts = StringBuffer();
        var cursor = i;
        while (cursor < text.length &&
            (text[cursor] == '_' || text[cursor] == '^')) {
          final tag = text[cursor] == '_' ? 'sub' : 'sup';
          final group = _readScriptGroup(text, cursor + 1);
          if (group == null) break;
          var value = group.value;
          var groupEnd = group.end;
          // `γ^j,k,t` is a comma-separated multi-index; keep the whole index
          // inside one superscript instead of leaving `,k,t` in the prose.
          if (!value.contains(',')) {
            while (groupEnd < text.length && text[groupEnd] == ',') {
              final next = _readScriptGroup(text, groupEnd + 1);
              if (next == null || next.value.contains(',')) break;
              value = '$value,${next.value}';
              groupEnd = next.end;
            }
          }
          scripts.write('<$tag>$value</$tag>');
          cursor = groupEnd;
        }
        if (cursor > i) {
          out.write(scripts);
          i = cursor;
          continue;
        }
      }
      out.write(ch);
      i++;
    }
    return out.toString();
  }

  /// Reads one script argument: a balanced `{...}` group or a bare token of at
  /// most three characters (so `x^2` works but `snake_case` is left alone).
  static ({String value, int end})? _readScriptGroup(String text, int start) {
    if (start >= text.length) return null;
    if (text[start] == '{') {
      var depth = 0;
      for (var i = start; i < text.length; i++) {
        if (text[i] == '{') depth++;
        if (text[i] == '}') {
          depth--;
          if (depth == 0) {
            final value = text.substring(start + 1, i).trim();
            return value.isEmpty ? null : (value: value, end: i + 1);
          }
        }
      }
      return null;
    }
    final match = RegExp(
      r'^[A-Za-z0-9\u0370-\u03FF+\-]{1,3}(?![A-Za-z0-9\u0370-\u03FF])',
    ).firstMatch(text.substring(start));
    if (match == null) return null;
    return (value: match.group(0)!, end: start + match.end);
  }

  /// Last line of defence for prose text nodes: no `\command`, `_`, `^`, `{`
  /// or `}` may survive into the exported PDF.
  static String _stripResidualMathMarkup(String text) {
    var out = text
        .replaceAll(RegExp(r'\\(?:left|right)\b'), '')
        .replaceAll(RegExp(r'\\(?:,|;|:|!|quad|qquad)'), ' ')
        .replaceAll(RegExp(r'\\[A-Za-z]+'), '')
        // `replaceAll` writes the replacement verbatim; `$1` must be expanded
        // through `replaceAllMapped` or it reaches the page as a literal `$1`.
        .replaceAllMapped(RegExp(r'\\([{}%$&#_])'), (match) => match.group(1)!);
    out = out.replaceAll(RegExp(r'[{}]'), '');
    out = out.replaceAll(
      RegExp(r'(?<![A-Za-z0-9\u0370-\u03FF])[_^](?![A-Za-z0-9\u0370-\u03FF])'),
      '',
    );
    return out;
  }

  static final RegExp _mathStatementParagraph = RegExp(
    r'<p dir="auto">((?:\s|<[^>]+>)*(?:Proposition|Theorem|Lemma|Corollary|Definition|Proof|نظرية|مبرهنة|مقترح|ليما|تعريف|برهان)\b[\s\S]*?)</p>',
    caseSensitive: false,
  );

  static String _wrapMathStatements(String html) => html.replaceAllMapped(
    _mathStatementParagraph,
    (m) => '<div class="math-callout">${m.group(0)}</div>',
  );

  static String _decodeHtmlEntities(String value) => value
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&');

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

  static String _formatDate(DateTime date) =>
      '${date.year}/${date.month.toString().padLeft(2, '0')}/'
      '${date.day.toString().padLeft(2, '0')}';

  static String _escapeHtml(String value) => const HtmlEscape().convert(value);
}

/// Failure raised by the export pipeline. The background isolate cannot send
/// arbitrary exceptions back to the UI isolate, so the message is carried as
/// data and re-thrown here with a readable `toString()`.
class ResearchExportException implements Exception {
  ResearchExportException(this.message);

  final String message;

  @override
  String toString() => message;
}
