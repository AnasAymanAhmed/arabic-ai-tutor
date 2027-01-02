/// Gate G7 — the export always ships, and it ships an integrity status page.
///
/// The audited 47-page report left the pipeline with three off-topic references,
/// broken prose and 29 unbound percentage claims, and the reader could not tell:
/// the file looked exactly like a verified one. The fix is the opposite of a
/// refusal — the document always exports, and its last page states the six
/// counts that qualify it.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:arabic_ai_tutor/models/research_pdf_style.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';
import 'package:arabic_ai_tutor/services/scientific_integrity_gate.dart';

const String _markdown = '''
## 1. Introduction

The load model is specified over a short horizon.

## 11. Conclusion

The protocol is reproducible.

## References

[1] Ruiz, A. (2020). Solar irradiance benchmarking for PV plants. *Solar Energy*.
[2] Roe, B. (2018). Quantum-state space. *Foundations of Physics*.
''';

/// The real run: a misaligned harvest, five cited sources, three off-topic
/// references, one weak support, 29 unbound percentage claims, six sentences
/// repaired.
const IntegrityContext _reported = IntegrityContext(
  armed: true,
  isEnglish: true,
  level: 'Theoretical',
  levelArabic: 'نظري',
  reasonCode: 'NO_ALIGNED_DATA',
  theoretical: true,
  harvested: 66,
  accepted: 36,
  cited: 5,
  offTopicNumbers: [2, 3, 4],
  weakSupportNumbers: [5],
  unboundClaims: 29,
  brokenSentences: 6,
);

void main() {
  test('the export always produces the file and ends with the status page '
      'before the References', () {
    final exported = ResearchExportService.assembleExportDocument(
      title: 'Microgrid load forecasting',
      markdown: _markdown,
      landscapeSlides: false,
      style: ResearchPdfStyle.standard,
      fontBytes: null,
      figures: const {},
      integrity: _reported,
    );
    final html = exported.html;

    // The document exists: the gate never throws and never blocks the export.
    expect(html, isNotEmpty);
    expect(exported.report, isNotNull);

    // The six deterministic lines of the status page.
    expect(html, contains('Integrity status'));
    expect(
      html,
      contains('Evidence level: Theoretical (reason: NO_ALIGNED_DATA)'),
    );
    expect(html, contains('Sources: harvested 66 · accepted 36 · cited 5'));
    expect(html, contains('Citations rejected as off-topic: 3'));
    expect(html, contains('Citations with weak support: 1'));
    expect(html, contains('Numeric claims without evidence: 29'));
    expect(
      html,
      contains('Sentences removed or rewritten for broken prose: 6'),
    );

    // It sits at the very end of the document, before the References section
    // (the table of contents mentions References too, so the section heading is
    // what the page must precede).
    final pageIndex = html.indexOf('class="integrity-status"');
    final referencesIndex = html.indexOf('appendix-heading">References');
    expect(pageIndex, greaterThan(-1));
    expect(referencesIndex, greaterThan(-1));
    expect(
      pageIndex,
      lessThan(referencesIndex),
      reason: 'the status page precedes the bibliography',
    );

    // A document exported outside the research pipeline carries no certificate
    // and therefore no page.
    final plain = ResearchExportService.assembleExportDocument(
      title: 'Microgrid load forecasting',
      markdown: _markdown,
      landscapeSlides: false,
      style: ResearchPdfStyle.standard,
      fontBytes: null,
      figures: const {},
      integrity: IntegrityContext.inactive,
    );
    expect(plain.html, isNotEmpty);
    expect(plain.html, isNot(contains('Integrity status')));

    // The Arabic report gets the Arabic page.
    const arabic = '## 1. المقدمة\n\nنموذج الحملة محدد.\n\n## المراجع\n\n[1] مصدر.\n';
    final arabicExport = ResearchExportService.assembleExportDocument(
      title: 'توقع حملة الشبكة',
      markdown: arabic,
      landscapeSlides: false,
      style: ResearchPdfStyle.standard,
      fontBytes: null,
      figures: const {},
      integrity: const IntegrityContext(
        armed: true,
        isEnglish: false,
        level: 'Theoretical',
        levelArabic: 'نظري',
        reasonCode: 'NO_ALIGNED_DATA',
        theoretical: true,
        harvested: 66,
        accepted: 36,
        cited: 5,
      ),
    );
    expect(arabicExport.html, contains('حالة السلامة العلمية'));
    expect(
      arabicExport.html,
      contains('مستوى الدليل: نظري (reason: NO_ALIGNED_DATA)'),
    );
    expect(
      arabicExport.html,
      contains('المصادر: المحصود 66 · المقبول 36 · المستشهد به 5'),
    );
  });
}
