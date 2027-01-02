/// Deterministic topic ↔ dataset alignment audit for Engine 4.
///
/// Engine 1 harvests World Bank indicators and Open-Meteo reanalysis series for
/// every academic run. Binding the first series with enough numeric points let
/// an energy-forecasting paper "validate" itself on GDP growth. This auditor
/// decides in pure Dart — no model call — whether a harvested series is about
/// the research topic, so a misaligned harvest is refused instead of being
/// reported as empirical evidence.
library;

import 'research_fulltext_harvester.dart';
import 'topic_alignment.dart';

/// Why one harvested data document was refused as an experimental dataset.
class DatasetAlignmentViolation {
  const DatasetAlignmentViolation({
    required this.channel,
    required this.source,
    required this.indicator,
    required this.topicTerms,
    required this.indicatorTerms,
    this.deniedTerm,
    this.points = 0,
  });

  final String channel;
  final String source;

  /// The indicator title (World Bank) or the variable list (Open-Meteo).
  final String indicator;

  /// Power/energy terms found in the research topic.
  final List<String> topicTerms;

  /// Ontology terms found in the indicator.
  final List<String> indicatorTerms;

  /// The macro-economic deny-list entry the indicator matched, if any.
  final String? deniedTerm;

  /// Length of the numeric series the document carried.
  final int points;

  /// Developer-facing one-liner; never part of the published document.
  String get summary {
    final topic = topicTerms.isEmpty ? '—' : topicTerms.join(', ');
    final denied = deniedTerm == null
        ? 'shares no topic term'
        : 'matches the macro-economic deny-list ("$deniedTerm")';
    return 'misaligned harvest · $channel · indicator "$indicator" '
        '(topic terms: $topic) $denied';
  }

  @override
  String toString() => summary;
}

/// The verdict of one alignment assessment.
class DatasetAlignment {
  const DatasetAlignment({
    required this.aligned,
    required this.indicator,
    required this.topicTerms,
    required this.indicatorTerms,
    this.deniedTerm,
  });

  final bool aligned;
  final String indicator;
  final List<String> topicTerms;
  final List<String> indicatorTerms;
  final String? deniedTerm;
}

abstract final class DatasetAlignmentAuditor {
  /// The shared energy/power ontology (see [TopicAlignment.ontology]).
  static const List<String> topicOntology = TopicAlignment.ontology;

  /// Indicators that can never be the dataset of a physical/energy study.
  static const List<String> macroEconomicDenyList = TopicAlignment.denyList;

  /// The ontology terms [text] carries, in catalogue order.
  static List<String> termsIn(String text) => TopicAlignment.terms(text);

  /// The macro-economic deny-list entry [text] carries, if any.
  static String? deniedTermIn(String text) => TopicAlignment.deniedTerm(text);

  /// The indicator (World Bank) or variable list (Open-Meteo) of a harvested
  /// data document.
  static String indicatorFor(HarvestedDocument document) {
    final text = document.text;
    if (document.channel == 'worldbank') {
      final head = text.split(RegExp(r'\r?\n')).firstWhere(
        (line) => line.trim().isNotEmpty,
        orElse: () => '',
      );
      final match = RegExp(
        r'—\s*(.+?)\s*\.?\s*$',
      ).firstMatch(head.trim());
      final indicator = (match?.group(1) ?? '').trim();
      if (indicator.isNotEmpty) return indicator;
      return document.title.trim();
    }
    if (document.channel == 'open-meteo') {
      final variables = <String>[
        if (_hit(text.toLowerCase(), 'mean t')) 'mean T',
        if (_hit(text.toLowerCase(), 'shortwave radiation'))
          'shortwave radiation',
        if (_hit(text.toLowerCase(), 'mean wind')) 'mean wind',
        if (_hit(text.toLowerCase(), 'precipitation')) 'precipitation',
      ];
      if (variables.isNotEmpty) return variables.join(', ');
      return document.title.trim();
    }
    return document.title.trim();
  }

  /// Decides whether [document] may become Engine 4's empirical series for
  /// [topic]: it must share at least one ontology term with the topic and must
  /// not name a macro-economic indicator.
  static DatasetAlignment assess({
    required String topic,
    required HarvestedDocument document,
  }) {
    final indicator = indicatorFor(document);
    final verdict = TopicAlignment.evaluate(topic: topic, text: indicator);
    return DatasetAlignment(
      aligned: verdict.aligned,
      indicator: indicator,
      topicTerms: verdict.topicTerms,
      indicatorTerms: verdict.textTerms,
      deniedTerm: verdict.deniedTerm,
    );
  }
}
