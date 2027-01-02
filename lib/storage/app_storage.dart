import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import '../models/curriculum.dart';
import '../models/curriculum_subject.dart';
import '../models/skill.dart';
import '../utils/app_log.dart';

class AppStorage {
  static const String geminiKeyDefault = String.fromEnvironment(
    'GEMINI_API_KEY',
  );
  static const String _curriculumCacheKey = 'curriculum_json';
  static const String _curriculumUpdatedKey = 'curriculum_updated_at';
  static const String _researchLessonsKey = 'research_episodic_lessons';
  static const String _curriculumAutoSyncAttemptKey =
      'curriculum_auto_sync_attempt_at';
  static const String _curriculumFilesKey = 'curriculum_synced_files';
  static const String _migrationKey = 'storage_migration_v1';
  static const String _dictionaryIndexVersion = '3';

  /// Maximum number of keys stored per additive research provider
  /// (SambaNova, Mistral). Users typically hold 3–5 keys each.
  static const int maxResearchKeysPerProvider = 5;

  /// Splits, trims, de-duplicates and caps a multi-key research field. Keys may
  /// be separated by commas, semicolons, newlines or spaces, which is how the
  /// settings fields are pasted in practice.
  static List<String> normalizeResearchKeys(
    Object? value, {
    int maxKeys = maxResearchKeysPerProvider,
  }) {
    final keys = <String>[];
    for (final raw in (value?.toString() ?? '').split(RegExp(r'[\s,;]+'))) {
      final key = raw.trim();
      if (key.isEmpty || keys.contains(key)) continue;
      keys.add(key);
      if (keys.length >= maxKeys) break;
    }
    return List<String>.unmodifiable(keys);
  }
  static const String _repositoryRawBase =
      'https://raw.githubusercontent.com/AnasAymanAhmed/arabic-ai-tutor/main/';
  static final Uri _curriculumUrl = Uri.parse(
    '${_repositoryRawBase}curriculum.json',
  );
  static Future<Database>? _databaseFuture;
  static Future<void>? _migrationFuture;
  static Future<CurriculumSyncResult?>? _automaticSyncFuture;

  static Future<Database> get _database async {
    return _databaseFuture ??= _openDatabase();
  }

  static Future<Database> _openDatabase() async {
    final databasePath = path.join(
      await getDatabasesPath(),
      'arabic_ai_tutor.db',
    );
    return openDatabase(
      databasePath,
      version: 6,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE app_metadata (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE curriculum (
            id INTEGER PRIMARY KEY CHECK (id = 1),
            grade TEXT NOT NULL,
            tutor_prompt TEXT NOT NULL,
            debate_prompt TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE curriculum_lessons (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            subject TEXT NOT NULL,
            title TEXT NOT NULL,
            content TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE curriculum_books (
            path TEXT PRIMARY KEY,
            content TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE dictionary_index (
            normalized_key TEXT PRIMARY KEY,
            payload TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE chat_sessions (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            pinned INTEGER NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE chat_messages (
            session_id TEXT NOT NULL,
            position INTEGER NOT NULL,
            content TEXT NOT NULL,
            PRIMARY KEY (session_id, position)
          )
        ''');
        await db.execute('''
          CREATE TABLE skills (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            description TEXT NOT NULL,
            instructions TEXT NOT NULL,
            subject_id TEXT NOT NULL DEFAULT 'arabic',
            code TEXT NOT NULL,
            is_pinned INTEGER NOT NULL DEFAULT 0,
            icon TEXT NOT NULL DEFAULT 'auto_awesome'
          )
        ''');
        await db.execute(
          'CREATE UNIQUE INDEX skills_code_unique ON skills(code COLLATE NOCASE)',
        );
        await db.execute(
          'CREATE INDEX chat_sessions_pinned ON chat_sessions(pinned DESC)',
        );
        await _createResearchTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS skills (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              description TEXT NOT NULL,
              instructions TEXT NOT NULL,
              is_pinned INTEGER NOT NULL DEFAULT 0,
              icon TEXT NOT NULL DEFAULT 'auto_awesome'
            )
          ''');
        }
        if (oldVersion < 3) {
          await db.execute(
            "ALTER TABLE skills ADD COLUMN subject_id TEXT NOT NULL DEFAULT 'arabic'",
          );
          await db.execute(
            "ALTER TABLE skills ADD COLUMN code TEXT NOT NULL DEFAULT ''",
          );
          final existingSkills = await db.query(
            'skills',
            columns: ['id'],
            orderBy: 'rowid',
          );
          for (var index = 0; index < existingSkills.length; index++) {
            final skillId = existingSkills[index]['id'];
            await db.update(
              'skills',
              {'code': 'legacy_${(index + 1).toRadixString(36)}'},
              where: 'id = ?',
              whereArgs: [skillId],
            );
          }
          await db.execute(
            'CREATE UNIQUE INDEX skills_code_unique ON skills(code COLLATE NOCASE)',
          );
        }
        if (oldVersion < 4) {
          await _createResearchTables(db);
        }
        if (oldVersion < 5) {
          final columns = await db.rawQuery('PRAGMA table_info(research_runs)');
          final names = columns
              .map((column) => column['name']?.toString() ?? '')
              .toSet();
          if (!names.contains('package_json')) {
            await db.execute(
              "ALTER TABLE research_runs ADD COLUMN package_json TEXT NOT NULL DEFAULT ''",
            );
          }
          if (!names.contains('updated_at')) {
            await db.execute(
              "ALTER TABLE research_runs ADD COLUMN updated_at TEXT NOT NULL DEFAULT ''",
            );
          }
        }
        if (oldVersion < 6) {
          await _createResearchCheckpointTable(db);
        }
      },
    );
  }

  static Future<void> _createResearchCheckpointTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS research_checkpoints (
        run_id TEXT PRIMARY KEY,
        payload TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
  }

  static Future<void> _createResearchTables(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS research_runs (
        id TEXT PRIMARY KEY,
        session_id TEXT NOT NULL,
        prompt TEXT NOT NULL,
        path TEXT NOT NULL,
        depth TEXT NOT NULL,
        status TEXT NOT NULL,
        created_at TEXT NOT NULL,
        package_json TEXT NOT NULL DEFAULT '',
        updated_at TEXT NOT NULL DEFAULT ''
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS research_sources (
        run_id TEXT NOT NULL,
        position INTEGER NOT NULL,
        source_json TEXT NOT NULL,
        PRIMARY KEY (run_id, position),
        FOREIGN KEY (run_id) REFERENCES research_runs(id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS research_evidence (
        run_id TEXT NOT NULL,
        evidence_index INTEGER NOT NULL,
        evidence TEXT NOT NULL,
        PRIMARY KEY (run_id, evidence_index),
        FOREIGN KEY (run_id) REFERENCES research_runs(id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS research_runs_session ON research_runs(session_id, created_at DESC)',
    );
    await _createResearchCheckpointTable(db);
  }

  static Future<void> saveResearchRun({
    required String id,
    required String sessionId,
    required String prompt,
    required String path,
    required String depth,
    required String status,
    required List<Map<String, dynamic>> sources,
    required String evidence,
    String packageJson = '',
    List<Map<String, dynamic>> evidenceCards = const [],
  }) async {
    final db = await _database;
    final now = DateTime.now().toUtc().toIso8601String();
    await db.transaction((transaction) async {
      await transaction.insert(
        'research_runs',
        {
          'id': id,
          'session_id': sessionId,
          'prompt': prompt,
          'path': path,
          'depth': depth,
          'status': status,
          'created_at': now,
          'package_json': packageJson,
          'updated_at': now,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await transaction.delete(
        'research_sources',
        where: 'run_id = ?',
        whereArgs: [id],
      );
      await transaction.delete(
        'research_evidence',
        where: 'run_id = ?',
        whereArgs: [id],
      );
      for (var index = 0; index < sources.length; index++) {
        await transaction.insert('research_sources', {
          'run_id': id,
          'position': index + 1,
          'source_json': jsonEncode(sources[index]),
        });
      }
      if (evidence.isNotEmpty) {
        await transaction.insert('research_evidence', {
          'run_id': id,
          'evidence_index': 0,
          'evidence': jsonEncode({'type': 'evidence_text', 'text': evidence}),
        });
      }
      for (var index = 0; index < evidenceCards.length; index++) {
        await transaction.insert('research_evidence', {
          'run_id': id,
          'evidence_index': index + 1,
          'evidence': jsonEncode(evidenceCards[index]),
        });
      }
    });
  }

  /// Loads a persisted research run so an interrupted research can be
  /// resumed with its plan, evidence drawer and gaps intact.
  static Future<Map<String, dynamic>?> loadResearchRun(String id) async {
    final db = await _database;
    final runs = await db.query(
      'research_runs',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (runs.isEmpty) return null;
    final run = runs.first;
    final evidenceRows = await db.query(
      'research_evidence',
      where: 'run_id = ?',
      whereArgs: [id],
      orderBy: 'evidence_index ASC',
    );
    var evidenceText = '';
    final cards = <Map<String, dynamic>>[];
    for (final row in evidenceRows) {
      final encoded = row['evidence']?.toString() ?? '';
      if (encoded.isEmpty) continue;
      try {
        final decoded = jsonDecode(encoded);
        if (decoded is! Map) continue;
        if (decoded['type'] == 'evidence_text') {
          evidenceText = decoded['text']?.toString() ?? '';
        } else if (decoded['title'] is String) {
          cards.add(Map<String, dynamic>.from(decoded));
        }
      } on FormatException {
        continue;
      }
    }
    Map<String, dynamic>? package;
    final packageJson = run['package_json']?.toString() ?? '';
    if (packageJson.isNotEmpty) {
      try {
        final decoded = jsonDecode(packageJson);
        if (decoded is Map<String, dynamic>) package = decoded;
      } on FormatException {
        package = null;
      }
    }
    return {
      'id': run['id'],
      'prompt': run['prompt'],
      'path': run['path'],
      'depth': run['depth'],
      'status': run['status'],
      'package': package,
      'cards': cards,
      'evidence': evidenceText,
    };
  }

  /// Persists the JSON checkpoint of a five-engine academic run so an
  /// interrupted pipeline can resume from the last completed engine instead of
  /// rewriting finished sections.
  static Future<void> saveResearchCheckpoint({
    required String runId,
    required Map<String, dynamic> checkpoint,
  }) async {
    if (runId.trim().isEmpty) return;
    final db = await _database;
    await db.insert('research_checkpoints', {
      'run_id': runId,
      'payload': jsonEncode(checkpoint),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static Future<Map<String, dynamic>?> loadResearchCheckpoint(
    String runId,
  ) async {
    if (runId.trim().isEmpty) return null;
    final db = await _database;
    final rows = await db.query(
      'research_checkpoints',
      columns: ['payload'],
      where: 'run_id = ?',
      whereArgs: [runId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final encoded = rows.first['payload']?.toString() ?? '';
    if (encoded.isEmpty) return null;
    try {
      final decoded = jsonDecode(encoded);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static Future<void> clearResearchCheckpoint(String runId) async {
    if (runId.trim().isEmpty) return;
    final db = await _database;
    await db.delete(
      'research_checkpoints',
      where: 'run_id = ?',
      whereArgs: [runId],
    );
  }

  static Future<void> _ensureLegacyMigration() async {
    return _migrationFuture ??= _migrateLegacyData();
  }

  static Future<void> _migrateLegacyData() async {
    final prefs = await SharedPreferences.getInstance();
    final db = await _database;
    final alreadyMigrated = await db.query(
      'app_metadata',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [_migrationKey],
      limit: 1,
    );
    if (alreadyMigrated.isNotEmpty) {
      await _removeLegacyData(prefs);
      return;
    }

    final cachedJson = prefs.getString(_curriculumCacheKey);
    final legacySessions = prefs.getString('chat_sessions');
    final updatedAt = prefs.getString(_curriculumUpdatedKey);
    final syncedFiles = prefs.getStringList(_curriculumFilesKey);

    await db.transaction((transaction) async {
      if (cachedJson != null) {
        try {
          final decoded = jsonDecode(cachedJson);
          if (decoded is Map<String, dynamic>) {
            if (syncedFiles == null) {
              final content = CurriculumContent.fromJson(cachedJson);
              final books = Map<String, dynamic>.from(content.books);
              if (content.englishContent.isEmpty) {
                books['English.md'] = await rootBundle.loadString(
                  'books/English.md',
                );
              }
              if (content.scienceContent.isEmpty) {
                books['science.md'] = await rootBundle.loadString(
                  'books/science.md',
                );
              }
              decoded['books'] = books;
            }
            await _storeCurriculum(transaction, decoded);
          }
        } on FormatException catch (error) {
          AppLog.error('storage', error, message: 'تعذر ترحيل نسخة المنهج القديمة');
        }
      }

      if (legacySessions != null) {
        try {
          final decoded = jsonDecode(legacySessions);
          if (decoded is List) {
            for (final session in decoded.whereType<Map<String, dynamic>>()) {
              await _insertSession(transaction, session);
            }
          }
        } on FormatException catch (error) {
          AppLog.error('storage', error, message: 'تعذر ترحيل المحادثات القديمة');
        }
      }

      if (updatedAt != null) {
        await _setMetadata(transaction, _curriculumUpdatedKey, updatedAt);
      }
      if (syncedFiles != null) {
        await _setMetadata(
          transaction,
          _curriculumFilesKey,
          jsonEncode(syncedFiles),
        );
      }
      await _setMetadata(transaction, _migrationKey, '1');
    });

    await _removeLegacyData(prefs);
  }

  static Future<void> _removeLegacyData(SharedPreferences prefs) async {
    await prefs.remove(_curriculumCacheKey);
    await prefs.remove(_curriculumUpdatedKey);
    await prefs.remove(_curriculumFilesKey);
    await prefs.remove('chat_sessions');
  }

  static String resolveGeminiKey(Object? storedKey) =>
      _resolveApiKey(storedKey, geminiKeyDefault);

  static Future<DateTime?> loadCachedCurriculum() async {
    await _ensureLegacyMigration();
    final db = await _database;
    try {
      final content = await _readCurriculum(db);
      if (content == null) {
        await _loadBundledCurriculum(db);
      } else {
        final indexVersion = await _getMetadata(db, 'dictionary_index_version');
        final dictionaryRows = indexVersion == _dictionaryIndexVersion
            ? await db.query(
                'dictionary_index',
                columns: ['normalized_key', 'payload'],
              )
            : <Map<String, Object?>>[];
        AppCurriculum.activate(
          content,
          dictionaryIndex: [
          for (final row in dictionaryRows)
            {'key': row['normalized_key'], 'payload': row['payload']},
          ],
        );
        if (dictionaryRows.isEmpty) {
          await db.transaction((transaction) async {
            await _storeDictionaryIndex(transaction);
            await _setMetadata(
              transaction,
              'dictionary_index_version',
              _dictionaryIndexVersion,
            );
          });
        }
      }
    } on FormatException catch (error) {
      AppLog.error('storage', error, message: 'تعذر تحميل نسخة المنهج المحفوظة');
      await db.transaction((transaction) async {
        await transaction.delete('curriculum');
        await transaction.delete('curriculum_lessons');
        await transaction.delete('curriculum_books');
        await transaction.delete('dictionary_index');
        await transaction.delete(
          'app_metadata',
          where: 'key = ?',
          whereArgs: [_curriculumUpdatedKey],
        );
        await transaction.delete(
          'app_metadata',
          where: 'key = ?',
          whereArgs: [_curriculumFilesKey],
        );
      });
      await _loadBundledCurriculum(db);
    }
    final updatedAt = await _getMetadata(db, _curriculumUpdatedKey);
    return DateTime.tryParse(updatedAt ?? '');
  }

  static Future<void> _loadBundledCurriculum(Database db) async {
    final source = await rootBundle.loadString('curriculum.json');
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('يجب أن يكون المنهج المرفق كائن JSON.');
    }
    decoded['books'] = {
      'English.md': await rootBundle.loadString('books/English.md'),
      'science.md': await rootBundle.loadString('books/science.md'),
    };
    final content = CurriculumContent.fromJson(jsonEncode(decoded));
    await db.transaction((transaction) async {
      await _storeCurriculum(transaction, decoded);
    });
    AppCurriculum.activate(content);
    await db.transaction((transaction) async {
      await _storeDictionaryIndex(transaction);
      await _setMetadata(
        transaction,
        'dictionary_index_version',
        _dictionaryIndexVersion,
      );
    });
  }

  static Future<DateTime?> curriculumLastUpdated() async {
    await _ensureLegacyMigration();
    return DateTime.tryParse(
      await _getMetadata(await _database, _curriculumUpdatedKey) ?? '',
    );
  }

  static Future<List<String>> curriculumSyncedFiles() async {
    await _ensureLegacyMigration();
    final encoded = await _getMetadata(await _database, _curriculumFilesKey);
    if (encoded == null) return AppCurriculum.bookNames;
    final decoded = jsonDecode(encoded);
    return decoded is List
        ? decoded.whereType<String>().toList(growable: false)
        : AppCurriculum.bookNames;
  }

  static Future<CurriculumSyncResult> syncCurriculum() async {
    await _ensureLegacyMigration();
    final db = await _database;
    try {
      final curriculumJson = await _getText(_curriculumUrl, 'ملف المنهج');
      final remoteFiles = await _listCurriculumFiles('books');
      final contents = await Future.wait(
        remoteFiles.map((file) => _getText(file.downloadUrl, file.path)),
      );
      final decoded = jsonDecode(curriculumJson);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('يجب أن يكون المنهج المستلم كائن JSON.');
      }
      decoded['books'] = {
        for (var index = 0; index < remoteFiles.length; index++)
          remoteFiles[index].relativePath: contents[index],
      };
      final cachedJson = jsonEncode(decoded);
      final content = CurriculumContent.fromJson(cachedJson);
      final updatedAt = DateTime.now().toUtc();
      final files = remoteFiles
          .map((file) => file.relativePath)
          .toList(growable: false);
      await db.transaction((transaction) async {
        await _storeCurriculum(transaction, decoded);
        await _setMetadata(transaction, _curriculumFilesKey, jsonEncode(files));
        await _setMetadata(
          transaction,
          _curriculumUpdatedKey,
          updatedAt.toIso8601String(),
        );
      });
      AppCurriculum.activate(content);
      await db.transaction((transaction) async {
        await _storeDictionaryIndex(transaction);
        await _setMetadata(
          transaction,
          'dictionary_index_version',
          _dictionaryIndexVersion,
        );
      });
      return CurriculumSyncResult(updatedAt: updatedAt, files: files);
    } on _CurriculumSyncException catch (error) {
      return CurriculumSyncResult(error: error.message);
    } on TimeoutException {
      return const CurriculumSyncResult(
        error: 'انتهت مهلة الاتصال أثناء تحديث المنهج.',
      );
    } on http.ClientException catch (error) {
      return CurriculumSyncResult(error: 'تعذر الاتصال لتحديث المنهج: $error');
    } on FormatException catch (error) {
      return CurriculumSyncResult(error: 'ملف المنهج المستلم غير صالح: $error');
    }
  }

  /// Runs the automatic sync at most once per 24 hours; returns null when skipped.
  static Future<CurriculumSyncResult?> syncCurriculumIfDue() async {
    final inFlight = _automaticSyncFuture;
    if (inFlight != null) return inFlight;

    final future = _syncCurriculumIfDue();
    _automaticSyncFuture = future;
    try {
      return await future;
    } finally {
      _automaticSyncFuture = null;
    }
  }

  static Future<CurriculumSyncResult?> _syncCurriculumIfDue() async {
    await _ensureLegacyMigration();
    final db = await _database;
    final lastAttemptText = await _getMetadata(
      db,
      _curriculumAutoSyncAttemptKey,
    );
    final lastAttempt = DateTime.tryParse(lastAttemptText ?? '');
    final now = DateTime.now().toUtc();
    if (lastAttempt != null &&
        now.difference(lastAttempt) < const Duration(hours: 24)) {
      return null;
    }

    await _setMetadata(
      db,
      _curriculumAutoSyncAttemptKey,
      now.toIso8601String(),
    );
    return syncCurriculum();
  }

  static Future<List<_CurriculumFile>> _listCurriculumFiles(
    String initialPath,
  ) async {
    final files = <_CurriculumFile>[];

    Future<void> visitDirectory(String path) async {
      final uri = Uri.https(
        'api.github.com',
        '/repos/AnasAymanAhmed/arabic-ai-tutor/contents/$path',
        const {'ref': 'main'},
      );
      final response = await http
          .get(
        uri,
        headers: const {
          'Accept': 'application/vnd.github+json',
          'X-GitHub-Api-Version': '2022-11-28',
        },
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw _CurriculumSyncException(
          'تعذر استعراض ملفات المنهج (HTTP ${response.statusCode}).',
        );
      }
      final entries = jsonDecode(response.body);
      if (entries is! List) {
        throw const FormatException('استجابة GitHub لمجلد الكتب غير صالحة.');
      }
      for (final entry in entries) {
        if (entry is! Map<String, dynamic> || entry['path'] is! String) {
          continue;
        }
        final entryPath = entry['path'] as String;
        if (!entryPath.startsWith('$initialPath/')) {
          throw const FormatException('مسار ملف المنهج المستلم غير صالح.');
        }
        if (entry['type'] == 'dir') {
          await visitDirectory(entryPath);
          continue;
        }
        final lowerPath = entryPath.toLowerCase();
        if (entry['type'] != 'file' ||
            !(lowerPath.endsWith('.md') || lowerPath.endsWith('.json'))) {
          continue;
        }
        final rawUrl = entry['download_url'];
        if (rawUrl is! String) {
          throw _CurriculumSyncException(
            'لا يتوفر رابط تنزيل للملف ${entryPath.split('/').last}.',
          );
        }
        final downloadUrl = Uri.tryParse(rawUrl);
        if (downloadUrl == null ||
            downloadUrl.scheme != 'https' ||
            downloadUrl.host != 'raw.githubusercontent.com' ||
            !downloadUrl.path.startsWith('/AnasAymanAhmed/arabic-ai-tutor/')) {
          throw const _CurriculumSyncException(
            'رابط تنزيل أحد ملفات المنهج غير موثوق.',
          );
        }
        files.add(
          _CurriculumFile(
          path: entryPath,
          relativePath: entryPath.substring(initialPath.length + 1),
          downloadUrl: downloadUrl,
          ),
        );
      }
    }

    await visitDirectory(initialPath);
    files.sort((a, b) => a.path.compareTo(b.path));
    return files;
  }

  static Future<String> _getText(Uri uri, String label) async {
    final response = await http.get(uri).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw _CurriculumSyncException(
        'تعذر تنزيل $label (HTTP ${response.statusCode}).',
      );
    }
    return response.body;
  }

  static String _resolveApiKey(Object? storedKey, String fallback) {
    final key = storedKey?.toString().trim() ?? '';
    return key.isEmpty ? fallback : key;
  }

  static Future<void> _storeCurriculum(
    DatabaseExecutor executor,
    Map<String, dynamic> source,
  ) async {
    final content = CurriculumContent.fromJson(jsonEncode(source));
    final instructions = source['system_instructions'] as Map<String, dynamic>;
    final rawBooks = source['books'];
    await executor.delete('curriculum_lessons');
    await executor.delete('curriculum_books');
    await executor.delete('dictionary_index');
    await executor.insert('curriculum', {
        'id': 1,
        'grade': source['grade'] as String,
        'tutor_prompt': instructions['tutor'] as String,
        'debate_prompt': instructions['debate'] as String,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    final lessonBatch = executor.batch();
    for (final lesson in content.lessons) {
      lessonBatch.insert('curriculum_lessons', {
        'subject': lesson['subject'] as String,
        'title': lesson['title'] as String,
        'content': AppCurriculum.normalizeEscapedNewlines(
          lesson['content'] as String,
        ),
      });
    }
    if (content.lessons.isNotEmpty) await lessonBatch.commit(noResult: true);
    if (rawBooks is Map) {
      final bookBatch = executor.batch();
      var hasBooks = false;
      for (final entry in rawBooks.entries) {
        if (entry.key is String && entry.value is String) {
          bookBatch.insert('curriculum_books', {
            'path': entry.key as String,
            'content': AppCurriculum.normalizeEscapedNewlines(
              entry.value as String,
            ),
          });
          hasBooks = true;
        }
      }
      if (hasBooks) await bookBatch.commit(noResult: true);
    }
    if (content.lessons.isEmpty) {
      throw const FormatException('لا يحتوي المنهج على دروس.');
    }
  }

  static Future<CurriculumContent?> _readCurriculum(
    DatabaseExecutor executor,
  ) async {
    final curriculum = await executor.query(
      'curriculum',
      where: 'id = ?',
      whereArgs: [1],
      limit: 1,
    );
    if (curriculum.isEmpty) return null;
    final lessons = await executor.query('curriculum_lessons', orderBy: 'id');
    final books = await executor.query('curriculum_books', orderBy: 'path');
    final row = curriculum.first;
    return CurriculumContent(
      basePrompt: row['tutor_prompt'] as String,
      debatePrompt: row['debate_prompt'] as String,
      lessons: [
        for (final lesson in lessons)
          {
            'subject': lesson['subject'] as String,
            'title': lesson['title'] as String,
            'content': AppCurriculum.normalizeEscapedNewlines(
              lesson['content'] as String,
            ),
          },
      ],
      books: {
        for (final book in books)
          book['path'] as String: AppCurriculum.normalizeEscapedNewlines(
            book['content'] as String,
          ),
      },
    );
  }

  static Future<void> _storeDictionaryIndex(DatabaseExecutor executor) async {
    final entries = AppCurriculum.exportDictionaryIndex();
    await executor.delete('dictionary_index');
    final batch = executor.batch();
    for (final entry in entries) {
      batch.insert('dictionary_index', {
        'normalized_key': entry['key'],
        'payload': entry['payload'],
      });
    }
    if (entries.isNotEmpty) await batch.commit(noResult: true);
  }

  /// The recurring audit lessons Engine 5 learned on previous runs.
  static Future<List<String>> loadResearchEpisodicLessons() async {
    await _ensureLegacyMigration();
    final raw = await _getMetadata(await _database, _researchLessonsKey);
    if (raw == null || raw.trim().isEmpty) return const <String>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <String>[];
      return [
        for (final entry in decoded)
          if (entry is String && entry.trim().isNotEmpty) entry.trim(),
      ];
    } on FormatException {
      return const <String>[];
    }
  }

  static Future<void> saveResearchEpisodicLessons(List<String> lessons) async {
    await _ensureLegacyMigration();
    await _setMetadata(
      await _database,
      _researchLessonsKey,
      jsonEncode([
        for (final lesson in lessons)
          if (lesson.trim().isNotEmpty) lesson.trim(),
      ]),
    );
  }

  static Future<void> _setMetadata(
    DatabaseExecutor executor,
    String key,
    String value,
  ) => executor.insert('app_metadata', {
    'key': key,
    'value': value,
  }, conflictAlgorithm: ConflictAlgorithm.replace);

  static Future<String?> _getMetadata(
    DatabaseExecutor executor,
    String key,
  ) async {
    final rows = await executor.query(
      'app_metadata',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  static Future<void> _insertSession(
    DatabaseExecutor executor,
    Map<String, dynamic> session,
  ) async {
    final id = session['id'];
    final title = session['title'];
    final messages = session['messages'];
    if (id == null || title is! String || messages is! List) return;
    final sessionId = id.toString();
    await executor.insert('chat_sessions', {
        'id': sessionId,
        'title': title,
        'pinned': session['pinned'] == true ? 1 : 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await executor.delete(
      'chat_messages',
      where: 'session_id = ?',
      whereArgs: [sessionId],
    );
    for (var index = 0; index < messages.length; index++) {
      await executor.insert('chat_messages', {
        'session_id': sessionId,
        'position': index,
        'content': jsonEncode(messages[index]),
      });
    }
  }

  static Future<List<Map<String, dynamic>>> loadSessions() async {
    await _ensureLegacyMigration();
    final rows = await (await _database).query(
      'chat_sessions',
      orderBy: 'pinned DESC, rowid ASC',
    );
    final list = <Map<String, dynamic>>[
      for (final row in rows)
        {
          'id': row['id'],
          'title': row['title'],
          'pinned': (row['pinned'] as int) == 1,
          'messages': <Map<String, dynamic>>[],
          'messagesLoaded': false,
        },
    ];
    sortSessions(list);
    return list;
  }

  static Future<List<Map<String, dynamic>>> loadSessionMessages(
    String sessionId,
  ) async {
    await _ensureLegacyMigration();
    final rows = await (await _database).query(
      'chat_messages',
      columns: ['content'],
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'position',
    );
    return [
      for (final row in rows)
        Map<String, dynamic>.from(jsonDecode(row['content'] as String) as Map),
    ];
  }

  static void sortSessions(List<Map<String, dynamic>> list) {
    list.sort((a, b) {
      final pinA = (a['pinned'] ?? false) ? 1 : 0;
      final pinB = (b['pinned'] ?? false) ? 1 : 0;
      return pinB.compareTo(pinA);
    });
  }

  static Future<void> saveSession(
    Map<String, dynamic> session, {
    bool saveMessages = true,
  }) async {
    final id = session['id'];
    final title = session['title'];
    if (id == null || title is! String) return;
    await _ensureLegacyMigration();
    final db = await _database;
    await db.transaction((transaction) async {
      final sessionId = id.toString();
      final existing = await transaction.query(
        'chat_sessions',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [sessionId],
        limit: 1,
      );
      final values = {
        'id': sessionId,
        'title': title,
        'pinned': session['pinned'] == true ? 1 : 0,
      };
      if (existing.isEmpty) {
        await transaction.insert('chat_sessions', values);
      } else {
        await transaction.update(
          'chat_sessions',
          values,
          where: 'id = ?',
          whereArgs: [sessionId],
        );
      }

      final messages = session['messages'];
      if (saveMessages &&
          session['messagesLoaded'] == true &&
          messages is List) {
        await transaction.delete(
          'chat_messages',
          where: 'session_id = ?',
          whereArgs: [sessionId],
        );
        final batch = transaction.batch();
        for (var index = 0; index < messages.length; index++) {
          batch.insert('chat_messages', {
            'session_id': sessionId,
            'position': index,
            'content': jsonEncode(messages[index]),
          });
        }
        if (messages.isNotEmpty) await batch.commit(noResult: true);
      }
    });
  }

  static Future<void> deleteSession(String sessionId) async {
    await _ensureLegacyMigration();
    final db = await _database;
    await db.transaction((transaction) async {
      await transaction.delete(
        'chat_messages',
        where: 'session_id = ?',
        whereArgs: [sessionId],
      );
      await transaction.delete(
        'chat_sessions',
        where: 'id = ?',
        whereArgs: [sessionId],
      );
    });
  }

  static Future<void> clearSessions() async {
    await _ensureLegacyMigration();
    final db = await _database;
    await db.transaction((transaction) async {
      await transaction.delete('chat_messages');
      await transaction.delete('chat_sessions');
    });
  }

  static Future<String> loadDraft() async {
    await _ensureLegacyMigration();
    return await _getMetadata(await _database, 'input_draft') ?? '';
  }

  static Future<void> saveDraft(String draft) async {
    await _ensureLegacyMigration();
    await _setMetadata(await _database, 'input_draft', draft);
  }

  static Future<Map<String, dynamic>> loadSettings() async {
    await _ensureLegacyMigration();
    final prefs = await SharedPreferences.getInstance();
    final today = DateTime.now().toString().substring(0, 10);
    final savedDate = prefs.getString('usage_date') ?? today;
    int count = prefs.getInt('usage_count') ?? 0;
    if (savedDate != today) count = 0;

    return {
      'geminiGeneralKey': resolveGeminiKey(
        prefs.getString('geminiGeneralKey') ?? prefs.getString('geminiKey'),
      ),
      'geminiCurriculumKey1': prefs.getString('geminiCurriculumKey1') ?? '',
      'geminiCurriculumKey2': prefs.getString('geminiCurriculumKey2') ?? '',
      'researchGoogleKeys': prefs.getString('researchGoogleKeys') ?? '',
      'researchGroqKeys': prefs.getString('researchGroqKeys') ?? '',
      'researchOpenRouterKeys': prefs.getString('researchOpenRouterKeys') ?? '',
      'researchSambaNovaKeys': prefs.getString('researchSambaNovaKeys') ?? '',
      'researchMistralKeys': prefs.getString('researchMistralKeys') ?? '',
      'researchTavilyKeys': prefs.getString('researchTavilyKeys') ?? '',
      'researchPdfStyle': prefs.getString('researchPdfStyle') ?? '',
      'customInstruction': prefs.getString('customInstruction') ?? '',
      'replyLanguageEnglishSubjects':
          prefs.getString('replyLanguageEnglishSubjects') ?? '',
      'replyLanguageArabicSubjects':
          prefs.getString('replyLanguageArabicSubjects') ?? '',
      'replyLanguageGeneral': prefs.getString('replyLanguageGeneral') ?? '',
      'explanationStyle': prefs.getString('explanationStyle') ?? '',
      'isDark': prefs.getBool('isDark') ?? true,
      'chatFontSize': prefs.getDouble('chatFontSize') ?? 16.0,
      'offlineGpuEnabled': prefs.getBool('offline_gpu_enabled') ?? true,
      'usageCount': count,
      'usageDate': today,
      'curriculumLastUpdated': await _getMetadata(
        await _database,
        _curriculumUpdatedKey,
      ),
    };
  }

  static Future<void> saveSettings(Map<String, dynamic> settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'geminiGeneralKey',
      settings['geminiGeneralKey'] ?? '',
    );
    await prefs.setString(
      'geminiCurriculumKey1',
      settings['geminiCurriculumKey1'] ?? '',
    );
    await prefs.setString(
      'geminiCurriculumKey2',
      settings['geminiCurriculumKey2'] ?? '',
    );
    await prefs.setString(
      'researchGoogleKeys',
      settings['researchGoogleKeys'] ?? '',
    );
    await prefs.setString(
      'researchGroqKeys',
      settings['researchGroqKeys'] ?? '',
    );
    await prefs.setString(
      'researchOpenRouterKeys',
      settings['researchOpenRouterKeys'] ?? '',
    );
    await prefs.setString(
      'researchSambaNovaKeys',
      normalizeResearchKeys(settings['researchSambaNovaKeys']).join(','),
    );
    await prefs.setString(
      'researchMistralKeys',
      normalizeResearchKeys(settings['researchMistralKeys']).join(','),
    );
    await prefs.setString(
      'researchTavilyKeys',
      settings['researchTavilyKeys'] ?? '',
    );
    await prefs.setString(
      'researchPdfStyle',
      settings['researchPdfStyle'] ?? '',
    );
    await prefs.setString(
      'customInstruction',
      settings['customInstruction'] ?? '',
    );
    await prefs.setString(
      'replyLanguageEnglishSubjects',
      settings['replyLanguageEnglishSubjects'] ?? '',
    );
    await prefs.setString(
      'replyLanguageArabicSubjects',
      settings['replyLanguageArabicSubjects'] ?? '',
    );
    await prefs.setString(
      'replyLanguageGeneral',
      settings['replyLanguageGeneral'] ?? '',
    );
    await prefs.setString(
      'explanationStyle',
      settings['explanationStyle'] ?? '',
    );
    await prefs.setBool('isDark', settings['isDark'] ?? true);
    await prefs.setBool(
      'offline_gpu_enabled',
      settings['offlineGpuEnabled'] ?? true,
    );
    await prefs.setDouble(
      'chatFontSize',
      (settings['chatFontSize'] as num?)?.toDouble() ?? 16.0,
    );
    await prefs.setInt('usageCount', settings['usageCount'] ?? 0);
    await prefs.setString('usageDate', settings['usageDate'] ?? '');
  }

  static Future<String> getBookContentForSubject(String subjectId) async {
    await _ensureLegacyMigration();
    final subject = CurriculumSubject.byId(subjectId);
    final db = await _database;
    final rows = await db.query(
      'curriculum_books',
      columns: ['path', 'content'],
      orderBy: 'path',
    );
    final matched = <String>[];
    for (final row in rows) {
      final bookPath = row['path'] as String? ?? '';
      if (subject.matchesPath(bookPath)) {
        final content = row['content'] as String? ?? '';
        if (content.trim().isNotEmpty) {
          matched.add(AppCurriculum.normalizeEscapedNewlines(content));
        }
      }
    }
    return matched.join('\n\n');
  }

  static Future<String> getCourseContentForSubject(String subjectId) async {
    await _ensureLegacyMigration();
    final subject = CurriculumSubject.byId(subjectId);
    final db = await _database;
    final lessons = await db.query(
      'curriculum_lessons',
      columns: ['subject', 'title', 'content'],
      orderBy: 'id',
    );
    final books = await db.query(
      'curriculum_books',
      columns: ['path', 'content'],
      orderBy: 'path',
    );
    final matched = <String>[];
    for (final lesson in lessons) {
      final lessonSubject = lesson['subject'] as String? ?? '';
      if (!subject.matchesLessonSubject(lessonSubject)) continue;
      final title = (lesson['title'] as String? ?? '').trim();
      final content = AppCurriculum.normalizeEscapedNewlines(
        (lesson['content'] as String? ?? '').trim(),
      );
      if (content.isNotEmpty) {
        matched.add(title.isEmpty ? content : '$title\n$content');
      }
    }
    for (final book in books) {
      final bookPath = book['path'] as String? ?? '';
      if (!subject.matchesPath(bookPath)) continue;
      final content = AppCurriculum.normalizeEscapedNewlines(
        (book['content'] as String? ?? '').trim(),
      );
      if (content.isNotEmpty) matched.add(content);
    }
    return matched.join('\n\n');
  }

  /// Lightweight RAG lookup for offline mode: returns at most one short matching
  /// snippet (up to [maxCharacters]) from SQLite curriculum tables, or empty string.
  static Future<String> searchCurriculumSnippet(
    String query, {
    int maxCharacters = 250,
  }) async {
    final terms = AppCurriculum.searchTerms(query).take(6).toList();
    if (terms.isEmpty) return '';

    await _ensureLegacyMigration();
    final db = await _database;
    final rows = await db.query(
      'curriculum_lessons',
      columns: ['title', 'content'],
    );
    if (rows.isEmpty) return '';

    String bestText = '';
    var bestScore = 0;
    for (final row in rows) {
      final title = (row['title'] as String? ?? '').trim();
      final content = AppCurriculum.normalizeEscapedNewlines(
        (row['content'] as String? ?? '').trim(),
      );
      final combined = title.isEmpty ? content : '$title: $content';
      final normalizedText = AppCurriculum.normalizeSearchText(combined);
      final score = terms.where(normalizedText.contains).length;
      if (score > bestScore) {
        bestScore = score;
        bestText = combined;
      }
    }
    if (bestText.isEmpty) return '';
    return bestText.length <= maxCharacters
        ? bestText
        : bestText.substring(0, maxCharacters).trim();
  }

  static Future<List<Skill>> loadSkills() async {
    await _ensureLegacyMigration();
    final db = await _database;
    final rows = await db.query(
      'skills',
      orderBy: 'is_pinned DESC, rowid DESC',
    );
    return rows.map(Skill.fromMap).toList();
  }

  static Future<List<Skill>> loadPinnedSkills() async {
    await _ensureLegacyMigration();
    final db = await _database;
    final rows = await db.query(
      'skills',
      where: 'is_pinned = ?',
      whereArgs: [1],
      orderBy: 'rowid DESC',
    );
    return rows.map(Skill.fromMap).toList();
  }

  static Future<void> saveSkill(Skill skill) async {
    await _ensureLegacyMigration();
    final db = await _database;
    await db.transaction((transaction) async {
      final existing = await transaction.query(
        'skills',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [skill.id],
        limit: 1,
      );
      if (existing.isEmpty) {
        await transaction.insert(
          'skills',
          skill.toMap(),
          conflictAlgorithm: ConflictAlgorithm.abort,
        );
      } else {
        await transaction.update(
          'skills',
          skill.toMap(),
          where: 'id = ?',
          whereArgs: [skill.id],
          conflictAlgorithm: ConflictAlgorithm.abort,
        );
      }
    });
  }

  static Future<void> deleteSkill(String id) async {
    await _ensureLegacyMigration();
    final db = await _database;
    await db.delete('skills', where: 'id = ?', whereArgs: [id]);
  }

  static Future<void> toggleSkillPin(String id, bool isPinned) async {
    await _ensureLegacyMigration();
    final db = await _database;
    await db.update(
      'skills',
      {'is_pinned': isPinned ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}

class CurriculumSyncResult {
  final DateTime? updatedAt;
  final String? error;
  final List<String> files;

  const CurriculumSyncResult({
    this.updatedAt,
    this.error,
    this.files = const [],
  });

  bool get succeeded => updatedAt != null;
}

class _CurriculumFile {
  final String path;
  final String relativePath;
  final Uri downloadUrl;

  const _CurriculumFile({
    required this.path,
    required this.relativePath,
    required this.downloadUrl,
  });
}

class _CurriculumSyncException implements Exception {
  final String message;

  const _CurriculumSyncException(this.message);
}
