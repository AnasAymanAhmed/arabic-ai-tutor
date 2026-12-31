import 'dart:convert';

import '../models/research_evidence_drawer.dart';
import 'academic_high_pipeline.dart' show AgentCompletion;
import 'engines/foundations_engine.dart';
import 'evidence_dossier.dart';
import 'research_evidence_engine.dart';

/// Splits a shape contract such as `(T, D)` into `['T', 'D']`; `(T,)` becomes
/// `['T']` and a malformed shape yields an empty list.
List<String> parseIrShape(String shape) {
  final inner = shape.trim().replaceAll('(', '').replaceAll(')', '').trim();
  if (inner.isEmpty) return const [];
  return [
    for (final part in inner.split(','))
      if (part.trim().isNotEmpty) part.trim(),
  ];
}

String _cleanSymbol(String raw) => raw
    .replaceAll(RegExp(r'^\$+|\$+$'), '')
    .replaceAll(RegExp(r'^`|`$'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _cleanShape(String raw) {
  final value = raw.replaceAll(RegExp(r'^\$+|\$+$'), '').trim();
  if (value.isEmpty) return '';
  final dims = parseIrShape(value);
  if (dims.isEmpty) return '';
  return '(${dims.join(', ')}${dims.length == 1 ? ',' : ''})';
}

int _wordCount(String text) =>
    text.trim().split(RegExp(r'\s+')).where((word) => word.isNotEmpty).length;

String _normaliseKey(String raw) => raw
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
    .replaceAll(RegExp(r'^_+|_+$'), '');

/// One typed row of the `ResearchIR` symbol & dimensionality table.
class ResearchSymbol {
  const ResearchSymbol({
    required this.symbol,
    required this.name,
    this.mathType = scalar,
    this.shape = '',
    this.unitOrDomain = '',
  });

  static const String scalar = 'scalar';
  static const String vector = 'vector';
  static const String matrix = 'matrix';
  static const String tensor = 'tensor';
  static const String operator_ = 'operator';
  static const String distribution = 'distribution';

  static const List<String> mathTypes = [
    scalar,
    vector,
    matrix,
    tensor,
    operator_,
    distribution,
  ];

  final String symbol;
  final String name;
  final String mathType;

  /// Explicit dimensionality such as `(T, D)`; mandatory for shaped types.
  final String shape;

  /// Physical unit (`seconds`) or mathematical domain (`ℝ^T`, `probability`).
  final String unitOrDomain;

  bool get requiresShape => switch (mathType) {
    vector || matrix || tensor || operator_ => true,
    _ => false,
  };

  List<String> get dimensions => parseIrShape(shape);

  /// Shape written into the contract, using the canonical default when the
  /// author omitted it for a shaped type.
  String get canonicalShape =>
      shape.trim().isEmpty ? defaultShapeFor(mathType) : shape.trim();

  static String defaultShapeFor(String mathType) => switch (mathType) {
    vector => '(T,)',
    matrix => '(T, T)',
    tensor => '(T, D, K)',
    operator_ => '(D, D)',
    _ => '',
  };

  /// Canonicalises `math_type`; returns `null` when the value is unknown.
  static String? normalizeType(String raw) {
    final value = _normaliseKey(raw);
    if (value.isEmpty) return null;
    for (final type in mathTypes) {
      if (value == type) return type;
    }
    if (value.startsWith('vec') || value.contains('array')) return vector;
    if (value.startsWith('mat')) return matrix;
    if (value.startsWith('tensor')) return tensor;
    if (value.startsWith('oper')) return operator_;
    if (value.startsWith('dist') || value.contains('measure')) {
      return distribution;
    }
    if (value.startsWith('scal') ||
        value.startsWith('real') ||
        value.startsWith('int')) {
      return scalar;
    }
    return null;
  }

  ResearchSymbol copyWith({
    String? symbol,
    String? name,
    String? mathType,
    String? shape,
    String? unitOrDomain,
  }) => ResearchSymbol(
    symbol: symbol ?? this.symbol,
    name: name ?? this.name,
    mathType: mathType ?? this.mathType,
    shape: shape ?? this.shape,
    unitOrDomain: unitOrDomain ?? this.unitOrDomain,
  );

  Map<String, dynamic> toJson() => {
    'symbol': symbol,
    'name': name,
    'math_type': mathType,
    'shape': canonicalShape,
    'unit_or_domain': unitOrDomain,
  };

  factory ResearchSymbol.fromJson(Map value) => ResearchSymbol(
    symbol: _cleanSymbol(value['symbol']?.toString() ?? ''),
    name: (value['name'] ?? value['definition'] ?? '').toString().trim(),
    mathType: normalizeType(value['math_type']?.toString() ?? '') ?? scalar,
    shape: _cleanShape(value['shape']?.toString() ?? ''),
    unitOrDomain: (value['unit_or_domain'] ?? value['unit'] ?? '')
        .toString()
        .trim(),
  );
}

/// One falsifiable hypothesis of the `ResearchIR` hypothesis matrix.
class ResearchHypothesis {
  const ResearchHypothesis({
    required this.id,
    required this.statement,
    this.targetMetric = '',
    this.expectedEffect = '',
    this.falsificationCriterion = '',
  });

  static const String nullId = 'H0';

  final String id;
  final String statement;
  final String targetMetric;
  final String expectedEffect;
  final String falsificationCriterion;

  bool get isNull => id == nullId;

  bool get isQuantitative =>
      !isNull &&
      targetMetric.trim().isNotEmpty &&
      expectedEffect.trim().isNotEmpty &&
      falsificationCriterion.trim().isNotEmpty;

  bool get isComplete =>
      statement.trim().isNotEmpty && (isNull || isQuantitative);

  ResearchHypothesis copyWith({
    String? id,
    String? statement,
    String? targetMetric,
    String? expectedEffect,
    String? falsificationCriterion,
  }) => ResearchHypothesis(
    id: id ?? this.id,
    statement: statement ?? this.statement,
    targetMetric: targetMetric ?? this.targetMetric,
    expectedEffect: expectedEffect ?? this.expectedEffect,
    falsificationCriterion:
        falsificationCriterion ?? this.falsificationCriterion,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'statement': statement,
    'target_metric': targetMetric,
    'expected_effect': expectedEffect,
    'falsification_criterion': falsificationCriterion,
  };

  factory ResearchHypothesis.fromJson(Map value) => ResearchHypothesis(
    id: value['id']?.toString().trim() ?? '',
    statement: (value['statement'] ?? value['hypothesis'] ?? '')
        .toString()
        .trim(),
    targetMetric: (value['target_metric'] ?? value['metric'] ?? '')
        .toString()
        .trim(),
    expectedEffect: (value['expected_effect'] ?? value['effect'] ?? '')
        .toString()
        .trim(),
    falsificationCriterion:
        (value['falsification_criterion'] ?? value['falsification'] ?? '')
            .toString()
            .trim(),
  );

  String toPromptLine({required bool isEnglish}) => isNull
      ? (isEnglish
            ? 'H0 (null): $statement'
            : 'H0 (العلمية الصفرية): $statement')
      : (isEnglish
            ? '$id: $statement — metric: $targetMetric; expected effect: '
                  '$expectedEffect; falsified when: $falsificationCriterion'
            : '$id: $statement — المقياس: $targetMetric؛ الأثر المتوقع: '
                  '$expectedEffect؛ تُكذَّب عندما: $falsificationCriterion');
}

/// One node of the ordered concept dependency DAG.
class ConceptNode {
  const ConceptNode({
    required this.id,
    required this.concept,
    this.dependsOn = const [],
  });

  final String id;
  final String concept;
  final List<String> dependsOn;

  ConceptNode copyWith({
    String? id,
    String? concept,
    List<String>? dependsOn,
  }) => ConceptNode(
    id: id ?? this.id,
    concept: concept ?? this.concept,
    dependsOn: dependsOn ?? this.dependsOn,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'concept': concept,
    'depends_on': dependsOn,
  };

  factory ConceptNode.fromJson(Map value) => ConceptNode(
    id: value['id']?.toString().trim() ?? '',
    concept: (value['concept'] ?? value['name'] ?? '').toString().trim(),
    dependsOn: _dependencyList(value),
  );

  static List<String> _dependencyList(Map value) {
    final raw = value['depends_on'] ?? value['dependsOn'] ?? value['deps'];
    if (raw is List) {
      return [
        for (final entry in raw)
          if (entry is Map && entry['id'] != null)
            entry['id'].toString().trim()
          else if (entry != null && entry.toString().trim().isNotEmpty)
            entry.toString().trim(),
      ];
    }
    if (raw is String && raw.trim().isNotEmpty) {
      return [
        for (final part in raw.split(RegExp(r'[,;،]')))
          if (part.trim().isNotEmpty) part.trim(),
      ];
    }
    return const [];
  }
}

/// One competing method of the locked baseline trade-off matrix.
class BaselineMethod {
  const BaselineMethod({
    required this.name,
    this.family = '',
    this.axes = const {},
    this.citations = const [],
  });

  static const List<String> axisKeys = [
    'uncertainty',
    'missing_data',
    'scalability',
    'robustness',
    'interpretability',
  ];

  final String name;
  final String family;

  /// Engineering axes (`uncertainty`, `missing_data`, `scalability`,
  /// `robustness`, `interpretability`) → short verdict.
  final Map<String, String> axes;
  final List<int> citations;

  String axis(String key) => axes[key] ?? '';

  Map<String, dynamic> toJson() => {
    'name': name,
    'family': family,
    'axes': axes,
    'citations': citations,
  };

  factory BaselineMethod.fromJson(Map value) {
    final rawAxes = value['axes'] ?? value['trade_offs'];
    final axes = <String, String>{};
    if (rawAxes is Map) {
      for (final entry in rawAxes.entries) {
        final key = _normaliseKey(entry.key?.toString() ?? '');
        final canonical = axisKeys.firstWhere(
          (candidate) => candidate == key || key.contains(candidate),
          orElse: () => '',
        );
        if (canonical.isEmpty) continue;
        final verdict = entry.value?.toString().trim() ?? '';
        if (verdict.isNotEmpty) axes[canonical] = verdict;
      }
    }
    for (final key in axisKeys) {
      final verdict = value[key]?.toString().trim() ?? '';
      if (verdict.isNotEmpty) axes[key] = verdict;
    }
    final rawCitations = value['citations'] ?? value['sources'];
    return BaselineMethod(
      name: (value['name'] ?? value['method'] ?? '').toString().trim(),
      family: (value['family'] ?? value['type'] ?? '').toString().trim(),
      axes: axes,
      citations: [
        if (rawCitations is List)
          for (final entry in rawCitations)
            if (entry is num)
              entry.toInt()
            else if (int.tryParse(
                  entry.toString().replaceAll(RegExp(r'\D'), ''),
                ) !=
                null)
              int.parse(entry.toString().replaceAll(RegExp(r'\D'), '')),
      ],
    );
  }
}

/// The compiled `ResearchIR.json` artefact: the deterministic contract that
/// governs Engine 3 and Engine 4.
class ResearchIr {
  const ResearchIr({
    required this.topic,
    this.symbols = const [],
    this.hypotheses = const [],
    this.concepts = const [],
    this.baselines = const [],
    this.lessons = const [],
    this.modelForm = '',
    this.observationEquation = '',
    this.stateEquation = '',
    this.version = currentVersion,
  });

  static const int currentVersion = 1;

  static const ResearchIr empty = ResearchIr(topic: '');

  final String topic;
  final List<ResearchSymbol> symbols;
  final List<ResearchHypothesis> hypotheses;

  /// Concept DAG already stored in topological order.
  final List<ConceptNode> concepts;
  final List<BaselineMethod> baselines;
  final List<String> lessons;
  final String modelForm;
  final String observationEquation;
  final String stateEquation;
  final int version;

  bool get isEmpty => symbols.isEmpty && hypotheses.isEmpty;

  bool get isUsable =>
      symbols.isNotEmpty && hypotheses.length >= 3 && baselines.length >= 3;

  ResearchHypothesis? get nullHypothesis {
    for (final hypothesis in hypotheses) {
      if (hypothesis.isNull) return hypothesis;
    }
    return null;
  }

  List<ResearchHypothesis> get alternatives => [
    for (final hypothesis in hypotheses)
      if (!hypothesis.isNull) hypothesis,
  ];

  Set<String> get hypothesisIds => {
    for (final hypothesis in hypotheses) hypothesis.id,
  };

  List<String> get baselineNames => [
    for (final baseline in baselines) baseline.name,
  ];

  List<String> get conceptOrder => [for (final concept in concepts) concept.id];

  ResearchSymbol? symbolFor(String raw) {
    final target = _cleanSymbol(raw).toLowerCase();
    if (target.isEmpty) return null;
    for (final symbol in symbols) {
      if (symbol.symbol.toLowerCase() == target) return symbol;
    }
    final base = _baseSymbol(raw).toLowerCase();
    if (base.isEmpty) return null;
    for (final symbol in symbols) {
      if (_baseSymbol(symbol.symbol).toLowerCase() == base) return symbol;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'version': version,
    'topic': topic,
    'model_form': modelForm,
    'observation_equation': observationEquation,
    'state_equation': stateEquation,
    'symbols': [for (final symbol in symbols) symbol.toJson()],
    'hypotheses': [for (final hypothesis in hypotheses) hypothesis.toJson()],
    'concept_dag': [for (final concept in concepts) concept.toJson()],
    'baselines': [for (final baseline in baselines) baseline.toJson()],
    'lessons': lessons,
  };

  factory ResearchIr.fromJson(Map value) => ResearchIr(
    topic: value['topic']?.toString().trim() ?? '',
    symbols: [
      for (final entry in (value['symbols'] as List?) ?? const [])
        if (entry is Map) ResearchSymbol.fromJson(entry),
    ],
    hypotheses: [
      for (final entry in (value['hypotheses'] as List?) ?? const [])
        if (entry is Map) ResearchHypothesis.fromJson(entry),
    ],
    concepts: [
      for (final entry in (value['concept_dag'] as List?) ?? const [])
        if (entry is Map) ConceptNode.fromJson(entry),
    ],
    baselines: [
      for (final entry in (value['baselines'] as List?) ?? const [])
        if (entry is Map) BaselineMethod.fromJson(entry),
    ],
    lessons:
        (value['lessons'] as List?)?.whereType<String>().toList() ?? const [],
    modelForm: value['model_form']?.toString() ?? '',
    observationEquation: value['observation_equation']?.toString() ?? '',
    stateEquation: value['state_equation']?.toString() ?? '',
    version: value['version'] is num
        ? (value['version'] as num).toInt()
        : currentVersion,
  );

  /// The single canonical notation table rendered once, in Section 1.
  String notationTable({bool isEnglish = false}) {
    if (symbols.isEmpty) return '';
    final buffer = StringBuffer()
      ..writeln(
        isEnglish
            ? '#### Canonical Notation and Dimensionality Contract'
            : '#### عقد الرموز والأبعاد المعياري',
      )
      ..writeln()
      ..writeln(
        isEnglish
            ? '| Symbol | Math type | Shape | Meaning | Unit / domain |'
            : '| الرمز | النوع الرياضي | البعد | المعنى | الوحدة / النطاق |',
      )
      ..writeln('| --- | --- | --- | --- | --- |');
    for (final symbol in symbols) {
      buffer.writeln(
        '| `${symbol.symbol}` | ${symbol.mathType} | '
        '${symbol.canonicalShape.isEmpty ? '—' : '`${symbol.canonicalShape}`'} | '
        '${symbol.name} | '
        '${symbol.unitOrDomain.isEmpty ? '—' : symbol.unitOrDomain} |',
      );
    }
    return buffer.toString().trimRight();
  }

  /// Compact (< 700 word) contract injected into every downstream prompt.
  String toPromptBlock({bool isEnglish = false, int maxWords = 690}) {
    if (isEmpty) return '';
    final lines = <String>[
      isEnglish
          ? 'RESEARCH IR CONTRACT v$version (compiled by Engine 2 — OBEY EXACTLY):'
          : 'عقد ResearchIR الإصدار $version (مُصرَّف في المحرك الثاني — التزم به حرفيًا):',
      if (modelForm.trim().isNotEmpty)
        '${isEnglish ? 'Approved model form' : 'الصيغة المعتمدة'}: $modelForm',
      if (observationEquation.trim().isNotEmpty)
        '${isEnglish ? 'Observation equation' : 'معادلة المشاهدة'}: '
            '$observationEquation',
      if (stateEquation.trim().isNotEmpty)
        '${isEnglish ? 'State equation' : 'معادلة الحالة'}: $stateEquation',
      if (symbols.isNotEmpty)
        isEnglish
            ? 'Typed symbols (symbol | type | shape | meaning | unit):'
            : 'الرموز المصنّفة (الرمز | النوع | البعد | المعنى | الوحدة):',
      for (final symbol in symbols.take(12))
        '- `${symbol.symbol}` | ${symbol.mathType} | '
            '${symbol.canonicalShape.isEmpty ? '—' : symbol.canonicalShape} | '
            '${symbol.name} | '
            '${symbol.unitOrDomain.isEmpty ? '—' : symbol.unitOrDomain}',
      if (hypotheses.isNotEmpty)
        isEnglish
            ? 'Falsifiable hypothesis matrix:'
            : 'مصفوفة الفرضيات القابلة للتكذيب:',
      for (final hypothesis in hypotheses.take(4))
        '- ${hypothesis.toPromptLine(isEnglish: isEnglish)}',
      if (concepts.isNotEmpty)
        '${isEnglish ? 'Concept DAG order' : 'ترتيب رسم المفاهيم'}: '
            '${conceptOrder.join(' → ')}',
      if (baselines.isNotEmpty)
        '${isEnglish ? 'Locked baseline models (Engine 4)' : 'النماذج المرجعية المثبتة (المحرك الرابع)'}: '
            '${baselineNames.join('; ')}',
      if (lessons.isNotEmpty)
        isEnglish
            ? 'Episodic constraints (never repeat these defects):'
            : 'قيود الذاكرة العرضية (لا تكرر هذه العيوب):',
      for (final lesson in lessons.take(4)) '- $lesson',
    ];
    final buffer = StringBuffer();
    var words = 0;
    for (final line in lines) {
      final lineWords = _wordCount(line);
      if (words > 0 && words + lineWords > maxWords) break;
      buffer.writeln(line);
      words += lineWords;
    }
    return buffer.toString().trimRight();
  }

  /// Word count of [toPromptBlock] for the `< 700 words` contract.
  int promptWordCount({bool isEnglish = false}) =>
      _wordCount(toPromptBlock(isEnglish: isEnglish));

  String toSummary({required bool isEnglish}) => [
    isEnglish ? 'ResearchIR v$version' : 'ResearchIR الإصدار $version',
    '${symbols.length} ${isEnglish ? 'symbols' : 'رمزًا'}',
    '${hypotheses.length} ${isEnglish ? 'hypotheses' : 'فرضية'}',
    '${concepts.length} ${isEnglish ? 'DAG nodes' : 'عقدة في الرسم'}',
    '${baselines.length} ${isEnglish ? 'baselines' : 'نموذجًا مرجعيًا'}',
  ].join(' · ');

  /// Compact JSON contract handed to the downstream engines.
  String get summaryJson => jsonEncode(toJson());

  static String _baseSymbol(String symbol) {
    var base = symbol.trim();
    base = base.replaceAll(RegExp(r'[_^]\{[^}]*\}'), '');
    base = base.replaceAll(RegExp(r'[_^].*$'), '');
    base = base.replaceAll(RegExp(r'[\\{}$]'), '').trim();
    return base;
  }
}

/// Outcome of one `ResearchIR` compilation.
class ResearchIrCompilation {
  const ResearchIrCompilation({
    required this.ir,
    this.issues = const [],
    this.repairs = const [],
    this.generatedByModel = false,
  });

  final ResearchIr ir;

  /// Hard defects the validator could not repair deterministically.
  final List<String> issues;

  /// Deterministic repairs applied (collisions, cycles, missing shapes…).
  final List<String> repairs;
  final bool generatedByModel;

  bool get passed => issues.isEmpty;

  String get feedback => [
    for (final issue in issues) '- $issue',
    for (final repair in repairs) '- repaired: $repair',
  ].join('\n');
}

/// Engine 2's Research Architect: compiles and validates the deterministic
/// `ResearchIR.json` artefact before Engine 3 is allowed to run.
///
/// Pass 2A compiles the artefact (`temperature 0.10`, `max_tokens 8192`); the
/// Dart validator below is the source of truth, and one automatic repair retry
/// is issued when it rejects the model answer. Pass 2B (`temperature 0.30`)
/// writes Sections 1–2 from the locked artefact through [splitPassSuffix].
class ResearchIrCompiler {
  const ResearchIrCompiler();

  static const double passATemperature = 0.10;
  static const double passBTemperature = 0.30;
  static const int maxTokens = 8192;
  static const int maxRepairAttempts = 1;
  static const int maxSymbols = 24;
  static const int minBaselines = 3;
  static const int maxBaselines = 4;
  static const int maxSummaryWords = 700;

  /// Pass 2A request: compile `ResearchIR.json` from Engine 1's dossier.
  ({String system, String user}) passARequest({
    required String topic,
    required List<ResearchChapter> chapters,
    required List<ResearchEvidenceCard> cards,
    String dossierDigest = '',
    List<String> lessons = const [],
    bool isEnglish = false,
  }) {
    final titles = [
      for (var index = 0; index < chapters.length; index++)
        '${index + 1}. ${chapters[index].title}',
    ];
    final sources = [
      for (final card in cards.take(16))
        '[${card.number}] ${_clip(card.title, 120)}',
    ];
    final lessonBlock = lessons.isEmpty
        ? ''
        : (isEnglish
              ? '\nSTRICT CONSTRAINTS FROM EPISODIC MEMORY (violating any one '
                    'of them fails the artefact):\n'
                    '${[for (final lesson in lessons.take(12)) '- $lesson'].join('\n')}\n'
              : '\nقيود صارمة من الذاكرة العرضية (مخالفة أي منها تُفشل العقد):\n'
                    '${[for (final lesson in lessons.take(12)) '- $lesson'].join('\n')}\n');
    final system = isEnglish
        ? 'You are the Research Architect of a peer-reviewed statistics paper. '
              'You compile one deterministic ResearchIR.json artefact — a typed '
              'symbol/dimensionality table, a falsifiable hypothesis matrix, a '
              'concept dependency DAG and a baseline trade-off matrix. You '
              'answer with strict JSON only: no prose, no markdown fences.'
        : 'أنت مهندس البحث في ورقة إحصائية محكّمة. تُصرّف عقدًا حتميًا واحدًا '
              'ResearchIR.json يتضمن جدول رموز وأبعاد مصنّفًا، ومصفوفة فرضيات '
              'قابلة للتكذيب، ورسمًا هرميًا لتبعية المفاهيم، ومصفوفة مفاضلات '
              'للنماذج المرجعية. تُجيب بـ JSON صارم فقط دون أي نص أو أسوار.';
    final user = isEnglish
        ? 'Topic: "$topic"\n\nSections:\n${titles.join('\n')}\n\n'
              'Verified sources:\n${sources.join('\n')}\n\n'
              '${dossierDigest.trim().isEmpty ? '' : 'Harvested evidence digest:\n${_clip(dossierDigest, 2600)}\n\n'}'
              'Compile the artefact with EXACTLY this schema:\n'
              '{"symbols":[{"symbol":"y_t","name":"observed series",'
              '"math_type":"vector|matrix|tensor|scalar|operator|distribution",'
              '"shape":"(T,)","unit_or_domain":"ℝ^T"}],'
              '"hypotheses":[{"id":"H0","statement":"...","target_metric":"",'
              '"expected_effect":"","falsification_criterion":""},'
              '{"id":"H1","statement":"...","target_metric":"CRPS",'
              '"expected_effect":"-5% vs best baseline",'
              '"falsification_criterion":"posterior 95% interval of the CRPS '
              'difference includes 0"}],'
              '"concept_dag":[{"id":"c1","concept":"stationarity",'
              '"depends_on":[]}],'
              '"baselines":[{"name":"SARIMA","family":"classical",'
              '"axes":{"uncertainty":"partial","missing_data":"listwise",'
              '"scalability":"O(T)","robustness":"low",'
              '"interpretability":"high"},"citations":[2]}]}\n'
              'RULES: one symbol per meaning (no collisions); every vector, '
              'matrix, tensor and operator carries an explicit shape; exactly '
              'one null hypothesis H0 plus 2–3 quantitative alternatives H1–H3, '
              'each bound to a target metric, an expected effect and an explicit '
              'falsification criterion; the concept DAG is acyclic and ordered; '
              'exactly 3–4 competing baseline methods with the five engineering '
              'axes filled.$lessonBlock'
        : 'الموضوع: «$topic»\n\nالفصول:\n${titles.join('\n')}\n\n'
              'المصادر الموثقة:\n${sources.join('\n')}\n\n'
              '${dossierDigest.trim().isEmpty ? '' : 'ملخص الأدلة المحصودة:\n${_clip(dossierDigest, 2600)}\n\n'}'
              'صرّف العقد بهذا المخطط حرفيًا:\n'
              '{"symbols":[{"symbol":"y_t","name":"السلسلة المشاهدة",'
              '"math_type":"vector|matrix|tensor|scalar|operator|distribution",'
              '"shape":"(T,)","unit_or_domain":"ℝ^T"}],'
              '"hypotheses":[{"id":"H0","statement":"...","target_metric":"",'
              '"expected_effect":"","falsification_criterion":""},'
              '{"id":"H1","statement":"...","target_metric":"CRPS",'
              '"expected_effect":"انخفاض 5% عن أفضل نموذج مرجعي",'
              '"falsification_criterion":"فترة ثقة لاحقة 95% لفرق CRPS تشمل 0"}],'
              '"concept_dag":[{"id":"c1","concept":"الاستقرارية",'
              '"depends_on":[]}],'
              '"baselines":[{"name":"SARIMA","family":"كلاسيكي",'
              '"axes":{"uncertainty":"جزئي","missing_data":"حذف سطري",'
              '"scalability":"O(T)","robustness":"منخفض",'
              '"interpretability":"مرتفع"},"citations":[2]}]}\n'
              'القواعد: رمز واحد لكل معنى (يُمنع التداخل)؛ كل متجه أو مصفوفة أو '
              'تنسور أو مؤثر يحمل بعدًا صريحًا؛ فرضية صفرية واحدة H0 مع 2–3 '
              'فرضيات بديلة كمية H1–H3 مرتبطة بمقياس هدف وأثر متوقع ومعيار '
              'تكذيب صريح؛ رسم المفاهيم بلا دورات ومرتّب؛ 3–4 نماذج مرجعية '
              'منافسة بمحاور الهندسة الخمسة مكتملة.$lessonBlock';
    return (system: system, user: user);
  }

  /// Compiles and validates one raw model answer.
  ResearchIrCompilation compile(
    String raw, {
    required String topic,
    required List<ResearchChapter> chapters,
    required List<ResearchEvidenceCard> cards,
    List<String> lessons = const [],
    bool isEnglish = false,
    String modelForm = '',
    String observationEquation = '',
    String stateEquation = '',
  }) {
    final decoded = _decodeObject(raw);
    if (decoded == null) {
      return ResearchIrCompilation(
        ir: deterministic(
          topic: topic,
          chapters: chapters,
          cards: cards,
          lessons: lessons,
          isEnglish: isEnglish,
          modelForm: modelForm,
          observationEquation: observationEquation,
          stateEquation: stateEquation,
        ),
        issues: const ['ResearchIR JSON is missing or not parseable'],
      );
    }
    final issues = <String>[];
    final repairs = <String>[];

    final symbols = _parseSymbols(decoded['symbols'], issues, repairs);
    final hypotheses = _parseHypotheses(
      decoded['hypotheses'],
      isEnglish: isEnglish,
      issues: issues,
      repairs: repairs,
    );
    final concepts = _parseConcepts(
      decoded['concept_dag'] ?? decoded['concepts'],
      chapters: chapters,
      isEnglish: isEnglish,
      issues: issues,
      repairs: repairs,
    );
    final baselines = _parseBaselines(
      decoded['baselines'] ?? decoded['baseline_models'],
      cards: cards,
      isEnglish: isEnglish,
      issues: issues,
      repairs: repairs,
    );

    return ResearchIrCompilation(
      ir: ResearchIr(
        topic: topic,
        symbols: symbols,
        hypotheses: hypotheses,
        concepts: concepts,
        baselines: baselines,
        lessons: [
          for (final lesson in lessons)
            if (lesson.trim().isNotEmpty) lesson.trim(),
        ],
        modelForm: modelForm.trim().isEmpty
            ? decoded['model_form']?.toString().trim() ?? ''
            : modelForm,
        observationEquation: observationEquation.trim().isEmpty
            ? decoded['observation_equation']?.toString().trim() ?? ''
            : observationEquation,
        stateEquation: stateEquation.trim().isEmpty
            ? decoded['state_equation']?.toString().trim() ?? ''
            : stateEquation,
      ),
      issues: issues,
      repairs: repairs,
      generatedByModel: true,
    );
  }

  /// Pass 2A with one automatic repair retry and a deterministic fallback.
  Future<ResearchIrCompilation> build({
    required String topic,
    required List<ResearchChapter> chapters,
    required List<ResearchEvidenceCard> cards,
    required AgentCompletion complete,
    EvidenceDossier dossier = EvidenceDossier.empty,
    List<String> lessons = const [],
    bool isEnglish = false,
    String modelForm = '',
    String observationEquation = '',
    String stateEquation = '',
  }) async {
    final request = passARequest(
      topic: topic,
      chapters: chapters,
      cards: cards,
      dossierDigest: dossier.isEmpty
          ? ''
          : dossier.toPromptBlock(isEnglish: isEnglish, maxChunks: 6),
      lessons: lessons,
      isEnglish: isEnglish,
    );
    ResearchIrCompilation? best;
    for (var attempt = 0; attempt <= maxRepairAttempts; attempt++) {
      final user = attempt == 0
          ? request.user
          : [
              request.user,
              '',
              isEnglish
                  ? 'THE PREVIOUS ResearchIR.json FAILED THE DETERMINISTIC '
                        'VALIDATOR. REPAIR EVERY ISSUE AND RETURN THE COMPLETE '
                        'JSON AGAIN:'
                  : 'فشل ResearchIR.json السابق في المدقق الحتمي. أصلح كل عيب '
                        'وأعد إخراج العقد كاملًا:',
              ...?best?.issues.map((issue) => '- $issue'),
            ].join('\n');
      String raw;
      try {
        raw = await complete(request.system, user);
      } on Object {
        break;
      }
      final compiled = compile(
        raw,
        topic: topic,
        chapters: chapters,
        cards: cards,
        lessons: lessons,
        isEnglish: isEnglish,
        modelForm: modelForm,
        observationEquation: observationEquation,
        stateEquation: stateEquation,
      );
      if (best == null || compiled.issues.length < best.issues.length) {
        best = compiled;
      }
      if (compiled.passed && compiled.ir.isUsable) return compiled;
    }
    return ResearchIrCompilation(
      ir: deterministic(
        topic: topic,
        chapters: chapters,
        cards: cards,
        lessons: lessons,
        isEnglish: isEnglish,
        modelForm: modelForm,
        observationEquation: observationEquation,
        stateEquation: stateEquation,
      ),
      issues:
          best?.issues ?? const ['ResearchIR agent returned no usable JSON'],
      repairs: best?.repairs ?? const [],
    );
  }

  /// Deterministic artefact used when the architect agent is unavailable.
  ResearchIr deterministic({
    required String topic,
    required List<ResearchChapter> chapters,
    required List<ResearchEvidenceCard> cards,
    List<String> lessons = const [],
    bool isEnglish = false,
    String modelForm = 'additive',
    String observationEquation = '',
    String stateEquation = '',
    Map<String, String> contractSymbols = const {},
  }) {
    final symbols = contractSymbols.isEmpty
        ? _defaultSymbols()
        : _symbolsFromContract(contractSymbols);
    final concepts = <ConceptNode>[
      for (var index = 0; index < chapters.length; index++)
        ConceptNode(
          id: 'c${index + 1}',
          concept: chapters[index].title.trim().isEmpty
              ? (isEnglish ? 'Concept ${index + 1}' : 'المفهوم ${index + 1}')
              : chapters[index].title.trim(),
          dependsOn: index == 0 ? const [] : ['c$index'],
        ),
    ];
    final citations = [for (final card in cards.take(2)) card.number];
    return ResearchIr(
      topic: topic,
      symbols: symbols,
      hypotheses: _deterministicHypotheses(isEnglish: isEnglish),
      concepts: concepts,
      baselines: _deterministicBaselines(
        isEnglish: isEnglish,
        citations: citations,
      ),
      lessons: [
        for (final lesson in lessons)
          if (lesson.trim().isNotEmpty) lesson.trim(),
      ],
      modelForm: modelForm,
      observationEquation: observationEquation,
      stateEquation: stateEquation,
    );
  }

  /// Pass 2B suffix: the single notation table lives in Section 1 only.
  String splitPassSuffix({
    required int chapterIndex,
    required ResearchIr ir,
    bool isEnglish = false,
  }) {
    if (ir.isEmpty) return '';
    if (chapterIndex == 0) {
      return [
        isEnglish
            ? 'PASS 2B — SECTION 1 (Problem Formulation, Falsifiable Hypotheses '
                  '& Canonical Notation). Bind every research question to the '
                  'hypothesis matrix below; the null hypothesis and each '
                  'alternative must appear verbatim with its metric, expected '
                  'effect and falsification criterion.'
            : 'التمريرة 2B — القسم الأول (صياغة الإشكالية والفرضيات القابلة '
                  'للتكذيب وميثاق الرموز). اربط كل سؤال بحثي بمصفوفة الفرضيات '
                  'أدناه، واذكر الفرضية الصفرية وكل فرضية بديلة حرفيًا مع '
                  'مقياسها وأثرها المتوقع ومعيار تكذيبها.',
        ir.toPromptBlock(isEnglish: isEnglish),
        isEnglish
            ? 'SINGLE NOTATION TABLE RULE: render the following table ONCE, in '
                  'this section, as "Canonical Notation and Dimensionality '
                  'Contract". Never reprint it later.\n\n'
                  '${ir.notationTable(isEnglish: true)}'
            : 'قاعدة جدول الرموز الواحد: اعرض الجدول التالي مرة واحدة في هذا '
                  'القسم بعنوان «عقد الرموز والأبعاد المعياري»، ويُمنع إعادة '
                  'طباعته لاحقًا.\n\n${ir.notationTable()}',
      ].join('\n\n');
    }
    if (chapterIndex == 1) {
      return [
        isEnglish
            ? 'PASS 2B — SECTION 2 (Knowledge-Graph Literature Review, Conflict '
                  'Matrix & Architectural Trade-Offs). Organise the review as '
                  'relationship edges — "[k] supports X", "[k] challenges X '
                  'because Y" — and close with a "Synthesized Gap" paragraph, a '
                  'conflict matrix and the architectural trade-off matrix of the '
                  'locked baselines.'
            : 'التمريرة 2B — القسم الثاني (مراجعة أدبيات كرسم معرفة، ومصفوفة '
                  'تعارض، ومفاضلات معمارية). نظّم المراجعة كحواف علاقة — '
                  '«[k] يدعم X»، «[k] يعارض X بسبب Y» — واختم بفقرة «الفجوة '
                  'المُركّبة» ومصفوفة تعارض ومصفوفة مفاضلات معمارية للنماذج '
                  'المرجعية المثبتة.',
        ir.toPromptBlock(isEnglish: isEnglish),
        isEnglish
            ? 'LOCKED BASELINE MODELS (Engine 4 must compare exactly these): '
                  '${ir.baselineNames.join('; ')}.\n'
                  'SINGLE NOTATION TABLE RULE: do NOT reprint the canonical '
                  'notation or symbol table — it belongs to Section 1 only; '
                  'reuse the locked symbols by reference.'
            : 'النماذج المرجعية المثبتة (يقارنها المحرك الرابع حصرًا): '
                  '${ir.baselineNames.join('؛ ')}.\n'
                  'قاعدة جدول الرموز الواحد: يُمنع إعادة طباعة جدول الرموز أو '
                  'عقد الأبعاد — فهو من اختصاص القسم الأول فقط؛ أعد استخدام '
                  'الرموز المثبتة بالإشارة.',
      ].join('\n\n');
    }
    return ir.toPromptBlock(isEnglish: isEnglish);
  }

  /// Removes every duplicate notation table so the canonical contract appears
  /// exactly once, in Section 1.
  ({Map<int, String> chapters, int removed}) stripDuplicateNotationTables(
    Map<int, String> chapters,
  ) => const FoundationsEngine().stripDuplicateNotationTables(chapters);

  static List<ResearchSymbol> _defaultSymbols() => const [
    ResearchSymbol(
      symbol: 'y_t',
      name: 'observed series',
      mathType: ResearchSymbol.vector,
      shape: '(T,)',
      unitOrDomain: 'ℝ^T',
    ),
    ResearchSymbol(
      symbol: 'θ_t',
      name: 'latent state vector',
      mathType: ResearchSymbol.vector,
      shape: '(p,)',
      unitOrDomain: 'ℝ^p',
    ),
    ResearchSymbol(
      symbol: 'ε_t',
      name: 'observation innovation',
      mathType: ResearchSymbol.vector,
      shape: '(T,)',
      unitOrDomain: 'ℝ^T',
    ),
    ResearchSymbol(
      symbol: 'σ_e',
      name: 'observation noise scale',
      mathType: ResearchSymbol.scalar,
      unitOrDomain: 'positive real',
    ),
    ResearchSymbol(
      symbol: 'F',
      name: 'state transition matrix',
      mathType: ResearchSymbol.matrix,
      shape: '(p, p)',
      unitOrDomain: 'dimensionless',
    ),
    ResearchSymbol(
      symbol: 'Q',
      name: 'process noise covariance',
      mathType: ResearchSymbol.matrix,
      shape: '(p, p)',
      unitOrDomain: 'variance',
    ),
    ResearchSymbol(
      symbol: 'R',
      name: 'observation noise covariance',
      mathType: ResearchSymbol.matrix,
      shape: '(T, T)',
      unitOrDomain: 'variance',
    ),
    ResearchSymbol(
      symbol: 'β',
      name: 'regression coefficient vector',
      mathType: ResearchSymbol.vector,
      shape: '(K,)',
      unitOrDomain: 'ℝ^K',
    ),
  ];

  static List<ResearchSymbol> _symbolsFromContract(Map<String, String> raw) {
    final symbols = <ResearchSymbol>[];
    final seen = <String>{};
    for (final entry in raw.entries) {
      final symbol = _cleanSymbol(entry.key);
      if (symbol.isEmpty || !seen.add(symbol)) continue;
      final definition = entry.value.trim();
      final lower = definition.toLowerCase();
      final type = lower.contains('matrix') || lower.contains('مصفوفة')
          ? ResearchSymbol.matrix
          : lower.contains('vector') ||
                lower.contains('متجه') ||
                lower.contains('state') ||
                lower.contains('حالة')
          ? ResearchSymbol.vector
          : ResearchSymbol.scalar;
      symbols.add(
        ResearchSymbol(
          symbol: symbol,
          name: definition.isEmpty ? symbol : definition,
          mathType: type,
          shape: ResearchSymbol.defaultShapeFor(type),
          unitOrDomain: 'unspecified',
        ),
      );
    }
    return symbols;
  }

  static List<ResearchHypothesis> _deterministicHypotheses({
    required bool isEnglish,
  }) => [
    ResearchHypothesis(
      id: 'H0',
      statement: isEnglish
          ? 'The proposed model is no better than the strongest locked '
                'baseline on any proper scoring rule.'
          : 'لا يتفوق النموذج المقترح على أقوى نموذج مرجعي مثبت في أي قاعدة '
                'تسجيل سليمة.',
    ),
    ResearchHypothesis(
      id: 'H1',
      statement: isEnglish
          ? 'The proposed hierarchical model lowers the out-of-sample CRPS '
                'against the strongest baseline.'
          : 'يخفض النموذج الهرمي المقترح قيمة CRPS خارج العينة مقارنة بأقوى '
                'نموذج مرجعي.',
      targetMetric: 'CRPS',
      expectedEffect: isEnglish
          ? 'at least a 5% reduction'
          : 'انخفاض لا يقل عن 5%',
      falsificationCriterion: isEnglish
          ? 'the 95% posterior interval of the CRPS difference includes zero'
          : 'فترة ثقة لاحقة 95% لفرق CRPS تشمل الصفر',
    ),
    ResearchHypothesis(
      id: 'H2',
      statement: isEnglish
          ? 'The proposed model improves out-of-sample ELPD-LOO without losing '
                'interval calibration.'
          : 'يحسّن النموذج المقترح ELPD-LOO خارج العينة دون إخلال بمعايرة '
                'الفترات.',
      targetMetric: 'ELPD-LOO',
      expectedEffect: isEnglish
          ? 'positive ELPD-LOO difference with interval coverage ≈ 0.90'
          : 'فرق ELPD-LOO موجب مع تغطية فترات ≈ 0.90',
      falsificationCriterion: isEnglish
          ? 'the ELPD-LOO difference is negative or interval coverage falls '
                'below 0.85'
          : 'فرق ELPD-LOO سالب أو هبوط تغطية الفترات دون 0.85',
    ),
  ];

  static List<BaselineMethod> _deterministicBaselines({
    required bool isEnglish,
    required List<int> citations,
  }) => [
    BaselineMethod(
      name: 'SARIMA',
      family: isEnglish ? 'classical' : 'كلاسيكي',
      axes: {
        'uncertainty': isEnglish
            ? 'analytic intervals only'
            : 'فترات تحليلية فقط',
        'missing_data': isEnglish ? 'listwise deletion' : 'حذف سطري',
        'scalability': 'O(T) per fit',
        'robustness': isEnglish
            ? 'low to structural breaks'
            : 'منخفض تجاه الكسور البنيوية',
        'interpretability': isEnglish ? 'high' : 'مرتفع',
      },
      citations: citations,
    ),
    BaselineMethod(
      name: 'ETS / TBATS',
      family: isEnglish ? 'exponential smoothing' : 'تمهيد أسي',
      axes: {
        'uncertainty': isEnglish ? 'approximate intervals' : 'فترات تقريبية',
        'missing_data': isEnglish
            ? 'not supported natively'
            : 'غير مدعوم أصليًا',
        'scalability': 'O(T) per fit',
        'robustness': isEnglish ? 'medium' : 'متوسط',
        'interpretability': isEnglish ? 'high' : 'مرتفع',
      },
      citations: citations,
    ),
    BaselineMethod(
      name: 'BSTS',
      family: isEnglish ? 'Bayesian structural' : 'بنيوي بايزي',
      axes: {
        'uncertainty': isEnglish ? 'full posterior' : 'توزيع لاحق كامل',
        'missing_data': isEnglish ? 'state augmentation' : 'توسيع الحالة',
        'scalability': 'O(T p^3) per sweep',
        'robustness': isEnglish ? 'medium' : 'متوسط',
        'interpretability': isEnglish ? 'medium-high' : 'متوسط إلى مرتفع',
      },
      citations: citations,
    ),
    BaselineMethod(
      name: 'Deep state-space (RNN/SSM)',
      family: isEnglish ? 'deep learning' : 'تعلم عميق',
      axes: {
        'uncertainty': isEnglish ? 'requires calibration' : 'يحتاج معايرة',
        'missing_data': isEnglish ? 'imputation required' : 'يحتاج تعويضًا',
        'scalability': 'O(T D^2) per epoch',
        'robustness': isEnglish ? 'data hungry' : 'شديد الاعتماد على البيانات',
        'interpretability': isEnglish ? 'low' : 'منخفض',
      },
      citations: citations,
    ),
  ];

  static List<ResearchSymbol> _parseSymbols(
    Object? raw,
    List<String> issues,
    List<String> repairs,
  ) {
    final symbols = <ResearchSymbol>[];
    if (raw is! List || raw.isEmpty) {
      issues.add('symbols table is missing or empty');
      return symbols;
    }
    final bySymbol = <String, ResearchSymbol>{};
    for (final entry in raw) {
      if (entry is! Map) {
        issues.add('a symbols entry is not an object');
        continue;
      }
      final symbol = _cleanSymbol(entry['symbol']?.toString() ?? '');
      if (symbol.isEmpty) {
        issues.add('a symbols entry has no symbol');
        continue;
      }
      final name =
          (entry['name'] ?? entry['definition'] ?? entry['meaning'] ?? '')
              .toString()
              .trim();
      if (name.isEmpty) {
        issues.add('symbol $symbol has no name');
        continue;
      }
      final rawType = (entry['math_type'] ?? entry['type'] ?? '').toString();
      var mathType = ResearchSymbol.normalizeType(rawType);
      if (mathType == null) {
        mathType = ResearchSymbol.scalar;
        repairs.add(
          'symbol $symbol declared an unknown math_type "$rawType"; locked to '
          'scalar',
        );
      }
      var shape = _cleanShape(entry['shape']?.toString() ?? '');
      if (shape.isEmpty &&
          ResearchSymbol.defaultShapeFor(mathType).isNotEmpty) {
        shape = ResearchSymbol.defaultShapeFor(mathType);
        repairs.add(
          'symbol $symbol ($mathType) had no explicit shape; locked to $shape',
        );
      }
      final resolved = ResearchSymbol(
        symbol: symbol,
        name: name,
        mathType: mathType,
        shape: shape,
        unitOrDomain:
            (entry['unit_or_domain'] ?? entry['unit'] ?? entry['domain'] ?? '')
                .toString()
                .trim(),
      );
      final existing = bySymbol[symbol];
      if (existing == null) {
        bySymbol[symbol] = resolved;
        symbols.add(resolved);
        continue;
      }
      if (existing.name.toLowerCase() == resolved.name.toLowerCase() &&
          existing.mathType == resolved.mathType) {
        repairs.add(
          'duplicate symbol $symbol with an identical meaning merged',
        );
        continue;
      }
      repairs.add(
        'symbol collision repaired: kept $symbol → "${existing.name}"; dropped '
        'the competing meaning "${resolved.name}"',
      );
    }
    if (symbols.isEmpty) issues.add('symbol table is empty after validation');
    if (symbols.length > maxSymbols) {
      repairs.add(
        'symbol table trimmed from ${symbols.length} to $maxSymbols entries',
      );
      return symbols.take(maxSymbols).toList(growable: false);
    }
    return symbols;
  }

  static List<ResearchHypothesis> _parseHypotheses(
    Object? raw, {
    required bool isEnglish,
    required List<String> issues,
    required List<String> repairs,
  }) {
    final parsed = <ResearchHypothesis>[];
    if (raw is List) {
      for (var index = 0; index < raw.length; index++) {
        final entry = raw[index];
        if (entry is! Map) continue;
        final hypothesis = ResearchHypothesis.fromJson(entry);
        var id = hypothesis.id.toUpperCase().replaceAll(
          RegExp(r'[^A-Z0-9]'),
          '',
        );
        if (id.isEmpty) {
          id = 'H${index + 1}';
          repairs.add('hypothesis #${index + 1} had no id; assigned $id');
        }
        if (id.startsWith('H') && id.length > 1) {
          id = 'H${id.substring(1)}';
        }
        parsed.add(hypothesis.copyWith(id: id));
      }
    }
    if (parsed.isEmpty) issues.add('hypothesis matrix is missing');

    final seen = <String>{};
    final unique = <ResearchHypothesis>[];
    for (final hypothesis in parsed) {
      if (!seen.add(hypothesis.id)) {
        repairs.add('duplicate hypothesis id ${hypothesis.id} dropped');
        continue;
      }
      if (!hypothesis.isComplete) {
        issues.add(
          hypothesis.isNull
              ? 'null hypothesis ${hypothesis.id} has no statement'
              : 'hypothesis ${hypothesis.id} is not quantitative: target_metric, '
                    'expected_effect and falsification_criterion are mandatory',
        );
        continue;
      }
      unique.add(hypothesis);
    }

    final nulls = [
      for (final h in unique)
        if (h.isNull) h,
    ];
    var alternatives = [
      for (final h in unique)
        if (!h.isNull) h,
    ];
    var result = <ResearchHypothesis>[];
    if (nulls.isEmpty) {
      issues.add('null hypothesis H0 is missing');
      final fallback = _deterministicHypotheses(isEnglish: isEnglish);
      result.add(fallback.first);
      repairs.add('null hypothesis H0 rebuilt deterministically');
    } else {
      result.add(nulls.first);
    }
    if (alternatives.length > 3) {
      repairs.add(
        'alternative hypotheses trimmed from ${alternatives.length} to 3',
      );
      alternatives = alternatives.take(3).toList(growable: false);
    }
    if (alternatives.length < 2) {
      issues.add(
        'fewer than two quantitative alternative hypotheses '
        '(found ${alternatives.length})',
      );
      final fallback = _deterministicHypotheses(isEnglish: isEnglish)
          .where((h) => !h.isNull)
          .toList(growable: false);
      for (final candidate in fallback) {
        if (alternatives.length >= 2) break;
        if (alternatives.any((h) => h.id == candidate.id)) continue;
        alternatives.add(candidate);
        repairs.add('alternative ${candidate.id} rebuilt deterministically');
      }
    }
    result.addAll(alternatives);
    if (result.length < 3) {
      issues.add('hypothesis matrix needs H0 plus at least two alternatives');
    }
    return result;
  }

  static List<ConceptNode> _parseConcepts(
    Object? raw, {
    required List<ResearchChapter> chapters,
    required bool isEnglish,
    required List<String> issues,
    required List<String> repairs,
  }) {
    final nodes = <ConceptNode>[];
    if (raw is List) {
      for (var index = 0; index < raw.length; index++) {
        final entry = raw[index];
        if (entry is! Map) continue;
        final node = ConceptNode.fromJson(entry);
        var id = node.id;
        if (id.isEmpty) {
          id = 'c${index + 1}';
          repairs.add('concept #${index + 1} had no id; assigned $id');
        }
        nodes.add(node.copyWith(id: id));
      }
    }
    if (nodes.isEmpty) {
      issues.add('concept dependency DAG is missing');
      for (var index = 0; index < chapters.length; index++) {
        nodes.add(
          ConceptNode(
            id: 'c${index + 1}',
            concept: chapters[index].title.trim().isEmpty
                ? (isEnglish ? 'Concept ${index + 1}' : 'المفهوم ${index + 1}')
                : chapters[index].title.trim(),
            dependsOn: index == 0 ? const [] : ['c$index'],
          ),
        );
      }
      repairs.add('concept DAG rebuilt from the section plan');
      return nodes;
    }

    final unique = <ConceptNode>[];
    final seen = <String>{};
    for (final node in nodes) {
      var candidate = node;
      if (!seen.add(candidate.id)) {
        final renamed = '${candidate.id}-2';
        repairs.add('duplicate concept id ${candidate.id} renamed to $renamed');
        candidate = candidate.copyWith(id: renamed);
        seen.add(renamed);
      }
      unique.add(candidate);
    }
    final ids = {for (final node in unique) node.id};
    final cleaned = <ConceptNode>[];
    for (final node in unique) {
      final unknown = [
        for (final dependency in node.dependsOn)
          if (!ids.contains(dependency) || dependency == node.id) dependency,
      ];
      if (unknown.isNotEmpty) {
        repairs.add(
          'concept ${node.id} dropped unknown/self dependencies '
          '${unknown.join(', ')}',
        );
      }
      cleaned.add(
        node.copyWith(
          dependsOn: [
            for (final dependency in node.dependsOn)
              if (ids.contains(dependency) && dependency != node.id) dependency,
          ],
        ),
      );
    }
    return _topologicalOrder(cleaned, repairs);
  }

  static List<ConceptNode> _topologicalOrder(
    List<ConceptNode> nodes,
    List<String> repairs,
  ) {
    final remaining = [...nodes];
    final ordered = <ConceptNode>[];
    final done = <String>{};
    while (remaining.isNotEmpty) {
      final ready = remaining.indexWhere(
        (node) => node.dependsOn.every(done.contains),
      );
      if (ready >= 0) {
        final node = remaining.removeAt(ready);
        ordered.add(node);
        done.add(node.id);
        continue;
      }
      // Deterministic cycle break: resolve the earliest remaining node and drop
      // only its unresolved incoming edges.
      final node = remaining.removeAt(0);
      final broken = [
        for (final dependency in node.dependsOn)
          if (!done.contains(dependency)) dependency,
      ];
      repairs.add(
        'concept DAG cycle broken at ${node.id}: dropped unresolved '
        'dependencies ${broken.join(', ')}',
      );
      final fixed = node.copyWith(
        dependsOn: [
          for (final dependency in node.dependsOn)
            if (done.contains(dependency)) dependency,
        ],
      );
      ordered.add(fixed);
      done.add(fixed.id);
    }
    return ordered;
  }

  static List<BaselineMethod> _parseBaselines(
    Object? raw, {
    required List<ResearchEvidenceCard> cards,
    required bool isEnglish,
    required List<String> issues,
    required List<String> repairs,
  }) {
    final parsed = <BaselineMethod>[];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is! Map) continue;
        final baseline = BaselineMethod.fromJson(entry);
        if (baseline.name.isEmpty) continue;
        parsed.add(baseline);
      }
    }
    final seen = <String>{};
    var unique = <BaselineMethod>[];
    for (final baseline in parsed) {
      if (!seen.add(baseline.name.toLowerCase())) {
        repairs.add('duplicate baseline "${baseline.name}" dropped');
        continue;
      }
      unique.add(baseline);
    }
    if (unique.length > maxBaselines) {
      repairs.add('baseline matrix trimmed to $maxBaselines methods');
      unique = unique.take(maxBaselines).toList(growable: false);
    }
    if (unique.length < minBaselines) {
      issues.add(
        'baseline trade-off matrix needs 3–4 competing methods '
        '(found ${unique.length})',
      );
      final citations = [for (final card in cards.take(2)) card.number];
      for (final fallback in _deterministicBaselines(
        isEnglish: isEnglish,
        citations: citations,
      )) {
        if (unique.length >= minBaselines) break;
        if (seen.contains(fallback.name.toLowerCase())) continue;
        unique.add(fallback);
        repairs.add('baseline "${fallback.name}" rebuilt deterministically');
      }
    }
    return unique;
  }

  static Map? _decodeObject(String raw) {
    final text = raw.replaceAll(RegExp(r'```[a-zA-Z]*'), '').trim();
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(text.substring(start, end + 1));
    } on FormatException {
      return null;
    }
    return decoded is Map ? decoded : null;
  }

  static String _clip(String text, int max) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length <= max ? clean : '${clean.substring(0, max)}…';
  }
}
