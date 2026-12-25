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
    final isDark = Theme.of(context).brightness == Brightness.dark;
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
            color: isUser
                ? const Color(0xFF2563EB)
                : (isDark ? const Color(0xFF161B22) : Colors.grey.shade100),
            borderRadius: BorderRadius.circular(14),
            border: isUser ? null : Border.all(color: isDark ? Colors.grey.shade800 : Colors.grey.shade300),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              isUser
                  ? Text(text, style: const TextStyle(fontSize: 15.5, color: Colors.white))
                  : MarkdownBody(
                      data: text.isEmpty ? '...' : _cleanText(text),
                      styleSheet: MarkdownStyleSheet(
                        p: TextStyle(fontSize: 15.5, height: 1.5, color: isDark ? Colors.white : Colors.black87),
                        h1: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: isDark ? Colors.lightBlueAccent : Colors.blue.shade800),
                        h2: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: isDark ? Colors.lightBlueAccent : Colors.blue.shade800),
                        h3: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: isDark ? Colors.lightBlueAccent : Colors.blue.shade800),
                        blockquote: TextStyle(color: isDark ? Colors.amberAccent : Colors.brown.shade900),
                        blockquoteDecoration: BoxDecoration(
                          color: isDark ? const Color(0xFF21262D) : Colors.amber.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: const Border(right: BorderSide(color: Colors.amber, width: 3)),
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
                      child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.edit, size: 15, color: Colors.white70)),
                    ),
                  if (!isUser && text.isNotEmpty) ...[
                    InkWell(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: _cleanText(text)));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('تم النسخ'), duration: Duration(seconds: 1)),
                        );
                      },
                      child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.copy, size: 15, color: Colors.grey)),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () => Share.share(_cleanText(text)),
                      child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.share, size: 15, color: Colors.grey)),
                    ),
                    if (isLastAi && !isLoading) ...[
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: onRegenerate,
                        child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.refresh, size: 16, color: Colors.blueAccent)),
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
