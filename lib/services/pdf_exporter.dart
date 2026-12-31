import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

/// The publication figures of Engine 4, in caption order.
const List<String> engineFourFigureNames = [
  'fig_1_forecast_uncertainty.png',
  'fig_2_baseline_ablation_bench.png',
  'fig_3_calibration_residuals.png',
];

/// A decoded Python chart ready for the PDF export.
class PdfFigure {
  final int number;
  final String caption;
  final Uint8List bytes;
  final int width;
  final int height;

  /// The Engine 4 file name (`fig_1_forecast_uncertainty.png`), when known.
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
      case 'fig_1_forecast_uncertainty.png':
        return isEnglish
            ? 'Forecast with uncertainty (95% band, SEED = 42)'
            : 'التوقع مع نطاق عدم اليقين (95%، SEED = 42)';
      case 'fig_2_baseline_ablation_bench.png':
        return isEnglish
            ? 'Locked baselines vs ablation variants (test RMSE)'
            : 'النماذج المرجعية المقفلة مقابل متغيرات الاستئصال (RMSE)';
      case 'fig_3_calibration_residuals.png':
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
          '<img src="$dataUri" alt="${_escape(caption)}" '
          'style="width:100%;max-width:16cm;height:auto;" />'
          '<figcaption>$label: ${_escape(caption)}</figcaption>'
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
  static String injectMathFont(String html, {Uint8List? fontBytes}) {
    if (html.isEmpty) return html;
    final rule = mathFontFaceCss(fontBytes: fontBytes);
    final style = '<style>\n$rule\n</style>';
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

  static String _escape(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static String _decodeEntities(String value) => value
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>');
}
