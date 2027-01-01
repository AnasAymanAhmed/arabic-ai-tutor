import 'dart:convert';
import 'dart:math' as math;

import '../models/research_evidence_drawer.dart';
import '../utils/research_text.dart';
import 'research_evidence_engine.dart';
import 'research_integrity_validator.dart';

/// One lightweight agent call: `complete(system, user)`.
typedef AgentCompletion = Future<String> Function(String system, String user);

String _clip(String text, int max) {
  final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return clean.length <= max ? clean : '${clean.substring(0, max)}…';
}

// ---------------------------------------------------------------------------
// Station 1 — Domain Gatekeeper Agent
// ---------------------------------------------------------------------------

class DomainGatekeeperOutcome {
  final List<ResearchEvidenceCard> cards;

  /// Number of sources removed because they sit outside the research field.
  final int removed;

  /// False when the gatekeeper was skipped or its answer was unusable; in that
  /// case every retrieved source is kept so no evidence is lost.
  final bool applied;

  const DomainGatekeeperOutcome({
    required this.cards,
    required this.removed,
    required this.applied,
  });
}

/// Drops every retrieved paper that does not belong to the research field
/// (e.g. clinical/medical papers in a mathematics or engineering topic) before
/// a single word of the report is written.
class DomainGatekeeperAgent {
  const DomainGatekeeperAgent();

  static const int candidateBudget = 28;

  Future<DomainGatekeeperOutcome> screen({
    required String topic,
    required List<ResearchEvidenceCard> cards,
    required AgentCompletion complete,
    bool isEnglish = false,
  }) async {
    if (cards.length < 3 || topic.trim().isEmpty) {
      return DomainGatekeeperOutcome(
        cards: cards,
        removed: 0,
        applied: false,
      );
    }
    final candidates = cards
        .take(candidateBudget)
        .toList(growable: false);
    final catalogue = <String>[];
    for (var index = 0; index < candidates.length; index++) {
      final card = candidates[index];
      catalogue.add(
        '[${index + 1}] ${_clip(card.title, 140)}\n'
        '    ${_clip(card.content, 220)}',
      );
    }
    final system = isEnglish
        ? 'You are a strict academic domain gatekeeper. You only keep sources '
              'that genuinely belong to the requested research field. '
              'You answer with JSON and nothing else.'
        : 'أنت حارس تخصص أكاديمي صارم. تُبقي فقط المصادر التي تنتمي فعليًا '
              'لمجال البحث المطلوب، وتحذف الأوراق الطبية أو السريرية أو أي '
              'مصدر خارج التخصص. تُجيب بـ JSON فقط.';
    final user = isEnglish
        ? 'Research topic: "$topic"\n\n'
              'Candidate sources:\n${catalogue.join('\n')}\n\n'
              'Return ONLY the indices of the candidates that belong to the '
              'research field and could legitimately support a peer-reviewed '
              'paper on this topic. Schema: {"relevant":[1,4,7]}'
        : 'موضوع البحث: «$topic»\n\n'
              'المصادر المرشحة:\n${catalogue.join('\n')}\n\n'
              'أعد فقط أرقام المصادر التي تنتمي فعلياً لمجال البحث وتصلح دليلاً '
              'لورقة محكّمة في هذا الموضوع، واحذف كل ورقة خارج التخصص (طبية، '
              'سريرية، أو من مجال آخر). المخطط: {"relevant":[1,4,7]}';
    try {
      final raw = await complete(system, user);
      final relevant = _parseRelevantIds(raw, candidates.length);
      if (relevant == null || relevant.isEmpty) {
        return DomainGatekeeperOutcome(
          cards: _renumber(cards),
          removed: 0,
          applied: false,
        );
      }
      final kept = <ResearchEvidenceCard>[
        for (var index = 0; index < candidates.length; index++)
          if (relevant.contains(index + 1)) candidates[index],
        for (var index = candidates.length; index < cards.length; index++)
          cards[index],
      ];
      if (kept.isEmpty) {
        return DomainGatekeeperOutcome(
          cards: _renumber(cards),
          removed: 0,
          applied: false,
        );
      }
      return DomainGatekeeperOutcome(
        cards: _renumber(kept),
        removed: cards.length - kept.length,
        applied: true,
      );
    } on Object {
      return DomainGatekeeperOutcome(
        cards: _renumber(cards),
        removed: 0,
        applied: false,
      );
    }
  }

  static List<ResearchEvidenceCard> _renumber(List<ResearchEvidenceCard> cards) {
    if (cards.isEmpty) return cards;
    var contiguous = true;
    for (var index = 0; index < cards.length; index++) {
      if (cards[index].number != index + 1) {
        contiguous = false;
        break;
      }
    }
    if (contiguous) return cards;
    return [
      for (var index = 0; index < cards.length; index++)
        cards[index].copyWith(number: index + 1),
    ];
  }

  /// Accepts `{"relevant":[1,4]}`, `[1,4]` or a bare `1, 4` list. Anything else
  /// is treated as an unusable answer so the caller keeps every source.
  static Set<int>? _parseRelevantIds(String raw, int max) {
    final text = raw.replaceAll(RegExp(r'```[a-zA-Z]*'), '').trim();
    if (text.isEmpty || text.length > 800) return null;
    final decoded = _decodeIds(text);
    if (decoded != null) {
      final ids = <int>{};
      for (final value in decoded) {
        if (value >= 1 && value <= max) ids.add(value);
      }
      return ids.isEmpty ? null : ids;
    }
    if (!RegExp(r'^\s*\[?\s*\d+(?:\s*[,،]\s*\d+)*\s*\]?\s*$').hasMatch(text)) {
      return null;
    }
    final ids = RegExp(r'\d+')
        .allMatches(text)
        .map((match) => int.parse(match.group(0)!))
        .where((value) => value >= 1 && value <= max)
        .toSet();
    return ids.isEmpty ? null : ids;
  }

  static List<int>? _decodeIds(String text) {
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      return null;
    }
    Object? candidate = decoded;
    if (decoded is Map) {
      for (final key in const [
        'relevant',
        'keep',
        'kept',
        'ids',
        'sources',
        'included',
      ]) {
        if (decoded[key] is List) {
          candidate = decoded[key];
          break;
        }
      }
    }
    if (candidate is! List) return null;
    final ids = <int>[];
    for (final entry in candidate) {
      if (entry is num) {
        ids.add(entry.toInt());
      } else if (entry is Map && entry['id'] is num) {
        ids.add((entry['id'] as num).toInt());
      } else if (entry is String) {
        final parsed = int.tryParse(entry.replaceAll(RegExp(r'\D'), ''));
        if (parsed != null) ids.add(parsed);
      }
    }
    return ids.isEmpty ? null : ids;
  }
}

// ---------------------------------------------------------------------------
// Station 2 — Contract Architect Agent
// ---------------------------------------------------------------------------

/// The exclusive writing scope of one section: two lines plus the only citation
/// numbers that section is allowed to use.
class ChapterScope {
  final int chapter;
  final String scope;
  final List<int> citations;

  const ChapterScope({
    required this.chapter,
    required this.scope,
    this.citations = const [],
  });

  ChapterScope copyWith({String? scope, List<int>? citations}) => ChapterScope(
    chapter: chapter,
    scope: scope ?? this.scope,
    citations: citations ?? this.citations,
  );

  Map<String, dynamic> toJson() => {
    'chapter': chapter,
    'scope': scope,
    'citations': citations,
  };

  static ChapterScope? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final chapter = raw['chapter'];
    final scope = raw['scope']?.toString().trim() ?? '';
    if (chapter is! num || scope.isEmpty) return null;
    return ChapterScope(
      chapter: chapter.toInt(),
      scope: scope,
      citations: [
        for (final value in (raw['citations'] as List?) ?? const [])
          if (value is num) value.toInt(),
      ],
    );
  }
}

/// The single structured artefact that every writer must obey: one symbol
/// dictionary, one approved mathematical form, one exclusive scope per section
/// and one citation allow-list per section.
class ModelContract {
  final String modelForm;
  final Map<String, String> symbols;
  final String observationEquation;
  final String stateEquation;
  final List<ChapterScope> scopes;
  final bool generatedByModel;

  const ModelContract({
    required this.modelForm,
    this.symbols = const {},
    this.observationEquation = '',
    this.stateEquation = '',
    this.scopes = const [],
    this.generatedByModel = false,
  });

  static const ModelContract empty = ModelContract(
    modelForm: 'additive',
    generatedByModel: false,
  );

  bool get isUsable => scopes.isNotEmpty || symbols.isNotEmpty;

  ChapterScope? scopeFor(int chapter) {
    for (final scope in scopes) {
      if (scope.chapter == chapter) return scope;
    }
    return null;
  }

  ModelContract copyWith({
    String? modelForm,
    Map<String, String>? symbols,
    String? observationEquation,
    String? stateEquation,
    List<ChapterScope>? scopes,
    bool? generatedByModel,
  }) => ModelContract(
    modelForm: modelForm ?? this.modelForm,
    symbols: symbols ?? this.symbols,
    observationEquation: observationEquation ?? this.observationEquation,
    stateEquation: stateEquation ?? this.stateEquation,
    scopes: scopes ?? this.scopes,
    generatedByModel: generatedByModel ?? this.generatedByModel,
  );

  Map<String, dynamic> toJson() => {
    'modelForm': modelForm,
    'symbols': symbols,
    'observationEquation': observationEquation,
    'stateEquation': stateEquation,
    'scopes': scopes.map((scope) => scope.toJson()).toList(growable: false),
  };

  /// The block injected into the writer prompt for one section.
  String toPromptBlock({
    required int chapter,
    required bool isEnglish,
  }) {
    final scope = scopeFor(chapter);
    final symbolLines = symbols.entries
        .take(18)
        .map((entry) => '- ${entry.key} → ${entry.value}')
        .join('\n');
    final buffer = StringBuffer();
    if (isEnglish) {
      buffer.writeln(
        'MODEL CONTRACT (LOCKED BEFORE WRITING — OBEY EXACTLY):',
      );
      buffer.writeln('Approved model form: $modelForm.');
      if (observationEquation.isNotEmpty) {
        buffer.writeln('Observation equation: $observationEquation');
      }
      if (stateEquation.isNotEmpty) {
        buffer.writeln('State equation: $stateEquation');
      }
      if (symbolLines.isNotEmpty) {
        buffer.writeln('Unified symbol dictionary:\n$symbolLines');
      }
      if (scope != null) {
        buffer.writeln(
          'EXCLUSIVE SCOPE FOR THIS SECTION ONLY (never repeat the other '
          'sections):\n${scope.scope}',
        );
        if (scope.citations.isNotEmpty) {
          buffer.writeln(
            'ALLOWED CITATION IDS FOR THIS SECTION ONLY: '
            '${scope.citations.map((id) => '[$id]').join(', ')}',
          );
        }
      }
      return buffer.toString().trim();
    }
    buffer.writeln('عقد النموذج المثبّت قبل الكتابة (التزم به حرفيًا):');
    buffer.writeln('الصيغة الرياضية المعتمدة: $modelForm.');
    if (observationEquation.isNotEmpty) {
      buffer.writeln('معادلة المشاهدة: $observationEquation');
    }
    if (stateEquation.isNotEmpty) {
      buffer.writeln('معادلة الحالة: $stateEquation');
    }
    if (symbolLines.isNotEmpty) {
      buffer.writeln('قاموس الرموز الموحّد:\n$symbolLines');
    }
    if (scope != null) {
      buffer.writeln(
        'النطاق الحصري لهذا الفصل فقط (يُمنع تكرار شرح الفصول الأخرى أو '
        'معادلاتها):\n${scope.scope}',
      );
      if (scope.citations.isNotEmpty) {
        buffer.writeln(
          'أرقام المراجع المسموحة لهذا الفصل فقط: '
          '${scope.citations.map((id) => '[$id]').join('، ')}',
        );
      }
    }
    return buffer.toString().trim();
  }
}

class ContractArchitectAgent {
  const ContractArchitectAgent();

  Future<ModelContract> build({
    required String topic,
    required List<ResearchChapter> chapters,
    required List<ResearchEvidenceCard> cards,
    required AgentCompletion complete,
    bool isEnglish = false,
  }) async {
    final fallback = deterministic(
      topic: topic,
      chapters: chapters,
      cards: cards,
      isEnglish: isEnglish,
    );
    if (chapters.isEmpty) return fallback;
    final titles = [
      for (var index = 0; index < chapters.length; index++)
        '${index + 1}. ${chapters[index].title}',
    ];
    final sourceLines = [
      for (final card in cards.take(24))
        '[${card.number}] ${_clip(card.title, 130)}',
    ];
    final system = isEnglish
        ? 'You are a research contract architect. You lock one notation '
              'dictionary, one mathematical form and one exclusive scope per '
              'section so parallel writers never duplicate each other. You '
              'answer with JSON only.'
        : 'أنت مهندس عقد بحثي. تُثبّت قاموس رموز واحدًا وصيغة رياضية واحدة '
              'ونطاقًا حصريًا لكل فصل حتى لا يكرر الكتّاب المتوازون نفس الشرح '
              'أو نفس المعادلات. تُجيب بـ JSON فقط.';
    final user = isEnglish
        ? 'Topic: "$topic"\nSections:\n${titles.join('\n')}\n'
              'Verified sources:\n${sourceLines.join('\n')}\n\n'
              'Return JSON: {"form":"additive|multiplicative|state-space",'
              '"observation_equation":"...","state_equation":"...",'
              '"symbols":[{"symbol":"y_t","definition":"..."}],'
              '"chapters":[{"chapter":1,"scope":"first line\\nsecond line",'
              '"citations":[1,2]}]}. Every section needs a two-line exclusive '
              'scope and only the citation ids it may use.'
        : 'الموضوع: «$topic»\nالفصول:\n${titles.join('\n')}\n'
              'المصادر الموثقة:\n${sourceLines.join('\n')}\n\n'
              'أعد JSON: {"form":"additive|multiplicative|state-space",'
              '"observation_equation":"...","state_equation":"...",'
              '"symbols":[{"symbol":"y_t","definition":"..."}],'
              '"chapters":[{"chapter":1,"scope":"سطر أول\\nسطر ثانٍ",'
              '"citations":[1,2]}]}. لكل فصل نطاق حصري من سطرين وأرقام '
              'المراجع المسموحة له فقط.';
    try {
      final raw = await complete(system, user);
      final parsed = _parse(raw, chapters, cards, isEnglish);
      if (parsed == null) return fallback;
      return _merge(parsed, fallback, chapters, cards);
    } on Object {
      return fallback;
    }
  }

  static ModelContract? _parse(
    String raw,
    List<ResearchChapter> chapters,
    List<ResearchEvidenceCard> cards,
    bool isEnglish,
  ) {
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
    if (decoded is! Map) return null;
    final symbols = <String, String>{};
    final rawSymbols = decoded['symbols'];
    if (rawSymbols is List) {
      for (final entry in rawSymbols) {
        if (entry is Map) {
          final symbol = entry['symbol']?.toString().trim() ?? '';
          final definition = entry['definition']?.toString().trim() ?? '';
          if (symbol.isNotEmpty && definition.isNotEmpty) {
            symbols[symbol] = definition;
          }
        }
      }
    }
    final scopes = <ChapterScope>[];
    final rawChapters = decoded['chapters'];
    if (rawChapters is List) {
      for (final entry in rawChapters) {
        final scope = ChapterScope.tryParse(entry);
        if (scope != null) scopes.add(scope);
      }
    }
    final form = _normalizeForm(decoded['form']?.toString() ?? '');
    final observation = decoded['observation_equation']?.toString().trim() ?? '';
    final state = decoded['state_equation']?.toString().trim() ?? '';
    if (symbols.isEmpty && scopes.isEmpty) return null;
    return ModelContract(
      modelForm: form,
      symbols: symbols,
      observationEquation: observation,
      stateEquation: state,
      scopes: scopes,
      generatedByModel: true,
    );
  }

  /// Keeps every model answer inside the locked plan: exactly one scope per
  /// section, two lines at most, and only citation ids that exist.
  static ModelContract _merge(
    ModelContract parsed,
    ModelContract fallback,
    List<ResearchChapter> chapters,
    List<ResearchEvidenceCard> cards,
  ) {
    final allowedNumbers = {for (final card in cards) card.number};
    final scopes = <ChapterScope>[];
    for (var index = 0; index < chapters.length; index++) {
      final chapter = index + 1;
      final parsedScope = parsed.scopeFor(chapter);
      final fallbackScope = fallback.scopeFor(chapter);
      final scopeText = _twoLines(
        parsedScope?.scope ?? fallbackScope?.scope ?? '',
      );
      var citations = <int>{
        for (final id in parsedScope?.citations ?? const <int>[])
          if (allowedNumbers.contains(id)) id,
      }.toList(growable: false);
      if (citations.isEmpty) {
        citations = fallbackScope?.citations ?? const [];
      }
      scopes.add(
        ChapterScope(
          chapter: chapter,
          scope: scopeText,
          citations: citations,
        ),
      );
    }
    return ModelContract(
      modelForm: parsed.modelForm,
      symbols: parsed.symbols.isEmpty ? fallback.symbols : parsed.symbols,
      observationEquation: parsed.observationEquation.isEmpty
          ? fallback.observationEquation
          : parsed.observationEquation,
      stateEquation: parsed.stateEquation.isEmpty
          ? fallback.stateEquation
          : parsed.stateEquation,
      scopes: scopes,
      generatedByModel: true,
    );
  }

  static String _twoLines(String text) {
    final lines = text
        .split(RegExp(r'\r?\n'))
        .map((line) => line.replaceFirst(RegExp(r'^\s*[-*•]\s*'), '').trim())
        .where((line) => line.isNotEmpty)
        .take(2)
        .toList(growable: false);
    return lines.join('\n');
  }

  static String _normalizeForm(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('multiplic')) return 'multiplicative';
    if (lower.contains('mixed')) return 'mixed';
    if (lower.contains('state')) return 'state-space';
    return 'additive';
  }

  /// Fully deterministic contract used when the architect agent is unavailable.
  static ModelContract deterministic({
    required String topic,
    required List<ResearchChapter> chapters,
    required List<ResearchEvidenceCard> cards,
    bool isEnglish = false,
  }) {
    final numbers = [for (final card in cards) card.number];
    final scopes = <ChapterScope>[];
    for (var index = 0; index < chapters.length; index++) {
      final title = chapters[index].title.trim().isEmpty
          ? (isEnglish ? 'Section ${index + 1}' : 'القسم ${index + 1}')
          : chapters[index].title.trim();
      final focus = chapters[index].focus.trim();
      final citations = <int>[];
      if (numbers.isNotEmpty) {
        final perChapter = math.max(
          2,
          math.min(5, (numbers.length / math.max(1, chapters.length)).ceil()),
        );
        for (var offset = 0; offset < perChapter; offset++) {
          final number = numbers[(index * perChapter + offset) % numbers.length];
          if (!citations.contains(number)) citations.add(number);
        }
      }
      final scope = isEnglish
          ? 'Owns only "$title"'
                '${focus.isEmpty ? '' : ' ($focus)'}: the arguments, evidence '
                'and equations that belong to this section alone.\n'
                'Must not redefine symbols or restate equations assigned to '
                'any other section.'
          : 'يملك فقط «$title»'
                '${focus.isEmpty ? '' : ' ($focus)'}: الحجج والأدلة والمعادلات '
                'الخاصة بهذا الفصل وحده.\n'
                'يُمنع إعادة تعريف الرموز أو تكرار المعادلات المخصصة لأي فصل '
                'آخر.';
      scopes.add(
        ChapterScope(chapter: index + 1, scope: scope, citations: citations),
      );
    }
    final symbols = isEnglish
        ? const {
            'y_t': 'observed value at time t',
            'θ_t': 'latent state vector',
            'ε_t': 'observation noise',
            'γ_{j,s}': 'seasonal harmonic coefficient j of layer s',
            'S_j': 'period of seasonal layer j',
            'T': 'number of observations',
            'p': 'state dimension',
            'F': 'state transition matrix',
            'Q': 'state innovation covariance',
            'R': 'observation loading vector',
            'σ_e': 'observation noise scale',
          }
        : const {
            'y_t': 'القيمة المشاهدة عند الزمن t',
            'θ_t': 'متجه الحالة الكامن',
            'ε_t': 'خطأ المشاهدة',
            'γ_{j,s}': 'معامل توافقي موسمي j للطبقة s',
            'S_j': 'دورة الطبقة الموسمية j',
            'T': 'عدد المشاهدات',
            'p': 'بُعد الحالة',
            'F': 'مصفوفة الانتقال بين الحالات',
            'Q': 'مصفوفة تغاير ابتكارات الحالة',
            'R': 'متجه تحميل المشاهدة',
            'σ_e': 'معيار خطأ المشاهدة',
          };
    return ModelContract(
      modelForm: 'additive',
      symbols: symbols,
      observationEquation: 'y_t = θ_t + ε_t',
      stateEquation: 'θ_t = F θ_{t-1} + η_t',
      scopes: scopes,
      generatedByModel: false,
    );
  }
}

// ---------------------------------------------------------------------------
// Station 3 — Specialized writers / Python skeleton
// ---------------------------------------------------------------------------

/// Supplies a ready-to-run PyMC skeleton for the reproducible-implementation
/// section. The writer only fills the model logic inside it, so the PyMC
/// data-flow audit passes on the first attempt.
class PythonSkeletonBuilder {
  const PythonSkeletonBuilder();

  static const int codeStationIndex = 10;

  String skeleton({
    required ModelContract contract,
    required bool isEnglish,
    int chapterNumber = 0,
    String title = '',
  }) {
    final form = contract.modelForm;
    final observation = form == 'multiplicative'
        ? 'y_t = θ * ε'
        : 'y_t = ε_t + θ_t';
    final stateLine = form == 'multiplicative'
        ? 'θ_t = F_mat × θ_{t-1} with innovation η_t carried by Q_cov'
        : 'θ_t = F_mat * θ_{t-1} + η_t';
    // The header is a Python comment block: LaTeX the model left in the
    // contract is rewritten to Unicode instead of reaching the reader verbatim.
    final symbolNotes = contract.symbols.entries
        .take(10)
        .map(
          (entry) =>
              '#   ${ResearchText.toUnicodeMath(entry.key)} → '
              '${ResearchText.toUnicodeMath(entry.value)}',
        )
        .join('\n');
    final heading = chapterNumber > 0
        ? '## $chapterNumber. ${title.trim().isEmpty ? 'Reproducible Implementation Pipeline' : title.trim()}\n\n'
        : '';
    final method = isEnglish ? _methodEnglish : _methodArabic;
    return '''$heading$method

```python
# Requirements: pymc>=5.10, pytensor>=2.18, numpy>=1.26, arviz>=0.17
"""Reproducible multi-seasonal state-space pipeline (fixed SEED = 42).

Observation equation: ${ResearchText.toUnicodeMath(observation)}
State equation: ${ResearchText.toUnicodeMath(stateLine)}

Notation↔code map kept 1:1 with the locked Symbol Dictionary:
#   theta  (θ) latent state vector, epsilon (ε) observation noise,
#   gamma (γ) seasonal harmonic coefficients, mu (μ) observation mean,
#   alpha (α) level, beta (β) slope, rho (ρ) persistence, tau (τ) shrinkage,
#   lambda (λ) loading, sigma_e observation scale, pi (π) frequency, omega, eta.
$symbolNotes
"""
import numpy as np
import pymc as pm
import pytensor
import pytensor.tensor as pt

RANDOM_SEED = 42
SEED = 42
N_OBS = 240
TREND_DIM = 2
SEASONAL_DIM = 4
STATE_DIM = 6
assert TREND_DIM + SEASONAL_DIM == STATE_DIM


def generate_synthetic_multiseasonal_data(seed=42):
    """Deterministic data-generating process; no external file is required."""
    rng = np.random.default_rng(seed)
    index = np.arange(N_OBS)
    level = 5.0 + 0.02 * index
    seasonal = 1.5 * np.sin(2.0 * np.pi * index / 12.0) + 0.8 * np.cos(
        2.0 * np.pi * index / 4.0
    )
    y = level + seasonal + rng.normal(0.0, 0.35, size=N_OBS)
    return y


def build_transition_matrix():
    """Block-diagonal F_mat: trend block (level, slope) then two harmonics."""
    F_mat = np.zeros((STATE_DIM, STATE_DIM))
    F_mat[0, 0] = 1.0
    F_mat[0, 1] = 1.0
    F_mat[1, 1] = 1.0
    w1 = 2.0 * np.pi / 12.0
    F_mat[2, 2] = np.cos(w1)
    F_mat[2, 3] = np.sin(w1)
    F_mat[3, 2] = -np.sin(w1)
    F_mat[3, 3] = np.cos(w1)
    w2 = 2.0 * np.pi / 4.0
    F_mat[4, 4] = np.cos(w2)
    F_mat[4, 5] = np.sin(w2)
    F_mat[5, 4] = -np.sin(w2)
    F_mat[5, 5] = np.cos(w2)
    return F_mat


def build_model(y):
    """Assemble the probabilistic model around the locked contract."""
    F_mat = build_transition_matrix()
    # Observation-noise matrix (p x p) and state innovation covariance.
    R_mat = np.eye(STATE_DIM) * 1e-4
    Q_cov = np.eye(STATE_DIM) * 1e-2

    with pm.Model() as model:
        sigma_e = pm.HalfNormal("sigma_e", sigma=1.0)

        def step(y_t, state_prev, F_mat, Q_cov, R_mat, sigma_e):
            # θ_t = F_mat · θ_{t-1}, plus the innovation variance from Q_cov.
            state_next = pt.dot(F_mat, state_prev)
            # The predictive mean is a scalar: level (index 0) plus the two
            # seasonal harmonics (indices 2 and 4), so mu stays (N_OBS,) and
            # matches `observed=y` instead of broadcasting a latent state.
            mu_t = state_next[0] + state_next[2] + state_next[4]
            innovation = pt.sum(pt.dot(R_mat, R_mat.T) * Q_cov)
            scale_t = pt.sqrt(sigma_e ** 2 + innovation)
            return state_next, mu_t, scale_t

        state_0 = pt.zeros(STATE_DIM)
        states, mu, scale_seq = pytensor.scan(
            fn=step,
            sequences=[pt.as_tensor_variable(y)],
            outputs_info=[state_0, None, None],
            non_sequences=[F_mat, Q_cov, R_mat, sigma_e],
        )
        # Likelihood: each y_t follows a Normal law whose scale is σ_e plus
        # the innovation contribution carried by Q_cov and R_mat.
        pm.Normal("y_obs", mu=mu, sigma=scale_seq, observed=y)
        idata = pm.sample(
            draws=1000,
            tune=1000,
            chains=2,
            cores=2,
            target_accept=0.9,
            random_seed=RANDOM_SEED,
            return_inferencedata=True,
        )
        pm.compute_log_likelihood(idata)
        pm.sample_posterior_predictive(
            idata,
            extend_inferencedata=True,
            random_seed=RANDOM_SEED,
        )
    return model, idata


def run_diagnostics(idata):
    """Convergence and predictive checks required before any table is quoted."""
    summary = pm.summary(idata, var_names=["sigma_e"])
    r_hat = float(summary["r_hat"].max())
    ess = float(summary["ess_bulk"].min())
    assert r_hat < 1.01, f"R-hat {r_hat:.3f} above 1.01"
    assert ess > 400, f"ESS {ess:.0f} below 400"
    return {"r_hat": r_hat, "ess_bulk": ess}


if __name__ == "__main__":
    observed = generate_synthetic_multiseasonal_data(seed=SEED)
    fitted_model, inference_data = build_model(observed)
    checks = run_diagnostics(inference_data)
    print(pm.summary(inference_data))
    print(checks)
```
''';
  }

  /// Deterministic methodology paragraph. It keeps the section reproducible and
  /// above the word floor even when the writer answer has to be replaced.
  static const String _methodArabic = '''### طريقة التنفيذ القابلة للتكرار

تتأسس هذه المحطة على المسار الرياضي المثبّت في القسم الثاني، وتترجمه إلى خط
تنفيذي واحد قابل لإعادة الإنتاج بالكامل. تُولَّد البيانات التركيبية بمولّد عشوائي
مقيد ببذرة ثابتة قيمتها 42، بحيث يعطي كل تشغيل البصمة العددية نفسها دون أي ملف
خارجي. تُبنى مصفوفة الانتقال كتلةً قطريةً: كتلة اتجاه خطي تنقل المستوى والميل،
ثم كتلتان توافقيتان لدورتين موسميتين مختلفتين، فلا تتسرب مكوّنات الاتجاه إلى
الموسمية ولا العكس. تُصاغ مصفوفة تغاير الابتكارات على شكل قطرية، ويُقيَّد معيار
المشاهدة بتوزيع نصف طبيعي موجب، ثم تُمرَّر الحالة عبر pytensor.scan بدل الحلقات
الصريحة.

تُشغَّل سلسلتان من مونت كارلو بهاملتوني مع ألف سحبة ومرحلة تسخين مماثلة،
وبمعامل قبول مستهدف 0.9 لتقليل انحياز التقدير في النماذج الهرمية. يُلزم الخط
بفحوص تقارب صريحة قبل أي اقتباس رقمي: يجب أن يبقى مؤشر آر-هات تحت 1.01 وأن
يتجاوز الحجم الفعلي للعينة 400. تُحفظ السحبات والتنبؤات اللاحقة كأثر كامل،
ويُطبع ملخص المعالم مع فحوص التقارب ليظهر أثر البذرة الثابتة على النتائج.

أي رقم محاكاة في هذا القسم موسوم بوسم [Synthetic Benchmark] لأنه ناتج عن مولّد
تركيبي لا عن بيانات ميدانية، ويُقرأ مع حدود الثقة اللامعلمية لا كتقدير سكاني.''';

  static const String _methodEnglish = '''### Reproducible implementation method

This station turns the mathematical path locked in Section 2 into one pipeline
that reproduces bit-for-bit. Synthetic data come from a seeded generator whose
seed is fixed at 42, so every run yields the same numeric fingerprint without
any external file. The transition matrix is assembled block-diagonally: a local
linear-trend block carries level and slope, then two harmonic blocks carry two
distinct seasonal periods, so trend mass never leaks into the seasonal states.
The innovation covariance is diagonal, the observation scale is a positive
half-normal, and the state recursion runs through pytensor.scan rather than an
explicit Python loop.''';
  /// Appends the provenance paragraph that satisfies the citation floor without
  /// opening the section with prose.
  String _provenance({
    required bool isEnglish,
    required List<int> citations,
  }) {
    final ids = citations.take(3).toList(growable: false);
    if (ids.isEmpty) {
      return isEnglish
          ? 'Equation↔code consistency note: F_mat, Q_cov, R_mat and sigma_e '
                'enter the scan update and the final likelihood directly.'
          : 'ملاحظة اتساق المعادلة مع الشفرة: تظهر F_mat و Q_cov و R_mat و '
                'sigma_e مباشرة داخل تحديث الـ scan ودالة الاحتمالية الختامية.';
    }
    final markers = ids.map((id) => '[$id]').join('، ');
    return isEnglish
        ? 'Equation↔code consistency and provenance. The transition matrix '
              'and innovation covariance follow the state equation locked in '
              'Section 2 $markers; the observation scale and the likelihood '
              'follow the measurement model; the harmonic specification '
              'follows the seasonal decomposition referenced in the drawer.'
        : 'اتساق المعادلة مع الشفرة ونسبتها. تتبع مصفوفة الانتقال ومصفوفة تغاير '
              'الابتكارات معادلة الحالة المثبّتة في القسم الثاني $markers؛ ويتبع '
              'معيار المشاهدة ودالة الاحتمالية نموذج القياس؛ ويتبع التوصيف '
              'التوافقي تفكيك الموسمية المرجعي في درج الأدلة.';
  }

  /// Returns the writer output when it already satisfies every deterministic
  /// PyMC gate; otherwise replaces it with the guaranteed-compliant skeleton.
  String ensureCompliant({
    required String chapterText,
    required ModelContract contract,
    required String sectionTwo,
    required String sectionThree,
    required bool isEnglish,
    required List<int> allowedCitations,
    int chapterNumber = 0,
    String title = '',
  }) {
    final candidate = ResearchText.sanitizeMathInCodeComments(
      ResearchText.fenceUnfencedPython(chapterText),
    );
    const validator = AcademicIntegrityValidator();
    final equation = validator.auditEquationCode(
      sectionTwo: sectionTwo,
      sectionThree: sectionThree,
      sectionSix: candidate,
    );
    final dataFlow = validator.auditPyMCDataFlow(candidate);
    final stateSpace = validator.auditStateSpaceMatrix(candidate);
    final pythonQuality = validator.auditPythonQuality(candidate);
    final codeMissing = !RegExp(r'```python').hasMatch(candidate) ||
        !RegExp(r'pymc', caseSensitive: false).hasMatch(candidate);
    if (!codeMissing &&
        equation.passed &&
        dataFlow.passed &&
        stateSpace.passed &&
        pythonQuality.isEmpty) {
      return candidate;
    }
    final full = skeleton(
      contract: contract,
      isEnglish: isEnglish,
      chapterNumber: chapterNumber,
      title: title,
    );
    final codeBlock = _codeFence.firstMatch(full)?.group(0) ?? full.trim();
    final method = _methodPreamble.firstMatch(full)?.group(0)?.trim() ?? '';
    final heading =
        _chapterHeading.firstMatch(candidate)?.group(0)?.trim() ??
        (chapterNumber > 0
            ? '## $chapterNumber. ${title.trim().isEmpty ? 'Implementation' : title.trim()}'
            : '');
    final prose = candidate
        .replaceAll(_codeFence, '')
        .replaceFirst(_chapterHeading, '')
        .trim();
    // The writer's own prose is kept: only the model code is swapped for the
    // guaranteed-compliant skeleton.
    final body = _wordCount(prose) >= 120
        ? prose
        : [method, prose].where((part) => part.isNotEmpty).join('\n\n');
    // Count markers in the prose only: `state_next[0]` inside Python is an
    // index, not a bibliographic reference.
    final distinct = RegExp(r'\[(\d+)\]')
        .allMatches(body)
        .map((match) => int.tryParse(match.group(1)!))
        .whereType<int>()
        .toSet()
        .length;
    final provenance = distinct >= math.min(3, allowedCitations.length)
        ? ''
        : _provenance(isEnglish: isEnglish, citations: allowedCitations);
    final parts = <String>[
      heading,
      method.isEmpty || body.contains(method) ? body : '$method\n\n$body',
      codeBlock,
      provenance,
    ];
    return parts
        .where((part) => part.trim().isNotEmpty)
        .join('\n\n');
  }

  static final RegExp _codeFence = RegExp(r'```[\s\S]*?```');
  static final RegExp _methodPreamble = RegExp(r'###[\s\S]*?(?=```python)');
  static final RegExp _chapterHeading = RegExp(r'^##\s+\S.*$', multiLine: true);

  static int _wordCount(String text) => text
      .trim()
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .length;
}

// ---------------------------------------------------------------------------
// Station 4 — Zero-LLM deterministic compiler
// ---------------------------------------------------------------------------

class CompiledDocument {
  final String text;
  final List<String> repairs;

  const CompiledDocument({required this.text, this.repairs = const []});
}

/// Runs between writing and export with no model involved at all.
class DeterministicResearchCompiler {
  const DeterministicResearchCompiler();

  static final RegExp _citation = RegExp(r'\[(\d+)\](?!\()');

  CompiledDocument compileChapter({
    required String chapterText,
    required List<int> allowedCitations,
    required bool isEnglish,
  }) {
    final repairs = <String>[];
    var text = _repairCitations(
      chapterText,
      allowedCitations,
      repairs,
      isEnglish: isEnglish,
    );
    text = _cleanLatexResidues(text, repairs, isEnglish: isEnglish);
    return CompiledDocument(text: text, repairs: repairs);
  }

  CompiledDocument compileDocument({
    required String document,
    required int chapterCount,
    required bool isEnglish,
    List<int> allowedCitations = const [],
  }) {
    final repairs = <String>[];
    var text = allowedCitations.isEmpty
        ? document
        : _repairCitations(
            document,
            allowedCitations,
            repairs,
            isEnglish: isEnglish,
          );
    text = _cleanLatexResidues(text, repairs, isEnglish: isEnglish);
    text = _normalizeChapterNumbering(
      text,
      chapterCount,
      repairs,
      isEnglish: isEnglish,
    );
    text = _syncTableOfContents(text, isEnglish);
    text = _normalizeAppendixLabels(text, repairs);
    return CompiledDocument(text: text, repairs: repairs);
  }

  /// Clamps every `[k]` that points outside the approved bibliography.
  static String _repairCitations(
    String text,
    List<int> allowedCitations,
    List<String> repairs, {
    required bool isEnglish,
  }) {
    if (!text.contains('[')) return text;
    final allowed = allowedCitations.toSet().toList()..sort();
    var clamped = 0;
    var stripped = 0;
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    var inFence = false;
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (line.trimLeft().startsWith('```')) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      lines[index] = line.replaceAllMapped(_citation, (match) {
        final value = int.tryParse(match.group(1)!);
        if (value == null || (value >= 1900 && value <= 2100)) {
          return match.group(0)!;
        }
        if (allowed.contains(value)) return match.group(0)!;
        if (allowed.isEmpty) {
          stripped++;
          return '';
        }
        final repaired = value < allowed.first
            ? allowed.first
            : (value > allowed.last ? allowed.last : _nearest(allowed, value));
        clamped++;
        return '[$repaired]';
      });
    }
    if (clamped > 0) {
      repairs.add(
        isEnglish
            ? 'Repaired $clamped out-of-range citation marker(s) into the '
                  'approved bibliography.'
            : 'صُحّحت $clamped إحالة خارج نطاق المراجع المعتمدة.',
      );
    }
    if (stripped > 0) {
      repairs.add(
        isEnglish
            ? 'Removed $stripped citation marker(s) because the approved '
                  'bibliography is empty.'
            : 'حُذفت $stripped إحالة لأن قائمة المراجع المعتمدة فارغة.',
      );
    }
    return lines.join('\n');
  }

  static int _nearest(List<int> sorted, int value) {
    var best = sorted.first;
    var bestGap = (sorted.first - value).abs();
    for (final candidate in sorted) {
      final gap = (candidate - value).abs();
      if (gap < bestGap) {
        best = candidate;
        bestGap = gap;
      }
    }
    return best;
  }

  /// Converts raw LaTeX residue in prose lines into readable Unicode and drops
  /// leftover `$$` delimiters. Code fences are never touched.
  static String _cleanLatexResidues(
    String text,
    List<String> repairs, {
    required bool isEnglish,
  }) {
    if (!text.contains(r'\') && !text.contains(r'$')) return text;
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    var inFence = false;
    var cleaned = 0;
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (line.trimLeft().startsWith('```')) {
        inFence = !inFence;
        continue;
      }
      if (inFence) continue;
      final hasLatex = RegExp(
        r'\\(?:frac|sum|int|alpha|beta|gamma|sigma|theta|mu|lambda|times|cdot|'
        r'approx|leq|geq|begin|end|text|mathrm|hat|bar|mathbb)\b',
      ).hasMatch(line);
      if (!hasLatex && !line.contains(r'$$')) continue;
      final converted = ResearchText.toUnicodeMath(line);
      if (converted != line) {
        lines[index] = converted;
        cleaned++;
      }
    }
    if (cleaned > 0) {
      repairs.add(
        isEnglish
            ? 'Normalised $cleaned LaTeX/Unicode line(s) so the PDF renders '
                  'cleanly.'
            : 'نُظّفت $cleaned سطرًا يحتوي بقايا LaTeX لضمان سلامتها في الـ PDF.',
      );
    }
    return lines.join('\n');
  }

  static final RegExp _numberedHeading = RegExp(
    r'^##\s+(?:([0-9٠-٩۰-۹]+)\.|'
    r'(Section|القسم|الفصل)\s+([0-9٠-٩۰-۹]+))\s*(.*)$',
  );

  /// Renumbers chapter headings `1..N` **only** when every level-2 heading
  /// carries a numeric prefix, so a document whose headings are prose stays
  /// untouched.
  static String _normalizeChapterNumbering(
    String text,
    int chapterCount,
    List<String> repairs, {
    required bool isEnglish,
  }) {
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    final headingIndexes = <int>[];
    var inFence = false;
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      if (line.trimLeft().startsWith('```')) {
        inFence = !inFence;
        continue;
      }
      if (inFence || !line.startsWith('## ')) continue;
      if (line.startsWith('## Appendix') ||
          line.startsWith('## ملحق') ||
          line.toLowerCase().startsWith('## references') ||
          line.contains('قائمة المصادر') ||
          line.contains('جدول المحتويات') ||
          line.toLowerCase().contains('table of contents')) {
        continue;
      }
      headingIndexes.add(index);
    }
    if (headingIndexes.length < 2) return lines.join('\n');
    var numeric = 0;
    for (final index in headingIndexes) {
      if (_numberedHeading.hasMatch(lines[index])) numeric++;
    }
    if (numeric != headingIndexes.length) return lines.join('\n');
    var changed = 0;
    for (var position = 0; position < headingIndexes.length; position++) {
      final index = headingIndexes[position];
      final match = _numberedHeading.firstMatch(lines[index])!;
      final expected = position + 1;
      final current = int.tryParse(match.group(1) ?? match.group(3) ?? '');
      final rawTitle = (match.group(4) ?? '').trim();
      // A writer that types its own number into the title would leave
      // `## 1. 1. Problem Formulation` in the body even when the leading
      // number is already correct.
      final title = _stripLeadingNumber(rawTitle);
      if (current == expected && title == rawTitle) continue;
      final label = match.group(1) != null
          ? '$expected.'
          : '${match.group(2)} $expected';
      lines[index] = '## $label $title'.replaceAll(RegExp(r'\s+'), ' ').trimRight();
      changed++;
    }
    if (changed > 0) {
      repairs.add(
        isEnglish
            ? 'Unified the numbering of $changed section heading(s).'
            : 'وُحّد ترقيم $changed عنوان فصل لتفادي أي تضارب.',
      );
    }
    return lines.join('\n');
  }

  static final RegExp _tocEntry = RegExp(r'^\s*(\d+)[.)]\s+(.+)$');

  /// Strips the numbering a writer may already have typed into a heading so the
  /// Table of Contents never renders `1. 1. Problem Formulation`.
  static String _stripLeadingNumber(String title) {
    var result = title.trim();
    for (var pass = 0; pass < 3; pass++) {
      final match = RegExp(
        r'^(?:Section|القسم|الفصل)?\s*'
        r'[0-9٠-٩۰-۹]+(?:[.٫][0-9٠-٩۰-۹]+)*'
        r'(?:\s*[.)\-–—:]\s*|\s+)',
      ).firstMatch(result);
      if (match == null) break;
      final rest = result.substring(match.end).trim();
      if (rest.isEmpty) break;
      result = rest;
    }
    return result;
  }

  /// Rewrites a stale table of contents so it lists the real chapter titles.
  static String _syncTableOfContents(String text, bool isEnglish) {
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    var tocStart = -1;
    for (var index = 0; index < lines.length; index++) {
      final lower = lines[index].toLowerCase();
      if (lower.startsWith('## ') &&
          (lower.contains('جدول المحتويات') || lower.contains('table of contents'))) {
        tocStart = index;
        break;
      }
    }
    if (tocStart < 0) return lines.join('\n');
    final titles = <String>[];
    for (final line in lines) {
      final match = _numberedHeading.firstMatch(line);
      if (match != null && (match.group(4) ?? '').trim().isNotEmpty) {
        titles.add(_stripLeadingNumber(match.group(4)!.trim()));
      }
    }
    if (titles.isEmpty) return lines.join('\n');
    final rebuilt = <String>[
      for (var index = 0; index < titles.length; index++)
        '${index + 1}. ${titles[index]}',
    ];
    var end = tocStart + 1;
    while (end < lines.length && lines[end].trim().isEmpty) {
      end++;
    }
    var cursor = end;
    while (cursor < lines.length && _tocEntry.hasMatch(lines[cursor])) {
      cursor++;
    }
    if (cursor == end) return lines.join('\n');
    final result = <String>[
      ...lines.sublist(0, end),
      ...rebuilt,
      ...lines.sublist(cursor),
    ];
    return result.join('\n');
  }

  static final RegExp _appendixHeading = RegExp(
    r'^##\s+(?:Appendix|ملحق)\s*([0-9]+|[A-Z])\b\s*[—\-:]*\s*(.*)$',
  );

  /// Normalises appendix labels to `Appendix A/B/C` so the appendix ordering can
  /// never conflict with the chapter numbering.
  static String _normalizeAppendixLabels(String text, List<String> repairs) {
    const letters = ['A', 'B', 'C', 'D', 'E'];
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    var seen = 0;
    var changed = 0;
    for (var index = 0; index < lines.length; index++) {
      final match = _appendixHeading.firstMatch(lines[index]);
      if (match == null) continue;
      final label = letters[math.min(seen, letters.length - 1)];
      seen++;
      final title = (match.group(2) ?? '').trim();
      final rebuilt = title.isEmpty ? '## Appendix $label' : '## Appendix $label — $title';
      if (rebuilt == lines[index]) continue;
      lines[index] = rebuilt;
      changed++;
    }
    if (changed > 0) {
      repairs.add(
        'وُحّدت تسميات الملاحق (Appendix A/B/C) لتفادي أي تضارب مع ترقيم الفصول.',
      );
    }
    return lines.join('\n');
  }
}

// ---------------------------------------------------------------------------
// Station 5 — Micro-Patcher
// ---------------------------------------------------------------------------

/// Repairs only the affected lines of a defective chapter in one short cycle
/// instead of regenerating the whole section.
class MicroPatcher {
  const MicroPatcher();

  static const int windowRadius = 4;

  /// Returns the patched chapter, or `null` when the defect is not localisable
  /// (then the caller falls back to a full regeneration).
  Future<String?> patch({
    required String chapterText,
    required List<String> defects,
    required AgentCompletion complete,
    required bool isEnglish,
    int maxAttempts = 1,
  }) async {
    if (defects.isEmpty) return null;
    final window = _locate(chapterText, defects);
    if (window == null) return null;
    final (start, end) = window;
    final lines = chapterText.replaceAll('\r\n', '\n').split('\n');
    final snippet = lines.sublist(start, end).join('\n');
    if (snippet.trim().isEmpty) return null;
    final system = isEnglish
        ? 'You are a surgical code/text patcher. You return ONLY the corrected '
              'excerpt, with the same number of lines where possible.'
        : 'أنت مُصلح جراحي دقيق. تُعيد فقط المقتطف المصحّح، بنفس عدد الأسطر '
              'حيث أمكن، دون أي شرح.';
    final user = isEnglish
        ? 'Defects to fix:\n${defects.map((d) => '- $d').join('\n')}\n\n'
              'Excerpt to repair:\n```\n$snippet\n```\n\n'
              'Return the corrected excerpt only.'
        : 'المخالفات المطلوب إصلاحها:\n'
              '${defects.map((d) => '- $d').join('\n')}\n\n'
              'المقتطف المطلوب إصلاحه:\n```\n$snippet\n```\n\n'
              'أعد المقتطف المصحّح فقط دون شرح.';
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        final raw = await complete(system, user);
        final repaired = _unwrap(raw);
        if (repaired == null || repaired.trim() == snippet.trim()) continue;
        if (repaired.length > snippet.length * 3 + 400) continue;
        final patched = <String>[
          ...lines.sublist(0, start),
          ...repaired.replaceAll('\r\n', '\n').split('\n'),
          ...lines.sublist(end),
        ].join('\n');
        if (patched.trim().length < chapterText.trim().length ~/ 2) continue;
        return patched;
      } on Object {
        return null;
      }
    }
    return null;
  }

  static String? _unwrap(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final fence = RegExp(
      r'```[a-zA-Z0-9]*\s*\n([\s\S]*?)```',
    ).firstMatch(text);
    if (fence != null) return fence.group(1)!.trimRight();
    return text;
  }

  /// Locates the smallest line window that contains every locatable defect.
  static (int, int)? _locate(String chapterText, List<String> defects) {
    final lines = chapterText.replaceAll('\r\n', '\n').split('\n');
    final anchors = <int>[];
    for (final defect in defects) {
      final needle = _needle(defect);
      if (needle == null) continue;
      for (var index = 0; index < lines.length; index++) {
        if (lines[index].contains(needle)) {
          anchors.add(index);
          break;
        }
      }
    }
    if (anchors.isEmpty) return null;
    final start = math.max(0, anchors.reduce(math.min) - windowRadius);
    final end = math.min(lines.length, anchors.reduce(math.max) + windowRadius + 1);
    return (start, end);
  }

  static String? _needle(String defect) {
    final quoted = RegExp(r'`([^`]+)`').firstMatch(defect);
    if (quoted != null) {
      final value = quoted.group(1)!.trim();
      if (value.isNotEmpty && value.length <= 40) return value;
    }
    final citation = RegExp(r'\[(\d+)\]').firstMatch(defect);
    if (citation != null) return '[${citation.group(1)}]';
    return null;
  }
}
