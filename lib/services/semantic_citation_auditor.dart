/// Deterministic semantic citation audit (no model call).
///
/// One synthesised digest is injected into every chapter prompt, so any sentence
/// of the digest can be cited to support any claim. For every in-text `[n]` the
/// carrying sentence is scored against the reference's own vocabulary, and the
/// reference itself is gated against the research topic (gate G1, shared with
/// the dataset alignment auditor).
///
/// A reference is rejected in two ways:
///
/// * `OFF_TOPIC` — its title, venue and snippet share no topic term with the
///   research topic, or name a macro-economic indicator. Every marker of that
///   reference leaves the document and the entry leaves the bibliography.
/// * `WEAK_SUPPORT` — it passes the topic gate but the carrying sentence does
///   not use it (score below [SemanticCitationAuditor.threshold]).
///
/// Score: `|sentence ∩ reference| / min(|sentence|, |reference|)` over stemmed
/// content tokens (stop words dropped), i.e. how much of the reference the claim
/// actually uses. A related pair scores ≥ 0.5; an unrelated pair scores 0.
///
/// Removing a marker is a text edit, so the repair of the carrying sentence is
/// delegated to [CitationSentenceRepair] (gate G2): a citation removal may never
/// leave a sentence without its subject.
library;

import 'citation_sentence_repair.dart';
import 'topic_alignment.dart';

/// Why the auditor refused one reference.
enum CitationRejection {
  offTopic('OFF_TOPIC'),
  weakSupport('WEAK_SUPPORT');

  const CitationRejection(this.code);

  final String code;
}

/// One bibliography entry as the auditor needs it.
class CitationReference {
  const CitationReference({
    required this.number,
    required this.title,
    this.venue = '',
    this.snippet = '',
    this.author = '',
    this.year,
  });

  final int number;
  final String title;
  final String venue;
  final String snippet;

  /// First author family name, used for the `Author (Year)` re-attribution.
  final String author;
  final int? year;

  /// The text the topic gate reads: the title, the venue and the snippet.
  String get topicText => [
    title,
    venue,
    snippet,
  ].where((part) => part.trim().isNotEmpty).join(' · ');

  /// `Author (Year)`, or `(Year)`, or empty when neither is known.
  String get attribution {
    final name = author.trim();
    final stamp = year == null ? '' : '($year)';
    if (name.isEmpty) return stamp;
    return '$name $stamp'.trim();
  }
}

/// One citation the auditor refused.
class CitationAuditHit {
  const CitationAuditHit({
    required this.reference,
    required this.sentence,
    required this.score,
    this.kind = CitationRejection.weakSupport,
    this.topicTerms = const [],
    this.referenceTerms = const [],
  });

  final int reference;
  final String sentence;
  final double score;
  final CitationRejection kind;

  /// Ontology terms of the research topic.
  final List<String> topicTerms;

  /// Ontology terms of the refused reference.
  final List<String> referenceTerms;

  String describe() {
    final excerpt = sentence.trim();
    final short = excerpt.length <= 140
        ? excerpt
        : '${excerpt.substring(0, 140)}…';
    if (kind == CitationRejection.offTopic) {
      final topic = topicTerms.isEmpty ? '—' : topicTerms.join(', ');
      final reference = referenceTerms.isEmpty ? '—' : referenceTerms.join(', ');
      return '[$reference] OFF_TOPIC (topic terms: $topic · reference terms: '
          '$reference) score ${score.toStringAsFixed(2)} — "$short"';
    }
    return '[$reference] score ${score.toStringAsFixed(2)} — "$short"';
  }

  Map<String, dynamic> toJson() => {
    'reference': reference,
    'kind': kind.code,
    'score': double.parse(score.toStringAsFixed(4)),
    'sentence': sentence,
    'topicTerms': topicTerms,
    'referenceTerms': referenceTerms,
  };
}

/// The developer-facing outcome of one citation audit.
class CitationAuditReport {
  const CitationAuditReport({
    this.citationsChecked = 0,
    this.unsupported = const [],
    this.offTopic = const [],
    this.weakSupport = const [],
    this.neverCited = const [],
    this.supportedNumbers = const [],
    this.proseFindings = const [],
    this.topicGateActive = false,
    this.repairedSentences = 0,
  });

  static const CitationAuditReport empty = CitationAuditReport();

  final int citationsChecked;

  /// Every refused citation, both kinds.
  final List<CitationAuditHit> unsupported;
  final List<CitationAuditHit> offTopic;
  final List<CitationAuditHit> weakSupport;
  final List<int> neverCited;
  final List<int> supportedNumbers;

  /// Sentences a citation removal still left ungrammatical (gate G2).
  final List<CitationProseFinding> proseFindings;

  final bool topicGateActive;

  /// Sentences a citation removal had to rewrite or delete.
  final int repairedSentences;

  /// The references that passed both the topic gate and the support score: the
  /// only numbers that may bind a claim (gate G3).
  List<int> get survivingNumbers => supportedNumbers;

  bool get isClean =>
      unsupported.isEmpty && neverCited.isEmpty && proseFindings.isEmpty;

  String summary({required bool isEnglish}) => isEnglish
      ? 'Semantic citation audit: $citationsChecked checked · '
            '${offTopic.length} off-topic · ${weakSupport.length} weak support '
            '(marker removed) · ${neverCited.length} never cited · '
            '${proseFindings.length} broken sentence(s) · '
            '$repairedSentences repaired'
      : 'تدقيق الإحالات الدلالي: $citationsChecked مفحوص · '
            '${offTopic.length} خارج الموضوع · ${weakSupport.length} دعم ضعيف '
            '(أُزيل الوسم) · ${neverCited.length} غير مُستشهد به · '
            '${proseFindings.length} جملة مكسورة';

  Map<String, dynamic> toJson() => {
    'citationsChecked': citationsChecked,
    'topicGateActive': topicGateActive,
    'unsupported': [for (final hit in unsupported) hit.toJson()],
    'offTopic': [for (final hit in offTopic) hit.toJson()],
    'weakSupport': [for (final hit in weakSupport) hit.toJson()],
    'neverCited': neverCited,
    'supported': supportedNumbers,
    'repairedSentences': repairedSentences,
    'proseFindings': [
      for (final finding in proseFindings)
        {'sentence': finding.sentence, 'reason': finding.reason},
    ],
  };
}

class SemanticCitationAuditor {
  const SemanticCitationAuditor({
    this.threshold = 0.30,
    this.snippetTokens = 60,
  });

  /// Minimum score a claim needs from its reference.
  final double threshold;

  /// Upper bound on snippet tokens, so a long harvest cannot dilute the score.
  final int snippetTokens;

  static final RegExp _fence = RegExp(r'^\s*```');
  static final RegExp _citation = RegExp(r'\[(\d{1,4})\](?!\()');
  static final RegExp _sentenceBreak = RegExp(r'(?<=[.!?؟])\s+');
  static final RegExp _word = RegExp(r'[\p{L}\p{N}]+', unicode: true);

  static const Set<String> stopWords = {
    'the', 'and', 'for', 'with', 'that', 'this', 'these', 'those', 'from',
    'were', 'was', 'are', 'has', 'have', 'had', 'not', 'but', 'its', 'their',
    'they', 'them', 'than', 'then', 'when', 'which', 'while', 'into', 'such',
    'also', 'can', 'may', 'more', 'most', 'using', 'used', 'use', 'one', 'two',
    'our', 'you', 'your', 'all', 'any', 'each', 'per', 'via', 'been', 'both',
    'about', 'over', 'under', 'between', 'shows', 'show', 'shown', 'based',
    'propose', 'proposed', 'model', 'models', 'result', 'results',
    'study', 'studies', 'paper', 'approach', 'method', 'methods',
  };

  /// Content tokens of [text], stemmed and lower-cased.
  static Set<String> tokens(String text) {
    final result = <String>{};
    for (final match in _word.allMatches(text.toLowerCase())) {
      final stem = _stem(match.group(0)!);
      if (stem == null || stem.length <= 2 || stopWords.contains(stem)) {
        continue;
      }
      result.add(stem);
    }
    return result;
  }

  /// A deliberately small, deterministic stemmer: plurals and the two suffixes
  /// that separate a claim verb from a title noun.
  static String? _stem(String raw) {
    var word = raw;
    if (word.length > 5 && word.endsWith('ing')) {
      word = word.substring(0, word.length - 3);
    } else if (word.length > 5 && word.endsWith('ies')) {
      word = '${word.substring(0, word.length - 3)}y';
    } else if (word.length > 4 && word.endsWith('ed')) {
      word = word.substring(0, word.length - 2);
    } else if (word.length > 4 && word.endsWith('es')) {
      word = word.substring(0, word.length - 2);
    } else if (word.length > 3 &&
        word.endsWith('s') &&
        !word.endsWith('ss') &&
        !word.endsWith('us')) {
      word = word.substring(0, word.length - 1);
    }
    return word.isEmpty ? null : word;
  }

  /// The reference vocabulary: its title plus a bounded snippet head.
  Set<String> _referenceTokens(CitationReference reference) {
    final title = tokens(reference.title);
    if (title.length >= 3) return title;
    final snippet = _word
        .allMatches(reference.snippet.toLowerCase())
        .take(snippetTokens)
        .map((match) => match.group(0)!)
        .join(' ');
    return {...title, ...tokens(snippet)};
  }

  /// How much of the reference the sentence uses.
  double score(String sentence, CitationReference reference) {
    final claim = tokens(sentence);
    final referenceTokens = _referenceTokens(reference);
    if (claim.isEmpty || referenceTokens.isEmpty) return 0;
    final shared = claim.where(referenceTokens.contains).length;
    if (shared == 0) return 0;
    final smaller = claim.length < referenceTokens.length
        ? claim.length
        : referenceTokens.length;
    return (shared / smaller).clamp(0.0, 1.0);
  }

  /// Removes the markers a reference cannot support, removes the references the
  /// topic gate refuses, repairs the sentences the removals broke and reports
  /// every direction of the mismatch.
  ({String text, CitationAuditReport report}) audit(
    String document, {
    required List<CitationReference> references,
    String topic = '',
  }) {
    if (document.isEmpty || references.isEmpty) {
      return (text: document, report: CitationAuditReport.empty);
    }
    final byNumber = {for (final ref in references) ref.number: ref};
    // Gate G1 — the topic gate decides eligibility before any score is read.
    final topicVerdicts = <int, TopicVerdict>{};
    final offTopicNumbers = <int>{};
    final offTopicHits = <CitationAuditHit>[];
    for (final reference in references) {
      final verdict = TopicAlignment.evaluate(
        topic: topic,
        text: reference.topicText,
      );
      topicVerdicts[reference.number] = verdict;
      if (!verdict.aligned) {
        offTopicNumbers.add(reference.number);
        offTopicHits.add(
          CitationAuditHit(
            reference: reference.number,
            sentence: '',
            score: 0,
            kind: CitationRejection.offTopic,
            topicTerms: verdict.topicTerms,
            referenceTerms: verdict.textTerms,
          ),
        );
      }
    }
    final hits = <CitationAuditHit>[];
    final supported = <int>{};
    final cited = <int>{};
    var checked = 0;
    var repairedSentences = 0;
    final lines = document.replaceAll('\r\n', '\n').split('\n');
    var inFence = false;
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (_fence.hasMatch(line)) {
        inFence = !inFence;
        continue;
      }
      if (inFence || line.trim().isEmpty) continue;
      // A table cell is not a claim sentence.
      if (line.trimLeft().startsWith('|')) {
        for (final match in _citation.allMatches(line)) {
          final number = int.tryParse(match.group(1)!) ?? 0;
          if (byNumber.containsKey(number)) cited.add(number);
        }
        continue;
      }
      if (!_citation.hasMatch(line)) continue;
      final sentences = line.split(_sentenceBreak);
      final kept = <String>[];
      for (final sentence in sentences) {
        if (!_citation.hasMatch(sentence)) {
          kept.add(sentence);
          continue;
        }
        final dead = <int>{};
        final survivors = <SentenceSurvivor>[];
        for (final match in _citation.allMatches(sentence)) {
          final number = int.tryParse(match.group(1)!) ?? 0;
          final reference = byNumber[number];
          if (reference == null) continue;
          cited.add(number);
          checked++;
          if (offTopicNumbers.contains(number)) {
            dead.add(number);
            continue;
          }
          final value = score(sentence, reference);
          if (value >= threshold) {
            supported.add(number);
            survivors.add(
              SentenceSurvivor(
                number: number,
                attribution: reference.attribution,
                score: value,
              ),
            );
            continue;
          }
          dead.add(number);
          final verdict = topicVerdicts[number] ?? TopicVerdict.inactive;
          hits.add(
            CitationAuditHit(
              reference: number,
              sentence: sentence.trim(),
              score: value,
              kind: CitationRejection.weakSupport,
              topicTerms: verdict.topicTerms,
              referenceTerms: verdict.textTerms,
            ),
          );
        }
        if (dead.isEmpty) {
          kept.add(sentence);
          continue;
        }
        if (CitationSentenceRepair.justifiesCrossDomain(sentence) &&
            CitationSentenceRepair.markersIn(sentence).every(dead.contains)) {
          // A cross-domain justification of a refused source is never kept.
          continue;
        }
        final repaired = CitationSentenceRepair.repair(
          sentence,
          deadNumbers: dead,
          survivors: survivors,
          threshold: threshold,
        );
        repairedSentences++;
        if (repaired.trim().isNotEmpty) kept.add(repaired);
      }
      lines[index] = kept.join(' ');
    }
    final text = lines.join('\n');
    final neverCited = [
      for (final reference in references)
        if (!cited.contains(reference.number)) reference.number,
    ];
    return (
      text: text,
      report: CitationAuditReport(
        citationsChecked: checked,
        unsupported: [...offTopicHits, ...hits],
        offTopic: offTopicHits,
        weakSupport: hits,
        neverCited: neverCited,
        supportedNumbers: supported.toList()..sort(),
        proseFindings: CitationSentenceRepair.audit(text),
        topicGateActive: TopicAlignment.researchDomain(topic: topic).isKnown,
        repairedSentences: repairedSentences,
      ),
    );
  }
}
