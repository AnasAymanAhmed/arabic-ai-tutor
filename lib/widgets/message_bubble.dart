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
    final imageData = _imageData();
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
          padding: isUser ? const EdgeInsets.symmetric(horizontal: 15, vertical: 10) : EdgeInsets.zero,
          decoration: isUser
              ? BoxDecoration(
                  color: userColor,
                  borderRadius: BorderRadius.circular(20),
                )
              : null,
          child: isUser
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (imageData.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: imageData
                              .map(
                                (image) => ClipRRect(
                                  borderRadius: BorderRadius.circular(13),
                                  child: Image.memory(
                                    base64Decode(image),
                                    width: 88,
                                    height: 88,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    if (text.isNotEmpty)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Flexible(
                            child: Text(
                              text,
                              textDirection: _directionFor(text),
                              style: TextStyle(
                                fontSize: 15.0,
                                height: 1.55,
                                color: colorScheme.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          _ActionIcon(
                            tooltip: 'تعديل',
                            icon: Icons.edit_outlined,
                            onTap: onEdit,
                            color: const Color(0xFF64748B),
                          ),
                        ],
                      ),
                    if (text.isEmpty)
                      _ActionIcon(
                        tooltip: 'تعديل',
                        icon: Icons.edit_outlined,
                        onTap: onEdit,
                        color: const Color(0xFF64748B),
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
                          _buildAiResponse(context, text.isEmpty ? '...' : text, colorScheme),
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
                                        content: Text('تم النسخ ✓'),
                                        duration: Duration(seconds: 1),
                                      ),
                                    );
                                  },
                                  color: const Color(0xFF64748B),
                                ),
                                _ActionIcon(
                                  tooltip: 'مشاركة',
                                  icon: Icons.share_outlined,
                                  onTap: () => Share.share(text),
                                  color: const Color(0xFF64748B),
                                ),
                                if (isLastAi && !isLoading) ...[
                                  _ActionIcon(
                                    tooltip: 'إعادة التوليد',
                                    icon: Icons.refresh_rounded,
                                    onTap: onRegenerate,
                                    color: const Color(0xFF64748B),
                                  ),
                                  _ActionIcon(
                                    tooltip: 'تعديل السؤال',
                                    icon: Icons.edit_outlined,
                                    onTap: onEdit,
                                    color: const Color(0xFF64748B),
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

  List<String> _imageData() {
    final images = msg['images'];
    if (images is List) {
      return images
          .whereType<Map>()
          .map((image) => image['imageBase64'])
          .whereType<String>()
          .take(4)
          .toList();
    }
    return msg['imageBase64'] is String ? [msg['imageBase64'] as String] : const [];
  }

  Widget _buildAiResponse(BuildContext context, String text, ColorScheme colorScheme) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
    if (text.contains('**الكلمة / Word:**')) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: text.split('\n\n').map((line) {
          final match = RegExp(r'^\*\*(.+?):\*\*\s*(.*)$').firstMatch(line.trim());
          if (match == null) {
            return Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(line.replaceAll('*', ''), style: TextStyle(color: colorScheme.onSurfaceVariant)),
            );
          }
          final label = match.group(1)!;
          final value = match.group(2)!;
          final isEnglish = RegExp(r'[A-Za-z]').hasMatch(value);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Directionality(
              textDirection: _directionFor(value),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '$label: ',
                      style: const TextStyle(color: Color(0xFF94A3B8), fontWeight: FontWeight.w500),
                    ),
                    TextSpan(
                      text: value.replaceAll('**', ''),
                      style: TextStyle(
                        color: isEnglish ? accent : colorScheme.onSurface,
                        fontWeight: label.startsWith('الكلمة') ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
                style: const TextStyle(fontSize: 15.0, height: 1.65),
              ),
            ),
          );
        }).toList(),
      );
    }
    final paragraphs = text.split(RegExp(r'\n{2,}'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: paragraphs.map((paragraph) {
        final data = paragraph.trim();
        if (data.isEmpty) return const SizedBox.shrink();
        return Directionality(
          textDirection: _directionFor(data),
          child: MarkdownBody(
            data: data,
            styleSheet: MarkdownStyleSheet(
              p: TextStyle(fontSize: 15.0, fontWeight: FontWeight.w400, height: 1.65, color: colorScheme.onSurface),
              h1: TextStyle(fontSize: 20, height: 1.6, fontWeight: FontWeight.bold, color: colorScheme.onSurface),
              h2: TextStyle(fontSize: 18, height: 1.6, fontWeight: FontWeight.bold, color: colorScheme.onSurface),
              h3: TextStyle(fontSize: 16, height: 1.6, fontWeight: FontWeight.bold, color: colorScheme.onSurface),
              listBullet: TextStyle(fontSize: 15.0, height: 1.6, color: colorScheme.onSurface),
              blockquote: TextStyle(color: colorScheme.onSurfaceVariant),
              blockquoteDecoration: BoxDecoration(
                color: colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(8),
                border: Border(right: BorderSide(color: colorScheme.tertiary, width: 3)),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  TextDirection _directionFor(String text) {
    final arabicCount = RegExp(r'[\u0600-\u06FF]').allMatches(text).length;
    final latinCount = RegExp(r'[A-Za-z]').allMatches(text).length;
    return arabicCount > latinCount ? TextDirection.rtl : TextDirection.ltr;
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
        icon: Icon(icon, size: 18, color: color),
      );
}
