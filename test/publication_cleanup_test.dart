import 'package:arabic_ai_tutor/services/pdf_exporter.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';
import 'package:arabic_ai_tutor/services/verification_editor_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const editor = VerificationEditorService();

  group('internal audit appendix', () {
    const document = '''
# Academic Research Report

## 1. Introduction

A supported claim with a verified source [1].

## Appendix A — Search, Screening & Inclusion Protocol

Exact executed protocol.

## Appendix B — Source Provenance & Quality Ledger

| # | Authors (Year) | Title |
| --- | --- | --- |
| 1 | A. Author (2024) | Paper |

## Appendix C — Reproducibility & Integrity Checklist

| Check | Status | Evidence |
| --- | --- | --- |
| Runnable probabilistic code block | PASS | Section 10 contains a PyMC/Stan block. |
| Venue diversity | WARN | 2 distinct venues across 4 sources. |

### Granular audit warnings

- Document: no [n] source and no executed metric supports this number.

## References & Verified Sources

[1] A. Author (2024). Paper. https://doi.org/10.1000/x
''';

    test('is dropped with its body while A and B survive', () {
      final cleaned = editor.stripInternalAuditAppendix(document);
      expect(cleaned, contains('Appendix A'));
      expect(cleaned, contains('Appendix B'));
      expect(cleaned, contains('References & Verified Sources'));
      expect(cleaned, isNot(contains('Appendix C')));
      expect(cleaned, isNot(contains('Reproducibility & Integrity Checklist')));
      expect(cleaned, isNot(contains('Granular audit warnings')));
      expect(cleaned, isNot(contains('Venue diversity')));
    });

    test('drops the Arabic internal appendix too', () {
      const arabic = '''
## 5. المنهجية

نص منهجي.

## الملحق ج — قائمة التحقق من إعادة الإنتاج والنزاهة

| الفحص | الحالة | الدليل |
| --- | --- | --- |
| كتلة شفرة احتمالية | PASS | القسم 10 |

## المراجع

[1] مرجع.
''';
      final cleaned = editor.stripInternalAuditAppendix(arabic);
      expect(cleaned, isNot(contains('الملحق ج')));
      expect(cleaned, isNot(contains('قائمة التحقق')));
      expect(cleaned, contains('## المراجع'));
    });

    test('keeps a legitimate third appendix of derivations', () {
      const text = '''
## Appendix A — Search protocol

A.

## Appendix C — Extended Derivations

### C.1 Posterior curvature

A genuine derivation.
''';
      final cleaned = editor.stripInternalAuditAppendix(text);
      expect(cleaned, contains('Appendix C — Extended Derivations'));
      expect(cleaned, contains('Posterior curvature'));
    });
  });

  group('AI self-reference and source disclaimers', () {
    test('removes the offending sentence and keeps the science', () {
      const text =
          'The posterior is proper under A1–A3 [1]. As an AI, I cannot verify '
          'the sources. The sampler converged with R̂ = 1.01. The automated '
          'verification step reported seven rigor signals.';
      final cleaned = editor.sanitizeSelfReference(text);
      expect(cleaned, contains('The posterior is proper under A1–A3 [1].'));
      expect(cleaned, contains('The sampler converged with R̂ = 1.01.'));
      expect(cleaned.toLowerCase(), isNot(contains('as an ai')));
      expect(cleaned.toLowerCase(), isNot(contains('automated verification')));
      expect(cleaned.toLowerCase(), isNot(contains('rigor signals')));
    });

    test('removes pipeline and audit-log meta-commentary', () {
      const text = '''
## 3. Model

The state equation follows a local linear trend [2].

The pipeline run completed in 412 seconds and the audit log is attached.

The five-engine pipeline executed the protocol automatically.
''';
      final cleaned = editor.sanitizeSelfReference(text);
      expect(cleaned, contains('The state equation follows a local linear trend'));
      expect(cleaned.toLowerCase(), isNot(contains('pipeline run')));
      expect(cleaned.toLowerCase(), isNot(contains('audit log')));
      expect(cleaned.toLowerCase(), isNot(contains('five-engine pipeline')));
    });

    test('removes apologetic source-limitation disclaimers', () {
      const text = '''
## 2. Literature

Seasonal priors stabilise the harmonic coefficients [1].

Insufficient sources were available for this review.

The full text could not be retrieved for three records.

No live data was available, so a synthetic fallback was used.

The evidence base is limited available sources.
''';
      final cleaned = editor.sanitizeSelfReference(text);
      expect(cleaned, contains('Seasonal priors stabilise'));
      expect(cleaned.toLowerCase(), isNot(contains('insufficient sources')));
      expect(cleaned.toLowerCase(), isNot(contains('could not be retrieved')));
      expect(cleaned.toLowerCase(), isNot(contains('no live data')));
      expect(cleaned.toLowerCase(), isNot(contains('synthetic fallback')));
      expect(cleaned.toLowerCase(), isNot(contains('limited available sources')));
    });

    test('removes the Arabic disclaimers', () {
      const text = '''
## 2. الإطار النظري

النماذج الهرمية تُثبّت المكوّن الموسمي [1].

لا توجد مصادر كافية لتغطية هذا المحور.

المصادر المتاحة محدودة، ولم نتمكن من الحصول على النص الكامل.

لا تتوفر بيانات حية، فاستُخدمت بيانات اصطناعية بديلة.
''';
      final cleaned = editor.sanitizeSelfReference(text);
      expect(cleaned, contains('النماذج الهرمية تُثبّت المكوّن الموسمي [1].'));
      expect(cleaned, isNot(contains('لا توجد مصادر كافية')));
      expect(cleaned, isNot(contains('المصادر المتاحة محدودة')));
      expect(cleaned, isNot(contains('النص الكامل')));
      expect(cleaned, isNot(contains('بيانات اصطناعية بديلة')));
    });

    test('never rewrites fenced code or figure markers', () {
      const text = '''
## 10. Pipeline

```python
# automated pipeline: as an AI generated block
SEED = 42
```

![Forecast with uncertainty](fig_1_forecast_uncertainty.png)
''';
      final cleaned = editor.sanitizeSelfReference(text);
      expect(cleaned, contains('# automated pipeline: as an AI generated block'));
      expect(cleaned, contains('fig_1_forecast_uncertainty.png'));
    });

    test('drops a whole pipeline-log section', () {
      const text = '''
## 10. Experiments

The protocol executed with SEED = 42.

## Verification Engine Audit Log

- Engine 4 finished in 51 s.
- Rigor signals: 7/8.
''';
      final cleaned = editor.sanitizeSelfReference(text);
      expect(cleaned, contains('The protocol executed with SEED = 42.'));
      expect(cleaned.toLowerCase(), isNot(contains('audit log')));
      expect(cleaned, isNot(contains('7/8')));
    });
  });

  group('scientific limitations', () {
    test('replaces a disclaimed limitations section with a formal statement', () {
      const text = '''
## 11. Critical Limitations

Insufficient sources were available for this study.

The full text could not be retrieved.

## References

[1] A. Author (2024). Paper.
''';
      final cleaned = editor.sanitizeForPublication(text, isEnglish: true);
      final limitations = cleaned.substring(
        cleaned.indexOf('## 11. Critical Limitations'),
      );
      expect(limitations, contains('This study is bounded by'));
      expect(limitations, contains('computational cost'));
      expect(limitations.toLowerCase(), isNot(contains('insufficient')));
      expect(limitations.toLowerCase(), isNot(contains('could not')));
    });

    test('leaves a substantive scientific limitations section untouched', () {
      const text = '''
## 11. Limitations

Inference cost grows quadratically with the number of latent states, so the
evaluation window is restricted to 240 monthly observations. The transition
matrix is assumed time invariant, which rules out regime switching. Estimates
are conditional on the stated priors and the chosen horizon.

## References

[1] A. Author (2024). Paper.
''';
      final cleaned = editor.sanitizeForPublication(text, isEnglish: true);
      expect(cleaned, contains('Inference cost grows quadratically'));
      expect(cleaned, isNot(contains('This study is bounded by')));
    });

    test('uses the Arabic statement for an Arabic report', () {
      const text = '''
## 11. القيود

لا توجد مصادر كافية.

## المراجع

[1] مرجع.
''';
      final cleaned = editor.sanitizeForPublication(text, isEnglish: false);
      expect(cleaned, contains('يقتصر هذا البحث على ثلاثة قيود منهجية'));
      expect(cleaned, isNot(contains('لا توجد مصادر كافية')));
    });
  });

  group('export pipeline', () {
    test('PdfExporter strips the audit appendix and the disclaimers', () {
      const markdown = '''
## 1. Introduction

A supported claim [1].

## Appendix A — Search protocol

Protocol.

## Appendix C — Reproducibility & Integrity Checklist

| Check | Status | Evidence |
| --- | --- | --- |
| Seed | PASS | SEED = 42 |
''';
      final cleaned = PdfExporter.sanitizeForPublication(
        markdown,
        isEnglish: true,
      );
      expect(cleaned, contains('Appendix A'));
      expect(cleaned, isNot(contains('Appendix C')));
    });

    test('the exported HTML carries no internal audit or AI self-reference', () {
      const markdown = '''
# Academic Research Report

## 1. Introduction

The hierarchical prior stabilises the seasonal component [1].

As an AI, I generated this automated verification summary.

## 11. Critical Limitations

Limited available sources prevented a full review.

## Appendix A — Search protocol

Protocol.

## Appendix B — Source ledger

Ledger.

## Appendix C — Reproducibility & Integrity Checklist

| Check | Status |
| --- | --- |
| Venue diversity | WARN |

## References

[1] A. Author (2024). Paper. https://doi.org/10.1000/x
''';
      final html = ResearchExportService.buildDocumentHtml(
        'Academic Research Report',
        markdown,
      );
      expect(html, contains('Appendix A'));
      expect(html, contains('Appendix B'));
      expect(html, contains('References'));
      expect(html, contains('This study is bounded by'));
      expect(html, isNot(contains('Appendix C')));
      expect(html.toLowerCase(), isNot(contains('as an ai')));
      expect(html.toLowerCase(), isNot(contains('limited available sources')));
      expect(html.toLowerCase(), isNot(contains('venue diversity')));
      expect(html, isNot(contains('Granular audit warnings')));
    });

    test('finalizeChapters cleans a chapter that leaked an audit section', () {
      final result = editor.finalizeChapters(
        chapters: {
          0:
              '## 1. Introduction\n\nA supported claim [1]. As an AI, I cannot '
              'verify this.\n\n## Appendix C — Internal Verification\n\n'
              '| Check | Status |\n| --- | --- |\n| Seed | PASS |',
          1: '## 2. Model\n\nThe state equation is linear [2].',
        },
        isEnglish: true,
      );
      expect(result.chapters[0], contains('A supported claim [1].'));
      expect(result.chapters[0], isNot(contains('As an AI')));
      expect(result.chapters[0], isNot(contains('Appendix C')));
      expect(result.chapters[1], contains('The state equation is linear'));
    });
  });
}
