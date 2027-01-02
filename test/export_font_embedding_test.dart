import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:arabic_ai_tutor/models/research_pdf_style.dart';
import 'package:arabic_ai_tutor/services/pdf_exporter.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';
import 'package:arabic_ai_tutor/services/research_pdf_template.dart';
import 'package:arabic_ai_tutor/services/research_quality_rules.dart';
import 'package:flutter_test/flutter_test.dart';

/// Rules Q12, Q13, Q14 and P12 on a real assembled document: both stylesheets
/// embed the body font as base64, name it first in every stack, keep a text
/// family ahead of the math family, and never reference a network resource.
void main() {
  final textFont = Uint8List.fromList(
    File('assets/fonts/Cairo-Regular.ttf').readAsBytesSync(),
  );
  final boldFont = Uint8List.fromList(
    File('assets/fonts/Cairo-Bold.ttf').readAsBytesSync(),
  );
  final mathFont = Uint8List.fromList(
    File('assets/fonts/NotoSansMath-Regular.ttf').readAsBytesSync(),
  );
  final katexFonts = {
    for (final name in ResearchPdfTemplate.katexFontFiles)
      name: base64Encode(
        File('assets/katex/fonts/$name').readAsBytesSync(),
      ),
  };

  const markdown = '''
# Chapter 1 — Problem

The estimator keeps a bounded horizon and reports a calibration residual.

## 1.1 Formal statement

The posterior is proportional to the likelihood of the observed series.

| Symbol | Shape |
| --- | --- |
| x | (T, 1) |

## References

1. Source one. https://example.org/one
''';

  setUp(() {
    ResearchPdfTemplate.registerKatex(
      css: '.katex { font-size: 1.1em; }',
      js: 'window.katex = {};',
      autoRender: 'window.renderMathInElement = function () {};',
    );
  });

  tearDown(() {
    ResearchPdfTemplate.registerKatex(css: '', js: '', autoRender: '');
    ResearchQualityRules.clearFontBytes();
    PdfExporter.clearEngineFigures();
  });

  for (final style in ResearchPdfStyle.values) {
    test('${style.name}: the body font is embedded as base64', () {
      final html = ResearchExportService.assembleExportDocument(
        title: 'Hierarchical Bayesian Forecasting',
        markdown: markdown,
        landscapeSlides: false,
        style: style,
        fontBytes: mathFont,
        figures: const {},
        textFontBytes: textFont,
        boldFontBytes: boldFont,
      ).html;

      expect(
        html,
        contains("font-family: '$embeddedTextFamily'"),
      );
      expect(html, contains('src: url(data:font/ttf;base64,'));
      expect(html, contains("font-family: 'NotoSansMath'"));
      // The embedded family leads the body stack (Q12/P12).
      expect(
        html,
        contains("body { direction: "),
        reason: 'the body rule must exist',
      );
      final bodyRule = RegExp(r'body \{[^}]*\}').firstMatch(html)!.group(0)!;
      final families = RegExp(
        r"font-family:\s*([^;]+);",
      ).firstMatch(bodyRule)!.group(1)!;
      expect(
        families.trimLeft(),
        startsWith("'$embeddedTextFamily'"),
      );
      // The math family is declared on the math selectors only (P12).
      expect(html, contains(".math, .math-callout, .frac"));
      for (final rule in RegExp(r'[^{}]*\{[^}]*NotoSansMath[^}]*\}')
          .allMatches(html)) {
        // The family is declared on our own math markup and on the rendered
        // KaTeX tree (Q35); it never leads a body stack.
        expect(
          rule.group(0),
          anyOf(contains('.math'), contains('.katex')),
        );
      }
    });

    test('${style.name}: no network resource survives in the export', () {
      final html = ResearchExportService.assembleExportDocument(
        title: 'Hierarchical Bayesian Forecasting',
        markdown: markdown,
        landscapeSlides: false,
        style: style,
        fontBytes: mathFont,
        figures: const {},
        textFontBytes: textFont,
        boldFontBytes: boldFont,
      ).html;

      final remote = RegExp(
        r'<(?:link|script|img|source|iframe|object|embed)\b[^>]*'
        r'(?:src|href)\s*=\s*["' "'" r']https?://',
        caseSensitive: false,
      );
      expect(remote.hasMatch(html), isFalse);
      expect(html.contains('@import url(http'), isFalse);
      expect(html.contains(ResearchPdfTemplate.katexVersion), isFalse);
    });
  }

  test('the markdown math becomes a math span with the math font', () {
    final html = ResearchExportService.assembleExportDocument(
      title: 'Arabic and math',
      markdown: '## 1. مقدمة\n\n'
          'The symbol \$\\theta\$ is the scale parameter and the estimate '
          'stays bounded by the reported horizon in every configuration.\n',
      landscapeSlides: false,
      style: ResearchPdfStyle.luxury,
      fontBytes: mathFont,
      figures: const {},
      textFontBytes: textFont,
      boldFontBytes: boldFont,
    ).html;

    expect(html, contains('<span class="math">'));
  });

  test('a non-Latin run inside a math span switches back to the text font', () {
    final repaired = ResearchQualityRules.repair(
      '<html><head><title>T</title></head><body>'
      '<p><span class="math">\\alpha + معدل</span></p></body></html>',
    );
    expect(repaired, contains('<span class="math-text">'));
    expect(repaired, contains('معدل'));
  });

  test('the readiness gate is present before any capture', () {
    final html = ResearchExportService.assembleExportDocument(
      title: 'Ready',
      markdown: '## 1. Method\n\n'
          'The symbol \$x\$ is bounded by the reported horizon and the '
          'estimator never leaves the feasible region of the series.\n',
      landscapeSlides: false,
      style: ResearchPdfStyle.luxury,
      fontBytes: mathFont,
      figures: const {},
      textFontBytes: textFont,
      boldFontBytes: boldFont,
    ).html;

    expect(html, contains(ResearchQualityRules.readinessAttribute));
    expect(html, contains('renderMathInElement'));
    expect(
      html.indexOf(ResearchQualityRules.readinessAttribute),
      lessThan(html.indexOf('</body>')),
    );
  });

  group('bundled KaTeX faces (Q35)', () {
    setUp(() {
      ResearchPdfTemplate.registerKatex(
        css: File('assets/katex/katex.min.css').readAsStringSync(),
        js: File('assets/katex/katex.min.js').readAsStringSync(),
        autoRender: File('assets/katex/auto-render.min.js').readAsStringSync(),
        fonts: katexFonts,
      );
    });

    test('every @font-face source is inlined, none points into the bundle', () {
      final html = ResearchExportService.assembleExportDocument(
        title: 'KaTeX metrics',
        markdown: markdown,
        landscapeSlides: false,
        style: ResearchPdfStyle.luxury,
        fontBytes: mathFont,
        figures: const {},
        textFontBytes: textFont,
        boldFontBytes: boldFont,
      ).html;

      final faces = RegExp(r'@font-face\s*\{[^}]*\}').allMatches(html);
      expect(faces, isNotEmpty, reason: 'the KaTeX sheet must ship its faces');
      for (final face in faces) {
        expect(face.group(0), contains('url(data:font/'));
        expect(face.group(0), contains(';base64,'));
      }
      expect(
        html,
        contains('url(data:font/woff2;base64,'),
        reason: 'the KaTeX faces must be inlined as woff2',
      );
      expect(html.contains('url(fonts/'), isFalse);
      expect(html.contains('.woff)'), isFalse);
      // The families KaTeX actually typesets with are the ones that matter.
      for (final family in [
        'KaTeX_Main',
        'KaTeX_Math',
        'KaTeX_Size1',
        'KaTeX_Size4',
        'KaTeX_AMS',
      ]) {
        expect(html, contains('font-family:$family'), reason: family);
      }
    });

    test('the rendered math keeps its own metrics instead of a text family', () {
      final html = ResearchExportService.assembleExportDocument(
        title: 'KaTeX metrics',
        markdown: markdown,
        landscapeSlides: false,
        style: ResearchPdfStyle.luxury,
        fontBytes: mathFont,
        figures: const {},
        textFontBytes: textFont,
        boldFontBytes: boldFont,
      ).html;
      final katexRule = RegExp(
        r'\.katex \{[^}]*\}',
      ).firstMatch(html)!.group(0)!;
      expect(katexRule, contains('KaTeX_Main'));
      expect(katexRule.trimLeft(), contains('font-family: KaTeX_Main'));
    });

    test('a dangling font url is repaired instead of shipped', () {
      ResearchQualityRules.registerKatexFonts(katexFonts);
      addTearDown(ResearchQualityRules.clearFontBytes);
      final repaired = ResearchQualityRules.repair(
        '<html><head><title>T</title><style>'
        '@font-face{font-family:KaTeX_Main;src:url(fonts/'
        'KaTeX_Main-Regular.woff2) format("woff2")}'
        '</style></head><body><p>Body text of the report.</p></body></html>',
      );
      expect(repaired, contains('url(data:font/woff2;base64,'));
      expect(repaired.contains('url(fonts/'), isFalse);
    });
  });

  test('a missing text font blocks instead of shipping a bare family', () {
    final html = ResearchExportService.assembleExportDocument(
      title: 'No font',
      markdown: markdown,
      landscapeSlides: false,
      style: ResearchPdfStyle.standard,
      fontBytes: mathFont,
      figures: const {},
    ).html;

    expect(html, contains("font-family: 'NotoSansMath'"));
    expect(html.contains("font-family: 'ZakerlyText'"), isFalse);
  });
}
