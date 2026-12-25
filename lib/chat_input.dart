import 'package:flutter/material.dart';

class ChatInput extends StatelessWidget {
  final TextEditingController controller;
  final bool isLoading;
  final VoidCallback onSend;
  final VoidCallback onStop;

  const ChatInput({
    super.key,
    required this.controller,
    required this.isLoading,
    required this.onSend,
    required this.onStop,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(8),
      color: colorScheme.surface,
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              decoration: InputDecoration(
                hintText: 'اكتب سؤالك هنا...',
                fillColor: isDark ? colorScheme.surfaceContainerHighest : colorScheme.surface,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(25)),
              ),
              style: TextStyle(color: colorScheme.onSurface),
            ),
          ),
          const SizedBox(width: 8),
          isLoading
              ? IconButton.filled(
                  style: IconButton.styleFrom(
                    backgroundColor: colorScheme.error,
                    foregroundColor: colorScheme.onError,
                  ),
                  onPressed: onStop,
                  icon: const Icon(Icons.stop),
                )
              : IconButton.filled(onPressed: onSend, icon: const Icon(Icons.send_rounded)),
        ],
      ),
    );
  }
}
