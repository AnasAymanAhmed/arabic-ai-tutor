import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:share_plus/share_plus.dart';

class MessageBubble extends StatelessWidget {
  final Map<String, dynamic> msg;
  final bool isLastAi;
  final bool isLoading;
  final VoidCallback onEdit;
  final VoidCallback onRegenerate;

  const MessageBubble({
    super.key,
    required this.msg,
    required this.isLastAi,
    required this.isLoading,
    required this.onEdit,
    required this.onRegenerate,
  });

  @override
  Widget build(BuildContext context) {
    final isUser = msg['role'] == 'user';
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final text = msg['text'] as String? ?? '';
    final userColor = isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (_, value, child) => Opacity(
        opacity: value,
        child: Transform.translate(offset: Offset(0, 10 * (1 - value)), child: child),
      ),
      child: Align(
        alignment: isUser ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * (isUser ? 0.86 : 0.98),
          ),
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: isUser ? const EdgeInsets.fromLTRB(15, 11, 15, 7) : EdgeInsets.zero,
          decoration: isUser
              ? BoxDecoration(
                  color: userColor,
                  borderRadius: BorderRadius.circular(22),
                )
              : null,
          child: isUser
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (msg['imageBase64'] is String)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Image.memory(
                            base64Decode(msg['imageBase64'] as String),
                            width: 240,
                            height: 240,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    if (text.isNotEmpty)
                      Text(
                        text,
                        style: TextStyle(
                          fontSize: 15.5,
                          height: 1.55,
                          color: colorScheme.onSurface,
                        ),
                      ),
                    _ActionIcon(
                      tooltip: 'تعديل',
                      icon: Icons.edit_outlined,
                      onTap: onEdit,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      margin: const EdgeInsetsDirectional.only(top: 3, end: 10),
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colorScheme.primary.withValues(alpha: 0.12),
                        boxShadow: [
                          BoxShadow(
                            color: colorScheme.primary.withValues(alpha: 0.18),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.auto_awesome_rounded,
                        size: 17,
                        color: colorScheme.primary,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          MarkdownBody(
                            data: text.isEmpty ? '...' : text,
                            styleSheet: MarkdownStyleSheet(
                              p: TextStyle(fontSize: 15.5, height: 1.65, color: colorScheme.onSurface),
                              h1: TextStyle(
                                fontSize: 20,
                                height: 1.6,
                                fontWeight: FontWeight.bold,
                                color: colorScheme.onSurface,
                              ),
                              h2: TextStyle(
                                fontSize: 18,
                                height: 1.6,
                                fontWeight: FontWeight.bold,
                                color: colorScheme.onSurface,
                              ),
                              h3: TextStyle(
                                fontSize: 16,
                                height: 1.6,
                                fontWeight: FontWeight.bold,
                                color: colorScheme.onSurface,
                              ),
                              listBullet: TextStyle(
                                fontSize: 15.5,
                                height: 1.6,
                                color: colorScheme.onSurface,
                              ),
                              blockquote: TextStyle(color: colorScheme.onSurfaceVariant),
                              blockquoteDecoration: BoxDecoration(
                                color: colorScheme.surfaceContainerHigh,
                                borderRadius: BorderRadius.circular(8),
                                border: Border(
                                  right: BorderSide(color: colorScheme.tertiary, width: 3),
                                ),
                              ),
                            ),
                          ),
                          if (text.isNotEmpty)
                            Wrap(
                              spacing: 3,
                              children: [
                                _ActionIcon(
                                  tooltip: 'نسخ',
                                  icon: Icons.copy_all_outlined,
                                  onTap: () {
                                    Clipboard.setData(ClipboardData(text: text));
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('تم النسخ'),
                                        duration: Duration(seconds: 1),
                                      ),
                                    );
                                  },
                                  color: colorScheme.onSurfaceVariant,
                                ),
                                _ActionIcon(
                                  tooltip: 'مشاركة',
                                  icon: Icons.share_outlined,
                                  onTap: () => Share.share(text),
                                  color: colorScheme.onSurfaceVariant,
                                ),
                                if (isLastAi && !isLoading) ...[
                                  _ActionIcon(
                                    tooltip: 'إعادة التوليد',
                                    icon: Icons.refresh_rounded,
                                    onTap: onRegenerate,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                  _ActionIcon(
                                    tooltip: 'تعديل السؤال',
                                    icon: Icons.edit_outlined,
                                    onTap: onEdit,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ],
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _ActionIcon extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final Color color;

  const _ActionIcon({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        padding: const EdgeInsets.all(5),
        onPressed: onTap,
        icon: Icon(icon, size: 16, color: color),
      );
}
