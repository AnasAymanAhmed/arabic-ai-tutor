import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/models/research_evidence_drawer.dart';
import 'package:arabic_ai_tutor/services/academic_high_appendix.dart';
import 'package:arabic_ai_tutor/services/academic_high_pipeline.dart';
import 'package:arabic_ai_tutor/services/citation_attribution_auditor.dart';
import 'package:arabic_ai_tutor/services/cross_chapter_redundancy_auditor.dart';
import 'package:arabic_ai_tutor/services/notation_contract_enforcer.dart';
import 'package:arabic_ai_tutor/services/research_audit.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';
import 'package:arabic_ai_tutor/services/research_integrity_validator.dart';
import 'package:arabic_ai_tutor/services/research_quality_gates.dart';
import 'package:arabic_ai_tutor/services/research_service.dart';

ResearchEvidenceCard cardWith(int number, String title, String abstract) =>
    ResearchEvidenceCard(
      number: number,
      title: title,
      abstractText: abstract,
      type: 'academic',
      kind: 'abstract',
      authors: const ['A. Author'],
      year: 2022,
    );

EvidenceMatrix emptyMatrix() => const EvidenceMatrix(
  rows: [],
  contradictions: [],
  unresolvedClaims: [],
  gapValidation: 'ok',
  noveltyBoundaries: 'ok',
);

const _seasonalCard = (
  'Seasonal state-space forecasting with Bayesian priors',
  'Bayesian priors regularize seasonal harmonic coefficients and improve '
      'forecast calibration of state-space models with stochastic volatility.',
);

void main() {
  group('semantic attribution gate', () {
    test('tags a citation whose sentence shares nothing with its source', () {
      final result = const CitationAttributionAuditor().audit(
        chapters: {
          0:
              'Bayesian priors regularize the seasonal harmonic coefficients '
              'and improve forecast calibration [1]. '
              'Quantum annealing schedules encode combinatorial cost '
              'landscapes in superconducting qubits [1].',
        },
        cards: [cardWith(1, _seasonalCard.$1, _seasonalCard.$2)],
        isEnglish: true,
      );
      expect(result.report.weak, 1);
      expect(result.report.strong, 1);
      expect(result.chapters[0], isNot(contains('[Weak Attribution]')));
      final auditLog = result.report.detailLines(
        isEnglish: true,
      );
      expect(auditLog.join('\n'), contains('[Weak Attribution]'));
      expect(auditLog.join('\n'), contains('superconducting qubits'));
      expect(result.report.passes, isFalse);
      expect(result.report.status, 'WARN');
    });

    test('leaves a supported citation untouched', () {
      final result = const CitationAttributionAuditor().audit(
        chapters: {
          0:
              'Bayesian priors regularize seasonal harmonic coefficients in '
              'state-space models [1].',
        },
        cards: [cardWith(1, _seasonalCard.$1, _seasonalCard.$2)],
        isEnglish: true,
      );
      expect(result.report.weak, 0);
      expect(result.chapters[0], isNot(contains('[Weak Attribution]')));
      expect(result.report.status, 'PASS');
    });

    test('never tags code fences, tables, or sources without text', () {
      final result = const CitationAttributionAuditor().audit(
        chapters: {
          0:
              '```python\nprint("quantum annealing qubits [1]")\n```\n'
              '| step | 12 | note [1] |\n'
              'Quantum annealing qubits [2].',
        },
        cards: [
          cardWith(1, _seasonalCard.$1, _seasonalCard.$2),
          const ResearchEvidenceCard(number: 2, title: ''),
        ],
        isEnglish: true,
      );
      expect(result.chapters[0], isNot(contains('[Weak Attribution]')));
      expect(result.report.unchecked, 1);
    });
  });

  group('notation contract gate', () {
    test('reports an undefined symbol and an unused definition', () {
      final report = const NotationContractEnforcer().run(
        text:
            'يعرّف النموذج θ_t ومقياسه σ_e داخل معادلة الحالة، '
            'ثم يستخدم Ω_t دون أن يعرّفه.',
        symbols: const {
          'θ_t': 'متجه الحالة الكامن',
          'σ_e': 'معيار خطأ المشاهدة',
          'F': 'مصفوفة الانتقال',
        },
      );
      expect(report.undefinedSymbols, contains('Ω_t'));
      expect(report.orphanDefinitions, contains('F'));
      expect(report.undefinedSymbols, isNot(contains('θ_t')));
      expect(report.status, 'WARN');
    });

    test('counts code identifiers as usage without reporting them', () {
      final report = const NotationContractEnforcer().run(
        text:
            '```python\nstate_next = pt.dot(F, state_prev)\n```\n'
            'يستخدم الرمز F و σ_e في المعادلة.',
        symbols: const {'F': 'مصفوفة الانتقال', 'σ_e': 'معيار الخطأ'},
      );
      expect(report.undefinedSymbols, isEmpty);
      expect(report.orphanDefinitions, isEmpty);
      expect(report.status, 'PASS');
    });

    test('is N/A without a contract', () {
      final report = const NotationContractEnforcer().run(
        text: 'anything',
        symbols: const {},
      );
      expect(report.checked, isFalse);
      expect(report.status, 'N/A');
    });
  });

  group('cross-chapter redundancy gate', () {
    const duplicated =
        'يهدف هذا القسم إلى تحليل السلاسل الزمنية الموسمية عبر نموذج فضاء '
        'الحالة البيزي مع معاملات توافقية موسمية وأولوية ضعيفة على التغاير، '
        'ثم تقدير التوزيع الخلفي بخوارزمية سلسلة ماركوف مونت كارلو مع فحص '
        'التقارب عبر إحصاء رهات وعدد الفعالية.';

    test('replaces a duplicated paragraph with a cross-reference', () {
      final result = const CrossChapterRedundancyAuditor().repair(
        chapters: {
          0: '## 1. المقدمة\n\n$duplicated',
          1:
              '## 2. المنهج\n\n$duplicated\n\n'
              'ويضيف هذا القسم تفصيلًا خاصًا ببناء مصفوفة الانتقال وتقدير '
              'معيار خطأ المشاهدة من بيانات محاكاة بذرة ثابتة تساوي اثنين '
              'وأربعين، مع تقرير أخطاء التنبؤ على مستوى كل خطوة زمنية.',
        },
        isEnglish: false,
      );
      expect(result.report.replacedParagraphs, 1);
      expect(result.report.maxOverlapBefore, greaterThan(0.25));
      expect(result.report.maxOverlapAfter, lessThanOrEqualTo(0.25));
      expect(result.chapters[1], contains('إحالة مرجعية'));
      expect(result.chapters[1], isNot(contains(duplicated)));
      expect(result.chapters[0], contains(duplicated));
      expect(result.report.status, 'PASS');
    });

    test('leaves independent chapters untouched', () {
      final result = const CrossChapterRedundancyAuditor().repair(
        chapters: {
          0: '## 1. المقدمة\n\n$duplicated',
          1:
              '## 2. النتائج\n\n'
              'تعرض النتائج تقديرات التوزيع الخلفي للمعاملات التوافقية مع '
              'فترات ثقة ضيقة، ويبين الجدول الأول تقارب سلاسل ماركوف عبر '
              'إحصاء رهات وقيم فعالية العينة، ثم يناقش أثر الأولوية الضعيفة '
              'على جودة التنبؤ في الأفق الطويل.',
        },
        isEnglish: false,
      );
      expect(result.report.replacedParagraphs, 0);
      expect(result.chapters[1], isNot(contains('إحالة مرجعية')));
      expect(result.report.status, 'PASS');
    });
  });

  group('quality gate report', () {
    test('exposes one trace line per guard and keeps gates out of the PDF', () {
      final gated = const ResearchQualityGates().run(
        chapters: {
          0: 'Bayesian priors regularize seasonal harmonic coefficients [1].',
        },
        cards: [cardWith(1, _seasonalCard.$1, _seasonalCard.$2)],
        symbols: const {'θ_t': 'متجه الحالة'},
        isEnglish: true,
      );
      final report = gated.report;
      expect(report.progressLines(isEnglish: true), hasLength(3));
      expect(report.attribution.status, isNotEmpty);
      final appendix = const AcademicHighAppendix().build(
        topic: 'Seasonal forecasting',
        cards: [cardWith(1, _seasonalCard.$1, _seasonalCard.$2)],
        queries: const ['seasonal state space'],
        isEnglish: true,
      );
      // Gate verdicts are run diagnostics: the published appendices stay free
      // of internal verification tables.
      expect(appendix, isNot(contains('Semantic attribution (zero-LLM)')));
      expect(appendix, isNot(contains('Notation contract (zero-LLM)')));
      expect(appendix, isNot(contains('Appendix C')));
    });
  });

  group('citation range auto-verification', () {
    test('counts an in-range citation as verified without any tag', () {
      final result = const AcademicIntegrityValidator().auditCitations(
        text: 'الادعاء الأول [1] والادعاء الثاني [2].',
        matrix: emptyMatrix(),
        sourceCount: 2,
      );
      expect(result.verified, 2);
      expect(result.unverified, 0);
      expect(result.passed, isTrue);
    });

    test('still flags citations outside the bibliography', () {
      final result = const AcademicIntegrityValidator().auditCitations(
        text: 'الادعاء الأول [1] والثالث [9].',
        matrix: emptyMatrix(),
        sourceCount: 2,
      );
      expect(result.unmappedCitations, 1);
      expect(result.passed, isFalse);
    });
  });

  group('PyMC prediction dimension', () {
    test('mu_t sums the level and both harmonics', () {
      final skeleton = const PythonSkeletonBuilder().skeleton(
        contract: const ModelContract(
          modelForm: 'additive',
          symbols: {'θ_t': 'latent state', 'Q_cov': 'innovation covariance'},
        ),
        isEnglish: true,
      );
      expect(
        skeleton,
        contains('mu_t = state_next[0] + state_next[2] + state_next[4]'),
      );
      expect(skeleton, isNot(contains('mu_t = state_next[0]\n')));
      expect(skeleton, contains('scale_t = pt.sqrt('));
    });

    test('header comments carry Unicode math instead of raw LaTeX', () {
      final skeleton = const PythonSkeletonBuilder().skeleton(
        contract: const ModelContract(
          modelForm: 'additive',
          symbols: {
            r'\sum_{t} y_t': r'\boldsymbol{x} total',
            'σ_e': 'observation noise scale',
          },
        ),
        isEnglish: true,
      );
      expect(skeleton, isNot(contains(r'\sum')));
      expect(skeleton, isNot(contains(r'\boldsymbol')));
      expect(skeleton, contains('∑'));
    });
  });

  group('PDF math survival', () {
    test('keeps the proportionality sign and the normal law', () {
      final html = ResearchExportService.buildDocumentHtml(
        'Math paper',
        '## 1. Model\n\n'
            r'σ_e \propto N(0, Q) and y_t ~ N(0, R)'
            '\n\n'
            '| law | note |\n| --- | --- |\n| σ ∝ 1 | ~ N(0, Q) |\n',
      );
      expect(html, contains('∝'));
      expect(html, contains('N(0, Q)'));
      expect(html, isNot(contains('\uE010')));
      expect(html, contains('Noto Sans Math'));
    });

    test('renders the normal law in ASCII so the glyph cannot vanish', () {
      final html = ResearchExportService.buildDocumentHtml(
        'Math paper',
        r'## 1. Model'
            '\n\n'
            r'y_t \sim \mathcal{N}(0, Q) and θ_t'
            '\n',
      );
      expect(html, contains('N(0, Q)'));
      expect(html, isNot(contains('𝒩')));
      expect(
        html.runes.any((rune) => rune > 0xFFFF),
        isFalse,
        reason: 'no supplementary-plane glyphs may reach the PDF',
      );
    });
  });

  group('pipeline citation density', () {
    test('every analytical chapter needs three distinct sources', () {
      for (var index = 1; index < 10; index++) {
        expect(
          ResearchService.minCitationsForPipelineChapter(
            chapterIndex: index,
            chapterCount: 11,
            availableSources: 12,
          ),
          3,
          reason: 'chapter ${index + 1} floor',
        );
      }
    });

    test('scales with a larger bibliography and stays inside the pool', () {
      expect(
        ResearchService.minCitationsForPipelineChapter(
          chapterIndex: 8,
          chapterCount: 11,
          availableSources: 40,
        ),
        4,
      );
      expect(
        ResearchService.minCitationsForPipelineChapter(
          chapterIndex: 8,
          chapterCount: 11,
          availableSources: 2,
        ),
        2,
      );
      expect(
        ResearchService.minCitationsForPipelineChapter(
          chapterIndex: 10,
          chapterCount: 11,
          availableSources: 12,
        ),
        0,
      );
    });
  });
}
