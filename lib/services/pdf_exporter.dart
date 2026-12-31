import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/widgets.dart' as pw;

/// A decoded Python chart ready for the PDF export.
class PdfFigure {
  final int number;
  final String caption;
  final Uint8List bytes;
  final int width;
  final int height;

  const PdfFigure({
    required this.number,
    required this.caption,
    required this.bytes,
    required this.width,
    required this.height,
  });

  double get aspectRatio =>
      height <= 0 ? 16 / 9 : (width / height).clamp(0.4, 4.0);

  String get dataUri => 'data:image/png;base64,${base64Encode(bytes)}';
}

/// Decodes and embeds Engine 4's base64 Matplotlib figures into the PDF/Word
/// HTML with numbered academic captions.
class PdfExporter {
  PdfExporter._();

  static final RegExp _imageTag = RegExp(
    r'''<img\b[^>]*?src\s*=\s*["'](data:image/png;base64,([A-Za-z0-9+/=\s]+))["'][^>]*>''',
    caseSensitive: false,
  );

  static final RegExp _altAttribute = RegExp(
    r'''\balt\s*=\s*["']([^"']*)["']''',
    caseSensitive: false,
  );

  /// Decodes one base64 PNG through `pw.MemoryImage` and returns `null` when
  /// the payload is not a valid image.
  static PdfFigure? decode(
    String base64Png, {
    required int number,
    String? caption,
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
            ? 'Python simulation output'
            : caption!.trim(),
        bytes: bytes,
        width: width,
        height: height,
      );
    } on Object {
      return null;
    }
  }

  static String captionLabel(int number, {required bool isEnglish}) =>
      isEnglish ? 'Figure $number' : 'الشكل $number';

  /// Converts Markdown-produced `<img data:image/png;base64,…>` tags into
  /// `<figure>` blocks with numbered captions. Invalid payloads are dropped so
  /// the PDF never contains a broken image.
  static String embedFigures(String html, {required bool isEnglish}) {
    if (!html.contains('data:image/png;base64,')) return html;
    var number = 0;
    var output = html;
    for (final match in _imageTag.allMatches(html).toList()) {
      final dataUri = match.group(1) ?? '';
      final payload = match.group(2) ?? '';
      final alt = _altAttribute.firstMatch(match.group(0) ?? '');
      final altText = _decodeEntities(alt?.group(1) ?? '').trim();
      final figure = decode(payload, number: number + 1, caption: altText);
      if (figure == null) {
        output = output.replaceFirst(match.group(0)!, '');
        continue;
      }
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
  static String normalizeFigureParagraphs(String html) => html
      .replaceAll(
        RegExp(
          r'<p>\s*(<figure class="chart-figure">[\s\S]*?</figure>)\s*</p>',
        ),
        r'$1',
      )
      .replaceAll(
        RegExp(r'<p>\s*(<img\b[^>]*data:image/png;base64,[\s\S]*?>)\s*</p>'),
        r'$1',
      );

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
