import 'dart:io';

import 'package:arabic_ai_tutor/constants/engine_figures.dart';
import 'package:arabic_ai_tutor/constants/research_limits.dart';
import 'package:arabic_ai_tutor/models/research_export_action.dart';
import 'package:arabic_ai_tutor/utils/html_text.dart';
import 'package:arabic_ai_tutor/utils/math_symbols.dart';
import 'package:flutter_test/flutter_test.dart';

/// Guards the single-source-of-truth homes introduced by task 1: a figure
/// name, an export action id, a wall-clock literal or a moved helper may not
/// be re-typed anywhere else under `lib/`.
///
/// The scan reads the files from disk, so a reintroduced literal fails even
/// when it still compiles.
const _figuresHome = 'lib/constants/engine_figures.dart';
const _actionsHome = 'lib/models/research_export_action.dart';
const _limitsHome = 'lib/constants/research_limits.dart';
const _htmlTextHome = 'lib/utils/html_text.dart';
const _mathSymbolsHome = 'lib/utils/math_symbols.dart';

const _figureNames = [
  'fig_1_forecast_uncertainty.png',
  'fig_2_baseline_ablation_bench.png',
  'fig_3_calibration_residuals.png',
];

const _actionIds = [
  'edit-plan',
  'execute-plan',
  'approve-plan',
  'stop-research',
  'resume-missing',
  'extend-evidence',
  'export-pdf',
  'export-pdf-standard',
  'export-pdf-luxury',
  'export-word',
  'share-file',
];

final _wallClockLiteral = RegExp(
  r'Duration\(\s*seconds:\s*(?:240|180|90|45)\s*\)',
);

/// Helpers that now live in one place. A private copy may only survive in the
/// files listed here, each of which differs from the shared implementation.
const _retiredHelpers = <String, Set<String>>{
  '_decodeEntities': {
    'lib/services/pdf_exporter.dart',
    'lib/services/research_error_registry.dart',
  },
  '_escape': {'lib/services/research_error_registry.dart'},
  '_wordCount': {},
  '_truncate': {},
  '_baseSymbol': {
    'lib/services/engines/mathematics_engine.dart',
    'lib/services/verification_editor_service.dart',
  },
  '_cell': {'lib/services/research_audit.dart'},
  '_normalize': {
    'lib/models/research_evidence_drawer.dart',
    'lib/services/curriculum_context_service.dart',
  },
  '_clean': {
    'lib/utils/api_key_parser.dart',
    'lib/services/research_search_providers.dart',
  },
  '_xmlText': {
    'lib/services/research_fulltext_harvester.dart',
    'lib/services/research_search_providers.dart',
  },
};

const _movedHelpers = <String, String>{
  'decodeHtmlEntities': _htmlTextHome,
  'escapeHtmlText': _htmlTextHome,
  'countWords': _htmlTextHome,
  'htmlCellText': _htmlTextHome,
  'truncateText': _htmlTextHome,
  'stripSymbolDecorations': _mathSymbolsHome,
};

List<String> _libSources() {
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .map((file) => file.path.replaceAll(r'\', '/'))
      .where((path) => path.endsWith('.dart'))
      .toList();
  expect(files, isNotEmpty, reason: 'lib/ must contain Dart sources');
  return files..sort();
}

/// Reports `<path>:<line>: <needle>` for every hit outside [allowed].
List<String> _hits(String needle, Set<String> allowed) {
  final hits = <String>[];
  for (final path in _libSources()) {
    if (allowed.contains(path)) continue;
    final lines = File(path).readAsLinesSync();
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].contains(needle)) hits.add('$path:${i + 1}: $needle');
    }
  }
  return hits;
}

/// Reports every declaration of [name] outside [allowed].
List<String> _declarations(String name, Set<String> allowed) {
  final pattern = RegExp(
    r'\b(?:String|int|bool|double|void)\s+' + RegExp.escape(name) + r'\s*\(',
  );
  final hits = <String>[];
  for (final path in _libSources()) {
    if (allowed.contains(path)) continue;
    final lines = File(path).readAsLinesSync();
    for (var i = 0; i < lines.length; i++) {
      if (pattern.hasMatch(lines[i])) hits.add('$path:${i + 1}: $name');
    }
  }
  return hits;
}

void main() {
  test('the constants files hold the real values', () {
    expect(EngineFigures.publication, _figureNames);
    expect(EngineFigures.forecastUncertainty, _figureNames.first);
    expect(
      [
        ResearchExportAction.editPlan,
        ResearchExportAction.executePlan,
        ResearchExportAction.approvePlan,
        ResearchExportAction.stopResearch,
        ResearchExportAction.resumeMissing,
        ResearchExportAction.extendEvidence,
        ResearchExportAction.exportPdf,
        ResearchExportAction.exportPdfStandard,
        ResearchExportAction.exportPdfLuxury,
        ResearchExportAction.exportWord,
        ResearchExportAction.shareFile,
      ],
      _actionIds,
    );
    expect(ResearchLimits.chapterTimeout, const Duration(seconds: 240));
    expect(ResearchLimits.generationTimeout, const Duration(seconds: 240));
    expect(ResearchLimits.stallWatchdog, const Duration(seconds: 90));
    expect(ResearchLimits.selfHealingTimeout, const Duration(seconds: 90));
    expect(ResearchLimits.pythonRunTimeout, const Duration(seconds: 45));
    expect(ResearchLimits.searchTimeout, const Duration(seconds: 45));
    expect(ResearchLimits.experimentsTimeout, const Duration(seconds: 180));
    expect(
      ResearchLimits.experimentsExecutionTimeout,
      const Duration(seconds: 45),
    );
    expect(ResearchLimits.maxOutputTokens, 8192);
    expect(ResearchLimits.seed, 42);
    expect(decodeHtmlEntities('&amp;lt;'), '&lt;');
    expect(escapeHtmlText('<"&>'), '&lt;&quot;&amp;&gt;');
    expect(countWords('  a b  c '), 3);
    expect(truncateText('x', 10), 'x');
    expect(htmlCellText('a  b', 10), 'a b');
    expect(stripSymbolDecorations(r'\sigma_{t}^{2}'), 'sigma');
  });

  test('Engine 4 figure names live only in engine_figures.dart', () {
    for (final name in _figureNames) {
      expect(_hits(name, {_figuresHome}), isEmpty, reason: name);
    }
  });

  test('export action ids live only in research_export_action.dart', () {
    for (final id in _actionIds) {
      // Quoted so `export-pdf` never matches `export-pdf-standard`.
      expect(_hits("'$id'", {_actionsHome}), isEmpty, reason: id);
    }
  });

  test('wall-clock literals live only in research_limits.dart', () {
    final offenders = <String>[];
    for (final path in _libSources()) {
      if (path == _limitsHome) continue;
      final lines = File(path).readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (_wallClockLiteral.hasMatch(lines[i])) {
          offenders.add('$path:${i + 1}: ${lines[i].trim()}');
        }
      }
    }
    expect(offenders, isEmpty);
  });

  test('moved helpers are declared only in their new home', () {
    for (final entry in _movedHelpers.entries) {
      expect(
        _declarations(entry.key, {entry.value}),
        isEmpty,
        reason: '${entry.key} belongs in ${entry.value}',
      );
    }
  });

  test('replaced private helpers are gone outside the allow-list', () {
    for (final entry in _retiredHelpers.entries) {
      expect(
        _declarations(entry.key, entry.value),
        isEmpty,
        reason: '${entry.key} was merged into lib/utils/',
      );
    }
  });
}
