import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import '../models/chat_attachment.dart';

class OcrService {
  static Future<String> extractTextFromAttachments(
    List<ChatAttachment> attachments,
  ) async {
    if (attachments.isEmpty) return '';
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    final extractedParts = <String>[];
    final tempFiles = <File>[];

    try {
      for (final attachment in attachments) {
        String? path = attachment.sourcePath;
        if (path == null || !await File(path).exists()) {
          final tempDir = await getTemporaryDirectory();
          final tempFile = File(
            '${tempDir.path}/ocr-${DateTime.now().microsecondsSinceEpoch}.jpg',
          );
          await tempFile.writeAsBytes(attachment.bytes, flush: true);
          tempFiles.add(tempFile);
          path = tempFile.path;
        }
        final inputImage = InputImage.fromFilePath(path);
        final recognizedText = await recognizer.processImage(inputImage);
        final cleaned = recognizedText.text.trim();
        if (cleaned.isNotEmpty) {
          extractedParts.add(cleaned);
        }
      }
    } finally {
      await recognizer.close();
      for (final file in tempFiles) {
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
    }

    return extractedParts.join('\n\n').trim();
  }
}
