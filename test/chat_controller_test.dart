import 'dart:io';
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

  test('streamed answers keep writing to the chat that started them', () {
    final controller = ChatController();
    final chatA = controller.createEmptyChat()
      ..['messages'] = <Map<String, dynamic>>[
        {'role': 'ai', 'text': ''},
      ];
    final chatB = controller.createEmptyChat();
    controller.setActiveChat(chatA);
    controller.isLoading = true;
    controller.streamTargetChat = chatA;
    controller.streamTargetMessages = chatA['messages'] as List;
    controller.streamTargetMessageIndex = 0;
    controller.streamGeneration = 1;
    controller.streamTargetGeneration = 1;
    controller.streamResponseSnapshot = 'إجابة كاملة';

    controller.setActiveChat(chatB);
    controller.flushStreamResponse();

    final ai = (chatA['messages'] as List).single as Map;
    expect(ai['text'], 'إجابة كاملة');
    expect(ai['text'], isNot(''));
    controller.clearStreamTarget();
    controller.isLoading = false;
    controller.dispose();
  });

  test('rebuilds the original image and PDF attachments for edits', () async {
    final directory = await Directory.systemTemp.createTemp('chat_edit_test');
    final image = File('${directory.path}/problem.png')
      ..writeAsBytesSync([1, 2, 3, 4]);
    final controller = ChatController();

    final attachments = await controller.attachmentsFromMessage({
      'images': [
        {'imagePath': image.path, 'imageMimeType': 'image/png'},
      ],
      'pdfs': [
        {'name': 'problem.pdf', 'text': 'نص المسألة الأصلية'},
      ],
    });

    expect(attachments.where((item) => item.isImage), hasLength(1));
    expect(
      attachments.firstWhere((item) => item.isPdfText).textContent,
      'نص المسألة الأصلية',
    );
    controller.dispose();
    await directory.delete(recursive: true);
  });
}
