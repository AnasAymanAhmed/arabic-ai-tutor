/// The shared topic ontology (gate G1) — one gate, nine domains.
///
/// A harvested dataset and a cited reference must answer the same question: is
/// this about the research topic? F1 answered it for the Engine 4 series and the
/// semantic citation auditor answers it for the bibliography, so the ontology,
/// the aliases and the macro-economic deny-list live here once and both gates
/// read them.
///
/// The first version knew only energy, which made the gate inert for every other
/// field: an education or medical study carried no ontology term, so the gate
/// switched itself off and accepted anything. The catalogue now holds one
/// lexicon per discipline (energy, economics, medicine, computer science,
/// education, environment, social sciences, life sciences, physics) and the
/// domain of a report is derived from its locked topic first, its plan second.
///
/// Two decisions keep the gate honest:
///
/// * a text is judged against the **research domain**, not against the union of
///   every lexicon, so a quantum-Bayesian or corruption reference can never be
///   "aligned" with an energy study by accident;
/// * the macro-economic deny-list still overrides alignment inside the physical
///   domains (a GDP series is never the evidence of an energy study), but it is
///   inert in economics, where the macro series *is* the subject.
///
/// Everything is deterministic and offline: word-boundary matching over the
/// built-in forms, a count-based score, and the catalogue order as the only tie
/// breaker.
library;

/// One built-in discipline lexicon.
class DomainLexicon {
  const DomainLexicon({
    required this.id,
    required this.label,
    required this.terms,
    this.aliases = const {},
  });

  /// Stable id (`energy_power`, `education`, …), used in verdicts and reports.
  final String id;

  /// Filename-safe display label (`Energy`, `LifeSciences`, …).
  final String label;

  /// Canonical terms, in catalogue order.
  final List<String> terms;

  /// Extra surface forms a canonical term accepts (`solar` ← `photovoltaic`).
  final Map<String, List<String>> aliases;

  /// The surface forms [term] accepts.
  List<String> formsOf(String term) => aliases[term] ?? [term];

  /// The terms of this lexicon [lowerText] carries, in catalogue order.
  List<String> match(String lowerText) => [
    for (final term in terms)
      if (formsOf(term).any((form) => TopicAlignment._hit(lowerText, form)))
        term,
  ];
}

/// The verdict of `TopicAlignment.classify()`: the dominant discipline of a text.
class DomainClassification {
  const DomainClassification({
    required this.domain,
    required this.score,
    required this.terms,
    required this.matches,
  });

  /// A text that carries no lexicon term at all.
  static const DomainClassification unknown = DomainClassification(
    domain: null,
    score: 0,
    terms: [],
    matches: 0,
  );

  /// The winning domain id, or null when the text is outside the catalogue.
  final String? domain;

  /// Share of the text's lexicon hits that belong to [domain], in `0..1`. Two
  /// physics hits and no other hit score `1.0`; two physics hits and two
  /// economics hits score `0.5` and the tie is broken by catalogue order.
  final double score;

  /// The winning domain's terms found in the text, in catalogue order.
  final List<String> terms;

  /// How many lexicon hits [domain] received.
  final int matches;

  bool get isKnown => domain != null;

  /// `Energy`, `LifeSciences`, … — empty when the domain is unknown.
  String get label => TopicAlignment.labelFor(domain);

  /// `education · score 0.75 · assessment, school`.
  String describe() => isKnown
      ? '$domain · score ${score.toStringAsFixed(2)} · '
            '${terms.isEmpty ? '—' : terms.join(', ')}'
      : 'unknown domain';

  @override
  String toString() => describe();
}

/// The verdict of one topic ↔ text assessment.
class TopicVerdict {
  const TopicVerdict({
    required this.topic,
    required this.topicTerms,
    required this.textTerms,
    required this.deniedTerm,
    this.topicDomain = '',
    this.textDomain = '',
  });

  static const TopicVerdict inactive = TopicVerdict(
    topic: '',
    topicTerms: [],
    textTerms: [],
    deniedTerm: null,
  );

  final String topic;

  /// The domain derived from the topic (and, failing that, the plan).
  final String topicDomain;

  /// The domain the assessed text belongs to, empty when it carries none.
  final String textDomain;

  /// Terms of the research domain found in the research topic.
  final List<String> topicTerms;

  /// Terms of the research domain found in the assessed text (a title, an
  /// indicator, …).
  final List<String> textTerms;

  /// The deny-list entry the text matched, if any.
  final String? deniedTerm;

  /// True when the topic carries no lexicon term: G1 does not apply.
  bool get isActive => topicDomain.isNotEmpty && topicTerms.isNotEmpty;

  /// Domain terms the topic and the text share.
  List<String> get shared =>
      [for (final term in textTerms) if (topicTerms.contains(term)) term];

  bool get aligned {
    if (!isActive) return true;
    // A collision keeps the historical outcome: the deny-list wins.
    if (deniedTerm != null) return false;
    if (shared.isNotEmpty) return true;
    // A reference from the same discipline answers the same question even when
    // it words it differently; the support score of F6 still has to agree.
    return textDomain.isNotEmpty && textDomain == topicDomain;
  }

  /// `aligned · energy_power against energy_power · shared: solar · denied: —`.
  String describe() {
    if (!isActive) return 'topic gate inactive (no lexicon term in the topic)';
    final sharedText = shared.isEmpty ? '—' : shared.join(', ');
    final denied = deniedTerm ?? '—';
    final domain = textDomain.isEmpty ? '—' : textDomain;
    return '${aligned ? 'aligned' : 'misaligned'} · $topicDomain against '
        '$domain · shared: $sharedText · denied: $denied';
  }

  @override
  String toString() => describe();
}

abstract final class TopicAlignment {
  /// The catalogue order. It is also the only tie breaker of [classify], so the
  /// classification of a text never depends on map iteration.
  static const List<String> domainOrder = [
    'energy_power',
    'physics',
    'economics_finance',
    'medicine_health',
    'computer_science',
    'education',
    'environment',
    'social_sciences',
    'life_sciences',
  ];

  static const DomainLexicon energyPower = DomainLexicon(
    id: 'energy_power',
    label: 'Energy',
    terms: [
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
    ],
    aliases: {
      'solar': ['solar', 'photovoltaic', 'shortwave radiation', 'irradiance'],
      'pv': ['pv', 'photovoltaic'],
      'irradiance': ['irradiance', 'shortwave radiation', 'solar radiation'],
      'microgrid': ['microgrid', 'micro-grid'],
      'forecast': ['forecast', 'forecasting', 'forecasted'],
      'generation': ['generation', 'generating'],
      'mw': ['mw', 'megawatt'],
      'kwh': ['kwh', 'kilowatt hour', 'kilowatt-hour'],
      'temperature': ['temperature', 'mean t', 'air temp'],
    },
  );

  static const DomainLexicon physics = DomainLexicon(
    id: 'physics',
    label: 'Physics',
    terms: [
      'physics',
      'quantum',
      'qubit',
      'entanglement',
      'particle',
      'relativity',
      'thermodynamics',
      'electromagnetism',
      'optics',
      'photon',
      'laser',
      'plasma',
      'nuclear',
      'atomic',
      'cosmology',
      'astrophysics',
      'gravitational',
      'superconductor',
      'semiconductor',
      'spectroscopy',
      'boson',
      'fermion',
      'wavefunction',
    ],
    aliases: {
      'quantum': ['quantum', 'quanta'],
      'qubit': ['qubit', 'qubits'],
      'wavefunction': ['wavefunction', 'wave function', 'wave-function'],
      'gravitational': ['gravitational', 'gravity'],
    },
  );

  static const DomainLexicon economicsFinance = DomainLexicon(
    id: 'economics_finance',
    label: 'Economics',
    terms: [
      'gdp',
      'gross domestic product',
      'corruption',
      'inflation',
      'monetary',
      'fiscal',
      'economy',
      'economic',
      'finance',
      'market',
      'trade',
      'tariff',
      'tax',
      'investment',
      'capital',
      'banking',
      'credit',
      'debt',
      'unemployment',
      'wage',
      'price',
      'income',
      'wealth',
      'inequality',
      'currency',
      'exchange rate',
      'portfolio',
      'revenue',
      'subsidy',
      'budget',
    ],
    aliases: {
      'economy': ['economy', 'economies', 'economics'],
      'finance': ['finance', 'financial', 'financing'],
      'tax': ['tax', 'taxes', 'taxation'],
      'price': ['price', 'prices', 'pricing'],
      'wage': ['wage', 'wages', 'salary'],
      'market': ['market', 'markets'],
      'investment': ['investment', 'investments', 'investors'],
    },
  );

  static const DomainLexicon medicineHealth = DomainLexicon(
    id: 'medicine_health',
    label: 'Medicine',
    terms: [
      'medicine',
      'medical',
      'health',
      'patient',
      'clinical',
      'disease',
      'diagnosis',
      'treatment',
      'therapy',
      'mortality',
      'morbidity',
      'hospital',
      'physician',
      'nursing',
      'epidemiology',
      'vaccine',
      'drug',
      'dose',
      'symptom',
      'cancer',
      'diabetes',
      'surgery',
      'infection',
      'virus',
      'immune',
      'pandemic',
    ],
    aliases: {
      'medicine': ['medicine', 'medicines', 'medication'],
      'vaccine': ['vaccine', 'vaccines', 'vaccination'],
      'virus': ['virus', 'viral', 'viruses'],
      'patient': ['patient', 'patients'],
    },
  );

  static const DomainLexicon computerScience = DomainLexicon(
    id: 'computer_science',
    label: 'ComputerScience',
    terms: [
      'computer',
      'software',
      'algorithm',
      'machine learning',
      'deep learning',
      'neural network',
      'database',
      'compiler',
      'encryption',
      'cryptography',
      'cybersecurity',
      'cloud computing',
      'distributed system',
      'programming',
      'artificial intelligence',
      'reinforcement learning',
      'natural language processing',
      'computer vision',
      'blockchain',
      'latency',
      'throughput',
      'gpu',
      'cpu',
      'operating system',
      'web application',
    ],
    aliases: {
      'computer': ['computer', 'computers', 'computing', 'computational'],
      'algorithm': ['algorithm', 'algorithms', 'algorithmic'],
      'neural network': ['neural network', 'neural networks', 'neural net'],
      'database': ['database', 'databases'],
    },
  );

  static const DomainLexicon education = DomainLexicon(
    id: 'education',
    label: 'Education',
    terms: [
      'education',
      'pedagogy',
      'teacher',
      'student',
      'learner',
      'school',
      'classroom',
      'curriculum',
      'syllabus',
      'assessment',
      'exam',
      'literacy',
      'university',
      'college',
      'instruction',
      'learning outcome',
      'e-learning',
      'mooc',
      'tutoring',
      'dropout',
      'didactic',
    ],
    aliases: {
      'education': [
        'education',
        'educational',
        'educating',
        'higher education',
      ],
      'teacher': ['teacher', 'teachers', 'teaching'],
      'student': ['student', 'students'],
      'learner': ['learner', 'learners'],
      'school': ['school', 'schools', 'schooling'],
      'assessment': ['assessment', 'assessments', 'formative assessment'],
      'exam': ['exam', 'exams', 'examination', 'examinations'],
      'learning outcome': ['learning outcome', 'learning outcomes'],
    },
  );

  static const DomainLexicon environment = DomainLexicon(
    id: 'environment',
    label: 'Environment',
    terms: [
      'environment',
      'climate',
      'emission',
      'carbon',
      'pollution',
      'biodiversity',
      'ecosystem',
      'deforestation',
      'sustainability',
      'conservation',
      'drought',
      'flood',
      'water quality',
      'air quality',
      'soil',
      'waste',
      'recycling',
      'greenhouse gas',
      'ozone',
      'sea level',
      'glacier',
    ],
    aliases: {
      'environment': ['environment', 'environmental'],
      'emission': ['emission', 'emissions'],
      'carbon': ['carbon', 'co2'],
      'flood': ['flood', 'floods', 'flooding'],
    },
  );

  static const DomainLexicon socialSciences = DomainLexicon(
    id: 'social_sciences',
    label: 'SocialSciences',
    terms: [
      'society',
      'sociology',
      'policy',
      'governance',
      'institution',
      'democracy',
      'electoral',
      'voting',
      'migration',
      'urban',
      'rural',
      'poverty',
      'welfare',
      'gender',
      'ethnicity',
      'crime',
      'justice',
      'law',
      'political',
      'public opinion',
      'household',
      'survey',
      'socioeconomic',
      'community',
    ],
    aliases: {
      'society': ['society', 'societies', 'social'],
      'institution': ['institution', 'institutions', 'institutional'],
      'law': ['law', 'laws', 'legal'],
      'policy': ['policy', 'policies', 'policymaking'],
      'voting': ['voting', 'vote', 'votes', 'voter'],
    },
  );

  static const DomainLexicon lifeSciences = DomainLexicon(
    id: 'life_sciences',
    label: 'LifeSciences',
    terms: [
      'biology',
      'ecology',
      'species',
      'population',
      'genetics',
      'gene',
      'genome',
      'protein',
      'cell',
      'organism',
      'evolution',
      'microbiome',
      'plant',
      'agriculture',
      'animal',
      'wildlife',
      'fisheries',
      'forest',
      'enzyme',
      'mutation',
      'phylogeny',
      'habitat',
      'bacteria',
    ],
    aliases: {
      'biology': ['biology', 'biological', 'biologist'],
      'ecology': ['ecology', 'ecological', 'ecologist'],
      'genetics': ['genetics', 'genetic', 'genomics'],
      'gene': ['gene', 'genes'],
      'plant': ['plant', 'plants', 'crop', 'crops'],
      'agriculture': ['agriculture', 'agricultural'],
      'animal': ['animal', 'animals'],
      'forest': ['forest', 'forests', 'forestry'],
      'bacteria': ['bacteria', 'bacterial', 'bacterium'],
    },
  );

  /// The nine built-in lexicons, in [domainOrder].
  static const List<DomainLexicon> lexicons = [
    energyPower,
    physics,
    economicsFinance,
    medicineHealth,
    computerScience,
    education,
    environment,
    socialSciences,
    lifeSciences,
  ];

  /// The energy/power ontology, kept as the canonical catalogue of the domain
  /// the pipeline was built on.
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

  /// Surface forms of the energy ontology, kept for the callers that read the
  /// catalogue directly.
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

  /// The domains whose evidence may never be a macro-economic series.
  static const List<String> physicalDomains = ['energy_power', 'environment'];

  /// The lexicon with [id], or null.
  static DomainLexicon? lexiconFor(String? id) {
    if (id == null) return null;
    for (final lexicon in lexicons) {
      if (lexicon.id == id) return lexicon;
    }
    return null;
  }

  /// Filename-safe label of [id] (`Energy`, `LifeSciences`, …).
  static String labelFor(String? id) => lexiconFor(id)?.label ?? '';

  /// The dominant discipline of [text] and the evidence for it.
  static DomainClassification classify(String text) {
    final lower = text.toLowerCase();
    if (lower.trim().isEmpty) return DomainClassification.unknown;
    final counts = <String, List<String>>{};
    var total = 0;
    for (final lexicon in lexicons) {
      final matched = lexicon.match(lower);
      if (matched.isEmpty) continue;
      counts[lexicon.id] = matched;
      total += matched.length;
    }
    if (counts.isEmpty) return DomainClassification.unknown;
    String? winner;
    var best = 0;
    // Catalogue order, never map order: the tie break is deterministic.
    for (final lexicon in lexicons) {
      final count = counts[lexicon.id]?.length ?? 0;
      if (count > best) {
        best = count;
        winner = lexicon.id;
      }
    }
    return DomainClassification(
      domain: winner,
      score: total == 0 ? 0 : best / total,
      terms: counts[winner] ?? const [],
      matches: best,
    );
  }

  /// The discipline of a research run: the locked [topic] decides, the [plan] is
  /// the fallback. The plan never overrides the topic, because a plan names
  /// sections ("executive summary", "results") more often than a field.
  static DomainClassification researchDomain({
    required String topic,
    String plan = '',
  }) {
    final fromTopic = classify(topic);
    if (fromTopic.isKnown) return fromTopic;
    return classify(plan);
  }

  /// The lexicon terms of the text's own dominant domain, in catalogue order.
  static List<String> terms(String text) => classify(text).terms;

  /// The terms of [domain] that [text] carries.
  static List<String> termsOf(String text, String domain) =>
      lexiconFor(domain)?.match(text.toLowerCase()) ?? const [];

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

  /// True when the deny-list overrides alignment for [domain]. Inside economics
  /// the macro series is the subject, not a mismatched dataset.
  static bool denyApplies(String? domain) =>
      domain != null && physicalDomains.contains(domain);

  /// Assesses [text] (a dataset indicator or a reference's title, venue and
  /// snippet) against [topic].
  static TopicVerdict evaluate({
    required String topic,
    required String text,
    String plan = '',
  }) {
    final research = researchDomain(topic: topic, plan: plan);
    final domain = research.domain;
    if (domain == null || research.terms.isEmpty) return TopicVerdict.inactive;
    return TopicVerdict(
      topic: topic,
      topicDomain: domain,
      textDomain: classify(text).domain ?? '',
      topicTerms: research.terms,
      textTerms: termsOf(text, domain),
      deniedTerm: denyApplies(domain) ? deniedTerm(text) : null,
    );
  }

  /// True when [text] is about [topic], or when the topic is outside the
  /// catalogue (nothing to gate against).
  static bool isAligned(String topic, String text) =>
      evaluate(topic: topic, text: text).aligned;
}
