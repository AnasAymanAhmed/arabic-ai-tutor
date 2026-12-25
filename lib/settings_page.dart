import 'package:flutter/material.dart';
import 'storage.dart';

class SettingsPage extends StatefulWidget {
  final Map<String, dynamic> settings;
  final VoidCallback onClearAll;

  const SettingsPage({super.key, required this.settings, required this.onClearAll});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late TextEditingController gemCtrl;
  late TextEditingController groqCtrl;
  late TextEditingController instCtrl;
  late bool isDark;

  @override
  void initState() {
    super.initState();
    gemCtrl = TextEditingController(text: AppStorage.resolveGeminiKey(widget.settings['geminiKey']));
    groqCtrl = TextEditingController(text: AppStorage.resolveGroqKey(widget.settings['groqKey']));
    instCtrl = TextEditingController(text: widget.settings['customInstruction']);
    isDark = widget.settings['isDark'] ?? true;
  }

  @override
  Widget build(BuildContext context) {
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
              secondary: Icon(isDark ? Icons.dark_mode : Icons.light_mode, color: Colors.amber),
              value: isDark,
              onChanged: (val) async {
                setState(() => isDark = val);
                widget.settings['isDark'] = val;
                await AppStorage.saveSettings(widget.settings);
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.bar_chart, color: Colors.blueAccent),
              title: const Text('عدّاد الاستهلاك اليومي'),
              subtitle: Text('الأسئلة المرسلة اليوم: ${widget.settings['usageCount'] ?? 0} سؤال'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: gemCtrl,
              decoration: const InputDecoration(labelText: 'مفتاح Google Gemini API', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: groqCtrl,
              decoration: const InputDecoration(labelText: 'مفتاح Groq API الخارجي', border: OutlineInputBorder()),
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
            FilledButton.icon(
              onPressed: () async {
                widget.settings['geminiKey'] = gemCtrl.text.trim();
                widget.settings['groqKey'] = groqCtrl.text.trim();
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
              style: OutlinedButton.styleFrom(foregroundColor: Colors.redAccent),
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
                          style: FilledButton.styleFrom(backgroundColor: Colors.red),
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
}
