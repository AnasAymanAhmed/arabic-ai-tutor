import 'package:flutter/material.dart';

class ChatDrawer extends StatelessWidget {
  final List<Map<String, dynamic>> sessions;
  final String activeId;
  final VoidCallback onNewChat;
  final Function(Map<String, dynamic>) onSelect;
  final Function(int) onPin;
  final Function(int) onRename;
  final Function(int) onDelete;
  final VoidCallback onOpenSettings;

  const ChatDrawer({
    super.key,
    required this.sessions,
    required this.activeId,
    required this.onNewChat,
    required this.onSelect,
    required this.onPin,
    required this.onRename,
    required this.onDelete,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Drawer(
      backgroundColor: colorScheme.surface,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 46)),
                onPressed: () {
                  onNewChat();
                  Navigator.pop(context);
                },
                icon: const Icon(Icons.add),
                label: const Text('محادثة جديدة'),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: sessions.length,
                itemBuilder: (context, idx) {
                  final s = sessions[idx];
                  final pinned = s['pinned'] ?? false;
                  return ListTile(
                    selected: s['id'] == activeId,
                    selectedTileColor: colorScheme.secondaryContainer,
                    selectedColor: colorScheme.onSecondaryContainer,
                    leading: Icon(pinned ? Icons.push_pin : Icons.chat_bubble_outline,
                        size: 18, color: pinned ? colorScheme.tertiary : colorScheme.onSurfaceVariant),
                    title: Text(s['title'], maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: PopupMenuButton<String>(
                      onSelected: (v) {
                        if (v == 'pin') onPin(idx);
                        if (v == 'rename') onRename(idx);
                        if (v == 'delete') onDelete(idx);
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'pin', child: Text(pinned ? 'إلغاء التثبيت' : 'تثبيت 📌')),
                        const PopupMenuItem(value: 'rename', child: Text('تعديل الاسم ✏️')),
                        const PopupMenuItem(value: 'delete', child: Text('حذف 🗑️')),
                      ],
                    ),
                    onTap: () {
                      onSelect(s);
                      Navigator.pop(context);
                    },
                  );
                },
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: Icon(Icons.settings, color: colorScheme.primary),
              title: const Text('الإعدادات والخصوصية'),
              onTap: () {
                Navigator.pop(context);
                onOpenSettings();
              },
            ),
          ],
        ),
      ),
    );
  }
}
