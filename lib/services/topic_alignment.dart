/// The shared topic ontology (gate G1).
///
/// A harvested dataset and a cited reference must answer the same question: is
/// this about the research topic? F1 answered it for the Engine 4 series and the
/// semantic citation auditor answers it for the bibliography, so the ontology,
/// the aliases and the macro-economic deny-list live here once and both gates
/// read them.
///
/// The ontology is an energy/power ontology. A topic that carries no ontology
/// term (a medical or legal study, say) is not gated: there is nothing to align
/// against, and guessing would reject every legitimate reference.
library;

/// The verdict of one topic ↔ text assessment.
class TopicVerdict {
  const TopicVerdict({
    required this.topic,
    required this.topicTerms,
    required this.textTerms,
    required this.deniedTerm,
  });

  static const TopicVerdict inactive = TopicVerdict(
    topic: '',
    topicTerms: [],
    textTerms: [],
    deniedTerm: null,
  );

  final String topic;

  /// Ontology terms found in the research topic.
  final List<String> topicTerms;

  /// Ontology terms found in the assessed text (a title, an indicator, …).
  final List<String> textTerms;

  /// The deny-list entry the text matched, if any.
  final String? deniedTerm;

  /// True when the topic carries no ontology term: G1 does not apply.
  bool get isActive => topicTerms.isNotEmpty;

  /// Ontology terms the topic and the text share.
  List<String> get shared =>
      [for (final term in textTerms) if (topicTerms.contains(term)) term];

  bool get aligned => !isActive || (shared.isNotEmpty && deniedTerm == null);

  /// `aligned · shared: solar, irradiance · denied: —`.
  String describe() {
    if (!isActive) return 'topic gate inactive (no ontology term in the topic)';
    final sharedText = shared.isEmpty ? '—' : shared.join(', ');
    final denied = deniedTerm ?? '—';
    return '${aligned ? 'aligned' : 'misaligned'} · '
        'shared: $sharedText · denied: $denied';
  }

  @override
  String toString() => describe();
}

abstract final class TopicAlignment {
  /// The energy/power ontology a dataset or a reference must be about.
  static const List<String> ontology = [
    'energy',
    'power',
    'solar',
    'pv',
    'irradiance',
    'wind',
    'load',
    'demand',
    'microgrid',
    'grid',
    'forecast',
    'consumption',
    'generation',
    'capacity',
    'mw',
    'kwh',
    'temperature',
  ];

  /// Indicators and titles that can never be the evidence of a physical/energy
  /// study: macro-economic series.
  static const List<String> denyList = [
    'gdp',
    'gross domestic product',
    'inflation',
    'population',
    'unemployment',
    'gni',
    'ppp',
    'exchange rate',
    'life expectancy',
    'literacy',
  ];

  /// Surface forms each ontology term accepts. The Open-Meteo reanalysis names
  /// its variables the way ERA5 does (`shortwave radiation`, `mean T`), so the
  /// aliases carry the scientific vocabulary a writer or a title uses.
  static const Map<String, List<String>> aliases = {
    'energy': ['energy'],
    'power': ['power'],
    'solar': ['solar', 'photovoltaic', 'shortwave radiation', 'irradiance'],
    'pv': ['pv', 'photovoltaic'],
    'irradiance': ['irradiance', 'shortwave radiation', 'solar radiation'],
    'wind': ['wind'],
    'load': ['load'],
    'demand': ['demand'],
    'microgrid': ['microgrid', 'micro-grid'],
    'grid': ['grid'],
    'forecast': ['forecast', 'forecasting', 'forecasted'],
    'consumption': ['consumption'],
    'generation': ['generation', 'generating'],
    'capacity': ['capacity'],
    'mw': ['mw', 'megawatt'],
    'kwh': ['kwh', 'kilowatt hour', 'kilowatt-hour'],
    'temperature': ['temperature', 'mean t', 'air temp'],
  };

  /// The ontology terms [text] carries, in catalogue order.
  static List<String> terms(String text) {
    final lower = text.toLowerCase();
    return [
      for (final term in ontology)
        if ((aliases[term] ?? [term]).any((alias) => _hit(lower, alias))) term,
    ];
  }

  /// The deny-list entry [text] carries, if any.
  static String? deniedTerm(String text) {
    final lower = text.toLowerCase();
    for (final term in denyList) {
      if (_hit(lower, term)) return term;
    }
    return null;
  }

  static bool _hit(String lowerText, String alias) => RegExp(
    '(?<![a-z0-9])${RegExp.escape(alias)}(?![a-z0-9])',
  ).hasMatch(lowerText);

  /// Assesses [text] (a dataset indicator or a reference's title, venue and
  /// snippet) against [topic].
  static TopicVerdict evaluate({required String topic, required String text}) {
    final topicTerms = terms(topic);
    if (topicTerms.isEmpty) return TopicVerdict.inactive;
    return TopicVerdict(
      topic: topic,
      topicTerms: topicTerms,
      textTerms: terms(text),
      deniedTerm: deniedTerm(text),
    );
  }

  /// True when [text] is about [topic], or when the topic is outside the
  /// ontology (nothing to gate against).
  static bool isAligned(String topic, String text) =>
      evaluate(topic: topic, text: text).aligned;
}
