import 'dart:convert';
import 'dart:io';

import 'package:arabic_ai_tutor/utils/app_log.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemorySink implements AppLogSink {
  final List<String> lines = <String>[];

  @override
  Future<void> append(String line) async => lines.add(line);

  @override
  Future<void> clear() async => lines.clear();

  @override
  Future<String> readAll() async => lines.join('\n');
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('app_log_test');
    AppLog.debugReset();
  });

  tearDown(() async {
    AppLog.debugReset();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('the ring buffer keeps the newest 200 entries', () async {
    AppLog.debugSetSink(_MemorySink());
    for (var index = 0; index < 250; index++) {
      AppLog.info('chat', 'message $index');
    }
    await AppLog.flush();

    expect(AppLog.recent, hasLength(AppLog.maxEntries));
    expect(AppLog.recent.first.message, 'message 249');
    expect(AppLog.recent.last.message, 'message 50');
  });

  test('the file keeps two files and rotates at 256 KB', () async {
    AppLog.debugSetDirectoryProvider(() async => tempDir);
    final line = 'x' * 900;
    for (var index = 0; index < 400; index++) {
      AppLog.info('research', '$index $line');
    }
    await AppLog.flush();

    final current = File('${tempDir.path}/${AppLog.fileName}');
    final rotated = File('${tempDir.path}/${AppLog.rotatedFileName}');
    final files = tempDir
        .listSync()
        .whereType<File>()
        .map((file) => file.uri.pathSegments.last)
        .toList();

    expect(files, contains(AppLog.fileName));
    expect(files, contains(AppLog.rotatedFileName));
    expect(files, hasLength(2));
    expect(await current.length(), lessThanOrEqualTo(AppLog.maxFileBytes));
    expect(await rotated.length(), lessThanOrEqualTo(AppLog.maxFileBytes));
    expect(await rotated.length(), greaterThan(0));
  });

  test('every written line is one parseable JSON object', () async {
    AppLog.debugSetDirectoryProvider(() async => tempDir);
    AppLog.info('export', 'بدأ التصدير');
    AppLog.error('export', StateError('فشل'), stack: StackTrace.current);
    await AppLog.flush();

    final lines = (await File(
      '${tempDir.path}/${AppLog.fileName}',
    ).readAsLines()).where((line) => line.isNotEmpty).toList();
    expect(lines, hasLength(2));
    for (final line in lines) {
      final decoded = jsonDecode(line);
      expect(decoded, isA<Map<String, dynamic>>());
      final map = decoded as Map<String, dynamic>;
      expect(map.keys, containsAll(<String>['t', 'lvl', 'stage', 'provider', 'msg']));
      expect(DateTime.tryParse(map['t'] as String), isNotNull);
    }
    expect(jsonDecode(lines.first)['lvl'], 'info');
    expect(jsonDecode(lines.last)['lvl'], 'error');
  });

  test('clear empties memory and the file', () async {
    AppLog.debugSetDirectoryProvider(() async => tempDir);
    AppLog.error('chat', 'خطأ');
    await AppLog.flush();
    expect(AppLog.recent, isNotEmpty);

    await AppLog.clear();

    expect(AppLog.recent, isEmpty);
    final file = File('${tempDir.path}/${AppLog.fileName}');
    expect(await file.exists(), isFalse);
  });

  test('a failing documents directory degrades to memory only', () async {
    AppLog.debugSetDirectoryProvider(() async => throw const FileSystemException('boom'));

    AppLog.error('chat', 'خطأ لا يوقف التطبيق');
    await AppLog.flush();

    expect(AppLog.recent, hasLength(1));
    expect(AppLog.exportText(), contains('خطأ لا يوقف التطبيق'));
    expect(tempDir.listSync(), isEmpty);
  });

  test('exportText is newest first and parseable line by line', () async {
    AppLog.debugSetSink(_MemorySink());
    AppLog.info('a', 'first');
    AppLog.info('b', 'second');
    await AppLog.flush();

    final lines = AppLog.exportText().split('\n');
    expect(lines, hasLength(2));
    expect(jsonDecode(lines.first)['msg'], 'second');
    expect(jsonDecode(lines.last)['msg'], 'first');
  });
}
