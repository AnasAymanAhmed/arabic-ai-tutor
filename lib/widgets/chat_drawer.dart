import 'package:flutter/material.dart';

class ChatDrawer extends StatefulWidget {
  final List<Map<String, dynamic>> sessions;
  final String activeId;
  final VoidCallback onNewChat;
  final Function(Map<String, dynamic>) onSelect;
  final Function(Map<String, dynamic>) onPin;
  final Function(Map<String, dynamic>) onRename;
  final Function(Map<String, dynamic>) onDelete;

  const ChatDrawer({
    super.key,
    required this.sessions,
    required this.activeId,
    required this.onNewChat,
    required this.onSelect,
    required this.onPin,
    required this.onRename,
    required this.onDelete,
  });

  @override
  State<ChatDrawer> createState() => _ChatDrawerState();
}

class _ChatDrawerState extends State<ChatDrawer> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final filteredSessions = widget.sessions.where((session) {
      final title = session['title'] as String? ?? '';
      return title.toLowerCase().contains(_query.trim().toLowerCase());
    }).toList(growable: false);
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
                  widget.onNewChat();
                  Navigator.pop(context);
                },
                icon: const Icon(Icons.add),
                label: const Text('محادثة جديدة'),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 10),
              child: TextField(
                controller: _searchController,
                textDirection: TextDirection.rtl,
                onChanged: (value) => setState(() => _query = value),
                decoration: InputDecoration(
                  hintText: 'ابحث في المحادثات',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'مسح البحث',
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.close),
                        ),
                ),
              ),
            ),
            Expanded(
              child: filteredSessions.isEmpty
                  ? Center(
                      child: Text(
                        _query.isEmpty ? 'لا توجد محادثات بعد' : 'لا توجد نتائج',
                        style: TextStyle(color: colorScheme.onSurfaceVariant),
                      ),
                    )
                  : ListView.builder(
                      itemCount: filteredSessions.length,
                      itemBuilder: (context, idx) {
                        final session = filteredSessions[idx];
                        final pinned = session['pinned'] == true;
                        return ListTile(
                          selected: session['id'] == widget.activeId,
                          selectedTileColor: colorScheme.secondaryContainer,
                          selectedColor: colorScheme.onSecondaryContainer,
                          leading: Icon(
                            pinned ? Icons.push_pin : Icons.chat_bubble_outline,
                            size: 18,
                            color: pinned ? colorScheme.tertiary : colorScheme.onSurfaceVariant,
                          ),
                          title: Text(
                            session['title'] as String? ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: PopupMenuButton<String>(
                            onSelected: (value) async {
                              if (value == 'pin') widget.onPin(session);
                              if (value == 'rename') widget.onRename(session);
                              if (value == 'delete') {
                                final confirmed = await showDialog<bool>(
                                  context: context,
                                  builder: (context) => AlertDialog(
                                    title: const Text('حذف المحادثة؟'),
                                    content: const Text('لن يمكنك استعادة هذه المحادثة بعد حذفها.'),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(context, false),
                                        child: const Text('إلغاء'),
                                      ),
                                      FilledButton(
                                        style: FilledButton.styleFrom(
                                          backgroundColor: colorScheme.error,
                                          foregroundColor: colorScheme.onError,
                                        ),
                                        onPressed: () => Navigator.pop(context, true),
                                        child: const Text('حذف'),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirmed == true) widget.onDelete(session);
                              }
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'pin',
                                child: Text(pinned ? 'إلغاء التثبيت' : 'تثبيت 📌'),
                              ),
                              const PopupMenuItem(value: 'rename', child: Text('تعديل الاسم ✏️')),
                              const PopupMenuItem(value: 'delete', child: Text('حذف 🗑️')),
                            ],
                          ),
                          onTap: () {
                            widget.onSelect(session);
                            Navigator.pop(context);
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
