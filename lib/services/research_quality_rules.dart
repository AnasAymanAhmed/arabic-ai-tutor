/// Rules Q1–Q34 of `docs/RESEARCH_ERRORS_AND_PREVENTION.md`.
///
/// Every rule is either a deterministic repair or a BLOCK: a BLOCK has no
/// rewrite, the violation is recorded for the developer and the document is
/// never silently "fixed" into something else. Text repairs always skip
/// `<pre>`, `<code>`, `<style>` and `<script>`.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/evidence_level.dart';
import '../utils/html_text.dart';
import 'research_character_audit.dart';

/// One entry of the Q rule catalogue.
typedef QualityRule = ({String id, String title, bool blocks});

/// A claim phrase and the evidence level it needs to be printed.
typedef ClaimPhrase = ({String pattern, EvidenceLevel requires, String repair});

const List<QualityRule> qualityRules = [
  (id: 'Q1', title: 'Unrendered inline math', blocks: false),
  (id: 'Q2', title: 'Unrendered LaTeX delimiters', blocks: false),
  (id: 'Q3', title: 'Raw LaTeX commands in prose', blocks: false),
  (id: 'Q4', title: 'Unbalanced LaTeX delimiters', blocks: false),
  (id: 'Q5', title: 'Double-escaped entities', blocks: false),
  (id: 'Q6', title: 'Mojibake text', blocks: false),
  (id: 'Q7', title: 'Leaked Markdown markers', blocks: false),
  (id: 'Q8', title: 'Punctuation glyph absent from the font', blocks: false),
  (id: 'Q9', title: 'Unicode minus and dashes in numbers', blocks: false),
  (id: 'Q10', title: 'Invisible characters', blocks: false),
  (id: 'Q11', title: 'Missing glyph coverage', blocks: false),
  (id: 'Q12', title: 'Body font not embedded', blocks: true),
  (id: 'Q13', title: 'Math span without the math font', blocks: false),
  (id: 'Q14', title: 'Network resource in the export', blocks: true),
  (id: 'Q15', title: 'Math not rendered before capture', blocks: true),
  (id: 'Q16', title: 'Code block overflow', blocks: false),
  (id: 'Q17', title: 'Unbreakable long token', blocks: false),
  (id: 'Q18', title: 'Table row width mismatch', blocks: false),
  (id: 'Q19', title: 'Block content inside a table cell', blocks: false),
  (id: 'Q20', title: 'Table without a repeating header', blocks: false),
  (id: 'Q21', title: 'Orphan heading', blocks: false),
  (id: 'Q22', title: 'Figure separated from its caption', blocks: false),
  (id: 'Q23', title: 'Placeholder tokens', blocks: true),
  (id: 'Q24', title: 'Null and NaN statistics', blocks: true),
  (id: 'Q25', title: 'Number formatting', blocks: true),
  (id: 'Q26', title: 'Duplicate consecutive paragraphs', blocks: false),
  (id: 'Q27', title: 'Repeated sentence inside one paragraph', blocks: false),
  (id: 'Q28', title: 'Heading hierarchy jump', blocks: false),
  (id: 'Q29', title: 'TOC mismatch', blocks: false),
  (id: 'Q30', title: 'Reference numbering', blocks: false),
  (id: 'Q31', title: 'Truncated sentence at a chapter end', blocks: true),
  (id: 'Q32', title: 'Leaked HTML tags as text', blocks: false),
  (id: 'Q33', title: 'Duplicate title in the body', blocks: false),
  (id: 'Q34', title: 'Export metadata', blocks: true),
  (id: 'Q35', title: 'Font resource does not resolve', blocks: true),
  (id: 'Q36', title: 'Table with a header row and no data rows', blocks: false),
  (id: 'Q37', title: 'Internal engine label in the export', blocks: false),
  (id: 'Q38', title: 'Claim exceeds the evidence certificate', blocks: true),
];

/// The embedded text family the export declares for the body.
const String embeddedTextFamily = 'ZakerlyText';

/// The embedded math family.
const String embeddedMathFamily = 'NotoSansMath';

abstract final class ResearchQualityRules {
  static List<FontCoverage> _coverage = const [];
  static Map<String, String> _katexFonts = const {};
  static Uint8List? _textFont;
  static Uint8List? _boldFont;
  static Uint8List? _mathFont;

  /// The bundled fonts the character audit checks against.
  static List<FontCoverage> get coverage => _coverage;

  static void registerCoverage(List<FontCoverage> coverage) =>
      _coverage = List<FontCoverage>.unmodifiable(coverage);

  /// Font bytes available to the Q12 repair (the export service registers the
  /// bundled TTFs before the document is assembled).
  static void registerFontBytes({
    Uint8List? text,
    Uint8List? bold,
    Uint8List? math,
  }) {
    _textFont = text ?? _textFont;
    _boldFont = bold ?? _boldFont;
    _mathFont = math ?? _mathFont;
  }

  static void clearFontBytes() {
    _textFont = null;
    _boldFont = null;
    _mathFont = null;
    _katexFonts = const {};
  }

  /// The bundled KaTeX faces (base64 woff2 by file name) the Q35 repair inlines.
  static void registerKatexFonts(Map<String, String> fonts) =>
      _katexFonts = Map<String, String>.unmodifiable(fonts);

  /// `@font-face` block for the embedded families, empty when the bytes are
  /// missing (the Q12 audit then reports a blocking violation).
  static String fontFaceCss() {
    final buffer = StringBuffer();
    void add(String family, Uint8List? bytes, int weight) {
      if (bytes == null || bytes.isEmpty) return;
      buffer.write(
        "@font-face { font-family: '$family'; font-weight: $weight; "
        "src: url(data:font/ttf;base64,${base64Encode(bytes)}) "
        "format('truetype'); font-display: block; }\n",
      );
    }

    add(embeddedTextFamily, _textFont, 400);
    add(embeddedTextFamily, _boldFont, 700);
    add(embeddedMathFamily, _mathFont, 400);
    return buffer.toString();
  }

  static bool get hasTextFont => _textFont != null && _textFont!.isNotEmpty;

  // ------------------------------------------------------------------ repair --

  /// Applies every deterministic Q repair, in catalogue order.
  static String repair(String html) {
    if (html.isEmpty) return html;
    var output = html;
    output = _injectFontFaces(output); // Q12
    output = _inlineFontResources(output); // Q35
    output = _fixMojibake(output); // Q6
    output = _unescapeDoubleEntities(output); // Q5
    output = _decodeLeakedTags(output); // Q32
    output = _renderMathDelimiters(output); // Q1, Q2
    output = _wrapNonLatinInMath(output); // Q13
    output = _dropRawLatex(output); // Q3
    output = _balanceDelimiters(output); // Q4
    output = _stripMarkdownMarkers(output); // Q7
    output = _normaliseCharacters(output); // Q8, Q9, Q10, Q11
    output = _repairMathFont(output); // Q13
    output = _guardCodeOverflow(output); // Q16
    output = _wrapLongTokens(output); // Q17
    output = _repairTableRows(output); // Q18, Q19, Q20
    output = _dropEmptyTables(output); // Q36
    output = _dropEmptyListItems(output); // stray `2.` numbering shell
    output = _dropEngineLabels(output); // Q37
    output = _softenClaims(output); // Q38
    output = _guardOrphanHeadings(output); // Q21
    output = _captionFigures(output); // Q22
    output = _normaliseNumbers(output); // Q25
    output = _dropDuplicateParagraphs(output); // Q26, Q27
    output = _rebaseHeadings(output); // Q28
    output = _rebuildToc(output); // Q29
    output = _renumberReferences(output); // Q30
    output = _dropDuplicateTitle(output); // Q33
    output = _ensureMetadata(output); // Q34
    return output;
  }

  /// Reports every Q violation that survived the repair pass.
  /// Drops the text inside `<pre>`, `<code>`, `<style>` and `<script>` while
  /// keeping every tag, so a text rule can never match CSS or code.
  static String _maskVerbatim(String html) => html.replaceAll(
    RegExp(
      r'<(pre|code|style|script)\b[^>]*>[\s\S]*?</\1\s*>',
      caseSensitive: false,
    ),
    ' ',
  );

  static void audit(
    String html,
    void Function(String ruleId, String detail) fail,
  ) {
    final prose = _maskVerbatim(html);
    _auditMathDelimiters(prose, fail); // Q1, Q2, Q4
    _auditRawLatex(prose, fail); // Q3
    _auditEntities(prose, fail); // Q5, Q32
    _auditMojibake(prose, fail); // Q6
    _auditMarkdown(prose, fail); // Q7
    _auditCharacters(prose, fail); // Q8, Q9, Q10, Q11
    _auditFonts(html, fail); // Q12, Q13 (raw html: the CSS lives in <style>)
    _auditNetwork(html, fail); // Q14
    _auditFontResources(html, fail); // Q35
    _auditReadiness(html, fail); // Q15
    _auditCodeOverflow(html, fail); // Q16
    _auditLongTokens(prose, fail); // Q17
    _auditTables(html, fail); // Q18, Q19, Q20, Q36
    _auditEngineLabels(html, fail); // Q37
    _auditClaimStrength(prose, fail); // Q38
    _auditOrphanHeadings(html, fail); // Q21
    _auditFigures(html, fail); // Q22
    _auditPlaceholders(prose, fail); // Q23
    _auditStatistics(prose, fail); // Q24, Q25
    _auditDuplicates(prose, fail); // Q26, Q27
    _auditHeadingHierarchy(html, fail); // Q28
    _auditToc(html, fail); // Q29
    _auditReferences(prose, fail); // Q30
    _auditTruncation(prose, fail); // Q31
    _auditTitle(html, fail); // Q33
    _auditMetadata(html, fail); // Q34
  }

  static const Set<String> _verbatimTags = {'pre', 'code', 'style', 'script'};

  static String _tagName(String tag) {
    final match = RegExp(r'^</?\s*([A-Za-z0-9]+)').firstMatch(tag);
    return match?.group(1)?.toLowerCase() ?? '';
  }

  static bool _isMathTag(String tag) {
    final lower = tag.toLowerCase();
    if (!lower.startsWith('<')) return false;
    final isSpan = lower.startsWith('<span') || lower.startsWith('<div');
    if (!isSpan) return false;
    return lower.contains('class="math') ||
        lower.contains("class='math") ||
        lower.contains('class="frac') ||
        lower.contains('class="katex');
  }

  /// Applies [fn] to every text node outside the verbatim tags and, when
  /// [skipMath] is true, outside math spans too.
  static String _mapText(
    String html,
    String Function(String text) fn, {
    bool skipMath = false,
  }) {
    final buffer = StringBuffer();
    final open = <String>[];
    var index = 0;
    while (index < html.length) {
      final lt = html.indexOf('<', index);
      if (lt < 0) {
        final tail = html.substring(index);
        buffer.write(open.isEmpty ? fn(tail) : tail);
        break;
      }
      if (lt > index) {
        final chunk = html.substring(index, lt);
        buffer.write(open.isEmpty ? fn(chunk) : chunk);
      }
      final gt = html.indexOf('>', lt);
      if (gt < 0) {
        buffer.write(html.substring(lt));
        break;
      }
      final tag = html.substring(lt, gt + 1);
      final name = _tagName(tag);
      final closing = tag.startsWith('</');
      final selfClosing = tag.endsWith('/>');
      if (_verbatimTags.contains(name) || (skipMath && _isMathTag(tag))) {
        if (closing) {
          if (open.isNotEmpty) open.removeLast();
        } else if (!selfClosing) {
          open.add(name);
        }
      }
      buffer.write(tag);
      index = gt + 1;
    }
    return buffer.toString();
  }

  /// Applies [fn] to the body of every `<tag …>…</tag>` block.
  static String _mapBlocks(
    String html,
    String tag,
    String Function(String body) fn,
  ) {
    final pattern = RegExp(
      '<$tag\\b([^>]*)>([\\s\\S]*?)</$tag>',
      caseSensitive: false,
    );
    return html.replaceAllMapped(
      pattern,
      (match) => '<$tag${match.group(1)}>${fn(match.group(2) ?? '')}</$tag>',
    );
  }

  static String _plain(String html) => decodeHtmlEntities(
    html.replaceAll(RegExp(r'<[^>]*>'), ' '),
  ).replaceAll(RegExp(r'\s+'), ' ').trim();

  // ----------------------------------------------------------------- Q12/Q13 --

  static String _injectFontFaces(String html) {
    if (html.contains("@font-face { font-family: '$embeddedTextFamily'")) {
      return html;
    }
    final css = fontFaceCss();
    if (css.isEmpty) return html;
    return _injectStyle(html, css);
  }

  static String _injectStyle(String html, String css) {
    final block = '<style>\n$css\n</style>';
    if (html.contains('</head>')) {
      return html.replaceFirst('</head>', '$block\n</head>');
    }
    return '$block\n$html';
  }

  /// A non-Latin run inside a math span (`<span class="math">…</span>`) keeps
  /// the text font: the math font has no Arabic coverage, so the run is wrapped
  /// in `.math-text`.
  static String _wrapNonLatinInMath(String html) => html.replaceAllMapped(
    RegExp(
      r'<span class="math">([\s\S]*?)</span>',
      caseSensitive: false,
    ),
    (match) {
      final body = match.group(1)!;
      if (!RegExp(r'[\u0600-\u06FF\u0590-\u05FF]').hasMatch(body)) {
        return match.group(0)!;
      }
      final wrapped = body.replaceAllMapped(
        RegExp(r'([\u0600-\u06FF\u0590-\u05FF][\u0600-\u06FF\u0590-\u05FF\s]*)'),
        (run) => '<span class="math-text">${run.group(1)!}</span>',
      );
      return '<span class="math">$wrapped</span>';
    },
  );

  static String _repairMathFont(String html) {
    var output = html;
    if (output.contains('class="math') &&
        !RegExp(
          r'\.math[^{]*\{[^}]*font-family',
        ).hasMatch(output)) {
      output = _injectStyle(
        output,
        ".math, .frac, .katex { font-family: '$embeddedMathFamily', "
        "'Noto Sans Math', serif; }",
      );
    }
    // An inline font-family on a math element shadows the math font.
    return output.replaceAllMapped(
      RegExp(
        r'<span([^>]*class="(?:math|frac|katex)[^"]*"[^>]*)style="[^"]*font-family:[^";]*;?[^"]*"',
        caseSensitive: false,
      ),
      (match) => '<span${match.group(1)!.trimRight()}',
    );
  }

  // ------------------------------------------------------------------- Q1/Q2 --

  static String _renderMathDelimiters(String html) => _mapText(
    html,
    (text) => text
        .replaceAllMapped(
          RegExp(r'\$\$([^$]{1,2000})\$\$'),
          (match) => '<span class="math">${match.group(1)!.trim()}</span>',
        )
        .replaceAllMapped(
          RegExp(r'\$([^$\n]{1,400})\$'),
          (match) => '<span class="math">${match.group(1)!.trim()}</span>',
        )
        .replaceAllMapped(
          RegExp(r'\\\(([^)]{1,400})\\\)'),
          (match) => '<span class="math">${match.group(1)!.trim()}</span>',
        )
        .replaceAllMapped(
          RegExp(r'\\\[([^\]]{1,400})\\\]'),
          (match) => '<span class="math">${match.group(1)!.trim()}</span>',
        ),
    skipMath: true,
  );

  // ---------------------------------------------------------------------- Q3 --

  static final RegExp _latexCommand = RegExp(
    r'\\(?:frac|mathrm|mathit|mathbf|text|textrm|cite|ref|label|begin|end)'
    r'\s*(?:\{([^{}]*)\})?',
  );

  static String _dropRawLatex(String html) => _mapText(
    html,
    (text) => text.contains('\\')
        ? text.replaceAllMapped(
            _latexCommand,
            (match) => match.group(1) ?? '',
          )
        : text,
    skipMath: true,
  );

  // ---------------------------------------------------------------------- Q4 --

  static String _balanceDelimiters(String html) {
    var output = _mapBlocks(
      html,
      'p',
      (body) => _mapText(
        body,
        (text) {
          final dollars = r'$'.allMatches(text).length;
          if (dollars.isEven) return text;
          final last = text.lastIndexOf(r'$');
          return text.substring(0, last) + text.substring(last + 1);
        },
        skipMath: true,
      ),
    );
    output = output.replaceAllMapped(
      RegExp(
        r'<span class="math">([\s\S]*?)</span>',
        caseSensitive: false,
      ),
      (match) {
        var body = match.group(1)!;
        final opens = '{'.allMatches(body).length;
        final closes = '}'.allMatches(body).length;
        if (opens > closes) {
          body = body.replaceFirst(RegExp(r'\{([^{}]*)$'), r'$1');
        } else if (closes > opens) {
          body = body.replaceFirst(RegExp(r'\}([^{}]*)$'), r'$1');
        }
        return '<span class="math">$body</span>';
      },
    );
    return output;
  }

  // ---------------------------------------------------------------------- Q5 --

  static const Map<String, String> _doubleEscapes = {
    '&amp;amp;': '&amp;',
    '&amp;lt;': '&lt;',
    '&amp;gt;': '&gt;',
    '&amp;quot;': '&quot;',
    '&amp;nbsp;': '&nbsp;',
    '&amp;#39;': '&#39;',
    '&amp;#x27;': '&#x27;',
  };

  static String _unescapeDoubleEntities(String html) => _mapText(html, (text) {
    var current = text;
    for (var pass = 0; pass < 3; pass++) {
      var changed = false;
      for (final entry in _doubleEscapes.entries) {
        if (current.contains(entry.key)) {
          current = current.replaceAll(entry.key, entry.value);
          changed = true;
        }
      }
      if (!changed) break;
    }
    return current;
  });

  // ---------------------------------------------------------------------- Q6 --

  static const Map<int, int> _cp1252Bytes = {
    0x20AC: 0x80,
    0x201A: 0x82,
    0x0192: 0x83,
    0x201E: 0x84,
    0x2026: 0x85,
    0x2020: 0x86,
    0x2021: 0x87,
    0x02C6: 0x88,
    0x2030: 0x89,
    0x0160: 0x8A,
    0x2039: 0x8B,
    0x0152: 0x8C,
    0x017D: 0x8E,
    0x2018: 0x91,
    0x2019: 0x92,
    0x201C: 0x93,
    0x201D: 0x94,
    0x2022: 0x95,
    0x2013: 0x96,
    0x2014: 0x97,
    0x02DC: 0x98,
    0x2122: 0x99,
    0x0161: 0x9A,
    0x203A: 0x9B,
    0x0153: 0x9C,
    0x017E: 0x9E,
    0x0178: 0x9F,
  };

  static final RegExp _mojibake = RegExp(
    '\u00C2[\u00A0-\u00BF]|\u00C3[\u0080-\u00BF]|\u00E2\u0080[\u0080-\u00BF]|'
    '\u00E2\u20AC|\u00C3\u00A9|\u00C3\u00A8',
  );

  /// Reverses a UTF-8 payload that was decoded as Windows-1252 / Latin-1.
  static String? undoMojibake(String text) {
    if (!_mojibake.hasMatch(text)) return null;
    final bytes = <int>[];
    for (final rune in text.runes) {
      final mapped = _cp1252Bytes[rune];
      if (mapped != null) {
        bytes.add(mapped);
      } else if (rune <= 0xFF) {
        bytes.add(rune);
      } else {
        return null;
      }
    }
    try {
      return utf8.decode(bytes);
    } on Object {
      return null;
    }
  }

  static String _fixMojibake(String html) => _mapText(
    html,
    (text) => undoMojibake(text) ?? text,
    skipMath: true,
  );

  // ---------------------------------------------------------------------- Q7 --

  static String _stripMarkdownMarkers(String html) => _mapBlocks(
    html,
    'p',
    (body) => _mapText(body, (text) {
      var current = text;
      current = current.replaceAllMapped(
        RegExp(r'^\s{0,3}#{1,6}\s+', multiLine: true),
        (_) => '',
      );
      current = current.replaceAllMapped(
        RegExp(r'^\s{0,3}>\s?', multiLine: true),
        (_) => '',
      );
      current = current.replaceAll('```', '');
      current = current.replaceAllMapped(
        RegExp(r'\*\*([^*\n]{1,400})\*\*'),
        (match) => match.group(1)!,
      );
      current = current.replaceAllMapped(
        RegExp(r'(?<![A-Za-z0-9_])__([^_\n]{1,400})__(?![A-Za-z0-9_])'),
        (match) => match.group(1)!,
      );
      return current;
    }),
  );

  // ------------------------------------------------------------- Q8..Q11 --

  static const Set<int> _invisible = {
    0x00A0,
    0x200B,
    0x200C,
    0x200D,
    0x2060,
    0xFEFF,
    0x00AD,
  };

  static const Map<int, String> _punctuation = {
    0x2018: "'",
    0x2019: "'",
    0x201A: "'",
    0x201C: '"',
    0x201D: '"',
    0x201E: '"',
    0x2013: '-',
    0x2014: '-',
    0x2026: '...',
  };

  static bool _covers(int rune) {
    if (_coverage.isEmpty) return true;
    return _coverage.any((font) => font.covers(rune));
  }

  /// Q32: an escaped tag (`&lt;br&gt;`, `&lt;p&gt;`) is decoded and parsed.
  static String _decodeLeakedTags(String html) => _mapText(html, (text) {
    if (!RegExp(r'&lt;/?(?:br|p|div|span|em|strong|nbsp)\s*/?&gt;')
        .hasMatch(text)) {
      return text;
    }
    var current = text.replaceAllMapped(
      RegExp(r'&lt;(/?(?:br|p|div|span|em|strong))\s*/?&gt;'),
      (match) => '<${match.group(1)}>',
    );
    return current.replaceAll('&lt;nbsp&gt;', ' ');
  });

  // A math span is authored by the math renderer: its glyphs are never
  // rewritten or dropped here, only the text around them is normalised.
  static String _normaliseCharacters(String html) =>
      _mapText(html, _normaliseTextNode, skipMath: true);

  static String _normaliseTextNode(String text) {
    final buffer = StringBuffer();
    final mathRun = StringBuffer();
    void flushMath() {
      if (mathRun.isEmpty) return;
      buffer.write('<span class="math">$mathRun</span>');
      mathRun.clear();
    }

    for (final rune in text.runes) {
      if (_invisible.contains(rune)) continue; // Q10
      if (rune == 0x2212) {
        flushMath();
        buffer.write('-'); // Q9
        continue;
      }
      if (!_covers(rune)) {
        final safe =
            _punctuation[rune] ?? ResearchCharacterAudit.safeReplacements[rune];
        if (safe != null) {
          flushMath();
          buffer.write(safe); // Q8
          continue;
        }
        if (rune < 0x80) {
          flushMath();
          buffer.writeCharCode(rune);
          continue;
        }
        if (_mathCovers(rune)) {
          // Q11 fallback family: the math font has the glyph, so the run is
          // typeset inside a math span instead of reaching the reader as tofu.
          mathRun.writeCharCode(rune);
          continue;
        }
        flushMath();
        // Q11: a glyph can only be proven missing when the font coverage is
        // known. Without it (the asset bundle did not load) every non-ASCII
        // code point used to be deleted — Greek letters and operators included.
        if (_coverage.isEmpty) buffer.writeCharCode(rune);
        continue;
      }
      flushMath();
      buffer.writeCharCode(rune);
    }
    flushMath();
    return buffer.toString();
  }

  /// True when the embedded math font supplies a glyph for [rune].
  static bool _mathCovers(int rune) {
    if (_coverage.isEmpty) return false;
    return _coverage.any(
      (font) => font.family.contains('Math') && font.covers(rune),
    );
  }

  /// Q1/Q2 on the markdown source: `$…$`, `\(…\)` and `\[…\]` become a
  /// `.math` span *before* the E5 sanitiser drops stray dollar signs from prose,
  /// otherwise the formula reaches the reader as bare text.
  static String renderInlineMath(String markdown) {
    if (!markdown.contains(r'$') &&
        !markdown.contains(r'\(') &&
        !markdown.contains(r'\[')) {
      return markdown;
    }
    final lines = markdown.split('\n');
    final out = StringBuffer();
    var inFence = false;
    for (final line in lines) {
      if (line.trimLeft().startsWith('```')) {
        inFence = !inFence;
        out.writeln(line);
        continue;
      }
      out.writeln(inFence ? line : _inlineMathInLine(line));
    }
    final text = out.toString();
    return text.endsWith('\n') ? text.substring(0, text.length - 1) : text;
  }

  static String _inlineMathInLine(String line) {
    var text = line;
    text = text.replaceAllMapped(
      RegExp(r'\\\[([^\]]{1,2000})\\\]|\\\(([^)]{1,2000})\\\)'),
      (match) {
        final body = (match.group(1) ?? match.group(2) ?? '').trim();
        if (body.isEmpty) return match.group(0)!;
        return '<span class="math">$body</span>';
      },
    );
    text = text.replaceAllMapped(
      RegExp(r'(?<!\\)\$\$([^$]{1,2000})\$\$'),
      (match) => '<span class="math">${match.group(1)!.trim()}</span>',
    );
    return text.replaceAllMapped(
      RegExp(r'(?<!\\)\$([^$\n]{1,400})\$'),
      (match) => '<span class="math">${match.group(1)!.trim()}</span>',
    );
  }

  // ---------------------------------------------------------------- Q14/Q15 --

  static final RegExp _resourceTag = RegExp(
    r'<(?:link|script|img|source|iframe|object|embed|video|audio)\b[^>]*?'
    r'\b(?:src|href)\s*=\s*["'"'"'](https?://[^"'"'"']*)',
    caseSensitive: false,
  );

  /// The attribute the readiness gate writes once math rendering finished.
  static const String readinessAttribute = 'data-math-ready';

  // --------------------------------------------------------------------- Q16 --

  static String _guardCodeOverflow(String html) {
    if (!html.contains('<pre')) return html;
    if (html.contains('white-space: pre-wrap')) return html;
    return _injectStyle(
      html,
      'pre { white-space: pre-wrap; word-break: break-word; '
      'overflow-wrap: anywhere; }',
    );
  }

  // --------------------------------------------------------------------- Q17 --

  static final RegExp _longToken = RegExp(
    r'(?<![A-Za-z0-9._~:/?#\[\]@!$&()*+,;=%-])'
    r'((?:https?://|10\.)[^\s<>"\u0600-\u06FF]{32,}'
    r'|[A-Fa-f0-9]{40,})'
    r'(?![A-Za-z0-9._~:/?#\[\]@!$&()*+,;=%-])',
  );

  static String _wrapLongTokens(String html) => _mapText(html, (text) {
    if (!_longToken.hasMatch(text)) return text;
    return text.replaceAllMapped(
      _longToken,
      (match) => '<span class="ref-url">${match.group(1)}</span>',
    );
  });

  // ------------------------------------------------------------- Q18..Q20 --

  static final RegExp _row = RegExp(
    r'<tr\b[^>]*>[\s\S]*?</tr>',
    caseSensitive: false,
  );
  static final RegExp _cell = RegExp(
    r'<(td|th)\b[^>]*>[\s\S]*?</\1>',
    caseSensitive: false,
  );

  static String _repairTableRows(String html) =>
      _mapBlocks(html, 'table', _repairOneTable);

  static String _repairOneTable(String body) {
    final rows = _row.allMatches(body).toList();
    if (rows.isEmpty) return body;
    final counts = [for (final row in rows) _cell.allMatches(row.group(0)!).length];
    final width = counts.reduce((a, b) => a > b ? a : b);
    final buffer = StringBuffer();
    var last = 0;
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      buffer.write(body.substring(last, row.start));
      var html = row.group(0)!;
      if (counts[i] != width && counts[i] > 0) {
        if (counts[i] < width) {
          // Q18: pad the short row so the grid stays rectangular.
          html = html.replaceFirst(
            RegExp(r'</tr>\s*$', caseSensitive: false),
            '${'<td></td>' * (width - counts[i])}</tr>',
          );
        } else {
          html = _mergeExtraCells(html, width);
        }
      }
      html = _inlineCells(html); // Q19
      buffer.write(html);
      last = row.end;
    }
    buffer.write(body.substring(last));
    var output = buffer.toString();
    if (!output.contains('<thead') &&
        _row.allMatches(output).length > 12) {
      // Q20: the first row becomes a repeating header.
      output = output.replaceFirstMapped(
        _row,
        (match) => '<thead>${match.group(0)}</thead><tbody>',
      );
      output = output.replaceFirst(RegExp(r'</table>', caseSensitive: false), '</tbody></table>');
    }
    return output;
  }

  static String _mergeExtraCells(String row, int width) {
    final cells = _cell.allMatches(row).toList();
    if (cells.length <= width) return row;
    final keep = cells.take(width - 1).toList();
    final merged = StringBuffer();
    for (final cell in cells.skip(width - 1)) {
      merged.write(' ${_plain(cell.group(0)!)}');
    }
    final rebuilt = StringBuffer();
    var index = 0;
    for (final cell in keep) {
      rebuilt.write(row.substring(index, cell.end));
      index = cell.end;
    }
    final tail = row
        .substring(index)
        .replaceAll(
          RegExp(r'<(td|th)\b[^>]*>[\s\S]*?</\1>', caseSensitive: false),
          '',
        );
    return '${rebuilt.toString()}<td>${merged.toString().trim()}</td>$tail';
  }

  static String _inlineCells(String row) => row.replaceAllMapped(
    RegExp(r'<td\b([^>]*)>([\s\S]*?)</td>', caseSensitive: false),
    (match) {
      var body = match.group(2)!;
      body = body.replaceAll(
        RegExp(r'</(?:p|div|li|ul|ol|h[1-6])>\s*<(?:p|div|li|ul|ol|h[1-6])\b[^>]*>',
            caseSensitive: false),
        '<br>',
      );
      body = body.replaceAll(
        RegExp(r'</?(?:p|div|ul|ol|h[1-6])\b[^>]*>', caseSensitive: false),
        '',
      );
      body = body.replaceAll(
        RegExp(r'<li\b[^>]*>', caseSensitive: false),
        '<br>• ',
      );
      body = body.replaceAll(RegExp(r'</li>', caseSensitive: false), '');
      body = body.replaceAll(RegExp(r'```[a-zA-Z]*'), '');
      return '<td${match.group(1)}>$body</td>';
    },
  );

  // --------------------------------------------------------------------- Q21 --

  static final RegExp _heading = RegExp(
    r'<h([1-6])([^>]*)>([\s\S]*?)</h\1>',
    caseSensitive: false,
  );

  static final RegExp _pageBreak = RegExp(
    r'<(?:div|p|span)\b[^>]*class="[^"]*(?:chapter-break|page-break)[^"]*"[^>]*>'
    r'|<(?:div|p|span)\b[^>]*style="[^"]*page-break-before',
    caseSensitive: false,
  );

  /// True when a heading is the last thing before a page break or the end of
  /// its container, i.e. when it would be printed alone on a page.
  static bool _isOrphanHeading(String rest) =>
      rest.isEmpty ||
      rest.startsWith('</div>') ||
      rest.startsWith('</section>') ||
      _pageBreak.matchAsPrefix(rest) != null;

  static String _guardOrphanHeadings(String html) => html.replaceAllMapped(
    _heading,
    (match) {
      final rest = html.substring(match.end).trimLeft();
      final orphan = _isOrphanHeading(rest);
      if (!orphan) return match.group(0)!;
      if ((match.group(2) ?? '').contains('page-break-after')) {
        return match.group(0)!;
      }
      return '<h${match.group(1)}${match.group(2)} '
          'style="page-break-after: avoid">${match.group(3)}</h${match.group(1)}>';
    },
  );

  // --------------------------------------------------------------------- Q22 --

  static String _captionFigures(String html) {
    if (!html.contains('<figure')) return html;
    var counter = 0;
    return html.replaceAllMapped(
      RegExp(r'<figure\b([^>]*)>([\s\S]*?)</figure>', caseSensitive: false),
      (match) {
        counter++;
        var body = match.group(2)!;
        final hasCaption = RegExp(
          r'<figcaption\b[^>]*>[\s\S]*?\S[\s\S]*?</figcaption>',
          caseSensitive: false,
        ).hasMatch(body);
        if (!hasCaption) {
          body = '$body<figcaption>Figure $counter</figcaption>';
        }
        return '<figure${match.group(1)}>$body</figure>';
      },
    );
  }

  // --------------------------------------------------------------------- Q25 --

  static final RegExp _zeroP = RegExp(r'\bp\s*=\s*0?\.0{4,}\d*\b');
  static final RegExp _impossibleP = RegExp(r'\bp\s*=\s*(\d+(?:\.\d+)?)\b');

  static String _normaliseNumbers(String html) => _mapText(html, (text) {
    var current = text.replaceAllMapped(_zeroP, (_) => 'p < 0.00001');
    current = current.replaceAllMapped(
      RegExp(r'(?<![\d,])(\d+),(\d{1,3})(?![\d,])'),
      (match) => '${match.group(1)}.${match.group(2)}',
    );
    return current;
  });

  // ------------------------------------------------------------- Q26/Q27 --

  static String _dropDuplicateParagraphs(String html) {
    // A heading ends a repetition run, so the first paragraph under each
    // heading survives even in a degenerate manuscript.
    final segments = html.split(RegExp(r'(?=<h[1-6]\b)'));
    return segments.map(_dropAdjacentDuplicates).join();
  }

  /// Q26 is about *adjacent* repetition; a paragraph echoing an earlier
  /// chapter is a deliberate callback and stays.
  static String _dropAdjacentDuplicates(String html) {
    String? previousText;
    return _mapBlocks(html, 'p', (body) {
      final text = _plain(body);
      if (text.isEmpty) return body;
      if (previousText != null && _similar(previousText!, text) > 0.9) {
        return '';
      }
      previousText = text;
      final deduped = _dropRepeatedSentences(text);
      // Only a paragraph that actually lost a sentence is rebuilt; every other
      // body keeps its inline markup (math spans, links, emphasis).
      return deduped == text ? body : deduped;
    });
  }

  static String _dropRepeatedSentences(String text) {
    final sentences = text.split(RegExp(r'(?<=[.!?])\s+'));
    final seen = <String, int>{};
    final kept = <String>[];
    for (final sentence in sentences) {
      final key = sentence.trim().toLowerCase();
      if (key.length >= 40) {
        final count = (seen[key] ?? 0) + 1;
        seen[key] = count;
        if (count > 1) continue;
      }
      kept.add(sentence);
    }
    return kept.join(' ');
  }

  static double _similar(String a, String b) {
    final left = a.toLowerCase().split(RegExp(r'\s+')).toSet();
    final right = b.toLowerCase().split(RegExp(r'\s+')).toSet();
    if (left.isEmpty || right.isEmpty) return 0;
    final shared = left.intersection(right).length;
    return shared / left.union(right).length;
  }

  // --------------------------------------------------------------------- Q28 --

  static String _rebaseHeadings(String html) {
    var previous = 1;
    return html.replaceAllMapped(_heading, (match) {
      var level = int.tryParse(match.group(1) ?? '2') ?? 2;
      if (level > 6) level = 6;
      if (level > previous + 1) level = previous + 1;
      previous = level;
      return '<h$level${match.group(2)}>${match.group(3)}</h$level>';
    });
  }

  // --------------------------------------------------------------------- Q29 --

  static final RegExp _tocList = RegExp(
    r'<ol\b[^>]*class="[^"]*toc[^"]*"[^>]*>([\s\S]*?)</ol>',
    caseSensitive: false,
  );
  static final RegExp _tocItem = RegExp(
    r'<li\b[^>]*>([\s\S]*?)</li>',
    caseSensitive: false,
  );

  static String _rebuildToc(String html) {
    if (!_tocList.hasMatch(html)) return html;
    final headings = [
      for (final match in _heading.allMatches(html))
        if ((match.group(1) ?? '') == '2') _plain(match.group(3) ?? ''),
    ].where((text) => text.isNotEmpty).toList();
    if (headings.isEmpty) return html;
    return html.replaceAllMapped(_tocList, (match) {
      final entries = [
        for (final item in _tocItem.allMatches(match.group(1) ?? ''))
          _plain(item.group(1) ?? ''),
      ];
      final known = {
        for (final entry in entries) _tocKey(entry),
      };
      final missing = [
        for (final heading in headings)
          if (!known.contains(_tocKey(heading))) heading,
      ];
      if (missing.isEmpty &&
          entries.every((entry) => headings.any(
                (heading) => _tocKey(heading) == _tocKey(entry),
              ))) {
        return match.group(0)!;
      }
      final items = StringBuffer();
      for (final heading in headings) {
        final match = entries.firstWhere(
          (entry) => _tocKey(entry) == _tocKey(heading),
          orElse: () => heading,
        );
        items.write('<li>$match</li>');
      }
      return '<ol class="toc">$items</ol>';
    });
  }

  static String _tocKey(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'^\s*\d{1,3}\s*\.\s*'), '')
      .replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]+'), ' ')
      .trim();

  // --------------------------------------------------------------------- Q30 --

  static final RegExp _referencesBlock = RegExp(
    r'(<h[12][^>]*>\s*(?:\d{1,3}\s*\.\s*)?(?:References|المراجع)\s*</h[12]>)([\s\S]*)',
    caseSensitive: false,
  );
  static final RegExp _numberedEntry = RegExp(
    r'^\s*(\d{1,3})\s*[.)]\s+',
    multiLine: true,
  );

  static String _renumberReferences(String html) {
    final match = _referencesBlock.firstMatch(html);
    if (match == null) return html;
    final head = match.group(1)!;
    var body = match.group(2)!;
    final entries = body.split(RegExp(r'\n(?=\s*\d{1,3}\s*[.)]\s+)'));
    var changed = false;
    var number = 0;
    final renumbered = <String>[];
    for (final entry in entries) {
      if (!_numberedEntry.hasMatch(entry)) {
        renumbered.add(entry);
        continue;
      }
      number++;
      final stripped = entry
          .replaceFirst(_numberedEntry, '')
          .replaceAll(RegExp(r'\*\*|__|`'), '')
          .trim();
      renumbered.add('$number. $stripped');
      changed = true;
    }
    if (!changed) return html;
    body = renumbered.join('\n');
    return html.replaceRange(match.start, html.length, '$head$body');
  }

  // --------------------------------------------------------------------- Q33 --

  static String _dropDuplicateTitle(String html) {
    final titleMatch = RegExp(
      r'<title[^>]*>([\s\S]*?)</title>',
      caseSensitive: false,
    ).firstMatch(html);
    final title = _plain(titleMatch?.group(1) ?? '');
    if (title.isEmpty) return html;
    final firstHeading = _heading.firstMatch(html);
    if (firstHeading == null) return html;
    if ((firstHeading.group(1) ?? '') != '1') return html;
    if (_plain(firstHeading.group(3) ?? '').toLowerCase() != title.toLowerCase()) {
      return html;
    }
    return html.replaceFirst(firstHeading.group(0)!, '');
  }

  // --------------------------------------------------------------------- Q34 --

  static const String _a4 = 'A4';

  static String _ensureMetadata(String html) {
    var output = html;
    if (!output.contains('<title')) {
      output = output.replaceFirst(
        RegExp(r'<head[^>]*>', caseSensitive: false),
        '<head>\n  <title>Zakerly Research Report</title>',
      );
    }
    output = output.replaceAllMapped(
      RegExp(r'@page\s*\{[^}]*size:\s*([^;}]+)', caseSensitive: false),
      (match) {
        final size = match.group(1)!.trim().toUpperCase();
        if (size.startsWith(_a4)) return match.group(0)!;
        final landscape = size.contains('LANDSCAPE');
        return match
            .group(0)!
            .replaceFirst(RegExp(r'size:\s*[^;}]+', caseSensitive: false),
                'size: ${landscape ? 'A4 landscape' : 'A4'}');
      },
    );
    return output;
  }

  // -------------------------------------------------------------------- audit --

  static void _auditMathDelimiters(
    String prose,
    void Function(String, String) fail,
  ) {
    if (RegExp(r'\$[^$\n]{1,400}\$').hasMatch(prose)) {
      fail('Q1', 'inline math is still wrapped in \$…\$');
    }
    if (prose.contains(r'\(') || prose.contains(r'\[')) {
      fail('Q2', r'LaTeX delimiters \(…\) or \[…\] survived');
    }
    for (final paragraph in RegExp(r'<p\b[^>]*>([\s\S]*?)</p>').allMatches(prose)) {
      final text = paragraph.group(1)!;
      if (r'$'.allMatches(text).length.isOdd) {
        fail('Q4', 'unbalanced \$ delimiter in a paragraph');
        break;
      }
    }
    for (final math in RegExp(r'<span class="math">([\s\S]*?)</span>').allMatches(prose)) {
      final body = math.group(1)!;
      if ('{'.allMatches(body).length != '}'.allMatches(body).length) {
        fail('Q4', 'unbalanced braces inside a math span');
        break;
      }
    }
  }

  static void _auditRawLatex(String prose, void Function(String, String) fail) {
    final withoutMath = prose.replaceAll(
      RegExp(r'<span class="math">[\s\S]*?</span>'),
      ' ',
    );
    if (_latexCommand.hasMatch(withoutMath)) {
      fail('Q3', 'raw LaTeX command in prose');
    }
  }

  static void _auditEntities(String prose, void Function(String, String) fail) {
    if (_doubleEscapes.keys.any(prose.contains)) {
      fail('Q5', 'double-escaped HTML entity');
    }
    if (RegExp(r'&lt;/?(?:br|p|div|span|nbsp)\s*/?&gt;').hasMatch(prose) ||
        prose.contains('&lt;br&gt;')) {
      fail('Q32', 'HTML tag leaked as literal text');
    }
  }

  static void _auditMojibake(String prose, void Function(String, String) fail) {
    if (_mojibake.hasMatch(prose)) fail('Q6', 'mojibake sequence detected');
  }

  static void _auditMarkdown(String prose, void Function(String, String) fail) {
    if (RegExp(r'\*\*[^*\n]+\*\*').hasMatch(prose) ||
        RegExp(r'^\s{0,3}#{1,6}\s+\S', multiLine: true).hasMatch(prose) ||
        prose.contains('```')) {
      fail('Q7', 'Markdown marker leaked into the rendered document');
    }
  }

  static void _auditCharacters(String prose, void Function(String, String) fail) {
    for (final rune in prose.runes) {
      if (_invisible.contains(rune)) {
        fail('Q10', 'invisible character U+${rune.toRadixString(16)}');
        break;
      }
    }
    if (RegExp(r'\d[\u2013\u2014\u2212]\d').hasMatch(prose)) {
      fail('Q9', 'unicode dash or minus inside a number');
    }
    if (_coverage.isEmpty) return;
    final report = ResearchCharacterAudit.audit(prose, fonts: _coverage);
    for (final codePoint in report.uncovered) {
      final hex = codePoint.toRadixString(16).toUpperCase().padLeft(4, '0');
      if (_punctuation.containsKey(codePoint)) {
        fail('Q8', 'U+$hex has no glyph and no ASCII form');
      } else {
        fail('Q11', 'U+$hex has no glyph in the embedded fonts');
      }
    }
  }

  static void _auditFonts(String html, void Function(String, String) fail) {
    final declaresText = html.contains("font-family: '$embeddedTextFamily'") ||
        html.contains('font-family: $embeddedTextFamily');
    if (declaresText &&
        !html.contains("@font-face { font-family: '$embeddedTextFamily'")) {
      fail('Q12', 'the body font is referenced but never embedded');
    }
    if (html.contains('class="math') &&
        !RegExp(r'\.math[^{]*\{[^}]*font-family').hasMatch(html)) {
      fail('Q13', 'no math font rule for .math');
    }
    for (final match in RegExp(
      r'<span[^>]*class="(?:math|frac|katex)[^"]*"[^>]*style="([^"]*)"',
      caseSensitive: false,
    ).allMatches(html)) {
      final style = match.group(1)!;
      if (style.contains('font-family') &&
          !style.contains(embeddedMathFamily)) {
        fail('Q13', 'a math span overrides the math font');
        break;
      }
    }
  }

  static void _auditNetwork(String html, void Function(String, String) fail) {
    final match = _resourceTag.firstMatch(html);
    if (match != null) {
      fail('Q14', 'network resource ${match.group(0)}');
    }
    if (RegExp(r'@import\s+url\(\s*["'"'"']?https?://', caseSensitive: false)
        .hasMatch(html)) {
      fail('Q14', 'remote @import in the stylesheet');
    }
  }

  static final RegExp _fontSrcDeclaration = RegExp(
    r'src\s*:',
    caseSensitive: false,
  );
  static final RegExp _fontFaceRule = RegExp(
    r'@font-face\s*\{[^}]*\}',
    caseSensitive: false,
  );
  static final RegExp _urlReference = RegExp(
    r'url\(\s*["' "'" r']?([^)"' "'" r']*)["' "'" r']?\s*\)',
  );

  /// `<script>`, `<pre>` and `<code>` never carry a stylesheet, and a code
  /// sample that prints `url(fonts/…)` must not be mistaken for a resource.
  static String _maskForFontAudit(String html) => html.replaceAll(
    RegExp(r'<(script|pre|code)\b[^>]*>[\s\S]*?</\1\s*>', caseSensitive: false),
    ' ',
  );

  /// Inside the export HTML a font reference resolves only when its bytes are
  /// inlined: the renderer is an HTML engine and cannot see the Flutter bundle,
  /// so `url(fonts/…)` is a dangling reference even though the file ships.
  static bool _resolvableFontResource(String raw) {
    final value = raw.trim().replaceAll('"', '').replaceAll("'", '');
    if (value.isEmpty) return false;
    if (value.toLowerCase().startsWith('data:')) return true;
    return value.startsWith('#');
  }

  /// Q35 repair: rewrite every `url(fonts/<face>.woff2)` to the base64 payload
  /// the app carries, so the renderer never reaches for a file it cannot see.
  ///
  /// Inside an `@font-face` the whole `src:` list is rebuilt from the faces that
  /// could be inlined — a stale `.woff`/`.ttf` fallback would keep the reference
  /// dangling — and a face with no inlinable source is dropped entirely.
  static String _inlineFontResources(String html) {
    if (html.isEmpty) return html;
    var output = html;
    if (_katexFonts.isNotEmpty) {
      output = output.replaceAllMapped(_fontFaceRule, (match) {
        final block = match.group(0)!;
        final range = _srcDeclarationRange(block);
        if (range == null) return block;
        final sources = <String>[];
        for (final url in _urlReference.allMatches(
          block.substring(range.start, range.end),
        )) {
          final inlined = _inlineFontUrl(url.group(1) ?? '');
          if (inlined != null) sources.add(inlined);
        }
        if (sources.isEmpty) return '';
        return block.replaceRange(
          range.start,
          range.end,
          'src: ${sources.join(', ')};',
        );
      });
      output = output.replaceAllMapped(_urlReference, (match) {
        final inlined = _inlineFontUrl(match.group(1) ?? '');
        return inlined ?? match.group(0)!;
      });
    }
    return output;
  }

  /// The `src:` declaration of an `@font-face` block. A plain `[^;}]*` scan is
  /// wrong twice over: a base64 payload carries its own `;` and the fallback
  /// chain carries commas, so the declaration is delimited at parenthesis depth
  /// zero instead.
  static ({int start, int end})? _srcDeclarationRange(String block) {
    final keyword = _fontSrcDeclaration.firstMatch(block);
    if (keyword == null) return null;
    var depth = 0;
    var index = keyword.end;
    while (index < block.length) {
      final char = block[index];
      if (char == '(') depth++;
      if (char == ')') depth = depth > 0 ? depth - 1 : 0;
      if ((char == ';' || char == '}') && depth == 0) break;
      index++;
    }
    return (start: keyword.start, end: index);
  }

  /// The base64 `url()` of a font the app bundles, or `null` when the value is
  /// already self-contained or no bytes are available for it.
  static String? _inlineFontUrl(String raw) {
    if (_resolvableFontResource(raw)) return 'url(${raw.trim()})';
    final value = raw.trim().replaceAll('"', '').replaceAll("'", '');
    final bytes = _katexFonts[value.split('/').last];
    if (bytes == null || bytes.isEmpty) return null;
    return "url(data:font/woff2;base64,$bytes) format('woff2')";
  }

  static void _auditFontResources(
    String html,
    void Function(String, String) fail,
  ) {
    final scanned = _maskForFontAudit(html);
    for (final match in _urlReference.allMatches(scanned)) {
      if (_resolvableFontResource(match.group(1) ?? '')) continue;
      fail('Q35', 'font resource ${match.group(0)} does not resolve');
      return;
    }
    for (final match in _fontFaceRule.allMatches(scanned)) {
      if (_fontSrcDeclaration.hasMatch(match.group(0)!)) continue;
      fail('Q35', 'an @font-face declares no resolvable src');
      return;
    }
  }

  static void _auditReadiness(String html, void Function(String, String) fail) {
    final hasMath = html.contains('class="math') || html.contains('class="katex');
    if (!hasMath) return;
    if (!html.contains(readinessAttribute)) {
      fail('Q15', 'no math readiness gate before capture');
      return;
    }
    for (final match in RegExp(
      r'<span class="math">([\s\S]*?)</span>',
      caseSensitive: false,
    ).allMatches(html)) {
      if (_latexCommand.hasMatch(match.group(1)!)) {
        fail('Q15', 'a math span still holds unrendered backslash commands');
        return;
      }
    }
  }

  static void _auditCodeOverflow(
    String html,
    void Function(String, String) fail,
  ) {
    for (final block in RegExp(
      r'<pre\b[^>]*>([\s\S]*?)</pre>',
      caseSensitive: false,
    ).allMatches(html)) {
      final body = decodeHtmlEntities(block.group(1)!);
      if (body.split('\n').any((line) => line.length > 100)) {
        if (!html.contains('white-space: pre-wrap')) {
          fail('Q16', 'a code line overflows the printable width');
          return;
        }
      }
    }
  }

  static void _auditLongTokens(String prose, void Function(String, String) fail) {
    if (_longToken.hasMatch(
      prose.replaceAll(RegExp(r'<span class="ref-url">[\s\S]*?</span>'), ' '),
    )) {
      fail('Q17', 'an unbreakable long token is not wrapped in .ref-url');
    }
  }

  static void _auditTables(String html, void Function(String, String) fail) {
    for (final table in RegExp(
      r'<table\b[^>]*>([\s\S]*?)</table>',
      caseSensitive: false,
    ).allMatches(html)) {
      final body = table.group(1)!;
      final rows = _row.allMatches(body).toList();
      if (rows.isEmpty) continue;
      final widths = [for (final row in rows) _cell.allMatches(row.group(0)!).length];
      if (widths.toSet().length > 1) {
        fail('Q18', 'table rows disagree on the column count');
      }
      if (body.contains(RegExp(
        r'<td\b[^>]*>[\s\S]*?<(?:p|ul|ol|div)\b',
        caseSensitive: false,
      ))) {
        fail('Q19', 'block content inside a table cell');
      }
      if (rows.length > 12 && !body.contains('<thead')) {
        fail('Q20', 'a long table has no repeating header');
      }
      if (!_tableHasDataRows(table.group(0)!)) {
        fail('Q36', 'table with a header row and no data rows');
      }
    }
  }

  // --------------------------------------------------------------------- Q36 --

  static final RegExp _tableBody = RegExp(
    r'<tbody\b[^>]*>([\s\S]*?)</tbody>',
    caseSensitive: false,
  );

  /// True when a `<table>` carries at least one data row: a row inside
  /// `<tbody>`, or (no tbody) a row that has a `<td>` and not only `<th>`.
  static bool _tableHasDataRows(String table) {
    final body = _tableBody.firstMatch(table);
    if (body != null) return _row.hasMatch(body.group(1)!);
    for (final row in _row.allMatches(table)) {
      if (RegExp(r'<td\b', caseSensitive: false).hasMatch(row.group(0)!)) {
        return true;
      }
    }
    return false;
  }

  /// Q36: a header row with no data rows is a placeholder the writer emitted
  /// for a table it never filled. The table, its caption and the wrapper the
  /// short-table pass left behind are dropped together.
  static String _dropEmptyTables(String html) {
    if (!html.contains('<table')) return html;
    var output = html;
    for (var pass = 0; pass < 5; pass++) {
      final buffer = StringBuffer();
      var index = 0;
      var dropped = false;
      while (true) {
        final start = output.indexOf('<table', index);
        if (start < 0) {
          buffer.write(output.substring(index));
          break;
        }
        final end = output.indexOf('</table>', start);
        if (end < 0) {
          buffer.write(output.substring(index));
          break;
        }
        final table = output.substring(start, end + 8);
        if (_tableHasDataRows(table)) {
          buffer.write(output.substring(index, end + 8));
          index = end + 8;
          continue;
        }
        final caption = _trailingTableCaption(output.substring(index, start));
        buffer.write(
          output.substring(index, caption == null ? start : start - caption.length),
        );
        index = end + 8;
        dropped = true;
      }
      final cleaned = buffer.toString();
      if (!dropped) return output;
      output = cleaned;
    }
    return output;
  }

  static final RegExp _captionParagraph = RegExp(
    r'<p\b[^>]*>(?:(?!</p>)[\s\S])*?</p>\s*(?:<div\b[^>]*>\s*)?$',
    caseSensitive: false,
  );

  static final RegExp _captionText = RegExp(
    r'^(?:table|tabla|tableau|جدول|الجدول)\s*[:.]?\s*[0-9]',
    caseSensitive: false,
  );

  static String? _trailingTableCaption(String prefix) {
    final match = _captionParagraph.firstMatch(prefix);
    if (match == null) return null;
    final block = match.group(0)!;
    final text = block.replaceAll(RegExp(r'<[^>]+>'), ' ').trim();
    final isCaption =
        _captionText.hasMatch(text) ||
        RegExp(
          r'class="[^"]*table-caption',
          caseSensitive: false,
        ).hasMatch(block);
    return isCaption ? block : null;
  }

  // --------------------------------------------------------------- numbered --

  static final RegExp _emptyListItem = RegExp(
    r'<li\b[^>]*>(?:\s|&nbsp;|<br\s*/?>)*</li>',
    caseSensitive: false,
  );

  static final RegExp _emptyList = RegExp(
    r'<(ol|ul)\b[^>]*>(?:\s|&nbsp;|<br\s*/?>)*</\1>',
    caseSensitive: false,
  );

  /// A markdown `2.` line becomes `<ol start="2"><li></li></ol>`: an empty
  /// numbered shell that prints as a bare `2.` in the PDF.
  static String _dropEmptyListItems(String html) {
    var output = html;
    for (var pass = 0; pass < 3; pass++) {
      final cleaned = output
          .replaceAll(_emptyListItem, '')
          .replaceAll(_emptyList, '');
      if (cleaned == output) return output;
      output = cleaned;
    }
    return output;
  }

  // --------------------------------------------------------------------- Q37 --

  /// Internal pipeline labels that must never reach a reader. They usually sit
  /// inside the generated protocol docstring, so this repair deliberately
  /// inspects code as well: the label is bookkeeping, not science.
  static final RegExp _engineLabelPhrase = RegExp(
    r'(?:engine\s*4\s*[—–-]\s*)?10[\s-]*pillar\s+autonomous\s+'
    r'scientific\s+lab(?:oratory)?\.?',
    caseSensitive: false,
  );

  static final RegExp _engineLabelLine = RegExp(
    r'^[ \t]*[#>*]*[ \t]*'
    r'(?:engine\s*4\s*[—–-]\s*)?10[\s-]*pillar\s+autonomous\s+'
    r'scientific\s+lab(?:oratory)?\.?[ \t]*\n',
    caseSensitive: false,
    multiLine: true,
  );

  static String _dropEngineLabels(String html) => html
      .replaceAll(_engineLabelLine, '')
      .replaceAll(_engineLabelPhrase, '');

  static void _auditEngineLabels(
    String html,
    void Function(String, String) fail,
  ) {
    if (_engineLabelPhrase.hasMatch(html)) {
      fail('Q37', 'internal engine label leaked into the export');
    }
  }

  // --------------------------------------------------------------------- Q38 --

  /// The certificate a document declares about itself
  /// (`Evidence level: Runtime Verified (SEED = 42, Pyodide)`).
  static final RegExp _evidenceDeclaration = RegExp(
    r'(?:evidence\s+level|مستوى\s+الدليل)\s*:\s*'
    r'([A-Za-z][A-Za-z ]{2,40}?|[\u0600-\u06FF][\u0600-\u06FF\s]{2,40}?)'
    r'\s*(?:\(|$)',
    caseSensitive: false,
    multiLine: true,
  );

  /// Claim phrases that need a level, longest first so `empirically validated`
  /// is never half-replaced by the `validated` entry.
  static const List<ClaimPhrase> claimPhrases = [
    (
      pattern: r'empirically\s+validated',
      requires: EvidenceLevel.empiricallyValidated,
      repair: 'observed in the executed protocol run',
    ),
    (
      pattern: r'confirmed\s+on\s+real\s+data',
      requires: EvidenceLevel.empiricallyValidated,
      repair: 'observed in the executed protocol run',
    ),
    (
      pattern: r'verified\s+experimentally',
      requires: EvidenceLevel.runtimeVerified,
      repair: 'observed in the executed protocol run',
    ),
    (
      pattern: r'\bvalidated\b',
      requires: EvidenceLevel.runtimeVerified,
      repair: 'observed in the executed protocol run',
    ),
    (
      pattern: r'\bproves\b',
      requires: EvidenceLevel.runtimeVerified,
      repair: 'indicates',
    ),
    (
      pattern: r'تحقق\s+تجريبي[\u064B-\u0652]*ا',
      requires: EvidenceLevel.empiricallyValidated,
      repair: 'لوحظ في التشغيل المنفَّذ',
    ),
    (
      pattern: r'نتائج\s+مؤكدة',
      requires: EvidenceLevel.empiricallyValidated,
      repair: 'نتائج محسوبة',
    ),
    (
      pattern: r'م[\u064B-\u0652]*ثبت\s+عمليا[\u064B-\u0652]*',
      requires: EvidenceLevel.empiricallyValidated,
      repair: 'لوحظ في التشغيل المنفَّذ',
    ),
    (
      pattern: r'أ[\u064B-\u0652]*ثبت',
      requires: EvidenceLevel.runtimeVerified,
      repair: 'يبيّن',
    ),
  ];

  /// The level the certificate line in [text] declares, if any.
  static EvidenceLevel? declaredLevel(String text) {
    final flattened = decodeHtmlEntities(
      text.replaceAll(RegExp(r'<[^>]*>'), ' '),
    );
    final match = _evidenceDeclaration.firstMatch(flattened);
    if (match == null) return null;
    return EvidenceLevel.tryParse(match.group(1));
  }

  static const String _theoreticalRepair = 'proposed as a design hypothesis';

  /// Q38: a sentence may not claim more than the certificate allows. The
  /// deterministic repair softens the verb phrase to the certificate's wording;
  /// nothing else in the sentence is touched.
  static String _softenClaims(String html) {
    final level = declaredLevel(html);
    if (level == null) return html;
    return _mapText(html, (text) {
      if (text.trim().isEmpty) return text;
      return _splitSentences(text)
          .map((sentence) => _softenSentence(sentence, level))
          .join(' ');
    }, skipMath: true);
  }

  static String _softenSentence(String sentence, EvidenceLevel level) {
    var output = sentence;
    for (final phrase in claimPhrases) {
      if (level.allows(phrase.requires)) continue;
      final pattern = RegExp(phrase.pattern, caseSensitive: false);
      if (!pattern.hasMatch(output)) continue;
      final replacement = level == EvidenceLevel.theoretical
          ? _theoreticalRepair
          : phrase.repair;
      output = output.replaceAll(pattern, replacement);
    }
    return output;
  }

  static void _auditClaimStrength(
    String prose,
    void Function(String, String) fail,
  ) {
    final level = declaredLevel(prose);
    if (level == null) return;
    for (final sentence in _splitSentences(prose)) {
      for (final phrase in claimPhrases) {
        if (level.allows(phrase.requires)) continue;
        if (!RegExp(phrase.pattern, caseSensitive: false).hasMatch(sentence)) {
          continue;
        }
        final excerpt = sentence.trim();
        fail(
          'Q38',
          'claim above ${level.label}: “${excerpt.length <= 120 ? excerpt : '${excerpt.substring(0, 120)}…'}”',
        );
        return;
      }
    }
  }

  static List<String> _splitSentences(String text) => [
    for (final sentence in text.split(RegExp(r'(?<=[.!?؟])\s+')))
      if (sentence.trim().isNotEmpty) sentence,
  ];

  static void _auditOrphanHeadings(
    String html,
    void Function(String, String) fail,
  ) {
    for (final match in _heading.allMatches(html)) {
      final rest = html.substring(match.end).trimLeft();
      if (!_isOrphanHeading(rest)) continue;
      if (!(match.group(2) ?? '').contains('page-break-after')) {
        fail('Q21', 'heading left alone at the bottom of a page');
        return;
      }
    }
  }

  static void _auditFigures(String html, void Function(String, String) fail) {
    for (final figure in RegExp(
      r'<figure\b[^>]*>([\s\S]*?)</figure>',
      caseSensitive: false,
    ).allMatches(html)) {
      final caption = RegExp(
        r'<figcaption\b[^>]*>([\s\S]*?)</figcaption>',
        caseSensitive: false,
      ).firstMatch(figure.group(1)!);
      if (caption == null || _plain(caption.group(1) ?? '').isEmpty) {
        fail('Q22', 'a figure has no caption');
        return;
      }
    }
  }

  static final RegExp _placeholders = RegExp(
    r'\b(?:TBD|TODO|FIXME)\b|\[\[(?:cite|ref)\]\]|%[sd]\b',
  );

  static void _auditPlaceholders(String prose, void Function(String, String) fail) {
    final match = _placeholders.firstMatch(prose);
    if (match != null) fail('Q23', 'placeholder token ${match.group(0)}');
  }

  static final RegExp _badStatistic = RegExp(
    r'(?:=|:|≈|\bof\b)\s*(?:NaN|Inf|Infinity|None|null|undefined|-0\.0)\b'
    r'|\bNaN\b',
  );

  static void _auditStatistics(String prose, void Function(String, String) fail) {
    final match = _badStatistic.firstMatch(prose);
    if (match != null) fail('Q24', 'null/NaN printed as a statistic');
    if (_zeroP.hasMatch(prose)) {
      fail('Q25', 'a p-value printed as 0.00000');
    }
    for (final match in _impossibleP.allMatches(prose)) {
      final value = double.tryParse(match.group(1) ?? '');
      if (value != null && value > 1) {
        fail('Q25', 'impossible p-value ${match.group(1)}');
        break;
      }
    }
  }

  static void _auditDuplicates(String prose, void Function(String, String) fail) {
    // A heading ends a repetition run, exactly like the repair.
    final texts = <String>[];
    var duplicate = false;
    for (final segment in prose.split(RegExp(r'(?=<h[1-6]\b)'))) {
      String? previous;
      for (final match
          in RegExp(r'<p\b[^>]*>([\s\S]*?)</p>').allMatches(segment)) {
        final text = _plain(match.group(1)!);
        if (text.isEmpty) continue;
        if (previous != null && _similar(previous, text) > 0.9) {
          duplicate = true;
        }
        previous = text;
        texts.add(text);
      }
    }
    if (duplicate) fail('Q26', 'two adjacent paragraphs are duplicates');
    for (final text in texts) {
      final sentences = text
          .split(RegExp(r'(?<=[.!?])\s+'))
          .map((sentence) => sentence.trim().toLowerCase())
          .where((sentence) => sentence.length >= 40);
      final seen = <String>{};
      for (final sentence in sentences) {
        if (!seen.add(sentence)) {
          fail('Q27', 'a sentence repeats inside one paragraph');
          return;
        }
      }
    }
  }

  static void _auditHeadingHierarchy(
    String html,
    void Function(String, String) fail,
  ) {
    var previous = 1;
    for (final match in _heading.allMatches(html)) {
      final level = int.tryParse(match.group(1) ?? '2') ?? 2;
      if (level > 6) {
        fail('Q28', 'heading deeper than h6');
        return;
      }
      if (level > previous + 1) {
        fail('Q28', 'heading level jumps from h$previous to h$level');
        return;
      }
      previous = level;
    }
  }

  static void _auditToc(String html, void Function(String, String) fail) {
    final toc = _tocList.firstMatch(html);
    if (toc == null) return;
    final headings = {
      for (final match in _heading.allMatches(html))
        if ((match.group(1) ?? '') == '2') _tocKey(_plain(match.group(3) ?? '')),
    }..remove('');
    final entries = {
      for (final item in _tocItem.allMatches(toc.group(1) ?? ''))
        _tocKey(_plain(item.group(1) ?? '')),
    }..remove('');
    if (entries.isEmpty && headings.isEmpty) return;
    if (entries.difference(headings).isNotEmpty ||
        headings.difference(entries).isNotEmpty) {
      fail('Q29', 'the table of contents does not match the headings');
    }
  }

  static void _auditReferences(String prose, void Function(String, String) fail) {
    final match = _referencesBlock.firstMatch(prose);
    if (match == null) return;
    final numbers = [
      for (final entry in _numberedEntry.allMatches(match.group(2)!))
        int.tryParse(entry.group(1) ?? ''),
    ].whereType<int>().toList();
    for (var i = 0; i < numbers.length; i++) {
      if (numbers[i] != i + 1) {
        fail('Q30', 'reference numbering has a gap at ${numbers[i]}');
        return;
      }
    }
    if (RegExp(r'\*\*|__|`').hasMatch(match.group(2)!)) {
      fail('Q30', 'Markdown marker inside the bibliography');
    }
  }

  static final RegExp _danglingEnd = RegExp(
    r'(?:\b(?:and|or|of|the|to|with)|[(\[{])\s*$',
    caseSensitive: false,
  );

  static void _auditTruncation(String prose, void Function(String, String) fail) {
    final blocks = RegExp(
      r'<(?:p|li|h[1-6])\b[^>]*>([\s\S]*?)</(?:p|li|h[1-6])>',
      caseSensitive: false,
    ).allMatches(prose).toList();
    if (blocks.isEmpty) return;
    final last = _plain(blocks.last.group(1)!);
    if (last.isEmpty) return;
    if (_danglingEnd.hasMatch(last)) {
      fail('Q31', 'the chapter ends with a dangling connector');
    }
  }

  static void _auditTitle(String html, void Function(String, String) fail) {
    final titleMatch = RegExp(
      r'<title[^>]*>([\s\S]*?)</title>',
      caseSensitive: false,
    ).firstMatch(html);
    final title = _plain(titleMatch?.group(1) ?? '');
    if (title.isEmpty) return;
    final firstHeading = _heading.firstMatch(html);
    if (firstHeading == null || (firstHeading.group(1) ?? '') != '1') return;
    if (_plain(firstHeading.group(3) ?? '').toLowerCase() == title.toLowerCase()) {
      fail('Q33', 'the document title is repeated as the first heading');
    }
  }

  static void _auditMetadata(String html, void Function(String, String) fail) {
    // Only a full document carries export metadata; a body fragment audited on
    // its own owns neither a <title> nor an @page rule.
    final isDocument = html.contains('<head') || html.contains('@page');
    if (isDocument && !html.contains('<title')) {
      fail('Q34', 'the export has no document title');
    }
    for (final match in RegExp(
      r'@page\s*\{[^}]*size:\s*([^;}]+)',
      caseSensitive: false,
    ).allMatches(html)) {
      if (!match.group(1)!.trim().toUpperCase().startsWith(_a4)) {
        fail('Q34', 'the page size is not A4');
      }
    }
  }
}
