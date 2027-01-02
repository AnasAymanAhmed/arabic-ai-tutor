import '../models/research_pdf_style.dart';
import 'research_quality_rules.dart';

/// The institutional HTML + CSS template of the luxury PDF export.
///
/// Both stylesheets wrap the exact same body markup, so switching style never
/// changes the paper: only the typography, the callout boxes, the zebra-striped
/// comparison tables and the math rendering differ. The luxury sheet keeps
/// print-safe rules (`page-break-inside`, `page-break-before`) so
/// `Printing.convertHtml` paginates it like the standard sheet.
class ResearchPdfTemplate {
  ResearchPdfTemplate._();

  /// KaTeX version bundled under `assets/katex/` (Q14: the export never loads a
  /// network resource, so the library is inlined from the bundle).
  static const String katexVersion = '0.16.11';

  /// The inlined KaTeX payload, registered by the export service before the
  /// document is assembled. Empty when the bundle could not be read; the CSS
  /// math fallback then keeps every formula legible.
  static String katexCss = '';
  static String katexJs = '';
  static String katexAutoRenderJs = '';

  /// The woff2 faces `katex.min.css` references through `url(fonts/…)`. They
  /// ship under `assets/katex/fonts/` and are inlined as base64 `@font-face`
  /// sources, so `KaTeX_Main`, `KaTeX_Math` and `KaTeX_Size1..4` resolve with
  /// their real metrics instead of falling back to a substitute serif (Q35).
  static const List<String> katexFontFiles = [
    'KaTeX_AMS-Regular.woff2',
    'KaTeX_Caligraphic-Bold.woff2',
    'KaTeX_Caligraphic-Regular.woff2',
    'KaTeX_Fraktur-Bold.woff2',
    'KaTeX_Fraktur-Regular.woff2',
    'KaTeX_Main-Bold.woff2',
    'KaTeX_Main-BoldItalic.woff2',
    'KaTeX_Main-Italic.woff2',
    'KaTeX_Main-Regular.woff2',
    'KaTeX_Math-BoldItalic.woff2',
    'KaTeX_Math-Italic.woff2',
    'KaTeX_SansSerif-Bold.woff2',
    'KaTeX_SansSerif-Italic.woff2',
    'KaTeX_SansSerif-Regular.woff2',
    'KaTeX_Script-Regular.woff2',
    'KaTeX_Size1-Regular.woff2',
    'KaTeX_Size2-Regular.woff2',
    'KaTeX_Size3-Regular.woff2',
    'KaTeX_Size4-Regular.woff2',
    'KaTeX_Typewriter-Regular.woff2',
  ];

  static Map<String, String> katexFonts = const {};

  static void registerKatex({
    required String css,
    required String js,
    required String autoRender,
    Map<String, String> fonts = const {},
  }) {
    katexCss = css;
    katexJs = js;
    katexAutoRenderJs = autoRender;
    katexFonts = Map<String, String>.unmodifiable(fonts);
  }

  static bool get hasKatex =>
      katexJs.isNotEmpty && katexAutoRenderJs.isNotEmpty;

  /// Institutional palette: calm navy headers over slate text.
  static const String navy = '#1E3A8A';
  static const String slate = '#334155';

  /// The class that marks the luxury document in the exported HTML.
  static const String luxuryBodyClass = 'luxury';

  static String stylesheetFor(
    ResearchPdfStyle style, {
    required bool isEn,
    required String dir,
    required String align,
    required String pageSize,
  }) => style.isLuxury
      ? luxuryStylesheet(isEn: isEn, dir: dir, align: align, pageSize: pageSize)
      : standardStylesheet(
          isEn: isEn,
          dir: dir,
          align: align,
          pageSize: pageSize,
        );

  /// The leading families of every body, table and heading stack: the embedded
  /// family first when its bytes are registered, so the renderer never falls
  /// back to a device font (Q12/P12).
  static String _textStack() => ResearchQualityRules.hasTextFont
      ? "'$embeddedTextFamily', Cairo, 'Noto Sans', 'DejaVu Sans',"
      : "Cairo, 'Noto Sans', 'DejaVu Sans',";

  /// Classic monochrome academic typesetting.
  static String standardStylesheet({
    required bool isEn,
    required String dir,
    required String align,
    required String pageSize,
  }) {
    final textStack = _textStack();
    final borderSide = isEn ? 'border-left' : 'border-right';
    final marginSide = isEn ? 'margin-left' : 'margin-right';
    return '''
    @page { size: $pageSize; margin: 18mm 16mm; mso-page-orientation: ${pageSize.contains('landscape') ? 'landscape' : 'portrait'}; }
    body { direction: $dir; text-align: $align; font-family: $textStack 'Noto Sans Symbols 2', 'Segoe UI', 'Segoe UI Symbol', 'Arial Unicode MS', Arial, sans-serif; line-height: 1.75; font-size: 10.5pt; color: #1e293b; }
    .cover { text-align: center; padding-top: 2.4cm; page-break-after: auto; }
    .cover-card { border: 1.5pt solid #1e3a5f; border-radius: 10pt; padding: 28pt 24pt; margin: 0 auto; max-width: 85%; background: #f8fafc; }
    .cover h1 { font-size: 24pt; color: #143252; margin: 0 0 14pt 0; line-height: 1.35; }
    .cover .subtitle { color: #334155; font-size: 12pt; margin: 0 0 6pt 0; }
    .cover .date { color: #64748b; font-size: 10pt; margin: 0; }
    .chapter-break { page-break-before: always; }
    .slide { page-break-after: always; padding: 14pt; }
    h1, h2, h3, h4, h5, h6 { color: #143252; page-break-after: avoid; font-family: $textStack 'Segoe UI', Arial, sans-serif; }
    h2 { font-size: 15.5pt; border-bottom: 1pt solid #cbd5e1; padding-bottom: 4pt; margin-top: 4pt; }
    h3 { font-size: 12.5pt; margin-top: 12pt; }
    p, li, blockquote { unicode-bidi: plaintext; }
    table { border-collapse: collapse; width: 100%; direction: $dir; margin: 10pt 0; font-size: 9pt; page-break-inside: auto; font-family: $textStack 'Segoe UI', Arial, sans-serif; }
    table.short-table, .short-table { page-break-inside: avoid; }
    thead { display: table-header-group; }
    tr { page-break-inside: avoid; page-break-after: auto; }
    th, td { border: 0.75pt solid #94a3b8; padding: 6px 8px; vertical-align: top; }
    th { background: #e8eef5; font-weight: 700; color: #0f2942; }
    pre { font-family: Consolas, 'DejaVu Sans Mono', 'Noto Sans Mono', 'Courier New', monospace; direction: ltr; text-align: left; background: #f1f5f9; border: 0.75pt solid #cbd5e1; border-radius: 4pt; padding: 8pt 10pt; font-size: 8.5pt; line-height: 1.45; white-space: pre-wrap; word-break: break-word; overflow-wrap: anywhere; }
    code { font-family: Consolas, 'Courier New', monospace; direction: ltr; unicode-bidi: embed; background: #f1f5f9; padding: 1px 3px; border-radius: 2pt; font-size: 9pt; white-space: pre-wrap; }
    pre code { background: transparent; padding: 0; }
    .code-block { break-inside: avoid; page-break-inside: avoid; }
    .code-block pre { white-space: pre; overflow-x: hidden; font-size: 8.5pt; }
    blockquote { $borderSide: 3pt solid #3b6ea5; $marginSide: 0; padding: 6pt 12pt; color: #334155; background: #f8fafc; margin-top: 8pt; margin-bottom: 8pt; }
    a { color: #0b5cad; text-decoration: none; word-break: break-all; }
    .ref-url { word-break: break-all; overflow-wrap: anywhere; unicode-bidi: plaintext; }
    .math, .math-callout, .frac { font-family: 'NotoSansMath', 'Noto Sans Math', 'DejaVu Sans', serif; }
    /* Arabic or any other non-Latin run inside math keeps the text font. */
    .math .math-text, .frac .math-text, .katex .math-text { font-family: $textStack 'Segoe UI', Arial, sans-serif; }
    /* The canonical "N." prefix already lives in the item text, so the list
       marker is off and page 1 never prints a number twice. */
    ol.toc { list-style: none; list-style-type: none; margin: 0; padding: 0; }
    ol.toc li { margin-bottom: 6pt; font-size: 11pt; list-style: none; }
    ol.toc li.appendix { list-style: none; }
    ol.toc li.unnumbered { list-style: none; }
    /* Six or more columns: smaller type, no mid-word breaking (P2). */
    table.wide-table { font-size: 8.5pt; }
    table.wide-table th, table.wide-table td { font-size: 8.5pt; word-break: normal; overflow-wrap: break-word; }
    h2.appendix-heading { border-bottom-style: dashed; }
    .toc-block { margin-top: 18pt; page-break-inside: auto; }
    .toc-block h1 { page-break-after: avoid; }
    li { margin-bottom: 3pt; }
    sub, sup { font-size: 70%; line-height: 0; }
    .frac { display: inline-flex; flex-direction: column; vertical-align: middle; text-align: center; margin: 0 2px; }
    .frac .num { border-bottom: 1pt solid #1e293b; padding: 0 3px; line-height: 1.1; }
    .frac .den { padding: 0 3px; line-height: 1.1; }
    .math-callout { border: 1pt solid #3b6ea5; border-${isEn ? 'left' : 'right'}: 4pt solid #3b6ea5; background: #eef4fb; border-radius: 4pt; padding: 8pt 12pt; margin: 10pt 0; page-break-inside: avoid; }
    .math-callout p { margin: 0; }
    .chart-figure { margin: 12pt 0; text-align: center; page-break-inside: avoid; }
    .chart-figure img { max-width: 100%; height: auto; }
    .chart-figure figcaption { margin-top: 6pt; font-size: 9pt; color: #334155; font-style: italic; }
    svg.chart { display: inline-block; max-width: 100%; height: auto; }
    hr { border: 0; border-top: 0.75pt solid #cbd5e1; margin: 14pt 0; }
''';
  }

  /// The coloured journal layout: navy headers, shaded theorem/hypothesis
  /// callouts, zebra-striped comparison tables and KaTeX math.
  static String luxuryStylesheet({
    required bool isEn,
    required String dir,
    required String align,
    required String pageSize,
  }) {
    final textStack = _textStack();
    final accentSide = isEn ? 'left' : 'right';
    final marginSide = isEn ? 'margin-left' : 'margin-right';
    return '''
    @page { size: $pageSize; margin: 20mm 17mm 18mm 17mm; mso-page-orientation: ${pageSize.contains('landscape') ? 'landscape' : 'portrait'}; }
    body { direction: $dir; text-align: $align; font-family: $textStack 'Segoe UI', Arial, sans-serif; line-height: 1.8; font-size: 11pt; color: $slate; background: #ffffff; }
    .cover { text-align: center; padding: 1.6cm 0 0.6cm 0; page-break-after: auto; }
    .cover-card { border: 0; border-radius: 14pt; padding: 34pt 26pt; margin: 0 auto; max-width: 92%; color: #ffffff; background: linear-gradient(135deg, $navy 0%, #274a9c 62%, #3b6ea5 100%); box-shadow: 0 6pt 18pt rgba(30, 58, 138, 0.24); }
    .cover h1 { font-size: 25pt; color: #ffffff; margin: 0 0 16pt 0; line-height: 1.3; letter-spacing: 0.2pt; }
    .cover .subtitle { color: #dbeafe; font-size: 12.5pt; margin: 0 0 8pt 0; letter-spacing: 0.4pt; }
    .cover .date { color: #bfdbfe; font-size: 10pt; margin: 0; }
    .chapter-break { page-break-before: always; }
    .slide { page-break-after: always; padding: 16pt; }
    h1, h2, h3, h4, h5, h6 { color: $navy; page-break-after: avoid; font-family: $textStack 'Segoe UI', Arial, sans-serif; }
    h1 { font-size: 19pt; letter-spacing: 0.2pt; }
    h2 { font-size: 15.5pt; border-$accentSide: 5pt solid $navy; $marginSide: 0; padding: 2pt 0 4pt 10pt; margin-top: 14pt; background: linear-gradient(90deg, rgba(30, 58, 138, 0.07), rgba(255, 255, 255, 0)); }
    h3 { font-size: 12.5pt; color: #1e40af; margin-top: 13pt; }
    p, li, blockquote { unicode-bidi: plaintext; }
    table { border-collapse: collapse; width: 100%; direction: $dir; margin: 12pt 0; font-size: 9.5pt; page-break-inside: auto; font-family: $textStack 'Segoe UI', Arial, sans-serif; box-shadow: 0 1pt 4pt rgba(15, 23, 42, 0.08); }
    table.short-table, .short-table { page-break-inside: avoid; }
    thead { display: table-header-group; }
    tr { page-break-inside: avoid; page-break-after: auto; }
    th, td { border: 0.6pt solid #c7d2fe; padding: 7px 9px; vertical-align: top; }
    th { background: $navy; color: #ffffff; font-weight: 700; letter-spacing: 0.2pt; }
    tbody tr:nth-child(even) td { background: #f1f5f9; }
    tbody tr:nth-child(odd) td { background: #ffffff; }
    pre { font-family: Consolas, 'DejaVu Sans Mono', 'Courier New', monospace; direction: ltr; text-align: left; background: #0f172a; color: #e2e8f0; border-radius: 6pt; padding: 9pt 11pt; font-size: 8.5pt; line-height: 1.5; white-space: pre-wrap; word-break: break-word; overflow-wrap: anywhere; page-break-inside: avoid; }
    code { font-family: Consolas, 'Courier New', monospace; direction: ltr; unicode-bidi: embed; background: #eef2ff; color: #1e3a8a; padding: 1px 4px; border-radius: 3pt; font-size: 9pt; }
    pre code { background: transparent; color: inherit; padding: 0; }
    .code-block { break-inside: avoid; page-break-inside: avoid; }
    .code-block pre { white-space: pre; overflow-x: hidden; }
    blockquote, .callout { border-$accentSide: 4pt solid $navy; $marginSide: 0; padding: 8pt 12pt; color: #1e293b; background: #eef4fb; border-radius: 6pt; margin-top: 10pt; margin-bottom: 10pt; page-break-inside: avoid; }
    .callout-title { display: block; font-weight: 700; color: $navy; letter-spacing: 0.4pt; text-transform: uppercase; font-size: 9pt; margin-bottom: 4pt; }
    .callout-theorem { background: #eef2ff; border-$accentSide-color: $navy; }
    .callout-hypothesis { background: #ecfdf5; border-$accentSide-color: #047857; }
    .callout-definition { background: #fefce8; border-$accentSide-color: #a16207; }
    a { color: #1d4ed8; text-decoration: none; border-bottom: 0.5pt dotted #93c5fd; word-break: break-all; }
    .ref-url { word-break: break-all; overflow-wrap: anywhere; unicode-bidi: plaintext; }
    .math, .math-callout, .frac { font-family: 'NotoSansMath', 'Noto Sans Math', 'DejaVu Sans', serif; }
    /* The bundled KaTeX faces resolve (Q35), so the rendered math keeps its own
       metrics; the embedded families only catch a glyph KaTeX lacks. */
    .katex { font-family: KaTeX_Main, 'NotoSansMath', 'Noto Sans Math', 'DejaVu Sans', serif; }
    .math .math-text, .frac .math-text, .katex .math-text { font-family: $textStack 'Segoe UI', Arial, sans-serif; }
    .katex-display { margin: 10pt 0; page-break-inside: avoid; }
    /* No automatic marker on top of the canonical "N." prefix (E2). */
    ol.toc { list-style: none; list-style-type: none; margin: 0; padding: 0; }
    ol.toc li { margin-bottom: 7pt; font-size: 11pt; list-style: none; }
    ol.toc li.appendix { list-style: none; color: #1e40af; }
    ol.toc li.unnumbered { list-style: none; }
    /* Wide parameter/tensor tables keep readable headers instead of
       "Benchma-rk" / "Complexi-ty" (P2). */
    table.wide-table { font-size: 8.5pt; }
    table.wide-table th, table.wide-table td { font-size: 8.5pt; word-break: normal; overflow-wrap: break-word; }
    h2.appendix-heading { border-$accentSide-style: dashed; background: #f8fafc; }
    .toc-block { margin-top: 16pt; padding: 12pt 14pt; background: #f8fafc; border: 0.6pt solid #dbeafe; border-radius: 10pt; page-break-inside: auto; }
    .toc-block h1 { page-break-after: avoid; font-size: 15pt; }
    li { margin-bottom: 3.5pt; }
    sub, sup { font-size: 70%; line-height: 0; }
    .frac { display: inline-flex; flex-direction: column; vertical-align: middle; text-align: center; margin: 0 2px; }
    .frac .num { border-bottom: 1pt solid $navy; padding: 0 3px; line-height: 1.1; }
    .frac .den { padding: 0 3px; line-height: 1.1; }
    .math-callout { border: 0.8pt solid #c7d2fe; border-$accentSide: 4pt solid $navy; background: #eef2ff; border-radius: 8pt; padding: 10pt 14pt; margin: 12pt 0; page-break-inside: avoid; }
    .math-callout p { margin: 0; }
    .chart-figure { margin: 14pt 0; text-align: center; page-break-inside: avoid; padding: 8pt; border: 0.6pt solid #dbeafe; border-radius: 8pt; background: #f8fafc; }
    .chart-figure img { max-width: 100%; height: auto; }
    .chart-figure figcaption { margin-top: 7pt; font-size: 9pt; color: $navy; font-style: italic; letter-spacing: 0.2pt; }
    svg.chart { display: inline-block; max-width: 100%; height: auto; }
    hr { border: 0; border-top: 0.8pt solid #dbeafe; margin: 16pt 0; }
''';
  }

  /// Head additions of the luxury document: the bundled KaTeX stylesheet and
  /// its scripts, inlined so no network request is ever issued (Q14). Every
  /// `@font-face` the stylesheet declares is rewritten to a base64 woff2 source
  /// so `KaTeX_Main` and friends resolve with their real metrics; a face whose
  /// bytes are missing is dropped rather than shipped as a dangling `url()`
  /// (Q35).
  static String luxuryHeadAssets() {
    if (!hasKatex) return '';
    final buffer = StringBuffer();
    if (katexCss.isNotEmpty) {
      buffer.writeln('  <style>${katexCssWithEmbeddedFonts(katexCss)}</style>');
    }
    buffer.writeln('  <script>$katexJs</script>');
    buffer.writeln('  <script>$katexAutoRenderJs</script>');
    return buffer.toString();
  }

  static final RegExp _fontFaceBlock = RegExp(r'@font-face\s*\{[^}]*\}');
  static final RegExp _fontSrcDeclaration = RegExp(r'src\s*:[^;}]*');
  static final RegExp _fontSrcUrl = RegExp(
    "url\\(\\s*[\"']?fonts/([^)\"']+)[\"']?\\s*\\)",
  );

  /// Rewrites every `@font-face` of the bundled KaTeX stylesheet so its source
  /// is the base64 woff2 carried by the app: the renderer is an HTML engine and
  /// cannot load `fonts/…` from the Flutter bundle (Q35).
  ///
  /// A face whose bytes are missing is dropped: shipping the `url()` anyway is
  /// what silently substituted a device serif for `KaTeX_Main`.
  static String katexCssWithEmbeddedFonts(String css) {
    if (css.isEmpty) return css;
    return css.replaceAllMapped(_fontFaceBlock, (match) {
      final block = match.group(0)!;
      final url = _fontSrcUrl.firstMatch(block);
      final name = url?.group(1);
      final bytes = name == null ? null : katexFonts[name];
      if (name == null || bytes == null || bytes.isEmpty) return '';
      return block.replaceFirst(
        _fontSrcDeclaration,
        "src: url(data:font/woff2;base64,$bytes) format('woff2')",
      );
    });
  }

  /// Rendered at the end of `<body>`: renders `\(…\)`, `\[…\]` and `$$…$$`
  /// with KaTeX and sets the readiness flag the capture gate waits for.
  static String luxuryMathBootstrap() => r"""
<script>
(function () {
  function renderMath() {
    try {
      if (typeof renderMathInElement === 'function') {
        renderMathInElement(document.body, {
          delimiters: [
            {left: '$$', right: '$$', display: true},
            {left: '\\[', right: '\\]', display: true},
            {left: '\\(', right: '\\)', display: false}
          ],
          throwOnError: false,
          ignoredTags: ['script', 'noscript', 'style', 'textarea', 'pre', 'code']
        });
      }
    } catch (error) {
      /* the CSS math fallback keeps every formula legible */
    }
    document.documentElement.setAttribute('data-math-ready', '1');
  }
  // Synchronous on purpose: the capture gate only reads the flag after the
  // parser has finished, so the flag must never depend on a load event.
  renderMath();
})();
</script>""";
}
