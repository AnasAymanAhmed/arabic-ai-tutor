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

  String _cleanText(String raw) {
    return raw.replaceAll('**', '');
  }

  @override
  Widget build(BuildContext context) {
    final isUser = msg['role'] == 'user';
    final colorScheme = Theme.of(context).colorScheme;
    final text = msg['text'] ?? '';

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (_, val, child) => Opacity(
        opacity: val,
        child: Transform.translate(offset: Offset(0, 10 * (1 - val)), child: child),
      ),
      child: Align(
        alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.86),
          margin: const EdgeInsets.symmetric(vertical: 5),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          decoration: BoxDecoration(
            color: isUser ? colorScheme.primary : colorScheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: isUser ? null : Border.all(color: colorScheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              isUser
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (msg['imageBase64'] is String)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.memory(
                                base64Decode(msg['imageBase64'] as String),
                                width: 240,
                                height: 240,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        if (text.isNotEmpty)
                          Text(text, style: TextStyle(fontSize: 15.5, color: colorScheme.onPrimary)),
                      ],
                    )
                  : MarkdownBody(
                      data: text.isEmpty ? '...' : _cleanText(text),
                      styleSheet: MarkdownStyleSheet(
                        p: TextStyle(fontSize: 15.5, height: 1.5, color: colorScheme.onSurface),
                        h1: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: colorScheme.primary),
                        h2: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: colorScheme.primary),
                        h3: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: colorScheme.primary),
                        blockquote: TextStyle(color: colorScheme.onSurfaceVariant),
                        blockquoteDecoration: BoxDecoration(
                          color: colorScheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(8),
                          border: Border(right: BorderSide(color: colorScheme.tertiary, width: 3)),
                        ),
                      ),
                    ),
              const SizedBox(height: 2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isUser)
                    InkWell(
                      onTap: onEdit,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.edit, size: 15, color: colorScheme.onPrimary.withValues(alpha: 0.8)),
                      ),
                    ),
                  if (!isUser && text.isNotEmpty) ...[
                    InkWell(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: _cleanText(text)));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('تم النسخ'), duration: Duration(seconds: 1)),
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.copy, size: 15, color: colorScheme.onSurfaceVariant),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () => Share.share(_cleanText(text)),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.share, size: 15, color: colorScheme.onSurfaceVariant),
                      ),
                    ),
                    if (isLastAi && !isLoading) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: onRegenerate,
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(Icons.refresh, size: 16, color: colorScheme.primary),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
