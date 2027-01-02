import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

import '../constants/engine_figures.dart';
import 'verification_editor_service.dart';
import '../utils/html_text.dart';
import 'research_quality_rules.dart';

/// The publication figures of Engine 4, in caption order.
///
/// Forwarding alias kept for the existing call sites; the names live in
/// [EngineFigures].
const List<String> engineFourFigureNames = EngineFigures.publication;

/// A decoded Python chart ready for the PDF export.
class PdfFigure {
  final int number;
  final String caption;
  final Uint8List bytes;
  final int width;
  final int height;

  /// The Engine 4 file name ([EngineFigures.forecastUncertainty]), when known.
  final String name;

  const PdfFigure({
    required this.number,
    required this.caption,
    required this.bytes,
    required this.width,
    required this.height,
    this.name = '',
  });

  double get aspectRatio =>
      height <= 0 ? 16 / 9 : (width / height).clamp(0.4, 4.0);

  String get dataUri => 'data:image/png;base64,${base64Encode(bytes)}';

  PdfFigure copyWith({int? number, String? caption}) => PdfFigure(
    number: number ?? this.number,
    caption: caption ?? this.caption,
    bytes: bytes,
    width: width,
    height: height,
    name: name,
  );
}

/// Decodes and embeds Engine 4's base64 Matplotlib figures into the PDF/Word
/// HTML with numbered academic captions.
class PdfExporter {
  PdfExporter._();

  /// Figures captured by Engine 4 during the current run, keyed by file name.
  /// Report text keeps `![Caption](<figure name>)` markers, so
  /// the export resolves them back to the base64 PNG the sandbox produced.
  static Map<String, String> _engineFigures = const {};

  /// Publication-grade clean-up applied to every exported document: the
  /// internal audit appendix (`Appendix C`) and any AI self-reference or
  /// apologetic source-limitation disclaimer never reach the PDF or Word file.
  static String sanitizeForPublication(
    String markdown, {
    required bool isEnglish,
  }) => const VerificationEditorService().sanitizeForPublication(
    markdown,
    isEnglish: isEnglish,
  );

  static void registerEngineFigures(Map<String, String> figures) {
    _engineFigures = Map<String, String>.unmodifiable({
      for (final entry in figures.entries)
        if (entry.value.trim().isNotEmpty) entry.key: entry.value,
    });
  }

  static void clearEngineFigures() => _engineFigures = const {};

  static Map<String, String> get engineFigures => _engineFigures;

  /// Markdown images that must survive link/reference sanitisation: Engine 4's
  /// inline PNG buffers and its publication figure file names.
  static final RegExp _protectedImage = RegExp(
    r'!\[[^\]\n]{0,400}\]\(\s*'
    r'(?:data:image/[a-zA-Z0-9.+-]+;base64,[^)\s]+'
    r'|[^)\s]*fig_[0-9][^)\s]*\.png)\s*\)',
  );

  static final RegExp _figureFileNameImage = RegExp(
    r'!\[([^\]\n]{0,400})\]\(\s*([^)\s]*fig_[0-9][^)\s]*\.(?:png|jpe?g))\s*\)',
  );

  /// Replaces every protected image with an inert token so no link sanitiser
  /// can strip its payload, then [restoreImageMarkers] puts it back verbatim.
  static ({String text, List<String> images}) protectImageMarkers(String text) {
    final images = <String>[];
    final protected = text.replaceAllMapped(_protectedImage, (match) {
      images.add(match.group(0)!);
      return '\u0001IMG${images.length - 1}\u0001';
    });
    return (text: protected, images: images);
  }

  static String restoreImageMarkers(String text, List<String> images) {
    var result = text;
    for (var index = 0; index < images.length; index++) {
      result = result.replaceFirst('\u0001IMG$index\u0001', images[index]);
    }
    return result;
  }

  /// Rewrites `![Caption](fig_N.png)` markers into inline PNG data URIs using
  /// the figures Engine 4 captured for this run (or an explicit [figures] map).
  static String resolveFigureMarkers(
    String markdown, {
    Map<String, String>? figures,
  }) {
    final store = <String, String>{..._engineFigures, ...?figures};
    if (store.isEmpty) return markdown;
    return markdown.replaceAllMapped(_figureFileNameImage, (match) {
      final caption = match.group(1) ?? '';
      final name = match.group(2)!;
      final data = store[name];
      if (data == null || data.trim().isEmpty) return match.group(0)!;
      final mime = name.toLowerCase().endsWith('.jpg') ||
              name.toLowerCase().endsWith('.jpeg')
          ? 'image/jpeg'
          : 'image/png';
      final payload = data.replaceAll(RegExp(r'\s+'), '');
      return '![$caption](data:$mime;base64,$payload)';
    });
  }

  static final RegExp _imageTag = RegExp(
    r'''<img\b[^>]*?src\s*=\s*["'](data:image/png;base64,([^"']+))["'][^>]*>''',
    caseSensitive: false,
  );

  static final RegExp _altAttribute = RegExp(
    r'''\balt\s*=\s*["']([^"']*)["']''',
    caseSensitive: false,
  );

  static final RegExp _urlOrDoi = RegExp(
    r'(?:https?://[^\s<>"()]+|doi:\s*10\.\d{4,9}/[^\s<>"()]+|10\.\d{4,9}/[^\s<>"()]+)',
    caseSensitive: false,
  );

  /// Decodes one base64 PNG through `pw.MemoryImage` and returns `null` when
  /// the payload is not a valid image.
  static PdfFigure? decode(
    String base64Png, {
    required int number,
    String? caption,
    String name = '',
  }) {
    final clean = base64Png.replaceAll(RegExp(r'\s+'), '');
    if (clean.isEmpty) return null;
    try {
      final bytes = base64Decode(clean);
      final image = pw.MemoryImage(bytes);
      final width = image.width ?? 0;
      final height = image.height ?? 0;
      if (width <= 0 || height <= 0) return null;
      return PdfFigure(
        number: number,
        caption: (caption ?? '').trim().isEmpty
            ? figureCaption(name)
            : caption!.trim(),
        bytes: bytes,
        width: width,
        height: height,
        name: name,
      );
    } on Object {
      return null;
    }
  }

  /// Appends the figures Engine 4 captured to [sectionText] as resolvable
  /// markers (`![caption](<figure name>)`), right below the
  /// simulation code and its results, so both the standard and the luxury
  /// template embed the real PNGs. Markers the writer already emitted are kept
  /// as they are and never duplicated.
  static String attachFigureMarkers(
    String sectionText,
    Map<String, String> figures, {
    required bool isEnglish,
  }) {
    if (figures.isEmpty) return sectionText;
    final pending = [
      for (final name in engineFourFigureNames)
        if ((figures[name] ?? '').trim().isNotEmpty && !sectionText.contains(name))
          name,
    ];
    if (pending.isEmpty) return sectionText;
    final markers = [
      for (final name in pending)
        '![${figureCaption(name, isEnglish: isEnglish)}]($name)',
    ];
    return '${sectionText.trimRight()}\n\n${markers.join('\n\n')}\n';
  }

  /// Decodes every Engine 4 figure in canonical order (`fig_1`, `fig_2`,
  /// `fig_3`, then any extra chart sorted by name) and numbers them 1..N.
  static List<PdfFigure> decodeFigures(
    Map<String, String> figures, {
    String Function(String name)? captionFor,
  }) {
    final ordered = <MapEntry<String, String>>[];
    for (final name in engineFourFigureNames) {
      final data = figures[name];
      if (data != null && data.trim().isNotEmpty) {
        ordered.add(MapEntry(name, data));
      }
    }
    final rest = figures.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    for (final entry in rest) {
      if (ordered.any((candidate) => candidate.key == entry.key)) continue;
      if (entry.value.trim().isEmpty) continue;
      ordered.add(entry);
    }
    final decoded = <PdfFigure>[];
    for (final entry in ordered) {
      final figure = decode(
        entry.value,
        number: decoded.length + 1,
        caption: captionFor?.call(entry.key) ?? figureCaption(entry.key),
        name: entry.key,
      );
      if (figure == null) continue;
      decoded.add(figure);
    }
    return decoded;
  }

  static String captionLabel(int number, {required bool isEnglish}) =>
      isEnglish ? 'Figure $number' : 'الشكل $number';

  /// The publication caption of one Engine 4 figure file.
  static String figureCaption(String name, {bool isEnglish = true}) {
    switch (name) {
      case EngineFigures.forecastUncertainty:
        return isEnglish
            ? 'Forecast with uncertainty (95% band, SEED = 42)'
            : 'التوقع مع نطاق عدم اليقين (95%، SEED = 42)';
      case EngineFigures.baselineAblation:
        return isEnglish
            ? 'Locked baselines vs ablation variants (test RMSE)'
            : 'النماذج المرجعية المقفلة مقابل متغيرات الاستئصال (RMSE)';
      case EngineFigures.calibrationResiduals:
        return isEnglish
            ? 'Calibration and residuals of the proposed model'
            : 'المعايرة والبواقي للنموذج المقترح';
      default:
        return isEnglish
            ? 'Automatically executed simulation'
            : 'محاكاة منفذة آليًا';
    }
  }

  /// Converts Markdown-produced `<img data:image/png;base64,…>` tags into
  /// `<figure>` blocks with numbered captions. Invalid payloads are dropped and
  /// a repeated payload is embedded once, so the PDF never contains a broken or
  /// duplicated image.
  static String embedFigures(String html, {required bool isEnglish}) {
    if (!html.contains('data:image/png;base64,')) return html;
    var number = 0;
    var output = html;
    final seen = <String>{};
    for (final match in _imageTag.allMatches(html).toList()) {
      final dataUri = match.group(1) ?? '';
      final payload = match.group(2) ?? '';
      final clean = payload.replaceAll(RegExp(r'\s+'), '');
      if (seen.contains(clean)) {
        output = output.replaceFirst(match.group(0)!, '');
        continue;
      }
      final alt = _altAttribute.firstMatch(match.group(0) ?? '');
      final altText = _decodeEntities(alt?.group(1) ?? '').trim();
      final figure = decode(
        payload,
        number: number + 1,
        caption: altText,
      );
      if (figure == null) {
        output = output.replaceFirst(match.group(0)!, '');
        continue;
      }
      seen.add(clean);
      number = figure.number;
      final label = captionLabel(figure.number, isEnglish: isEnglish);
      final caption = altText.isEmpty
          ? (isEnglish
                ? 'Automatically executed simulation'
                : 'محاكاة منفذة آليًا')
          : altText;
      final block =
          '<figure class="chart-figure">'
          '<img src="$dataUri" alt="${escapeHtmlText(caption)}" '
          'style="width:100%;max-width:16cm;height:auto;" />'
          '<figcaption>$label: ${escapeHtmlText(caption)}</figcaption>'
          '</figure>';
      output = output.replaceFirst(match.group(0)!, block);
    }
    return output;
  }

  /// Replaces a bare paragraph that only wraps a chart image with a figure
  /// block (Markdown emits `<p><img …></p>`).
  static String normalizeFigureParagraphs(String html) {
    final figures = RegExp(
      r'<p>\s*(<figure class="chart-figure">[\s\S]*?</figure>)\s*</p>',
    );
    final images = RegExp(
      r'<p>\s*(<img\b[^>]*data:image/png;base64,[\s\S]*?>)\s*</p>',
    );
    return html
        .replaceAllMapped(figures, (match) => match.group(1)!)
        .replaceAllMapped(images, (match) => match.group(1)!);
  }

  // ----------------------------------------------------- math typesetting --

  /// `@font-face` rule that embeds the bundled Noto Sans Math font, so every
  /// mathematical glyph (`α`, `σ`, `∑`, `∇`, `ℝ`) renders in the PDF instead
  /// of falling back to a missing system font.
  static String mathFontFaceCss({
    Uint8List? fontBytes,
    String family = 'NotoSansMath',
  }) {
    if (fontBytes == null || fontBytes.isEmpty) {
      return "font-family: 'Noto Sans Math', 'NotoSansMath', "
          "'DejaVu Sans', serif;";
    }
    final encoded = base64Encode(fontBytes);
    return '@font-face { font-family: \'$family\'; '
        "src: url(data:font/ttf;base64,$encoded) format('truetype'); "
        'font-display: swap; }';
  }

  /// Injects the math font rule into the document head (and makes it the first
  /// family of the body stack).
  static String injectMathFont(String html, {Uint8List? fontBytes}) =>
      injectEmbeddedFonts(html, mathFontBytes: fontBytes);

  /// Embeds the text, bold and math fonts as base64 `@font-face` rules (Q12).
  /// The HTML engine the PDF renders with cannot see Flutter assets, so an
  /// unembedded family silently falls back to a device font — disconnected
  /// Arabic letters, tofu boxes and lost accents.
  static String injectEmbeddedFonts(
    String html, {
    Uint8List? textFontBytes,
    Uint8List? boldFontBytes,
    Uint8List? mathFontBytes,
  }) {
    if (html.isEmpty) return html;
    ResearchQualityRules.registerFontBytes(
      text: textFontBytes,
      bold: boldFontBytes,
      math: mathFontBytes,
    );
    final rules = StringBuffer();
    final embedded = ResearchQualityRules.fontFaceCss();
    if (embedded.isNotEmpty) {
      rules.writeln(embedded);
    } else {
      rules.writeln(mathFontFaceCss(fontBytes: mathFontBytes));
    }
    final style = '<style>\n$rules</style>';
    if (html.contains('</head>')) {
      return html.replaceFirst('</head>', '  $style\n</head>');
    }
    return '$style\n$html';
  }

  // -------------------------------------------------------- references wrap --

  /// Enables soft wrapping on long DOIs/URLs in the References section by
  /// wrapping every bare link in `<span class="ref-url">` (text nodes only, so
  /// `href`/`src` attributes are never touched).
  static String softWrapReferences(String html) {
    if (html.isEmpty || html.contains('class="ref-url"')) return html;
    final buffer = StringBuffer();
    var last = 0;
    for (final tag in RegExp(r'<[^>]*>').allMatches(html)) {
      buffer.write(_wrapUrls(html.substring(last, tag.start)));
      buffer.write(tag.group(0));
      last = tag.end;
    }
    buffer.write(_wrapUrls(html.substring(last)));
    return buffer.toString();
  }

  static String _wrapUrls(String text) {
    if (text.isEmpty) return text;
    return text.replaceAllMapped(
      _urlOrDoi,
      (match) => '<span class="ref-url">${match.group(0)}</span>',
    );
  }

  // Kept local: unlike decodeHtmlEntities it has no &apos;/&nbsp; and
  // decodes &amp; first, which the figure captions rely on.
  static String _decodeEntities(String value) => value
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');
}
