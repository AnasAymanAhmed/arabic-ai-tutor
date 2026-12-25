import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'curriculum.dart';

class AppStorage {
  static const String geminiKeyDefault = String.fromEnvironment('GEMINI_API_KEY');
  static const String groqKeyDefault = String.fromEnvironment('GROQ_API_KEY');
  static const String _curriculumCacheKey = 'curriculum_json';
  static const String _curriculumUpdatedKey = 'curriculum_updated_at';
  static final Uri _curriculumUrl = Uri.https(
    'raw.githubusercontent.com',
    '/AnasAymanAhmed/arabic-ai-tutor/main/curriculum.json',
  );

  static String resolveGeminiKey(Object? storedKey) => _resolveApiKey(storedKey, geminiKeyDefault);
  static String resolveGroqKey(Object? storedKey) => _resolveApiKey(storedKey, groqKeyDefault);

  static Future<DateTime?> loadCachedCurriculum() async {
    final prefs = await SharedPreferences.getInstance();
    final cachedJson = prefs.getString(_curriculumCacheKey);
    if (cachedJson != null) {
      try {
        AppCurriculum.activate(CurriculumContent.fromJson(cachedJson));
      } on FormatException catch (error) {
        debugPrint('تعذر تحميل نسخة المنهج المحفوظة: $error');
        await prefs.remove(_curriculumCacheKey);
        await prefs.remove(_curriculumUpdatedKey);
      }
    }
    return DateTime.tryParse(prefs.getString(_curriculumUpdatedKey) ?? '');
  }

  static Future<DateTime?> curriculumLastUpdated() async {
    final prefs = await SharedPreferences.getInstance();
    return DateTime.tryParse(prefs.getString(_curriculumUpdatedKey) ?? '');
  }

  static Future<CurriculumSyncResult> syncCurriculum() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final response = await http.get(_curriculumUrl).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) {
        return CurriculumSyncResult(
          error: 'تعذر تحديث المنهج (HTTP ${response.statusCode}).',
        );
      }
      final content = CurriculumContent.fromJson(response.body);
      final updatedAt = DateTime.now().toUtc();
      await prefs.setString(_curriculumCacheKey, response.body);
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
      'geminiKey': resolveGeminiKey(prefs.getString('geminiKey')),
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
    await prefs.setString('geminiKey', settings['geminiKey'] ?? '');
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
