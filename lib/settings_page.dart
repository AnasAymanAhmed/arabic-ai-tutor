import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'offline_ai_service.dart';
import 'storage.dart';

class SettingsPage extends StatefulWidget {
  final Map<String, dynamic> settings;
  final VoidCallback onClearAll;
  final ValueChanged<bool> onThemeChanged;

  const SettingsPage({
    super.key,
    required this.settings,
    required this.onClearAll,
    required this.onThemeChanged,
  });

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late TextEditingController generalGeminiCtrl;
  late TextEditingController curriculumGeminiCtrl1;
  late TextEditingController curriculumGeminiCtrl2;
  late TextEditingController instCtrl;
  late bool isDark;
  final List<bool> _showGeminiKeys = [false, false, false];
  bool _isModelDownloaded = false;
  bool _isModelPersistent = false;
  bool _isDownloadingModel = false;
  double _downloadProgress = 0;
  String? _modelError;
  DateTime? _curriculumLastUpdated;
  bool _isSyncingCurriculum = false;
  String? _curriculumSyncError;

  @override
  void initState() {
    super.initState();
    generalGeminiCtrl = TextEditingController(text: widget.settings['geminiGeneralKey'] ?? '');
    curriculumGeminiCtrl1 = TextEditingController(text: widget.settings['geminiCurriculumKey1'] ?? '');
    curriculumGeminiCtrl2 = TextEditingController(text: widget.settings['geminiCurriculumKey2'] ?? '');
    instCtrl = TextEditingController(text: widget.settings['customInstruction']);
    isDark = widget.settings['isDark'] ?? true;
    _refreshModelStatus();
    _loadCurriculumStatus();
  }

  @override
  void dispose() {
    generalGeminiCtrl.dispose();
    curriculumGeminiCtrl1.dispose();
    curriculumGeminiCtrl2.dispose();
    instCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshModelStatus() async {
    try {
      final downloaded = await OfflineAiService.isModelDownloaded();
      final persistent = await OfflineAiService.isUsingPersistentPublicStorage();
      if (mounted) {
        setState(() {
          _isModelDownloaded = downloaded;
          _isModelPersistent = persistent;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _modelError = 'تعذر التحقق من النموذج: $error');
    }
  }

  Future<void> _loadCurriculumStatus() async {
    final updatedAt = await AppStorage.curriculumLastUpdated();
    if (mounted) setState(() => _curriculumLastUpdated = updatedAt);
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
        widget.settings['curriculumLastUpdated'] = result.updatedAt!.toIso8601String();
        message = 'تم تحديث المنهج بنجاح.';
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

  Future<void> _downloadModel() async {
    setState(() {
      _isDownloadingModel = true;
      _downloadProgress = 0;
      _modelError = null;
    });
    try {
      await OfflineAiService.downloadModel((progress) {
        if (mounted) setState(() => _downloadProgress = progress);
      });
      final persistent = await OfflineAiService.isUsingPersistentPublicStorage();
      if (mounted) {
        setState(() {
          _isModelDownloaded = true;
          _isModelPersistent = persistent;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _modelError = 'فشل تنزيل النموذج: $error');
    } finally {
      if (mounted) setState(() => _isDownloadingModel = false);
    }
  }

  Future<void> _deleteModel() async {
    try {
      await OfflineAiService.deleteModel();
      if (mounted) {
        setState(() {
          _isModelDownloaded = false;
          _downloadProgress = 0;
          _modelError = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _modelError = 'تعذر حذف النموذج: $error');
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

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Directionality(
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
            const Divider(),
            ListTile(
              leading: Icon(Icons.bar_chart, color: colorScheme.primary),
              title: const Text('عدّاد الاستهلاك اليومي'),
              subtitle: Text('الأسئلة المرسلة اليوم: ${widget.settings['usageCount'] ?? 0} سؤال'),
            ),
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
                          ? 'لم تتم مزامنة المنهج بعد.'
                          : 'آخر تحديث: ${_curriculumLastUpdated!.toLocal().toString().substring(0, 16).replaceFirst('T', ' ')}',
                      style: TextStyle(color: colorScheme.onSurfaceVariant),
                    ),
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
            const SizedBox(height: 12),
            TextField(
              controller: instCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'التعليمات المخصصة (Custom Instructions)',
                hintText: 'مثال: اشرح بالعامية المصرية باختصار...',
                border: OutlineInputBorder(),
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
                            'نموذج ذكاء اصطناعي بدون إنترنت (~1 GB)',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _isDownloadingModel
                          ? 'جارٍ التنزيل: ${(100 * _downloadProgress).round()}%'
                          : _isModelDownloaded
                              ? _isModelPersistent
                                  ? 'النموذج محفوظ في مجلد Downloads العام ولن يُحذف عند إعادة تثبيت التطبيق.'
                                  : 'النموذج محفوظ داخل التطبيق؛ امنح إذن التخزين العام لحفظه عبر إعادة التثبيت.'
                              : 'نزّل النموذج لاستخدام الذكاء الاصطناعي دون اتصال.',
                      style: TextStyle(color: colorScheme.onSurfaceVariant),
                    ),
                    if (_isDownloadingModel) ...[
                      const SizedBox(height: 12),
                      LinearProgressIndicator(value: _downloadProgress),
                    ],
                    if (_modelError != null) ...[
                      const SizedBox(height: 8),
                      Text(_modelError!, style: TextStyle(color: colorScheme.error)),
                    ],
                    const SizedBox(height: 12),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: _isModelDownloaded
                          ? OutlinedButton.icon(
                              onPressed: _isDownloadingModel ? null : _deleteModel,
                              icon: const Icon(Icons.delete_outline),
                              label: const Text('حذف النموذج'),
                            )
                          : FilledButton.icon(
                              onPressed: _isDownloadingModel ? null : _downloadModel,
                              icon: const Icon(Icons.download),
                              label: const Text('تنزيل النموذج'),
                            ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () async {
                widget.settings['geminiGeneralKey'] = generalGeminiCtrl.text.trim();
                widget.settings['geminiCurriculumKey1'] = curriculumGeminiCtrl1.text.trim();
                widget.settings['geminiCurriculumKey2'] = curriculumGeminiCtrl2.text.trim();
                widget.settings['customInstruction'] = instCtrl.text.trim();
                widget.settings['isDark'] = isDark;
                await AppStorage.saveSettings(widget.settings);
                if (mounted) Navigator.pop(context, true);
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
    );
  }

  Widget _apiKeyField({
    required TextEditingController controller,
    required int index,
    required String label,
  }) {
    final visible = _showGeminiKeys[index];
    return TextField(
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
    );
  }
}
