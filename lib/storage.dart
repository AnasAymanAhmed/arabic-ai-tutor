import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'curriculum.dart';

class AppStorage {
  static const String geminiKeyDefault = String.fromEnvironment('GEMINI_API_KEY');
  static const String groqKeyDefault = String.fromEnvironment('GROQ_API_KEY');
  static const String _curriculumCacheKey = 'curriculum_json';
  static const String _curriculumUpdatedKey = 'curriculum_updated_at';
  static const String _repositoryRawBase =
      'https://raw.githubusercontent.com/AnasAymanAhmed/arabic-ai-tutor/main/';
  static final Uri _curriculumUrl = Uri.parse('${_repositoryRawBase}curriculum.json');
  static final Uri _englishUrl = Uri.parse('${_repositoryRawBase}books/English.md');
  static final Uri _scienceUrl = Uri.parse('${_repositoryRawBase}books/science.md');

  static String resolveGeminiKey(Object? storedKey) => _resolveApiKey(storedKey, geminiKeyDefault);
  static String resolveGroqKey(Object? storedKey) => _resolveApiKey(storedKey, groqKeyDefault);

  static Future<DateTime?> loadCachedCurriculum() async {
    final prefs = await SharedPreferences.getInstance();
    final cachedJson = prefs.getString(_curriculumCacheKey);
    if (cachedJson != null) {
      try {
        var content = CurriculumContent.fromJson(cachedJson);
        var decoded = jsonDecode(cachedJson) as Map<String, dynamic>;
        if (content.englishContent.isEmpty || content.scienceContent.isEmpty) {
          final books = Map<String, dynamic>.from(
            decoded['books'] is Map<String, dynamic> ? decoded['books'] as Map<String, dynamic> : {},
          );
          if (content.englishContent.isEmpty) {
            books['english'] = await rootBundle.loadString('books/English.md');
          }
          if (content.scienceContent.isEmpty) {
            books['science'] = await rootBundle.loadString('books/science.md');
          }
          decoded['books'] = books;
          content = CurriculumContent.fromJson(jsonEncode(decoded));
        }
        AppCurriculum.activate(content);
      } on FormatException catch (error) {
        debugPrint('تعذر تحميل نسخة المنهج المحفوظة: $error');
        await prefs.remove(_curriculumCacheKey);
        await prefs.remove(_curriculumUpdatedKey);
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
      'english': await rootBundle.loadString('books/English.md'),
      'science': await rootBundle.loadString('books/science.md'),
    };
    AppCurriculum.activate(CurriculumContent.fromJson(jsonEncode(decoded)));
  }

  static Future<DateTime?> curriculumLastUpdated() async {
    final prefs = await SharedPreferences.getInstance();
    return DateTime.tryParse(prefs.getString(_curriculumUpdatedKey) ?? '');
  }

  static Future<CurriculumSyncResult> syncCurriculum() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final responses = await Future.wait([
        http.get(_curriculumUrl).timeout(const Duration(seconds: 15)),
        http.get(_englishUrl).timeout(const Duration(seconds: 15)),
        http.get(_scienceUrl).timeout(const Duration(seconds: 15)),
      ]);
      for (final response in responses) {
        if (response.statusCode != 200) {
          return CurriculumSyncResult(error: 'تعذر تحديث المنهج (HTTP ${response.statusCode}).');
        }
      }
      final decoded = jsonDecode(responses[0].body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('يجب أن يكون المنهج المستلم كائن JSON.');
      }
      decoded['books'] = {
        'english': responses[1].body,
        'science': responses[2].body,
      };
      final cachedJson = jsonEncode(decoded);
      final content = CurriculumContent.fromJson(cachedJson);
      final updatedAt = DateTime.now().toUtc();
      await prefs.setString(_curriculumCacheKey, cachedJson);
      await prefs.setString(_curriculumUpdatedKey, updatedAt.toIso8601String());
      AppCurriculum.activate(content);
      return CurriculumSyncResult(updatedAt: updatedAt);
    } on TimeoutException {
      return const CurriculumSyncResult(error: 'انتهت مهلة الاتصال أثناء تحديث المنهج.');
    } on http.ClientException catch (error) {
      return CurriculumSyncResult(error: 'تعذر الاتصال لتحديث المنهج: $error');
    } on FormatException catch (error) {
      return CurriculumSyncResult(error: 'ملف المنهج المستلم غير صالح: $error');
    }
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

  const CurriculumSyncResult({this.updatedAt, this.error});

  bool get succeeded => updatedAt != null;
}
