import 'dart:typed_data';

class ChatAttachment {
  final Uint8List bytes;
  final String mimeType;
  final String? sourcePath;
  final String? fileName;
  final String? textContent;
  final String? pdfName;

  /// Per-page text of an attached PDF, index 0 = page 1. Empty for images and
  /// for PDFs whose pages were all scanned.
  final List<String> pageTexts;

  const ChatAttachment({
    required this.bytes,
    required this.mimeType,
    this.sourcePath,
    this.fileName,
    this.textContent,
    this.pdfName,
    this.pageTexts = const [],
  });

  bool get isImage => mimeType.startsWith('image/');
  bool get isPdfText => textContent != null;
  bool get isPdfPage => pdfName != null && isImage;
}
