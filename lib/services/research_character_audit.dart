/// Glyph coverage of the bundled fonts (rule Q11).
///
/// The PDF renderer is an HTML engine: a code point the embedded font has no
/// glyph for prints as a tofu box. This audit parses the `cmap` table of the
/// TTFs in `assets/fonts/` (formats 4 and 12), reports every uncovered code
/// point of a document and repairs it deterministically.
library;

import 'dart:typed_data';

/// The glyph table of one font file.
class FontCoverage {
  const FontCoverage(
    this.family,
    this._format4,
    this._format12, [
    this._explicit,
  ]);

  /// A coverage built from an explicit code point set (tests and previews).
  FontCoverage.explicit(this.family, Set<int> codePoints)
    : _format4 = null,
      _format12 = null,
      _explicit = codePoints;

  final String family;
  final CmapFormat4? _format4;
  final CmapFormat12? _format12;
  final Set<int>? _explicit;

  bool get isEmpty => _format4 == null && _format12 == null && _explicit == null;

  static FontCoverage empty(String family) =>
      FontCoverage(family, null, null);

  /// Parses the `cmap` table of [bytes]; never throws.
  factory FontCoverage.parse(String family, Uint8List bytes) {
    try {
      final data = ByteData.sublistView(bytes);
      final table = _findTable(data, 'cmap');
      if (table == null) return FontCoverage.empty(family);
      final numTables = data.getUint16(table + 2);
      CmapFormat4? format4;
      CmapFormat12? format12;
      for (var i = 0; i < numTables; i++) {
        final record = table + 4 + i * 8;
        final platform = data.getUint16(record);
        final encoding = data.getUint16(record + 2);
        final offset = table + data.getUint32(record + 4);
        final format = data.getUint16(offset);
        if (format == 12 && platform == 3 && encoding == 10) {
          format12 ??= CmapFormat12.parse(data, offset);
        } else if (format == 4 &&
            (platform == 3 && encoding == 1 || platform == 0)) {
          format4 ??= CmapFormat4.parse(data, offset);
        }
      }
      return FontCoverage(family, format4, format12);
    } on Object {
      return FontCoverage.empty(family);
    }
  }

  /// True when the font maps [codePoint] to a real glyph.
  bool covers(int codePoint) => glyphFor(codePoint) != 0;

  /// The glyph id of [codePoint], `0` when the font has no glyph.
  int glyphFor(int codePoint) {
    final explicit = _explicit;
    if (explicit != null) return explicit.contains(codePoint) ? 1 : 0;
    final wide = _format12;
    if (wide != null) return wide.glyphFor(codePoint);
    final narrow = _format4;
    if (narrow != null) return narrow.glyphFor(codePoint);
    return 0;
  }

  static int? _findTable(ByteData data, String tag) {
    final numTables = data.getUint16(4);
    for (var i = 0; i < numTables; i++) {
      final record = 12 + i * 16;
      final name = String.fromCharCodes([
        data.getUint8(record),
        data.getUint8(record + 1),
        data.getUint8(record + 2),
        data.getUint8(record + 3),
      ]);
      if (name == tag) return data.getUint32(record + 8);
    }
    return null;
  }
}

class CmapFormat4 {
  CmapFormat4(this._data, this._segments);

  final ByteData _data;
  final List<int> _segments;

  static CmapFormat4? parse(ByteData data, int offset) {
    try {
      final segCount = data.getUint16(offset + 6) ~/ 2;
      return CmapFormat4(data, [offset, segCount]);
    } on Object {
      return null;
    }
  }

  int glyphFor(int codePoint) {
    final offset = _segments.first;
    final segCount = _segments.last;
    final endCodes = offset + 14;
    final startCodes = endCodes + segCount * 2 + 2;
    final deltas = startCodes + segCount * 2;
    final rangeOffsets = deltas + segCount * 2;
    for (var i = 0; i < segCount; i++) {
      final end = _data.getUint16(endCodes + i * 2);
      if (codePoint > end) continue;
      final start = _data.getUint16(startCodes + i * 2);
      if (codePoint < start) return 0;
      final delta = _data.getInt16(deltas + i * 2);
      final rangeOffset = _data.getUint16(rangeOffsets + i * 2);
      if (rangeOffset == 0) return (codePoint + delta) & 0xFFFF;
      final glyphAddress =
          rangeOffsets + i * 2 + rangeOffset + (codePoint - start) * 2;
      final glyph = _data.getUint16(glyphAddress);
      if (glyph == 0) return 0;
      return (glyph + delta) & 0xFFFF;
    }
    return 0;
  }
}

class CmapFormat12 {
  CmapFormat12(this.groups);

  final List<({int start, int end, int glyph})> groups;

  static CmapFormat12? parse(ByteData data, int offset) {
    try {
      final count = data.getUint32(offset + 12);
      return CmapFormat12([
        for (var i = 0; i < count; i++)
          (
            start: data.getUint32(offset + 16 + i * 12),
            end: data.getUint32(offset + 20 + i * 12),
            glyph: data.getUint32(offset + 24 + i * 12),
          ),
      ]);
    } on Object {
      return null;
    }
  }

  int glyphFor(int codePoint) {
    for (final group in groups) {
      if (codePoint < group.start) return 0;
      if (codePoint <= group.end) return group.glyph + codePoint - group.start;
    }
    return 0;
  }
}

/// What the character audit found in one text.
class CharacterAuditReport {
  const CharacterAuditReport({
    required this.uncovered,
    required this.repaired,
    required this.stripped,
  });

  const CharacterAuditReport.empty()
    : uncovered = const [],
      repaired = const [],
      stripped = const [];

  /// Code points no embedded font covers.
  final List<int> uncovered;

  /// Code points replaced by a safe equivalent.
  final List<int> repaired;

  /// Code points that had to be dropped.
  final List<int> stripped;

  bool get isClean => uncovered.isEmpty;

  List<String> get violations => [
    for (final codePoint in uncovered) 'U+${_hex(codePoint)} has no glyph',
  ];

  static String _hex(int codePoint) =>
      codePoint.toRadixString(16).toUpperCase().padLeft(4, '0');
}

/// Rules Q8, Q9, Q10 and Q11: glyph coverage, punctuation, invisible
/// characters and the repair chain.
abstract final class ResearchCharacterAudit {
  /// Substitutions that keep the meaning and are covered by every text font.
  static const Map<int, String> safeReplacements = {
    0x2212: '-', // unicode minus
    0x2018: "'", // left single quote
    0x2019: "'", // right single quote
    0x201A: "'",
    0x201B: "'",
    0x201C: '"', // left double quote
    0x201D: '"', // right double quote
    0x201E: '"',
    0x2013: '-', // en dash
    0x2014: '-', // em dash
    0x2010: '-',
    0x2011: '-',
    0x00A0: ' ', // no-break space
    0x2026: '...', // ellipsis
  };

  /// Code points removed without a replacement.
  static const Set<int> removedCodePoints = {
    0x200B, // zero width space
    0x200C,
    0x200D,
    0x2060,
    0xFEFF,
    0x00AD, // soft hyphen
  };

  /// Audits [text] against [fonts]; uncovered code points are reported.
  static CharacterAuditReport audit(
    String text, {
    required List<FontCoverage> fonts,
  }) {
    if (fonts.isEmpty || fonts.every((font) => font.isEmpty)) {
      return const CharacterAuditReport.empty();
    }
    final uncovered = <int>{};
    for (final rune in text.runes) {
      if (_ignored(rune)) continue;
      if (fonts.any((font) => font.covers(rune))) continue;
      uncovered.add(rune);
    }
    final sorted = uncovered.toList()..sort();
    return CharacterAuditReport(
      uncovered: sorted,
      repaired: const [],
      stripped: const [],
    );
  }

  /// The repair chain: a safe equivalent first, then a fallback family, then a
  /// strip that is recorded as a violation.
  static ({String text, CharacterAuditReport report}) repair(
    String text, {
    required List<FontCoverage> fonts,
    String fallbackFamily = 'ZakerlyText',
  }) {
    if (fonts.isEmpty || fonts.every((font) => font.isEmpty)) {
      return (text: text, report: const CharacterAuditReport.empty());
    }
    final repaired = <int>{};
    final stripped = <int>{};
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      // Q10: an invisible character is dropped, never forwarded to the reader.
      if (removedCodePoints.contains(rune)) continue;
      if (_ignored(rune) || fonts.any((font) => font.covers(rune))) {
        buffer.writeCharCode(rune);
        continue;
      }
      final replacement = safeReplacements[rune];
      if (replacement != null) {
        buffer.write(replacement);
        repaired.add(rune);
        continue;
      }
      if (fonts.any((font) => font.family == fallbackFamily && font.covers(rune))) {
        buffer.writeCharCode(rune);
        continue;
      }
      stripped.add(rune);
    }
    final covered = audit(buffer.toString(), fonts: fonts);
    return (
      text: buffer.toString(),
      report: CharacterAuditReport(
        uncovered: covered.uncovered,
        repaired: repaired.toList()..sort(),
        stripped: stripped.toList()..sort(),
      ),
    );
  }

  static bool _ignored(int rune) =>
      rune == 0x0A ||
      rune == 0x0D ||
      rune == 0x09 ||
      rune < 0x20 ||
      removedCodePoints.contains(rune);
}
