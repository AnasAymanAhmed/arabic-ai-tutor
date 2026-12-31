import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdfrx/pdfrx.dart';

/// One extracted PDF page: its text, or a rendered image when the page is
/// scanned/empty so the vision fallback can read it.
class PdfPageContent {
  const PdfPageContent({
    required this.pageNumber,
    this.text = '',
    this.imageBytes,
  });

  /// 1-based page number.
  final int pageNumber;
  final String text;
  final Uint8List? imageBytes;

  bool get hasText => text.trim().isNotEmpty;
  bool get isScanned => !hasText && imageBytes != null;
}

class PdfAttachmentResult {
  final String extractedText;
  final List<Uint8List> pageImages;
  final int pageCount;
  final List<PdfPageContent> pages;

  const PdfAttachmentResult({
    required this.extractedText,
    required this.pageImages,
    required this.pageCount,
    this.pages = const [],
  });

  bool get isScanned => extractedText.trim().isEmpty;
}

class PdfAttachmentService {
  /// Vision pages attached to one chat message.
  static const int maxImagePages = 15;

  /// Scanned pages rendered for the research OCR fallback.
  static const int maxOcrPages = 30;
  static const double _renderWidth = 1200;
  static Future<void>? _initializeFuture;

  /// Extracts every page without a word cap. Pages that carry no text layer are
  /// rendered to PNG so the caller can send them through the vision/OCR
  /// fallback.
  static Future<List<PdfPageContent>> extractPages(
    Uint8List bytes, {
    int maxImages = maxOcrPages,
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
      final pages = <PdfPageContent>[];
      var rendered = 0;
      for (var index = 0; index < document.pages.length; index++) {
        final page = document.pages[index];
        final text = (await page.loadText())?.fullText.trim() ?? '';
        if (text.isNotEmpty) {
          pages.add(PdfPageContent(pageNumber: index + 1, text: text));
          continue;
        }
        if (rendered >= maxImages) {
          pages.add(PdfPageContent(pageNumber: index + 1));
          continue;
        }
        final height = (_renderWidth * page.height / page.width).round();
        final image = await page.renderForDisplay(
          fullWidth: _renderWidth,
          fullHeight: height.toDouble(),
        );
        if (image == null) {
          pages.add(PdfPageContent(pageNumber: index + 1));
          continue;
        }
        try {
          pages.add(
            PdfPageContent(
              pageNumber: index + 1,
              imageBytes: await _encodePng(image),
            ),
          );
          rendered++;
        } finally {
          image.dispose();
        }
      }
      return pages;
    } finally {
      await document.dispose();
    }
  }

  static Future<PdfAttachmentResult> process(
    Uint8List bytes, {
    Future<void> Function(Uint8List pageImage, int pageNumber)? onScannedPage,
  }) async {
    final pages = await extractPages(bytes);
    final textBuffer = StringBuffer();
    for (final page in pages) {
      if (!page.hasText) continue;
      if (textBuffer.isNotEmpty) textBuffer.write('\n\n');
      textBuffer.write(page.text);
    }
    final pageImages = <Uint8List>[];
    for (final page in pages) {
      final image = page.imageBytes;
      if (image == null) continue;
      if (onScannedPage != null) {
        await onScannedPage(image, page.pageNumber);
        continue;
      }
      if (pageImages.length >= maxImagePages) break;
      pageImages.add(image);
    }
    return PdfAttachmentResult(
      extractedText: textBuffer.toString(),
      pageImages: List.unmodifiable(pageImages),
      pageCount: pages.length,
      pages: List.unmodifiable(pages),
    );
  }

  static Future<Uint8List> _encodePng(ui.Image image) async {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) throw StateError('تعذر ترميز صفحة PDF كصورة.');
    return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
  }
}
