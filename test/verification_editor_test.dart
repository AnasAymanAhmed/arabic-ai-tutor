import 'dart:io';

import 'package:arabic_ai_tutor/services/evidence_dossier.dart';
import 'package:arabic_ai_tutor/services/research_ir_compiler.dart';
import 'package:arabic_ai_tutor/services/research_lessons.dart';
import 'package:arabic_ai_tutor/services/verification_editor_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const editor = VerificationEditorService();

  group('Prompt artifact sanitizer', () {
    test('drops leaked delimiters and parenthetical prompt notes', () {
      const dirty = '## 6. Experiments\n\n'
          'The RMSE drops to 0.62 on the held-out window [1].\n\n'
          '--- End of Chapter ---\n\n'
          'تُعرض النتيجة (Note: keep the tone academic) بوضوح.\n\n'
          '[Weak Attribution] unsupported claim kept in the body.\n'
          '--- End of Section ---';
      final clean = editor.sanitizePromptArtifacts(dirty);
      expect(clean, isNot(contains('End of Chapter')));
      expect(clean, isNot(contains('End of Section')));
      expect(clean, isNot(contains('(Note:')));
      expect(clean, isNot(contains('[Weak Attribution]')));
      expect(clean, contains('The RMSE drops to 0.62 on the held-out window [1].'));
      expect(clean, contains('بوضوح.'));
    });

    test('ordinary parentheses survive untouched', () {
      const text = 'The model (a three-state filter) converges in 42 steps.';
      expect(editor.sanitizePromptArtifacts(text), text);
    });
  });

  group('Silent claim-to-evidence auditor', () {
    const dossier = EvidenceDossier(
      topic: 'seasonal forecasting',
      chunks: [
        DossierChunk(
          id: 1,
          channel: 'ar5iv',
          source: 'arXiv:2401.01234',
          text: 'Prior work reports a 23.5% error reduction on the same '
              'held-out window.',
          score: 1.0,
        ),
      ],
    );

    test('unsupported numbers are flagged for Appendix C only', () {
      final chapters = {
        0: '## 1. Introduction\n\nThe baseline degrades accuracy by 41.7% '
            'after the regime shift.',
        1: '## 2. Results\n\nThe executed model reaches an RMSE of 0.6268 on '
            'the test window.',
        2: '## 3. Prior work\n\nAn earlier study reports a 23.5% error '
            'reduction [1].',
      };
      final report = editor.auditClaims(
        chapters: chapters,
        dossier: dossier,
        protocolMetrics: {
          'metrics': {'RMSE': 0.6268},
        },
        citationBound: 1,
        isEnglish: true,
      );
      expect(report.claimsChecked, 3);
      expect(report.flags, hasLength(1));
      expect(report.flags.single.kind, ClaimAuditFlag.weakAttribution);
      expect(report.flags.single.section, 1);
      expect(report.flags.single.excerpt, contains('41.7%'));
      expect(report.metricsBound, greaterThan(0));
      final lines = report.appendixLines(isEnglish: true);
      expect(lines.single, contains('Section 1'));
      expect(lines.single, contains('41.7%'));
      expect(chapters[0], isNot(contains('[Weak Attribution]')));
    });

    test('a citation outside the approved bibliography is flagged', () {
      final report = editor.auditClaims(
        chapters: const {
          0: '## 1. Intro\n\nThe method improves accuracy by 9.4% [7].',
        },
        citationBound: 3,
        isEnglish: true,
      );
      expect(report.flags.single.kind, ClaimAuditFlag.orphanCitation);
    });
  });

  group('Surgical diff_match_patch repairer', () {
    test('only the repaired line changes', () {
      const original = 'Line one stays.\nLine two is wrong.\nLine three stays.';
      const repaired = 'Line one stays.\nLine two is correct.\nLine three stays.';
      final patched = editor.applySurgicalPatch(
        original: original,
        repairedExcerpt: repaired,
      );
      expect(patched, isNotNull);
      expect(patched, contains('Line one stays.'));
      expect(patched, contains('Line two is correct.'));
      expect(patched, contains('Line three stays.'));
      expect(patched, isNot(contains('Line two is wrong.')));
    });

    test('an identical or empty proposal is rejected', () {
      expect(
        editor.applySurgicalPatch(original: 'Same text.', repairedExcerpt: 'Same text.'),
        isNull,
      );
      expect(
        editor.applySurgicalPatch(original: 'Text.', repairedExcerpt: '   '),
        isNull,
      );
    });
  });

  group('Context-aware symbol guard', () {
    test('whitelisted words, acronyms, sets and IR symbols are never reported', () {
      const text = r'We use $Z$ and $\sigma$ and $\Theta$; AR, CV, HMC, RMSE '
          'and MCMC are standard acronyms. As By In To If For An It On Of Or '
          'At are English words.';
      const ir = ResearchIr(
        topic: 'state space',
        symbols: [
          ResearchSymbol(symbol: 'σ', name: 'noise scale'),
          ResearchSymbol(symbol: 'Θ', name: 'parameters'),
        ],
      );
      final report = editor.checkSymbols(chapters: const {0: text}, ir: ir);
      expect(report.passed, isTrue, reason: report.undefinedSymbols.join(','));
    });

    test('every statistical acronym and prose word stays unflagged', () {
      const text =
          r'BMA, BSTS, SARIMA, AR, CV, IG, VI, HMC, MCMC, RMSE, MAE, CRPS, '
          r'MASE, ELPD, LOO, LFO, PSIS, ESS, ODE, SDE, NDE, PINN, KL, AIC, '
          r'BIC and WAIC are reported. Ac Ad As By In To We If For An It On '
          r'Of Or At are prose.';
      final report = editor.checkSymbols(chapters: const {0: text});
      expect(report.passed, isTrue, reason: report.undefinedSymbols.join(','));
      for (final acronym in const [
        'BMA',
        'BSTS',
        'SARIMA',
        'CRPS',
        'ELPD',
        'PSIS',
        'PINN',
        'WAIC',
      ]) {
        expect(report.undefinedSymbols, isNot(contains(acronym)));
      }
      expect(report.undefinedSymbols, isNot(contains('Ac')));
      expect(report.undefinedSymbols, isNot(contains('Ad')));
    });

    test('a genuinely undeclared variable is still reported', () {
      const text = r'The nuisance kernel $B_t$ and the latent mark $ξ$ stay '
          r'undefined while $Z$ is whitelisted.';
      final report = editor.checkSymbols(chapters: const {0: text});
      expect(
        report.undefinedSymbols.any((symbol) => symbol.startsWith('B')),
        isTrue,
      );
      expect(report.undefinedSymbols, contains('ξ'));
      expect(report.undefinedSymbols, isNot(contains('Z')));
      expect(report.passed, isFalse);
    });
  });

  group('Dynamic TOC & cross-reference synchronizer', () {
    test('collapses duplicated numbers and renumbers sections/subsections', () {
      const document = '## 5. 5. Problem Formulation\n\n'
          'See Section 9 and Section 5.\n\n'
          '### 9.1 Setup\n\n'
          '## 9. Model Specification\n\n'
          '### 9.2 Posterior\n\n'
          '## References\n';
      final synced = editor.syncTableOfContents(document);
      expect(synced, contains('## 1. Problem Formulation'));
      expect(synced, contains('## 2. Model Specification'));
      expect(synced, contains('### 2.1 Setup'));
      expect(synced, contains('### 2.2 Posterior'));
      expect(synced, contains('See Section 2 and Section 1.'));
      expect(synced, contains('## References'));
    });

    test('figure references are renumbered sequentially', () {
      const document = '## 1. Intro\n\n'
          'Figure 7 and Figure 9 are discussed, then Figure 7 again.\n\n'
          '## 2. Results\n';
      final synced = editor.syncTableOfContents(document);
      expect(synced, contains('Figure 1 and Figure 2'));
      expect(synced, contains('then Figure 1 again'));
      expect(synced, isNot(contains('Figure 7')));
    });
  });

  group('Semantic deduplicator', () {
    const paragraph =
        'The posterior is proper under the stated assumptions and the drift '
        'condition holds for every bounded test function of the state.';

    test('duplicated paragraphs and repeated notation tables are removed', () {
      final chapters = {
        0: '## 1. Introduction\n\n$paragraph\n\n'
            '| Symbol | Definition |\n| --- | --- |\n| y | observation |',
        1: '## 2. Model\n\n$paragraph\n\n'
            'The calibration of predictive intervals is assessed with a '
            'reliability diagram over the held-out window.\n\n'
            '| Symbol | Definition |\n| --- | --- |\n| y | observation |',
      };
      final deduped = editor.deduplicate(chapters);
      expect(deduped[0], contains('The posterior is proper'));
      expect(deduped[0], contains('| Symbol | Definition |'));
      expect(deduped[1], isNot(contains('The posterior is proper')));
      expect(deduped[1], contains('The calibration of predictive intervals'));
      expect(deduped[1], isNot(contains('| Symbol | Definition |')));
    });
  });

  group('One-pass finalizer', () {
    test('scrubs, deduplicates and synchronises numbered chapters', () {
      final result = editor.finalizeChapters(
        chapters: const {
          0: '## 1. Introduction\n\nText [1].\n\n--- End of Chapter ---',
          1: '## 2. 2. Model\n\nSee Section 2.\n\n(Note: be concise)',
        },
        isEnglish: true,
      );
      expect(result.chapters[0], isNot(contains('End of Chapter')));
      expect(result.chapters[0], contains('## 1. Introduction'));
      expect(result.chapters[1], contains('## 2. Model'));
      expect(result.chapters[1], isNot(contains('(Note:')));
      expect(result.notes, isNotEmpty);
    });
  });

  group('Episodic self-evolution memory', () {
    test('at most three lessons are distilled per run', () {
      final lessons = editor.lessonsFromAudit(
        isEnglish: true,
        claimAudit: const ClaimAuditReport(
          flags: [ClaimAuditFlag(kind: ClaimAuditFlag.weakAttribution, detail: 'x')],
          claimsChecked: 4,
        ),
        symbolGuard: const SymbolGuardReport(undefinedSymbols: ['B']),
        verdicts: const {'H1': 'FALSIFIED'},
        lintIssues: const ['seed'],
        latexIssues: 2,
      );
      expect(lessons, hasLength(VerificationEditorService.maxLessonsPerRun));
      expect(lessons.any((lesson) => lesson.contains('B')), isTrue);
    });

    test('lessons persist through the injected storage callback', () async {
      final saved = <List<String>>[];
      final merged = await editor.rememberLessons(
        const ['a', 'b', 'c', 'd'],
        existing: const ResearchLessons(['old lesson']),
        persist: (lessons) async => saved.add(lessons),
      );
      expect(saved, hasLength(1));
      expect(saved.single, contains('old lesson'));
      expect(saved.single, isNot(contains('d')));
      expect(merged.lessons, contains('old lesson'));
      expect(merged.lessons, hasLength(4));
    });

    test('the store is capped at the last 15 lessons', () async {
      final merged = await editor.rememberLessons(
        const ['brand new'],
        existing: ResearchLessons([for (var i = 0; i < 20; i++) 'lesson $i']),
        persist: (lessons) async {},
      );
      expect(merged.lessons, hasLength(ResearchLessons.maxLessons));
      expect(merged.lessons.last, 'brand new');
    });
  });

  group('Zero-touch workspace purge', () {
    test('deletes the workspace recursively', () async {
      final directory = await Directory.systemTemp.createTemp('zakerly_purge_');
      await File('${directory.path}/feed.json').writeAsString('{}');
      expect(await directory.exists(), isTrue);
      await VerificationEditorService.purgeWorkspace(directory);
      expect(await directory.exists(), isFalse);
    });

    test('the fire-and-forget purge removes the folder in the background', () async {
      final directory = await Directory.systemTemp.createTemp('zakerly_bg_');
      await File('${directory.path}/dossier.json').writeAsString('{}');
      VerificationEditorService.scheduleWorkspacePurge(directory);
      for (var attempt = 0; attempt < 40; attempt++) {
        if (!await directory.exists()) break;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(await directory.exists(), isFalse);
    });
  });
}
