import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/chat_attachment.dart';
import '../models/evidence_level.dart';
import '../models/research_evidence_drawer.dart';
import '../models/research_mission.dart';
import '../models/research_topic_profile.dart';
import '../storage/app_storage.dart';
import '../utils/app_log.dart';
import '../utils/research_text.dart';
import 'academic_high_pipeline.dart';
import 'claim_evidence_ledger.dart';
import 'report_consistency_gate.dart';
import 'scientific_integrity_gate.dart';
import 'curriculum_context_service.dart';
import 'dataset_alignment_auditor.dart';
import 'doi_resolver.dart';
import 'academic_high_appendix.dart';
import 'engines/engine_checkpoint.dart';
import 'engines/critic_actor.dart';
import 'engines/knowledge_graph.dart';
import 'evidence_dossier.dart';
import 'full_text_synthesizer.dart';
import 'research_fulltext_harvester.dart';
import 'research_query_angles.dart';
import 'research_lessons.dart';
import 'research_task_router.dart';
import 'research_workspace_service.dart';
import 'engines/experiments_engine.dart';
import 'engines/foundations_engine.dart';
import 'engines/literature_engine.dart';
import 'engines/mathematics_engine.dart';
import 'engines/verification_engine.dart';
import 'math_formalism_validator.dart';
import 'pdf_exporter.dart';
import 'python_runner_service.dart';
import '../models/source_reconciliation.dart';
import 'semantic_citation_auditor.dart';
import 'synthetic_number_labeller.dart';
import 'verification_editor_service.dart';
import 'research_audit.dart';
import 'research_cancellation.dart';
import 'research_evidence_engine.dart';
import 'research_integrity_validator.dart';
import 'research_ir_compiler.dart';
import 'research_quality_gates.dart';
import 'research_search_providers.dart';
import '../constants/research_limits.dart';

export 'research_search_providers.dart' show ResearchProvider;

enum ResearchPath { school, academic }

enum ResearchDepth { low, medium, high }

class ResearchKeys {
  final List<String> google;
  final List<String> groq;
  final List<String> openRouter;
  final List<String> sambaNova;
  final List<String> mistral;
  final List<String> tavily;

  const ResearchKeys({
    this.google = const [],
    this.groq = const [],
    this.openRouter = const [],
    this.sambaNova = const [],
    this.mistral = const [],
    this.tavily = const [],
  });

  factory ResearchKeys.fromSettings(Map<String, dynamic> settings) {
    List<String> split(Object? value) => (value?.toString() ?? '')
        .split(RegExp(r'[\s,;]+'))
        .map((key) => key.trim())
        .where((key) => key.isNotEmpty)
        .toSet()
        .toList(growable: false);

    final configuredKeys = [
      ...split(settings['researchGoogleKeys']),
      ...split(settings['researchGroqKeys']),
      ...split(settings['researchOpenRouterKeys']),
    ];
    final researchGoogle = configuredKeys
        .where((key) => providerForKey(key) == ResearchProvider.google)
        .toList(growable: false);
    final basicGoogle = split(
      [
        AppStorage.resolveGeminiKey(settings['geminiGeneralKey']),
        settings['geminiCurriculumKey1'],
        settings['geminiCurriculumKey2'],
      ].join(','),
    ).where((key) => providerForKey(key) == ResearchProvider.google);
    return ResearchKeys(
      google: researchGoogle.isNotEmpty
          ? researchGoogle
          : basicGoogle.toList(growable: false),
      groq: configuredKeys
          .where((key) => providerForKey(key) == ResearchProvider.groq)
          .toList(growable: false),
      openRouter: configuredKeys
          .where((key) => providerForKey(key) == ResearchProvider.openRouter)
          .toList(growable: false),
      // The two additive providers keep their own multi-key pools (up to
      // [AppStorage.maxResearchKeysPerProvider] keys each) so the original
      // 19-key pool keeps its exact contents and order.
      sambaNova: AppStorage.normalizeResearchKeys(
        settings['researchSambaNovaKeys'],
      ),
      mistral: AppStorage.normalizeResearchKeys(settings['researchMistralKeys']),
      tavily: split(settings['researchTavilyKeys'])
          .where((key) => key.startsWith('tvly-'))
          .toList(growable: false),
    );
  }

  static final RegExp _sambaNovaKeyShape = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static final RegExp _mistralKeyShape = RegExp(r'^[A-Za-z0-9]{32}$');

  static ResearchProvider? providerForKey(String key) {
    if (key.startsWith('AQ.') || key.startsWith('AIza')) {
      return ResearchProvider.google;
    }
    if (key.startsWith('gsk_') ||
        key.startsWith('gsk.') ||
        key.startsWith('gsk-')) {
      return ResearchProvider.groq;
    }
    if (key.startsWith('sk-or-') || key.startsWith('sk-or.')) {
      return ResearchProvider.openRouter;
    }
    // SambaNova issues UUID-shaped keys and Mistral issues 32-character
    // alphanumeric keys; both are recognised only when the well-known prefixes
    // above did not match.
    if (_sambaNovaKeyShape.hasMatch(key)) return ResearchProvider.sambaNova;
    if (_mistralKeyShape.hasMatch(key)) return ResearchProvider.mistral;
    return null;
  }

  List<String> get textProviderKeys => [...groq, ...openRouter, ...sambaNova, ...mistral];

  List<String> get all => [...google, ...groq, ...openRouter, ...sambaNova, ...mistral];

  bool get isEmpty => all.isEmpty;

  List<ResearchProvider> get availableProviders => [
    if (google.isNotEmpty) ResearchProvider.google,
    if (groq.isNotEmpty) ResearchProvider.groq,
    if (openRouter.isNotEmpty) ResearchProvider.openRouter,
    if (sambaNova.isNotEmpty) ResearchProvider.sambaNova,
    if (mistral.isNotEmpty) ResearchProvider.mistral,
  ];

  List<String> keysFor(ResearchProvider provider) => switch (provider) {
    ResearchProvider.google => google,
    ResearchProvider.groq => groq,
    ResearchProvider.openRouter => openRouter,
    ResearchProvider.sambaNova => sambaNova,
    ResearchProvider.mistral => mistral,
  };
}

class ResearchSource {
  final String title;
  final String? uri;
  final String? snippet;
  final String type;
  final String? fileName;
  final int? page;
  final List<String> authors;
  final int? year;
  final String kind;
  final String? venue;
  final String? provider;

  const ResearchSource({
    required this.title,
    this.uri,
    this.snippet,
    this.type = 'web',
    this.fileName,
    this.page,
    this.authors = const [],
    this.year,
    this.kind = 'snippet',
    this.venue,
    this.provider,
  });

  Map<String, dynamic> toJson() => {
    'title': title,
    if (uri != null) 'uri': uri,
    if (snippet != null) 'snippet': snippet,
    'type': type,
    if (fileName != null) 'fileName': fileName,
    if (page != null) 'page': page,
    if (authors.isNotEmpty) 'authors': authors,
    if (year != null) 'year': year,
    'kind': kind,
    if (venue != null) 'venue': venue,
    if (provider != null) 'provider': provider,
  };

  factory ResearchSource.fromJson(Map value) => ResearchSource(
    title: value['title'] as String? ?? 'مصدر',
    uri: value['uri'] as String?,
    snippet: value['snippet'] as String?,
    type: value['type'] as String? ?? 'web',
    fileName: value['fileName'] as String?,
    page: value['page'] as int?,
    authors:
        (value['authors'] as List?)?.whereType<String>().toList() ?? const [],
    year: value['year'] as int?,
    kind: value['kind'] as String? ?? 'snippet',
    venue: value['venue'] as String?,
    provider: value['provider'] as String?,
  );
}

/// Canonical mathematical contract extracted from Section 2 and injected into
/// Sections 3, 5 and 6 so the observation equation, state equation, symbols and
/// additive/multiplicative structure cannot drift between chapters.
class CanonicalEquationContract {
  final String observationEquation;
  final String stateEquation;
  final List<String> symbols;
  final String modelStructure;
  final bool isComplete;

  const CanonicalEquationContract({
    required this.observationEquation,
    required this.stateEquation,
    required this.symbols,
    required this.modelStructure,
    required this.isComplete,
  });

  static const CanonicalEquationContract empty = CanonicalEquationContract(
    observationEquation: '',
    stateEquation: '',
    symbols: [],
    modelStructure: 'unknown',
    isComplete: false,
  );

  static CanonicalEquationContract extract(
    String sectionTwo, {
    bool isEnglish = false,
  }) {
    final lines = sectionTwo
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty && !line.startsWith('#'))
        .toList(growable: false);

    String clean(String line) => line
        .replaceAll(RegExp(r'^[-*•>]\s*'), '')
        .replaceAll(
          RegExp(
            r'^(?:observation|measurement|state|transition)\s*'
            r'(?:equation)?\s*[:：-]\s*',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(
          RegExp(r'^معادلة\s+(?:المشاهدة|الحالة|الانتقال)\s*[:：-]\s*'),
          '',
        )
        .replaceAll(RegExp(r'^(?:\\\[|\$\$|\\\(|\\begin\{[^}]+\})'), '')
        .replaceAll(RegExp(r'(?:\\\]|\$\$|\\\)|\\end\{[^}]+\})$'), '')
        .replaceAll('**', '')
        .trim();

    final observation = RegExp(
      r'^(?:\\\[|\$\$)?\s*(?:y(?:_|\{)?\{?t\}?|y\s*\(t\)|y)\s*=',
      caseSensitive: false,
    );
    final state = RegExp(
      r'^(?:\\\[|\$\$)?\s*(?:θ|theta|α|alpha|β|beta|x|s|z|state|h)'
      r'(?:_|\{)?\{?t\}?(?:\+1)?\}?\s*=',
      caseSensitive: false,
    );
    var observationEquation = '';
    var stateEquation = '';
    for (final rawLine in lines) {
      final line = clean(rawLine);
      if (line.length < 6 || !line.contains('=')) continue;
      if (observationEquation.isEmpty && observation.hasMatch(line)) {
        observationEquation = line;
      } else if (stateEquation.isEmpty && state.hasMatch(line)) {
        stateEquation = line;
      }
    }
    if (observationEquation.isEmpty) {
      final fallback = ResearchService.extractStructuralEquation(
        sectionTwo,
        isEnglish: isEnglish,
      );
      if (fallback.trim().isNotEmpty &&
          !fallback.toLowerCase().contains('see the observation')) {
        observationEquation = fallback.split('\n').first.trim();
      }
    }
    final structure = AcademicIntegrityValidator.detectModelStructure(
      sectionTwo,
    );
    final symbolSource = '$observationEquation $stateEquation';
    final symbols = <String>{};
    final tokenPattern = RegExp(
      r'(?:\\?[A-Za-zΑ-ω][A-Za-z0-9]*(?:_|\{)?[A-Za-z0-9,]*\}?|[θγαμβσεηλπρτϕ])',
      unicode: true,
    );
    const stop = {
      'log',
      'exp',
      'sin',
      'cos',
      'sum',
      'frac',
      'sqrt',
      'normal',
      'varepsilon',
    };
    for (final match in tokenPattern.allMatches(symbolSource)) {
      final token = match.group(0)!.replaceAll('\\', '').trim();
      if (token.isEmpty) continue;
      if (stop.contains(token.toLowerCase())) continue;
      symbols.add(token);
      if (symbols.length >= 16) break;
    }
    return CanonicalEquationContract(
      observationEquation: observationEquation,
      stateEquation: stateEquation,
      symbols: symbols.toList(growable: false),
      modelStructure: structure,
      isComplete: observationEquation.isNotEmpty,
    );
  }

  String get _structureLabel {
    return switch (modelStructure) {
      'additive' => 'ADDITIVE (+)',
      'multiplicative' => 'MULTIPLICATIVE (×)',
      'mixed' => 'MIXED (additive and multiplicative terms)',
      _ => 'UNSPECIFIED',
    };
  }

  String toPromptBlock({required bool isEnglish}) {
    if (!isComplete) {
      return isEnglish
          ? 'CANONICAL EQUATION CONTRACT: Section 2 did not expose a complete '
                'observation/state contract. Reuse the closest equations already '
                'stated and do NOT invent new symbols or change the structure.'
          : 'عقد المعادلة الموحّد: لم يعرض القسم الثاني عقدًا كاملًا لمعادلة '
                'المشاهدة/الحالة. أعد استخدام أقرب الصيغ المذكورة، ويُحظر '
                'اختراع رموز جديدة أو تغيير البنية.';
    }
    final symbolsText = symbols.isEmpty
        ? (isEnglish ? 'as defined in Section 2' : 'كما عُرّفت في القسم الثاني')
        : symbols.join(', ');
    if (isEnglish) {
      return 'CANONICAL EQUATION CONTRACT (LOCKED FROM SECTION 2 — REUSE '
          'VERBATIM IN THIS SECTION):\n'
          'Observation equation: $observationEquation\n'
          '${stateEquation.isEmpty ? '' : 'State equation: $stateEquation\n'}'
          'Approved symbols: $symbolsText\n'
          'Model structure: $_structureLabel\n'
          'MANDATORY STRUCTURE LOCK: Do NOT convert the model to a different '
          'structure (for example additive → multiplicative). If a different '
          'structure is genuinely required, derive and prove the explicit '
          'log/link transform first; otherwise the change is a hard integrity '
          'failure. Any symbol not listed here must be defined before use.';
    }
    return 'عقد المعادلة الموحّد (مثبّت من القسم الثاني — أعد استخدامه حرفيًا في '
        'هذا القسم):\n'
        'معادلة المشاهدة: $observationEquation\n'
        '${stateEquation.isEmpty ? '' : 'معادلة الحالة: $stateEquation\n'}'
        'الرموز المعتمدة: $symbolsText\n'
        'بنية النموذج: $_structureLabel\n'
        'قفل البنية الإجباري: يُحظر تحويل النموذج إلى بنية مختلفة (مثل تحويل '
        'الجمعي إلى ضربي). وإذا كان تغيير البنية ضروريًا فعلًا، فيجب اشتقاق '
        'وإثبات التحويل اللوغاريتمي/دالة الربط صراحةً أولًا؛ وإلا يُعدّ التغيير '
        'فشلًا قاطعًا في النزاهة. وأي رمز غير مذكور هنا يجب تعريفه قبل استخدامه.';
  }

  String toStructureLock({required bool isEnglish}) {
    if (modelStructure == 'unknown') {
      return isEnglish
          ? 'STRUCTURE LOCK: preserve the mathematical structure stated in '
                'Section 2. Do not switch between additive and multiplicative '
                'forms without an explicit, proven log/link transform.'
          : 'قفل البنية: حافظ على البنية الرياضية المذكورة في القسم الثاني، '
                'ويُحظر الانتقال بين الصيغة الجمعية والضربية دون تحويل '
                'لوغاريتمي/دالة ربط صريحة ومُثبتة.';
    }
    return isEnglish
        ? 'STRUCTURE LOCK: Section 2 fixes the model as $_structureLabel. '
              'Do not change it in this section without an explicit, proven '
              'log/link transform.'
        : 'قفل البنية: يثبّت القسم الثاني النموذج كـ $_structureLabel. '
              'لا تغيّرها في هذا القسم دون تحويل لوغاريتمي/دالة ربط صريحة '
              'ومُثبتة.';
  }
}

class ResearchResult {
  final String text;
  final List<ResearchSource> sources;
  final bool verified;
  final String? provider;
  final String? evidence;
  final ResearchPackage? package;
  final List<String> log;
  final ResearchRecoveryState? recovery;
  final Map<String, dynamic>? integrity;

  /// The run's evidence certificate: what the report may claim to have done.
  final EvidenceCertificate certificate;

  const ResearchResult({
    required this.text,
    this.sources = const [],
    this.verified = false,
    this.provider,
    this.evidence,
    this.package,
    this.log = const [],
    this.recovery,
    this.integrity,
    this.certificate = EvidenceCertificate.theoretical,
  });

  Map<String, dynamic> toMetadata() => {
    'researchVerified': verified,
    'researchSources': sources.map((source) => source.toJson()).toList(),
    if (provider != null) 'researchProvider': provider,
    if (evidence != null) 'researchEvidence': evidence,
    if (package != null) 'researchPackage': package!.toJson(),
    if (log.isNotEmpty) 'researchLog': log,
    if (recovery != null) 'researchRecovery': recovery!.toJson(),
    if (integrity != null) ...integrity!,
    'evidenceLevel': certificate.level.name,
    'evidenceCertificate': certificate.toJson(),
  };
}

/// Persisted snapshot of an unfinished research run so the UI can always offer
/// a true resume (missing chapters only) after a restart.
///
/// Chapter numbers are 1-based everywhere, matching what the user sees.
class ResearchRecoveryState {
  final List<int> missingChapters;
  final Map<int, String> completedChapters;
  final String lockedPlan;
  final List<ResearchSource> lockedSources;

  const ResearchRecoveryState({
    this.missingChapters = const [],
    this.completedChapters = const {},
    this.lockedPlan = '',
    this.lockedSources = const [],
  });

  bool get hasMissingChapters => missingChapters.isNotEmpty;

  int get completedCount => completedChapters.length;

  int get totalChapters {
    final numbers = [...missingChapters, ...completedChapters.keys];
    if (numbers.isEmpty) return 0;
    return numbers.reduce((a, b) => a > b ? a : b);
  }

  Map<String, dynamic> toJson() => {
    'missingChapters': missingChapters,
    'completedChapters': {
      for (final entry in completedChapters.entries)
        '${entry.key}': entry.value,
    },
    'lockedPlan': lockedPlan,
    'lockedSources': [for (final source in lockedSources) source.toJson()],
  };

  factory ResearchRecoveryState.fromJson(Map value) {
    final rawCompleted = value['completedChapters'];
    final completed = <int, String>{};
    if (rawCompleted is Map) {
      for (final entry in rawCompleted.entries) {
        final chapter = int.tryParse('${entry.key}');
        final text = entry.value?.toString() ?? '';
        if (chapter != null && chapter > 0 && text.trim().isNotEmpty) {
          completed[chapter] = text;
        }
      }
    }
    final rawSources = value['lockedSources'];
    return ResearchRecoveryState(
      missingChapters:
          (value['missingChapters'] as List?)
              ?.whereType<num>()
              .map((number) => number.toInt())
              .where((number) => number > 0)
              .toList(growable: false) ??
          const [],
      completedChapters: completed,
      lockedPlan: value['lockedPlan']?.toString() ?? '',
      lockedSources: rawSources is List
          ? rawSources
                .whereType<Map>()
                .map(ResearchSource.fromJson)
                .toList(growable: false)
          : const [],
    );
  }
}

class ResearchService {
  static const defaultChapterTimeout = ResearchLimits.chapterTimeout;

  /// Academic generation requests are allowed 240s: the mathematical and
  /// experimental engines routinely return 1500–2200 word derivations, and a
  /// 90s socket timeout used to be misread as an exhausted key.
  static const generationTimeout = ResearchLimits.generationTimeout;

  /// A single attempt that produces no byte for 90s is treated as a stall: the
  /// run immediately fails over to the next key of the *same* provider/tier
  /// before any cross-tier backup provider is considered.
  static const stallWatchdog = ResearchLimits.stallWatchdog;

  /// A defective chapter is regenerated at most once, with a hard 90-second
  /// cap, and the whole pre-export healing pass is capped at 90 seconds too.
  /// Without these caps a permanently defective Section 10 used to retry across
  /// every provider and key, pushing a run to ~40 minutes.
  static const selfHealingChapterTimeout = ResearchLimits.selfHealingTimeout;
  static const selfHealingBudget = ResearchLimits.selfHealingTimeout;
  static const selfHealingMaxAttempts = 1;

  /// Every academic generation call now asks for the 8192-token ceiling so a
  /// single stage can return 5,000+ words without being clipped.
  static const int maxOutputTokens = ResearchLimits.maxOutputTokens;

  ResearchService({
    http.Client? client,
    Duration? chapterTimeout,
    Duration? recoveryChapterTimeout,
    Duration? stallTimeout,
    PythonRunnerService? pythonRunner,
    EngineCheckpointStore? checkpointStore,
    FullTextHarvester? harvester,
    ResearchWorkspaceService? workspaceService,
    EvidenceRanker? ranker,
    FullTextSynthesizer? synthesizer,
    bool enableFullTextHarvest = true,
  }) : _client = client ?? http.Client(),
       _chapterTimeout = chapterTimeout ?? defaultChapterTimeout,
       _recoveryChapterTimeout =
           recoveryChapterTimeout ?? defaultChapterTimeout,
       _stallTimeout = stallTimeout ?? stallWatchdog,
       _pythonRunner = pythonRunner ?? PythonRunnerService(),
       _checkpoints = checkpointStore ?? const EngineCheckpointStore(),
       _harvester = harvester ?? FullTextHarvester(client: client),
       _workspaces = workspaceService ?? ResearchWorkspaceService(),
       _ranker = ranker ?? const EvidenceRanker(),
       _synthesizer = synthesizer ?? const FullTextSynthesizer(),
       _fullTextHarvest = enableFullTextHarvest {
    _searchProviders = ResearchSearchProviders(client: _client);
    _collector = EvidenceCollector(providers: _searchProviders);
    _adaptiveResearcher = AdaptiveResearcher(collector: _collector);
  }

  static const _googleModel = 'gemini-3.5-flash-lite';
  static const _openRouterModels = [
    'openrouter/free',
    'google/gemma-3-27b-it:free',
    'meta-llama/llama-3.3-70b-instruct:free',
    'deepseek/deepseek-r1:free',
  ];

  final http.Client _client;
  final Duration _chapterTimeout;
  final Duration _recoveryChapterTimeout;
  final Duration _stallTimeout;
  final PythonRunnerService _pythonRunner;
  final EngineCheckpointStore _checkpoints;
  final FullTextHarvester _harvester;
  final ResearchWorkspaceService _workspaces;
  final EvidenceRanker _ranker;
  final FullTextSynthesizer _synthesizer;
  final bool _fullTextHarvest;
  EvidenceDossier _dossier = EvidenceDossier.empty;
  final LiteratureEngine _literature = const LiteratureEngine();
  final CriticActorDebate _debate = const CriticActorDebate();
  final KnowledgeGraphSynthesizer _knowledgeGraph =
      const KnowledgeGraphSynthesizer();
  final FoundationsEngine _foundations = const FoundationsEngine();
  final MathematicsEngine _mathematics = const MathematicsEngine();
  final ResearchIrCompiler _irCompiler = const ResearchIrCompiler();
  final MathFormalismValidator _mathValidator = const MathFormalismValidator();
  final ExperimentsEngine _experiments = const ExperimentsEngine();
  final VerificationEngine _verification = const VerificationEngine();
  final VerificationEditorService _editor = const VerificationEditorService();

  /// Real numeric series harvested by Engine 1 (Open-Meteo / World Bank) and
  /// bound into Engine 4's protocol.
  List<HarvestedDocument> _harvestDocuments = const [];
  late final ResearchSearchProviders _searchProviders;
  late final EvidenceCollector _collector;
  late final AdaptiveResearcher _adaptiveResearcher;
  final ResearchPlanner _planner = const ResearchPlanner();
  final CriticalReviewer _reviewer = const CriticalReviewer();
  final SourceEvaluator _evaluator = const SourceEvaluator();
  final CurriculumContextService _curriculum = const CurriculumContextService();
  final Map<String, ResearchTopicProfile> _topicProfiles = {};
  final _ProviderHealth _health = _ProviderHealth();

  /// [keepFigures] leaves the figures Engine 4 already captured in place: a
  /// resume that rewrites a single chapter never re-executes the experiments
  /// station, and wiping the registry left the exported document with
  /// `fig_N.png` markers and no image to resolve them to.
  void _beginRun({bool keepFigures = false}) {
    _health.reset();
    if (!keepFigures) PdfExporter.clearEngineFigures();
  }

  /// The academic deep path is one automatic three-engine pipeline, so the level
  /// is always the deepest one; every other path keeps what the user picked.
  static ResearchDepth effectiveDepth(
    ResearchPath path,
    ResearchDepth requested,
  ) => path == ResearchPath.academic ? ResearchDepth.high : requested;

  /// Only the non-academic paths still stop at the plan approval gate.
  static bool requiresPlanApproval(
    ResearchPath path,
    ResearchDepth requested,
  ) =>
      path != ResearchPath.academic &&
      effectiveDepth(path, requested) != ResearchDepth.low;

  void close() {
    _client.close();
    _searchProviders.close();
    _harvester.close();
  }

  /// Engine 5 calls this the moment the final report is saved: the ephemeral
  /// workspace dies silently, with no user action and no leftover bytes.
  Future<void> discardWorkspace(String? runId) async {
    final id = (runId ?? '').trim();
    if (id.isEmpty) return;
    _dossier = EvidenceDossier.empty;
    _harvestDocuments = const [];
    final workspace = _workspaces.active(id);
    if (workspace != null) {
      // Zero-touch purge: the folder dies in the background, never blocking
      // the UI after the PDF is saved.
      VerificationEditorService.scheduleWorkspacePurge(workspace.root);
    }
    unawaited(_workspaces.discard(id));
  }

  /// The dossier ranked by the last Engine 1 run (empty when the harvest was
  /// skipped or produced nothing).
  EvidenceDossier get lastDossier => _dossier;

  Future<ResearchResult> answer({
    required String prompt,
    required ResearchPath path,
    required ResearchDepth depth,
    required ResearchKeys keys,
    List<ChatAttachment> attachments = const [],
    void Function(String stage)? onProgress,
    void Function(ResearchTraceEvent event)? onTrace,
    ResearchCancellation? cancellation,
  }) async {
    _ensureKeys(keys);
    _beginRun();
    if (path == ResearchPath.school) {
      if (depth == ResearchDepth.low) {
        return _schoolQuickResearch(
          prompt: prompt,
          keys: keys,
          onProgress: onProgress,
        );
      }
      return prepare(
        prompt: prompt,
        path: path,
        depth: depth,
        keys: keys,
        attachments: attachments,
        onProgress: onProgress,
        onTrace: onTrace,
        cancellation: cancellation,
      );
    }
    if (depth == ResearchDepth.low) {
      return _academicQuickResearch(
        prompt: prompt,
        keys: keys,
        attachments: attachments,
        onProgress: onProgress,
      );
    }
    return prepare(
      prompt: prompt,
      path: path,
      depth: depth,
      keys: keys,
      attachments: attachments,
      onProgress: onProgress,
      onTrace: onTrace,
      cancellation: cancellation,
    );
  }

  /// School LOW: Google Search Grounding only, no approval gate. Seven
  /// engaging axes are written in parallel and merged into one ~20-page
  /// school research document.
  Future<ResearchResult> _schoolQuickResearch({
    required String prompt,
    required ResearchKeys keys,
    void Function(String stage)? onProgress,
  }) async {
    final log = <String>[];
    void progress(String stage) {
      log.add(stage);
      onProgress?.call(stage);
    }

    progress('🎓 تحليل موضوع البحث المدرسي...');
    final match = await _curriculum.find(prompt);
    if (match != null) {
      progress('📚 ربط الموضوع بالمنهج: ${match.label}');
    } else {
      progress('📚 الموضوع خارج المنهج؛ الاعتماد على مصادر خارجية موثقة.');
    }
    final profile = keys.google.isEmpty
        ? ResearchTopicProfile.fallback(prompt)
        : await _normalizeTopic(prompt, keys);
    final subject = profile.subject;
    final questions = _planner
        .buildQuestions(
          topic: subject,
          pathName: ResearchPath.school.name,
          curriculum: match,
        )
        .take(3)
        .toList(growable: false);
    final collection = keys.google.isEmpty
        ? const EvidenceCollection(
            errors: ['لا يوجد مفتاح Google لجمع مصادر Grounding.'],
          )
        : await _collector.collect(
            topic: subject,
            questions: questions,
            googleKeys: keys.google,
            googleQueries: [
              subject,
              '$subject أحدث المعلومات والأمثلة والحقائق',
            ],
            searchQueries: [
              subject,
              '$subject أحدث المعلومات والأمثلة والحقائق',
            ],
            topicProfile: profile,
            targetCards: 14,
            deep: true,
            includeTavily: false,
            includeOpenAlex: false,
            includeGoogle: true,
            onProgress: progress,
          );
    if (keys.google.isEmpty) {
      progress('⚠️ لا يوجد مفتاح Google؛ ستُكتب المحاور دون مصادر موثقة.');
    }
    final plan = _planner.heuristicPlan(
      topic: subject,
      pathName: ResearchPath.school.name,
      depthName: ResearchDepth.low.name,
      curriculum: match,
      chapterCount: 7,
      questions: questions,
    );
    var package = ResearchPackage(
      plan: plan,
      cards: collection.cards,
      gaps: const [],
      conflicts: const [],
      curriculum: match,
      queries: collection.queries,
      errors: collection.errors,
    );
    package = package.copyWith(
      plan: plan.copyWith(chapters: package.assignCards()),
    );
    final perChapterMin = 720;
    final perChapterMax = 980;
    progress('✍️ كتابة ${plan.chapters.length} محاور شيقة بالتوازي...');
    final drafts = await Future.wait([
      for (var index = 0; index < package.plan.chapters.length; index++)
        _writeChapter(
          topic: subject,
          chapter: package.plan.chapters[index],
          cards: package.cardsFor(package.plan.chapters[index]),
          keys: _chapterKeys(keys, index),
          index: index,
          total: package.plan.chapters.length,
          path: ResearchPath.school,
          depth: ResearchDepth.low,
          match: match,
          minWords: perChapterMin,
          maxWords: perChapterMax,
          planTitles: package.plan.chapters
              .map((chapter) => chapter.title)
              .toList(growable: false),
        ),
    ]);
    final outcome = _reviewer.assemble(
      topic: prompt,
      plan: package.plan,
      drafts: drafts,
      cards: package.cards,
    );
    outcome.notes.forEach(progress);
    final sources = _sourcesFromCards(package.cards);
    var text = _sanitizeReferences(outcome.text, sources);
    text = ResearchEvidenceDrawer(package.cards).appendReferences(text);
    return ResearchResult(
      text: text,
      sources: sources,
      verified: _hasWebSources(sources),
      provider: 'school-low',
      package: package,
      log: log,
    );
  }

  /// Academic LOW: fast parallel Tavily + OpenAlex scan (6-8 cards) followed
  /// by a single documented academic paper (1,200-1,800 words).
  Future<ResearchResult> _academicQuickResearch({
    required String prompt,
    required ResearchKeys keys,
    List<ChatAttachment> attachments = const [],
    void Function(String stage)? onProgress,
  }) async {
    final log = <String>[];
    void progress(String stage) {
      log.add(stage);
      onProgress?.call(stage);
    }

    progress('🏛️ استكشاف أكاديمي سريع: تفكيك السؤال...');
    const CurriculumMatch? match = null;
    final profile = await _normalizeTopic(prompt, keys, onProgress: progress);
    final subject = profile.subject;
    final questions = _planner.buildQuestions(
      topic: subject,
      pathName: ResearchPath.academic.name,
      curriculum: match,
    );
    progress('🔎 مسح متوازٍ: Tavily + OpenAlex');
    final collection = await _collector.collect(
      topic: subject,
      questions: questions,
      tavilyKeys: keys.tavily,
      googleKeys: keys.google,
      searchQueries: profile.queries,
      topicProfile: profile,
      targetCards: 8,
      deep: true,
      includeTavily: keys.tavily.isNotEmpty,
      includeOpenAlex: true,
      includeGoogle: false,
      attachments: attachments,
      onProgress: progress,
    );
    final curriculumBlock = match?.promptBlock ?? '';
    String? usedKey;
    final preferred = keys.availableProviders.isEmpty
        ? null
        : keys.availableProviders.first;
    if (collection.cards.isEmpty) {
      progress('🌐 لا توجد بطاقات كافية؛ تجربة Google Search Grounding...');
      if (keys.google.isNotEmpty) {
        final grounded = await _googleGenerateWithFallback(
          keys.google,
          [
            _academicPaperSystem(ResearchDepth.low),
            if (curriculumBlock.isNotEmpty) curriculumBlock,
            'اكتب ورقة أكاديمية موثقة من 1,200 إلى 1,800 كلمة حول: $subject',
            'استخدم استشهادات [1] و[2] من نتائج البحث فقط، ولا تضف أسئلة مناقشة.',
          ].join('\n\n'),
          useSearch: true,
          onError: (_) {},
          onSuccess: (key) => usedKey = key,
        );
        if (grounded != null) {
          final sources = [...grounded.sources];
          var text = _sanitizeReferences(grounded.text, sources);
          text = _appendDeterministicBibliography(text, sources);
          final cards = _cardsFromSources(sources);
          final package = ResearchPackage(
            plan: ResearchPlan(
              title: subject,
              pathName: ResearchPath.academic.name,
              depthName: ResearchDepth.low.name,
              questions: questions,
              chapters: const [ResearchChapter(title: 'ورقة أكاديمية مركزة')],
            ),
            cards: cards,
            curriculum: match,
            queries: profile.queries,
          );
          return ResearchResult(
            text: text,
            sources: sources,
            verified: grounded.verified,
            provider: 'google',
            package: package,
            log: log,
          );
        }
      }
    }

    if (collection.cards.isNotEmpty) {
      progress('✍️ صياغة الورقة الأكاديمية...');
      final drawer = ResearchEvidenceDrawer(collection.cards);
      final paper = await _completeWithFallback(
        keys,
        system: _academicPaperSystem(ResearchDepth.low),
        user: [
          if (curriculumBlock.isNotEmpty) curriculumBlock,
          'موضوع الورقة: $subject',
          'الأدلة المتاحة فقط:\n${drawer.evidence}',
          'اكتب ورقة أكاديمية من 1,200 إلى 1,800 كلمة.',
          'استشهد داخل المتن بالأرقام [1]، [2]… من الأدلة أعلاه فقط.',
          'لا تنشئ روابط أو مراجع، ولا تكتب أسئلة مناقشة.',
          'اختم بخلاصة تحليلية قصيرة دون قائمة مراجع؛ ستُضاف تلقائيًا.',
        ].join('\n\n'),
        preferredProvider: preferred,
        onProviderUsed: (key) => usedKey = key,
      );
      final sources = _sourcesFromCards(collection.cards);
      var text = _sanitizeReferences(paper, sources);
      text = drawer.appendReferences(text);
      final assessment = _evaluator.assess(
        cards: collection.cards,
        questions: questions,
        targetCards: 8,
        academic: true,
      );
      final package = ResearchPackage(
        plan: ResearchPlan(
          title: subject,
          pathName: ResearchPath.academic.name,
          depthName: ResearchDepth.low.name,
          questions: questions,
          chapters: const [ResearchChapter(title: 'ورقة أكاديمية مركزة')],
        ),
        cards: collection.cards,
        gaps: assessment.gaps,
        conflicts: assessment.conflicts,
        curriculum: match,
        queries: collection.queries,
        errors: collection.errors,
      );
      return ResearchResult(
        text: text,
        sources: sources,
        verified: _hasWebSources(sources),
        provider: _providerName(usedKey),
        package: package,
        log: log,
      );
    }

    progress('✍️ لا توجد أدلة متاحة؛ الصياغة من مزودي النصوص...');
    final paper = await _completeWithFallback(
      keys,
      system: _academicPaperSystem(ResearchDepth.low),
      user: [
        if (curriculumBlock.isNotEmpty) curriculumBlock,
        'اكتب ورقة أكاديمية من 1,200 إلى 1,800 كلمة حول: $subject',
        'لا توجد مصادر متحققة؛ لا تنشئ مراجع أو روابط أو استشهادات وهمية.',
        'لا تكتب أسئلة مناقشة.',
      ].join('\n\n'),
      preferredProvider: preferred,
      onProviderUsed: (key) => usedKey = key,
    );
    final text = _sanitizeReferences(paper, const []);
    return ResearchResult(
      text: text,
      verified: false,
      provider: _providerName(usedKey),
      log: log,
    );
  }

  void _ensureKeys(ResearchKeys keys) {
    if (keys.isEmpty) {
      throw StateError(
        'لا توجد مفاتيح صالحة لوضع البحوث. أضف مفاتيح Google أو Groq أو '
        'OpenRouter أو SambaNova أو Mistral في الإعدادات.',
      );
    }
  }

  /// MID/HIGH flow: collect and evaluate evidence first, then return the
  /// approval package (plan + evidence + gaps) without writing the document.
  Future<ResearchResult> prepare({
    required String prompt,
    required ResearchPath path,
    required ResearchDepth depth,
    required ResearchKeys keys,
    List<ChatAttachment> attachments = const [],
    void Function(String stage)? onProgress,
    void Function(ResearchTraceEvent event)? onTrace,
    ResearchCancellation? cancellation,
    String? runId,
  }) async {
    _ensureKeys(keys);
    _beginRun();
    final log = <String>[];
    void progress(String stage, {int? stationIndex, int chapter = 0}) {
      log.add(stage);
      onProgress?.call(stage);
      onTrace?.call(
        ResearchTraceEvent(
          station: stationIndex ?? ResearchStation.discovery,
          chapter: chapter,
          text: stage,
        ),
      );
    }

    progress('🧭 تحليل الموضوع وتفكيك الأسئلة البحثية...');
    final match = path == ResearchPath.school
        ? await _curriculum.find(prompt)
        : null;
    if (match != null) {
      progress('📚 الموضوع مرتبط بالمنهج: ${match.label}');
    } else if (path == ResearchPath.school) {
      progress('📚 الموضوع خارج المنهج؛ الاعتماد على مصادر خارجية موثقة.');
    }
    final profile = await _normalizeTopic(prompt, keys, onProgress: progress);
    final subject = profile.subject;
    final isAcademicHigh =
        path == ResearchPath.academic && depth == ResearchDepth.high;
    final questions = _planner.buildQuestions(
      topic: subject,
      pathName: path.name,
      depthName: depth.name,
      curriculum: match,
    );
    final reportIsEnglish = detectReportLanguage(prompt) == 'en';
    // Academic databases index English metadata. Academic HIGH always searches
    // with short English keyword queries, even when the report itself is Arabic,
    // because long questions and Arabic filler return zero OpenAlex records.
    final englishQueries = isAcademicHigh
        ? _planner.buildSearchQueries(
            topic: subject,
            pathName: path.name,
            depthName: depth.name,
            curriculum: match,
            questions: questions,
            forceEnglish: true,
            englishSeeds: [
              for (final query in profile.queries)
                if (ResearchText.hasLatin(query)) query,
            ],
          )
        : const <String>[];
    final effectiveQueries = isAcademicHigh ? englishQueries : profile.queries;
    final targetCards = path == ResearchPath.school
        ? 12
        : isAcademicHigh
        ? 40
        : depth == ResearchDepth.high
        ? 25
        : 14;
    final chapterCount = path == ResearchPath.school
        ? 9
        : depth == ResearchDepth.high
        ? 11
        : depth == ResearchDepth.medium
        ? 5
        : 3;
    progress(
      isAcademicHigh
          ? '🔎 بحث أكاديمي معمق (${effectiveQueries.length} استعلامات متخصصة): '
                'OpenAlex + Tavily + Google Grounding'
                '${attachments.any((item) => item.isPdfText) ? ' + ملفات PDF' : ''}'
          : '🔎 جمع الأدلة: Tavily advanced + OpenAlex + Google Grounding'
                '${attachments.any((item) => item.isPdfText) ? ' + ملفات PDF' : ''}',
    );
    var discardedSources = 0;
    var collection = await _collector.collect(
      topic: subject,
      questions: questions,
      tavilyKeys: keys.tavily,
      googleKeys: keys.google,
      googleQueries: isAcademicHigh
          ? (reportIsEnglish ? englishQueries : effectiveQueries)
                .take(3)
                .toList(growable: false)
          : const [],
      searchQueries: effectiveQueries,
      openAlexQueries: isAcademicHigh ? englishQueries : const [],
      topicProfile: profile,
      targetCards: targetCards,
      deep: true,
      includeTavily: keys.tavily.isNotEmpty,
      includeOpenAlex: path == ResearchPath.academic,
      includeGoogle: keys.google.isNotEmpty,
      snowball: isAcademicHigh,
      strictAcademic: isAcademicHigh,
      academicHigh: isAcademicHigh,
      attachments: attachments,
      onProgress: progress,
    );
    if (isAcademicHigh) {
      final literatureQueries = _literature.englishQueries(
        topic: subject,
        seeds: effectiveQueries,
        maxQueries: 2,
      );
      final pooled = <ResearchEvidenceCard>[...collection.cards];
      final indexErrors = <String>[];
      for (final query in literatureQueries) {
        final indexed = await _literature.collectIndexes(
          query: query,
          providers: _searchProviders,
          topicProfile: profile,
          perIndex: 6,
        );
        pooled.addAll(indexed.cards);
        indexErrors.addAll(indexed.errors);
      }
      final scored = _literature.scoreAndFilter(
        cards: pooled,
        queries: [...effectiveQueries, ...literatureQueries],
        topic: subject,
        topicProfile: profile,
        limit: targetCards,
      );
      discardedSources += scored.discarded;
      collection = EvidenceCollection(
        cards: scored.cards,
        errors: [...collection.errors, ...indexErrors],
        queries: [...collection.queries, ...literatureQueries],
        stats: collection.stats,
      );
      progress(
        '🔬 المحرك الأول (البحث والتوثيق): فُحص ${scored.evaluated} سجلًا '
        'من OpenAlex وCrossRef وSemantic Scholar وarXiv؛ أُبقي '
        '${scored.cards.length} مرجعًا مطابقًا للنطاق.',
      );
      if (scored.negativeFiltered > 0) {
        progress(
          '🚫 مرشح النطاق السلبي: رُفض ${scored.negativeFiltered} مصدرًا '
          '(طبي/سالمون/كويكبات...) لأنه خارج مجال البحث المطلوب.',
        );
      }
      if (runId != null && runId.trim().isNotEmpty) {
        await const EngineCheckpointStore().save(
          EngineCheckpoint.start(runId: runId, prompt: prompt, plan: '')
              .copyWith(
                experiments: {
                  'queries': literatureQueries,
                  'sources': scored.cards.length,
                  'evaluated': scored.evaluated,
                },
              )
              .complete(AcademicEngine.literature),
        );
      }
    }
    if (isAcademicHigh && collection.cards.isNotEmpty) {
      final filtered = filterAcademicHighCards(collection.cards);
      final removed = collection.cards.length - filtered.length;
      discardedSources += removed;
      if (removed > 0) {
        progress(
          '🧹 تنقية أكاديمية صارمة: استُبعدت $removed صفحة ويب عامة '
          '(مثل ويكيبيديا أو المدونات).',
        );
      }
      if (filtered.isEmpty) {
        progress(
          '⚠️ كل المصادر المسترجعة مرفوضة أكاديميًا؛ لن تُستخدم في التقرير. '
          'أضف مفاتيح OpenAlex/Tavily أو ارفع PDFs محكّمة.',
        );
      }
      collection = EvidenceCollection(
        cards: filtered,
        errors: collection.errors,
        queries: collection.queries,
        stats: collection.stats,
      );
    }
    // Engine 1 stage 2 — the 10-source full-text arsenal. The harvested corpus
    // goes to the ephemeral workspace, and only the locally ranked dossier
    // reaches the prompts.
    final fullTextDigest = path == ResearchPath.academic
        ? await _harvestFullTexts(
            subject: subject,
            queries: effectiveQueries,
            attachments: attachments,
            keys: keys,
            runId: runId,
            progress: progress,
            isEnglish: reportIsEnglish,
          )
        : '';
    var provisionalPlan = _planner.heuristicPlan(
      topic: subject,
      pathName: path.name,
      depthName: depth.name,
      curriculum: match,
      chapterCount: chapterCount,
      questions: questions,
    );
    var provisional = ResearchPackage(
      plan: provisionalPlan,
      cards: collection.cards,
      curriculum: match,
      queries: collection.queries,
      errors: collection.errors,
      protocolStats: collection.stats,
      discardedSources: discardedSources,
    );
    var assessment = _evaluator.assess(
      cards: collection.cards,
      questions: questions,
      targetCards: targetCards,
      academic: path == ResearchPath.academic,
    );
    final needsMoreEvidence =
        collection.cards.length < (targetCards * 0.7).round() ||
        assessment.gaps.any(
          (gap) => gap.contains('زمنية') || gap.contains('محكّمة'),
        );
    final canExpand =
        keys.tavily.isNotEmpty ||
        keys.google.isNotEmpty ||
        path == ResearchPath.academic;
    if (needsMoreEvidence && canExpand) {
      progress('🧭 الباحث التكيفي: سد الفجوات قبل عرض الخطة...');
      final expansion = await _adaptiveResearcher.expand(
        topic: subject,
        package: provisional,
        tavilyKeys: keys.tavily,
        googleKeys: keys.google,
        topicProfile: profile,
        openAlexQueries: isAcademicHigh ? englishQueries : const [],
        extraCards: depth == ResearchDepth.high ? 10 : 6,
        attachments: attachments,
        includeTavily: keys.tavily.isNotEmpty,
        includeOpenAlex: path == ResearchPath.academic,
        includeGoogle: keys.google.isNotEmpty,
        snowball: isAcademicHigh,
        strictAcademic: isAcademicHigh,
        academicHigh: isAcademicHigh,
        onProgress: progress,
      );
      final expandedCards = isAcademicHigh
          ? filterAcademicHighCards(expansion.cards)
          : expansion.cards;
      if (expandedCards.length > collection.cards.length) {
        collection = EvidenceCollection(
          cards: expandedCards,
          errors: expansion.errors,
          queries: expansion.queries,
          stats: expansion.stats,
        );
      }
      assessment = _evaluator.assess(
        cards: collection.cards,
        questions: questions,
        targetCards: targetCards,
        academic: path == ResearchPath.academic,
      );
      provisional = provisional.copyWith(
        cards: collection.cards,
        queries: collection.queries,
        errors: collection.errors,
        protocolStats: collection.stats,
      );
    }
    // Station 1 — Domain Gatekeeper Agent. Retrieved abstracts are screened
    // against the actual research field so out-of-domain papers (clinical or
    // medical records inside a mathematics/engineering topic) are dropped
    // before a single section is written.
    if (isAcademicHigh && collection.cards.length >= 3) {
      progress(
        reportIsEnglish
            ? '🛡️ Station 1 — Domain Gatekeeper: screening ${collection.cards.length} sources against the research field...'
            : '🛡️ المحطة 1 — وكيل تنقية وتصنيف المصادر: فحص ${collection.cards.length} مصدرًا مقابل مجال البحث...',
        stationIndex: ResearchStation.discovery,
      );
      final gatekeeper = await const DomainGatekeeperAgent().screen(
        topic: subject,
        cards: collection.cards,
        isEnglish: reportIsEnglish,
        complete: (system, user) => _completeWithFallback(
          keys,
          system: system,
          user: user,
          preferredProvider: keys.google.isNotEmpty
              ? ResearchProvider.google
              : _preferredFor(keys, 0),
          jsonResponse: true,
          trackHealth: false,
          maxAttempts: 1,
        ),
      );
      if (gatekeeper.applied) discardedSources += gatekeeper.removed;
      if (gatekeeper.applied && gatekeeper.removed > 0) {
        progress(
          reportIsEnglish
              ? '🧹 Domain Gatekeeper removed ${gatekeeper.removed} out-of-domain source(s); ${gatekeeper.cards.length} remain.'
              : '🧹 استبعد وكيل التخصص ${gatekeeper.removed} مصدرًا خارج مجال البحث؛ المتبقي ${gatekeeper.cards.length}.',
          stationIndex: ResearchStation.discovery,
        );
        collection = EvidenceCollection(
          cards: gatekeeper.cards,
          errors: collection.errors,
          queries: collection.queries,
          stats: collection.stats,
        );
        assessment = _evaluator.assess(
          cards: collection.cards,
          questions: questions,
          targetCards: targetCards,
          academic: path == ResearchPath.academic,
        );
      }
    }
    cancellation?.throwIfCancelled();
    progress(
      '🕳️ فحص الفجوات والتعارضات: ${assessment.gaps.length} فجوة',
      stationIndex: ResearchStation.contract,
    );
    final plan = await _planner.build(
      topic: subject,
      pathName: path.name,
      depthName: depth.name,
      curriculum: match,
      cards: collection.cards,
      chapterCount: chapterCount,
      topicProfile: profile,
      isEnglishOverride: detectReportLanguage(prompt) == 'en',
      complete: (system, user, offset) => _completeWithFallback(
        _chapterKeys(keys, offset),
        system: system,
        user: user,
        preferredProvider: _preferredFor(keys, offset),
        preferredOpenRouterModel:
            _openRouterModels[offset % _openRouterModels.length],
      ),
      onProgress: progress,
    );
    var package = ResearchPackage(
      plan: plan,
      cards: collection.cards,
      gaps: assessment.gaps,
      conflicts: assessment.conflicts,
      curriculum: match,
      round: 1,
      queries: collection.queries,
      errors: collection.errors,
      protocolStats: collection.stats,
    );
    package = package.copyWith(
      plan: package.plan.copyWith(chapters: package.assignCards()),
    );
    progress('✅ حزمة الخطة والأدلة جاهزة للاعتماد.');
    final sources = _sourcesFromCards(package.cards);
    return ResearchResult(
      text: plan.toMarkdown(includeFocus: path == ResearchPath.academic),
      sources: sources,
      verified: _hasWebSources(sources),
      provider: 'evidence-gate',
      package: package,
      log: log,
      evidence: fullTextDigest.trim().isEmpty ? null : fullTextDigest,
    );
  }

  /// Harvests the ten open sources, stores every document in the ephemeral
  /// workspace, ranks the paragraphs locally and returns the Map-Reduce digest
  /// handed to the synthesis chapters.
  ///
  /// Fully best-effort: a missing plugin, an offline device or a dead endpoint
  /// degrades to an empty digest instead of failing the research run.
  Future<String> _harvestFullTexts({
    required String subject,
    required List<String> queries,
    required List<ChatAttachment> attachments,
    required ResearchKeys keys,
    required String? runId,
    required void Function(String stage) progress,
    required bool isEnglish,
  }) async {
    if (!_fullTextHarvest) return '';
    final id = (runId ?? '').trim().isNotEmpty
        ? runId!.trim()
        : 'run-${DateTime.now().microsecondsSinceEpoch}';
    ResearchWorkspace workspace;
    try {
      workspace = await _workspaces.start(id);
    } on Object catch (error) {
      progress(
        '⚠️ تعذر تهيئة مساحة العمل المؤقتة (${sanitizeErrorMessage(error)})؛ '
        'سيستمر البحث بدرج الأدلة العادي.',
      );
      return '';
    }
    try {
      final userDocs = await _ingestUserDocuments(
        workspace: workspace,
        attachments: attachments,
        keys: keys,
        progress: progress,
      );
      final angles = ResearchQueryAngles.expand(subject, seeds: queries);
      progress(
        '📡 المحرك الأول — حصاد 10 مصادر مفتوحة بأربعة محاور: '
        '${angles.map((angle) => angle.query).join(' • ')}',
      );
      final report = await _harvester.harvest(
        topic: subject,
        angles: angles,
        workspace: workspace,
        onProgress: progress,
      );
      final documents = <HarvestedDocument>[
        ...userDocs,
        ...report.documents,
      ];
      _harvestDocuments = List<HarvestedDocument>.unmodifiable(documents);
      if (documents.isEmpty) {
        progress(
          '⚠️ لم يُعد أي مصدر نصًا قابلًا للاستخدام في هذه الجولة؛ '
          'سيعتمد التقرير على بطاقات الأدلة المعتادة.',
        );
        return '';
      }
      final dossier = _ranker.rank(
        topic: subject,
        queries: [
          for (final angle in angles) angle.query,
          ...queries,
        ],
        documents: documents,
      );
      _dossier = dossier;
      if (dossier.isEmpty) return '';
      try {
        await workspace.saveDossier(dossier.toJson());
      } on Object {
        // The digest is what the writer needs; a lost JSON copy is harmless.
      }
      progress('🧮 ترتيب BM25 + درجات الأدلة محليًا: ${dossier.summary}.');
      final digest = await _synthesizer.synthesize(
        dossier: dossier,
        isEnglish: isEnglish,
        onProgress: progress,
        complete: (system, user) => _completeWithFallback(
          keys,
          system: system,
          user: user,
          preferredProvider: keys.google.isNotEmpty
              ? ResearchProvider.google
              : _preferredFor(keys, 0),
          maxAttempts: 2,
          temperature: 0.2,
        ),
      );
      return digest;
    } on Object catch (error) {
      progress(
        '⚠️ تعذر إكمال حصاد النصوص الكاملة '
        '(${sanitizeErrorMessage(error)})؛ يستمر البحث.',
      );
      return '';
    }
  }

  /// Writes every page of every attached PDF into `user_docs/` as an indexed
  /// chunk (`[UserDoc-1, Page 7]`) with no word cap. Scanned pages are rendered
  /// as images and sent through the vision fallback.
  Future<List<HarvestedDocument>> _ingestUserDocuments({
    required ResearchWorkspace workspace,
    required List<ChatAttachment> attachments,
    required ResearchKeys keys,
    required void Function(String stage) progress,
  }) async {
    final pdfs = attachments
        .where((item) => item.isPdfText)
        .toList(growable: false);
    if (pdfs.isEmpty) return const [];
    final documents = <HarvestedDocument>[];
    var pages = 0;
    for (var index = 0; index < pdfs.length; index++) {
      final pdf = pdfs[index];
      final documentIndex = index + 1;
      final name = pdf.fileName ?? pdf.pdfName ?? 'ملف PDF ${index + 1}';
      final pageImages = <int, ChatAttachment>{};
      for (final attachment in attachments) {
        if (!attachment.isPdfPage || attachment.pdfName != name) continue;
        final number = int.tryParse(
          RegExp(r'-\s*(\d+)$').firstMatch(attachment.fileName ?? '')?.group(1) ??
              '',
        );
        if (number != null) pageImages[number] = attachment;
      }
      final pageTexts = pdf.pageTexts;
      final pageCount = pageTexts.isEmpty
          ? (pageImages.keys.isEmpty ? 1 : pageImages.keys.reduce(math.max))
          : pageTexts.length;
      for (var page = 1; page <= pageCount; page++) {
        var text = page > pageTexts.length ? '' : pageTexts[page - 1].trim();
        final image = pageImages[page];
        if (text.isEmpty && image != null) {
          text = await _ocrPage(image, keys);
        }
        await workspace.writeUserDocPage(
          documentIndex: documentIndex,
          page: page,
          text: text,
          pdfName: name,
          scanned: text.isEmpty,
        );
        pages++;
        if (text.isEmpty) continue;
        documents.add(
          HarvestedDocument(
            channel: 'user_docs',
            source: '[UserDoc-$documentIndex, Page $page]',
            title: name,
            text: text,
            fullText: true,
          ),
        );
      }
    }
    progress(
      '📄 ملفات المستخدم: $pages صفحة كاملة أُفرغت إلى user_docs/ بلا أي سقف '
      'للكلمات.',
    );
    return documents;
  }

  /// Vision/OCR fallback for one scanned page. Returns an empty string when no
  /// Google key is configured or the page cannot be read.
  Future<String> _ocrPage(ChatAttachment image, ResearchKeys keys) async {
    if (keys.google.isEmpty || image.bytes.isEmpty) return '';
    try {
      final result = await _googleGenerate(
        keys.google.first,
        'Transcribe every word of this scanned document page verbatim, '
        'keeping numbers, table cells, equations and references. '
        'Return only the transcription.',
        attachments: [image],
        useSearch: false,
        temperature: 0,
      );
      return result.text.trim();
    } on Object {
      return '';
    }
  }

  Future<ResearchResult> createPlan({
    required String prompt,
    required ResearchPath path,
    required ResearchDepth depth,
    required ResearchKeys keys,
    List<ChatAttachment> attachments = const [],
    void Function(String stage)? onProgress,
  }) => prepare(
    prompt: prompt,
    path: path,
    depth: depth,
    keys: keys,
    attachments: attachments,
    onProgress: onProgress,
  );

  /// Writes the approved plan chapter by chapter, in parallel, on every
  /// available provider. Every chapter receives its own evidence cards, and
  /// the bibliography is generated deterministically from the drawer.
  ///
  /// Academic HIGH runs get an automatic recovery pass right after the main
  /// pass: any chapter that timed out or failed is retried on a different
  /// provider, and only a run that still has missing chapters reports
  /// [ResearchResult.recovery] so the UI can offer a true resume.
  Future<ResearchResult> executePlan({
    required String prompt,
    required String plan,
    required ResearchPath path,
    required ResearchDepth depth,
    required ResearchKeys keys,
    required List<ResearchSource> sources,
    String? evidence,
    List<ResearchEvidenceCard> evidenceCards = const [],
    ResearchPackage? package,
    Map<int, String> existingDrafts = const {},
    Set<int>? onlyChapterIndices,
    bool allowRecoveryPass = true,
    void Function(String stage)? onProgress,
    void Function(List<Map<String, dynamic>> chapters)? onChaptersUpdate,
    void Function(ResearchTraceEvent event)? onTrace,
    ResearchCancellation? cancellation,
    String? runId,
  }) async {
    _ensureKeys(keys);
    _beginRun(keepFigures: existingDrafts.isNotEmpty || onlyChapterIndices != null);
    final savedCheckpoint = runId == null
        ? null
        : await _checkpoints.load(runId);
    final draftSeed = <int, String>{
      ...?savedCheckpoint?.sections,
      ...existingDrafts,
    };
    var engineCheckpoint =
        savedCheckpoint ??
        EngineCheckpoint.start(runId: runId ?? '', prompt: prompt, plan: plan);
    Future<void> saveEngine(
      AcademicEngine engine, {
      Map<int, String>? sections,
      Map<String, dynamic>? contract,
      Map<String, dynamic>? experiments,
      String? executiveSummary,
    }) async {
      if (runId == null || runId.trim().isEmpty) return;
      engineCheckpoint = engineCheckpoint
          .copyWith(
            sections: sections,
            contract: contract,
            experiments: experiments,
            executiveSummary: executiveSummary,
          )
          .complete(engine);
      await _checkpoints.save(engineCheckpoint);
    }

    if (depth == ResearchDepth.high &&
        (keys.google + keys.groq + keys.openRouter).toSet().length < 2) {
      throw StateError(
        'مستوى البحث المعمّق يحتاج مفتاحين مستقلين على الأقل لتوزيع الفصول '
        'والتدقيق العلمي. أضف مفتاحًا ثانيًا من الإعدادات.',
      );
    }
    final log = <String>[];
    void progress(String stage, {int? stationIndex, int chapter = 0}) {
      log.add(stage);
      onProgress?.call(stage);
      onTrace?.call(
        ResearchTraceEvent(
          station: stationIndex ?? ResearchStation.writing,
          chapter: chapter,
          text: stage,
        ),
      );
    }

    final strictAcademicReferences =
        path == ResearchPath.academic && depth == ResearchDepth.high;
    var basePackage = package;
    if (basePackage == null) {
      final rawCards = evidenceCards.isNotEmpty
          ? ResearchEvidenceDrawer(evidenceCards).cards
          : _cardsFromSources(sources);
      final cards = strictAcademicReferences
          ? ResearchEvidenceDrawer(
              rawCards.where(ReferenceCurator.isEligibleStrictReference),
            ).cards
          : rawCards;
      if (strictAcademicReferences && cards.length != rawCards.length) {
        progress(
          '🧾 تدقيق ببليوغرافي صارم: استُبعدت '
          '${rawCards.length - cards.length} مرجعًا بلا مؤلفين/سنة أو خارج '
          'نطاق السلاسل الزمنية والنماذج الهرمية والاستدلال البايزي.',
        );
      }
      final basePlan = ResearchPlan.fromMarkdown(
        plan,
        topic: prompt,
        pathName: path.name,
        depthName: depth.name,
        fallbackChapters: _planner
            .heuristicPlan(
              topic: prompt,
              pathName: path.name,
              depthName: depth.name,
              curriculum: null,
              chapterCount: path == ResearchPath.school
                  ? 9
                  : depth == ResearchDepth.high
                  ? 11
                  : 6,
              questions: const [],
            )
            .chapters,
      );
      basePackage = ResearchPackage(
        plan: basePlan,
        cards: cards,
        gaps: const [],
        conflicts: const [],
      );
    }
    final parsedPlan = ResearchPlan.fromMarkdown(
      plan,
      topic: basePackage.plan.title,
      pathName: path.name,
      depthName: depth.name,
      questions: basePackage.plan.questions,
      fallbackChapters: basePackage.plan.chapters,
    );
    final effectivePlan = parsedPlan.chapters.length >= 2
        ? parsedPlan.copyWith(
            notationContract: parsedPlan.notationContract.trim().isNotEmpty
                ? parsedPlan.notationContract
                : basePackage.plan.notationContract,
            questions: parsedPlan.questions.isNotEmpty
                ? parsedPlan.questions
                : basePackage.plan.questions,
          )
        : basePackage.plan;
    var working = basePackage.copyWith(plan: effectivePlan);
    working = working.copyWith(
      plan: effectivePlan.copyWith(chapters: working.assignCards()),
    );
    final cards = working.cards;
    final budget = _wordBudget(path, depth);
    final chapterCount = working.plan.chapters.length;
    final perChapterMin = (budget.min / chapterCount).floor().clamp(300, 1600);
    final perChapterMax = (budget.max / chapterCount).ceil().clamp(
      perChapterMin + 120,
      2200,
    );

    final chapterStates = <Map<String, dynamic>>[
      for (var i = 0; i < chapterCount; i++)
        {
          'index': i,
          'title': working.plan.chapters[i].title,
          'status': draftSeed.containsKey(i)
              ? 'done'
              : onlyChapterIndices != null && !onlyChapterIndices.contains(i)
              ? 'missing'
              : 'queued',
          'words': draftSeed.containsKey(i)
              ? draftSeed[i]!
                    .trim()
                    .split(RegExp(r'\s+'))
                    .where((w) => w.isNotEmpty)
                    .length
              : 0,
          'provider': '',
          'preview': draftSeed.containsKey(i)
              ? _extractChapterPreview(draftSeed[i]!)
              : '',
        },
    ];
    void emitChapters() {
      onChaptersUpdate?.call([
        for (final c in chapterStates) Map<String, dynamic>.from(c),
      ]);
    }

    emitChapters();
    final isAcademicHigh =
        path == ResearchPath.academic && depth == ResearchDepth.high;
    final isEnglishReport = detectReportLanguage(prompt) == 'en';
    // Station 2 — Contract Architect Agent. One structured contract (symbol
    // dictionary, approved mathematical form, exclusive per-section scope and
    // citation allow-list) is locked BEFORE any section is written, so the
    // parallel writers can never duplicate a derivation or drift apart.
    var modelContract =
        savedCheckpoint?.restoreContract() ?? ModelContract.empty;
    if (isAcademicHigh && !modelContract.isUsable) {
      progress(
        isEnglishReport
            ? '📜 Station 2 — Contract Architect: locking symbols, form and exclusive section scopes...'
            : '📜 المحطة 2 — مهندس البنية والعقد: تثبيت قاموس الرموز والصيغة الرياضية والنطاق الحصري لكل فصل...',
        stationIndex: ResearchStation.contract,
      );
      modelContract = await const ContractArchitectAgent().build(
        topic: prompt,
        chapters: working.plan.chapters,
        cards: cards,
        isEnglish: isEnglishReport,
        complete: (system, user) => _completeWithFallback(
          keys,
          system: system,
          user: user,
          preferredProvider: _preferredFor(keys, 0),
          jsonResponse: true,
          trackHealth: false,
          maxAttempts: 1,
        ),
      );
      final contractValidation = const ModelContractValidator()
          .validateContract(
            modelContract,
            chapterCount: chapterCount,
            allowedCitations: {for (final card in cards) card.number},
          );
      if (!contractValidation.passed) {
        modelContract = ContractArchitectAgent.deterministic(
          topic: prompt,
          chapters: working.plan.chapters,
          cards: cards,
          isEnglish: isEnglishReport,
        );
        progress(
          isEnglishReport
              ? '🛡️ Contract rejected by the Dart validator (${contractValidation.issues.take(3).join('; ')}); using the deterministic contract.'
              : '🛡️ رفض المدقق الحتمي عقد النموذج (${contractValidation.issues.take(3).join('؛ ')}); استُخدم العقد الحتمي.',
          stationIndex: ResearchStation.contract,
        );
      }
      await saveEngine(
        AcademicEngine.foundations,
        contract: modelContract.toJson(),
        sections: draftSeed,
      );
      progress(
        isEnglishReport
            ? '🔒 Model contract locked: form=${modelContract.modelForm}, '
                  '${modelContract.symbols.length} symbols, '
                  '${modelContract.scopes.length} exclusive section scopes'
                  '${modelContract.generatedByModel ? '' : ' (deterministic fallback)'}.'
            : '🔒 قُفل عقد النموذج: الصيغة ${modelContract.modelForm}، '
                  '${modelContract.symbols.length} رمزًا، '
                  '${modelContract.scopes.length} نطاقًا حصريًا للفصول'
                  '${modelContract.generatedByModel ? '' : ' (نسخة حتمية احتياطية)'}.',
        stationIndex: ResearchStation.contract,
      );
      for (final scope in modelContract.scopes.take(chapterCount)) {
        progress(
          isEnglishReport
              ? '• Section ${scope.chapter} scope: ${scope.scope.replaceAll('\n', ' / ')} — citations ${scope.citations.map((id) => '[$id]').join(', ')}'
              : '• نطاق الفصل ${scope.chapter}: ${scope.scope.replaceAll('\n', ' / ')} — المراجع المسموحة ${scope.citations.map((id) => '[$id]').join('، ')}',
          stationIndex: ResearchStation.contract,
          chapter: scope.chapter,
        );
      }
    }
    final evidenceMatrix = isAcademicHigh
        ? const EvidenceMatrixBuilder().build(
            plan: working.plan,
            cards: cards,
            isEnglish: isEnglishReport,
            existingGaps: working.gaps,
            existingConflicts: working.conflicts,
          )
        : null;
    final evidenceMatrixBlock =
        evidenceMatrix?.toMarkdown(isEnglish: isEnglishReport) ?? '';
    // Engine 1's Map-Reduce digest of the harvested full texts. It is clipped
    // to the prompt budget here so every chapter receives the same ranked
    // evidence without re-reading the workspace.
    final harvestDossierBlock = _clipDossier(evidence ?? '');
    if (harvestDossierBlock.isNotEmpty) {
      progress(
        isEnglishReport
            ? '📚 Full-text dossier attached: ${harvestDossierBlock.split(RegExp(r"\s+")).length} words of ranked harvest evidence.'
            : '📚 أُرفق درج النصوص الكاملة: '
                  '${harvestDossierBlock.split(RegExp(r"\s+")).length} كلمة من '
                  'أدلة الحصاد المرتّبة.',
      );
    }
    if (isAcademicHigh && evidenceMatrixBlock.isNotEmpty) {
      progress(
        isEnglishReport
            ? 'Synthesizing the Evidence & Verification Matrix, gap and novelty validation...'
            : '🧪 بناء مصفوفة الأدلة والتحقق وتدقيق الفجوة البحثية والحداثة...',
      );
    }
    final sharedQuestionsBlock = working.plan.questions.isNotEmpty
        ? [
            isEnglishReport
                ? 'CORE RESEARCH QUESTIONS (address across assigned section):'
                : 'الأسئلة البحثية المحورية (التزم بها في سياق هذا المحور):',
            for (var i = 0; i < working.plan.questions.length; i++)
              '- RQ${i + 1}: ${working.plan.questions[i].text}',
          ].join('\n')
        : '';
    var notationContract = working.plan.notationContract.trim();
    if (sharedQuestionsBlock.isNotEmpty && !notationContract.contains('RQ1')) {
      notationContract = [
        sharedQuestionsBlock,
        if (notationContract.isNotEmpty) notationContract,
      ].join('\n\n');
    }
    if (isAcademicHigh && working.plan.notationContract.trim().isEmpty) {
      progress(
        isEnglishReport
            ? 'Generating Unified Notation & Terminology Contract...'
            : 'إعداد ميثاق الرموز والمصطلحات الموحّد لضمان اتساق الفصول...',
      );
      final generatedContract = await _generateNotationContract(
        topic: prompt,
        planTitles: working.plan.chapters
            .map((c) => c.title)
            .toList(growable: false),
        keys: keys,
        isEnglish: isEnglishReport,
      );
      if (generatedContract.trim().isNotEmpty) {
        notationContract = [
          if (notationContract.isNotEmpty) notationContract,
          generatedContract.trim(),
        ].join('\n\n');
      }
    }
    progress(
      isAcademicHigh
          ? (isEnglishReport
                ? 'Drafting Sections 1–2 sequentially to lock notation...'
                : '✍️ كتابة المحورين 1–2 بالتتابع لتثبيت الرموز والافتراضات...')
          : '✍️ كتابة $chapterCount فصلاً بالتوازي على '
                '${keys.availableProviders.length} مزوّد...',
    );

    final drafts = List<String?>.filled(chapterCount, null);
    final criticObjections = <String>[];
    var latexIssueCount = 0;
    for (final entry in draftSeed.entries) {
      if (entry.key >= 0 && entry.key < chapterCount) {
        drafts[entry.key] = entry.value;
      }
    }
    var canonicalContract = CanonicalEquationContract.extract(
      drafts[1] ?? '',
      isEnglish: isEnglishReport,
    );
    Object? lastChapterError;
    // A chapter is regenerated at most once per run, including the
    // generation-stage equation↔code heal and the pre-export self-healing pass.
    final healedChapters = <int>{};
    // Chapters that still fail the deterministic gates after their single
    // repair; they are reported to the author instead of being retried.
    final unresolvedChapterDefects = <int, List<String>>{};

    int minCitationsFor(int index) {
      if (!isAcademicHigh) return 0;
      return ResearchService.minCitationsForPipelineChapter(
        chapterIndex: index,
        chapterCount: chapterCount,
        availableSources: working.cards.length,
      );
    }

    final approvedCitationNumbers = [for (final card in cards) card.number];

    /// Citation allow-list of one section, taken from the locked contract and
    /// widened only when it cannot satisfy the minimum citation density.
    List<int> allowedCitationsFor(int index) {
      final required = minCitationsFor(index);
      final scope = modelContract.scopeFor(index + 1);
      var allowed = scope?.citations ?? const <int>[];
      if (allowed.isEmpty) allowed = approvedCitationNumbers;
      if (allowed.length < required) {
        final merged = <int>{...allowed};
        for (final number in approvedCitationNumbers) {
          if (merged.length >= required) break;
          merged.add(number);
        }
        allowed = merged.toList(growable: false)..sort();
      }
      return allowed;
    }

    // Engine 5's episodic memory: the recurring audit lessons of previous runs
    // are replayed into the Engine 2 / Engine 3 prompts.
    var lessons = isAcademicHigh
        ? await ResearchLessons.load()
        : const ResearchLessons();
    if (lessons.lessons.isNotEmpty) {
      progress(
        isEnglishReport
            ? '🧠 Episodic audit memory: replaying ${lessons.lessons.length} lesson(s) from previous runs.'
            : '🧠 ذاكرة التدقيق العرضية: إعادة حقن ${lessons.lessons.length} درسًا من جولات سابقة.',
        stationIndex: ResearchStation.contract,
      );
    }
    // Engine 2's knowledge graph: the literature synthesis is organised around
    // support/challenge edges instead of paper-by-paper summaries.
    final knowledgeGraph = isAcademicHigh
        ? _knowledgeGraph.synthesize(
            cards: cards,
            topic: prompt,
            isEnglish: isEnglishReport,
          )
        : KnowledgeGraph.empty;
    if (isAcademicHigh && knowledgeGraph.edges.isNotEmpty) {
      progress(
        isEnglishReport
            ? '🕸️ Knowledge graph: ${knowledgeGraph.edges.length} relationship edge(s), '
                  '${knowledgeGraph.challenges.length} challenge edge(s) + a synthesized gap.'
            : '🕸️ خريطة المعرفة: ${knowledgeGraph.edges.length} حافة علاقة، '
                  '${knowledgeGraph.challenges.length} حافة معارضة + فجوة مُركّبة.',
        stationIndex: ResearchStation.discovery,
      );
    }

    // Engine 2's Research Architect: the deterministic ResearchIR.json artefact
    // is compiled and validated BEFORE Engine 3 runs, so every formal section is
    // governed by one typed symbol/dimensionality table, one falsifiable
    // hypothesis matrix, one acyclic concept DAG and one locked baseline list.
    var researchIr = ResearchIr.empty;
    MathToCodeSpec? codeSpec;
    Map<String, dynamic> protocolMetrics = const {};
    Map<String, String> hypothesisVerdicts = const {};
    List<String> engineLintIssues = const [];
    String engineDataSource = '';
    List<DatasetAlignmentViolation> datasetAlignmentViolations = const [];
    var engineFourExecuted = false;
    var certificate = EvidenceCertificate.theoretical;
    var claimAudit = ClaimAuditReport.empty;
    var claimLedger = ClaimLedgerReport.empty;
    var symbolGuard = SymbolGuardReport.clean;
    if (isAcademicHigh) {
      progress(
        isEnglishReport
            ? '🧩 Engine 2 — Research Architect: compiling ResearchIR.json (Pass 2A, temperature 0.10)...'
            : '🧩 المحرك الثاني — مهندس البحث: تصريف ResearchIR.json (التمريرة 2A، الحرارة 0.10)...',
        stationIndex: ResearchStation.contract,
      );
      final irCompilation = await _irCompiler.build(
        topic: prompt,
        chapters: working.plan.chapters,
        cards: cards,
        dossier: _dossier,
        lessons: lessons.lessons,
        isEnglish: isEnglishReport,
        modelForm: modelContract.modelForm,
        observationEquation: modelContract.observationEquation,
        stateEquation: modelContract.stateEquation,
        complete: (system, user) => _completeWithFallback(
          keys,
          system: system,
          user: user,
          preferredProvider: _preferredFor(keys, 1),
          jsonResponse: true,
          trackHealth: false,
          maxAttempts: 1,
          temperature: ResearchIrCompiler.passATemperature,
        ),
      );
      researchIr = irCompilation.ir;
      if (irCompilation.repairs.isNotEmpty) {
        progress(
          isEnglishReport
              ? '🛠️ ResearchIR deterministic repairs: ${irCompilation.repairs.take(3).join('; ')}'
              : '🛠️ إصلاحات حتمية على ResearchIR: ${irCompilation.repairs.take(3).join('؛ ')}',
          stationIndex: ResearchStation.contract,
        );
      }
      if (irCompilation.issues.isNotEmpty) {
        progress(
          isEnglishReport
              ? '🛡️ ResearchIR validator rejected the agent answer (${irCompilation.issues.take(2).join('; ')}); the deterministic artefact is locked.'
              : '🛡️ رفض مدقق ResearchIR إجابة الوكيل (${irCompilation.issues.take(2).join('؛ ')}); ثُبّت العقد الحتمي.',
          stationIndex: ResearchStation.contract,
        );
      }
      progress(
        isEnglishReport
            ? '🔒 ResearchIR locked: ${researchIr.toSummary(isEnglish: true)} — hypothesis ids ${researchIr.hypothesisIds.join(', ')}; baselines ${researchIr.baselineNames.join(', ')}.'
            : '🔒 ثُبّت ResearchIR: ${researchIr.toSummary(isEnglish: false)} — معرفات الفرضيات ${researchIr.hypothesisIds.join('، ')}؛ النماذج المرجعية ${researchIr.baselineNames.join('، ')}.',
        stationIndex: ResearchStation.contract,
      );
      await saveEngine(
        AcademicEngine.foundations,
        contract: {
          ...modelContract.toJson(),
          'researchIr': researchIr.toJson(),
        },
      );
    }

    Future<void> runChapter(
      int index, {
      bool recovery = false,
      String? revisionFeedback,
    }) async {
      if (onlyChapterIndices != null && !onlyChapterIndices.contains(index)) {
        return;
      }
      if (draftSeed.containsKey(index)) {
        drafts[index] = draftSeed[index];
        return;
      }
      if (cancellation?.isCancelled == true) {
        chapterStates[index]['status'] = 'queued';
        emitChapters();
        return;
      }
      final codeIndex = chapterCount >= 11 ? 9 : 5;
      final chapter = working.plan.chapters[index];
      final previousProvider =
          chapterStates[index]['provider'] as String? ?? '';
      final preferred = recovery
          ? _recoveryProviderFor(keys, index, failedProvider: previousProvider)
          : _preferredFor(keys, index);
      final chapterKeys = _chapterKeys(
        keys,
        recovery ? index + chapterCount : index,
      );
      chapterStates[index]['status'] = 'writing';
      chapterStates[index]['provider'] = preferred == null
          ? ''
          : _providerLabel(preferred);
      emitChapters();
      progress(
        isEnglishReport
            ? 'Drafting Section ${index + 1}: ${chapter.title}...'
            : 'صياغة المحور ${index + 1}: ${chapter.title}...',
      );
      try {
        final structuralEquation = isAcademicHigh && index == codeIndex
            ? (canonicalContract.isComplete
                  ? [
                      canonicalContract.observationEquation,
                      if (canonicalContract.stateEquation.trim().isNotEmpty)
                        canonicalContract.stateEquation,
                    ].join('\n')
                  : extractStructuralEquation(
                      drafts[1] ?? '',
                      isEnglish: isEnglishReport,
                    ))
            : '';
        // A stop request must release a stalled provider immediately instead of
        // waiting for the per-chapter timeout.
        Future<String> guarded(Future<String> future) {
          final token = cancellation;
          if (token == null) return future;
          if (token.isCancelled) {
            return Future<String>.error(const ResearchCancelledException());
          }
          return Future.any<String>([
            future,
            token.whenCancelled.then<String>(
              (_) => throw const ResearchCancelledException(),
            ),
          ]);
        }

        Future<String> writeSection({
          String? feedback,
          Duration? timeout,
          ResearchProvider? provider,
        }) => _writeChapter(
          topic: prompt,
          chapter: chapter,
          cards: working.cardsFor(chapter),
          keys: chapterKeys,
          index: index,
          total: chapterCount,
          path: path,
          depth: depth,
          match: working.curriculum,
          minWords: minWordsForChapter(
            chapterIndex: index,
            chapterCount: chapterCount,
            perChapterMin: perChapterMin,
          ),
          maxWords: perChapterMax,
          planTitles: working.plan.chapters
              .map((c) => c.title)
              .toList(growable: false),
          notationContract: notationContract,
          evidenceMatrix: evidenceMatrixBlock,
          fullTextDossier: harvestDossierBlock,
          minCitations: minCitationsFor(index),
          canonicalContract: canonicalContract,
          structuralEquation: structuralEquation,
          modelContract: modelContract,
          allowedCitations: allowedCitationsFor(index),
          pythonSkeleton: isAcademicHigh && index == codeIndex
              ? const PythonSkeletonBuilder().skeleton(
                  contract: modelContract,
                  isEnglish: isEnglishReport,
                  chapterNumber: index + 1,
                  title: chapter.title,
                )
              : null,
          revisionFeedback: feedback ?? revisionFeedback,
          episodicLessons: lessons.promptBlock(isEnglish: isEnglishReport),
          knowledgeGraphBlock: knowledgeGraph.toPromptBlock(
            isEnglish: isEnglishReport,
          ),
          irBlock: isAcademicHigh
              ? _irCompiler.splitPassSuffix(
                  chapterIndex: index,
                  ir: researchIr,
                  isEnglish: isEnglishReport,
                )
              : '',
          mathFormalismBlock: isAcademicHigh && index >= 2 && index <= 5
              ? _mathValidator.promptSuffix(
                  chapterIndex: index,
                  ir: researchIr,
                  isEnglish: isEnglishReport,
                )
              : '',
          preferredProviderOverride: recovery ? preferred : provider,
          timeout: recovery ? _recoveryChapterTimeout : timeout,
          onStage: (stage) => progress(
            stage,
            chapter: index + 1,
            stationIndex: ResearchStation.writing,
          ),
          onProviderUsed: (key) {
            chapterStates[index]['provider'] = _providerName(key);
            emitChapters();
          },
        );
        var text = await guarded(writeSection());
        // Station 3 — the independent code engineer only fills the Python
        // skeleton; a non-compliant answer is replaced by the guaranteed
        // skeleton so the PyMC data-flow gate passes on the first attempt.
        if (isAcademicHigh && index == codeIndex) {
          final compliant = const PythonSkeletonBuilder().ensureCompliant(
            chapterText: text,
            contract: modelContract,
            sectionTwo: drafts[1] ?? '',
            sectionThree: drafts[2] ?? '',
            isEnglish: isEnglishReport,
            allowedCitations: allowedCitationsFor(index),
            chapterNumber: index + 1,
            title: chapter.title,
          );
          if (compliant != text) {
            progress(
              isEnglishReport
                  ? '🧱 Section 10 code normalised onto the locked PyMC skeleton '
                        '(scan + F_mat + Q_cov + R_mat + sigma_e).'
                  : '🧱 ثُبّت كود الفصل 10 على الهيكل العظمي المعتمد '
                        '(scan + F_mat + Q_cov + R_mat + sigma_e).',
              stationIndex: ResearchStation.writing,
              chapter: index + 1,
            );
          }
          text = compliant;
          final equationAudit = const AcademicIntegrityValidator()
              .auditEquationCode(
                sectionTwo: drafts[1] ?? '',
                sectionThree: drafts[2] ?? '',
                sectionSix: text,
              );
          if (!equationAudit.passed) {
            progress(
              isEnglishReport
                  ? 'Section 10 failed the deterministic equation↔code audit — regenerating once with the error feedback...'
                  : 'فشل القسم العاشر في تدقيق المعادلات↔الشفرة — إعادة التوليد مرة واحدة مع تمرير الخطأ...',
              stationIndex: ResearchStation.writing,
              chapter: index + 1,
            );
            healedChapters.add(index);
            text = await guarded(
              writeSection(feedback: equationAudit.issues.join('; ')),
            );
            final recheck = const AcademicIntegrityValidator()
                .auditEquationCode(
                  sectionTwo: drafts[1] ?? '',
                  sectionThree: drafts[2] ?? '',
                  sectionSix: text,
                );
            if (!recheck.passed) {
              progress(
                isEnglishReport
                    ? 'Equation↔code audit still failing: ${recheck.issues.join('; ')}'
                    : 'لا يزال تدقيق المعادلات↔الشفرة فاشلًا: ${recheck.issues.join('؛ ')}',
                stationIndex: ResearchStation.writing,
                chapter: index + 1,
              );
            }
          }
        }
        // Station 4 — zero-LLM deterministic compile of this section.
        if (isAcademicHigh) {
          final compiled = const DeterministicResearchCompiler().compileChapter(
            chapterText: text,
            allowedCitations: approvedCitationNumbers,
            isEnglish: isEnglishReport,
          );
          text = compiled.text;
          for (final repair in compiled.repairs) {
            progress(
              repair,
              stationIndex: ResearchStation.audit,
              chapter: index + 1,
            );
          }
        }
        drafts[index] = text;
        final words = text
            .trim()
            .split(RegExp(r'\s+'))
            .where((w) => w.isNotEmpty)
            .length;
        chapterStates[index]['status'] = 'done';
        chapterStates[index]['words'] = words;
        chapterStates[index]['preview'] = _extractChapterPreview(text);
        chapterStates[index].remove('error');
        emitChapters();
        progress(
          isEnglishReport
              ? 'Completed Section ${index + 1}: ${chapter.title} ($words words)'
              : 'اكتمل المحور ${index + 1}: ${chapter.title} ($words كلمة)',
          stationIndex: ResearchStation.writing,
          chapter: index + 1,
        );
      } on ResearchCancelledException {
        chapterStates[index]['status'] = 'queued';
        chapterStates[index].remove('error');
        emitChapters();
        progress(
          isEnglishReport
              ? 'Section ${index + 1} released by the stop request.'
              : 'أُفرج عن المحور ${index + 1} بسبب إيقاف البحث.',
          stationIndex: ResearchStation.writing,
          chapter: index + 1,
        );
      } on Object catch (error) {
        lastChapterError = error;
        chapterStates[index]['status'] = 'failed';
        chapterStates[index]['error'] = sanitizeErrorMessage(error);
        emitChapters();
        progress(
          'تعذر إكمال المحور ${index + 1} (${chapter.title}) — سيتم الحفاظ على الفصول المكتملة.',
          stationIndex: ResearchStation.writing,
          chapter: index + 1,
        );
      }
    }

    if (isAcademicHigh && chapterCount > 2) {
      // Phase 1: write Sections 1 & 2 sequentially to establish notation & assumptions.
      await runChapter(0);
      await runChapter(1);
      final anchorText = [
        drafts[0] ?? '',
        drafts[1] ?? '',
      ].where((part) => part.trim().isNotEmpty).join('\n\n');
      if (anchorText.isNotEmpty) {
        final extractedLock = extractNotationAndAssumptions(
          anchorText,
          isEnglish: isEnglishReport,
        );
        if (extractedLock.isNotEmpty) {
          notationContract = [
            if (notationContract.trim().isNotEmpty) notationContract.trim(),
            extractedLock,
          ].join('\n\n');
          progress(
            isEnglishReport
                ? '🔒 Notation & Assumption Lock extracted from Sections 1–2.'
                : '🔒 تم تثبيت ملخص الرموز والافتراضات من القسمين 1–2 لبقية الفصول.',
          );
        }
        canonicalContract = CanonicalEquationContract.extract(
          drafts[1] ?? '',
          isEnglish: isEnglishReport,
        );
        // The contract form must match the equation Section 2 actually locked,
        // otherwise the Section 10 skeleton would declare a different
        // structure and fail the deterministic equation↔code audit.
        final detectedForm = AcademicIntegrityValidator.detectModelStructure(
          drafts[1] ?? '',
        );
        if (detectedForm != 'unknown' &&
            detectedForm != modelContract.modelForm) {
          modelContract = modelContract.copyWith(modelForm: detectedForm);
          progress(
            isEnglishReport
                ? '🔗 Model contract form aligned with Section 2 ($detectedForm).'
                : '🔗 وُوفّقت صيغة عقد النموذج مع القسم الثاني ($detectedForm).',
            stationIndex: ResearchStation.contract,
          );
        }
        if (canonicalContract.isComplete) {
          progress(
            isEnglishReport
                ? '🔗 Canonical equation contract locked from Section 2 '
                      '(${canonicalContract.modelStructure}) and injected into '
                      'Sections 3, 5 and 6.'
                : '🔗 تم تثبيت عقد المعادلة الموحّد من القسم الثاني '
                      '(${canonicalContract.modelStructure}) وحقنه في الأقسام '
                      '3 و5 و6.',
          );
        }
      }
      // Phase 2: write remaining chapters (Sections 3–11) in parallel batches of up to 3.
      const batchSize = 3;
      for (var start = 2; start < chapterCount; start += batchSize) {
        if (cancellation?.isCancelled == true) break;
        final end = (start + batchSize).clamp(0, chapterCount);
        final batchIndices = [for (var i = start; i < end; i++) i];
        final rangeLabel = batchIndices.length == 1
            ? '${batchIndices.first + 1}'
            : '${batchIndices.first + 1}–${batchIndices.last + 1}';
        progress(
          isEnglishReport
              ? 'Drafting Sections $rangeLabel in parallel...'
              : '✍️ صياغة المحاور $rangeLabel بالتوازي مع الالتزام بميثاق الرموز...',
        );
        await Future.wait([
          for (final index in batchIndices) runChapter(index),
        ]);
      }
      final strippedNotation = _foundations.stripDuplicateNotationTables({
        for (var index = 0; index < chapterCount; index++)
          if (drafts[index] != null && drafts[index]!.trim().isNotEmpty)
            index: drafts[index]!,
      });
      // A writer that omitted the canonical notation table would leave
      // Chapter 1 without the locked symbol contract, so the deterministic
      // `ResearchIR` table is inserted right below its introductory sentence.
      final notationGuaranteed = _foundations.ensureCanonicalNotationTable(
        chapters: strippedNotation.chapters,
        ir: researchIr,
        isEnglish: isEnglishReport,
      );
      for (final entry in notationGuaranteed.chapters.entries) {
        drafts[entry.key] = entry.value;
      }
      if (notationGuaranteed.inserted) {
        progress(
          isEnglishReport
              ? '🧮 Notation guard: the locked ResearchIR table was inserted into Section 1.'
              : '🧮 حارس الرموز: أُدرج جدول ResearchIR المثبّت في القسم الأول.',
          stationIndex: ResearchStation.contract,
        );
      }
      if (strippedNotation.removed > 0) {
        progress(
          isEnglishReport
              ? '🧮 Notation guard: removed ${strippedNotation.removed} duplicate notation table(s); the canonical contract stays in Section 1 only.'
              : '🧮 حارس الرموز: أُزيل ${strippedNotation.removed} جدول رموز مكررًا؛ بقي عقد الرموز المعياري في القسم الأول فقط.',
          stationIndex: ResearchStation.contract,
        );
      }
      for (var index = 2; index <= 5 && index < chapterCount; index++) {
        final text = drafts[index];
        if (text == null || text.trim().isEmpty) continue;
        final validation = _mathematics.validate(
          text,
          contract: modelContract,
          isEnglish: isEnglishReport,
        );
        if (!validation.passed) {
          latexIssueCount += validation.issues.length;
          progress(
            isEnglishReport
                ? '⚠️ LaTeX guard, Section ${index + 1}: ${validation.issues.join('; ')}'
                : '⚠️ حارس LaTeX للقسم ${index + 1}: ${validation.issues.join('؛ ')}',
            stationIndex: ResearchStation.writing,
            chapter: index + 1,
          );
        }
        // Engine 3's deterministic 10-pillar audit: tensor dimensionality,
        // unit homogeneity, LaTeX canonicalisation and hypothesis traceability.
        final formalism = _mathValidator.validate(
          text,
          ir: researchIr,
          isEnglish: isEnglishReport,
          requireTheoremAndLemma: index == 2,
        );
        if (formalism.repairs.isNotEmpty) {
          latexIssueCount += formalism.repairs.length;
        }
        if (!formalism.passed) {
          progress(
            isEnglishReport
                ? '🧮 Engine 3 formalism audit, Section ${index + 1}: ${formalism.messages.take(3).join('; ')}'
                : '🧮 تدقيق الصياغة الرياضية (المحرك الثالث) للقسم ${index + 1}: ${formalism.messages.take(3).join('؛ ')}',
            stationIndex: ResearchStation.audit,
            chapter: index + 1,
          );
        }
      }
      // Pass 3C — validate the MathToCodeSpec.json artefact (or lock the
      // deterministic one) before Engine 4 consumes the implementation section.
      final mathCodeIndex = chapterCount >= 11 ? 9 : 5;
      if (chapterCount > mathCodeIndex) {
        final codeText = drafts[mathCodeIndex] ?? '';
        final spec = MathToCodeSpec.tryParse(codeText) ??
            _mathValidator.deterministicSpec(ir: researchIr);
        codeSpec = spec;
        final specIssues = const MathToCodeSpecValidator().validate(spec);
        progress(
          specIssues.isEmpty
              ? (isEnglishReport
                    ? '✅ MathToCodeSpec.json validated (log-posterior, O(·) ledger, log-sum-exp, Cholesky, gradient clipping, SEED = 42).'
                    : '✅ تم التحقق من MathToCodeSpec.json (اللوغاريتم اللاحق، سجل O(·)، log-sum-exp، Cholesky، تقصيص التدرج، SEED = 42).')
              : (isEnglishReport
                    ? '⚠️ MathToCodeSpec.json defects: ${specIssues.take(3).map((issue) => issue.message).join('; ')}'
                    : '⚠️ عيوب في MathToCodeSpec.json: ${specIssues.take(3).map((issue) => issue.message).join('؛ ')}'),
          stationIndex: ResearchStation.audit,
          chapter: mathCodeIndex + 1,
        );
        latexIssueCount += specIssues.length;
      }
      // Guarantee the relationship structure of Section 2: when the writer
      // fell back to paper-by-paper summaries, the deterministic edge list is
      // appended so the synthesis is always graph-shaped.
      if (knowledgeGraph.edges.isNotEmpty &&
          chapterCount > 1 &&
          (drafts[1] ?? '').trim().isNotEmpty &&
          !RegExp(
            r'Synthesized Gap|الفجوة المُركّبة',
          ).hasMatch(drafts[1]!)) {
        drafts[1] = [
          drafts[1]!.trimRight(),
          knowledgeGraph.toMarkdown(isEnglish: isEnglishReport),
        ].join('\n\n');
      }

      // Critic–Actor internal debate (Engines 2 & 3): a Skeptical Reviewer
      // attacks the locked notation/identifiability proof (Section 2) and the
      // main theorem (Section 3) before the formalism is finalised.
      for (final index in const [1, 2]) {
        if (index >= chapterCount) break;
        if (cancellation?.isCancelled == true) break;
        final draft = drafts[index];
        if (draft == null || draft.trim().isEmpty) continue;
        final probes = _debate.staticProbes(
          draft,
          isEnglish: isEnglishReport,
        );
        final request = _debate.reviewRequest(
          sectionText: draft,
          sectionNumber: index + 1,
          isEnglish: isEnglishReport,
          contract: modelContract,
          notationContract: notationContract,
          probes: probes,
        );
        progress(
          isEnglishReport
              ? '🧠 Engine 3 — Skeptical Reviewer pass on Section ${index + 1} (regularity, collinearity, boundary conditions)...'
              : '🧠 المحرك الثالث — مراجعة نقدية للقسم ${index + 1} (الانتظام، الانحلال الخطي، الشروط الحدية)...',
          stationIndex: ResearchStation.writing,
          chapter: index + 1,
        );
        SkepticalReview review;
        try {
          final raw = await _completeWithFallback(
            _chapterKeys(keys, index + 2 * chapterCount),
            system: request.system,
            user: request.user,
            jsonResponse: true,
            maxAttempts: 1,
            trackHealth: false,
            taskClass: ResearchTaskClass.heavy,
            preferredProvider: _preferredForTask(
              keys,
              index,
              ResearchTaskClass.heavy,
            ),
            temperature: 0.1,
          );
          review = _debate.parseReview(raw, isEnglish: isEnglishReport);
        } on Object {
          review = const SkepticalReview.unavailable();
        }
        if (!review.needsRevision) {
          progress(
            isEnglishReport
                ? '✅ Skeptical Reviewer: Section ${index + 1} holds; formalism locked.'
                : '✅ المراجع المتشكك: القسم ${index + 1} سليم؛ تم قفل الصياغة.',
            stationIndex: ResearchStation.writing,
            chapter: index + 1,
          );
          continue;
        }
        criticObjections.addAll(review.issues);
        progress(
          isEnglishReport
              ? '✍️ Skeptical Reviewer found ${review.issues.length} objection(s); the Actor rewrites Section ${index + 1} once:\n${review.feedback}'
              : '✍️ وجد المراجع المتشكك ${review.issues.length} اعتراضًا؛ يعيد الفاعل كتابة القسم ${index + 1} مرة واحدة:\n${review.feedback}',
          stationIndex: ResearchStation.writing,
          chapter: index + 1,
        );
        drafts[index] = null;
        await runChapter(
          index,
          revisionFeedback: _debate.revisionInstruction(
            review,
            isEnglish: isEnglishReport,
          ),
        );
        final revised = drafts[index];
        // Fallback protection: a garbled, truncated or offline reply must never
        // overwrite a proof that already passed the formal audit.
        if (revised == null ||
            revised.trim().isEmpty ||
            !_mathValidator.acceptsCriticRevision(
              original: draft,
              candidate: revised,
            )) {
          progress(
            isEnglishReport
                ? '⚠️ The revision of Section ${index + 1} did not complete or was rejected by the proof guard; the previous draft is kept.'
                : '⚠️ لم تكتمل مراجعة القسم ${index + 1} أو رفضها حارس البرهان؛ تُحتفظ المسودة السابقة.',
            stationIndex: ResearchStation.writing,
            chapter: index + 1,
          );
          drafts[index] = draft;
        } else {
          final revalidation = _mathematics.validate(
            revised,
            contract: modelContract,
            isEnglish: isEnglishReport,
          );
          if (!revalidation.passed) {
            latexIssueCount += revalidation.issues.length;
            progress(
              isEnglishReport
                  ? '⚠️ Revised Section ${index + 1} still has LaTeX issues: ${revalidation.issues.join('; ')}'
                  : '⚠️ ما زالت في القسم ${index + 1} المعدّل مشكلات LaTeX: ${revalidation.issues.join('؛ ')}',
              stationIndex: ResearchStation.writing,
              chapter: index + 1,
            );
          }
        }
      }

      await saveEngine(
        AcademicEngine.mathematics,
        sections: {
          for (var index = 0; index < chapterCount; index++)
            if (drafts[index] != null && drafts[index]!.trim().isNotEmpty)
              index: drafts[index]!,
        },
      );
    } else {
      await Future.wait([
        for (var index = 0; index < chapterCount; index++) runChapter(index),
      ]);
    }

    List<int> missingChapterIndexes() => [
      for (var i = 0; i < chapterCount; i++)
        if (drafts[i] == null || drafts[i]!.trim().isEmpty) i,
    ];

    final stopped = cancellation?.isCancelled == true;
    if (stopped) {
      progress(
        isEnglishReport
            ? '⏹️ Research stopped on request — keeping every completed section.'
            : '⏹️ أُوقف البحث بطلب منك — يجري الاحتفاظ بكل فصل مكتمل.',
        stationIndex: ResearchStation.writing,
      );
    }
    var missing = missingChapterIndexes();
    final recoveredOnce = <int>{};
    if (isAcademicHigh && allowRecoveryPass && missing.isNotEmpty && !stopped) {
      recoveredOnce.addAll(missing);
      progress(
        isEnglishReport
            ? 'Auto-recovery pass: retrying ${missing.length} unfinished section(s) on a different provider...'
            : '🔁 جولة استكمال تلقائية: إعادة محاولة ${missing.length} فصلاً غير مكتمل على مزوّد مختلف...',
      );
      // The pass that just timed out should not poison the retry: give every
      // provider a clean slate, then prefer a provider other than the one that
      // stalled the chapter.
      _health.reset();
      const recoveryBatchSize = 3;
      for (var start = 0; start < missing.length; start += recoveryBatchSize) {
        final end = (start + recoveryBatchSize).clamp(0, missing.length);
        final batchIndices = missing.sublist(start, end);
        final rangeLabel = batchIndices.length == 1
            ? '${batchIndices.first + 1}'
            : '${batchIndices.first + 1}–${batchIndices.last + 1}';
        progress(
          isEnglishReport
              ? 'Recovering Sections $rangeLabel with a '
                    '${_recoveryChapterTimeout.inSeconds}s per-section cap...'
              : '♻️ استكمال المحاور $rangeLabel بمهلة '
                    '${_recoveryChapterTimeout.inSeconds} ثانية لكل فصل...',
        );
        await Future.wait([
          for (final index in batchIndices) runChapter(index, recovery: true),
        ]);
      }
      missing = missingChapterIndexes();
    }

    // Engine 4 — automatic headless execution of the experiments script.
    if (isAcademicHigh) {
      final experimentIndex = chapterCount >= 11 ? 6 : 5;
      final experimentDraft = experimentIndex < chapterCount
          ? drafts[experimentIndex]
          : null;
      if (experimentDraft != null && experimentDraft.trim().isNotEmpty) {
        progress(
          isEnglishReport
              ? '🧪 Engine 4 — executing the simulation headlessly (Pyodide, numpy/scipy/matplotlib)...'
              : '🧪 المحرك الرابع — تنفيذ المحاكاة آليًا (Pyodide، numpy/scipy/matplotlib)...',
          stationIndex: ResearchStation.writing,
          chapter: experimentIndex + 1,
        );
        // The harvest is bound only when it is about this topic: a World Bank
        // macro indicator is never the dataset of an energy study (F1).
        final datasetBinding = ExperimentDataSource.bindWithAudit(
          _harvestDocuments,
          topic: prompt,
        );
        datasetAlignmentViolations = datasetBinding.violations;
        for (final violation in datasetBinding.violations) {
          progress(
            isEnglishReport
                ? '⛔ Dataset alignment audit — ${violation.summary}'
                : '⛔ تدقيق محاذاة البيانات — ${violation.summary}',
            stationIndex: ResearchStation.writing,
            chapter: experimentIndex + 1,
          );
        }
        final run = await _experiments.execute(
          sectionText: experimentDraft,
          contract: modelContract,
          isEnglish: isEnglishReport,
          runner: _pythonRunner,
          sectionNumber: experimentIndex + 1,
          ir: researchIr,
          spec: codeSpec,
          data: datasetBinding.data,
          onProgress: (message) => progress(
            message,
            stationIndex: ResearchStation.writing,
            chapter: experimentIndex + 1,
          ),
          repair:
              ({
                required String code,
                required String error,
                required int attempt,
                required int sectionNumber,
              }) async {
                try {
                  final patched = await _completeWithFallback(
                    _chapterKeys(
                      keys,
                      sectionNumber + chapterCount * (attempt + 3),
                    ),
                    system: isEnglishReport
                        ? 'You are a senior Python debugging engineer. Fix the '
                              'script so it runs headlessly on Pyodide '
                              '(numpy, scipy, matplotlib Agg, no file I/O, no '
                              'network, no input()). Keep SEED = 42 and keep '
                              'every printed metric. Return ONLY the full '
                              'corrected script inside one ```python fenced '
                              'block, with no prose.'
                        : 'أنت مهندس تصحيح أخطاء Python خبير. أصلح السكربت ليعمل '
                              'تنفيذًا آليًا على Pyodide (numpy وscipy و'
                              'matplotlib Agg، بلا إدخال/إخراج ملفات ولا شبكة '
                              'ولا input()). حافظ على SEED = 42 وعلى كل مقياس '
                              'مطبوع. أعد السكربت المصحح كاملًا داخل كتلة واحدة '
                              'مسوّرة بـ python فقط، بلا أي شرح.',
                    user: [
                      isEnglishReport
                          ? 'The script failed in the interpreter with this '
                                'exact error:'
                          : 'فشل السكربت داخل المفسّر بهذا الخطأ الحرفي:',
                      '```text\n${error.length > 2000 ? error.substring(0, 2000) : error}\n```',
                      isEnglishReport ? 'Failing script:' : 'السكربت الفاشل:',
                      '```python\n${code.length > 12000 ? code.substring(0, 12000) : code}\n```',
                      isEnglishReport
                          ? 'Return the corrected script only.'
                          : 'أعد السكربت المصحح فقط.',
                    ].join('\n\n'),
                    maxAttempts: 1,
                    trackHealth: false,
                    taskClass: ResearchTaskClass.heavy,
                    preferredProvider: _preferredForTask(
                      keys,
                      experimentIndex,
                      ResearchTaskClass.heavy,
                    ),
                    temperature: 0.05,
                  );
                  final fenced = _experiments.extractPython(patched);
                  if (fenced != null) return fenced;
                  final trimmed = patched.trim();
                  final looksLikeCode =
                      trimmed.contains('import ') ||
                      trimmed.contains('def ') ||
                      trimmed.contains('print(');
                  return looksLikeCode ? trimmed : null;
                } on Object catch (error) {
                  progress(
                    isEnglishReport
                        ? 'Engine 4 self-healing request failed: $error'
                        : 'فشل طلب الإصلاح الذاتي للمحرك الرابع: $error',
                    stationIndex: ResearchStation.writing,
                    chapter: experimentIndex + 1,
                  );
                  return null;
                }
              },
        );
        engineFourExecuted = run.executed;
        protocolMetrics = run.protocolMetrics;
        hypothesisVerdicts = run.verdicts;
        for (final violation in run.verdictViolations) {
          progress(
            isEnglishReport
                ? '⚖️ Verdict recomputed in Dart — $violation'
                : '⚖️ أُعيد حساب الحكم في Dart — $violation',
            stationIndex: ResearchStation.writing,
            chapter: experimentIndex + 1,
          );
        }
        engineLintIssues = run.lintIssues;
        engineDataSource = run.dataSource;
        // One certificate per run, computed in Dart from the facts Engine 4
        // produced plus the dataset alignment verdict (F2).
        certificate = _experiments.certificateFor(run);
        progress(
          isEnglishReport
              ? '🧾 ${certificate.line(isEnglish: true)}'
              : '🧾 ${certificate.line(isEnglish: false)}',
          stationIndex: ResearchStation.writing,
          chapter: experimentIndex + 1,
        );
        // Keep the captured PNG buffers addressable so a `fig_N.png` marker in
        // the report resolves to the real chart during PDF/Word export.
        if (run.figures.isNotEmpty) {
          PdfExporter.registerEngineFigures(run.figures);
        }
        // The figures belong to the experiment section: append their markers
        // right below the simulation code/results so every export template
        // embeds Figure 1–3 inside the chapter that produced them.
        final executedSection = SyntheticNumberLabeller.label(
          PdfExporter.attachFigureMarkers(
            certificate.applyToChapter(
              run.sectionText,
              isEnglish: isEnglishReport,
            ),
            run.figures,
            isEnglish: isEnglishReport,
          ),
          // Only an aligned real series makes the numbers non-synthetic.
          isSynthetic: !run.dataAligned,
        );
        if (executedSection != experimentDraft) {
          drafts[experimentIndex] = executedSection;
          chapterStates[experimentIndex]['words'] = executedSection
              .trim()
              .split(RegExp(r'\s+'))
              .where((word) => word.isNotEmpty)
              .length;
          chapterStates[experimentIndex]['preview'] = _extractChapterPreview(
            executedSection,
          );
          emitChapters();
        }
        progress(
          run.executed
              ? (isEnglishReport
                    ? '📈 Captured real stdout metrics (${run.metrics.length}), ${run.figures.length} publication figure(s) and ${run.verdicts.length} hypothesis verdict(s).'
                    : '📈 التُقطت مقاييس stdout الحقيقية (${run.metrics.length}) و${run.figures.length} صورة نشر و${run.verdicts.length} حكم فرضية.')
              : (run.note ??
                  (isEnglishReport
                      ? 'Headless execution skipped; the clean code block was kept.'
                      : 'تُخطي التنفيذ الآلي؛ أُبقيت الكتلة البرمجية كما هي.')),
          stationIndex: ResearchStation.writing,
          chapter: experimentIndex + 1,
        );
        await saveEngine(
          AcademicEngine.experiments,
          sections: {
            for (var index = 0; index < chapterCount; index++)
              if (drafts[index] != null && drafts[index]!.trim().isNotEmpty)
                index: drafts[index]!,
          },
          experiments: {
            'executed': run.executed,
            'unavailable': run.unavailable,
            'stdout': run.stdout,
            if (run.pngBase64 != null) 'pngBase64': run.pngBase64,
            'metrics': run.metrics,
            'protocolMetrics': run.protocolMetrics,
            'verdicts': run.verdicts,
            'verdictViolations': run.verdictViolations,
            'figures': run.figures.keys.toList(growable: false),
            'dataSource': run.dataSource,
            'dataAligned': run.dataAligned,
            'datasetAlignment': [
              for (final violation in datasetAlignmentViolations)
                violation.summary,
            ],
            'lintIssues': run.lintIssues,
            'note': run.note,
            'evidenceLevel': certificate.level.name,
            'evidenceCertificate': certificate.toJson(),
          },
        );
      }
    }

    // The certificate is stamped on the experiments chapter even when Engine 4
    // produced no run, so the export gate (Q38) knows what the report may claim.
    if (isAcademicHigh) {
      final stampIndex = chapterCount >= 11 ? 6 : 5;
      final stampDraft = stampIndex < chapterCount ? drafts[stampIndex] : null;
      if (stampDraft != null && stampDraft.trim().isNotEmpty) {
        drafts[stampIndex] = certificate.applyToChapter(
          stampDraft,
          isEnglish: isEnglishReport,
        );
      }
    }

    if (isAcademicHigh) {
      // Pre-export self-healing loop: deterministically re-scan every chapter
      // and regenerate a defective one exactly once before assembly/export.
      // The whole pass is bounded so a permanently defective chapter cannot
      // keep the run alive for 40 minutes.
      final healingStarted = DateTime.now();
      List<String> scanChapter(int chapterIndex, String text) =>
          detectPreExportDefects(
            chapterIndex: chapterIndex,
            chapterText: text,
            sectionTwo: drafts[1] ?? '',
            sectionThree: drafts[2] ?? '',
            citationBound: cards.length,
            isEnglish: isEnglishReport,
            requireArtifact: isAcademicHigh,
            minWords: minWordsForChapter(
              chapterIndex: chapterIndex,
              chapterCount: chapterCount,
              perChapterMin: perChapterMin,
            ),
            minCitations: minCitationsForChapter(
              chapterIndex: chapterIndex,
              chapterCount: chapterCount,
              availableSources: cards.length,
            ),
            chapterCount: chapterCount,
          );
      for (var index = 0; index < chapterCount; index++) {
        if (DateTime.now().difference(healingStarted) >= selfHealingBudget) {
          progress(
            isEnglishReport
                ? 'Self-healing budget reached; exporting the current drafts.'
                : '⏱️ انتهت ميزانية الإصلاح الذاتي؛ سيتم تصدير المسودات الحالية.',
          );
          break;
        }
        final draft = drafts[index];
        if (draft == null || draft.trim().isEmpty) continue;
        if (draftSeed.containsKey(index)) continue;
        // An executed, pre-flight-validated protocol is authoritative: the
        // textual scan must not regenerate the code station afterwards.
        if (engineFourExecuted && index == (chapterCount >= 11 ? 9 : 5)) {
          continue;
        }
        final defects = scanChapter(index, draft);
        if (isAcademicHigh) {
          for (var previous = 0; previous < index; previous++) {
            final other = drafts[previous];
            if (other == null || other.trim().isEmpty) continue;
            final similarity = sectionSimilarity(draft, other);
            if (similarity >= 0.85) {
              defects.add(
                'repeats Section ${previous + 1} '
                '(${(similarity * 100).round()}% shingle overlap)',
              );
              break;
            }
          }
        }
        if (defects.isEmpty) {
          chapterStates[index].remove('defects');
          continue;
        }
        if (healedChapters.contains(index)) {
          // The chapter already used its single repair: surface the remaining
          // defects instead of retrying and extending the run.
          unresolvedChapterDefects[index] = defects;
          chapterStates[index]['defects'] = defects;
          chapterStates[index]['status'] = 'review';
          emitChapters();
          progress(
            isEnglishReport
                ? 'Section ${index + 1} still fails after its single repair: '
                      '${defects.join('; ')}'
                : '⚠️ القسم ${index + 1} لا يزال فاشلًا بعد إصلاحه الوحيد: '
                      '${defects.join('؛ ')}',
          );
          continue;
        }
        final chapter = working.plan.chapters[index];
        chapterStates[index]['status'] = 'healing';
        emitChapters();
        progress(
          isEnglishReport
              ? 'Pre-export self-healing Section ${index + 1}: '
                    '${defects.join('; ')}'
              : '🩹 إصلاح ذاتي قبل التصدير للقسم ${index + 1}: '
                    '${defects.join('؛ ')}',
          stationIndex: ResearchStation.audit,
          chapter: index + 1,
        );
        // Station 5 — Micro-Patcher: repair only the affected lines of the
        // defective section in one short cycle instead of regenerating it.
        try {
          final patched = await const MicroPatcher().patch(
            chapterText: draft,
            defects: defects,
            isEnglish: isEnglishReport,
            complete: (system, user) => _completeWithFallback(
              _chapterKeys(keys, index + chapterCount),
              system: system,
              user: user,
              preferredProvider: _recoveryProviderFor(
                keys,
                index,
                failedProvider:
                    chapterStates[index]['provider'] as String? ?? '',
              ),
              maxAttempts: 1,
              trackHealth: false,
            ),
          );
          if (patched != null) {
            var candidate =
                _verification.applySurgicalPatch(
                  original: draft,
                  repairedExcerpt: patched,
                ) ??
                patched;
            if (index == (chapterCount >= 11 ? 9 : 5)) {
              candidate = const PythonSkeletonBuilder().ensureCompliant(
                chapterText: candidate,
                contract: modelContract,
                sectionTwo: drafts[1] ?? '',
                sectionThree: drafts[2] ?? '',
                isEnglish: isEnglishReport,
                allowedCitations: allowedCitationsFor(index),
              );
            }
            if (scanChapter(index, candidate).isEmpty) {
              healedChapters.add(index);
              drafts[index] = candidate;
              chapterStates[index]['words'] = candidate
                  .trim()
                  .split(RegExp(r'\s+'))
                  .where((w) => w.isNotEmpty)
                  .length;
              chapterStates[index]['preview'] = _extractChapterPreview(
                candidate,
              );
              chapterStates[index]['status'] = 'done';
              chapterStates[index].remove('defects');
              emitChapters();
              progress(
                isEnglishReport
                    ? '🩹 Micro-Patcher repaired Section ${index + 1} locally '
                          '(affected lines only).'
                    : '🩹 أصلح المُصلح الجراحي القسم ${index + 1} موضعيًا '
                          '(الأسطر المتأثرة فقط).',
                stationIndex: ResearchStation.audit,
                chapter: index + 1,
              );
              continue;
            }
          }
        } on Object {
          // Fall through to the single full regeneration below.
        }
        final structuralEquation = index == (chapterCount >= 11 ? 9 : 5)
            ? (canonicalContract.isComplete
                  ? [
                      canonicalContract.observationEquation,
                      if (canonicalContract.stateEquation.trim().isNotEmpty)
                        canonicalContract.stateEquation,
                    ].join('\n')
                  : extractStructuralEquation(
                      drafts[1] ?? '',
                      isEnglish: isEnglishReport,
                    ))
            : '';
        try {
          final healed = await _writeChapter(
            topic: prompt,
            chapter: chapter,
            cards: working.cardsFor(chapter),
            keys: _chapterKeys(keys, index + chapterCount),
            index: index,
            total: chapterCount,
            path: path,
            depth: depth,
            match: working.curriculum,
            minWords: minWordsForChapter(
              chapterIndex: index,
              chapterCount: chapterCount,
              perChapterMin: perChapterMin,
            ),
            maxWords: perChapterMax,
            planTitles: working.plan.chapters
                .map((c) => c.title)
                .toList(growable: false),
            notationContract: notationContract,
            evidenceMatrix: evidenceMatrixBlock,
            fullTextDossier: harvestDossierBlock,
            minCitations: minCitationsFor(index),
            canonicalContract: canonicalContract,
            structuralEquation: structuralEquation,
            revisionFeedback: defects.join('; '),
            timeout: selfHealingChapterTimeout,
            maxProviderAttempts: selfHealingMaxAttempts,
            onStage: progress,
            onProviderUsed: (key) {
              chapterStates[index]['provider'] = _providerName(key);
              emitChapters();
            },
          );
          healedChapters.add(index);
          var healedText = healed;
          if (index == (chapterCount >= 11 ? 9 : 5)) {
            healedText = const PythonSkeletonBuilder().ensureCompliant(
              chapterText: healedText,
              contract: modelContract,
              sectionTwo: drafts[1] ?? '',
              sectionThree: drafts[2] ?? '',
              isEnglish: isEnglishReport,
              allowedCitations: allowedCitationsFor(index),
            );
          }
          if (isAcademicHigh) {
            healedText = const DeterministicResearchCompiler()
                .compileChapter(
                  chapterText: healedText,
                  allowedCitations: approvedCitationNumbers,
                  isEnglish: isEnglishReport,
                )
                .text;
          }
          if (healedText.trim().isNotEmpty) {
            drafts[index] = healedText;
            chapterStates[index]['words'] = healedText
                .trim()
                .split(RegExp(r'\s+'))
                .where((w) => w.isNotEmpty)
                .length;
            chapterStates[index]['preview'] = _extractChapterPreview(
              healedText,
            );
            final residual = scanChapter(index, healedText);
            if (residual.isNotEmpty) {
              unresolvedChapterDefects[index] = residual;
              chapterStates[index]['defects'] = residual;
              progress(
                isEnglishReport
                    ? 'Section ${index + 1} repaired but still incomplete: '
                          '${residual.join('; ')}'
                    : '⚠️ أُصلح القسم ${index + 1} لكنه ما زال ناقصًا: '
                          '${residual.join('؛ ')}',
              );
            }
          }
          chapterStates[index]['status'] =
              unresolvedChapterDefects.containsKey(index) ? 'review' : 'done';
          chapterStates[index].remove('error');
          emitChapters();
        } on Object catch (error) {
          lastChapterError = error;
          unresolvedChapterDefects[index] = defects;
          chapterStates[index]['defects'] = defects;
          chapterStates[index]['status'] = 'review';
          chapterStates[index]['error'] = sanitizeErrorMessage(error);
          emitChapters();
          progress(
            isEnglishReport
                ? 'Self-healing for Section ${index + 1} failed; keeping the '
                      'original draft.'
                : 'تعذر الإصلاح الذاتي للقسم ${index + 1}؛ سيُحتفظ بالمسودة '
                      'الأصلية.',
          );
        }
      }
    }

    // One last recovery pass before Engine 5: every chapter still marked
    // failed (`!`) gets exactly one more attempt, so a transient provider stall
    // never ships a gap into the final report.
    if (isAcademicHigh && allowRecoveryPass && !stopped) {
      final unrecovered = missingChapterIndexes()
          .where((index) => !recoveredOnce.contains(index))
          .toList();
      if (unrecovered.isNotEmpty) {
        progress(
          isEnglishReport
              ? '♻️ Final recovery pass before Engine 5: '
                    '${unrecovered.length} failed section(s) retried once...'
              : '♻️ جولة الاستكمال الأخيرة قبل المحرك الخامس: إعادة محاولة '
                    '${unrecovered.length} فصلاً فاشلاً مرة واحدة...',
          stationIndex: ResearchStation.writing,
        );
        _health.reset();
        await Future.wait([
          for (final index in unrecovered) runChapter(index, recovery: true),
        ]);
        missing = missingChapterIndexes();
      }
    }

    // Engine 3 — three deterministic quality guards run before assembly and
    // spend no model request: unsupported citations get tagged, duplicated
    // paragraphs become cross-references, and the notation contract is audited.
    ResearchQualityGateReport? qualityGates;
    if (isAcademicHigh && cards.isNotEmpty) {
      progress(
        isEnglishReport
            ? '🛡️ Zero-LLM quality gates: attribution, notation, redundancy...'
            : '🛡️ بوابات الجودة الحتمية بلا أي طلب نموذج: الإسناد والرموز '
                  'والتكرار...',
        stationIndex: ResearchStation.audit,
      );
      final gated = _verification.runGuards(
        chapters: {
          for (var i = 0; i < chapterCount; i++)
            if (drafts[i] != null && drafts[i]!.trim().isNotEmpty)
              i: drafts[i]!,
        },
        cards: cards,
        symbols: modelContract.symbols,
        isEnglish: isEnglishReport,
      );
      for (final entry in gated.chapters.entries) {
        if (drafts[entry.key] == entry.value) continue;
        drafts[entry.key] = entry.value;
        chapterStates[entry.key]['words'] = entry.value
            .trim()
            .split(RegExp(r'\s+'))
            .where((word) => word.isNotEmpty)
            .length;
      }
      qualityGates = gated.report;
      for (final line in gated.report.progressLines(
        isEnglish: isEnglishReport,
      )) {
        progress(line, stationIndex: ResearchStation.audit);
      }
      emitChapters();
    }

    // Engine 5 — Chief-Editor pass: sanitisation, semantic deduplication,
    // TOC/cross-reference synchronisation and the silent claim audit.
    if (isAcademicHigh) {
      final edited = _editor.finalizeChapters(
        chapters: {
          for (var i = 0; i < chapterCount; i++)
            if (drafts[i] != null && drafts[i]!.trim().isNotEmpty)
              i: drafts[i]!,
        },
        isEnglish: isEnglishReport,
      );
      for (final entry in edited.chapters.entries) {
        drafts[entry.key] = entry.value;
      }
      for (final note in edited.notes) {
        progress(note, stationIndex: ResearchStation.audit);
      }
      claimAudit = _editor.auditClaims(
        chapters: edited.chapters,
        dossier: _dossier,
        protocolMetrics: protocolMetrics,
        citationBound: approvedCitationNumbers.length,
        isEnglish: isEnglishReport,
      );
      symbolGuard = _editor.checkSymbols(
        chapters: edited.chapters,
        ir: researchIr,
      );
      progress(
        isEnglishReport
            ? '🧾 Chief-Editor audit: ${claimAudit.summary(isEnglish: true)} '
                  '${symbolGuard.passed ? 'All math variables are declared.' : '${symbolGuard.undefinedSymbols.length} undeclared math variable(s).'}'
            : '🧾 تدقيق رئيس التحرير: ${claimAudit.summary(isEnglish: false)} '
                  '${symbolGuard.passed ? 'كل المتغيرات الرياضية معرَّفة.' : '${symbolGuard.undefinedSymbols.length} متغيرًا رياضيًا بلا تعريف.'}',
        stationIndex: ResearchStation.audit,
      );
      emitChapters();
    }

    // Engine 5 — Executive Summary & Limitations, written deterministically
    // from the finished sections and the executed metrics.
    if (isAcademicHigh) {
      final sectionOne = drafts[0];
      if (sectionOne != null && sectionOne.trim().isNotEmpty) {
        final summary = _verification.buildExecutiveSummary(
          chapters: {
            for (var i = 0; i < chapterCount; i++)
              if (drafts[i] != null && drafts[i]!.trim().isNotEmpty)
                i: drafts[i]!,
          },
          cards: cards,
          isEnglish: isEnglishReport,
          verdicts: hypothesisVerdicts,
          protocolMetrics: protocolMetrics,
          dataSource: engineDataSource,
          lintIssues: engineLintIssues,
        );
        drafts[0] = _verification.ensureExecutiveSummary(
          sectionOne,
          summary,
          isEnglish: isEnglishReport,
        );
        progress(
          isEnglishReport
              ? '📝 Engine 5 — Executive Summary & Limitations written deterministically.'
              : '📝 المحرك الخامس — كُتب الملخص التنفيذي والقيود حتميًا.',
          stationIndex: ResearchStation.audit,
        );
      }
      final lastIndex = chapterCount - 1;
      final lastDraft = drafts[lastIndex];
      if (lastDraft != null && lastDraft.trim().isNotEmpty) {
        var finalSection = _verification.ensureLimitations(
          lastDraft,
          isEnglish: isEnglishReport,
          verdicts: hypothesisVerdicts,
        );
        drafts[lastIndex] = _verification.ensureFutureWork(
          finalSection,
          isEnglish: isEnglishReport,
        );
      }
      // Episodic lessons memory: Engine 5 distils this run's audit into compact
      // lessons that the next run replays into Engines 2 and 3.
      final codeSectionIndex = chapterCount >= 11 ? 9 : 5;
      final codeText =
          (codeSectionIndex < chapterCount ? drafts[codeSectionIndex] : null) ??
          '';
      final derivedLessons = ResearchLessons.derive(
        isEnglish: isEnglishReport,
        undefinedSymbols:
            qualityGates?.notation.undefinedSymbols ?? const <String>[],
        unsupportedCitations: qualityGates?.attribution.weak ?? 0,
        offDomainDiscarded: package?.discardedSources ?? 0,
        missingObserved:
            codeText.trim().isNotEmpty && !codeText.contains('observed='),
        missingSeed: codeText.trim().isNotEmpty && !codeText.contains('SEED'),
        latexIssues: latexIssueCount,
        criticObjections: criticObjections,
      );
      final perRunLessons = <String>[
        ..._editor.lessonsFromAudit(
          isEnglish: isEnglishReport,
          claimAudit: claimAudit,
          symbolGuard: symbolGuard,
          verdicts: hypothesisVerdicts,
          lintIssues: engineLintIssues,
          latexIssues: latexIssueCount,
        ),
        ...derivedLessons,
      ].take(VerificationEditorService.maxLessonsPerRun).toList();
      if (perRunLessons.isNotEmpty) {
        lessons = await _editor.rememberLessons(
          perRunLessons,
          existing: lessons,
        );
        progress(
          isEnglishReport
              ? '🧠 Episodic memory updated: ${perRunLessons.length} new lesson(s); ${lessons.lessons.length} kept for the next run.'
              : '🧠 حُدّثت الذاكرة العرضية: ${perRunLessons.length} درسًا جديدًا؛ '
                    '${lessons.lessons.length} محفوظًا للجولة القادمة.',
          stationIndex: ResearchStation.audit,
        );
      }

      await saveEngine(
        AcademicEngine.verification,
        sections: {
          for (var i = 0; i < chapterCount; i++)
            if (drafts[i] != null && drafts[i]!.trim().isNotEmpty)
              i: drafts[i]!,
        },
      );
    }

    final completedDrafts = <String>[
      for (var i = 0; i < chapterCount; i++)
        if (drafts[i] != null && drafts[i]!.trim().isNotEmpty) drafts[i]!,
    ];
    if (completedDrafts.isEmpty) {
      throw StateError(
        lastChapterError != null
            ? 'تعذر الاتصال بمزودي وضع البحوث: ${sanitizeErrorMessage(lastChapterError!)}'
            : 'تعذر توليد أي فصل من فصول البحث.',
      );
    }

    progress(
      '🧐 المراجعة العلمية وربط الفصول وحذف التكرار...',
      stationIndex: ResearchStation.audit,
    );
    final outcome = _reviewer.assemble(
      topic: prompt,
      plan: working.plan,
      drafts: completedDrafts,
      cards: cards,
    );
    for (final note in outcome.notes) {
      progress(note, stationIndex: ResearchStation.audit);
    }
    progress(
      '📚 توليد قائمة المصادر والمراجع الموثقة برمجيًا...',
      stationIndex: ResearchStation.audit,
    );
    final resolvedSources = _sourcesFromCards(cards);
    final drawer = ResearchEvidenceDrawer(cards);
    var text = outcome.text;
    Map<String, dynamic>? integrity;
    if (isAcademicHigh && evidenceMatrix != null) {
      progress(
        isEnglishReport
            ? 'Peer-Review & Integrity Audit (math, methods, code, citations)...'
            : '🔬 التحكيم العلمي وتدقيق النزاهة والمراجع...',
        stationIndex: ResearchStation.audit,
      );
      final chapterFailures = [
        for (final entry in unresolvedChapterDefects.entries)
          isEnglishReport
              ? 'Section ${entry.key + 1} — ${entry.value.join('; ')}.'
              : 'القسم ${entry.key + 1} — ${entry.value.join('؛ ')}.',
      ];
      final audit = const ResearchIntegrityAuditor().audit(
        text: text,
        drafts: completedDrafts,
        sourceCount: cards.length,
        matrix: evidenceMatrix,
        isEnglish: isEnglishReport,
        chapterFailures: chapterFailures,
        pyodideExecuted: engineFourExecuted,
      );
      audit.notes.forEach(progress);
      // Section 12 is a run diagnostic, not part of the paper: the institutional
      // report ends at Section 11 and the audit table stays in the metadata.
      text = audit.text.trimRight();
      integrity = {
        'researchIntegrityPassed': audit.passed,
        'researchIntegrityFailures': audit.failures,
        'researchIntegrityWarnings': audit.warnings,
      };
    }
    // F6 — deterministic semantic citation audit on the finished chapters: a
    // marker whose reference shares almost nothing with the carrying sentence is
    // removed, and both directions of the mismatch are recorded.
    var citationAudit = CitationAuditReport.empty;
    if (isAcademicHigh && cards.isNotEmpty) {
      final citation = const SemanticCitationAuditor().audit(
        text,
        topic: prompt,
        references: [
          for (final card in cards)
            CitationReference(
              number: card.number,
              title: card.title,
              venue: card.venue ?? '',
              snippet: card.excerpt ?? card.abstractText ?? '',
              author: card.authors.isEmpty ? '' : card.authors.first,
              year: card.year,
            ),
        ],
      );
      text = citation.text;
      citationAudit = citation.report;
      if (citationAudit.citationsChecked > 0) {
        progress(citationAudit.summary(isEnglish: isEnglishReport));
      }
      if (!citationAudit.isClean) {
        integrity = {...?integrity, 'citationAudit': citationAudit.toJson()};
      }
    }
    // Strip any model-written bibliography BEFORE the deterministic appendices
    // are appended: a stray "## References" heading used to delete everything
    // after it, including Appendices A–B.
    text = drawer.stripReferences(text);
    text = _sanitizeReferences(text, resolvedSources);
    // F7 — reconcile the three source counts: Appendix B lists the harvest, the
    // bibliography lists exactly the cited accepted entries, numbered 1..k. An
    // assembly that cannot be reconciled is refused.
    final acceptedNumbers = {for (final card in cards) card.number};
    // A reference the citation gate refused never enters the bibliography: its
    // markers are gone from the prose, so it is counted as uncited (G1).
    final rejectedNumbers = {
      for (final hit in citationAudit.unsupported) hit.reference,
    };
    final citedNumbers = ResearchEvidenceDrawer.citedNumbersIn(
      text,
    ).where(acceptedNumbers.contains).where(
      (number) => !rejectedNumbers.contains(number),
    ).toSet();
    final bibliographyNumbers = citedNumbers.isEmpty
        ? acceptedNumbers
        : citedNumbers;
    final reconciliation = SourceReconciliation.from(
      harvested: [
        cards.length,
        working.protocolStats?.rawRecords ?? 0,
        working.protocolStats?.deduplicatedRecords ?? 0,
      ].reduce((current, next) => current > next ? current : next),
      accepted: cards.length,
      citedNumbers: bibliographyNumbers,
    );
    if (!reconciliation.isConsistent) {
      throw SourceReconciliationException(
        reconciliation.failure(isEnglish: isEnglishReport),
      );
    }
    integrity = {
      ...?integrity,
      'sourceReconciliation': reconciliation.toJson(),
    };
    var appendixText = '';
    if (isAcademicHigh) {
      appendixText = const AcademicHighAppendix().build(
        topic: prompt,
        cards: cards,
        queries: working.queries,
        isEnglish: isEnglishReport,
        protocolStats: working.protocolStats,
        reconciliation: reconciliation,
      );
      text = '${text.trimRight()}\n\n---\n\n$appendixText';
    }
    // F8 — claim / evidence ledger: every claim sentence must bind to a verified
    // citation, to an executed measurement or to an appendix table. An unbound
    // numeric claim gets one deterministic marker and is recorded.
    final ledger = const ClaimEvidenceLedger().audit(
      text,
      isEnglish: isEnglishReport,
      theoretical: certificate.level == EvidenceLevel.theoretical,
      // G3 — a claim is bound to literature only through a citation that passed
      // both the topic gate and the support score, recomputed after the pass.
      verifiedCitations: citationAudit.survivingNumbers.toSet(),
      rejectedCitations: rejectedNumbers,
      runtimeNumbers: ClaimEvidenceLedger.payloadNumbers(protocolMetrics),
      appendixText: appendixText,
    );
    text = ledger.text;
    claimLedger = ledger.report;
    if (claimLedger.entries.isNotEmpty) {
      progress(claimLedger.summary(isEnglish: isEnglishReport));
    }
    integrity = {...integrity, 'claimLedger': claimLedger.toJson()};
    for (final failure in claimLedger.failures.take(12)) {
      AppLog.info('claims', failure.describe());
    }
    // Pinned bibliography: always the very last section, after the appendices.
    text = drawer.appendReferences(
      text,
      stripExisting: false,
      onlyNumbers: bibliographyNumbers,
    );
    // F3 — DOI existence verification. Only cited DOIs are queried, the pass is
    // fail-open (a timeout keeps the reference) and a 404 drops the entry and
    // remaps the in-text citations into a contiguous 1..k bibliography.
    var doiAudit = DoiAuditReport.empty;
    if (hasDoiReference(text)) {
      final pruned = await pruneUnresolvableDoiReferences(
        text,
        isEnglish: isEnglishReport,
      );
      text = pruned.text;
      doiAudit = pruned.report;
      if (doiAudit.checked > 0) {
        progress(doiAudit.summary(isEnglish: isEnglishReport));
      }
      if (doiAudit.dropped.isNotEmpty) {
        integrity = {...integrity, 'doiAudit': doiAudit.toJson()};
      }
    }
    // G5/G6 — the executive summary must match the bibliography that was just
    // pinned: the three real counts, the evidence level and, when the base is
    // short, the limited-base sentence. An uncited entry leaves the list.
    final citedCount = bibliographyNumbers.length - doiAudit.dropped.length;
    final consistency = ReportConsistencyGate.apply(
      text,
      sections: chapterCount,
      accepted: cards.length,
      cited: citedCount < 0 ? 0 : citedCount,
      level: certificate.level,
      isEnglish: isEnglishReport,
      citedNumbers: citedNumbers,
    );
    text = consistency.text;
    final consistencyReport = consistency.report;
    if (consistencyReport.violations.isNotEmpty) {
      progress(consistencyReport.summary(isEnglish: isEnglishReport));
      for (final violation in consistencyReport.violations) {
        AppLog.info('consistency', violation);
      }
    }
    integrity = {...integrity, 'reportConsistency': consistencyReport.toJson()};

    // G7 — register the verified set and the six counts of this report, so the
    // export can print the integrity status page from the same numbers. The
    // export itself is never refused.
    ScientificIntegrityGate.registerReport(
      IntegrityContext(
        armed: true,
        isEnglish: isEnglishReport,
        topic: prompt,
        level: certificate.level.label,
        levelArabic: certificate.level.arabicLabel,
        reasonCode: certificate.reasonCode?.code,
        theoretical: certificate.level == EvidenceLevel.theoretical,
        harvested: reconciliation.harvested,
        accepted: reconciliation.accepted,
        cited: consistencyReport.cited,
        offTopicNumbers: [
          for (final number in {
            for (final hit in citationAudit.offTopic) hit.reference,
          })
            number,
        ]..sort(),
        weakSupportNumbers: [
          for (final number in {
            for (final hit in citationAudit.weakSupport) hit.reference,
          })
            number,
        ]..sort(),
        unboundClaims: claimLedger.unboundNumeric,
        brokenSentences: citationAudit.repairedSentences,
        runtimeNumbers: ClaimEvidenceLedger.payloadNumbers(
          protocolMetrics,
        ).toList(),
      ),
    );

    // Station 4 — the zero-LLM deterministic compiler runs last, after writing
    // and right before export: it repairs citation markers, unifies the section
    // numbering/TOC/appendix labels and cleans any LaTeX residue.
    if (isAcademicHigh) {
      final compiled = const DeterministicResearchCompiler().compileDocument(
        document: text,
        chapterCount: chapterCount,
        isEnglish: isEnglishReport,
        allowedCitations: approvedCitationNumbers,
      );
      text = compiled.text;
      for (final repair in compiled.repairs) {
        progress(repair, stationIndex: ResearchStation.audit);
      }
      progress(
        isEnglishReport
            ? '🧽 Station 4 — deterministic compiler finished '
                  '(${compiled.repairs.length} repair group(s)).'
            : '🧽 المحطة 4 — الحارس الحتمي أنهى التصحيح '
                  '(${compiled.repairs.length} مجموعة إصلاح).',
        stationIndex: ResearchStation.audit,
      );
    }
    // Publication gate: whatever path produced the text, the exported paper
    // carries no internal audit appendix and no AI/pipeline self-reference.
    text = _editor.sanitizeForPublication(text, isEnglish: isEnglishReport);
    final recovery = missing.isEmpty
        ? null
        : ResearchRecoveryState(
            missingChapters: [for (final index in missing) index + 1],
            completedChapters: {
              for (var i = 0; i < chapterCount; i++)
                if (drafts[i] != null && drafts[i]!.trim().isNotEmpty)
                  i + 1: drafts[i]!,
            },
            lockedPlan: plan,
            lockedSources: resolvedSources,
          );
    if (recovery != null) {
      progress(
        isEnglishReport
            ? 'Sections ${recovery.missingChapters.join(', ')} are still incomplete — resume them without regenerating the finished sections.'
            : '⚠️ لم تكتمل الفصول ${recovery.missingChapters.join('، ')} — يمكنك استكمالها دون إعادة توليد الفصول المكتملة.',
      );
    }
    return ResearchResult(
      text: text,
      sources: resolvedSources,
      verified: _hasWebSources(resolvedSources),
      provider: 'parallel-writers',
      package: working,
      log: log,
      recovery: recovery,
      integrity: integrity,
      certificate: certificate,
    );
  }

  /// True resume: regenerates only the missing chapters, keeps every already
  /// completed chapter verbatim, then re-merges in strict 1..N order so the
  /// caller can rebuild the integrity report and the PDF/Word export.
  ///
  /// [completedChapters] and [missingChapters] use 1-based chapter numbers.
  Future<ResearchResult> resumeMissingChapters({
    required String prompt,
    required String plan,
    required ResearchPath path,
    required ResearchDepth depth,
    required ResearchKeys keys,
    required List<ResearchSource> lockedSources,
    required Map<int, String> completedChapters,
    required List<int> missingChapters,
    String? evidence,
    List<ResearchEvidenceCard> evidenceCards = const [],
    ResearchPackage? package,
    void Function(String stage)? onProgress,
    void Function(List<Map<String, dynamic>> chapters)? onChaptersUpdate,
    void Function(ResearchTraceEvent event)? onTrace,
    ResearchCancellation? cancellation,
    String? runId,
    Set<int>? onlyChapterIndices,
  }) async {
    final missing = <int>{
      if (onlyChapterIndices != null) ...onlyChapterIndices,
      if (onlyChapterIndices == null)
        for (final chapter in missingChapters)
          if (chapter > 0) chapter - 1,
    };
    if (missing.isEmpty) {
      throw StateError('لا توجد فصول ناقصة لاستكمالها.');
    }
    final existing = <int, String>{
      for (final entry in completedChapters.entries)
        if (entry.key > 0 && entry.value.trim().isNotEmpty)
          entry.key - 1: entry.value,
    };
    return executePlan(
      prompt: prompt,
      plan: plan,
      path: path,
      depth: depth,
      keys: keys,
      sources: lockedSources,
      evidence: evidence,
      evidenceCards: evidenceCards,
      package: package,
      existingDrafts: existing,
      onlyChapterIndices: missing,
      runId: runId,
      onProgress: onProgress,
      onChaptersUpdate: onChaptersUpdate,
      onTrace: onTrace,
      cancellation: cancellation,
    );
  }

  /// Jaccard overlap of 5-word shingles, used to stop a chapter from
  /// re-emitting an earlier chapter under a different heading.
  /// Clips the harvest digest to the chapter prompt budget without cutting a
  /// word in half.
  static String _clipDossier(String text, {int limit = 7000}) {
    final trimmed = text.trim();
    if (trimmed.length <= limit) return trimmed;
    final cut = trimmed.lastIndexOf(' ', limit);
    return '${trimmed.substring(0, cut > limit ~/ 2 ? cut : limit).trimRight()}…';
  }

  static double sectionSimilarity(String a, String b) {
    Set<String> shingles(String text) {
      final words = text
          .toLowerCase()
          .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
          .split(RegExp(r'\s+'))
          .where((word) => word.isNotEmpty)
          .toList(growable: false);
      return {
        for (var i = 0; i + 5 <= words.length; i++)
          words.sublist(i, i + 5).join(' '),
      };
    }

    final left = shingles(a);
    final right = shingles(b);
    if (left.isEmpty || right.isEmpty) return 0;
    final overlap = left.intersection(right).length;
    return overlap / math.min(left.length, right.length);
  }

  /// Deterministic pre-export defect scan. Run right before the report is
  /// assembled and exported so a single regeneration can repair any chapter the
  /// validator rejects (equation↔code, state-space matrix, placeholders, or
  /// citations outside the verified bibliography).
  static List<String> detectPreExportDefects({
    required int chapterIndex,
    required String chapterText,
    required String sectionTwo,
    required String sectionThree,
    int citationBound = 0,
    bool isEnglish = false,
    bool requireArtifact = false,
    int minWords = 0,
    int minCitations = 0,
    int chapterCount = 0,
  }) {
    final trimmed = chapterText.trim();
    if (trimmed.isEmpty) return const ['chapter is empty'];
    final defects = <String>[];
    const validator = AcademicIntegrityValidator();
    defects.addAll(
      validator.auditLanguagePurity(trimmed, expectEnglish: isEnglish),
    );
    defects.addAll(validator.auditTypography(trimmed));
    if (requireArtifact) {
      defects.addAll(validator.auditArtifactPresence(trimmed));
    }
    if (minWords > 0) {
      final words = trimmed
          .split(RegExp(r'\s+'))
          .where((word) => word.isNotEmpty)
          .length;
      if (words < minWords) {
        defects.add('chapter has $words words; the minimum is $minWords');
      }
    }
    final isCodeSection = chapterCount > 0
        ? chapterIndex == (chapterCount >= 11 ? 9 : 5)
        : (chapterIndex == 5 || chapterIndex == 9);
    if (isCodeSection) {
      defects.addAll(
        validator
            .auditEquationCode(
              sectionTwo: sectionTwo,
              sectionThree: sectionThree,
              sectionSix: chapterText,
            )
            .issues,
      );
      final notation = validator.auditNotationConsistency(
        sectionTwo: sectionTwo,
        sectionSix: chapterText,
      );
      if (!notation.passed) {
        defects.addAll(notation.issues.map((issue) => 'notation↔code: $issue'));
      }
      defects.addAll(validator.auditPythonQuality(chapterText));
    }
    if (RegExp(
      r'\b(?:TBD|TODO|FIXME)\b|\[\[\s*(?:citation|ref|source|مصدر)',
      caseSensitive: false,
    ).hasMatch(trimmed)) {
      defects.add(
        'chapter still contains unresolved placeholders (TBD/TODO/[[citation]])',
      );
    }
    if (citationBound > 0) {
      final prose = trimmed.replaceAll(RegExp(r'```[\s\S]*?```'), ' ');
      for (final match in RegExp(r'\[(\d+)\](?!\()').allMatches(prose)) {
        final value = int.tryParse(match.group(1)!);
        if (value == null || (value >= 1900 && value <= 2100)) continue;
        if (value < 1 || value > citationBound) {
          defects.add(
            'citation [${match.group(1)}] is outside the verified '
            'bibliography [1]..[$citationBound]',
          );
          break;
        }
      }
      if (minCitations > 0) {
        final distinct = AcademicIntegrityValidator.distinctCitations(
          prose,
          citationBound,
        ).length;
        if (distinct < minCitations) {
          defects.add(
            'chapter cites $distinct distinct source(s); the minimum is '
            '$minCitations',
          );
        }
      }
    }
    return defects;
  }

  /// Word floor per chapter: 350 words normally, 500 for the methodology and
  /// results chapters. The previous 857-word floor was unreachable under the
  /// provider timeouts and produced truncated chapters.
  static int minWordsForChapter({
    required int chapterIndex,
    required int chapterCount,
    required int perChapterMin,
  }) {
    final isCoreChapter = chapterIndex >= 1 && chapterIndex <= chapterCount - 2;
    return isCoreChapter ? 500 : 350;
  }

  /// Citation density the three-engine pipeline demands per chapter. Three
  /// distinct sources is the floor of every analytical chapter — the discussion
  /// chapter (9 of 11) included — so a chapter clears the gate with no warning
  /// even when the bibliography is small.
  static int minCitationsForPipelineChapter({
    required int chapterIndex,
    required int chapterCount,
    required int availableSources,
  }) {
    if (availableSources <= 0) return 0;
    if (chapterIndex == 0) return math.min(2, availableSources);
    if (chapterIndex == chapterCount - 1) return 0;
    final perChapter = (availableSources / math.max(1, chapterCount - 1))
        .ceil();
    return math.min(availableSources, math.max(3, math.min(perChapter, 6)));
  }

  /// Citation floor per chapter: 2 distinct sources for the introduction and
  /// the conclusion, 3 elsewhere, capped by the verified bibliography size.
  static int minCitationsForChapter({
    required int chapterIndex,
    required int chapterCount,
    required int availableSources,
  }) {
    if (availableSources <= 0) return 0;
    final isEdgeChapter = chapterIndex == 0 || chapterIndex >= chapterCount - 1;
    return math.min(isEdgeChapter ? 2 : 3, availableSources);
  }

  /// "استكمال البحث لسد النواقص": reruns the adaptive researcher with new
  /// queries derived from the gaps, adds the new cards to the drawer and
  /// refreshes the plan/evidence package.
  Future<ResearchResult> extendEvidence({
    required String prompt,
    required ResearchPath path,
    required ResearchDepth depth,
    required ResearchKeys keys,
    required ResearchPackage package,
    List<ChatAttachment> attachments = const [],
    void Function(String stage)? onProgress,
  }) async {
    _ensureKeys(keys);
    _beginRun();
    final log = <String>[];
    void progress(String stage) {
      log.add(stage);
      onProgress?.call(stage);
    }

    progress('🧭 استكمال البحث لسد النواقص...');
    final profile = await _normalizeTopic(prompt, keys, onProgress: progress);
    final expansion = await _adaptiveResearcher.expand(
      topic: profile.subject,
      package: package,
      tavilyKeys: keys.tavily,
      googleKeys: keys.google,
      topicProfile: profile,
      extraCards: depth == ResearchDepth.high
          ? 10
          : depth == ResearchDepth.medium
          ? 6
          : 4,
      attachments: attachments,
      includeTavily: keys.tavily.isNotEmpty,
      includeOpenAlex: path == ResearchPath.academic,
      includeGoogle: keys.google.isNotEmpty,
      strictAcademic:
          path == ResearchPath.academic && depth == ResearchDepth.high,
      onProgress: progress,
    );
    if (expansion.cards.length <= package.cards.length) {
      final reason = expansion.errors.isEmpty
          ? 'لم تُضف بطاقات جديدة.'
          : 'تعذر جلب أدلة جديدة: ${expansion.errors.take(2).join('؛ ')}';
      throw StateError(reason);
    }
    final targetCards = expansion.cards.length;
    final assessment = _evaluator.assess(
      cards: expansion.cards,
      questions: package.plan.questions,
      targetCards: targetCards,
      academic: path == ResearchPath.academic,
    );
    var updated = package.copyWith(
      cards: expansion.cards,
      gaps: assessment.gaps,
      conflicts: assessment.conflicts,
      round: package.round + 1,
      queries: [...package.queries, ...expansion.queries],
      errors: expansion.errors,
    );
    updated = updated.copyWith(
      plan: updated.plan.copyWith(chapters: updated.assignCards()),
    );
    progress(
      '✅ أضيفت ${expansion.cards.length - package.cards.length} بطاقة جديدة.',
    );
    final sources = _sourcesFromCards(updated.cards);
    return ResearchResult(
      text: updated.plan.toMarkdown(
        includeFocus: path == ResearchPath.academic,
      ),
      sources: sources,
      verified: _hasWebSources(sources),
      provider: 'adaptive-researcher',
      package: updated,
      log: log,
    );
  }

  /// Injects the active engine's deterministic rules into the section prompt.
  String _enginePromptSuffix(int index, int total, bool isEnglish) {
    final codeIndex = total >= 11 ? 9 : 5;
    if (index <= 1) {
      return _foundations.promptSuffix(
        chapterIndex: index,
        isEnglish: isEnglish,
      );
    }
    if (index <= 5) {
      return _mathematics.promptSuffix(isEnglish: isEnglish);
    }
    if (index >= 6 && index <= codeIndex) {
      return _experiments.promptSuffix(isEnglish: isEnglish);
    }
    return '';
  }

  Future<String> _writeChapter({
    required String topic,
    required ResearchChapter chapter,
    required List<ResearchEvidenceCard> cards,
    required ResearchKeys keys,
    required int index,
    required int total,
    required ResearchPath path,
    required ResearchDepth depth,
    required CurriculumMatch? match,
    required int minWords,
    required int maxWords,
    required List<String> planTitles,
    String notationContract = '',
    String evidenceMatrix = '',
    String fullTextDossier = '',
    int minCitations = 0,
    CanonicalEquationContract canonicalContract =
        CanonicalEquationContract.empty,
    String structuralEquation = '',
    ModelContract modelContract = ModelContract.empty,
    List<int> allowedCitations = const [],
    String? pythonSkeleton,
    String? revisionFeedback,
    String episodicLessons = '',
    String knowledgeGraphBlock = '',
    String irBlock = '',
    String mathFormalismBlock = '',
    ResearchProvider? preferredProviderOverride,
    Duration? timeout,
    int maxProviderAttempts = 3,
    void Function(String stage)? onStage,
    void Function(String key)? onProviderUsed,
  }) async {
    final hasCards = cards.isNotEmpty;
    final evidenceBlock = hasCards
        ? 'بطاقات الأدلة المخصصة لهذا الفصل (استشهد بأرقامها فقط):\n'
              '${ResearchEvidenceDrawer(cards).evidence}'
        : 'لا توجد بطاقات أدلة لهذا الفصل؛ اكتب دون اختراع مصادر أو أرقام.';
    final otherTitles = planTitles
        .where((title) => title != chapter.title)
        .map((title) => '- $title')
        .join('\n');
    final isEnglish = detectReportLanguage(topic) == 'en';
    final effectiveMatch = path == ResearchPath.school ? match : null;
    final isAcademic = path == ResearchPath.academic;
    final isAcademicHigh = isAcademic && depth == ResearchDepth.high;
    final codeIndex = total >= 11 ? 9 : 5;
    final roleMandate = isAcademic
        ? (isAcademicHigh
              ? _academicHighChapterMandate(index, total, isEnglish)
              : _academicTierChapterMandate(index, depth, isEnglish))
        : '';
    final user = [
      if (isEnglish)
        'LANGUAGE REQUIREMENT: Write the ENTIRE chapter (heading, prose, analysis, tables, and captions) in formal, publication-grade English. Do NOT output Arabic text, and do not switch into full Arabic sentences inside English paragraphs.'
      else
        'اكتب الفصل كاملًا باللغة العربية الفصحى الأكاديمية الرصينة، ولا تخلط جملًا إنجليزية كاملة داخل الفقرات العربية (يُسمح فقط بالمصطلحات والأسماء والرموز الأجنبية).',
      if (isAcademic)
        isEnglish
            ? 'ANTI-FLUFF & CITATION DISCIPLINE:\n'
                  '- Strictly BAN motivational/generic openers (e.g., "In today\'s rapidly evolving world...", "This plays a crucial role..."). Start directly with dense technical substance.\n'
                  '- Actively cross-cite and contrast multiple retrieved sources [N] directly (e.g., "Whereas [2] assumes..., [6] demonstrates...").\n'
                  '- Include at least ONE structured analytical artifact: a Markdown comparison table, a readable Unicode/ASCII mathematical derivation (no raw \$\$), or a step-by-step algorithmic pseudocode block.\n'
                  '- Do NOT repeat background definitions assigned to earlier chapters.'
            : 'ضوابط الكتابة الأكاديمية المعمقة:\n'
                  '- يُحظر تمامًا البدء بجمل إنشائية عامة أو حشو (مثل: في ظل التطور المتسارع...). ابدأ مباشرة بالمضمون العلمي الدقيق.\n'
                  '- قارن بين المصادر الموثقة [N] بشكل تحليلي مباشر (مثل: بينما يفترض [2]... يُثبت [6]...).\n'
                  '- أدرج أداة تحليلية واحدة على الأقل داخل الفصل: جدول مقارنة Markdown، أو اشتقاق رياضي واضح دون علامات \$\$، أو خطوات خوارزمية منظمة.\n'
                  '- لا تكرر التعريفات الأساسية المخصصة للفصول السابقة.',
      if (isAcademicHigh && notationContract.trim().isNotEmpty)
        isEnglish
            ? 'UNIFIED NOTATION & TERMINOLOGY CONTRACT (MUST FOLLOW EXACTLY):\n$notationContract'
            : 'ميثاق الرموز والمصطلحات الموحّد (التزم به حرفيًا في كامل الفصل):\n$notationContract',
      if (isAcademicHigh && modelContract.isUsable)
        modelContract.toPromptBlock(chapter: index + 1, isEnglish: isEnglish),
      if (isAcademicHigh &&
          allowedCitations.isNotEmpty &&
          !modelContract.isUsable)
        isEnglish
            ? 'ALLOWED CITATION IDS FOR THIS SECTION ONLY: '
                  '${allowedCitations.map((id) => '[$id]').join(', ')}'
            : 'أرقام المراجع المسموحة لهذا الفصل فقط: '
                  '${allowedCitations.map((id) => '[$id]').join('، ')}',
      if (isAcademicHigh && evidenceMatrix.trim().isNotEmpty)
        isEnglish
            ? 'EVIDENCE & VERIFICATION MATRIX (map claims to these exact [k] only):\n$evidenceMatrix'
            : 'مصفوفة الأدلة والتحقق (اربط الادعاءات بهذه الأرقام [k] فقط):\n$evidenceMatrix',
      if (isAcademic && fullTextDossier.trim().isNotEmpty)
        isEnglish
            ? 'HARVESTED FULL-TEXT EVIDENCE — locally ranked paragraphs from ar5iv, Europe PMC, CORE, DOAJ, OpenAlex, Semantic Scholar, CrossRef, World Bank, Open-Meteo and Wikipedia/Wikidata/OpenLibrary, plus the user PDFs. Quote these values verbatim and name the harvest source ([H#]) inline; never invent a number that is absent here.\n$fullTextDossier'
            : 'أدلة النصوص الكاملة المحصودة — فقرات مرتّبة محليًا من ar5iv وEurope PMC وCORE وDOAJ وOpenAlex وSemantic Scholar وCrossRef وWorld Bank وOpen-Meteo وWikipedia/Wikidata/OpenLibrary، ومن ملفات المستخدم. اقتبس هذه القيم حرفيًا واذكر مصدر الحصاد ([H#]) داخل النص، ولا تختلق رقمًا غير موجود هنا.\n$fullTextDossier',
      if (isAcademicHigh && index >= 2)
        (index == 2 || index == 4 || index == codeIndex)
            ? canonicalContract.toPromptBlock(isEnglish: isEnglish)
            : canonicalContract.toStructureLock(isEnglish: isEnglish),
      if (isAcademicHigh)
        isEnglish
            ? 'CITATION & ANTI-FABRICATION LOCK:\n'
                  '- Cite ONLY the verified bibliography numbers [1]..[${cards.length}]. Never cite any author/year or [k] outside this range.\n'
                  '- Never present simulated or invented numbers as executed results. Any empirical figure must be quoted verbatim from a verified source [k] with its dataset attribution.\n'
                  '- Any new experiment must be framed explicitly as a formal protocol (data, priors, seed, metrics), not as a completed empirical result.\n'
                  '- Use numbered mathematical statements (Proposition 1, Lemma 1, Theorem 1) with explicit assumptions, dimensional checks, and step-by-step proof sketches; never assert an unproven theorem without stating its regularity conditions.\n'
                  '- Enforce statistical validation: justify model assumptions, identifiability, priors, interval calibration, and proper scoring rules (CRPS, ELPD-LOO, MASE, R̂, ESS) where relevant.'
            : 'قفل الاستشهاد ومنع التلفيق:\n'
                  '- استشهد فقط بأرقام المراجع الموثقة [1]..[${cards.length}]، ويُحظر ذكر أي مؤلف/سنة أو [k] خارج هذا النطاق.\n'
                  '- يُحظر تقديم أرقام محاكاة أو نتائج مختلقة كأنها منفذة. أي رقم تجريبي يجب نقله حرفيًا من مصدر موثق [k] مع نسبة البيانات.\n'
                  '- أي تجربة جديدة تُصاغ صراحة كبروتوكول رسمي (بيانات، توزيعات قبلية، بذرة عشوائية، مقاييس) لا كنتيجة تجريبية منتهية.\n'
                  '- استخدم عبارات رياضية مرقّمة (Proposition 1، Lemma 1، Theorem 1) مع افتراضات صريحة وفحوص أبعاد ومسودات برهان خطوة بخطوة، ولا تدّعِ مبرهنة غير مثبتة دون ذكر شروط الانتظام.\n'
                  '- فرض التحقق الإحصائي: برّر افتراضات النموذج وقابلية التحديد والتوزيعات القبلية ومعايرة الفترات وقواعد التسجيل السليمة (CRPS، ELPD-LOO، MASE، R̂، ESS) حيث يلزم.',
      if (isAcademicHigh && minCitations > 0)
        isEnglish
            ? 'MINIMUM CITATION DENSITY: include at least $minCitations distinct verified citations [k] in this chapter.'
            : 'الحد الأدنى لكثافة الاستشهاد: أدرج $minCitations استشهادًا موثقًا مختلفًا على الأقل [k] داخل هذا الفصل.',
      if (isAcademicHigh && (index == 6 || index == 7 || index == 8))
        isEnglish
            ? 'STATISTICAL VALIDITY GATE: for every metric, state its estimator, uncertainty interval, and assumptions; distinguish in-sample from out-of-sample evaluation; report R̂, ESS, and posterior predictive checks for any Bayesian fit; never compare models on a single point estimate without a proper scoring rule.'
            : 'بوابة الصلاحية الإحصائية: لكل مقياس، اذكر مقدّره وفترة عدم اليقين وافتراضاته، وميّز التقييم داخل العينة عن خارجه، وأبلغ عن R̂ وESS وفحوص التنبؤ اللاحق لأي ملاءمة بايزية، ولا تقارن النماذج بتقدير نقطي واحد دون قاعدة تسجيل سليمة.',
      if (isAcademicHigh && index >= 5 && index <= 9)
        _antiFabricationProtocol(isEnglish),
      if (isAcademicHigh && index == codeIndex)
        _equationCodeLock(structuralEquation, isEnglish),
      if (isAcademicHigh && index == codeIndex && pythonSkeleton != null)
        isEnglish
            ? 'PRE-BUILT PYTHON SKELETON — COMPLETE IT, DO NOT RESTRUCTURE IT:\n'
                  'Start the section with this fenced block and keep every '
                  'declared name (SEED = 42, F_mat, Q_cov, R_mat, sigma_e, '
                  'step, and pytensor.scan called inside pm.Model()). Fill in '
                  'only the model mathematics that the contract requires.\n\n'
                  '$pythonSkeleton'
            : 'هيكل Python جاهز — أكمله ولا تُعد هيكلته:\n'
                  'ابدأ الفصل بهذه الكتلة المسوّرة مع الحفاظ على كل اسم معرّف '
                  '(SEED = 42 و F_mat و Q_cov و R_mat و sigma_e و step '
                  'و pytensor.scan المستدعاة داخل pm.Model()). املأ فقط منطق '
                  'النموذج الرياضي المطلوب في العقد.\n\n'
                  '$pythonSkeleton',
      if (isAcademicHigh &&
          revisionFeedback != null &&
          revisionFeedback.trim().isNotEmpty)
        isEnglish
            ? 'DETERMINISTIC INTEGRITY FAILURE FROM THE PREVIOUS ATTEMPT — FIX IT:\n$revisionFeedback\nRegenerate the section and correct every listed violation.'
            : 'فشل تدقيق النزاهة الحتمي في المحاولة السابقة — أصلحه:\n$revisionFeedback\nأعد توليد الفصل وصحّح كل مخالفة مذكورة.',
      if (isAcademicHigh && index == codeIndex)
        isEnglish
            ? 'OUTPUT FORMAT (MANDATORY): put the ENTIRE Python/PyMC script in ONE fenced code block. It must open with ```python on its own line and close with ``` on its own line. Never emit raw `#` comment lines outside the fence and never split the script across several fences.'
            : 'صيغة الإخراج (إلزامية): ضع سكربت Python/PyMC بالكامل داخل كتلة شيفرة واحدة، تُفتح بـ ```python في سطر مستقل وتُغلق بـ ``` في سطر مستقل. يُمنع إخراج أسطر تعليق `#` خارج السور، ويُمنع تقسيم السكربت على عدة كتل.',
      if (episodicLessons.trim().isNotEmpty &&
          index >= 1 &&
          index <= (total >= 11 ? 9 : 5))
        episodicLessons,
      if (knowledgeGraphBlock.trim().isNotEmpty && index == 1)
        knowledgeGraphBlock,
      if (irBlock.trim().isNotEmpty) irBlock,
      if (mathFormalismBlock.trim().isNotEmpty) mathFormalismBlock,
      if (roleMandate.isNotEmpty) roleMandate,
      if (isAcademicHigh) _enginePromptSuffix(index, total, isEnglish),
      'الموضوع العام للبحث: $topic',
      'هذا هو الفصل ${index + 1} من $total.',
      'عنوان الفصل: ${chapter.title}',
      if (chapter.focus.trim().isNotEmpty)
        'تركيز الفصل: ${chapter.focus.trim()}',
      if (otherTitles.isNotEmpty)
        'عناوين بقية الفصول (للتكامل فقط، لا تكرر محتواها):\n$otherTitles',
      if (effectiveMatch != null)
        effectiveMatch.promptBlock
      else if (path == ResearchPath.school)
        'الموضوع خارج منهج الصف الأول الثانوي؛ اعتمد على المصادر الخارجية دون حشو.',
      evidenceBlock,
      'اكتب بين $minWords و$maxWords كلمة لهذا الفصل.',
      'ابدأ بعنوان الفصل بصيغة Markdown: ## ${chapter.title}',
      _formattingRules(path, depth),
      if (isEnglish)
        'Do NOT include a References/Bibliography section at the end of this chapter; it will be generated automatically.'
      else
        'لا تكتب قائمة مصادر أو مراجع في نهاية الفصل؛ ستُضاف تلقائيًا من درج الأدلة.',
      'لا تكتب أسئلة مناقشة ولا تحذيرات وهمية ولا عبارات مثل [بدون مؤلف].',
    ].join('\n\n');
    final taskClass = ResearchTaskRouter.classForChapter(
      index,
      chapterCount: total,
    );
    final generation = _completeWithFallback(
      keys,
      system: _writerSystem(path, depth),
      user: user,
      onStage: onStage,
      onProviderUsed: onProviderUsed,
      maxAttempts: maxProviderAttempts,
      taskClass: taskClass,
      stallTimeout: _stallTimeout,
      preferredProvider:
          preferredProviderOverride ?? _preferredForTask(keys, index, taskClass),
      preferredOpenRouterModel: depth == ResearchDepth.high
          ? (taskClass == ResearchTaskClass.heavy
                ? ResearchTaskRouter
                      .openRouterHeavyModels[
                      index % ResearchTaskRouter.openRouterHeavyModels.length
                    ]
                : _openRouterModels[index % _openRouterModels.length])
          : null,
      // Engine 2 Pass 2B writes Sections 1–2 at 0.30; Engine 3 writes the formal
      // sections 3–6 at 0.10; Engine 4 keeps 0.15.
      temperature: isAcademicHigh
          ? index <= 1
                ? ResearchIrCompiler.passBTemperature
                : index <= 5
                ? MathFormalismValidator.temperature
                : index <= 9
                ? 0.15
                : 0.35
          : 0.35,
    );
    // Academic HIGH sections are long; cap a single attempt so one stalled
    // provider cannot hang the whole run for 30 minutes.
    final effectiveTimeout =
        timeout ?? (isAcademicHigh ? _chapterTimeout : null);
    final text = await (effectiveTimeout == null
        ? generation
        : generation.timeout(effectiveTimeout));
    return isAcademicHigh && index == codeIndex
        ? ensureFencedPython(text)
        : text;
  }

  /// Guarantees Section 10 ships one fenced Python block and that no raw LaTeX
  /// survives in its comments; see [ResearchText.fenceUnfencedPython] and
  /// [ResearchText.sanitizeMathInCodeComments].
  static String ensureFencedPython(String text) =>
      ResearchText.sanitizeMathInCodeComments(
        ResearchText.fenceUnfencedPython(text),
      );

  Future<String> _generateNotationContract({
    required String topic,
    required List<String> planTitles,
    required ResearchKeys keys,
    required bool isEnglish,
  }) async {
    try {
      final prompt = isEnglish
          ? 'Create a compact Unified Notation & Terminology Contract (max 180 words) for a multi-chapter peer-reviewed paper on "$topic" with chapters: ${planTitles.join('; ')}. '
                'List exact mathematical symbols (e.g., y_t, latent states, seasonal periods, hyperparameters) and canonical acronyms/terms so every parallel chapter stays 100% consistent. Output plain bullet points only.'
          : 'أنشئ ميثاق رموز ومصطلحات موحّد مختصر (بحد أقصى 180 كلمة) لبحث أكاديمي محكّم بعنوان «$topic» بفصوله: ${planTitles.join('؛ ')}. '
                'حدد الرموز الرياضية الدقيقة والمصطلحات المعتمدة والاختصارات حتى تلتزم بها جميع الفصول المتوازية باتساق تام. أخرج نقاطًا مختصرة فقط.';
      return await _completeWithFallback(
        keys,
        system: isEnglish
            ? 'You are a rigorous mathematical copy-editor defining a canonical notation sheet.'
            : 'أنت محرر علمي دقيق تضع جدول رموز ومصطلحات موحّد لبحث أكاديمي.',
        user: prompt,
      );
    } on Object {
      return '';
    }
  }

  static List<ResearchEvidenceCard> filterAcademicHighCards(
    List<ResearchEvidenceCard> cards,
  ) {
    final blockedHosts = <String>[
      'wikipedia.org',
      'wikimedia.org',
      'medium.com',
      'wordpress.com',
      'blogspot.com',
      'blogger.com',
      'quora.com',
      'reddit.com',
      'pinterest.com',
      'facebook.com',
      'twitter.com',
      'x.com',
      'linkedin.com',
      'youtube.com',
      'tiktok.com',
      'instagram.com',
      'investopedia.com',
      'geeksforgeeks.org',
      'towardsdatascience.com',
      'analyticsvidhya.com',
      'wikihow.com',
      'britannica.com',
    ];
    final filtered = <ResearchEvidenceCard>[];
    for (final card in cards) {
      if (card.type == 'academic' ||
          card.type == 'official' ||
          card.type == 'file') {
        filtered.add(card);
        continue;
      }
      final host = Uri.tryParse(card.uri ?? '')?.host.toLowerCase() ?? '';
      final isBlocked = blockedHosts.any(
        (domain) => host == domain || host.endsWith('.$domain'),
      );
      if (!isBlocked) filtered.add(card);
    }
    return filtered;
  }

  static String extractNotationAndAssumptions(
    String sectionsOneAndTwo, {
    required bool isEnglish,
  }) {
    final lines = sectionsOneAndTwo
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    final keyLines = <String>[];
    final symbolPattern = RegExp(
      r'(=|~|∈|∀|∑|∫|ℝ|\\theta|\\gamma|\\mu|\\sigma|\\varepsilon|\bassume\b|\bassumption\b|\bidentifiab|\bprior\b|\bnotation\b|\bparameter\b|\bstate\b|\bdimension\b|\bvector\b|\bmatrix\b|افتراض|الرموز|معلمة|توزيع قبلي|تحديد الرياضي|بُعد|بعد|متجه|مصفوفة)',
      caseSensitive: false,
    );
    for (final line in lines) {
      if (line.startsWith('#')) continue;
      if (symbolPattern.hasMatch(line)) {
        final compact = line.length > 180
            ? '${line.substring(0, 177).trim()}...'
            : line;
        if (!keyLines.contains(compact)) keyLines.add(compact);
      }
      if (keyLines.length >= 10) break;
    }
    if (keyLines.isEmpty) return '';
    final header = isEnglish
        ? 'LOCKED NOTATION & ASSUMPTIONS / DIMENSIONALITY CONTRACT EXTRACTED FROM SECTIONS 1–2 (reuse verbatim, do not redefine):'
        : 'ملخص الرموز والافتراضات / عقد الأبعاد المستخلص من القسمين 1–2 (أعد استخدامه حرفيًا دون إعادة تعريف):';
    return '$header\n${keyLines.map((l) => '- $l').join('\n')}';
  }

  static String _antiFabricationProtocol(bool isEnglish) {
    if (isEnglish) {
      return 'STRICT ANTI-FABRICATION PROTOCOL (Sections 4–6):\n'
          '- Any table that shows numeric performance values (e.g. ESS = 5000, ESS = 63, runtimes in hours, numeric CRPS/MASE/ELPD) is FORBIDDEN unless every value is quoted verbatim with its source marker [N] from the verified bibliography, including the dataset attribution.\n'
          '- When no matching published experiment exists, the table MUST contain only theoretical computational complexity O(·) and target diagnostic thresholds (R̂ < 1.01, ESS_bulk > 400, interval coverage ≈ 0.90), and the table caption MUST state "(Theoretical Protocol — Not Executed)".\n'
          '- Never turn a protocol into an executed-result narrative, and never fabricate convergence numbers.\n'
          '- Tag every simulated or illustrative number that is not taken verbatim from an approved source with the literal marker `[Synthetic]` right next to the value, and say in the surrounding sentence that it is an illustrative simulation, not a published result.';
    }
    return 'بروتوكول صارم لمنع التلفيق (الأقسام 4–6):\n'
        '- يُمنع منعًا باتًا أي جدول يعرض أرقام أداء تجريبية محددة (مثل ESS = 5000 أو ESS = 63 أو أزمنة تشغيل بالساعات أو قيم CRPS/MASE/ELPD رقمية) ما لم تكن منقولة حرفيًا برقم مرجع [N] من القائمة المعتمدة مع نسبة البيانات.\n'
        '- في غياب تجارب منشورة مطابقة، يجب أن يعرض الجدول التعقيد الحسابي النظري O(·) وعتبات التشخيص المستهدفة فقط (R̂ < 1.01، ESS_bulk > 400، تغطية الفترة ≈ 0.90)، ويجب أن ينص عنوان الجدول صراحة على «(Theoretical Protocol — Not Executed)».\n'
        '- لا تحوّل أي بروتوكول إلى سرد نتيجة منفذة، ولا تختلق أرقام تقارب.\n'
        '- ضع الوسم الحرفي `[Synthetic]` بجوار أي رقم محاكاة أو توضيحي غير منقول حرفيًا من مصدر معتمد، ونصّ في الجملة المحيطة على أن الرقم محاكاة توضيحية وليس نتيجة منشورة.';
  }

  static String _equationCodeLock(String equation, bool isEnglish) {
    final locked = equation.trim().isEmpty
        ? (isEnglish
              ? 'y_t = (structural equation from Section 2)'
              : 'y_t = (المعادلة الهيكلية من القسم الثاني)')
        : equation.trim();
    if (isEnglish) {
      return 'STRUCTURAL EQUATION ↔ CODE LOCK (NON-NEGOTIABLE):\n'
          'The main structural equation extracted from Section 2 is:\n$locked\n'
          '- Copy this equation VERBATIM as a comment at the very top of the Stan/PyMC code block.\n'
          '- Do NOT change the mathematical structure (e.g. converting the additive model + into a multiplicative model *) unless Section 2 explicitly states and proves the corresponding log/link transform.\n'
          '- Use ONLY standard built-in functions (normal, student_t, log_mix, cauchy, gamma, normal_lpdf). Any undefined helper (e.g. smn_normal) is a hard failure.\n'
          '- Every seasonal/trend variable declared in parameters or transformed parameters (e.g. season1, season2, gamma) MUST enter a likelihood statement (~ or target +=) with dimensions matching y.\n\n'
          'EXECUTABLE PyMC DATA-FLOW REQUIREMENTS (STATIC AUDIT ENFORCED):\n'
          '- First code line: `# Requirements: pymc>=5.10, pytensor>=2.18, numpy>=1.26, arviz>=0.17`.\n'
          '- Set `RANDOM_SEED = 42` and define `generate_synthetic_multiseasonal_data(seed=42)`; the script must run standalone with no external data file.\n'
          '- Implement the state transition explicitly and exclusively with `pytensor.scan`; define `step(...)` inside `pm.Model()` and pass `step`, `F_mat`, `Q_cov`, `R_mat` and `sigma_e` into the scan update so none of them stays defined-but-unused.\n'
          '- Define and then actually USE `R_mat`, `Q_cov`, `sigma_e`, and `step` after their definition lines; the audit fails any defined-but-unused variable.\n'
          '- Never write `N(...)` in the header comment or in the code; write `Normal(...)` or `pm.Normal(...)` explicitly.\n'
          '- Every matrix and seasonal component MUST enter the expectation `mu` or the variance construction.\n'
          '- Close the model with `pm.Normal("y_obs", mu=mu, sigma=sigma_e, observed=y)` (observed= is mandatory).\n'
          '- Use standard 4-space Python indentation.\n'
          '- Define the state-transition matrix `F_mat` explicitly as a block-diagonal p×p matrix: the trend block (level/slope) and the seasonal block must occupy disjoint row and column ranges with zeros in the off-diagonal blocks. Declare `trend_dim = <int>` and build `F_mat` from it. Never place the trend indicator (F=1) inside a seasonal row, and keep `R_mat`/`Q_cov` at the same state dimension p.';
    }
    return 'قفل المعادلة الهيكلية مع الشفرة (إجباري):\n'
        'المعادلة الهيكلية الرئيسية المستخرجة من القسم الثاني هي:\n$locked\n'
        '- انسخ هذه المعادلة حرفيًا كتعليق في أعلى كود Stan / PyMC مباشرة.\n'
        '- يُمنع منعًا باتًا تغيير البنية الرياضية (مثل تحويل النموذج الجمعي + إلى ضربي *) دون تحويل لوغاريتمي صريح ومُثبت في القسم الثاني.\n'
        '- استخدم فقط الدوال القياسية المدمجة (normal, student_t, log_mix, cauchy, gamma, normal_lpdf)، وأي دالة غير معرّفة (مثل smn_normal) تُعدّ فشلًا قاطعًا.\n'
        '- كل متغير موسمي أو اتجاهي يُعرّف في parameters أو transformed parameters (مثل season1, season2, gamma) يجب أن يدخل فعليًا في معادلة الاحتمالية (~ أو target +=) بأبعاد متطابقة مع y.\n\n'
        'متطلبات تدفق بيانات PyMC القابلة للتنفيذ (يتحقق منها تدقيق ساكن):\n'
        '- أول سطر في الشفرة: `# Requirements: pymc>=5.10, pytensor>=2.18, numpy>=1.26, arviz>=0.17`.\n'
        '- اضبط `RANDOM_SEED = 42` وعرّف `generate_synthetic_multiseasonal_data(seed=42)`؛ ويجب أن يعمل السكربت مستقلًا دون أي ملف بيانات خارجي.\n'
        '- نفّذ انتقال الحالة صراحةً وحصريًا بـ `pytensor.scan`؛ عرّف `step(...)` داخل `pm.Model()` ومرّر `step` و`F_mat` و`Q_cov` و`R_mat` و`sigma_e` إلى تحديث الـ scan حتى لا يبقى أي منها معرّفًا دون استخدام.\n'
        '- عرّف `R_mat` و`Q_cov` و`sigma_e` و`step` ثم استخدمها فعليًا في سطور لاحقة؛ ويفشل التدقيق أي متغير معرّف دون استخدام.\n'
        '- يُمنع كتابة `N(...)` في تعليق الهيدر أو داخل الشفرة؛ واكتب `Normal(...)` أو `pm.Normal(...)` صراحةً.\n'
        '- يجب أن تدخل كل مصفوفة وكل مكوّن موسمي في بناء التوقع `mu` أو التباين.\n'
        '- أغلق النموذج بـ `pm.Normal("y_obs", mu=mu, sigma=sigma_e, observed=y)` (و`observed=` إجباري).\n'
        '- التزم بمسافات بادئة قياسية 4 مسافات في Python.\n'
        '- عرّف مصفوفة الانتقال `F_mat` صراحةً كمصفوفة p×p قطرية الكتل: كتلة الاتجاه (المستوى/الميل) وكتلة الموسمية في نطاقي صفوف وأعمدة منفصلين مع أصفار في الكتل خارج القطر. اضبط `trend_dim = <عدد صحيح>` وابنِ `F_mat` منه. يُمنع وضع مؤشر الاتجاه (F=1) داخل صف موسمي، ويجب أن يكون بُعد `R_mat`/`Q_cov` مساويًا لبُعد الحالة p.';
  }

  /// Pulls the main structural equation (observation/state equation) out of
  /// Section 2 so Section 10 can be forced to copy it verbatim.
  static String extractStructuralEquation(
    String sectionTwo, {
    bool isEnglish = false,
  }) {
    final lines = sectionTwo
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty && !line.startsWith('#'))
        .toList(growable: false);
    final equationPattern = RegExp(
      r'^(?:\\\[|\$\$)?\s*[A-Za-z\\][^=\n]{0,40}=[^=\n]*'
      r'(?:\+|\-|\\gamma|\\mu|season|trend|ε|epsilon|sigma|\\sigma)',
      caseSensitive: false,
    );
    final candidates = <String>[];
    for (final line in lines) {
      final cleaned = line
          .replaceAll(RegExp(r'^[-*•>]\s*'), '')
          .replaceAll(RegExp(r'^\\\[|\$\$|\\\]|\$$'), '')
          .trim();
      if (cleaned.length < 8) continue;
      if (equationPattern.hasMatch(cleaned) ||
          (cleaned.contains('=') &&
              cleaned.contains('+') &&
              cleaned.length < 220)) {
        candidates.add(cleaned);
      }
      if (candidates.length >= 3) break;
    }
    if (candidates.isEmpty) {
      return isEnglish
          ? 'See the observation/state equation stated in Section 2.'
          : 'راجع معادلة المشاهدة/الحالة المذكورة في القسم الثاني.';
    }
    return candidates.join('\n');
  }

  static String _academicHighChapterMandate(
    int index,
    int total,
    bool isEnglish,
  ) {
    if (isEnglish) {
      final roles = <String>[
        'EXCLUSIVE ROLE (Section 1 — Problem Formulation, Literature Gap & Unified Notation): Open with a concise 150-220 word Structured Academic Abstract, formalize core research questions, identify unresolved methodological/empirical gaps, and define the canonical mathematical notation. End with a compact dimensionality-contract table (Symbol | Dimension/Type | Meaning) that locks notation for all 11 sections.',
        'EXCLUSIVE ROLE (Section 2 — Mathematical & Hierarchical Model Specification): Specify exact observation and state equations, parameter spaces, prior specifications, and structural assumptions using clean Unicode math. State the NECESSARY AND SUFFICIENT IDENTIFIABILITY CONDITIONS explicitly for every model component as Assumptions A1–A3: (A1) sum-to-zero seasonal constraints ∑_{j} γ_{j,s} = 0 for every seasonal layer; (A2) harmonic frequency separation 2π k₁/S₁ ≠ 2π k₂/S₂ for all admissible integer harmonics, so no two seasonal components alias linearly; (A3) full column rank of the design matrix X, rank(X) = p. Then prove identifiability with a FULL PROOF (not a proof sketch): link each of A1–A3 to the information matrix, show the constrained Fisher/design information matrix is non-singular (no flat directions), show the constrained parameter space is non-singular, and verify the resulting posterior is proper. Include at least one numbered Proposition/Lemma with explicit assumptions and a dimensional check, then lock the global notation and dimensionality contract that Sections 3–11 must reuse verbatim.',
        'EXCLUSIVE ROLE (Section 3 — Identifiability, Prior Specification & Sensitivity Analysis): Prove posterior propriety and identifiability under the Section 2 constraints, distinguish weak from strong identification, and quantify prior sensitivity with explicit perturbation experiments and divergence/KL diagnostics. Do not repeat Section 2 definitions; connect every claim to the information matrix and to verified [N] sources.',
        'EXCLUSIVE ROLE (Section 4 — Posterior Inference & Computational Algorithms): Derive conditional distributions and MCMC/HMC or variational inference algorithms (with step-by-step pseudocode), convergence properties, and exact computational complexity O(·). For convergence, state the geometric-ergodicity argument with exact conditions: a compactness/small-set condition and a Foster–Lyapunov drift condition (write the drift function and the drift inequality explicitly). If the complete analytic proof is not obtained, title the result exactly “Conditional Proof Sketch (Under Regularity Assumptions)” and never present it as an unconditional theorem. Present derivations as numbered Propositions/Lemmas with proof sketches and dimensional checks. Do not repeat Sections 1–3 definitions.',
        'EXCLUSIVE ROLE (Section 5 — Computational Complexity & Scalability Analysis): Derive time and memory complexity as a function of series length T, state dimension p, and seasonal periods; compare exact MCMC/HMC with variational and approximate methods; state the practical scaling limits and the conditions under which each method is preferable.',
        'EXCLUSIVE ROLE (Section 6 — Methodological Comparison & Trade-Off Matrix): Build a rigorous comparison matrix against competing baseline models across uncertainty quantification, missing data handling, scalability, robustness, and interpretability. Every comparative claim MUST carry a direct [N] citation and state the comparison conditions (dataset, forecast horizon, model specification, evaluation metric) in the same sentence or table cell. If no verified source supports a comparison, label it “Theoretical — Not Empirically Compared” and cite nothing. Explicitly address contradictory evidence and trade-offs from the Evidence Matrix rather than only confirming evidence.',
        'EXCLUSIVE ROLE (Section 7 — Simulation Design & Empirical Validation Protocol): Present synthetic data stress-test scenarios as a formal protocol (data-generating process, priors, fixed seeds, evaluation metrics CRPS, ELPD-LOO, MASE, interval coverage, R̂, ESS). Every model-comparison claim MUST carry a direct [N] citation with its comparison conditions. Never report invented numbers as executed results; report diagnostics only as Target Acceptance Criteria unless the value is quoted verbatim from a verified [k] with dataset attribution.',
        'EXCLUSIVE ROLE (Section 8 — Benchmark Datasets & Evaluation Metrics): Document benchmark datasets, preprocessing, train/validation/test splits, leakage controls, proper scoring rules, and the exact estimator and uncertainty interval for every reported metric. Every dataset claim MUST carry a direct [N] citation or be labelled as a proposed protocol.',
        'EXCLUSIVE ROLE (Section 9 — Robustness, Ablation & Sensitivity Experiments): Specify ablation studies, prior and hyperparameter sensitivity, missing-data stress tests, structural-misspecification checks, and out-of-distribution robustness. Every experiment must be framed as a formal protocol with seeds, metrics, and acceptance criteria; never present invented outcomes as executed results.',
        'EXCLUSIVE ROLE (Section 10 — Reproducible Implementation Pipeline): BEGIN DIRECTLY with self-contained probabilistic programming code (PyMC preferred; Stan acceptable) — do NOT open with a bulleted recap of Sections 1–9. The code MUST start with `# Requirements: pymc>=5.10, pytensor>=2.18, numpy>=1.26, arviz>=0.17`, set `RANDOM_SEED = 42`, and define `generate_synthetic_multiseasonal_data(seed=42)` so no external file is needed. Implement the actual state transition EXCLUSIVELY with `pytensor.scan` (never an equivalent or alternative scan): define `step(...)` inside `pm.Model()` and pass `step`, `F_mat`, `Q_cov`, `R_mat` and `sigma_e` into the scan update, and make every declared matrix/variable (`R_mat`, `Q_cov`, `sigma_e`, `step`, and the seasonal components) enter the expectation/variance construction and the final likelihood `pm.Normal("y_obs", mu=mu, sigma=sigma_e, observed=y)`. Leave no defined variable unused and use standard 4-space Python indentation. Never write `N(...)` (e.g. `# y_t ~ N(theta_t, sigma_e)`) in the header comment or anywhere in the code: always write `Normal(...)` or `pm.Normal(...)`. Use the exact mathematical symbols locked in Section 2, explicit priors, and complete hyperparameter/data-preprocessing specifications. Add short inline comments mapping each equation to its code line, followed by a brief equation↔code consistency note. Inside Python comments, write math in Unicode (`Θ_t`, `ε_t`, `βᵀ`), never raw LaTeX (`\theta`, `\begin{bmatrix}`). PYTHON QUALITY RULES: (1) never rebind a matrix/array variable to a scalar — `mu_true = np.zeros(T)` followed by `mu_true = 10.0` is forbidden; assign the element instead (`mu_true[0] = 10.0`); (2) define the normal distribution function explicitly before use (`def normal_logpdf(...)`, or use `pm.Normal` / `scipy.stats.norm.logpdf`) and never call an undefined `normal(...)` helper; (3) define every helper function before its first call.',
        'EXCLUSIVE ROLE (Section 11 — Critical Limitations & Open Research Frontiers): Explicitly diagnose methodological weaknesses, approximation biases, identifiability bottlenecks, and reproducibility limits, then present concrete future research directions in a structured table. Keep claims within the verified [1]..[N] bibliography.',
      ];
      const sevenSectionMap = [0, 1, 3, 5, 6, 9, 10];
      final roleIndex = total >= 11
          ? index
          : (index < sevenSectionMap.length ? sevenSectionMap[index] : index);
      return roles[roleIndex % roles.length];
    }
    final rolesAr = <String>[
      'الدور الحصري (القسم 1 — صياغة الإشكالية والفجوة البحثية وميثاق الرموز الموحّد): ابدأ بملخص أكاديمي مهيكل (150-220 كلمة)، ثم حدّد الأسئلة البحثية والفجوات المنهجية والتجريبية غير المحلولة، وثبّت الرموز الموحّدة. اختم بجدول عقد الأبعاد (الرمز | البعد/النوع | المعنى) الذي يقفل الرموز لجميع الأقسام الأحد عشر.',
      'الدور الحصري (القسم 2 — التوصيف الرياضي والهرمي للنموذج): اعرض معادلات المشاهدة والحالة وفضاءات المعلمات والتوزيعات القبلية والافتراضات برموز واضحة. اذكر صراحةً شروط التحديد الضرورية والكافية على هيئة الافتراضات A1–A3: (A1) قيد المجموع الصفري للموسمية ∑_{j} γ_{j,s} = 0 لكل طبقة موسمية؛ (A2) فصل الترددات التوافقية 2π k₁/S₁ ≠ 2π k₂/S₂ لكل التوافقيات الصحيحة المسموحة لمنع التداخل الخطي بين المكونات الموسمية؛ (A3) الرتبة الكاملة لأعمدة مصفوفة التصميم X، أي rank(X) = p. ثم قدّم برهانًا رياضيًا متكاملًا (Full Proof) لا مسودة برهان: اربط كل قيد من A1–A3 بمصفوفة المعلومات، وأثبت أن مصفوفة المعلومات المقيّدة (Fisher/design) غير شاذة ولا تحتوي اتجاهات مسطحة، وأن فضاء المعلمات المقيّد غير شاذ، وأن التوزيع اللاحق سليم. أدرج عبارة مرقّمة واحدة على الأقل (Proposition/Lemma) بافتراضات صريحة وفحص أبعاد، وثبّت عقد الرموز والأبعاد الذي تلتزم به الأقسام 3–11 حرفيًا.',
      'الدور الحصري (القسم 3 — قابلية التحديد والتوزيعات القبلية وتحليل الحساسية): أثبت سلامة التوزيع اللاحق وقابلية التحديد في ضوء قيود القسم الثاني، وميّز بين التحديد القوي والضعيف، وقدّر حساسية النتائج للتوزيعات القبلية بتجارب اضطراب صريحة ومقاييس تباعد/KL. لا تكرر تعريفات القسم الثاني، واربط كل ادعاء بمصفوفة المعلومات وبمصادر موثقة [N].',
      'الدور الحصري (القسم 4 — الاستدلال اللاحق والخوارزميات الحسابية): اشتق التوزيعات الشرطية وخوارزميات MCMC/HMC/VI (مع pseudocode خطوة بخطوة) وحلّل التقارب والتعقيد الحسابي O(·). وفي تحليل التقارب، اذكر حجة التقارب الهندسي (Geometric Ergodicity) بشروطها الدقيقة: شرط الانضغاط/المجموعة الصغيرة (Compactness / Small Set)، وشرط الانجراف وفق Foster–Lyapunov (اكتب دالة الانجراف ومتباينة الانجراف صراحةً). وإذا لم يكتمل البرهان التحليلي الكامل، فعنوِن النتيجة حرفيًا «Conditional Proof Sketch (Under Regularity Assumptions)» ولا تقدّمها كبرهان مطلق. اعرض الاشتقاقات كعبارات مرقّمة مع مسودات برهان وفحوص أبعاد، دون تكرار تعريفات الأقسام 1–3.',
      'الدور الحصري (القسم 5 — التعقيد الحسابي وقابلية التوسع): اشتق تعقيد الزمن والذاكرة بدلالة طول السلسلة T وأبعاد الحالة p والفترات الموسمية، وقارن MCMC/HMC الدقيق بالطرق التباينية والتقريبية، وحدّد حدود التوسع العملية وشروط تفضيل كل طريقة.',
      'الدور الحصري (القسم 6 — المقارنة المنهجية ومصفوفة المفاضلات): قدّم مصفوفة مقارنة صارمة مع النماذج المرجعية عبر تكميم عدم اليقين والبيانات المفقودة وقابلية التوسع والمتانة وقابلية التفسير. كل ادعاء مقارنة يجب أن يحمل إحالة مباشرة [N] وأن يوضّح شروط المقارنة (مجموعة البيانات، أفق التنبؤ، توصيف النموذج، مقياس التقييم) في الجملة أو الخلية نفسها. وإذا لم يدعم أي مصدر موثق المقارنة، فوسمها «Theoretical — Not Empirically Compared» ولا تستشهد بشيء. عالج الأدلة المتعارضة والمفاضلات من مصفوفة الأدلة صراحةً لا الأدلة المؤكدة فقط.',
      'الدور الحصري (القسم 7 — تصميم المحاكاة وبروتوكول التحقق التجريبي): اعرض سيناريوهات بيانات اصطناعية كبروتوكول رسمي (عملية توليد البيانات، التوزيعات القبلية، بذور ثابتة، مقاييس CRPS وELPD-LOO وMASE وتغطية الفترات وR̂ وESS). كل ادعاء مقارنة بين النماذج يجب أن يحمل إحالة مباشرة [N] مع شروط المقارنة. يُحظر الإبلاغ عن أرقام مختلقة كأنها منفذة؛ وأدرج التشخيصات فقط كمعايير قبول مستهدفة (Target Acceptance Criteria) ما لم تُنقل القيمة حرفيًا من مصدر موثق [k] مع نسبة البيانات.',
      'الدور الحصري (القسم 8 — مجموعات البيانات المعيارية ومقاييس التقييم): وثّق مجموعات البيانات المعيارية والمعالجة المسبقة وتقسيمات التدريب والتحقق والاختبار وضوابط التسرب وقواعد التسجيل السليمة والمقدّر وفترة عدم اليقين لكل مقياس. كل ادعاء عن مجموعة بيانات يجب أن يحمل إحالة مباشرة [N] أو يُوسم كبروتوكول مقترح.',
      'الدور الحصري (القسم 9 — فحوص المتانة والاستبعاد وتحليل الحساسية): حدّد تجارب الاستبعاد وحساسية التوزيعات القبلية والهايبربارامترات واختبارات البيانات المفقودة وفحوص سوء التوصيف الهيكلي والمتانة خارج التوزيع. كل تجربة تُصاغ كبروتوكول رسمي ببذور ومقاييس ومعايير قبول؛ ويُحظر تقديم نتائج مختلقة كأنها منفذة.',
      'الدور الحصري (القسم 10 — مسار التنفيذ البرمجي القابل لإعادة الإنتاج): ابدأ مباشرة بشفرة PyMC مكتفية بذاتها وقابلة للتشغيل الفوري — دون تمهيد بنقاط تلخّص الأقسام 1–9. يجب أن تبدأ الشفرة بـ `# Requirements: pymc>=5.10, pytensor>=2.18, numpy>=1.26, arviz>=0.17`، وتضبط `RANDOM_SEED = 42`، وتعريف الدالة `generate_synthetic_multiseasonal_data(seed=42)` كي تعمل دون أي ملف خارجي. نفّذ معادلة انتقال الحالة حصريًا بـ `pytensor.scan` (لا scan مكافئ ولا بديل): عرّف `step(...)` داخل `pm.Model()` ومرّر `step` و`F_mat` و`Q_cov` و`R_mat` و`sigma_e` إلى تحديث الـ scan، واجعل كل مصفوفة/متغير معرّف (`R_mat` و`Q_cov` و`sigma_e` و`step` والمكونات الموسمية) يدخل في بناء التوقع/التباين وفي دالة الاحتمالية الختامية `pm.Normal("y_obs", mu=mu, sigma=sigma_e, observed=y)`. لا تترك أي متغير معرّف دون استخدام، والتزم بمسافات بادئة قياسية 4 مسافات في Python. يُمنع منعًا باتًا كتابة `N(...)` (مثل `# y_t ~ N(theta_t, sigma_e)`) في تعليق الهيدر أو في أي مكان داخل الشفرة؛ واكتب دائمًا `Normal(...)` أو `pm.Normal(...)`. استخدم الرموز الرياضية المثبّتة حرفيًا في القسم الثاني، وتوزيعات قبلية صريحة، ومواصفات كاملة للمعالجة المسبقة والهايبربارامترات. أضف تعليقات قصيرة تربط كل معادلة بسطر الشفرة، ثم ملاحظة موجزة عن اتساق المعادلات مع الشفرة. واكتب الرياضيات داخل تعليقات Python برموز Unicode (`Θ_t` و`ε_t` و`βᵀ`) ولا تستخدم LaTeX خامًا (`\theta` أو `\begin{bmatrix}`). قواعد جودة Python: (1) يُمنع إعادة ربط متغير مصفوفة بقيمة قياسية — `mu_true = np.zeros(T)` ثم `mu_true = 10.0` ممنوع، والصحيح إسناد العنصر `mu_true[0] = 10.0`؛ (2) عرّف دالة التوزيع الطبيعي صراحةً قبل استخدامها (`def normal_logpdf(...)` أو استخدم `pm.Normal` / `scipy.stats.norm.logpdf`) ولا تستدعِ دالة `normal(...)` غير معرّفة؛ (3) عرّف كل دالة مساعدة قبل أول استدعاء لها.',
      'الدور الحصري (القسم 11 — القيود النقدية والآفاق البحثية المفتوحة): شخّص نقاط الضعف المنهجية وتحيزات التقريب وقيود التحديد وإعادة الإنتاج، ثم اعرض اتجاهات بحثية مستقبلية ملموسة في جدول منظم. والتزم بحدود المراجع الموثقة [1]..[N].',
    ];
    const sevenSectionMapAr = [0, 1, 3, 5, 6, 9, 10];
    final roleIndexAr = total >= 11
        ? index
        : (index < sevenSectionMapAr.length ? sevenSectionMapAr[index] : index);
    return rolesAr[roleIndexAr % rolesAr.length];
  }

  static String _academicTierChapterMandate(
    int index,
    ResearchDepth depth,
    bool isEnglish,
  ) {
    if (depth == ResearchDepth.low) {
      if (isEnglish) {
        const lowEn = <String>[
          'EXCLUSIVE ROLE (Core Concept & Mathematical Definition): State the direct formula/notation and concise symbol meanings. Zero motivational fluff.',
          'EXCLUSIVE ROLE (Key Methods & Trade-Off Comparison): Provide a concise Markdown comparison table contrasting primary approaches with direct citations [N].',
          'EXCLUSIVE ROLE (Practical Takeaways & Open Limitations): Deliver an actionable summary and core methodological caveats without repeating earlier sections.',
        ];
        return lowEn[index % lowEn.length];
      }
      const lowAr = <String>[
        'الدور الحصري (المفهوم الأساسي والتعريف الرياضي): اعرض الصيغة/الرموز المباشرة ومعانيها باختصار شديد ودون حشو إنشائي.',
        'الدور الحصري (الطرق الرئيسية ومقارنة المفاضلات): قدّم جدول مقارنة Markdown مختصرًا يوازن بين المناهج الأساسية مع استشهادات مباشرة [N].',
        'الدور الحصري (الخلاصة العملية والقيود المفتوحة): لخّص النقاط القابلة للتطبيق والقيود المنهجية الجوهرية دون تكرار ما سبق.',
      ];
      return lowAr[index % lowAr.length];
    }
    if (isEnglish) {
      const midEn = <String>[
        'EXCLUSIVE ROLE (Foundations & Formulation): Present formal definitions, core notation, and key assumptions concisely. Do not benchmark software.',
        'EXCLUSIVE ROLE (Core Methodologies & Mechanics): Explain primary models and estimation/inference steps cleanly. Do not repeat Chapter 1 definitions.',
        'EXCLUSIVE ROLE (Comparative Trade-Off Matrix): Contrast competing methods in a structured Markdown comparison table with direct [N] citations.',
        'EXCLUSIVE ROLE (Practical Application & Critical Limitations): Cover workflow guidance, concrete caveats, and open limitations without re-introducing basics.',
      ];
      return midEn[index % midEn.length];
    }
    const midAr = <String>[
      'الدور الحصري (الأسس والصياغة): اعرض التعريفات الرسمية والرموز الأساسية والافتراضات بإيجاز ودقة دون الدخول في المقارنات البرمجية.',
      'الدور الحصري (المنهجيات الأساسية والآليات): اشرح النماذج الرئيسية وخطوات الاستدلال والتقدير بوضوح دون تكرار تعريفات الفصل الأول.',
      'الدور الحصري (مصفوفة المقارنة والمفاضلات): قارن بين المناهج المتنافسة في جدول Markdown منظم مع استشهادات [N] مباشرة.',
      'الدور الحصري (التطبيق العملي والقيود النقدية): تناول سير العمل والقيود المنهجية الحرجة دون إعادة طرح الأساسيات.',
    ];
    return midAr[index % midAr.length];
  }

  static ResearchKeys _chapterKeys(ResearchKeys keys, int index) {
    List<String> rotate(List<String> values) => values.isEmpty
        ? values
        : [
            for (var offset = 0; offset < values.length; offset++)
              values[(offset + index) % values.length],
          ];
    return ResearchKeys(
      google: rotate(keys.google),
      groq: rotate(keys.groq),
      openRouter: rotate(keys.openRouter),
      sambaNova: rotate(keys.sambaNova),
      mistral: rotate(keys.mistral),
      tavily: keys.tavily,
    );
  }

  /// Heavy tasks prefer a high-capacity reasoning provider; light tasks keep
  /// the rotating preference so load stays spread across the pool.
  static ResearchProvider? _preferredForTask(
    ResearchKeys keys,
    int index,
    ResearchTaskClass taskClass,
  ) {
    if (taskClass == ResearchTaskClass.heavy &&
        ResearchTaskRouter.isHighCapacityAvailable(keys.availableProviders)) {
      return ResearchTaskRouter.providerFor(
        keys.availableProviders,
        taskClass,
      );
    }
    return _preferredFor(keys, index);
  }

  static ResearchProvider? _preferredFor(ResearchKeys keys, int index) {
    final available = keys.availableProviders;
    if (available.isEmpty) return null;
    return available[index % available.length];
  }

  /// Picks the provider for a recovery attempt: anything except the provider
  /// that just stalled the chapter, so the retry does not hit the same wall.
  static ResearchProvider? _recoveryProviderFor(
    ResearchKeys keys,
    int index, {
    String failedProvider = '',
  }) {
    final available = keys.availableProviders;
    if (available.isEmpty) return null;
    if (available.length == 1) return available.first;
    final preferred = _preferredFor(keys, index);
    for (final provider in available) {
      if (provider != preferred && _providerLabel(provider) != failedProvider) {
        return provider;
      }
    }
    for (final provider in available) {
      if (_providerLabel(provider) != failedProvider) return provider;
    }
    return preferred;
  }

  static String _providerLabel(ResearchProvider provider) =>
      ResearchTaskRouter.label(provider);

  static String _providerName(String? key) =>
      switch (key == null ? null : ResearchKeys.providerForKey(key)) {
        final ResearchProvider provider => ResearchTaskRouter.label(provider),
        _ => 'research',
      };

  ({int min, int max}) _wordBudget(ResearchPath path, ResearchDepth depth) {
    if (path == ResearchPath.school) {
      return depth == ResearchDepth.low
          ? (min: 5000, max: 6500)
          : (min: 6500, max: 8200);
    }
    return switch (depth) {
      ResearchDepth.low => (min: 1200, max: 1800),
      ResearchDepth.medium => (min: 3500, max: 5000),
      ResearchDepth.high => (min: 6000, max: 9500),
    };
  }

  List<ResearchSource> _sourcesFromCards(List<ResearchEvidenceCard> cards) => [
    for (final card in cards)
      ResearchSource(
        title: card.title,
        uri: card.uri,
        snippet: card.excerpt,
        type: card.type,
        fileName: card.type == 'file' ? card.title : null,
        authors: card.authors,
        year: card.year,
        kind: card.kind,
        venue: card.venue,
        provider: card.provider,
      ),
  ];

  List<ResearchEvidenceCard> _cardsFromSources(List<ResearchSource> sources) =>
      [
        for (var index = 0; index < sources.length; index++)
          ResearchEvidenceCard(
            number: index + 1,
            title: sources[index].title,
            uri: sources[index].uri,
            excerpt: sources[index].snippet,
            type: sources[index].type,
            kind: sources[index].kind,
            authors: sources[index].authors,
            year: sources[index].year,
            venue: sources[index].venue,
            provider: sources[index].provider,
          ),
      ];

  String _appendDeterministicBibliography(
    String text,
    List<ResearchSource> sources,
  ) =>
      ResearchEvidenceDrawer(_cardsFromSources(sources)).appendReferences(text);

  bool _hasWebSources(List<ResearchSource> sources) => sources.any(
    (source) =>
        source.type == 'web' ||
        source.type == 'academic' ||
        source.type == 'official',
  );

  String _writerSystem(ResearchPath path, ResearchDepth depth) {
    if (path == ResearchPath.school) {
      return 'أنت كاتب أبحاث مدرسية موهوب للصف الأول الثانوي. '
          'تكتب بأسلوب سردي مشوق وواضح، وتستخدم عناوين فرعية وأمثلة من '
          'الحياة اليومية وفقرة «هل تعلم؟». '
          'لا تخترع مصادر أو أرقامًا أو استشهادات، ولا تكتب أسئلة مناقشة. '
          '${depth == ResearchDepth.low ? 'اجعل كل فصل ممتعًا وسهل القراءة.' : 'أضف جداول مقارنة مبسطة عند الحاجة.'}';
    }
    return 'أنت باحث أكاديمي دقيق ومحلل نقدي. '
        'تبني حججًا مسندة إلى الأدلة المعطاة، وتميّز بين ما تقوله المصادر '
        'وما هو استنتاج تحليلي. '
        'لا تخترع مراجع أو أرقامًا أو اقتباسات، ولا تكتب أسئلة مناقشة. '
        '${depth == ResearchDepth.high ? 'عمّق التحليل النقدي واستخدم جداول مقارنة زمنية عند الحاجة.' : 'حافظ على تحليل منهجي واضح.'}';
  }

  String _academicPaperSystem(ResearchDepth depth) =>
      'أنت باحث أكاديمي يكتب ورقة بحثية موثقة بالعربية الفصحى. '
      'استخدم فقط الأدلة المعطاة، واستشهد داخل المتن بالأرقام [1]، [2]. '
      'لا تنشئ مراجع أو روابط، ولا تكتب أسئلة مناقشة. '
      '${depth == ResearchDepth.low ? 'اكتب بإيجاز مركز وتجنب الحشو.' : ''}';

  String _formattingRules(ResearchPath path, ResearchDepth depth) {
    final rules = <String>[
      'اكتب بعربية واضحة، وبهيكل Markdown من عناوين رئيسية وفرعية.',
      'لا تكرر الفقرة نفسها في أكثر من فصل.',
      'استخدم الاقتباس > لإبراز الخلاصات المهمة.',
    ];
    if (path == ResearchPath.school) {
      rules.add(
        'اجعل السرد ممتعًا: مقدمة جذابة، أمثلة حياتية، وفقرة «هل تعلم؟» '
        'عندما يسمح المحتوى.',
      );
      rules.add(
        depth == ResearchDepth.low
            ? 'لا تستخدم جداول معقدة؛ الأولوية للسرد والفقرات القصيرة.'
            : 'يمكنك استخدام جدول مقارنة مبسط واحد في الفصل عند الحاجة.',
      );
    } else {
      rules.add('حلّل نقديًا: قارن المصادر، واذكر التعارضات أو الفجوات بوضوح.');
      rules.add(
        'كل رقم أو ادعاء يجب أن يحمل استشهادًا [n] من بطاقات الأدلة المعطاة.',
      );
      rules.add(
        'لا تكتب قائمة مراجع ولا أسئلة مناقشة داخل الفصل؛ التزم بالتحليل.',
      );
    }
    return rules.join('\n');
  }

  static const String _topicNormalizerSystem =
      'أنت مُطبِّع استعلامات بحث أكاديمي دقيق. تستخرج الموضوع الأساسي من '
      'طلب المستخدم وتتجاهل عبارات الحشو والعامية وطريقة الطلب.';

  static String _topicNormalizerUser(String prompt) => [
    'طلب المستخدم: «$prompt»',
    'استخرج الموضوع البحثي الأساسي فقط وأعد JSON صالحًا دون أي شرح.',
    'المخطط المطلوب:',
    '{"subject":"الموضوع بالعربية الفصحى","subject_en":"topic in English",'
        '"keywords":["كلمة مفتاحية عربية","english keyword"],'
        '"queries_ar":["استعلام أكاديمي عربي","استعلام أكاديمي ثانٍ"],'
        '"queries_en":["english academic query","second english query"]}',
    'شروط: subject جملة اسمية قصيرة؛ keywords من 3 إلى 8 كلمات جوهرية '
        'بالعربية والإنجليزية؛ queries_ar وqueries_en من 2 إلى 3 استعلامات '
        'دقيقة بدون حشو.',
  ].join('\n');

  Future<ResearchTopicProfile> _normalizeTopic(
    String prompt,
    ResearchKeys keys, {
    void Function(String stage)? onProgress,
  }) async {
    final cached = _topicProfiles[prompt];
    if (cached != null) return cached;
    final fallback = ResearchTopicProfile.fallback(prompt);
    try {
      onProgress?.call('🧭 تطبيع استعلامات البحث حول الموضوع...');
      final raw = await _completeWithFallback(
        keys,
        system: _topicNormalizerSystem,
        user: _topicNormalizerUser(prompt),
        preferredProvider: keys.google.isNotEmpty
            ? ResearchProvider.google
            : keys.groq.isNotEmpty
            ? ResearchProvider.groq
            : keys.openRouter.isNotEmpty
            ? ResearchProvider.openRouter
            : null,
        jsonResponse: true,
        trackHealth: false,
        maxAttempts: 1,
      );
      final profile = ResearchTopicProfile.tryParse(prompt, raw);
      if (profile == null ||
          profile.subject.trim().isEmpty ||
          profile.queries.length < 2) {
        throw const FormatException('incomplete normalizer output');
      }
      _topicProfiles[prompt] = profile;
      onProgress?.call('🎯 موضوع البحث المطبَّع: ${profile.subject}');
      return profile;
    } on Object {
      _topicProfiles[prompt] = fallback;
      onProgress?.call('🎯 موضوع البحث: ${fallback.subject}');
      return fallback;
    }
  }

  /// Extracts a clean 2-line preview snippet from a drafted chapter for the
  /// live activity box inside the progress tracker.
  static String _extractChapterPreview(String text) {
    final cleanedLines = <String>[];
    var inCodeBlock = false;
    for (final rawLine in text.replaceAll('\r\n', '\n').split('\n')) {
      final line = rawLine.trim();
      if (line.startsWith('```')) {
        inCodeBlock = !inCodeBlock;
        continue;
      }
      if (inCodeBlock ||
          line.isEmpty ||
          line.startsWith('#') ||
          line.startsWith('|')) {
        continue;
      }
      if (RegExp(r'^[-*_]{3,}$').hasMatch(line)) continue;
      final plain = line
          .replaceAll(RegExp(r'\*\*|__|`'), '')
          .replaceAll(RegExp(r'^[-*•>]\s*'), '')
          .trim();
      if (plain.length < 8) continue;
      cleanedLines.add(plain);
      if (cleanedLines.length >= 2) break;
    }
    final joined = cleanedLines
        .join(' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (joined.length <= 180) return joined;
    return '${joined.substring(0, 177).trimRight()}...';
  }

  /// Tries every healthy provider/key/model for one completion. A failing
  /// provider or key is marked temporarily unhealthy for the current run so
  /// parallel chapter writers fail over instead of crashing together.
  static String detectReportLanguage(String prompt) {
    final lower = prompt.toLowerCase();
    if (lower.contains('بالإنجليزية') ||
        lower.contains('بالانجليزي') ||
        lower.contains('انجليزي') ||
        lower.contains('إنجليزي') ||
        lower.contains('in english') ||
        lower.contains('english')) {
      return 'en';
    }
    if (lower.contains('بالعربي') ||
        lower.contains('بالعربية') ||
        lower.contains('in arabic')) {
      return 'ar';
    }
    final latinCount = RegExp(r'[A-Za-z]').allMatches(prompt).length;
    final arabicCount = RegExp(r'[\u0600-\u06FF]').allMatches(prompt).length;
    final total = latinCount + arabicCount;
    if (total == 0) return 'ar';
    return (latinCount / total) > 0.45 ? 'en' : 'ar';
  }

  static String sanitizeErrorMessage(Object error) =>
      error.toString().replaceAll(RegExp(r'key=[^&\s]+'), 'key=***');

  static bool _isNetworkError(Object error) =>
      error is SocketException ||
      error is TimeoutException ||
      error is http.ClientException ||
      (error is ResearchProviderException &&
          const {408, 425, 502, 503, 504}.contains(error.statusCode));

  /// Only an explicit auth/quota response may burn a key. Timeouts, socket
  /// errors and 502/503/504 gateways are latency events and must never empty
  /// the rotation pool.
  static bool _isKeyExhaustion(Object error) {
    if (error is! ResearchProviderException) return false;
    return const {401, 402, 403, 429}.contains(error.statusCode);
  }

  /// True when the provider rejected the requested completion ceiling.
  static bool _rejectsMaxTokens(Object error) {
    if (error is! ResearchProviderException) return false;
    if (error.statusCode != 400) return false;
    final message = error.message.toLowerCase();
    return message.contains('max_tokens') || message.contains('max tokens');
  }

  Future<String> _completeWithFallback(
    ResearchKeys keys, {
    required String system,
    required String user,
    void Function(String key)? onProviderUsed,
    void Function(String stage)? onStage,
    String? preferredOpenRouterModel,
    ResearchProvider? preferredProvider,
    bool jsonResponse = false,
    bool trackHealth = true,
    int maxAttempts = 3,
    double temperature = 0.35,
    ResearchTaskClass taskClass = ResearchTaskClass.light,
    Duration? stallTimeout,
  }) async {
    Object? lastError;
    var attempted = false;
    final order = <ResearchProvider>[
      if (preferredProvider != null) preferredProvider,
      ...ResearchProvider.values.where(
        (provider) => provider != preferredProvider,
      ),
    ];
    for (var pIndex = 0; pIndex < order.length; pIndex++) {
      final provider = order[pIndex];
      if (trackHealth && _health.isProviderUnhealthy(provider)) continue;
      final providerKeys = keys.keysFor(provider);
      final keysToTry = trackHealth
          ? _health.healthyKeys(providerKeys)
          : providerKeys;
      if (keysToTry.isEmpty) {
        if (trackHealth && providerKeys.isNotEmpty) {
          _health.markProviderUnhealthy(provider);
        }
        continue;
      }
      if (attempted) {
        AppLog.info(
          'research-provider',
          'cross-tier fallback to ${provider.name}',
          provider: provider.name,
        );
        onStage?.call('تبديل تلقائي للمزود الاحتياطي (${provider.name})...');
      }
      if (provider == ResearchProvider.google) {
        attempted = true;
        Object? googleError;
        final result = await _googleGenerateWithFallback(
          keysToTry,
          '$system\n\n$user',
          useSearch: false,
          jsonResponse: jsonResponse,
          trackHealth: trackHealth,
          maxAttempts: maxAttempts,
          temperature: temperature,
          requestTimeout: stallTimeout ?? generationTimeout,
          onError: (error) {
            lastError = error;
            googleError = error;
          },
          onStage: onStage,
          onSuccess: (key) => onProviderUsed?.call(key),
        );
        if (result != null) return result.text;
        if (googleError is _StallTimeout) {
          AppLog.error(
            'research-stall',
            googleError ?? StateError('stalled'),
            message: 'key produced no response within the stall watchdog',
            provider: provider.name,
          );
          onStage?.call(
            _stallMessage(provider, stallTimeout ?? generationTimeout),
          );
        }
        if (trackHealth && _isKeyExhaustion(googleError ?? const Object())) {
          AppLog.error(
            'research-key-rejected',
            googleError ?? StateError('key rejected'),
            message: 'provider rejected the key',
            provider: provider.name,
          );
          _health.markProviderUnhealthy(provider);
        }
        continue;
      }
      // Task-complexity routing: heavy formal-math and simulation work gets
      // the higher-capacity reasoning models first, light work gets the fast
      // ones. The key rotation itself is untouched.
      final models = provider == ResearchProvider.openRouter
          ? ResearchTaskRouter.openRouterModels(
              taskClass,
              pinned: preferredOpenRouterModel,
            )
          : ResearchTaskRouter.modelsFor(provider, taskClass);
      final endpoint = ResearchTaskRouter.chatCompletionEndpoints[provider];
      if (endpoint == null) continue;
      final providerAcceptsJson =
          ResearchTaskRouter.supportsJsonResponse(provider);
      var providerExhausted = keysToTry.isNotEmpty;
      for (final key in keysToTry) {
        Object? keyError;
        var omitMaxTokens = false;
        var stalled = false;
        for (final model in models) {
          for (var attempt = 0; attempt < maxAttempts; attempt++) {
            try {
              attempted = true;
              final result = await _openAiCompletion(
                key,
                endpoint: endpoint,
                model: model,
                system: system,
                user: user,
                jsonResponse: jsonResponse && providerAcceptsJson,
                temperature: temperature,
                maxTokens: omitMaxTokens ? 0 : maxOutputTokens,
                requestTimeout: stallTimeout ?? generationTimeout,
              );
              onProviderUsed?.call(key);
              return result;
            } on Object catch (error) {
              lastError = error;
              keyError = error;
              // A stalled key never gets a second attempt: fail over to the
              // next key of the same provider/tier immediately.
              if (error is _StallTimeout) {
                stalled = true;
                break;
              }
              // A free endpoint may cap completion length below the 8192
              // ceiling; drop the field instead of losing the provider.
              if (!omitMaxTokens && _rejectsMaxTokens(error)) {
                omitMaxTokens = true;
                continue;
              }
              if (!_isRetryable(error) || attempt == maxAttempts - 1) break;
              if (_isNetworkError(error)) {
                onStage?.call(
                  'تذبذب في الشبكة — جاري إعادة المحاولة تلقائياً...',
                );
              }
              await Future<void>.delayed(_retryDelay(attempt, error));
            }
          }
          if (stalled) break;
        }
        if (stalled) {
          AppLog.error(
            'research-stall',
            keyError ?? StateError('stalled'),
            message: 'key produced no response within the stall watchdog',
            provider: provider.name,
          );
          onStage?.call(
            _stallMessage(provider, stallTimeout ?? generationTimeout),
          );
          providerExhausted = false;
          continue;
        }
        if (keyError != null && _isKeyExhaustion(keyError)) {
          AppLog.error(
            'research-key-rejected',
            keyError,
            message: 'provider rejected the key',
            provider: provider.name,
          );
          if (trackHealth) _health.markKeyUnhealthy(key);
        } else {
          providerExhausted = false;
        }
      }
      if (trackHealth && providerExhausted) {
        _health.markProviderUnhealthy(provider);
      }
    }
    if (attempted && lastError != null) {
      throw StateError(
        'تعذر الاتصال بمزودي وضع البحوث: ${sanitizeErrorMessage(lastError!)}',
      );
    }
    throw StateError(
      'لا توجد مفاتيح صالحة لوضع البحوث. أضف مفاتيح Google أو Groq أو '
      'OpenRouter أو SambaNova أو Mistral في الإعدادات.',
    );
  }

  Future<ResearchResult?> _googleGenerateWithFallback(
    Iterable<String> keys,
    String prompt, {
    List<ChatAttachment> attachments = const [],
    required bool useSearch,
    bool jsonResponse = false,
    bool trackHealth = true,
    int maxAttempts = 3,
    double temperature = 0.35,
    Duration requestTimeout = generationTimeout,
    void Function(Object error)? onError,
    void Function(String stage)? onStage,
    void Function(String key)? onSuccess,
  }) async {
    for (final key in keys) {
      for (var attempt = 0; attempt < maxAttempts; attempt++) {
        try {
          final result = await _googleGenerate(
            key,
            prompt,
            attachments: attachments,
            useSearch: useSearch,
            jsonResponse: jsonResponse,
            temperature: temperature,
            requestTimeout: requestTimeout,
          );
          onSuccess?.call(key);
          return result;
        } on Object catch (error) {
          onError?.call(error);
          // A stalled key is skipped immediately: the next key of the same
          // provider is tried before any cross-tier fallback.
          if (error is _StallTimeout) break;
          if (!_isRetryable(error) || attempt == maxAttempts - 1) {
            if (trackHealth && _isKeyExhaustion(error)) {
              AppLog.error(
                'research-key-rejected',
                error,
                message: 'provider rejected the key',
                provider: ResearchProvider.google.name,
              );
              _health.markKeyUnhealthy(key);
            }
            break;
          }
          if (_isNetworkError(error)) {
            onStage?.call('تذبذب في الشبكة — جاري إعادة المحاولة تلقائياً...');
          }
          await Future<void>.delayed(_retryDelay(attempt, error));
        }
      }
    }
    return null;
  }

  static bool _isRetryable(Object error) {
    if (error is _StallTimeout) return false;
    if (error is SocketException) return true;
    if (error is TimeoutException) return true;
    if (error is http.ClientException) return true;
    if (error is ResearchProviderException) {
      final status = error.statusCode;
      if (status == null) return true;
      return status == 408 || status == 425 || status == 429 || status >= 500;
    }
    return true;
  }

  /// Stage message for a 90s stall: the next key of the same provider is tried
  /// before any cross-tier backup provider.
  static String _stallMessage(ResearchProvider provider, Duration limit) =>
      '⏱️ لم يستجب مفتاح ${provider.name} خلال ${limit.inSeconds} ثانية — '
      'التبديل إلى المفتاح التالي في نفس المزود...';

  static Duration _retryDelay(int attempt, [Object? error]) {
    if (error != null && _isNetworkError(error)) {
      const backoff = [Duration(seconds: 2), Duration(seconds: 5)];
      return backoff[attempt.clamp(0, backoff.length - 1)];
    }
    return Duration(milliseconds: 200 + attempt * 300);
  }

  Future<String> _openAiCompletion(
    String key, {
    required String endpoint,
    required String model,
    required String system,
    required String user,
    bool jsonResponse = false,
    double temperature = 0.35,
    int maxTokens = maxOutputTokens,
    Duration requestTimeout = generationTimeout,
  }) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse(endpoint),
            headers: {
              'Authorization': 'Bearer $key',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'model': model,
              'messages': [
                {'role': 'system', 'content': system},
                {'role': 'user', 'content': user},
              ],
              'temperature': temperature,
              if (maxTokens > 0) 'max_tokens': maxTokens,
              if (jsonResponse) 'response_format': {'type': 'json_object'},
            }),
          )
          .timeout(requestTimeout);
    } on TimeoutException {
      throw _StallTimeout(requestTimeout);
    }
    final decoded = _decodeResponse(response);
    final choices = decoded['choices'];
    if (choices is List && choices.isNotEmpty) {
      final choice = choices.first;
      final message = choice is Map ? choice['message'] : null;
      final content = message is Map ? message['content'] : null;
      if (content is String && content.trim().isNotEmpty) return content.trim();
    }
    throw ResearchProviderException('لم يُرجع المزود محتوى للموديل $model.');
  }

  Future<ResearchResult> _googleGenerate(
    String key,
    String prompt, {
    List<ChatAttachment> attachments = const [],
    required bool useSearch,
    bool jsonResponse = false,
    double temperature = 0.35,
    Duration requestTimeout = generationTimeout,
  }) async {
    final uri = Uri.https(
      'generativelanguage.googleapis.com',
      '/v1beta/models/$_googleModel:generateContent',
      {'key': key},
    );
    final parts = <Map<String, dynamic>>[
      {'text': prompt},
      for (final attachment in attachments)
        {
          'inline_data': {
            'mime_type': attachment.mimeType,
            'data': base64Encode(attachment.bytes),
          },
        },
    ];
    final body = <String, dynamic>{
      'system_instruction': {
        'parts': [
          {'text': _researchSystemInstruction},
        ],
      },
      'contents': [
        {'role': 'user', 'parts': parts},
      ],
      'generationConfig': {
        'temperature': temperature,
        'maxOutputTokens': maxOutputTokens,
        if (jsonResponse) 'responseMimeType': 'application/json',
      },
      if (useSearch)
        'tools': [
          {'google_search': <String, dynamic>{}},
        ],
    };
    final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(requestTimeout);
    } on TimeoutException {
      throw _StallTimeout(requestTimeout);
    }
    final decoded = _decodeResponse(response);
    final text = _googleText(decoded);
    if (text.isEmpty) {
      throw const ResearchProviderException('لم يُرجع Gemini محتوى.');
    }
    final candidates = decoded['candidates'];
    final grounding =
        candidates is List && candidates.isNotEmpty && candidates.first is Map
        ? (candidates.first as Map)['groundingMetadata']
        : null;
    final sources = _googleSources(grounding);
    final citedText = _applyGroundingCitations(text, grounding);
    return ResearchResult(
      text: citedText,
      sources: sources,
      verified: useSearch && sources.isNotEmpty,
      provider: 'google',
    );
  }

  Map<String, dynamic> _decodeResponse(http.Response response) {
    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw ResearchProviderException(
        'استجابة غير مفهومة من مزود البحث (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = decoded is Map && decoded['error'] is Map
          ? (decoded['error'] as Map)['message']?.toString()
          : null;
      throw ResearchProviderException(
        error ?? 'رفض مزود البحث الطلب (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const ResearchProviderException(
        'صيغة استجابة مزود البحث غير صالحة.',
      );
    }
    return decoded;
  }

  String _googleText(Map<String, dynamic> response) {
    final candidates = response['candidates'];
    if (candidates is! List || candidates.isEmpty || candidates.first is! Map) {
      return '';
    }
    final content = (candidates.first as Map)['content'];
    if (content is! Map || content['parts'] is! List) return '';
    return (content['parts'] as List)
        .whereType<Map>()
        .map((part) => part['text']?.toString() ?? '')
        .where((part) => part.isNotEmpty)
        .join();
  }

  List<ResearchSource> _googleSources(Object? metadata) {
    if (metadata is! Map || metadata['groundingChunks'] is! List) return [];
    final sources = <ResearchSource>[];
    for (final chunk in metadata['groundingChunks'] as List) {
      if (chunk is! Map || chunk['web'] is! Map) continue;
      final web = chunk['web'] as Map;
      final uri = web['uri']?.toString();
      final title = web['title']?.toString();
      final parsedUri = uri == null ? null : Uri.tryParse(uri);
      if (uri == null ||
          uri.isEmpty ||
          parsedUri == null ||
          !{'http', 'https'}.contains(parsedUri.scheme)) {
        continue;
      }
      sources.add(
        ResearchSource(
          title: title?.isNotEmpty == true ? title! : uri,
          uri: uri,
          type: 'official',
          kind: 'snippet',
          provider: 'google',
        ),
      );
    }
    return sources;
  }

  String _applyGroundingCitations(String text, Object? metadata) {
    if (metadata is! Map || metadata['groundingSupports'] is! List) return text;
    final annotations = <({int end, List<int> sources})>[];
    for (final support in metadata['groundingSupports'] as List) {
      if (support is! Map || support['segment'] is! Map) continue;
      final segment = support['segment'] as Map;
      final end = segment['endIndex'];
      final indices = support['groundingChunkIndices'];
      if (end is int && indices is List) {
        annotations.add((end: end, sources: indices.whereType<int>().toList()));
      }
    }
    annotations.sort((a, b) => b.end.compareTo(a.end));
    var result = text;
    for (final annotation in annotations) {
      if (annotation.end < 0 || annotation.end > result.length) continue;
      final marker = annotation.sources.map((index) => '[${index + 1}]').join();
      result =
          '${result.substring(0, annotation.end)}$marker'
          '${result.substring(annotation.end)}';
    }
    return result;
  }

  /// Exposes the deterministic reference/link sanitiser so a regression test can
  /// prove Engine 4's figure markers survive it.
  @visibleForTesting
  String sanitizeReferencesForExport(
    String text,
    List<ResearchSource> sources,
  ) => _sanitizeReferences(text, sources);

  String _sanitizeReferences(String text, List<ResearchSource> sources) {
    // Engine 4 figures (`![Caption](data:image/png;base64,…)` or
    // `![Caption](fig_1_…png)`) must survive the link sanitiser below, which
    // used to turn them into a bare `!Caption` line.
    final protected = PdfExporter.protectImageMarkers(text);
    final codeBlocks = <String>[];
    var result = protected.text.replaceAllMapped(
      RegExp(r'```[\s\S]*?```'),
      (match) {
        codeBlocks.add(match.group(0)!);
        return '___RESEARCH_CODE_${codeBlocks.length - 1}___';
      },
    );
    result = result
        .replaceAll('[بدون مؤلف]', '')
        .replaceAll(RegExp(r'\[\s*بدون\s*مؤلف\s*\]'), '')
        .replaceAll(RegExp(r'^\s*(?:⚠️|❗)[^\n]*$', multiLine: true), '')
        .replaceAll(
          RegExp(r'^\s*(?:تحذير|تنبيه)\s*[:：][^\n]*$', multiLine: true),
          '',
        )
        .replaceAll(RegExp(r'⚠️\s*\*\*مسودة غير موثقة:\*\*[^\n]*'), '')
        .replaceAll(
          RegExp(
            r'\n#{1,4}\s*أسئلة\s*(?:للمناقشة|مناقشة|المناقشة)[^\n]*\n(?:(?!\n#{1,3}\s)[\s\S])*',
          ),
          '',
        )
        .replaceAll(
          RegExp(
            r'\n#{1,4}\s*Discussion\s+Questions?[^\n]*\n(?:(?!\n#{1,3}\s)[\s\S])*',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(
          RegExp(
            r'\n(?:#{1,4}\s*)?(?:أسئلة|سؤال)[^\n]*(?:للمناقشة|المناقشة|للنقاش|النقاش)[^\n]*\n(?:(?!\n#{1,3}\s)[\s\S])*',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(
          RegExp(
            r'\n#{1,4}\s*(?:قائمة\s+)?(?:المراجع|المصادر|المراجع\s+والمصادر)[^\n]*\n(?:(?!\n#{1,3}\s)[\s\S])*',
            caseSensitive: false,
          ),
          '',
        );
    final allowedUris = sources
        .map((source) => source.uri)
        .whereType<String>()
        .toSet();
    result = result.replaceAllMapped(RegExp(r'\[([^\]]+)\]\(([^)\s]+)\)'), (
      match,
    ) {
      final label = match.group(1)!;
      final uri = match.group(2)!;
      return allowedUris.contains(uri) ? match.group(0)! : label;
    });
    result = result.replaceAllMapped(
      RegExp(r'https?://[^\s<>)\]]+'),
      (match) => allowedUris.contains(match.group(0)) ? match.group(0)! : '',
    );
    result = result.replaceAllMapped(RegExp(r'\[(\d+)\]'), (match) {
      final index = int.tryParse(match.group(1)!);
      return index != null && index > 0 && index <= sources.length
          ? match.group(0)!
          : '';
    });
    result = result.replaceAll(RegExp(r'[ \t]+\n'), '\n');
    result = result.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
    for (var index = 0; index < codeBlocks.length; index++) {
      result = result.replaceFirst(
        '___RESEARCH_CODE_${index}___',
        codeBlocks[index],
      );
    }
    return PdfExporter.restoreImageMarkers(result, protected.images);
  }

  static const String _researchSystemInstruction =
      'أنت مساعد بحثي دقيق. لا تدّعِ تصفح مصدر لم يتم تزويدك به، ولا تختلق '
      'روابط أو مراجع أو اقتباسات.';
}

/// A provider attempt that produced no response within the 90s stall watchdog.
/// It is never retried on the same key: the run fails over to the next key of
/// the same provider/tier first.
class _StallTimeout implements Exception {
  const _StallTimeout(this.limit);

  final Duration limit;

  @override
  String toString() =>
      'stalled: no response within ${limit.inSeconds}s';
}

class ResearchProviderException implements Exception {
  final String message;
  final int? statusCode;

  const ResearchProviderException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

/// Runtime health of providers and keys for the current research run.
///
/// A chapter that fails on one provider marks it unhealthy so the remaining
/// parallel chapters skip it instead of hammering dead hosts and aborting.
class _ProviderHealth {
  final Set<String> _unhealthyKeys = <String>{};
  final Set<ResearchProvider> _unhealthyProviders = <ResearchProvider>{};

  void reset() {
    _unhealthyKeys.clear();
    _unhealthyProviders.clear();
  }

  bool isProviderUnhealthy(ResearchProvider provider) =>
      _unhealthyProviders.contains(provider);

  List<String> healthyKeys(Iterable<String> keys) => [
    for (final key in keys)
      if (!_unhealthyKeys.contains(key)) key,
  ];

  void markKeyUnhealthy(String key) => _unhealthyKeys.add(key);

  void markProviderUnhealthy(ResearchProvider provider) =>
      _unhealthyProviders.add(provider);
}
