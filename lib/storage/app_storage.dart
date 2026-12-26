import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/curriculum.dart';

class AppStorage {
  static const String geminiKeyDefault = String.fromEnvironment('GEMINI_API_KEY');
  static const String groqKeyDefault = String.fromEnvironment('GROQ_API_KEY');
  static const String _curriculumCacheKey = 'curriculum_json';
  static const String _curriculumUpdatedKey = 'curriculum_updated_at';
  static const String _curriculumFilesKey = 'curriculum_synced_files';
  static const String _repositoryRawBase =
      'https://raw.githubusercontent.com/AnasAymanAhmed/arabic-ai-tutor/main/';
  static final Uri _curriculumUrl = Uri.parse('${_repositoryRawBase}curriculum.json');

  static String resolveGeminiKey(Object? storedKey) => _resolveApiKey(storedKey, geminiKeyDefault);
  static String resolveGroqKey(Object? storedKey) => _resolveApiKey(storedKey, groqKeyDefault);

  static Future<DateTime?> loadCachedCurriculum() async {
    final prefs = await SharedPreferences.getInstance();
    final cachedJson = prefs.getString(_curriculumCacheKey);
    if (cachedJson != null) {
      try {
        var content = CurriculumContent.fromJson(cachedJson);
        var decoded = jsonDecode(cachedJson) as Map<String, dynamic>;
        final previouslySyncedFiles = prefs.getStringList(_curriculumFilesKey);
        if (previouslySyncedFiles == null) {
          final books = Map<String, dynamic>.from(content.books);
          if (content.englishContent.isEmpty) {
            books['English.md'] = await rootBundle.loadString('books/English.md');
          }
          if (content.scienceContent.isEmpty) {
            books['science.md'] = await rootBundle.loadString('books/science.md');
          }
          decoded['books'] = books;
          final migratedJson = jsonEncode(decoded);
          content = CurriculumContent.fromJson(migratedJson);
          await prefs.setString(_curriculumCacheKey, migratedJson);
        }
        AppCurriculum.activate(content);
      } on FormatException catch (error) {
        debugPrint('تعذر تحميل نسخة المنهج المحفوظة: $error');
        await prefs.remove(_curriculumCacheKey);
        await prefs.remove(_curriculumUpdatedKey);
        await prefs.remove(_curriculumFilesKey);
        await _loadBundledCurriculum();
      }
    } else {
      await _loadBundledCurriculum();
    }
    return DateTime.tryParse(prefs.getString(_curriculumUpdatedKey) ?? '');
  }

  static Future<void> _loadBundledCurriculum() async {
    final source = await rootBundle.loadString('curriculum.json');
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('يجب أن يكون المنهج المرفق كائن JSON.');
    }
    decoded['books'] = {
      'English.md': await rootBundle.loadString('books/English.md'),
      'science.md': await rootBundle.loadString('books/science.md'),
    };
    AppCurriculum.activate(CurriculumContent.fromJson(jsonEncode(decoded)));
  }

  static Future<DateTime?> curriculumLastUpdated() async {
    final prefs = await SharedPreferences.getInstance();
    return DateTime.tryParse(prefs.getString(_curriculumUpdatedKey) ?? '');
  }

  static Future<List<String>> curriculumSyncedFiles() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_curriculumFilesKey) ?? AppCurriculum.bookNames;
  }

  static Future<CurriculumSyncResult> syncCurriculum() async {
    final prefs = await SharedPreferences.getInstance();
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
      await prefs.setString(_curriculumCacheKey, cachedJson);
      final files = remoteFiles.map((file) => file.relativePath).toList(growable: false);
      await prefs.setStringList(_curriculumFilesKey, files);
      await prefs.setString(_curriculumUpdatedKey, updatedAt.toIso8601String());
      AppCurriculum.activate(content);
      return CurriculumSyncResult(updatedAt: updatedAt, files: files);
    } on _CurriculumSyncException catch (error) {
      return CurriculumSyncResult(error: error.message);
    } on TimeoutException {
      return const CurriculumSyncResult(error: 'انتهت مهلة الاتصال أثناء تحديث المنهج.');
    } on http.ClientException catch (error) {
      return CurriculumSyncResult(error: 'تعذر الاتصال لتحديث المنهج: $error');
    } on FormatException catch (error) {
      return CurriculumSyncResult(error: 'ملف المنهج المستلم غير صالح: $error');
    }
  }

  static Future<List<_CurriculumFile>> _listCurriculumFiles(String initialPath) async {
    final files = <_CurriculumFile>[];

    Future<void> visitDirectory(String path) async {
      final uri = Uri.https(
        'api.github.com',
        '/repos/AnasAymanAhmed/arabic-ai-tutor/contents/$path',
        const {'ref': 'main'},
      );
      final response = await http.get(
        uri,
        headers: const {
          'Accept': 'application/vnd.github+json',
          'X-GitHub-Api-Version': '2022-11-28',
        },
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw _CurriculumSyncException('تعذر استعراض ملفات المنهج (HTTP ${response.statusCode}).');
      }
      final entries = jsonDecode(response.body);
      if (entries is! List) {
        throw const FormatException('استجابة GitHub لمجلد الكتب غير صالحة.');
      }
      for (final entry in entries) {
        if (entry is! Map<String, dynamic> || entry['path'] is! String) continue;
        final entryPath = entry['path'] as String;
        if (!entryPath.startsWith('$initialPath/')) {
          throw const FormatException('مسار ملف المنهج المستلم غير صالح.');
        }
        if (entry['type'] == 'dir') {
          await visitDirectory(entryPath);
          continue;
        }
        final lowerPath = entryPath.toLowerCase();
        if (entry['type'] != 'file' || !(lowerPath.endsWith('.md') || lowerPath.endsWith('.json'))) continue;
        final rawUrl = entry['download_url'];
        if (rawUrl is! String) {
          throw _CurriculumSyncException('لا يتوفر رابط تنزيل للملف ${entryPath.split('/').last}.');
        }
        final downloadUrl = Uri.tryParse(rawUrl);
        if (downloadUrl == null ||
            downloadUrl.scheme != 'https' ||
            downloadUrl.host != 'raw.githubusercontent.com' ||
            !downloadUrl.path.startsWith('/AnasAymanAhmed/arabic-ai-tutor/')) {
          throw const _CurriculumSyncException('رابط تنزيل أحد ملفات المنهج غير موثوق.');
        }
        files.add(_CurriculumFile(
          path: entryPath,
          relativePath: entryPath.substring(initialPath.length + 1),
          downloadUrl: downloadUrl,
        ));
      }
    }

    await visitDirectory(initialPath);
    files.sort((a, b) => a.path.compareTo(b.path));
    return files;
  }

  static Future<String> _getText(Uri uri, String label) async {
    final response = await http.get(uri).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw _CurriculumSyncException('تعذر تنزيل $label (HTTP ${response.statusCode}).');
    }
    return response.body;
  }

  static String _resolveApiKey(Object? storedKey, String fallback) {
    final key = storedKey?.toString().trim() ?? '';
    return key.isEmpty ? fallback : key;
  }

  static Future<List<Map<String, dynamic>>> loadSessions() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('chat_sessions');
    if (raw == null) return [];
    final list = List<Map<String, dynamic>>.from(jsonDecode(raw));
    sortSessions(list);
    return list;
  }

  static void sortSessions(List<Map<String, dynamic>> list) {
    list.sort((a, b) {
      final pinA = (a['pinned'] ?? false) ? 1 : 0;
      final pinB = (b['pinned'] ?? false) ? 1 : 0;
      return pinB.compareTo(pinA);
    });
  }

  static Future<void> saveSessions(List<Map<String, dynamic>> list) async {
    sortSessions(list);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('chat_sessions', jsonEncode(list));
  }

  static Future<Map<String, dynamic>> loadSettings() async {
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
      'groqKey': resolveGroqKey(prefs.getString('groqKey')),
      'customInstruction': prefs.getString('customInstruction') ?? '',
      'isDark': prefs.getBool('isDark') ?? true,
      'usageCount': count,
      'usageDate': today,
      'curriculumLastUpdated': prefs.getString(_curriculumUpdatedKey),
    };
  }

  static Future<void> saveSettings(Map<String, dynamic> settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('geminiGeneralKey', settings['geminiGeneralKey'] ?? '');
    await prefs.setString('geminiCurriculumKey1', settings['geminiCurriculumKey1'] ?? '');
    await prefs.setString('geminiCurriculumKey2', settings['geminiCurriculumKey2'] ?? '');
    await prefs.setString('groqKey', settings['groqKey'] ?? '');
    await prefs.setString('customInstruction', settings['customInstruction'] ?? '');
    await prefs.setBool('isDark', settings['isDark'] ?? true);
    await prefs.setInt('usageCount', settings['usageCount'] ?? 0);
    await prefs.setString('usageDate', settings['usageDate'] ?? '');
  }
}

class CurriculumSyncResult {
  final DateTime? updatedAt;
  final String? error;
  final List<String> files;

  const CurriculumSyncResult({this.updatedAt, this.error, this.files = const []});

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
