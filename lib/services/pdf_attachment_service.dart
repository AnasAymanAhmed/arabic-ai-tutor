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

  static Future<PdfAttachmentResult> process(Uint8List bytes) async {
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

      final textPages = <String>[];
      for (final page in document.pages) {
        final pageText = (await page.loadText())?.fullText.trim() ?? '';
        if (pageText.isNotEmpty) textPages.add(pageText);
      }
      final extractedText = textPages.join('\n\n');
      if (extractedText.isNotEmpty) {
        return PdfAttachmentResult(
          extractedText: extractedText,
          pageImages: const [],
          pageCount: document.pages.length,
        );
      }

      final pageImages = <Uint8List>[];
      for (final page in document.pages.take(maxImagePages)) {
        final height = (_renderWidth * page.height / page.width).round();
        final rendered = await page.renderForDisplay(
          fullWidth: _renderWidth,
          fullHeight: height.toDouble(),
        );
        if (rendered == null) {
          throw StateError('تعذر تحويل صفحة PDF إلى صورة.');
        }
        try {
          pageImages.add(await _encodePng(rendered));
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
