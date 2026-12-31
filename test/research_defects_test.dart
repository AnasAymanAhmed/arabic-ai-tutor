import 'package:arabic_ai_tutor/models/research_evidence_drawer.dart';
import 'package:arabic_ai_tutor/services/academic_high_appendix.dart';
import 'package:arabic_ai_tutor/services/academic_high_pipeline.dart';
import 'package:arabic_ai_tutor/services/engines/verification_engine.dart';
import 'package:arabic_ai_tutor/services/research_audit.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';
import 'package:arabic_ai_tutor/services/research_integrity_validator.dart';
import 'package:arabic_ai_tutor/utils/research_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Table of contents numbering', () {
    test('a writer-numbered heading never renders 1. 1. Problem Formulation', () {
      const document = '''
# Paper

## Table of Contents

1. 1. Problem Formulation
2. 2. Model Specification

## 1. 1. Problem Formulation

Body of the first section.

## 2. Model Specification

Body of the second section.
''';
      final compiled = const DeterministicResearchCompiler().compileDocument(
        document: document,
        chapterCount: 2,
        isEnglish: true,
      );
      expect(compiled.text, contains('1. Problem Formulation'));
      expect(compiled.text, isNot(contains('1. 1. Problem Formulation')));
      expect(compiled.text, isNot(contains('2. 2. Model Specification')));
    });
  });

  group('PDF/Word export glyphs', () {
    test('the observation equation keeps every glyph', () {
      final out = ResearchExportService.sanitizeTextForPdf(
        r'The state equation is y_t = Z_t \alpha_t + \epsilon_t with '
        r'information matrix I(\theta), estimate \hat{R}, and '
        r'\alpha \propto \eta \mid Z, A \subset B, A \subseteq B.',
      );
      expect(out, contains('α'));
      expect(out, contains('ε'));
      expect(out, contains('I(θ)'));
      expect(out, isNot(contains('1(0)')));
      expect(out, contains('R̂'));
      expect(out, contains('∝'));
      expect(out, contains('∣'));
      expect(out, contains('⊂'));
      expect(out, contains('⊆'));
      expect(out, isNot(contains(r'\alpha')));
      expect(out, isNot(contains(r'\epsilon')));
    });

    test('leaked prompt notes never reach the PDF body', () {
      final out = ResearchExportService.sanitizeTextForPdf(
        'The results conflict [1] [2] (Note: this bracketed conflict marker is '
        'retained verbatim in the exported document). The synthesis follows.',
      );
      expect(out, isNot(contains('retained verbatim')));
      expect(out, contains('The results conflict'));
    });

    test('the Unicode converter keeps scripts intact for code comments', () {
      final out = ResearchText.toUnicodeMath(
        r'y_t = Z_t \alpha_t + \epsilon_t',
      );
      expect(out, 'y_t = Z_t α_t + ε_t');
    });
  });

  group('Appendix C granular warnings', () {
    test('audit warnings are rendered inside the checklist', () {
      final appendix = const AcademicHighAppendix().build(
        topic: 'Seasonal state space forecasting',
        cards: const [
          ResearchEvidenceCard(
            number: 1,
            title: 'Hierarchical seasonal models',
            uri: 'https://example.org/1',
            authors: ['A. Author'],
            year: 2023,
            venue: 'Journal of Forecasting',
            abstractText: 'Seasonal state space models with partial pooling.',
          ),
        ],
        queries: const ['seasonal state space forecasting'],
        isEnglish: true,
        sectionSix: 'print("hello")',
        auditWarnings: const [
          'Citations — contested=1, unverified=0, unmapped=0, vouched=3.',
        ],
      );
      expect(appendix, contains('Appendix C'));
      expect(appendix, contains('Granular audit warnings'));
      expect(appendix, contains('contested=1'));
    });
  });

  group('Section 12 core vs granular', () {
    const auditor = ResearchIntegrityAuditor();

    test('a stated and proved theorem is not a blocking proof defect', () {
      final outcome = auditor.audit(
        text: 'A real claim is supported [Verified] [1].',
        drafts: const [
          'Theorem 1. The posterior is proper under A1–A3.',
          'Proof sketch. Under the stated assumptions the drift condition '
              'holds and the posterior is proper.',
        ],
        sourceCount: 1,
        matrix: const EvidenceMatrix(
          rows: [
            EvidenceMatrixRow(
              claim: 'A real claim',
              sourceNumbers: [1],
              status: VerificationStatus.verified,
              basis: '[1] peer-reviewed full text',
            ),
          ],
          contradictions: [],
          unresolvedClaims: [],
          gapValidation: 'ok',
          noveltyBoundaries: 'ok',
        ),
        isEnglish: true,
      );
      expect(
        outcome.failures.join(' '),
        isNot(contains('proof rigor')),
        reason: 'a proof that exists must never raise the blocking banner',
      );
    });
  });

  group('Executive summary', () {
    const engine = VerificationEngine();

    test('never truncates mid-sentence and never duplicates the abstract', () {
      final summary = engine.buildExecutiveSummary(
        chapters: const {
          0: '### Structured Academic Abstract\n\nThis study estimates a '
              'seasonal state space model and reports an RMSE of 0.42 on '
              'synthetic data [1].',
          5: '| Metric | Value |\n| --- | --- |\n| RMSE | 0.42 |\n'
              '| MAE | 0.31 |',
        },
        cards: const [],
        isEnglish: true,
      );
      expect(summary, isNot(contains('...')));
      expect(summary, isNot(contains('…')));
      expect(
        summary,
        contains('seasonal state space model and reports an RMSE of 0.42'),
      );
      final paragraphs = summary
          .split('\n\n')
          .where((block) => block.trim().isNotEmpty)
          .toList();
      expect(
        paragraphs.where((block) => block.contains('RMSE of 0.42')),
        hasLength(1),
        reason: 'the abstract sentence is quoted once, not repeated',
      );
      expect(summary, contains('RMSE = 0.42'));
    });

    test('an unpunctuated draft is cut on a word boundary without ellipsis', () {
      final summary = engine.buildExecutiveSummary(
        chapters: {
          0:
              'A very long unpunctuated opening clause that keeps going '
              '${'and going ' * 40}',
        },
        cards: const [],
        isEnglish: true,
      );
      expect(summary, isNot(contains('...')));
      final claimLine = summary
          .split('\n')
          .firstWhere((line) => line.contains('scoped claim'));
      expect(
        claimLine.trimRight().endsWith('going'),
        isTrue,
        reason: 'the cut lands on a word boundary',
      );
    });
  });

  group('Section 12 integrity summary', () {
    test('no alarming FAIL banner is emitted for a clean report', () {
      const rows = [
        IntegritySummaryRow(
          dimensionEn: 'Verification status',
          dimensionAr: 'حالة التحقق',
          result: 'VERIFIED',
          evidenceEn: 'Core validation passed.',
          evidenceAr: 'نجح التحقق الأساسي.',
        ),
      ];
      final markdown = renderIntegrityTable(rows, isEnglish: true);
      expect(markdown, contains('Research Integrity & Verification Summary'));
      expect(markdown, isNot(contains('OVERALL VERDICT')));
      expect(markdown, isNot(contains('FAIL')));
    });
  });
}
