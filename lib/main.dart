import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'storage.dart';
import 'ai_service.dart';
import 'settings_page.dart';
import 'message_bubble.dart';
import 'chat_drawer.dart';
import 'welcome_view.dart';
import 'chat_input.dart';

void main() {
  // Cairo assets are bundled so font loading never needs a network connection.
  GoogleFonts.config.allowRuntimeFetching = false;
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(['Cairo'], license);
  });
  runApp(const ArabicTutorApp());
}

class ArabicTutorApp extends StatefulWidget {
  const ArabicTutorApp({super.key});
  @override
  State<ArabicTutorApp> createState() => _ArabicTutorAppState();
}

class _ArabicTutorAppState extends State<ArabicTutorApp> {
  bool isDark = true;

  @override
  void initState() {
    super.initState();
    AppStorage.loadSettings().then((cfg) => setState(() => isDark = cfg['isDark'] ?? true));
  }

  void updateTheme(bool dark) => setState(() => isDark = dark);

  @override
  Widget build(BuildContext context) {
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF38BDF8),
      brightness: brightness,
      surface: isDark ? const Color(0xFF1E293B) : Colors.white,
    );
    final textTheme = GoogleFonts.cairoTextTheme(
      ThemeData(brightness: brightness, colorScheme: colorScheme).textTheme,
    );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: brightness,
        useMaterial3: true,
        colorScheme: colorScheme,
        textTheme: textTheme,
        primaryTextTheme: GoogleFonts.cairoTextTheme(
          ThemeData(brightness: brightness, colorScheme: colorScheme).primaryTextTheme,
        ),
        scaffoldBackgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        appBarTheme: AppBarTheme(
          backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
          foregroundColor: colorScheme.onSurface,
          surfaceTintColor: Colors.transparent,
        ),
        drawerTheme: DrawerThemeData(
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: isDark ? colorScheme.surfaceContainerHighest : Colors.white,
          labelStyle: TextStyle(color: colorScheme.onSurfaceVariant),
          hintStyle: TextStyle(color: colorScheme.onSurfaceVariant),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: colorScheme.outlineVariant),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: colorScheme.outlineVariant),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: colorScheme.primary, width: 2),
          ),
        ),
        dividerColor: colorScheme.outlineVariant.withValues(alpha: 0.55),
      ),
      home: Directionality(textDirection: TextDirection.rtl, child: ChatScreen(onThemeChanged: updateTheme)),
    );
  }
}

class ChatScreen extends StatefulWidget {
  final Function(bool) onThemeChanged;
  const ChatScreen({super.key, required this.onThemeChanged});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  String selectedModel = 'curriculum-mode';
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  List<Map<String, dynamic>> _sessions = [];
  Map<String, dynamic> _settings = {};
  Map<String, dynamic>? _activeChat;
  bool _isLoading = false;
  bool _showScrollBtn = false;
  StreamSubscription<String>? _streamSub;

  @override
  void initState() {
    super.initState();
    _initData();
    _scrollController.addListener(() {
      if (!_scrollController.hasClients) return;
      final atBottom = _scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 90;
      if (_showScrollBtn == atBottom) setState(() => _showScrollBtn = !atBottom);
    });
  }

  Future<void> _initData() async {
    await AppStorage.loadCachedCurriculum();
    unawaited(AppStorage.syncCurriculum().then((result) {
      if (!result.succeeded) debugPrint('تعذر تحديث المنهج تلقائيًا: ${result.error}');
    }));
    final s = await AppStorage.loadSessions();
    final cfg = await AppStorage.loadSettings();
    setState(() {
      _sessions = s;
      _settings = cfg;
      _activeChat = _newEmptyChat();
    });
  }

  Map<String, dynamic> _newEmptyChat() =>
      {'id': DateTime.now().millisecondsSinceEpoch.toString(), 'title': 'محادثة جديدة', 'pinned': false, 'messages': []};

  void _startNewChat() {
    if (_isLoading) _stopGeneration();
    setState(() => _activeChat = _newEmptyChat());
  }

  void _stopGeneration() {
    _streamSub?.cancel();
    setState(() => _isLoading = false);
    AppStorage.saveSessions(_sessions);
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 80), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(_scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }
  Future<void> _sendMessage({
    String? customText,
    int? editIndex,
    Uint8List? imageBytes,
    String? imageMimeType,
  }) async {
    final text = (customText ?? _controller.text).trim();
    if ((text.isEmpty && imageBytes == null) || _isLoading || _activeChat == null) return;
    final chat = _activeChat!;
    final msgs = chat['messages'] as List;

    setState(() {
      if (editIndex != null) msgs.removeRange(editIndex, msgs.length);
      if (msgs.isEmpty) {
        chat['title'] = text.isEmpty
            ? 'سؤال بصورة'
            : text.length > 26
                ? '${text.substring(0, 26)}...'
                : text;
        if (!_sessions.any((s) => s['id'] == chat['id'])) _sessions.insert(0, chat);
      }
      msgs.add({
        'role': 'user',
        'text': text,
        if (imageBytes != null) 'imageBase64': base64Encode(imageBytes),
        if (imageBytes != null) 'imageMimeType': imageMimeType ?? 'image/jpeg',
      });
      msgs.add({'role': 'ai', 'text': ''});
      _isLoading = true;
      _controller.clear();
      _settings['usageCount'] = (_settings['usageCount'] ?? 0) + 1;
    });
    AppStorage.saveSettings(_settings);
    AppStorage.saveSessions(_sessions);
    _scrollToBottom();

    final aiIdx = msgs.length - 1;
    _streamSub = AiService.streamResponse(
      modelType: selectedModel,
      geminiGeneralKey: _settings['geminiGeneralKey'] ?? '',
      geminiCurriculumKey1: _settings['geminiCurriculumKey1'] ?? '',
      geminiCurriculumKey2: _settings['geminiCurriculumKey2'] ?? '',
      groqKey: _settings['groqKey'] ?? '',
      customInstruction: _settings['customInstruction'] ?? '',
      history: msgs.sublist(0, aiIdx),
      userText: text,
      imageBytes: imageBytes,
      imageMimeType: imageMimeType,
    ).listen(
      (partial) {
        setState(() => msgs[aiIdx]['text'] = partial);
        _scrollToBottom();
      },
      onError: (e) {
        setState(() {
          msgs[aiIdx]['text'] = 'حدث خطأ: $e';
          _isLoading = false;
        });
        AppStorage.saveSessions(_sessions);
      },
      onDone: () {
        setState(() => _isLoading = false);
        AppStorage.saveSessions(_sessions);
      },
    );
  }

  void _showEditDialog(String title, String initial, Function(String) onSave) {
    final ctrl = TextEditingController(text: initial);
    showDialog(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title),
          content: TextField(controller: ctrl, maxLines: 2, autofocus: true),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                if (ctrl.text.trim().isNotEmpty) onSave(ctrl.text.trim());
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openSettings() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsPage(
          settings: _settings,
          onThemeChanged: widget.onThemeChanged,
          onClearAll: () {
            setState(() {
              _sessions.clear();
              _activeChat = _newEmptyChat();
            });
            AppStorage.saveSessions(_sessions);
          },
        ),
      ),
    );
    widget.onThemeChanged(_settings['isDark'] ?? true);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (_activeChat == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final messages = _activeChat!['messages'] as List;

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: DropdownButtonHideUnderline(
          child: Container(
            padding: const EdgeInsetsDirectional.only(start: 14, end: 8),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
            ),
            child: DropdownButton<String>(
              value: selectedModel,
              isDense: true,
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
              dropdownColor: Theme.of(context).colorScheme.surface,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
              items: const [
                DropdownMenuItem(value: 'curriculum-mode', child: Text('📚 المنهج')),
                DropdownMenuItem(value: 'general-mode', child: Text('🌍 العام')),
                DropdownMenuItem(value: 'debate-mode', child: Text('⚔️ وضع المناظرة')),
              ],
              onChanged: (val) {
                if (val != null) setState(() => selectedModel = val);
              },
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'الإعدادات',
            icon: const Icon(Icons.settings_outlined),
            onPressed: _openSettings,
          ),
        ],
      ),
      drawer: ChatDrawer(
        sessions: _sessions,
        activeId: _activeChat!['id'],
        onNewChat: _startNewChat,
        onSelect: (s) => setState(() => _activeChat = s),
        onPin: (idx) {
          setState(() => _sessions[idx]['pinned'] = !(_sessions[idx]['pinned'] ?? false));
          AppStorage.saveSessions(_sessions);
        },
        onRename: (idx) => _showEditDialog('تعديل اسم المحادثة', _sessions[idx]['title'], (val) {
          setState(() => _sessions[idx]['title'] = val);
          AppStorage.saveSessions(_sessions);
        }),
        onDelete: (idx) {
          setState(() {
            final delId = _sessions[idx]['id'];
            _sessions.removeAt(idx);
            if (_activeChat!['id'] == delId) _activeChat = _newEmptyChat();
          });
          AppStorage.saveSessions(_sessions);
        },
        onOpenSettings: _openSettings,
      ),
      floatingActionButton: _showScrollBtn
          ? Padding(
              padding: const EdgeInsets.only(bottom: 72),
              child: FloatingActionButton.small(onPressed: _scrollToBottom, child: const Icon(Icons.arrow_downward)),
            )
          : null,
      body: Column(
        children: [
          Expanded(
            child: messages.isEmpty
                ? WelcomeView(
                    key: ValueKey(_activeChat!['id']),
                    onQuestionSelected: (question) => _sendMessage(customText: question),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                    itemCount: messages.length,
                    itemBuilder: (context, idx) => MessageBubble(
                      msg: messages[idx],
                      isLastAi: messages[idx]['role'] == 'ai' && idx == messages.length - 1,
                      isLoading: _isLoading,
                      onEdit: () {
                        final userIndex = messages[idx]['role'] == 'ai' ? idx - 1 : idx;
                        if (userIndex < 0 || messages[userIndex]['role'] != 'user') return;
                        _showEditDialog(
                          'تعديل السؤال',
                          messages[userIndex]['text'] as String? ?? '',
                          (val) => _sendMessage(customText: val, editIndex: userIndex),
                        );
                      },
                      onRegenerate: () {
                        if (messages.length >= 2) {
                          final userMessage = messages[messages.length - 2];
                          _sendMessage(
                            customText: userMessage['text'],
                            editIndex: messages.length - 2,
                            imageBytes: userMessage['imageBase64'] is String
                                ? base64Decode(userMessage['imageBase64'] as String)
                                : null,
                            imageMimeType: userMessage['imageMimeType'] as String?,
                          );
                        }
                      },
                    ),
                  ),
          ),
          ChatInput(
            controller: _controller,
            isLoading: _isLoading,
            onSend: (bytes, mimeType) => _sendMessage(imageBytes: bytes, imageMimeType: mimeType),
            onStop: _stopGeneration,
          ),
        ],
      ),
    );
  }
}
