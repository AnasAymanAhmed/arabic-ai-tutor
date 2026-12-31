import '../../models/research_evidence_drawer.dart';

/// One explicit relationship edge of the literature knowledge graph.
class KnowledgeEdge {
  const KnowledgeEdge({
    required this.citation,
    required this.source,
    required this.relation,
    required this.claim,
    this.reason,
  });

  /// Bibliography marker such as `[3]`.
  final String citation;
  final String source;
  final String relation;
  final String claim;
  final String? reason;

  bool get challenges => relation == edgeChallenges;

  static const String edgeSupports = 'supports';
  static const String edgeChallenges = 'challenges';

  String toLine({required bool isEnglish}) {
    final tail = reason == null ? '' : ' ${reason!}';
    return isEnglish
        ? '$citation $source $relation: "$claim"$tail'
        : '$citation $source ${relation == edgeChallenges ? 'يعارض' : 'يدعم'}: '
              '«$claim»$tail';
  }
}

/// Engine 2's knowledge graph: the literature synthesis is written as a set of
/// relationship edges — who supports a claim, who challenges it and why — plus
/// the synthesized gap those edges expose.
class KnowledgeGraph {
  const KnowledgeGraph({
    this.edges = const [],
    this.synthesizedGap = '',
    this.topic = '',
  });

  static const KnowledgeGraph empty = KnowledgeGraph();

  final List<KnowledgeEdge> edges;
  final String synthesizedGap;
  final String topic;

  bool get isEmpty => edges.isEmpty && synthesizedGap.trim().isEmpty;

  List<KnowledgeEdge> get challenges => [
    for (final edge in edges)
      if (edge.challenges) edge,
  ];

  String toMarkdown({required bool isEnglish}) {
    if (isEmpty) return '';
    final buffer = StringBuffer()
      ..writeln(
        isEnglish
            ? '#### Relationship graph of the retrieved literature'
            : '#### خريطة العلاقات بين الأدبيات المسترجعة',
      )
      ..writeln();
    buffer.writeln(
      isEnglish
          ? 'Every retrieved study enters the synthesis as an explicit edge, '
                'never as an isolated paper-by-paper summary:'
          : 'تدخل كل دراسة مسترجعة إلى التوليف كحافة علاقة صريحة، لا كملخص '
                'منفصل لكل ورقة:',
    );
    buffer.writeln();
    for (final edge in edges.take(12)) {
      buffer.writeln('- ${edge.toLine(isEnglish: isEnglish)}');
    }
    if (synthesizedGap.trim().isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('**${isEnglish ? 'Synthesized Gap' : 'الفجوة المُركّبة'}:** '
            '${synthesizedGap.trim()}');
    }
    return buffer.toString().trimRight();
  }

  /// Instruction injected into Engine 2's writer prompt.
  String toPromptBlock({required bool isEnglish}) {
    if (isEmpty) {
      return isEnglish
          ? 'LITERATURE SYNTHESIS RULE: structure the section as relationship '
                'edges — "[Author A] supports X", "[Author B] challenges X due '
                'to Y", "Synthesized Gap: Z" — instead of isolated summaries.'
          : 'قاعدة توليف الأدبيات: ابنِ القسم على حواف العلاقة — «[المؤلف أ] '
                'يدعم X»، «[المؤلف ب] يعارض X بسبب Y»، «الفجوة المُركّبة: Z» — '
                'لا على ملخصات معزولة.';
    }
    return [
      isEnglish
          ? 'KNOWLEDGE GRAPH (the synthesis MUST be organised around these edges, '
                'not paper-by-paper summaries; keep the citation markers):'
          : 'خريطة المعرفة (يجب أن يُبنى التوليف على هذه الحواف لا على ملخصات '
                'ورقة بورقة، مع الحفاظ على أرقام المراجع):',
      for (final edge in edges.take(12)) '- ${edge.toLine(isEnglish: isEnglish)}',
      if (synthesizedGap.trim().isNotEmpty)
        '${isEnglish ? 'Synthesized Gap' : 'الفجوة المُركّبة'}: '
            '${synthesizedGap.trim()}',
    ].join('\n');
  }
}

/// Builds Engine 2's relationship graph deterministically from the verified
/// bibliography, so the literature section is synthesised as a network of
/// agreements and contradictions even when the writer drifts towards
/// paper-by-paper summaries.
class KnowledgeGraphSynthesizer {
  const KnowledgeGraphSynthesizer();

  static const int maxCards = 12;

  static const List<String> _challengeCues = [
    'however',
    'limitation',
    'limited',
    'fails to',
    'fail to',
    'contradict',
    'conflict',
    'challenge',
    'criticis',
    'criticiz',
    'inconsistent',
    'overestimat',
    'underestimat',
    'sensitive to',
    'does not account',
    'biases',
    'artefact',
    'artifact',
  ];

  static const List<String> _supportCues = [
    'consistent with',
    'confirms',
    'confirms that',
    'supports',
    'replicates',
    'agrees',
    'validates',
    'extends',
    'in line with',
    'compatible with',
  ];

  KnowledgeGraph synthesize({
    required List<ResearchEvidenceCard> cards,
    required String topic,
    required bool isEnglish,
  }) {
    final usable = cards
        .where((card) => card.title.trim().isNotEmpty)
        .take(maxCards)
        .toList(growable: false);
    if (usable.isEmpty) return KnowledgeGraph.empty;
    final edges = <KnowledgeEdge>[];
    for (final card in usable) {
      final evidence = '${card.abstractText ?? ''} ${card.excerpt ?? ''}'
          .toLowerCase();
      final supportsCue = _supportCues.any(evidence.contains);
      final challenges = _challengeCues.any(evidence.contains) && !supportsCue;
      final claim = _claim(card);
      if (claim.isEmpty) continue;
      final reason = challenges ? _reason(card, isEnglish: isEnglish) : null;
      edges.add(
        KnowledgeEdge(
          citation: '[${card.number}]',
          source: _source(card),
          relation: challenges
              ? KnowledgeEdge.edgeChallenges
              : KnowledgeEdge.edgeSupports,
          claim: claim,
          reason: reason,
        ),
      );
    }
    if (edges.isEmpty) return KnowledgeGraph.empty;
    return KnowledgeGraph(
      edges: edges,
      synthesizedGap: _gap(
        edges: edges,
        topic: topic,
        isEnglish: isEnglish,
      ),
      topic: topic,
    );
  }

  String _source(ResearchEvidenceCard card) {
    final author = card.authors.isEmpty
        ? (card.venue?.trim().isNotEmpty == true ? card.venue!.trim() : '')
        : _firstAuthor(card.authors.first);
    final year = card.year == null ? '' : ' (${card.year})';
    if (author.isEmpty) {
      return card.title.trim().split(RegExp(r'\s+')).take(4).join(' ');
    }
    return '$author$year';
  }

  static String _firstAuthor(String raw) {
    final parts = raw
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList(growable: false);
    if (parts.isEmpty) return '';
    return parts.length == 1 ? parts.first : '${parts.first} ${parts.last}';
  }

  static String _claim(ResearchEvidenceCard card) {
    final sentence = _firstSentence(card.abstractText ?? card.excerpt ?? '');
    final claim = sentence.isEmpty ? card.title.trim() : sentence;
    return claim
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'[«»"]'), '')
        .trim();
  }

  static String _firstSentence(String text) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isEmpty) return '';
    final match = RegExp(r'^(.{20,220}?[.!?])\s').firstMatch('$clean ');
    return match?.group(1)?.trim() ?? clean;
  }

  static String _reason(ResearchEvidenceCard card, {required bool isEnglish}) {
    final text = '${card.abstractText ?? ''} ${card.excerpt ?? ''}'.toLowerCase();
    for (final cue in _challengeCues) {
      final at = text.indexOf(cue);
      if (at < 0) continue;
      final tail = text
          .substring(at, (at + 160).clamp(0, text.length))
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (tail.isEmpty) continue;
      return isEnglish ? '— reported limitation: $tail' : '— القيد المبلَّغ: $tail';
    }
    return isEnglish
        ? '— because the alternative specification is reported as unstable'
        : '— لأن المواصفة البديلة وُصفت بعدم الاستقرار';
  }

  static String _gap({
    required List<KnowledgeEdge> edges,
    required String topic,
    required bool isEnglish,
  }) {
    final name = topic.trim().isEmpty
        ? (isEnglish ? 'the target phenomenon' : 'الظاهرة المدروسة')
        : topic.trim();
    final contested = edges.where((edge) => edge.challenges).length;
    final supporting = edges.length - contested;
    if (isEnglish) {
      return 'none of the retrieved sources jointly reconciles $name across '
          'the $supporting supporting and $contested challenging edges above; '
          'no study re-estimates the contested claim under the same '
          'identification assumptions, so the effect remains unresolved.';
    }
    return 'لا يوجد مصدر مسترجع يوفّق بين $name عبر $supporting حافة دعم و'
        '$contested حافة معارضة في الوقت نفسه؛ ولم تُعد أي دراسة تقدير الادعاء '
        'المتنازع عليه تحت افتراضات التحديد ذاتها، لذا يبقى الأثر غير محسوم.';
  }
}
