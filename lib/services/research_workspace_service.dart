import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// A silent, per-run scratch workspace on the device's temporary storage.
///
/// Nothing here is ever shown to the user: there is no dialog, no permission
/// prompt and no cleanup button. The folder is created when a research run
/// starts, holds the full harvested documents plus the ranked evidence
/// dossier, and is deleted as soon as the final report is saved.
class ResearchWorkspace {
  ResearchWorkspace({required this.runId, required this.root});

  /// Folder name prefix that identifies a workspace for the startup janitor.
  static const String prefix = 'zakerly_ws_';
  static const String rawPapersFolder = 'raw_papers';
  static const String userDocsFolder = 'user_docs';
  static const String dataFeedsFolder = 'data_feeds';
  static const String dossierFileName = 'evidence_dossier.json';

  final String runId;
  final Directory root;

  String get label => p.basename(root.path);

  Directory get rawPapers => Directory(p.join(root.path, rawPapersFolder));
  Directory get userDocs => Directory(p.join(root.path, userDocsFolder));
  Directory get dataFeeds => Directory(p.join(root.path, dataFeedsFolder));
  File get dossierFile => File(p.join(root.path, dossierFileName));

  Future<void> ensure() async {
    for (final directory in [root, rawPapers, userDocs, dataFeeds]) {
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }
    }
  }

  /// Stores one harvested document verbatim so the full text survives outside
  /// the prompt (30k–60k words per run).
  Future<File> writeRawPaper(String fileName, String text) =>
      _write(rawPapers, fileName, text);

  Future<File> writeDataFeed(String fileName, Object data) =>
      _write(dataFeeds, fileName, _encode(data));

  /// Stores one page of a user PDF as an indexed chunk
  /// (`[UserDoc-1, Page 7] ...`) inside `user_docs/`.
  Future<File> writeUserDocPage({
    required int documentIndex,
    required int page,
    required String text,
    String? pdfName,
    bool scanned = false,
  }) {
    final header = '[UserDoc-$documentIndex, Page $page]';
    final source = (pdfName ?? '').trim();
    final body = scanned
        ? '$header (scanned page — text recovered through the vision fallback)'
        : '$header ${text.trim()}';
    return _write(
      userDocs,
      'userdoc_${documentIndex}_page_${page.toString().padLeft(4, '0')}.txt',
      source.isEmpty ? body : '${'$header file: $source'}\n$body',
    );
  }

  Future<File> saveDossier(Object dossier) =>
      _write(root, dossierFileName, _encode(dossier));

  Future<int> storedWords() async {
    var words = 0;
    for (final directory in [rawPapers, userDocs]) {
      if (!await directory.exists()) continue;
      await for (final entity in directory.list()) {
        if (entity is! File) continue;
        try {
          final text = await entity.readAsString();
          words += _words(text).length;
        } on Object {
          continue;
        }
      }
    }
    return words;
  }

  /// Deletes the whole folder. Never throws: a failed delete must not fail a
  /// research run whose report is already saved (the janitor retries later).
  Future<void> dispose() async {
    try {
      if (await root.exists()) await root.delete(recursive: true);
    } on Object {
      // The startup janitor deletes whatever is left behind.
    }
  }

  Future<File> _write(Directory directory, String fileName, String content) async {
    if (!await directory.exists()) await directory.create(recursive: true);
    final file = File(p.join(directory.path, fileName));
    await file.writeAsString(content, flush: true);
    return file;
  }

  static String _encode(Object data) {
    try {
      return const JsonEncoder.withIndent('  ').convert(data);
    } on Object {
      return data.toString();
    }
  }

  static List<String> _words(String text) => text
      .split(RegExp(r'\s+'))
      .where((word) => word.trim().isNotEmpty)
      .toList(growable: false);
}

/// Creates, tracks and destroys [ResearchWorkspace]s.
///
/// The service is intentionally storage-agnostic: [rootDirectory] is injectable
/// so the janitor and the run lifecycle can be tested against a real temporary
/// folder without the platform plugin.
class ResearchWorkspaceService {
  ResearchWorkspaceService({Future<Directory> Function()? rootDirectory})
    : _rootDirectory = rootDirectory ?? getTemporaryDirectory;

  /// Orphaned workspaces older than this are removed on app launch.
  static const Duration maxOrphanAge = Duration(hours: 2);

  final Future<Directory> Function() _rootDirectory;
  final Map<String, ResearchWorkspace> _active = {};

  Future<ResearchWorkspace> start(String runId) async {
    final safeId = safeRunId(runId);
    final root = Directory(p.join((await _rootDirectory()).path, '${ResearchWorkspace.prefix}$safeId'));
    if (await root.exists()) await root.delete(recursive: true);
    final workspace = ResearchWorkspace(runId: safeId, root: root);
    await workspace.ensure();
    _active[safeId] = workspace;
    return workspace;
  }

  ResearchWorkspace? active(String runId) => _active[safeRunId(runId)];

  /// Engine 5 calls this the instant the final report is stored.
  Future<void> discard(String runId) async {
    final safeId = safeRunId(runId);
    final workspace = _active.remove(safeId);
    if (workspace != null) {
      await workspace.dispose();
      return;
    }
    try {
      final root = Directory(
        p.join((await _rootDirectory()).path, '${ResearchWorkspace.prefix}$safeId'),
      );
      if (await root.exists()) await root.delete(recursive: true);
    } on Object {
      // The janitor sweeps it up on the next launch.
    }
  }

  Future<void> discardAll() async {
    for (final runId in _active.keys.toList(growable: false)) {
      await _active.remove(runId)?.dispose();
    }
  }

  /// Silent startup janitor: deletes every `zakerly_ws_*` folder whose last
  /// write is older than [maxAge]. Returns the number of folders removed.
  static Future<int> runStartupJanitor({
    Duration maxAge = maxOrphanAge,
    Directory? root,
    DateTime Function()? clock,
  }) async {
    try {
      final directory = root ?? await getTemporaryDirectory();
      return await sweep(root: directory, maxAge: maxAge, clock: clock);
    } on Object {
      return 0;
    }
  }

  static Future<int> sweep({
    required Directory root,
    Duration maxAge = maxOrphanAge,
    DateTime Function()? clock,
  }) async {
    if (!await root.exists()) return 0;
    final cutoff = (clock ?? DateTime.now)().subtract(maxAge);
    var removed = 0;
    await for (final entity in root.list(followLinks: false)) {
      if (entity is! Directory) continue;
      if (!p.basename(entity.path).startsWith(ResearchWorkspace.prefix)) {
        continue;
      }
      try {
        final modified = await entity.stat().then((stat) => stat.modified);
        if (modified.isAfter(cutoff)) continue;
        await entity.delete(recursive: true);
        removed++;
      } on Object {
        continue;
      }
    }
    return removed;
  }

  /// Filesystem-safe run identifier shared by the folder name and the map key.
  static String safeRunId(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '-');
    if (cleaned.isEmpty) return 'run';
    return cleaned.length <= 96 ? cleaned : cleaned.substring(0, 96);
  }
}
