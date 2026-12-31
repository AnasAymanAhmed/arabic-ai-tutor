import 'dart:io';

import 'package:arabic_ai_tutor/services/research_workspace_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('zakerly_ws_test_');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  ResearchWorkspaceService service() =>
      ResearchWorkspaceService(rootDirectory: () async => root);

  test('creates the sandbox silently with all three folders', () async {
    final workspace = await service().start('chat-7-1700000000');

    expect(workspace.label, 'zakerly_ws_chat-7-1700000000');
    expect(await workspace.root.exists(), isTrue);
    expect(await workspace.rawPapers.exists(), isTrue);
    expect(await workspace.userDocs.exists(), isTrue);
    expect(await workspace.dataFeeds.exists(), isTrue);
  });

  test('writes page-indexed user document chunks inside user_docs', () async {
    final workspace = await service().start('run-pages');

    await workspace.writeUserDocPage(
      documentIndex: 1,
      page: 3,
      text: 'page three body',
      pdfName: 'paper.pdf',
    );
    await workspace.writeUserDocPage(
      documentIndex: 1,
      page: 4,
      text: '',
      pdfName: 'paper.pdf',
      scanned: true,
    );

    final files =
        (await workspace.userDocs.list().toList()).whereType<File>().toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    expect(files, hasLength(2));
    final first = await files.first.readAsString();
    expect(first, contains('[UserDoc-1, Page 3]'));
    expect(first, contains('page three body'));
    final second = await files.last.readAsString();
    expect(second, contains('[UserDoc-1, Page 4]'));
    expect(second, contains('vision fallback'));
  });

  test(
    'stores full texts and data feeds and counts the stored words',
    () async {
      final workspace = await service().start('run-wordcount');

      await workspace.writeRawPaper('ar5iv_000.txt', 'alpha beta gamma delta');
      await workspace.writeDataFeed('harvest_index.json', {'documents': 1});
      await workspace.writeUserDocPage(
        documentIndex: 1,
        page: 1,
        text: 'one two three',
      );

      // Body words plus the one-line `[UserDoc-1, Page 1]` provenance header.
      expect(await workspace.storedWords(), 10);
      final feed = await File('${workspace.dataFeeds.path}/harvest_index.json')
          .readAsString();
      expect(feed, contains('"documents": 1'));
    },
  );

  test('the dossier is written at the workspace root', () async {
    final workspace = await service().start('run-dossier');

    await workspace.saveDossier({'topic': 'solar', 'chunks': <Object>[]});

    expect(await workspace.dossierFile.exists(), isTrue);
    expect(await workspace.dossierFile.readAsString(), contains('solar'));
  });

  test('Engine 5 self-destructs the whole folder', () async {
    final serviceUnderTest = service();
    final workspace = await serviceUnderTest.start('run-destruct');
    expect(await workspace.root.exists(), isTrue);

    await serviceUnderTest.discard('run-destruct');

    expect(await workspace.root.exists(), isFalse);
    expect(serviceUnderTest.active('run-destruct'), isNull);
  });

  test(
    'discard also removes a workspace that is not tracked in memory',
    () async {
      final stale = Directory('${root.path}/zakerly_ws_crashed')
        ..createSync(recursive: true);

      await service().discard('crashed');

      expect(stale.existsSync(), isFalse);
    },
  );

  test('start replaces a leftover folder for the same run id', () async {
    final leftover = Directory('${root.path}/zakerly_ws_same')
      ..createSync(recursive: true);
    File('${leftover.path}/old.txt').writeAsStringSync('stale');

    final workspace = await service().start('same');

    expect(File('${leftover.path}/old.txt').existsSync(), isFalse);
    expect(await workspace.rawPapers.exists(), isTrue);
  });

  test('the janitor keeps fresh folders and deletes only old ones', () async {
    final fresh = Directory('${root.path}/zakerly_ws_fresh')
      ..createSync(recursive: true);
    final old = Directory('${root.path}/zakerly_ws_old')
      ..createSync(recursive: true);
    final unrelated = Directory('${root.path}/not_a_workspace')
      ..createSync(recursive: true);

    expect(await ResearchWorkspaceService.sweep(root: root), 0);
    expect(fresh.existsSync(), isTrue);

    // Moving the clock forward past the 2-hour window makes both workspaces
    // orphaned, exactly as if a run had crashed two hours ago.
    final removed = await ResearchWorkspaceService.sweep(
      root: root,
      clock: () => DateTime.now().add(const Duration(hours: 3)),
    );

    expect(removed, 2);
    expect(fresh.existsSync(), isFalse);
    expect(old.existsSync(), isFalse);
    expect(unrelated.existsSync(), isTrue);
  });

  test('the startup janitor never throws without the storage plugin', () async {
    expect(await ResearchWorkspaceService.runStartupJanitor(), 0);
  });

  test('run ids are sanitised for the filesystem', () {
    expect(ResearchWorkspaceService.safeRunId('chat 1/2:3'), 'chat-1-2-3');
    expect(ResearchWorkspaceService.safeRunId('   '), 'run');
    expect(ResearchWorkspaceService.safeRunId('x' * 200).length, 96);
  });
}
