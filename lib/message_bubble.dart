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
    final text = msg['text'] ?? '';

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      builder: (_, val, child) => Opacity(
        opacity: val,
        child: Transform.translate(offset: Offset(0, 12 * (1 - val)), child: child),
      ),
      child: Align(
        alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.86),
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isUser ? const Color(0xFF2563EB) : const Color(0xFF161B22),
            borderRadius: BorderRadius.circular(14),
            border: isUser ? null : Border.all(color: Colors.grey.shade800),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              isUser
                  ? Text(text, style: const TextStyle(fontSize: 16))
                  : MarkdownBody(
                      data: text.isEmpty ? '...' : text,
                      styleSheet: MarkdownStyleSheet(
                        p: const TextStyle(fontSize: 15.5, height: 1.5),
                        strong: const TextStyle(
                            color: Colors.lightBlueAccent, fontWeight: FontWeight.bold),
                      ),
                    ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isUser)
                    IconButton(icon: const Icon(Icons.edit, size: 16), onPressed: onEdit),
                  if (!isUser && text.isNotEmpty) ...[
                    IconButton(
                      icon: const Icon(Icons.copy, size: 16, color: Colors.grey),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: text));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('تم النسخ'), duration: Duration(seconds: 1)),
                        );
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.share, size: 16, color: Colors.grey),
                      onPressed: () => Share.share(text),
                    ),
                    if (isLastAi && !isLoading)
                      IconButton(
                        icon: const Icon(Icons.refresh, size: 17, color: Colors.blueAccent),
                        onPressed: onRegenerate,
                      ),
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
