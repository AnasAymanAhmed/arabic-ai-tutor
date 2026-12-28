import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/controllers/chat_controller.dart';
import 'package:arabic_ai_tutor/models/chat_attachment.dart';

void main() {
  test('continues to reject PDF attachments in offline mode', () async {
    final controller = ChatController()..selectedModel = 'offline-model';
    String? notice;

    await controller.sendMessage(
      text: 'لخص الملف',
      attachments: [
        ChatAttachment(
          bytes: Uint8List(0),
          mimeType: 'application/pdf',
          fileName: 'document.pdf',
          textContent: 'نص مستخرج',
        ),
      ],
      sendResearchMessage: (_, __, ___) async {},
      clearComposer: () {},
      scrollToBottom: () {},
      showMessage: (message) => notice = message,
    );

    expect(notice, contains('PDF'));
    expect(notice, contains('الأوفلاين'));
    controller.dispose();
  });
}
