/// Gate G2: removing a citation must never leave broken prose.
///
/// The first real report proved the failure mode: `[1] demonstrates Bayesian
/// state-space estimation …` lost its marker during the citation audit and the
/// document shipped "Whereas demonstrates Bayesian …" together with "while
/// offers a quantum-Bayesian formalism". Dropping a marker is a text edit, so it
/// owns the grammar of the sentence it edits: this gate decides, deterministically,
/// whether the result is still a sentence and what to do when it is not.
library;

/// A reference that survived the citation audit and can carry a sentence.
class SentenceSurvivor {
  const SentenceSurvivor({
    required this.number,
    required this.attribution,
    required this.score,
  });

  final int number;

  /// `Author (Year)`.
  final String attribution;

  /// The support score the auditor computed for this sentence.
  final double score;
}

/// Why a sentence is still broken after a repair pass.
class CitationProseFinding {
  const CitationProseFinding({required this.sentence, required this.reason});

  final String sentence;
  final String reason;

  String describe() {
    final excerpt = sentence.trim();
    final short = excerpt.length <= 140
        ? excerpt
        : '${excerpt.substring(0, 140)}…';
    return '$reason — "$short"';
  }

  @override
  String toString() => describe();
}

abstract final class CitationSentenceRepair {
  /// Word order a sentence may never open with once its subject lost its marker.
  static const Set<String> brokenOpeners = {
    'whereas',
    'while',
    'and',
    'but',
    'as',
    'in',
    'also',
    'or',
    'أو',
    'بينما',
    'كما',
    'لكن',
  };

  /// Words a sentence may never end on: a clause that lost its verb.
  static const Set<String> danglingTail = {
    'and',
    'but',
    'while',
    'whereas',
    'as',
    'or',
    'of',
    'in',
    'with',
    'between',
    'by',
    'to',
    'than',
    'that',
    'which',
    'أو',
    'و',
    'بينما',
    'كما',
    'في',
    'من',
    'مع',
    'أن',
    'التي',
  };

  /// A justification of a cross-domain source. It is deleted whenever the
  /// source it justifies failed the topic gate: the writer may not argue a
  /// corruption index into an energy paper.
  static const List<String> crossDomainPhrases = [
    'cross-domain transferability',
    'cross domain transferability',
    'cross-domain transfer',
    'renders it applicable',
    'rendering it applicable',
    'transfers the same logic',
    'transferring the same logic',
    'showing cross-domain',
    'قابلية النقل بين المجالات',
    'قابلية النقل عبر المجالات',
    'ينقل المنطق نفسه',
  ];

  /// `while offers`, `whereas demonstrates`: a connector whose subject the
  /// citation pass deleted.
  static final RegExp _danglingConnectorVerb = RegExp(
    r'\b(while|whereas|and|but|as)\s+'
    r'(offers?|demonstrat\w*|shows?|shown|argues?|reports?|finds?|propos\w*|'
    r'suggests?|extends?|confirms?|provides?|establishes?|notes?|observes?)\b',
    caseSensitive: false,
  );

  static final RegExp _marker = RegExp(r'\[(\d{1,4})\](?!\()');
  static final RegExp _sentenceBreak = RegExp(r'(?<=[.!?؟])\s+');
  static final RegExp _fence = RegExp(r'^\s*```');
  static final RegExp _heading = RegExp(r'^\s{0,3}#{1,6}\s');
  static final RegExp _tableRow = RegExp(r'^\s*\|');
  static final RegExp _terminal = RegExp(r'[.!?؟]$');

  /// True when [sentence] is no longer a grammatical sentence.
  static bool looksBroken(String sentence) {
    final text = sentence.trim();
    if (text.isEmpty) return true;
    if (!_terminal.hasMatch(text)) return true;
    final words = _words(text);
    if (words.length < 4) return true;
    if (brokenOpeners.contains(words.first.toLowerCase())) return true;
    if (_danglingConnectorVerb.hasMatch(text)) return true;
    if (text.endsWith(',') || text.endsWith('،')) return true;
    final tail = words.last.toLowerCase().replaceAll(
      RegExp(r'[.,;:!?؟]+$'),
      '',
    );
    if (danglingTail.contains(tail)) return true;
    return false;
  }

  /// True when [sentence] argues that a source from another field transfers.
  static bool justifiesCrossDomain(String sentence) {
    final lower = sentence.toLowerCase();
    return crossDomainPhrases.any(lower.contains);
  }

  /// Removes the dead markers from [sentence] and repairs what their removal
  /// broke, in the order the gate prescribes:
  ///
  /// a) the sentence keeps a surviving marker → only the marker is removed;
  /// b) a surviving aligned reference supports the sentence → the sentence is
  ///    re-attributed to `Author (Year) [n]`;
  /// c) the dead marker sat in a subordinate clause → that clause is deleted;
  /// d) the sentence existed only to describe the dead reference → it is
  ///    deleted (an empty string).
  ///
  /// [survivors] are the references that passed both the topic gate and the
  /// support score, best score first.
  static String repair(
    String sentence, {
    required Set<int> deadNumbers,
    required List<SentenceSurvivor> survivors,
    double threshold = 0.30,
  }) {
    if (deadNumbers.isEmpty) return sentence;
    final stripped = _removeMarkers(sentence, deadNumbers);
    if (!looksBroken(stripped)) return stripped;
    // (b) re-attribution: only when a surviving aligned reference actually
    // supports this sentence.
    final best = _bestSurvivor(survivors, threshold);
    if (best != null && !justifiesCrossDomain(sentence)) {
      final reattributed = _reattribute(stripped, best);
      if (reattributed != null && !looksBroken(reattributed)) return reattributed;
    }
    // (c) the dead marker sat in a subordinate clause: keep the main clause.
    final mainClause = _mainClause(sentence);
    if (mainClause != null && !looksBroken(mainClause)) return mainClause;
    // (d) the sentence existed only to describe the dead reference.
    return '';
  }

  /// Reports every sentence that is still broken: a clause with no subject, a
  /// dangling connector or a bare comma. Empty for a clean document.
  static List<CitationProseFinding> audit(String text) {
    final findings = <CitationProseFinding>[];
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    var inFence = false;
    for (final line in lines) {
      if (_fence.hasMatch(line)) {
        inFence = !inFence;
        continue;
      }
      if (inFence || line.trim().isEmpty) continue;
      if (_heading.hasMatch(line) || _tableRow.hasMatch(line)) continue;
      if (line.contains('data:image') || line.trimLeft().startsWith('![')) {
        continue;
      }
      for (final sentence in line.split(_sentenceBreak)) {
        final reason = _reason(sentence);
        if (reason != null) {
          findings.add(CitationProseFinding(sentence: sentence.trim(), reason: reason));
        }
      }
    }
    return findings;
  }

  static String? _reason(String raw) {
    final sentence = raw.trim();
    if (sentence.isEmpty || _words(sentence).length < 3) return null;
    final words = _words(sentence);
    final first = words.first.toLowerCase().replaceAll(
      RegExp(r'^[^a-z\u0621-\u064A]+'),
      '',
    );
    if (brokenOpeners.contains(first) && words.length >= 3) {
      return 'sentence begins with "${words.first}"';
    }
    final connector = _danglingConnectorVerb.firstMatch(sentence);
    if (connector != null) {
      return 'dangling clause "${connector.group(1)} ${connector.group(2)}"';
    }
    if (_terminal.hasMatch(sentence)) {
      final tail = words.last.toLowerCase().replaceAll(
        RegExp(r'[.,;:!?؟]+$'),
        '',
      );
      if (danglingTail.contains(tail)) {
        return 'sentence ends with "${words.last}"';
      }
    }
    if (sentence.endsWith(',') || sentence.endsWith('،')) {
      return 'sentence ends with a bare comma';
    }
    return null;
  }

  static SentenceSurvivor? _bestSurvivor(
    List<SentenceSurvivor> survivors,
    double threshold,
  ) {
    SentenceSurvivor? best;
    for (final survivor in survivors) {
      if (survivor.score < threshold) continue;
      if (best == null || survivor.score > best.score) best = survivor;
    }
    return best;
  }

  /// Inserts `Author (Year)` for the lost subject and appends the new marker.
  static String? _reattribute(String sentence, SentenceSurvivor survivor) {
    final attribution = survivor.attribution.trim();
    if (attribution.isEmpty) return null;
    final body = sentence.trim().replaceFirst(RegExp(r'[.!?؟]$'), '').trim();
    if (body.isEmpty) return null;
    final withSubject = '$attribution $body';
    return '${_appendMarker(withSubject, survivor.number)}.';
  }

  /// The main clause of a sentence whose subordinate clause lost its subject.
  static String? _mainClause(String sentence) {
    final cuts = [
      sentence.indexOf(', which'),
      sentence.indexOf(', while'),
      sentence.indexOf(', whereas'),
      sentence.indexOf(', and'),
      sentence.indexOf('، بينما'),
      sentence.indexOf('، كما'),
    ].where((index) => index > 0).toList()..sort();
    if (cuts.isEmpty) return null;
    final head = sentence.substring(0, cuts.first).trim();
    if (_words(head).length < 4) return null;
    return _terminal.hasMatch(head) ? head : '$head.';
  }

  static String _appendMarker(String body, int number) {
    final trimmed = body.trimRight();
    if (trimmed.endsWith('[$number]')) return trimmed;
    return '$trimmed [$number]';
  }

  static String _removeMarkers(String sentence, Set<int> numbers) {
    var text = sentence;
    for (final number in numbers) {
      text = text.replaceAll(RegExp('\\s*\\[$number\\](?!\\()'), '');
    }
    return text
        .replaceAllMapped(RegExp(r'[ \t]+([.,;:])'), (match) => match.group(1)!)
        .replaceAllMapped(RegExp(r'[ \t]+([،؛])'), (match) => match.group(1)!)
        .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
        .trim();
  }

  static List<String> _words(String sentence) => sentence
      .trim()
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toList();

  /// Every in-text marker number in [sentence].
  static Set<int> markersIn(String sentence) => {
    for (final match in _marker.allMatches(sentence))
      int.tryParse(match.group(1)!) ?? 0,
  };
}
