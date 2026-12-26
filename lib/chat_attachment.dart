import 'dart:typed_data';

class ChatAttachment {
  final Uint8List bytes;
  final String mimeType;
  final String? sourcePath;

  const ChatAttachment({
    required this.bytes,
    required this.mimeType,
    this.sourcePath,
  });
}
