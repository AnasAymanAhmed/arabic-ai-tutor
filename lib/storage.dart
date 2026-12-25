import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class AppStorage {
  static const String geminiKeyDefault = String.fromEnvironment('GEMINI_API_KEY');
  static const String groqKeyDefault = String.fromEnvironment('GROQ_API_KEY');

  static String resolveGeminiKey(Object? storedKey) => _resolveApiKey(storedKey, geminiKeyDefault);
  static String resolveGroqKey(Object? storedKey) => _resolveApiKey(storedKey, groqKeyDefault);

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
