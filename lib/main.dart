import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'models/chat_attachment.dart';
import 'services/ai_service.dart';
import 'services/offline_ai_service.dart';
import 'storage/app_storage.dart';
import 'screens/settings_page.dart';
import 'widgets/message_bubble.dart';
import 'widgets/chat_drawer.dart';
import 'widgets/welcome_view.dart';
import 'widgets/chat_input.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('واجهة التطبيق واجهت خطأ غير متوقع: ${details.exception}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('التطبيق واجه خطأ غير متوقع: $error\n$stack');
    return true;
  };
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
    unawaited(
      AppStorage.loadSettings()
          .then((cfg) {
            if (mounted) setState(() => isDark = cfg['isDark'] ?? true);
          })
          .catchError((Object error) {
            debugPrint('تعذر تحميل إعدادات المظهر: $error');
          }),
    );
  }

  void updateTheme(bool dark) => setState(() => isDark = dark);

  @override
  Widget build(BuildContext context) {
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final bgColor = isDark ? const Color(0xFF0B0F19) : const Color(0xFFF8FAFC);
    final surfaceColor = isDark ? const Color(0xFF151F32) : Colors.white;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF38BDF8),
      brightness: brightness,
      surface: surfaceColor,
    );
    final baseTextTheme =
        ThemeData(brightness: brightness, colorScheme: colorScheme).textTheme.apply(
              fontFamily: 'Cairo',
            );
    final textTheme = GoogleFonts.cairoTextTheme(baseTextTheme);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: brightness,
        useMaterial3: true,
        fontFamily: 'Cairo',
        colorScheme: colorScheme,
        textTheme: textTheme,
        primaryTextTheme: GoogleFonts.cairoTextTheme(
          ThemeData(brightness: brightness, colorScheme: colorScheme)
              .primaryTextTheme
              .apply(fontFamily: 'Cairo'),
        ),
        scaffoldBackgroundColor: bgColor,
        appBarTheme: AppBarTheme(
          backgroundColor: bgColor,
          foregroundColor: colorScheme.onSurface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        drawerTheme: DrawerThemeData(
          backgroundColor: surfaceColor,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: isDark ? const Color(0xFF172033) : Colors.white,
          labelStyle: TextStyle(color: colorScheme.onSurfaceVariant),
          hintStyle: TextStyle(color: colorScheme.onSurfaceVariant),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.45)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.45)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: colorScheme.primary, width: 1.8),
          ),
        ),
        dividerColor: colorScheme.outlineVariant.withValues(alpha: isDark ? 0.25 : 0.45),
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
  final GlobalKey<ChatInputState> _chatInputKey = GlobalKey<ChatInputState>();
  List<Map<String, dynamic>> _sessions = [];
  Map<String, dynamic> _settings = {};
  Map<String, dynamic>? _activeChat;
  bool _isLoading = false;
  bool _showScrollBtn = false;
  StreamSubscription<String>? _streamSub;
  StreamSubscription<List<SharedMediaFile>>? _sharingSubscription;
  bool _initialShareHandled = false;
  final List<List<SharedMediaFile>> _queuedShareEvents = [];
  final List<SharedMediaFile> _pendingSharedImages = [];
  Timer? _draftTimer;
  int _sessionSelectionGeneration = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_scheduleDraftSave);
    _initData();
    _scrollController.addListener(() {
      if (!_scrollController.hasClients) return;
      final atBottom = _scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 90;
      if (_showScrollBtn == atBottom) setState(() => _showScrollBtn = !atBottom);
    });
    _sharingSubscription = ReceiveSharingIntent.instance.getMediaStream().listen(
      (media) {
        if (!_initialShareHandled) {
          _queuedShareEvents.add(media);
        } else {
          unawaited(_handleSharedMedia(media));
        }
      },
      onError: (Object error) => debugPrint('تعذر استقبال المشاركة: $error'),
    );
    unawaited(_loadInitialSharedMedia());
  }

  Future<void> _initData() async {
    await AppStorage.loadCachedCurriculum();
    await OfflineAiService.discoverModelOnStartup();
    unawaited(AppStorage.syncCurriculum().then((result) {
      if (!result.succeeded) debugPrint('تعذر تحديث المنهج تلقائيًا: ${result.error}');
    }));
    final s = await AppStorage.loadSessions();
    final cfg = await AppStorage.loadSettings();
    final draft = await AppStorage.loadDraft();
    if (!mounted) return;
    _controller.value = TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: draft.length),
    );
    setState(() {
      _sessions = s;
      _settings = cfg;
      _activeChat = _newEmptyChat();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_processPendingSharedImages());
    });
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    _saveDraft(_controller.text);
    _sharingSubscription?.cancel();
    _streamSub?.cancel();
    _controller.removeListener(_scheduleDraftSave);
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scheduleDraftSave() {
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 300), () => _saveDraft(_controller.text));
  }

  void _saveDraft(String draft) {
    unawaited(
      AppStorage.saveDraft(draft).catchError((Object error) {
        debugPrint('تعذر حفظ مسودة السؤال: $error');
      }),
    );
  }

  Future<void> _loadInitialSharedMedia() async {
    var initialMedia = <SharedMediaFile>[];
    try {
      initialMedia = await ReceiveSharingIntent.instance.getInitialMedia();
      await _handleSharedMedia(initialMedia);
      await ReceiveSharingIntent.instance.reset();
    } catch (error) {
      debugPrint('تعذر تحميل المشاركة عند بدء التطبيق: $error');
    } finally {
      final initialKeys = initialMedia.map(_shareKey).toSet();
      _initialShareHandled = true;
      final queuedEvents = List<List<SharedMediaFile>>.from(_queuedShareEvents);
      _queuedShareEvents.clear();
      for (final event in queuedEvents) {
        final unique = event.where((item) => !initialKeys.remove(_shareKey(item))).toList();
        if (unique.isNotEmpty) await _handleSharedMedia(unique);
      }
    }
  }

  String _shareKey(SharedMediaFile item) => '${item.type.value}:${item.mimeType}:${item.path}';

  Future<void> _handleSharedMedia(List<SharedMediaFile> media) async {
    final sharedTexts = <String>[];
    for (final item in media) {
      final isImage = item.type == SharedMediaType.image || (item.mimeType?.startsWith('image/') ?? false);
      if (isImage) {
        final input = _chatInputKey.currentState;
        if (input == null) {
          _pendingSharedImages.add(item);
        } else {
          try {
            await input.addSharedImagePath(item.path);
          } catch (error) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('تعذر تجهيز الصورة المشتركة: $error')),
              );
            }
          }
        }
      } else if (item.type == SharedMediaType.text ||
          item.type == SharedMediaType.url ||
          (item.mimeType?.startsWith('text/plain') ?? false)) {
        final text = await _readSharedText(item.path);
        if (text.trim().isNotEmpty) sharedTexts.add(text.trim());
      }
    }
    if (sharedTexts.isNotEmpty) {
      final sharedText = sharedTexts.join('\n');
      final currentText = _controller.text.trim();
      final text = currentText.isEmpty ? sharedText : '$currentText\n$sharedText';
      _controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
  }

  Future<String> _readSharedText(String value) async {
    final file = File(value);
    try {
      if (await file.exists()) return await file.readAsString();
    } on FileSystemException catch (error) {
      debugPrint('تعذر قراءة الملف النصي المشترك: $error');
    }
    return value;
  }

  Future<void> _processPendingSharedImages() async {
    final input = _chatInputKey.currentState;
    if (input == null || _pendingSharedImages.isEmpty) return;
    final pending = List<SharedMediaFile>.from(_pendingSharedImages);
    _pendingSharedImages.clear();
    for (final item in pending) {
      await _handleSharedMedia([item]);
    }
  }

  Map<String, dynamic> _newEmptyChat() => {
        'id': DateTime.now().millisecondsSinceEpoch.toString(),
        'title': 'محادثة جديدة',
        'pinned': false,
        'messages': <Map<String, dynamic>>[],
        'messagesLoaded': true,
      };

  Future<void> _selectSession(Map<String, dynamic> session) async {
    if (_activeChat?['id'] == session['id']) return;
    final generation = ++_sessionSelectionGeneration;
    final previousChat = _activeChat;
    if (previousChat != null) await _unloadSession(previousChat);
    if (!mounted || generation != _sessionSelectionGeneration) return;
    if (session['messagesLoaded'] != true) {
      final messages = await AppStorage.loadSessionMessages(session['id'].toString());
      if (!mounted || generation != _sessionSelectionGeneration) return;
      session['messages'] = messages;
      session['messagesLoaded'] = true;
    }
    if (mounted) setState(() => _activeChat = session);
  }

  void _startNewChat() {
    _sessionSelectionGeneration++;
    final previousChat = _activeChat;
    if (previousChat != null) unawaited(_unloadSession(previousChat));
    setState(() => _activeChat = _newEmptyChat());
  }

  Future<void> _unloadSession(Map<String, dynamic> session) async {
    if (session['messagesLoaded'] != true || !_sessions.contains(session)) return;
    if (_isLoading) {
      await _streamSub?.cancel();
      _isLoading = false;
      if (mounted) setState(() {});
    }
    await AppStorage.saveSessions(_sessions);
    session['messages'] = <Map<String, dynamic>>[];
    session['messagesLoaded'] = false;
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

  List<ChatAttachment> _attachmentsFromMessage(Map<String, dynamic> message) {
    final attachments = <ChatAttachment>[];
    final images = message['images'];
    if (images is List) {
      for (final image in images) {
        if (image is Map && image['imageBase64'] is String) {
          attachments.add(
            ChatAttachment(
              bytes: base64Decode(image['imageBase64'] as String),
              mimeType: image['imageMimeType'] as String? ?? 'image/jpeg',
            ),
          );
          if (attachments.length == 4) break;
        }
      }
    }
    if (attachments.isEmpty && message['imageBase64'] is String) {
      attachments.add(
        ChatAttachment(
          bytes: base64Decode(message['imageBase64'] as String),
          mimeType: message['imageMimeType'] as String? ?? 'image/jpeg',
        ),
      );
    }
    return attachments;
  }

  Future<void> _sendMessage({
    String? customText,
    int? editIndex,
    List<ChatAttachment> attachments = const [],
  }) async {
    final text = (customText ?? _controller.text).trim();
    final selectedAttachments = attachments.take(4).toList(growable: false);
    if ((text.isEmpty && selectedAttachments.isEmpty) || _isLoading || _activeChat == null) return;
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
        if (selectedAttachments.isNotEmpty)
          'images': [
            for (final attachment in selectedAttachments)
              {
                'imageBase64': base64Encode(attachment.bytes),
                'imageMimeType': attachment.mimeType,
              },
          ],
      });
      msgs.add({'role': 'ai', 'text': ''});
      _isLoading = true;
      _controller.clear();
      _settings['usageCount'] = (_settings['usageCount'] ?? 0) + 1;
    });
    _draftTimer?.cancel();
    _saveDraft('');
    AppStorage.saveSettings(_settings);
    AppStorage.saveSessions(_sessions);
    _scrollToBottom();

    final aiIdx = msgs.length - 1;
    _streamSub = AiService.streamResponse(
      modelType: selectedModel,
      geminiGeneralKey: _settings['geminiGeneralKey'] ?? '',
      geminiCurriculumKey1: _settings['geminiCurriculumKey1'] ?? '',
      geminiCurriculumKey2: _settings['geminiCurriculumKey2'] ?? '',
      customInstruction: _settings['customInstruction'] ?? '',
      history: msgs.sublist(0, aiIdx),
      userText: text,
      attachments: selectedAttachments,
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
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            padding: const EdgeInsetsDirectional.only(start: 14, end: 8, top: 4, bottom: 4),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.4),
              ),
            ),
            child: DropdownButton<String>(
              value: selectedModel,
              isDense: true,
              borderRadius: BorderRadius.circular(18),
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
              dropdownColor: Theme.of(context).colorScheme.surface,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurface,
                fontFamily: 'Cairo',
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
              items: const [
                DropdownMenuItem(value: 'curriculum-mode', child: Text('📚 المنهج')),
                DropdownMenuItem(value: 'general-mode', child: Text('🌍 العام')),
                DropdownMenuItem(value: 'debate-mode', child: Text('⚔️ وضع المناظرة')),
              ],
              onChanged: (val) {
                if (val != null && val != selectedModel) {
                  HapticFeedback.selectionClick();
                  setState(() => selectedModel = val);
                }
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
        onSelect: _selectSession,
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
      ),
      floatingActionButton: _showScrollBtn
          ? Padding(
              padding: const EdgeInsets.only(bottom: 72),
              child: FloatingActionButton.small(
                onPressed: _scrollToBottom,
                child: const Icon(Icons.arrow_downward_rounded),
              ),
            )
          : null,
      body: Column(
        children: [
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: messages.isEmpty
                  ? WelcomeView(
                      key: ValueKey('welcome-${_activeChat!['id']}-$selectedModel'),
                      onQuestionSelected: (question) => _sendMessage(customText: question),
                    )
                  : ListView.builder(
                      key: ValueKey('chat-${_activeChat!['id']}'),
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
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
                              attachments: _attachmentsFromMessage(userMessage),
                            );
                          }
                        },
                      ),
                    ),
            ),
          ),
          ChatInput(
            key: _chatInputKey,
            controller: _controller,
            isLoading: _isLoading,
            isDebateMode: selectedModel == 'debate-mode',
            onSuggestionSelected: (word) => _sendMessage(customText: word),
            onSend: (attachments) => _sendMessage(attachments: attachments),
            onStop: _stopGeneration,
          ),
        ],
      ),
    );
  }
}
