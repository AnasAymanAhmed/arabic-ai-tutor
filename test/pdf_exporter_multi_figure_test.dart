import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:arabic_ai_tutor/services/pdf_exporter.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';
import 'package:arabic_ai_tutor/services/research_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:pdf/pdf.dart';

const String _pngA =
    'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAEUlEQVR42mP4z8DwH4QZYAwA'
    'R8oH+Rq28akAAAAASUVORK5CYII=';
const String _pngB =
    'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAEElEQVR42mNgYPj/H4KhDAA/'
    '0gf5XBPgQgAAAABJRU5ErkJggg==';
const String _pngC =
    'iVBORw0KGgoAAAANSUhEUgAAAAMAAAADCAYAAABWKLW/AAAAEUlEQVR42mPgOiH3H4YZcHIA'
    'SaARaPTolE4AAAAASUVORK5CYII=';

void main() {
  group('PdfExporter figures', () {
    test('three Engine 4 figures are decoded in canonical order', () {
      final figures = PdfExporter.decodeFigures({
        'fig_3_calibration_residuals.png': _pngA,
        'fig_1_forecast_uncertainty.png': _pngB,
        'fig_2_baseline_ablation_bench.png': _pngA,
        'broken.png': 'not-base64!!',
      });
      expect(figures, hasLength(3));
      expect(
        figures.map((figure) => figure.name),
        engineFourFigureNames,
      );
      expect(figures.map((figure) => figure.number), [1, 2, 3]);
      expect(
        figures.first.caption,
        contains('Forecast with uncertainty'),
      );
      expect(
        figures[1].caption,
        contains('Locked baselines vs ablation variants'),
      );
      expect(figures[2].caption, contains('Calibration and residuals'));
      expect(figures.first.width, 2);
      expect(figures.first.height, 2);
    });

    test('embedding numbers captions sequentially and drops duplicates', () {
      final html = '<p>Before</p>'
          '<p><img src="data:image/png;base64,$_pngA" alt="Forecast"></p>'
          '<p><img src="data:image/png;base64,$_pngB" alt="Baselines"></p>'
          '<p><img src="data:image/png;base64,$_pngA" alt="Duplicate"></p>'
          '<p><img src="data:image/png;base64,@@@" alt="Broken"></p>';
      final embedded = PdfExporter.normalizeFigureParagraphs(
        PdfExporter.embedFigures(html, isEnglish: true),
      );
      expect(embedded, contains('<figure class="chart-figure">'));
      expect(embedded, contains('figcaption>Figure 1: Forecast<'));
      expect(embedded, contains('figcaption>Figure 2: Baselines<'));
      expect(embedded, isNot(contains('Figure 3')));
      expect(embedded, isNot(contains('Duplicate')));
      expect(embedded, isNot(contains('Broken')));
      expect(embedded, isNot(contains('<p><figure')));
      expect(embedded, contains('<p>Before</p>'));
    });

    test('Arabic captions keep the sequential numbering', () {
      final embedded = PdfExporter.embedFigures(
        '<img src="data:image/png;base64,$_pngA" alt="التوقع">',
        isEnglish: false,
      );
      expect(embedded, contains('الشكل 1: التوقع'));
    });
  });

  group('Math typesetting and references', () {
    test('the Noto Sans Math face is embedded when the bytes exist', () {
      final css = PdfExporter.mathFontFaceCss(
        fontBytes: Uint8List.fromList([0, 1, 2, 3]),
      );
      expect(css, contains('@font-face'));
      expect(css, contains('NotoSansMath'));
      expect(css, contains('font/ttf;base64,'));
    });

    test('a missing font falls back to a renderable family stack', () {
      final css = PdfExporter.mathFontFaceCss();
      expect(css, contains('Noto Sans Math'));
      expect(css, isNot(contains('@font-face')));
    });

    test('injectMathFont writes the style into the document head', () {
      final html = PdfExporter.injectMathFont(
        '<html><head><title>t</title></head><body>x</body></html>',
        fontBytes: Uint8List.fromList([9, 9, 9]),
      );
      expect(html, contains('@font-face'));
      expect(html.indexOf('@font-face'), lessThan(html.indexOf('</head>')));
    });

    test('long DOIs/URLs are wrapped but href attributes are untouched', () {
      const html =
          '<p>See <a href="https://doi.org/10.1000/xyz123456789">'
          'https://doi.org/10.1000/xyz123456789</a> and '
          '10.1000/verylongsuffix998877</p>';
      final wrapped = PdfExporter.softWrapReferences(html);
      expect(wrapped, contains('<span class="ref-url">'));
      expect(wrapped, contains('10.1000/verylongsuffix998877</span>'));
      expect(
        wrapped,
        contains('<a href="https://doi.org/10.1000/xyz123456789">'),
      );
      expect(
        wrapped,
        isNot(contains('href="<span class="ref-url">')),
      );
    });
  });

  group('PDF publication pipeline', () {
    test(
      'Engine 4 fig_N markers survive sanitisation and reach the PDF as '
      'Figures 1-3',
      () async {
        PdfExporter.registerEngineFigures({
          'fig_1_forecast_uncertainty.png': _pngA,
          'fig_2_baseline_ablation_bench.png': _pngB,
          'fig_3_calibration_residuals.png': _pngC,
        });
        addTearDown(PdfExporter.clearEngineFigures);

        const report = '''
# Experiments

## 10. Reproducible Implementation

![Forecast with uncertainty](fig_1_forecast_uncertainty.png)

![Locked baselines vs ablation variants](fig_2_baseline_ablation_bench.png)

![Calibration and residuals](fig_3_calibration_residuals.png)

See https://example.org/bsts for the protocol.
''';
        final service = ResearchService(client: MockClient((_) async {
          throw const SocketException('offline');
        }));
        addTearDown(service.close);
        final sanitized = service.sanitizeReferencesForExport(
          report,
          const [
            ResearchSource(
              title: 'Protocol',
              uri: 'https://example.org/bsts',
              snippet: 'protocol',
            ),
          ],
        );
        // The sanitiser must never strip the figure payloads.
        expect(sanitized, contains('![Forecast with uncertainty](fig_1'));
        expect(sanitized, contains('fig_2_baseline_ablation_bench.png'));
        expect(sanitized, contains('fig_3_calibration_residuals.png'));
        expect(sanitized, isNot(contains('!Forecast with uncertainty')));

        String? capturedHtml;
        ResearchExportService.htmlToPdfConverter = ({
          required String html,
          required PdfPageFormat format,
        }) async {
          capturedHtml = html;
          return Uint8List.fromList(utf8.encode('%PDF-1.7\nFAKE'));
        };
        addTearDown(() => ResearchExportService.htmlToPdfConverter = null);

        await ResearchExportService.buildPdfBytes(
          title: 'Bayesian Time Series',
          markdown: sanitized,
          mathFontBytes: Uint8List.fromList([1, 2, 3, 4]),
        );

        expect(capturedHtml, isNotNull);
        final captions = RegExp(
          r'figcaption>Figure (\d+):',
        ).allMatches(capturedHtml!).map((match) => match.group(1)).toList();
        expect(captions, ['1', '2', '3']);
        expect(capturedHtml, contains('data:image/png;base64,'));
        expect(capturedHtml, isNot(contains('fig_1_forecast_uncertainty.png')));
      },
    );

    test('all three figures, the math font and soft-wrapped DOIs reach the PDF', () async {
      String? capturedHtml;
      ResearchExportService.htmlToPdfConverter = ({
        required String html,
        required PdfPageFormat format,
      }) async {
        capturedHtml = html;
        return Uint8List.fromList(utf8.encode('%PDF-1.7\nFAKE'));
      };
      addTearDown(() => ResearchExportService.htmlToPdfConverter = null);

      final markdown = [
        '# Experiments',
        '',
        '## 1. Forecast',
        '',
        '![Forecast with uncertainty](data:image/png;base64,$_pngA)',
        '',
        '## 2. Benchmarks',
        '',
        '![Locked baselines vs ablation variants](data:image/png;base64,$_pngB)',
        '',
        '## 3. Calibration',
        '',
        '![Calibration and residuals](data:image/png;base64,$_pngB)',
        '',
        '## References',
        '',
        '[1] Researcher, A. (2025). https://doi.org/10.1000/seasonal.2025.1',
      ].join('\n');

      final bytes = await ResearchExportService.buildPdfBytes(
        title: 'Bayesian Time Series',
        markdown: markdown,
        mathFontBytes: Uint8List.fromList([1, 2, 3, 4]),
      );

      expect(ascii.decode(bytes.take(5).toList()), '%PDF-');
      expect(capturedHtml, isNotNull);
      expect(capturedHtml, contains('@font-face'));
      expect(capturedHtml, contains('NotoSansMath'));
      expect(RegExp(r'figcaption>Figure \d+').allMatches(capturedHtml!).length, 2);
      expect(capturedHtml, isNot(contains('figureCaption')));
      expect(capturedHtml, contains('ref-url'));
    });
  });
}
