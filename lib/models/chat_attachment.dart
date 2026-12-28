import 'dart:typed_data';

class ChatAttachment {
  final Uint8List bytes;
  final String mimeType;
  final String? sourcePath;
  final String? fileName;
  final String? textContent;
  final String? pdfName;

  const ChatAttachment({
    required this.bytes,
    required this.mimeType,
    this.sourcePath,
    this.fileName,
    this.textContent,
    this.pdfName,
  });

  bool get isImage => mimeType.startsWith('image/');
  bool get isPdfText => textContent != null;
  bool get isPdfPage => pdfName != null && isImage;
}
