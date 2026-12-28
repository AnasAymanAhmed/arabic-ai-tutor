import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdfrx/pdfrx.dart';

class PdfAttachmentResult {
  final String extractedText;
  final List<Uint8List> pageImages;
  final int pageCount;

  const PdfAttachmentResult({
    required this.extractedText,
    required this.pageImages,
    required this.pageCount,
  });

  bool get isScanned => extractedText.trim().isEmpty;
}

class PdfAttachmentService {
  static const int maxImagePages = 15;
  static const double _renderWidth = 1200;
  static Future<void>? _initializeFuture;

  static Future<PdfAttachmentResult> process(
    Uint8List bytes, {
    Future<void> Function(Uint8List pageImage, int pageNumber)? onScannedPage,
  }) async {
    if (bytes.isEmpty) throw const FormatException('ملف PDF فارغ.');
    _initializeFuture ??= pdfrxFlutterInitialize();
    await _initializeFuture;

    final document = await PdfDocument.openData(bytes);
    try {
      if (document.pages.isEmpty) {
        throw const FormatException(
          'لا يحتوي ملف PDF على صفحات قابلة للقراءة.',
        );
      }

      final textBuffer = StringBuffer();
      for (final page in document.pages) {
        final pageText = (await page.loadText())?.fullText.trim() ?? '';
        if (pageText.isNotEmpty) {
          if (textBuffer.isNotEmpty) textBuffer.write('\n\n');
          textBuffer.write(pageText);
        }
      }
      final extractedText = textBuffer.toString();
      if (extractedText.isNotEmpty) {
        return PdfAttachmentResult(
          extractedText: extractedText,
          pageImages: const [],
          pageCount: document.pages.length,
        );
      }

      final pageImages = <Uint8List>[];
      final pageCount = document.pages.length.clamp(0, maxImagePages).toInt();
      for (var index = 0; index < pageCount; index++) {
        final page = document.pages[index];
        final height = (_renderWidth * page.height / page.width).round();
        final rendered = await page.renderForDisplay(
          fullWidth: _renderWidth,
          fullHeight: height.toDouble(),
        );
        if (rendered == null) {
          throw StateError('تعذر تحويل صفحة PDF إلى صورة.');
        }
        try {
          final imageBytes = await _encodePng(rendered);
          if (onScannedPage == null) {
            pageImages.add(imageBytes);
          } else {
            await onScannedPage(imageBytes, index + 1);
          }
        } finally {
          rendered.dispose();
        }
      }
      return PdfAttachmentResult(
        extractedText: '',
        pageImages: pageImages,
        pageCount: document.pages.length,
      );
    } finally {
      await document.dispose();
    }
  }

  static Future<Uint8List> _encodePng(ui.Image image) async {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) throw StateError('تعذر ترميز صفحة PDF كصورة.');
    return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
  }
}
