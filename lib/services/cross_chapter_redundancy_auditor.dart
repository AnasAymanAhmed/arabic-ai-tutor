/// One pair of sections that share too much material.
class RedundancyPair {
  const RedundancyPair({
    required this.first,
    required this.second,
    required this.overlap,
  });

  /// 1-based section number of the earlier section.
  final int first;

  /// 1-based section number of the later section.
  final int second;

  /// Share of the later section's prose that duplicates the earlier one.
  final double overlap;
}

class RedundancyReport {
  const RedundancyReport({
    this.maxOverlapBefore = 0,
    this.maxOverlapAfter = 0,
    this.pairs = const [],
    this.replacedParagraphs = 0,
    this.checked = false,
  });

  final double maxOverlapBefore;
  final double maxOverlapAfter;
  final List<RedundancyPair> pairs;
  final int replacedParagraphs;
  final bool checked;

  /// The publishing threshold: two sections may not repeat more than a quarter
  /// of their prose.
  static const double threshold = 0.25;

  bool get passes => maxOverlapAfter <= threshold;

  String get status => !checked
      ? 'N/A'
      : passes
      ? 'PASS'
      : 'WARN';

  int get percentBefore => (maxOverlapBefore * 100).round();

  int get percentAfter => (maxOverlapAfter * 100).round();

  String summary({required bool isEnglish}) => isEnglish
      ? 'peak overlap $percentBefore% → $percentAfter% after '
            '$replacedParagraphs duplicated paragraph(s) were replaced'
      : 'أقصى تراكب $percentBefore٪ ← $percentAfter٪ بعد استبدال '
            '$replacedParagraphs فقرة مكررة';

  List<String> detailLines({required bool isEnglish}) => [
    for (final pair in pairs)
      isEnglish
          ? 'Sections ${pair.first} ↔ ${pair.second} still share '
                '${(pair.overlap * 100).round()}% of the prose'
          : 'القسمان ${pair.first} ↔ ${pair.second} ما زالا يتشاركان '
                '${(pair.overlap * 100).round()}٪ من النص',
  ];
}

/// Deterministic redundancy guard for the chapters of one report.
///
/// Duplicate paragraphs are detected with word shingles, so the comparison is
/// exact and reproducible. The repair is deterministic too: the later section
/// keeps a cross-reference back to the section that owns the material instead
/// of repeating it, which is what a copy editor would do — no model request is
/// spent on the fix.
class CrossChapterRedundancyAuditor {
  const CrossChapterRedundancyAuditor();

  static const int _shingleSize = 5;
  static const int _minParagraphWords = 25;

  /// A paragraph at or above this shingle overlap is a near-duplicate.
  static const double _duplicateThreshold = 0.6;

  ({Map<int, String> chapters, RedundancyReport report}) repair({
    required Map<int, String> chapters,
    required bool isEnglish,
  }) {
    final indices = chapters.keys.toList()..sort();
    if (indices.length < 2) {
      return (
        chapters: chapters,
        report: const RedundancyReport(checked: true),
      );
    }
    final paragraphs = <int, List<String>>{
      for (final index in indices) index: _paragraphs(chapters[index] ?? ''),
    };
    final before = _peakOverlap(paragraphs);
    final repaired = <int, String>{
      for (final index in indices) index: chapters[index] ?? '',
    };
    var replaced = 0;
    for (var i = 0; i < indices.length; i++) {
      for (var j = i + 1; j < indices.length; j++) {
        final owner = indices[i];
        final later = indices[j];
        final ownerShingles = _chapterShingles(paragraphs[owner]!);
        final laterParagraphs = paragraphs[later]!;
        if (laterParagraphs.isEmpty || ownerShingles.isEmpty) continue;
        final kept = <String>[];
        final moved = <String>[];
        for (final paragraph in laterParagraphs) {
          if (_isDuplicate(paragraph, ownerShingles)) {
            moved.add(paragraph);
          } else {
            kept.add(paragraph);
          }
        }
        if (moved.isEmpty) continue;
        replaced += moved.length;
        kept.add(_crossReference(first: owner + 1, isEnglish: isEnglish));
        repaired[later] = kept.join('\n\n');
        paragraphs[later] = kept;
      }
    }
    return (
      chapters: repaired,
      report: RedundancyReport(
        maxOverlapBefore: before,
        maxOverlapAfter: _peakOverlap(paragraphs),
        pairs: _pairs(paragraphs),
        replacedParagraphs: replaced,
        checked: true,
      ),
    );
  }

  static String _crossReference({
    required int first,
    required bool isEnglish,
  }) => isEnglish
      ? '> Cross-reference: the argument above is developed in full in '
            'Section $first; it is not repeated here.'
      : '> إحالة مرجعية: عُرضت هذه الحجة بتفصيلها في القسم $first، ولم تُكرَّر '
            'هنا التزامًا بقاعدة عدم التكرار بين الفصول.';

  static List<String> _paragraphs(String chapter) {
    final blocks = <String>[];
    final buffer = StringBuffer();
    var inFence = false;
    for (final line in chapter.replaceAll('\r\n', '\n').split('\n')) {
      if (line.trimLeft().startsWith('```')) {
        inFence = !inFence;
        buffer.writeln(line);
        continue;
      }
      if (inFence) {
        buffer.writeln(line);
        continue;
      }
      if (line.trim().isEmpty) {
        if (buffer.toString().trim().isNotEmpty) {
          blocks.add(buffer.toString().trim());
        }
        buffer.clear();
        continue;
      }
      buffer.writeln(line);
    }
    if (buffer.toString().trim().isNotEmpty) {
      blocks.add(buffer.toString().trim());
    }
    return [
      for (final block in blocks)
        if (_isProseParagraph(block)) block,
    ];
  }

  static bool _isProseParagraph(String block) {
    if (block.startsWith('```')) return false;
    if (block.startsWith('#')) return false;
    if (block.startsWith('|')) return false;
    if (block.startsWith('>')) return false;
    return _words(block).length >= _minParagraphWords;
  }

  static bool _isDuplicate(String paragraph, Set<String> ownerShingles) {
    final shingles = _shingles(paragraph);
    if (shingles.isEmpty) return false;
    final shared = shingles.where(ownerShingles.contains).length;
    return shared / shingles.length >= _duplicateThreshold;
  }

  static Set<String> _chapterShingles(List<String> paragraphs) => {
    for (final paragraph in paragraphs) ..._shingles(paragraph),
  };

  static Set<String> _shingles(String paragraph) {
    final words = _words(paragraph);
    if (words.length < _shingleSize) return const {};
    final shingles = <String>{};
    for (var i = 0; i + _shingleSize <= words.length; i++) {
      shingles.add(words.sublist(i, i + _shingleSize).join(' '));
    }
    return shingles;
  }

  static List<String> _words(String text) => [
    for (final match in RegExp(
      r'[\u0621-\u064A]+|[A-Za-z][A-Za-z\-]+',
    ).allMatches(text.toLowerCase()))
      match.group(0)!,
  ];

  static double _peakOverlap(Map<int, List<String>> paragraphs) {
    final pairs = _pairs(paragraphs);
    if (pairs.isEmpty) return 0;
    return pairs.first.overlap;
  }

  static List<RedundancyPair> _pairs(Map<int, List<String>> paragraphs) {
    final pairs = <RedundancyPair>[];
    final indices = paragraphs.keys.toList()..sort();
    for (var i = 0; i < indices.length; i++) {
      for (var j = i + 1; j < indices.length; j++) {
        final first = paragraphs[indices[i]]!;
        final second = paragraphs[indices[j]]!;
        if (first.isEmpty || second.isEmpty) continue;
        final firstShingles = _chapterShingles(first);
        var sharedWords = 0;
        var totalWords = 0;
        for (final paragraph in second) {
          final words = _words(paragraph).length;
          totalWords += words;
          if (_isDuplicate(paragraph, firstShingles)) sharedWords += words;
        }
        if (totalWords == 0) continue;
        final overlap = sharedWords / totalWords;
        if (overlap <= 0) continue;
        pairs.add(
          RedundancyPair(
            first: indices[i] + 1,
            second: indices[j] + 1,
            overlap: overlap,
          ),
        );
      }
    }
    pairs.sort((a, b) => b.overlap.compareTo(a.overlap));
    return pairs;
  }
}
