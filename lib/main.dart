import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'models/chat_attachment.dart';
import 'models/curriculum_subject.dart';
import 'models/research_export_action.dart';
import 'models/research_pdf_style.dart';
import 'models/skill.dart';
import 'controllers/chat_controller.dart';
import 'services/research_service.dart';
import 'services/python_runner_service.dart';
import 'services/research_workspace_service.dart';
import 'storage/app_storage.dart';
import 'screens/settings_page.dart';
import 'widgets/message_bubble.dart';
import 'widgets/chat_drawer.dart';
import 'widgets/welcome_view.dart';
import 'widgets/chat_input.dart';
import 'widgets/integrity_warning_dialog.dart';
import 'utils/app_log.dart';
import 'utils/responsive_layout.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

void main() {
  // Everything below, binding included, runs inside the zone that records
  // uncaught asynchronous errors into the in-app log.
  runZonedGuarded(
    () {
      WidgetsFlutterBinding.ensureInitialized();
      AppLog.attachLifecycle();
      FlutterError.onError = (details) {
        FlutterError.presentError(details);
        AppLog.error(
          'ui',
          details.exception,
          stack: details.stack,
          message: details.exceptionAsString(),
        );
      };
      PlatformDispatcher.instance.onError = (error, stack) {
        AppLog.error('platform', error, stack: stack);
        return true;
      };
      // Cairo assets are bundled so font loading never needs a network connection.
      LicenseRegistry.addLicense(() async* {
        final license = await rootBundle.loadString('assets/fonts/OFL.txt');
        yield LicenseEntryWithLineBreaks(['Cairo'], license);
      });
      // Silent startup janitor: any zakerly_ws_* folder a crashed run left
      // behind is deleted here, two hours after its last write, with no user
      // action.
      unawaited(ResearchWorkspaceService.runStartupJanitor());
      runApp(const ArabicTutorApp());
    },
    (error, stack) => AppLog.error('zone', error, stack: stack),
  );
}

class ArabicTutorApp extends StatefulWidget {
  const ArabicTutorApp({super.key});
  @override
  State<ArabicTutorApp> createState() => _ArabicTutorAppState();
}

class _ArabicTutorAppState extends State<ArabicTutorApp> {
  bool isDark = true;

  /// The chat controller lives for the whole application lifetime, so an active
  /// research run keeps executing while the user moves between screens or
  /// backgrounds the app. It is never disposed by a route.
  final ChatController chatController = ChatController();

  @override
  void dispose() {
    chatController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    unawaited(
      AppStorage.loadSettings()
          .then((cfg) {
            if (mounted) setState(() => isDark = cfg['isDark'] ?? true);
          })
          .catchError((Object error) {
            AppLog.error(
              'theme',
              error,
              message: 'تعذر تحميل إعدادات المظهر',
            );
          }),
    );
  }

  void updateTheme(bool dark) => setState(() => isDark = dark);

  @override
  Widget build(BuildContext context) {
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final bgColor = isDark ? const Color(0xFF131314) : const Color(0xFFFFFFFF);
    final surfaceColor = isDark
        ? const Color(0xFF1E1F20)
        : const Color(0xFFF0F4F9);
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF38BDF8),
      brightness: brightness,
      surface: surfaceColor,
    );
    final baseTextTheme = ThemeData(
      brightness: brightness,
      colorScheme: colorScheme,
    ).textTheme.apply(fontFamily: 'Cairo');
    final textTheme = baseTextTheme;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      // Engine 4 mounts its headless Pyodide WebView into this navigator's
      // overlay, so the key must be attached here.
      navigatorKey: PythonRunnerService.navigatorKey,
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      theme: ThemeData(
        brightness: brightness,
        useMaterial3: true,
        fontFamily: 'Cairo',
        colorScheme: colorScheme,
        textTheme: textTheme,
        primaryTextTheme: ThemeData(
          brightness: brightness,
          colorScheme: colorScheme,
        ).primaryTextTheme.apply(fontFamily: 'Cairo'),
        scaffoldBackgroundColor: bgColor,
        appBarTheme: AppBarTheme(
          backgroundColor: bgColor,
          foregroundColor: colorScheme.onSurface,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        drawerTheme: DrawerThemeData(backgroundColor: surfaceColor),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: surfaceColor,
          labelStyle: TextStyle(color: colorScheme.onSurfaceVariant),
          hintStyle: TextStyle(color: colorScheme.onSurfaceVariant),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(
              color: colorScheme.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: colorScheme.primary, width: 1.8),
          ),
        ),
        dividerColor: colorScheme.outlineVariant.withValues(
          alpha: isDark ? 0.25 : 0.45,
        ),
      ),
      home: ChatScreen(
        onThemeChanged: updateTheme,
        controller: chatController,
      ),
    );
  }
}

class ChatScreen extends StatefulWidget {
  final Function(bool) onThemeChanged;

  /// App-level controller. When omitted (widget tests, previews) the screen
  /// owns a private instance.
  final ChatController? controller;

  const ChatScreen({super.key, required this.onThemeChanged, this.controller});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  late final ChatController _chatController =
      widget.controller ?? ChatController();

  /// Only a controller created here is disposed with the screen; the app-level
  /// one outlives every route so research keeps running.
  bool get _ownsController => widget.controller == null;
  String get selectedModel => _chatController.selectedModel;
  set selectedModel(String value) => _chatController.selectedModel = value;
  ResearchPath get _researchPath => _chatController.researchPath;
  set _researchPath(ResearchPath value) => _chatController.researchPath = value;
  ResearchDepth get _researchDepth => _chatController.researchDepth;
  set _researchDepth(ResearchDepth value) =>
      _chatController.researchDepth = value;
  CurriculumSubject get _selectedSubject => _chatController.selectedSubject;
  set _selectedSubject(CurriculumSubject value) =>
      _chatController.selectedSubject = value;
  List<Skill> get _pinnedSkills => _chatController.pinnedSkills;
  List<Skill> get _allSkills => _chatController.allSkills;
  final GlobalKey _modePillKey = GlobalKey();
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey<ChatInputState> _chatInputKey = GlobalKey<ChatInputState>();
  List<Map<String, dynamic>> get _sessions => _chatController.sessionRecords;
  Map<String, dynamic> get _settings => _chatController.settings;
  Map<String, dynamic>? get _activeChat => _chatController.activeChat;
  set _activeChat(Map<String, dynamic>? value) =>
      _chatController.setActiveChat(value);
  bool get _isLoading => _chatController.isLoading;
  bool get _isPreparingMessage => _chatController.isPreparingMessage;
  bool _showScrollBtn = false;
  bool _isScrolled = false;
  StreamSubscription<List<SharedMediaFile>>? _sharingSubscription;
  bool _initialShareHandled = false;
  final List<List<SharedMediaFile>> _queuedShareEvents = [];
  final List<SharedMediaFile> _pendingSharedImages = [];
  Timer? _draftTimer;
  @override
  void initState() {
    super.initState();
    _chatController.addListener(_onChatControllerChanged);
    _chatController
      ..isNearBottom = _isNearBottom
      ..onFollowOutput = _scrollToBottom;
    _controller.addListener(_scheduleDraftSave);
    _initData();
    _scrollController.addListener(() {
      if (!_scrollController.hasClients) return;
      final messages = (_activeChat?['messages'] as List?) ?? const [];
      final position = _scrollController.position;
      final scrollOffset = position.maxScrollExtent - position.pixels;
      final shouldShow = messages.isNotEmpty && scrollOffset > 100;
      final scrolled = messages.isNotEmpty && position.pixels > 4;
      if (_showScrollBtn != shouldShow || _isScrolled != scrolled) {
        setState(() {
          _showScrollBtn = shouldShow;
          _isScrolled = scrolled;
        });
      }
    });
    _sharingSubscription = ReceiveSharingIntent.instance
        .getMediaStream()
        .listen(
      (media) {
        if (!_initialShareHandled) {
          _queuedShareEvents.add(media);
        } else {
          unawaited(_handleSharedMedia(media));
        }
      },
          onError: (Object error) =>
              AppLog.error('share', error, message: 'تعذر استقبال المشاركة'),
    );
    unawaited(_loadInitialSharedMedia());
  }

  Future<void> _initData() async {
    final draft = await _chatController.initialize();
    if (!mounted) return;
    _controller.value = TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: draft.length),
    );
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_processPendingSharedImages());
    });
  }

  Future<void> _refreshSkills() async {
    await _chatController.refreshSkills();
  }

  void _onChatControllerChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    _saveDraft(_controller.text);
    _sharingSubscription?.cancel();
    _controller.removeListener(_scheduleDraftSave);
    _controller.dispose();
    _scrollController.dispose();
    _chatController.removeListener(_onChatControllerChanged);
    if (_ownsController) _chatController.dispose();
    super.dispose();
  }

  void _scheduleDraftSave() {
    _draftTimer?.cancel();
    _draftTimer = Timer(
      const Duration(milliseconds: 300),
      () => _saveDraft(_controller.text),
    );
  }

  void _saveDraft(String draft) {
    unawaited(_chatController.saveDraft(draft));
  }

  Future<void> _loadInitialSharedMedia() async {
    var initialMedia = <SharedMediaFile>[];
    try {
      initialMedia = await ReceiveSharingIntent.instance.getInitialMedia();
      await _handleSharedMedia(initialMedia);
      await ReceiveSharingIntent.instance.reset();
    } catch (error) {
      AppLog.error('share', error, message: 'تعذر تحميل المشاركة عند بدء التطبيق');
    } finally {
      final initialKeys = initialMedia.map(_shareKey).toSet();
      _initialShareHandled = true;
      final queuedEvents = List<List<SharedMediaFile>>.from(_queuedShareEvents);
      _queuedShareEvents.clear();
      for (final event in queuedEvents) {
        final unique = event
            .where((item) => !initialKeys.remove(_shareKey(item)))
            .toList();
        if (unique.isNotEmpty) await _handleSharedMedia(unique);
      }
    }
  }

  String _shareKey(SharedMediaFile item) =>
      '${item.type.value}:${item.mimeType}:${item.path}';

  Future<void> _handleSharedMedia(List<SharedMediaFile> media) async {
    final sharedTexts = <String>[];
    for (final item in media) {
      final isImage =
          item.type == SharedMediaType.image ||
          (item.mimeType?.startsWith('image/') ?? false);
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
      final text = currentText.isEmpty
          ? sharedText
          : '$currentText\n$sharedText';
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
      AppLog.error('share', error, message: 'تعذر قراءة الملف النصي المشترك');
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

  Map<String, dynamic> _newEmptyChat() => _chatController.createEmptyChat();

  Future<void> _selectSession(Map<String, dynamic> session) =>
      _chatController.selectSession(
        session,
        beforeSwitch: _unloadSession,
        onSelected: _scrollToBottom,
      );

  void _startNewChat() {
    _chatController.startNewChat(beforeSwitch: _unloadSession);
    setState(() {
      _showScrollBtn = false;
    });
  }

  Future<void> _unloadSession(Map<String, dynamic> session) async {
    await _chatController.unloadSession(session);
  }

  void _stopGeneration() =>
      unawaited(_chatController.stopGeneration());

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 80), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  bool _isNearBottom() {
    if (!_scrollController.hasClients) return true;
    return _scrollController.position.maxScrollExtent -
            _scrollController.position.pixels <
        100;
  }

  Future<List<ChatAttachment>> _attachmentsFromMessage(
    Map<String, dynamic> message,
  ) =>
      _chatController.attachmentsFromMessage(message);

  Future<void> _cleanupImages(Iterable<dynamic> messages) =>
      _chatController.cleanupImages(
        messages,
        onError: (message) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(message)),
            );
          }
        },
      );

  Future<void> _regenerateMessage(
    Map<String, dynamic> userMessage,
    int editIndex,
  ) async {
    try {
      final attachments = await _attachmentsFromMessage(userMessage);
      await _sendMessage(
        customText: userMessage['text'] as String? ?? '',
        editIndex: editIndex,
        attachments: attachments,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر فتح المرفقات المحفوظة لإعادة الإجابة.'),
          ),
        );
      }
    }
  }

  Future<void> _sendResearchMessage({
    required String text,
    int? editIndex,
    required List<ChatAttachment> attachments,
  }) =>
      _chatController.sendResearchMessage(
        text: text,
        editIndex: editIndex,
        attachments: attachments,
        clearComposer: () {
          _draftTimer?.cancel();
          _controller.clear();
        },
        scrollToBottom: _scrollToBottom,
        showMessage: (message) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(message)),
            );
          }
        },
        onExportRequest: _handleResearchAction,
      );

  Future<void> _editResearchPlan(Map<String, dynamic> message) async {
    final controller = TextEditingController(
      text: message['researchPlan'] as String? ?? message['text'] as String? ?? '',
    );
    final edited = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تعديل خطة البحث'),
        content: TextField(
          controller: controller,
          minLines: 5,
          maxLines: 12,
          decoration: const InputDecoration(
            hintText: 'عدّل المحاور قبل بدء التنفيذ',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('حفظ الخطة'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (edited == null || edited.isEmpty || !mounted) return;
    setState(() {
      message['text'] = edited;
    });
    await _chatController.updateResearchPlan(message);
  }

  Future<void> _executeResearchPlan(Map<String, dynamic> message) =>
      _chatController.executeResearchPlan(
        message,
        showMessage: (message) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(message)),
            );
          }
        },
      );

  Future<void> _extendResearchEvidence(Map<String, dynamic> message) =>
      _chatController.extendResearchEvidence(
        message,
        showMessage: (message) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(message)),
            );
          }
        },
      );

  Future<void> _retrySingleChapter(
    Map<String, dynamic> message,
    int chapterNumber,
  ) async {
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('إعادة كتابة الفصل $chapterNumber؟'),
        content: const Text(
          'سيُعاد توليد هذا الفصل وحده، وتبقى بقية الفصول كما هي تماماً. '
          'بعد الانتهاء يُحدَّث التقرير ويُصدَّر ملف PDF جديد.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('إعادة الكتابة'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _chatController.retrySingleChapter(
      message,
      chapterNumber,
      showMessage: (text) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
      },
    );
  }

  Future<void> _resumeMissingChapters(Map<String, dynamic> message) =>
      _chatController.resumeMissingChapters(
        message,
        showMessage: (message) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(message)),
            );
          }
        },
      );

  Future<void> _handleResearchAction(
    String action,
    Map<String, dynamic> message,
  ) async {
    final retryChapter = ResearchExportAction.retryChapterNumber(action);
    if (retryChapter != null) {
      unawaited(_retrySingleChapter(message, retryChapter));
      return;
    }
    if (action == ResearchExportAction.editPlan) {
      unawaited(_editResearchPlan(message));
      return;
    }
    if (action == ResearchExportAction.executePlan || action == ResearchExportAction.approvePlan) {
      unawaited(_executeResearchPlan(message));
      return;
    }
    if (action == ResearchExportAction.stopResearch) {
      unawaited(_chatController.stopResearch(message));
      return;
    }
    if (action == ResearchExportAction.resumeMissing) {
      unawaited(_resumeMissingChapters(message));
      return;
    }
    if (action == ResearchExportAction.extendEvidence) {
      unawaited(_extendResearchEvidence(message));
      return;
    }
    final isPdfDirect =
        action == ResearchExportAction.exportPdfStandard || action == ResearchExportAction.exportPdfLuxury;
    final isPdfExport = isPdfDirect || action == ResearchExportAction.exportPdf;
    ResearchPdfStyle? exportStyle;
    if (isPdfDirect) {
      exportStyle = action == ResearchExportAction.exportPdfLuxury
          ? ResearchPdfStyle.luxury
          : ResearchPdfStyle.standard;
    } else if (action == ResearchExportAction.exportPdf) {
      exportStyle = await _choosePdfStyle();
      if (exportStyle == null) return;
    }
    if (isPdfExport || action == ResearchExportAction.exportWord) {
      final failures =
          (message['researchIntegrityFailures'] as List?)
              ?.whereType<String>()
              .toList(growable: false) ??
          const <String>[];
      final warnings =
          (message['researchIntegrityWarnings'] as List?)
              ?.whereType<String>()
              .toList(growable: false) ??
          const <String>[];
      if (failures.isNotEmpty && mounted) {
        final approved = await IntegrityWarningDialog.confirm(
          context,
          failures: failures,
          warnings: warnings,
        );
        if (!approved) return;
      }
    }
    if (isPdfExport && mounted) {
      // Non-blocking feedback: the heavy assembly runs in a background isolate,
      // so a modal progress sheet (not a frozen UI) is what the user sees.
      _showExportProgressDialog();
    }
    var failed = false;
    await _chatController.handleResearchExportAction(
      action,
      message,
      title: _activeChat?['title'] as String? ?? 'بحث ذاكرلي',
      style: exportStyle,
      shareAfterExport: isPdfExport,
      showMessage: (message) {
        failed = true;
        if (mounted) {
          _dismissExportProgressDialog();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(message)),
          );
        }
      },
    );
    _dismissExportProgressDialog();
    if (!mounted || !isPdfExport || failed) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          exportStyle == ResearchPdfStyle.luxury
              ? 'تم تجهيز PDF الفاخر وفتح نافذة الحفظ/المشاركة.'
              : 'تم تجهيز PDF القياسي وفتح نافذة الحفظ/المشاركة.',
        ),
      ),
    );
  }

  /// True while the export progress sheet is on screen.
  bool _exportProgressVisible = false;

  /// Shows "جاري تجهيز ملف PDF للمشاركة..." while the isolate builds the
  /// document. Deliberately not awaited: the export keeps running behind it.
  void _showExportProgressDialog() {
    if (_exportProgressVisible) return;
    _exportProgressVisible = true;
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          content: Row(
            children: [
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  'جاري تجهيز ملف PDF للمشاركة...',
                  style: Theme.of(
                    dialogContext,
                  ).textTheme.bodyMedium?.copyWith(fontFamily: 'Cairo'),
                ),
              ),
            ],
          ),
        ),
      ).whenComplete(() => _exportProgressVisible = false),
    );
  }

  void _dismissExportProgressDialog() {
    if (!_exportProgressVisible || !mounted) return;
    _exportProgressVisible = false;
    final navigator = Navigator.of(context, rootNavigator: true);
    if (navigator.canPop()) navigator.pop();
  }

  /// Export-time template picker: standard academic typesetting or the luxury
  /// journal HTML/CSS layout. The choice is remembered as the next default.
  Future<ResearchPdfStyle?> _choosePdfStyle() async {
    final current = _chatController.pdfStyle;
    final picked = await showModalBottomSheet<ResearchPdfStyle>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final colorScheme = Theme.of(sheetContext).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'اختر قالب تصدير PDF',
                  style: Theme.of(sheetContext).textTheme.titleMedium
                      ?.copyWith(fontFamily: 'Cairo'),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                for (final style in ResearchPdfStyle.values)
                  ListTile(
                    selected: style == current,
                    leading: Icon(
                      style.isLuxury
                          ? Icons.auto_awesome_rounded
                          : Icons.description_outlined,
                      color: style == current
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                    title: Text(
                      style.label,
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      style.isLuxury
                          ? 'HTML + CSS + KaTeX: ترويسات كحلية، صناديق نظريات، '
                                'جداول مخططة وأشكال المحرك الرابع بدقة عالية.'
                          : 'تنضيد أكاديمي أحادي اللون مع الحواشي والجداول '
                                'والمراجع.',
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      Navigator.of(sheetContext).pop(style);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (picked != null) await _chatController.rememberPdfStyle(picked);
    return picked;
  }

  Future<void> _sendMessage({
    String? customText,
    int? editIndex,
    List<ChatAttachment> attachments = const [],
  }) =>
      _chatController.sendMessage(
        text: customText ?? _controller.text,
        editIndex: editIndex,
        attachments: attachments,
        sendResearchMessage: (text, editIndex, attachments) =>
            _sendResearchMessage(
          text: text,
          editIndex: editIndex,
          attachments: attachments,
        ),
        clearComposer: () {
          _draftTimer?.cancel();
          _controller.clear();
        },
        scrollToBottom: _scrollToBottom,
        showMessage: (message) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(message)),
            );
          }
        },
      );

  Future<void> _deleteSession(Map<String, dynamic> session) =>
      _chatController.deleteSession(
        session,
        cleanupImages: _cleanupImages,
      );

  Future<void> _clearAllSessions() => _chatController.clearAllSessions(
        cleanupImages: _cleanupImages,
      );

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
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('إلغاء'),
            ),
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

  void _launchSkill(Skill skill) {
    HapticFeedback.selectionClick();
    _chatController.invalidateSessionSelection();
    final previousChat = _activeChat;
    if (previousChat != null) unawaited(_unloadSession(previousChat));
    setState(() {
      selectedModel = 'general-mode';
      _activeChat = _newEmptyChat();
    });
    final mention = '@${skill.code} ';
    _controller.value = TextEditingValue(
      text: mention,
      selection: TextSelection.collapsed(offset: mention.length),
    );
  }

  String _currentModePillTitle() {
    return switch (selectedModel) {
      'curriculum-mode' => _selectedSubject.pillTitle,
      'general-mode' => '🌐 العام',
      'research-mode' => '🔬 وضع البحوث',
      'debate-mode' => '📖 القاموس السريع',
      'offline-model' => '🧠 ذاكرلي بدون نت',
      _ => _selectedSubject.pillTitle,
    };
  }

  Future<void> _showModeMenu() async {
    final pillContext = _modePillKey.currentContext;
    if (pillContext == null) return;
    final box = pillContext.findRenderObject() as RenderBox;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final position = RelativeRect.fromRect(
      Rect.fromPoints(
        box.localToGlobal(Offset(0, box.size.height + 6), ancestor: overlay),
        box.localToGlobal(
          box.size.bottomRight(const Offset(0, 6)),
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );
    final colorScheme = Theme.of(context).colorScheme;
    final textStyle = TextStyle(
      color: colorScheme.onSurface,
      fontFamily: 'Cairo',
      fontWeight: FontWeight.w600,
      fontSize: 14,
    );

    final selection = await showMenu<String>(
      context: context,
      position: position,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      color: colorScheme.surface,
      items: [
        PopupMenuItem<String>(
          value: 'curriculum-submenu',
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Row(
              children: [
                Text('📚 المنهج', style: textStyle),
                const Spacer(),
                Icon(
                  Icons.chevron_left_rounded,
                  size: 18,
                  color: colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
        PopupMenuItem<String>(
          value: 'research-mode',
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Row(
              children: [
                Text('🔬 وضع البحوث', style: textStyle),
                if (selectedModel == 'research-mode') ...[
                  const Spacer(),
                  Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: colorScheme.primary,
                  ),
                ],
              ],
            ),
          ),
        ),
        PopupMenuItem<String>(
          value: 'general-mode',
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Row(
              children: [
                Text('🌐 العام', style: textStyle),
                if (selectedModel == 'general-mode') ...[
                  const Spacer(),
                  Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: colorScheme.primary,
                  ),
                ],
              ],
            ),
          ),
        ),
        PopupMenuItem<String>(
          value: 'debate-mode',
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Row(
              children: [
                Text('📖 القاموس السريع', style: textStyle),
                if (selectedModel == 'debate-mode') ...[
                  const Spacer(),
                  Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: colorScheme.primary,
                  ),
                ],
              ],
            ),
          ),
        ),
        PopupMenuItem<String>(
          value: 'offline-model',
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Row(
              children: [
                Text('🧠 ذاكرلي بدون نت', style: textStyle),
                if (selectedModel == 'offline-model') ...[
                  const Spacer(),
                  Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: colorScheme.primary,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (_pinnedSkills.isNotEmpty) ...[
          const PopupMenuDivider(),
          for (final skill in _pinnedSkills)
            PopupMenuItem<String>(
              value: 'skill:${skill.id}',
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: Row(
                  children: [
                    Text(
                      skill.subject.emoji,
                      style: const TextStyle(fontSize: 16),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        skill.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textStyle,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );

    if (!mounted || selection == null) return;
    HapticFeedback.selectionClick();

    if (selection == 'curriculum-submenu') {
      await _showSubjectsSubMenu();
      return;
    }

    if (selection.startsWith('skill:')) {
      final skillId = selection.substring(6);
      final skill = _pinnedSkills.firstWhere(
        (s) => s.id == skillId,
        orElse: () => _pinnedSkills.first,
      );
      _launchSkill(skill);
      return;
    }

    final switchedFromOffline = selectedModel == 'offline-model' &&
        selection == 'research-mode';
    setState(() {
      selectedModel = selection;
    });
    if (switchedFromOffline && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('وضع البحوث أونلاين فقط؛ تم الانتقال إلى وضع البحوث.'),
        ),
      );
    }
  }

  Future<void> _showSubjectsSubMenu() async {
    final pillContext = _modePillKey.currentContext;
    if (pillContext == null) return;
    final box = pillContext.findRenderObject() as RenderBox;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final position = RelativeRect.fromRect(
      Rect.fromPoints(
        box.localToGlobal(Offset(0, box.size.height + 6), ancestor: overlay),
        box.localToGlobal(
          box.size.bottomRight(const Offset(0, 6)),
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );
    final colorScheme = Theme.of(context).colorScheme;
    final textStyle = TextStyle(
      color: colorScheme.onSurface,
      fontFamily: 'Cairo',
      fontWeight: FontWeight.w600,
      fontSize: 14,
    );

    final chosenSubjectId = await showMenu<String>(
      context: context,
      position: position,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      color: colorScheme.surface,
      items: [
        for (final subject in {
          for (final s in CurriculumSubject.all) s.id: s,
        }.values)
          PopupMenuItem<String>(
            value: subject.id,
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Row(
                children: [
                  Text(subject.displayName, style: textStyle),
                  if (selectedModel == 'curriculum-mode' &&
                      _selectedSubject.id == subject.id) ...[
                    const Spacer(),
                    Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: colorScheme.primary,
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );

    if (!mounted || chosenSubjectId == null) return;
    HapticFeedback.selectionClick();
    setState(() {
      selectedModel = 'curriculum-mode';
      _selectedSubject = CurriculumSubject.byId(chosenSubjectId);
    });
  }

  Future<void> _openSettings() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsPage(
          settings: _settings,
          onThemeChanged: widget.onThemeChanged,
          onLaunchSkill: _launchSkill,
          onClearAll: () {
            unawaited(_clearAllSessions());
          },
        ),
      ),
    );
    widget.onThemeChanged(_settings['isDark'] ?? true);
    await _refreshSkills();
    if (mounted) setState(() {});
  }

  Widget _buildResearchControls(ColorScheme colorScheme) {
    final pathColor = _researchPath == ResearchPath.school
        ? const Color(0xFF2DD4BF)
        : const Color(0xFF818CF8);
    Widget chip({
      required String label,
      required bool selected,
      required VoidCallback onSelected,
      double fontSize = 12,
    }) =>
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: ChoiceChip(
            label: Text(label, style: TextStyle(fontSize: fontSize)),
            selected: selected,
            onSelected: (_) => onSelected(),
            visualDensity: VisualDensity.compact,
          ),
        );

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = ResponsiveLayout.isCompact(constraints.maxWidth);
        final chipFontSize = compact ? 11.0 : 12.0;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeInOut,
          width: double.infinity,
          height: ResponsiveLayout.researchControlsHeight(
            constraints.maxWidth,
          ),
          padding: EdgeInsets.fromLTRB(compact ? 8 : 12, 4, compact ? 8 : 12, 6),
          decoration: BoxDecoration(
        boxShadow: [
          BoxShadow(
            color: pathColor.withValues(alpha: 0.08),
            blurRadius: 16,
          ),
        ],
        border: Border(
          bottom: BorderSide(
            color: pathColor.withValues(alpha: 0.32),
          ),
        ),
      ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'مسار البحث',
                  style: TextStyle(fontFamily: 'Cairo', fontSize: 11),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      chip(
                        label: '🎓 مدرسي وعروض',
                        fontSize: chipFontSize,
                        selected: _researchPath == ResearchPath.school,
                        onSelected: () => setState(() {
                          _researchPath = ResearchPath.school;
                          if (_researchDepth == ResearchDepth.high) {
                            _researchDepth = ResearchDepth.medium;
                          }
                        }),
                      ),
                      chip(
                        label: '🏛️ أكاديمي ومعمّق',
                        fontSize: chipFontSize,
                        selected: _researchPath == ResearchPath.academic,
                        onSelected: () => setState(() {
                          _researchPath = ResearchPath.academic;
                          // The deep academic path is one automatic five-engine
                          // pipeline, so there is no manual level to pick.
                          _researchDepth = ResearchDepth.high;
                        }),
                      ),
                    ],
                  ),
                ),
                // The academic path shows the five engines only inside the
                // progress tracker, never as a second strip above the input.
                if (_researchPath != ResearchPath.academic) ...[
                  const Flexible(
                    child: Text(
                      'مستوى التفكير',
                      style: TextStyle(fontFamily: 'Cairo', fontSize: 11),
                    ),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final depth in ResearchDepth.values)
                            if (depth != ResearchDepth.high)
                              chip(
                                label: switch (depth) {
                                  ResearchDepth.low => 'Low',
                                  ResearchDepth.medium => 'Medium',
                                  ResearchDepth.high => 'High',
                                },
                                fontSize: chipFontSize,
                                selected: _researchDepth == depth,
                                onSelected: () =>
                                    setState(() => _researchDepth = depth),
                              ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_activeChat == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final messages = _activeChat!['messages'] as List;
    final colorScheme = Theme.of(context).colorScheme;

    final researchActive = selectedModel == 'research-mode';
    final researchTint = _researchPath == ResearchPath.school
        ? const Color(0xFF0F766E)
        : const Color(0xFF4F46E5);
    final researchGlow = researchActive
        ? researchTint.withValues(
            alpha: Theme.of(context).brightness == Brightness.dark ? 0.075 : 0.045,
          )
        : Colors.transparent;

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        bottom: selectedModel == 'research-mode'
            ? PreferredSize(
                preferredSize: Size.fromHeight(
                  ResponsiveLayout.researchControlsHeight(
                    MediaQuery.sizeOf(context).width,
                  ),
                ),
                child: _buildResearchControls(colorScheme),
              )
            : _isScrolled
            ? PreferredSize(
                preferredSize: const Size.fromHeight(1),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                ),
              )
            : null,
        title: LayoutBuilder(
          builder: (context, constraints) => ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: ResponsiveLayout.titleBudget(constraints.maxWidth),
            ),
            child: InkWell(
              key: _modePillKey,
              borderRadius: BorderRadius.circular(24),
              onTap: _showModeMenu,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                padding: const EdgeInsetsDirectional.only(
                  start: 14,
                  end: 10,
                  top: 6,
                  bottom: 6,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        _currentModePillTitle(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colorScheme.onSurface,
                          fontFamily: 'Cairo',
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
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
        onPin: (session) {
          setState(() {
            _chatController.togglePinned(session);
          });
        },
        onRename: (session) =>
            _showEditDialog('تعديل اسم المحادثة', session['title'], (val) {
          unawaited(
            _chatController.renameSession(session, val).then((_) {
              if (mounted) setState(() {});
            }),
          );
        }),
        onDelete: (session) => unawaited(_deleteSession(session)),
      ),
      floatingActionButton: (_showScrollBtn && messages.isNotEmpty)
          ? Padding(
              padding: const EdgeInsets.only(bottom: 72),
              child: FloatingActionButton.small(
                shape: const CircleBorder(),
                onPressed: _scrollToBottom,
                child: const Icon(Icons.arrow_downward_rounded),
              ),
            )
          : null,
      body: AnimatedContainer(
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeInOut,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              researchGlow,
              researchTint.withValues(
                alpha: researchActive
                    ? (Theme.of(context).brightness == Brightness.dark ? 0.026 : 0.016)
                    : 0,
              ),
              Theme.of(context).scaffoldBackgroundColor,
            ],
            stops: const [0, 0.46, 1],
          ),
        ),
        child: Column(
          children: [
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: messages.isEmpty
                  ? WelcomeView(
                      key: ValueKey(
                        'welcome-${_activeChat!['id']}-$selectedModel-${_selectedSubject.id}',
                      ),
                      modelType: selectedModel,
                      subject: _selectedSubject,
                      onQuestionSelected: (question) =>
                          _sendMessage(customText: question),
                      onSuggestionFill: (question) {
                        _controller.value = TextEditingValue(
                          text: question,
                          selection: TextSelection.collapsed(
                            offset: question.length,
                          ),
                        );
                      },
                    )
                  : ListView.builder(
                      key: ValueKey('chat-${_activeChat!['id']}'),
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                      itemCount: messages.length,
                      itemBuilder: (context, idx) => MessageBubble(
                        key: ValueKey(
                          'msg-${_activeChat!['id']}-$idx-${messages[idx]['role']}',
                        ),
                        msg: messages[idx],
                        isLastAi:
                            messages[idx]['role'] == 'ai' &&
                            idx == messages.length - 1,
                        isLoading: _isLoading,
                        fontSize:
                            ((_settings['chatFontSize'] as num?)?.toDouble() ??
                                    16.0)
                                .clamp(13.0, 22.0),
                        onEdit: () {
                          final userIndex = messages[idx]['role'] == 'ai'
                              ? idx - 1
                              : idx;
                          if (userIndex < 0 ||
                              messages[userIndex]['role'] != 'user') {
                            return;
                          }
                          _showEditDialog(
                            'تعديل السؤال',
                            messages[userIndex]['text'] as String? ?? '',
                            (val) async {
                              final messenger = ScaffoldMessenger.of(context);
                              try {
                                final oldAttachments =
                                    await _attachmentsFromMessage(
                                      messages[userIndex],
                                    );
                                await _sendMessage(
                                  customText: val,
                                  editIndex: userIndex,
                                  attachments: oldAttachments,
                                );
                              } catch (_) {
                                messenger.showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'تعذر فتح المرفقات المحفوظة لتعديل السؤال.',
                                    ),
                                  ),
                                );
                              }
                            },
                          );
                        },
                        onRegenerate: () {
                          final userIndex = idx - 1;
                          if (userIndex >= 0 &&
                              messages[userIndex]['role'] == 'user') {
                            unawaited(
                              _regenerateMessage(
                                messages[userIndex],
                                userIndex,
                              ),
                            );
                          }
                        },
                        onResearchAction: (action) => unawaited(
                          _handleResearchAction(
                            action,
                            messages[idx] as Map<String, dynamic>,
                          ),
                        ),
                        onModifyResponse: (action) => unawaited(
                          _chatController.modifyResponse(
                            messages[idx] as Map<String, dynamic>,
                            action,
                            showMessage: (message) {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(message)),
                                );
                              }
                            },
                          ),
                        ),
                      ),
                    ),
            ),
          ),
          ChatInput(
            key: _chatInputKey,
            controller: _controller,
            isLoading: _isLoading,
            isPreparingMessage: _isPreparingMessage,
            isDebateMode: selectedModel == 'debate-mode',
            isOfflineMode: selectedModel == 'offline-model',
            isOnlineModel:
                selectedModel == 'general-mode' ||
                selectedModel == 'curriculum-mode' ||
                selectedModel == 'research-mode',
            isGeneralMode: selectedModel == 'general-mode',
            isResearchMode: researchActive,
            subjectId: _selectedSubject.id,
            skills: _allSkills,
            onSuggestionSelected: (word) => _sendMessage(customText: word),
            onSend: (attachments) => _sendMessage(attachments: attachments),
            onStop: _stopGeneration,
          ),
          ],
        ),
      ),
    );
  }
}
