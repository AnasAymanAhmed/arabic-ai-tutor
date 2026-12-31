import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import '../features/math_sheet/math_sheet.dart';
import '../models/answer_style.dart';
import '../models/research_pdf_style.dart';
import '../models/skill.dart';
import '../services/offline_ai_service.dart';
import '../storage/app_storage.dart';
import 'skills_page.dart';

class SettingsPage extends StatefulWidget {
  final Map<String, dynamic> settings;
  final VoidCallback onClearAll;
  final ValueChanged<bool> onThemeChanged;
  final ValueChanged<Skill>? onLaunchSkill;

  const SettingsPage({
    super.key,
    required this.settings,
    required this.onClearAll,
    required this.onThemeChanged,
    this.onLaunchSkill,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late TextEditingController generalGeminiCtrl;
  late TextEditingController curriculumGeminiCtrl1;
  late TextEditingController curriculumGeminiCtrl2;
  late TextEditingController researchGoogleCtrl;
  late TextEditingController researchGroqCtrl;
  late TextEditingController researchOpenRouterCtrl;
  late TextEditingController researchSambaNovaCtrl;
  late TextEditingController researchMistralCtrl;
  late TextEditingController researchTavilyCtrl;
  late ResearchPdfStyle _pdfStyle;
  late TextEditingController instCtrl;
  AnswerStyleSettings _answerStyle = const AnswerStyleSettings();
  late bool isDark;
  late bool _offlineGpuEnabled;
  late double chatFontSize;
  final List<bool> _showGeminiKeys = [false, false, false];
  final List<bool> _showResearchKeys = [
    false,
    false,
    false,
    false,
    false,
    false,
  ];
  bool _isModelDownloaded = false;
  String? _modelPath;
  int? _modelSize;
  String? _modelError;
  final List<_KeyHealth> _keyHealth = List<_KeyHealth>.filled(3, const _KeyHealth.checking());
  final List<_KeyHealth> _researchKeyHealth = List<_KeyHealth>.filled(
    6,
    const _KeyHealth.checking(),
  );
  DateTime? _curriculumLastUpdated;
  List<String> _curriculumFiles = const [];
  bool _isSyncingCurriculum = false;
  String? _curriculumSyncError;

  @override
  void initState() {
    super.initState();
    generalGeminiCtrl = TextEditingController(text: widget.settings['geminiGeneralKey'] ?? '');
    curriculumGeminiCtrl1 = TextEditingController(text: widget.settings['geminiCurriculumKey1'] ?? '');
    curriculumGeminiCtrl2 = TextEditingController(text: widget.settings['geminiCurriculumKey2'] ?? '');
    researchGoogleCtrl = TextEditingController(
      text: widget.settings['researchGoogleKeys'] ?? '',
    );
    researchGroqCtrl = TextEditingController(
      text: widget.settings['researchGroqKeys'] ?? '',
    );
    researchOpenRouterCtrl = TextEditingController(
      text: widget.settings['researchOpenRouterKeys'] ?? '',
    );
    researchSambaNovaCtrl = TextEditingController(
      text: widget.settings['researchSambaNovaKeys'] ?? '',
    );
    researchMistralCtrl = TextEditingController(
      text: widget.settings['researchMistralKeys'] ?? '',
    );
    researchTavilyCtrl = TextEditingController(
      text: widget.settings['researchTavilyKeys'] ?? '',
    );
    _pdfStyle = ResearchPdfStyle.fromSettings(widget.settings);
    instCtrl = TextEditingController(text: widget.settings['customInstruction']);
    _answerStyle = AnswerStyleSettings.fromMap(widget.settings);
    isDark = widget.settings['isDark'] ?? true;
    _offlineGpuEnabled = widget.settings['offlineGpuEnabled'] ?? true;
    chatFontSize = ((widget.settings['chatFontSize'] as num?)?.toDouble() ?? 16.0).clamp(13.0, 22.0);
    _checkApiKeys();
    _refreshModelStatus();
    _loadCurriculumStatus();
  }

  @override
  void dispose() {
    generalGeminiCtrl.dispose();
    curriculumGeminiCtrl1.dispose();
    curriculumGeminiCtrl2.dispose();
    researchGoogleCtrl.dispose();
    researchGroqCtrl.dispose();
    researchOpenRouterCtrl.dispose();
    researchSambaNovaCtrl.dispose();
    researchMistralCtrl.dispose();
    researchTavilyCtrl.dispose();
    instCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshModelStatus() async {
    try {
      final path = await OfflineAiService.downloadedModelPath();
      final size = path == null ? null : await OfflineAiService.modelFileSize(path);
      if (mounted) {
        setState(() {
          _modelPath = path;
          _modelSize = size;
          _isModelDownloaded = path != null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _modelError = 'تعذر التحقق من النموذج: $error');
    }
  }

  List<String> get _apiKeys => [
        generalGeminiCtrl.text.trim(),
        curriculumGeminiCtrl1.text.trim(),
        curriculumGeminiCtrl2.text.trim(),
      ];

  Future<void> _checkApiKeys() async {
    setState(() {
      _keyHealth.setAll(0, List<_KeyHealth>.filled(3, const _KeyHealth.checking()));
    });
    final keys = _apiKeys;
    final results = await Future.wait(keys.map(_checkApiKey));
    if (mounted) setState(() => _keyHealth.setAll(0, results));
  }

  Future<_KeyHealth> _checkApiKey(String key) async {
    final effectiveKey = AppStorage.resolveGeminiKey(key);
    final uri = Uri.https(
      'generativelanguage.googleapis.com',
      '/v1beta/models/gemini-3.5-flash-lite',
      {'key': effectiveKey},
    );
    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 5));
      if (response.statusCode == 200) return const _KeyHealth.online();
      if (response.statusCode == 429) return const _KeyHealth.error('انتهت الحصة المؤقتة');
      if (response.statusCode == 400 || response.statusCode == 403) {
        return const _KeyHealth.error('مفتاح غير صالح');
      }
      return _KeyHealth.error('تعذر التحقق (HTTP ${response.statusCode})');
    } on TimeoutException {
      return const _KeyHealth.error('انتهت مهلة الاتصال');
    } on SocketException {
      return const _KeyHealth.error('لا يوجد اتصال بالإنترنت');
    } on IOException {
      return const _KeyHealth.error('لا يوجد اتصال بالإنترنت');
    } on http.ClientException {
      return const _KeyHealth.error('لا يوجد اتصال بالإنترنت');
    }
  }

  Future<void> _loadCurriculumStatus() async {
    final updatedAt = await AppStorage.curriculumLastUpdated();
    final files = await AppStorage.curriculumSyncedFiles();
    if (mounted) {
      setState(() {
        _curriculumLastUpdated = updatedAt;
        _curriculumFiles = files;
      });
    }
  }

  Future<void> _syncCurriculum() async {
    setState(() {
      _isSyncingCurriculum = true;
      _curriculumSyncError = null;
    });
    String message;
    try {
      final result = await AppStorage.syncCurriculum();
      if (result.succeeded) {
        _curriculumLastUpdated = result.updatedAt;
        _curriculumFiles = result.files;
        widget.settings['curriculumLastUpdated'] = result.updatedAt!.toIso8601String();
        message = 'تم تحديث المنهج وحفظ ${result.files.length} ملفًا.';
      } else {
        _curriculumSyncError = result.error ?? 'تعذر تحديث المنهج.';
        message = _curriculumSyncError!;
      }
    } catch (error) {
      _curriculumSyncError = 'تعذر تحديث المنهج: $error';
      message = _curriculumSyncError!;
    } finally {
      if (mounted) setState(() => _isSyncingCurriculum = false);
    }
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _relinkModel() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.any, allowMultiple: false);
      if (result == null) return;
      if (result.files.isEmpty || result.files.first.path == null) {
        throw FileSystemException('تعذر الوصول إلى الملف المحدد.');
      }
      final path = result.files.first.path!;
      if (!path.toLowerCase().endsWith('.task')) {
        throw const FormatException('اختر ملفًا بامتداد .task.');
      }
      await OfflineAiService.linkModelFile(path);
      final size = await OfflineAiService.modelFileSize(path);
      if (mounted) {
        setState(() {
          _modelPath = path;
          _modelSize = size;
          _isModelDownloaded = true;
          _modelError = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _modelError = 'تعذر ربط النموذج: $error');
    }
  }

  Future<void> _deleteModel() async {
    try {
      await OfflineAiService.deleteModel();
      if (mounted) {
        setState(() {
          _isModelDownloaded = false;
          _modelPath = null;
          _modelSize = null;
          _modelError = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _modelError = 'تعذر إلغاء ربط النموذج: $error');
    }
  }

  Future<void> _pasteKey(TextEditingController controller) async {
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clipboard?.text?.trim();
    if (text != null && text.isNotEmpty) {
      controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
  }

  Future<void> _pasteAndDistributeKeys() async {
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clipboard?.text ?? '';
    final matches = RegExp(r'(?:AQ\.|AIza)[0-9A-Za-z_.-]{25,}')
        .allMatches(text)
        .map((m) => m.group(0)!)
        .toList();
    if (matches.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('لم يتم العثور على مفاتيح Gemini صالحة في الحافظة.'),
          ),
        );
      }
      return;
    }
    final controllers = [
      generalGeminiCtrl,
      curriculumGeminiCtrl1,
      curriculumGeminiCtrl2,
    ];
    for (var i = 0; i < matches.length && i < controllers.length; i++) {
      controllers[i].text = matches[i];
    }
    final count = matches.length > 3 ? 3 : matches.length;
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم توزيع $count من أصل 3 مفاتيح، جارٍ الفحص...')),
      );
    }
    await _saveSettings();
    await _checkApiKeys();
  }

  Future<void> _pasteAndDistributeResearchKeys() async {
    final clipboard = await Clipboard.getData(Clipboard.kTextPlain);
    final text = clipboard?.text ?? '';
    final matches = RegExp(
      r'(?:AQ\.[A-Za-z0-9_.-]+|AIza[A-Za-z0-9_-]{25,}|gsk_[A-Za-z0-9_-]+|sk-or-[A-Za-z0-9_-]+|tvly-[A-Za-z0-9_-]+|[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})',
    ).allMatches(text).map((match) => match.group(0)!).toSet();
    if (matches.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'لم يتم العثور على مفاتيح Google أو Groq أو OpenRouter أو '
              'SambaNova أو Mistral أو Tavily.',
            ),
          ),
        );
      }
      return;
    }

    final google = <String>[];
    final groq = <String>[];
    final openRouter = <String>[];
    final sambaNova = <String>[];
    final tavily = <String>[];
    for (final key in matches) {
      if (key.startsWith('AQ.') || key.startsWith('AIza')) {
        google.add(key);
      } else if (key.startsWith('gsk_')) {
        groq.add(key);
      } else if (key.startsWith('sk-or-')) {
        openRouter.add(key);
      } else if (key.startsWith('tvly-')) {
        tavily.add(key);
      } else {
        // SambaNova Cloud issues UUID-shaped keys.
        sambaNova.add(key);
      }
    }
    researchGoogleCtrl.text = google.join(', ');
    researchGroqCtrl.text = groq.join(', ');
    researchOpenRouterCtrl.text = openRouter.join(', ');
    researchSambaNovaCtrl.text = sambaNova.join(', ');
    researchTavilyCtrl.text = tavily.join(', ');
    await _saveSettings();
    await _checkResearchKeys();
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم توزيع ${matches.length} مفتاحًا وحفظها.')),
      );
    }
  }

  List<String> _researchKeysIn(TextEditingController controller) =>
      controller.text
          .split(RegExp(r'[\s,;]+'))
          .map((key) => key.trim())
          .where((key) => key.isNotEmpty)
          .toList(growable: false);

  String _firstResearchKey(TextEditingController controller) {
    final keys = _researchKeysIn(controller);
    return keys.isEmpty ? '' : keys.first;
  }

  Future<void> _checkResearchKeys() async {
    final controllers = [
      researchGoogleCtrl,
      researchGroqCtrl,
      researchOpenRouterCtrl,
      researchTavilyCtrl,
      researchSambaNovaCtrl,
      researchMistralCtrl,
    ];
    setState(() {
      _researchKeyHealth.setAll(
        0,
        List<_KeyHealth>.filled(
          controllers.length,
          const _KeyHealth.checking(),
        ),
      );
    });
    final results = await Future.wait([
      for (var index = 0; index < controllers.length; index++)
        _checkResearchProvider(
          _firstResearchKey(controllers[index]),
          index,
        ),
    ]);
    if (mounted) setState(() => _researchKeyHealth.setAll(0, results));
  }

  Future<_KeyHealth> _checkResearchProvider(String key, int provider) async {
    if (key.isEmpty) return const _KeyHealth.error('لم يُضف مفتاح');
    final uri = switch (provider) {
      0 => Uri.https(
          'generativelanguage.googleapis.com',
          '/v1beta/models/gemini-3.5-flash-lite',
          {'key': key},
        ),
      1 => Uri.parse('https://api.groq.com/openai/v1/models'),
      2 => Uri.parse('https://openrouter.ai/api/v1/models'),
      4 => Uri.parse('https://api.sambanova.ai/v1/models'),
      5 => Uri.parse('https://api.mistral.ai/v1/models'),
      _ => Uri.https('api.tavily.com', '/search'),
    };
    try {
      final response = provider == 3
          ? await http
              .post(
                uri,
                headers: const {'Content-Type': 'application/json'},
                body: jsonEncode({
                  'api_key': key,
                  'query': 'test',
                  'max_results': 1,
                }),
              )
              .timeout(const Duration(seconds: 8))
          : await http
              .get(
                uri,
                headers: provider == 0 ? null : {'Authorization': 'Bearer $key'},
              )
              .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) return const _KeyHealth.online();
      if (response.statusCode == 429) {
        return const _KeyHealth.error('حصة مؤقتة/محدودة');
      }
      if (response.statusCode == 400 ||
          response.statusCode == 401 ||
          response.statusCode == 403) {
        return const _KeyHealth.error('مفتاح غير صالح');
      }
      return _KeyHealth.error('تعذر التحقق (HTTP ${response.statusCode})');
    } on TimeoutException {
      return const _KeyHealth.error('انتهت مهلة الاتصال');
    } on SocketException {
      return const _KeyHealth.error('لا يوجد اتصال بالإنترنت');
    } on IOException {
      return const _KeyHealth.error('لا يوجد اتصال بالإنترنت');
    } on http.ClientException {
      return const _KeyHealth.error('لا يوجد اتصال بالإنترنت');
    }
  }

  Future<void> _saveSettings() async {
    widget.settings['geminiGeneralKey'] = generalGeminiCtrl.text.trim();
    widget.settings['geminiCurriculumKey1'] = curriculumGeminiCtrl1.text.trim();
    widget.settings['geminiCurriculumKey2'] = curriculumGeminiCtrl2.text.trim();
    widget.settings['researchGoogleKeys'] = researchGoogleCtrl.text.trim();
    widget.settings['researchGroqKeys'] = researchGroqCtrl.text.trim();
    widget.settings['researchOpenRouterKeys'] =
        researchOpenRouterCtrl.text.trim();
    widget.settings['researchSambaNovaKeys'] =
        AppStorage.normalizeResearchKeys(researchSambaNovaCtrl.text).join(', ');
    widget.settings['researchMistralKeys'] =
        AppStorage.normalizeResearchKeys(researchMistralCtrl.text).join(', ');
    widget.settings['researchTavilyKeys'] = researchTavilyCtrl.text.trim();
    widget.settings['researchPdfStyle'] = _pdfStyle.id;
    widget.settings['customInstruction'] = instCtrl.text.trim();
    widget.settings.addAll(_answerStyle.toMap());
    widget.settings['isDark'] = isDark;
    widget.settings['chatFontSize'] = chatFontSize;
    widget.settings['offlineGpuEnabled'] = _offlineGpuEnabled;
    await AppStorage.saveSettings(widget.settings);
  }

  void _updateAnswerStyle(AnswerStyleSettings next) {
    setState(() => _answerStyle = next);
    widget.settings.addAll(next.toMap());
    unawaited(AppStorage.saveSettings(widget.settings));
  }

  Widget _answerStyleDropdown<T>({
    required String label,
    required T value,
    required List<T> values,
    required String Function(T value) labelOf,
    required ValueChanged<T> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DropdownButtonFormField<T>(
        key: ValueKey<String>('$T-${value.toString()}'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        items: [
          for (final item in values)
            DropdownMenuItem<T>(value: item, child: Text(labelOf(item))),
        ],
        onChanged: (selected) {
          if (selected != null) onChanged(selected);
        },
      ),
    );
  }

  String _apiKeysSummary() {
    final checking = _keyHealth.where((k) => k.status == _KeyStatus.checking).length;
    if (checking == 3) return 'جارٍ فحص المفاتيح...';
    final online = _keyHealth.where((k) => k.status == _KeyStatus.online).length;
    final errors = _keyHealth.where((k) => k.status == _KeyStatus.error).length;
    if (online == 3) return '3 من 3 مفاتيح شغالة';
    if (checking > 0) return '$online شغالين • $checking جارٍ الفحص';
    if (online == 0) return 'لا توجد مفاتيح شغالة • $errors متوقف';
    return '$online شغالين • $errors متوقف';
  }

  String _researchKeysSummary() {
    final total = _researchKeyHealth.length;
    final checking =
        _researchKeyHealth.where((key) => key.status == _KeyStatus.checking).length;
    if (checking == total) return 'حالة مفاتيح البحوث غير معروفة';
    final online =
        _researchKeyHealth.where((key) => key.status == _KeyStatus.online).length;
    final errors =
        _researchKeyHealth.where((key) => key.status == _KeyStatus.error).length;
    if (online == total) return 'المزوّدون الستة متصلون';
    if (online == 0 && errors > 0) return 'تعذر التحقق من مفاتيح بعض المزوّدين';
    if (online == 0) return 'لم يتم التحقق من مفاتيح البحث بعد';
    return '$online مزوّد متصل • $errors يحتاج إلى مراجعة';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _saveSettings();
        if (!context.mounted) return;
        Navigator.of(context).pop();
      },
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
        appBar: AppBar(title: const Text('الإعدادات والخصوصية')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SwitchListTile(
              title: const Text('الوضع الليلي (Dark Mode)'),
              subtitle: Text(isDark ? 'مفعل (اللون الأسود)' : 'معطل (اللون الأبيض)'),
              secondary: Icon(isDark ? Icons.dark_mode : Icons.light_mode, color: colorScheme.primary),
              value: isDark,
              onChanged: (val) async {
                setState(() => isDark = val);
                widget.settings['isDark'] = val;
                await AppStorage.saveSettings(widget.settings);
                widget.onThemeChanged(val);
              },
            ),
            const SizedBox(height: 8),
            Card(
              color: colorScheme.surfaceContainerLow,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.format_size_rounded, color: colorScheme.primary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'حجم خط المحادثة',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        Text(
                          chatFontSize.toStringAsFixed(1),
                          style: TextStyle(
                            fontFamily: 'Cairo',
                            fontWeight: FontWeight.w700,
                            color: colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: chatFontSize,
                      min: 13.0,
                      max: 22.0,
                      divisions: 18,
                      label: chatFontSize.toStringAsFixed(1),
                      onChanged: (val) {
                        setState(() => chatFontSize = val);
                        widget.settings['chatFontSize'] = val;
                      },
                      onChangeEnd: (val) async {
                        widget.settings['chatFontSize'] = val;
                        await AppStorage.saveSettings(widget.settings);
                      },
                    ),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'معاينة: مرحبًا بك في ذاكرلي! هذا شكل الخط في المحادثة.',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: chatFontSize,
                          height: 1.7,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 24),
            Card(
              color: colorScheme.surfaceContainerLow,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.cloud_sync_outlined, color: colorScheme.primary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('مزامنة المنهج', style: Theme.of(context).textTheme.titleMedium),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _curriculumLastUpdated == null
                          ? 'لم تتم مزامنة المنهج عبر GitHub بعد.'
                          : 'آخر تحديث: ${_formatCurriculumTimestamp(_curriculumLastUpdated!)}',
                      style: TextStyle(color: colorScheme.onSurfaceVariant),
                    ),
                    if (_curriculumLastUpdated != null || _curriculumFiles.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        '${_curriculumFiles.length} ملفات محفوظة: '
                        '${_curriculumFiles.map((file) => file.split('/').last).join(', ')}',
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    ],
                    if (_curriculumSyncError != null) ...[
                      const SizedBox(height: 8),
                      Text(_curriculumSyncError!, style: TextStyle(color: colorScheme.error)),
                    ],
                    const SizedBox(height: 12),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: FilledButton.icon(
                        onPressed: _isSyncingCurriculum ? null : _syncCurriculum,
                        icon: _isSyncingCurriculum
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.sync),
                        label: Text(_isSyncingCurriculum ? 'جارٍ التحديث...' : 'تحديث المنهج والكلمات الآن'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              color: colorScheme.surfaceContainerLow,
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                initiallyExpanded: false,
                leading: Icon(Icons.key_rounded, color: colorScheme.primary),
                title: Text(
                  'مفاتيح الذكاء الاصطناعي (Gemini API)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                subtitle: Text(
                  _apiKeysSummary(),
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12.5,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: _pasteAndDistributeKeys,
                          icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                          label: const Text(
                            'لصق وتوزيع الـ 3 مفاتيح تلقائيًا',
                            style: TextStyle(fontFamily: 'Cairo'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'إعادة التحقق',
                        onPressed: _checkApiKeys,
                        icon: const Icon(Icons.refresh),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _apiKeyField(
                    controller: generalGeminiCtrl,
                    index: 0,
                    label: 'Gemini API — مفتاح 1 (الوضع العام)',
                  ),
                  const SizedBox(height: 12),
                  _apiKeyField(
                    controller: curriculumGeminiCtrl1,
                    index: 1,
                    label: 'Gemini API — مفتاح 2 (المنهج الأساسي)',
                  ),
                  const SizedBox(height: 12),
                  _apiKeyField(
                    controller: curriculumGeminiCtrl2,
                    index: 2,
                    label: 'Gemini API — مفتاح 3 (احتياطي المنهج)',
                  ),
                ],
              ),
            ),
            Card(
              color: colorScheme.surfaceContainerLow,
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                leading: Icon(
                  Icons.calculate_outlined,
                  color: colorScheme.primary,
                ),
                title: Text(
                  'ورقة الماث',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                subtitle: Text(
                  'شكل الورقة · اللغة · الخط · القالب · تصدير صورة PNG',
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                children: [
                  const MathSheetSettingsPanel(),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                MathSheetPage(appSettings: widget.settings),
                          ),
                        );
                      },
                      icon: const Icon(Icons.auto_awesome, size: 18),
                      label: const Text(
                        'تجربة ورقة الماث',
                        style: TextStyle(fontFamily: 'Cairo'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Card(
              color: colorScheme.surfaceContainerLow,
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                leading: Icon(Icons.science_outlined, color: colorScheme.primary),
                title: Text(
                  '🔑 مفاتيح وضع البحوث',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                subtitle: Text(
                  'Google وGroq وOpenRouter وSambaNova وMistral وTavily '
                  'للبحث الأكاديمي والويب',
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: _pasteAndDistributeResearchKeys,
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 18),
                      label: const Text('لصق وتوزيع المفاتيح تلقائيًا'),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _researchKeysSummary(),
                          style: TextStyle(
                            color: colorScheme.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'التحقق من المزوّدين',
                        onPressed: _checkResearchKeys,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      'عند غياب مفاتيح Google هنا، يستخدم البحث مفاتيح Google الأساسية كاحتياطي.',
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _researchKeyField(
                    controller: researchGoogleCtrl,
                    index: 0,
                    label: 'Google (AQ. / AIza) — مفاتيح مفصولة بفواصل',
                  ),
                  const SizedBox(height: 10),
                  _researchKeyField(
                    controller: researchGroqCtrl,
                    index: 1,
                    label: 'Groq (gsk_) — مفاتيح مفصولة بفواصل',
                  ),
                  const SizedBox(height: 10),
                  _researchKeyField(
                    controller: researchOpenRouterCtrl,
                    index: 2,
                    label: 'OpenRouter (sk-or-) — مفاتيح مفصولة بفواصل',
                  ),
                  const SizedBox(height: 10),
                  _researchKeyField(
                    controller: researchSambaNovaCtrl,
                    index: 4,
                    label: 'SambaNova Cloud — مفاتيح متعددة (حتى '
                        '${AppStorage.maxResearchKeysPerProvider})',
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'DeepSeek-R1 وMeta-Llama-3.3-70B-Instruct — تدوير تلقائي '
                    'عند 429 أو تجاوز مهلة 90 ثانية.',
                    style: TextStyle(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _researchKeyField(
                    controller: researchMistralCtrl,
                    index: 5,
                    label: 'Mistral AI — مفاتيح متعددة (حتى '
                        '${AppStorage.maxResearchKeysPerProvider})',
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'mistral-large-latest وcodestral-latest — تدوير تلقائي عند '
                    '429 أو تجاوز مهلة 90 ثانية.',
                    style: TextStyle(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _researchKeyField(
                    controller: researchTavilyCtrl,
                    index: 3,
                    label: 'Tavily (tvly-) — مفاتيح مفصولة بفواصل',
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton.icon(
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        await _saveSettings();
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text('تم حفظ مفاتيح وضع البحوث.'),
                          ),
                        );
                      },
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('حفظ المفاتيح'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Card(
              color: colorScheme.surfaceContainerLow,
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                leading: Icon(Icons.picture_as_pdf_outlined, color: colorScheme.primary),
                title: Text(
                  '🎨 قالب تصدير PDF',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                subtitle: Text(
                  _pdfStyle.label,
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                children: [
                  for (final style in ResearchPdfStyle.values)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      selected: style == _pdfStyle,
                      trailing: Icon(
                        style == _pdfStyle
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color: style == _pdfStyle
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                      ),
                      title: Text(
                        style.label,
                        style: const TextStyle(fontFamily: 'Cairo'),
                      ),
                      subtitle: Text(
                        style.isLuxury
                            ? 'HTML + CSS + KaTeX: ترويسات كحلية هادئة، صناديق '
                                'نظريات مظللة، جداول مقارنة مخططة، وأشكال '
                                'المحرك الرابع بدقة عالية.'
                            : 'تنضيد أكاديمي أحادي اللون كلاسيكي مع الحواشي '
                                'والجداول والمراجع.',
                        style: TextStyle(
                          color: colorScheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                      onTap: () async {
                        if (_pdfStyle == style) return;
                        setState(() => _pdfStyle = style);
                        await _saveSettings();
                      },
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Card(
              color: colorScheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(
                  color: colorScheme.primary.withValues(alpha: 0.25),
                ),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () {
                  HapticFeedback.selectionClick();
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SkillsPage(
                        onLaunchSkill: (skill) {
                          Navigator.pop(context); // Close SkillsPage
                          if (widget.onLaunchSkill != null) {
                            Navigator.pop(context); // Close SettingsPage
                            widget.onLaunchSkill!(skill);
                          }
                        },
                      ),
                    ),
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colorScheme.primaryContainer,
                        ),
                        child: Icon(
                          Icons.auto_awesome_rounded,
                          color: colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '✨ المهارات',
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'إدارة المهارات المخصصة وطريقة تنفيذ المهام',
                              style: TextStyle(
                                color: colorScheme.onSurfaceVariant,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              color: colorScheme.surfaceContainerLow,
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.tune_rounded, color: colorScheme.primary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'طريقة الإجابة',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'اختار لغة الرد لكل مجموعة مواد وأسلوب الشرح.',
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _answerStyleDropdown<ReplyLanguage>(
                      label: 'المواد الإنجليزية (English / Math / Science / Computer)',
                      value: _answerStyle.englishSubjects,
                      values: ReplyLanguage.values,
                      labelOf: (value) => value.label,
                      onChanged: (value) =>
                          _updateAnswerStyle(_answerStyle.copyWith(englishSubjects: value)),
                    ),
                    _answerStyleDropdown<ReplyLanguage>(
                      label: 'المواد العربية (عربي / تاريخ / فلسفة)',
                      value: _answerStyle.arabicSubjects,
                      values: ReplyLanguage.values,
                      labelOf: (value) => value.label,
                      onChanged: (value) =>
                          _updateAnswerStyle(_answerStyle.copyWith(arabicSubjects: value)),
                    ),
                    _answerStyleDropdown<ReplyLanguage>(
                      label: 'الوضع العام (بدون مادة)',
                      value: _answerStyle.generalMode,
                      values: ReplyLanguage.values,
                      labelOf: (value) => value.label,
                      onChanged: (value) =>
                          _updateAnswerStyle(_answerStyle.copyWith(generalMode: value)),
                    ),
                    _answerStyleDropdown<ExplanationStyle>(
                      label: 'أسلوب الشرح',
                      value: _answerStyle.explanation,
                      values: ExplanationStyle.values,
                      labelOf: (value) => value.label,
                      onChanged: (value) =>
                          _updateAnswerStyle(_answerStyle.copyWith(explanation: value)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              color: colorScheme.surfaceContainerLow,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.smart_toy_outlined, color: colorScheme.primary),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'نموذج ذكاء اصطناعي بدون إنترنت (.task)',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _isModelDownloaded
                          ? '🟢 النموذج متصل وجاهز للعمل بدون نت'
                          : 'ضع ملف gemma-3n-E2B-it-int4.task في مجلد التنزيلات وسيُكتشف تلقائيًا، أو حدده يدويًا.',
                      style: TextStyle(color: colorScheme.onSurfaceVariant),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('تسريع النموذج باستخدام GPU'),
                      subtitle: const Text('سيعود التطبيق تلقائيًا إلى CPU إذا لم يعمل GPU على جهازك.'),
                      value: _offlineGpuEnabled,
                      onChanged: (enabled) async {
                        setState(() => _offlineGpuEnabled = enabled);
                        await _saveSettings();
                      },
                    ),
                    if (_modelPath != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${_modelPath!.split('/').last}${_modelSize == null ? '' : '  •  ${_formatBytes(_modelSize!)}'}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textDirection: TextDirection.ltr,
                              style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 12),
                            ),
                          ),
                          IconButton(
                            tooltip: 'إلغاء ربط النموذج',
                            visualDensity: VisualDensity.compact,
                            onPressed: _deleteModel,
                            icon: const Icon(Icons.delete_outline, size: 19),
                          ),
                        ],
                      ),
                    ],
                    if (_modelError != null) ...[
                      const SizedBox(height: 8),
                      Text(_modelError!, style: TextStyle(color: colorScheme.error)),
                    ],
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _relinkModel,
                      icon: const Icon(Icons.attach_file),
                      label: const Text('تحديد ملف النموذج الموجود على الهاتف'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () async {
                await _saveSettings();
                if (context.mounted) Navigator.pop(context, true);
              },
              icon: const Icon(Icons.save),
              label: const Text('حفظ الإعدادات'),
            ),
            const Divider(height: 32),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: colorScheme.error),
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (ctx) => Directionality(
                    textDirection: TextDirection.rtl,
                    child: AlertDialog(
                      title: const Text('مسح كل المحادثات؟'),
                      content: const Text('سيتم حذف جميع المحادثات المحفوظة نهائيًا.'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: colorScheme.error,
                            foregroundColor: colorScheme.onError,
                          ),
                          onPressed: () {
                            Navigator.pop(ctx);
                            Navigator.pop(context);
                            widget.onClearAll();
                          },
                          child: const Text('مسح الكل'),
                        ),
                      ],
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.delete_forever),
              label: const Text('مسح جميع المحادثات'),
            ),
          ],
        ),
      ),
    ),
    );
  }

  String _formatCurriculumTimestamp(DateTime timestamp) {
    final local = timestamp.toLocal();
    final now = DateTime.now();
    final date = DateUtils.isSameDay(local, now)
        ? 'اليوم'
        : '${local.year}/${local.month.toString().padLeft(2, '0')}/${local.day.toString().padLeft(2, '0')}';
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final time =
        '${hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')} ${local.hour < 12 ? 'ص' : 'م'}';
    return '$date $time';
  }

  String _formatBytes(int bytes) {
    final megabytes = bytes / (1024 * 1024);
    if (megabytes >= 1024) return '${(megabytes / 1024).toStringAsFixed(2)} GB';
    return '${megabytes.toStringAsFixed(1)} MB';
  }

  Widget _researchKeyField({
    required TextEditingController controller,
    required int index,
    required String label,
  }) {
    final visible = _showResearchKeys[index];
    final health = _researchKeyHealth[index];
    final dotColor = switch (health.status) {
      _KeyStatus.checking => const Color(0xFFFBBF24),
      _KeyStatus.online => const Color(0xFF22C55E),
      _KeyStatus.error => const Color(0xFFEF4444),
    };
    return Row(
      children: [
        Tooltip(
          message: health.error ??
              (health.status == _KeyStatus.online ? 'متصل' : 'جارٍ التحقق'),
          child: Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(shape: BoxShape.circle, color: dotColor),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: controller,
            obscureText: !visible,
            decoration: InputDecoration(
              labelText: label,
              helperText: health.error ?? 'يمكن إدخال عدة مفاتيح مفصولة بفواصل.',
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: visible ? 'إخفاء المفاتيح' : 'إظهار المفاتيح',
                    onPressed: () =>
                        setState(() => _showResearchKeys[index] = !visible),
                    icon: Icon(
                      visible ? Icons.visibility_off : Icons.visibility,
                    ),
                  ),
                  IconButton(
                    tooltip: 'لصق',
                    onPressed: () => _pasteKey(controller),
                    icon: const Icon(Icons.content_paste),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _apiKeyField({
    required TextEditingController controller,
    required int index,
    required String label,
  }) {
    final visible = _showGeminiKeys[index];
    final health = _keyHealth[index];
    final dotColor = switch (health.status) {
      _KeyStatus.checking => const Color(0xFFFBBF24),
      _KeyStatus.online => const Color(0xFF22C55E),
      _KeyStatus.error => const Color(0xFFEF4444),
    };
    return Row(
      children: [
        Tooltip(
          message: health.error ??
              (health.status == _KeyStatus.online ? 'شغال' : 'جارٍ الفحص...'),
          child: Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: dotColor,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextField(
            controller: controller,
            obscureText: !visible,
            decoration: InputDecoration(
              labelText: label,
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: visible ? 'إخفاء المفتاح' : 'إظهار المفتاح',
                    onPressed: () => setState(() => _showGeminiKeys[index] = !visible),
                    icon: Icon(visible ? Icons.visibility_off : Icons.visibility),
                  ),
                  IconButton(
                    tooltip: 'لصق المفتاح',
                    onPressed: () => _pasteKey(controller),
                    icon: const Icon(Icons.content_paste),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

enum _KeyStatus { checking, online, error }

class _KeyHealth {
  final _KeyStatus status;
  final String? error;

  const _KeyHealth.checking()
      : status = _KeyStatus.checking,
        error = null;
  const _KeyHealth.online()
      : status = _KeyStatus.online,
        error = null;
  const _KeyHealth.error(this.error) : status = _KeyStatus.error;
}
