import 'dart:convert';

import '../../storage/app_storage.dart';
import '../academic_high_pipeline.dart';

/// The five sequential engines of the Academic HIGH autopilot.
enum AcademicEngine {
  literature('البحث والتوثيق'),
  foundations('التأسيس وعقد الرموز'),
  mathematics('الرياضيات والخوارزميات'),
  experiments('التجارب والتنفيذ'),
  verification('التدقيق والإخراج');

  const AcademicEngine(this.label);

  final String label;

  static AcademicEngine? tryParse(String? raw) {
    final value = raw?.trim().toLowerCase() ?? '';
    for (final engine in values) {
      if (engine.name == value) return engine;
    }
    return null;
  }
}

/// JSON checkpoint written to [AppStorage] after every completed engine.
///
/// The checkpoint is intentionally plain JSON: an interrupted run can be
/// resumed from the last completed engine even after an app restart, and the
/// finished sections are never regenerated.
class EngineCheckpoint {
  final String runId;
  final String prompt;
  final String plan;
  final Set<AcademicEngine> completedEngines;
  final Map<int, String> sections;
  final Map<String, dynamic> contract;
  final Map<String, dynamic> experiments;
  final String? executiveSummary;
  final String updatedAt;

  const EngineCheckpoint({
    required this.runId,
    required this.prompt,
    required this.plan,
    this.completedEngines = const {},
    this.sections = const {},
    this.contract = const {},
    this.experiments = const {},
    this.executiveSummary,
    this.updatedAt = '',
  });

  factory EngineCheckpoint.start({
    required String runId,
    required String prompt,
    required String plan,
  }) => EngineCheckpoint(
    runId: runId,
    prompt: prompt,
    plan: plan,
    updatedAt: DateTime.now().toUtc().toIso8601String(),
  );

  bool get isEmpty => completedEngines.isEmpty && sections.isEmpty;

  EngineCheckpoint copyWith({
    Set<AcademicEngine>? completedEngines,
    Map<int, String>? sections,
    Map<String, dynamic>? contract,
    Map<String, dynamic>? experiments,
    String? executiveSummary,
  }) => EngineCheckpoint(
    runId: runId,
    prompt: prompt,
    plan: plan,
    completedEngines: completedEngines ?? this.completedEngines,
    sections: sections ?? this.sections,
    contract: contract ?? this.contract,
    experiments: experiments ?? this.experiments,
    executiveSummary: executiveSummary ?? this.executiveSummary,
    updatedAt: DateTime.now().toUtc().toIso8601String(),
  );

  EngineCheckpoint complete(AcademicEngine engine) =>
      copyWith(completedEngines: {...completedEngines, engine});

  bool isComplete(AcademicEngine engine) => completedEngines.contains(engine);

  /// Rebuilds the locked contract from a checkpoint so a resumed run keeps the
  /// exact symbols and section scopes the interrupted run had approved.
  ModelContract? restoreContract() {
    if (contract.isEmpty) return null;
    final symbols = <String, String>{};
    final rawSymbols = contract['symbols'];
    if (rawSymbols is Map) {
      for (final entry in rawSymbols.entries) {
        final key = entry.key?.toString().trim() ?? '';
        final value = entry.value?.toString().trim() ?? '';
        if (key.isNotEmpty && value.isNotEmpty) symbols[key] = value;
      }
    }
    final scopes = <ChapterScope>[];
    final rawScopes = contract['scopes'];
    if (rawScopes is List) {
      for (final raw in rawScopes) {
        final scope = ChapterScope.tryParse(raw);
        if (scope != null) scopes.add(scope);
      }
    }
    if (symbols.isEmpty && scopes.isEmpty) return null;
    return ModelContract(
      modelForm: contract['modelForm']?.toString() ?? 'additive',
      symbols: symbols,
      observationEquation: contract['observationEquation']?.toString() ?? '',
      stateEquation: contract['stateEquation']?.toString() ?? '',
      scopes: scopes,
      generatedByModel: false,
    );
  }

  Map<String, dynamic> toJson() => {
    'runId': runId,
    'prompt': prompt,
    'plan': plan,
    'completedEngines': [for (final engine in completedEngines) engine.name],
    'sections': {
      for (final entry in sections.entries) '${entry.key}': entry.value,
    },
    'contract': contract,
    'experiments': experiments,
    if (executiveSummary != null) 'executiveSummary': executiveSummary,
    'updatedAt': updatedAt,
  };

  factory EngineCheckpoint.fromJson(Map<String, dynamic> json) {
    final sections = <int, String>{};
    final rawSections = json['sections'];
    if (rawSections is Map) {
      for (final entry in rawSections.entries) {
        final index = int.tryParse('${entry.key}');
        final text = entry.value?.toString() ?? '';
        if (index != null && index >= 0 && text.trim().isNotEmpty) {
          sections[index] = text;
        }
      }
    }
    final engines = <AcademicEngine>{};
    final rawEngines = json['completedEngines'];
    if (rawEngines is List) {
      for (final raw in rawEngines) {
        final engine = AcademicEngine.tryParse(raw?.toString());
        if (engine != null) engines.add(engine);
      }
    }
    return EngineCheckpoint(
      runId: json['runId']?.toString() ?? '',
      prompt: json['prompt']?.toString() ?? '',
      plan: json['plan']?.toString() ?? '',
      completedEngines: engines,
      sections: sections,
      contract: _asMap(json['contract']),
      experiments: _asMap(json['experiments']),
      executiveSummary: json['executiveSummary']?.toString(),
      updatedAt: json['updatedAt']?.toString() ?? '',
    );
  }

  static Map<String, dynamic> _asMap(Object? raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return const {};
  }
}

/// Thin persistence façade over [AppStorage] that never lets a storage failure
/// break the research pipeline (the checkpoint is a recovery aid, not a hard
/// requirement).
class EngineCheckpointStore {
  const EngineCheckpointStore();

  Future<EngineCheckpoint?> load(String runId) async {
    if (runId.trim().isEmpty) return null;
    try {
      final raw = await AppStorage.loadResearchCheckpoint(runId);
      return raw == null ? null : EngineCheckpoint.fromJson(raw);
    } on Object {
      return null;
    }
  }

  Future<void> save(EngineCheckpoint checkpoint) async {
    if (checkpoint.runId.trim().isEmpty) return;
    try {
      await AppStorage.saveResearchCheckpoint(
        runId: checkpoint.runId,
        checkpoint: checkpoint.toJson(),
      );
    } on Object {
      // A missing sqflite plugin (unit tests) or a locked database must not
      // abort a run that already produced its sections.
    }
  }

  Future<void> clear(String runId) async {
    if (runId.trim().isEmpty) return;
    try {
      await AppStorage.clearResearchCheckpoint(runId);
    } on Object {
      // Best-effort cleanup only.
    }
  }

  static String encode(EngineCheckpoint checkpoint) =>
      jsonEncode(checkpoint.toJson());
}
