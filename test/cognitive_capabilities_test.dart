import 'package:arabic_ai_tutor/models/research_evidence_drawer.dart';
import 'package:arabic_ai_tutor/services/academic_high_pipeline.dart';
import 'package:arabic_ai_tutor/services/engines/critic_actor.dart';
import 'package:arabic_ai_tutor/services/engines/experiments_engine.dart';
import 'package:arabic_ai_tutor/services/engines/foundations_engine.dart';
import 'package:arabic_ai_tutor/services/engines/knowledge_graph.dart';
import 'package:arabic_ai_tutor/services/engines/literature_engine.dart';
import 'package:arabic_ai_tutor/services/notation_contract_enforcer.dart';
import 'package:arabic_ai_tutor/services/python_runner_service.dart';
import 'package:arabic_ai_tutor/services/research_search_providers.dart';
import 'package:arabic_ai_tutor/services/research_lessons.dart';
import 'package:arabic_ai_tutor/services/research_task_router.dart';
import 'package:arabic_ai_tutor/utils/research_text.dart';
import 'package:flutter_test/flutter_test.dart';

ResearchEvidenceCard _card({
  required int number,
  required String title,
  String abstractText = '',
  String? excerpt,
}) => ResearchEvidenceCard(
  number: number,
  type: 'web',
  title: title,
  query: 'state space forecasting',
  abstractText: abstractText,
  excerpt: excerpt,
  uri: 'https://example.org/$number',
);

/// Runner stub so Engine 4's self-healing loop can be tested without Pyodide.
class _ScriptedRunner extends PythonRunnerService {
  _ScriptedRunner(this._results) : super(timeout: const Duration(seconds: 1));

  final List<PythonExecutionResult> _results;
  final List<String> scripts = [];

  @override
  Future<PythonExecutionResult> run(
    String code, {
    Duration? timeout,
    String figureName = 'figure1.png',
    List<String>? figureNames,
  }) async {
    scripts.add(code);
    final index = scripts.length - 1;
    return _results[index < _results.length ? index : _results.length - 1];
  }
}

void main() {
  group('Critic–Actor internal debate', () {
    const debate = CriticActorDebate();

    test('static probes flag a formal proof without assumptions or rank', () {
      final probes = debate.staticProbes(
        'Theorem 1. The posterior is proper and identifiable.',
        isEnglish: true,
      );
      expect(probes, isNotEmpty);
      expect(probes.join(' '), contains('rank'));
    });

    test('plain prose sections raise no deterministic probe', () {
      final probes = debate.staticProbes(
        'This section reviews the forecasting literature [1].',
        isEnglish: true,
      );
      expect(probes, isEmpty);
    });

    test('a revise verdict sends the Actor back with the objections', () {
      final review = debate.parseReview(
        '{"verdict":"revise","issues":["A3 full-rank design is unstated.",'
        '"Boundary condition theta_0 is missing."]}',
        isEnglish: true,
      );
      expect(review.needsRevision, isTrue);
      expect(review.issues, hasLength(2));
      expect(
        debate.revisionInstruction(review, isEnglish: true),
        contains('SKEPTICAL REVIEWER OBJECTIONS'),
      );
    });

    test('a pass verdict locks the formalism', () {
      final review = debate.parseReview(
        '{"verdict":"pass","issues":[]}',
        isEnglish: true,
      );
      expect(review.needsRevision, isFalse);
    });

    test('a garbled reply never rewrites a finished section', () {
      final review = debate.parseReview(
        '- y_t: observation\n- θ_t: latent state',
        isEnglish: true,
      );
      expect(review.needsRevision, isFalse);
      expect(review.verdict, 'pass');
    });

    test('the request names the reviewed section and its probes', () {
      final request = debate.reviewRequest(
        sectionText: 'Theorem 1 states identifiability.',
        sectionNumber: 3,
        isEnglish: true,
        contract: const ModelContract(modelForm: 'additive'),
        notationContract: 'y_t = theta_t + epsilon_t',
        probes: const ['rank(X) = p is missing'],
      );
      expect(request.user, contains('Section 3'));
      expect(request.user, contains('rank(X) = p is missing'));
      expect(request.system, contains('STRICT JSON'));
    });
  });

  group('Dynamic knowledge graph', () {
    const synthesizer = KnowledgeGraphSynthesizer();

    test('challenge and support become explicit relationship edges', () {
      final graph = synthesizer.synthesize(
        cards: [
          _card(
            number: 1,
            title: 'Hierarchical seasonal state space models',
            abstractText:
                'The hierarchical seasonal model confirms that partial '
                'pooling improves forecasts.',
          ),
          _card(
            number: 2,
            title: 'Limits of seasonal state space forecasting',
            abstractText:
                'However this approach is inconsistent when the design matrix '
                'is collinear.',
          ),
        ],
        topic: 'seasonal state space forecasting',
        isEnglish: true,
      );
      expect(graph.edges, hasLength(2));
      expect(graph.edges.first.relation, KnowledgeEdge.edgeSupports);
      expect(graph.challenges, hasLength(1));
      expect(graph.challenges.first.reason, isNotNull);
      expect(graph.synthesizedGap, isNotEmpty);
    });

    test('markdown synthesis exposes the edges and the synthesized gap', () {
      final graph = synthesizer.synthesize(
        cards: [
          _card(
            number: 1,
            title: 'Seasonal state space models',
            abstractText: 'Confirms partial pooling improves forecasts.',
          ),
        ],
        topic: 'seasonal state space forecasting',
        isEnglish: true,
      );
      final markdown = graph.toMarkdown(isEnglish: true);
      expect(markdown, contains('[1]'));
      expect(markdown, contains('Synthesized Gap'));
      expect(
        graph.toPromptBlock(isEnglish: true),
        contains('KNOWLEDGE GRAPH'),
      );
    });

    test('an empty bibliography yields no graph', () {
      final graph = synthesizer.synthesize(
        cards: const [],
        topic: 'anything',
        isEnglish: true,
      );
      expect(graph.isEmpty, isTrue);
      expect(graph.toMarkdown(isEnglish: true), isEmpty);
    });
  });

  group('Episodic lessons memory', () {
    test('lessons are de-duplicated', () {
      final merged = ResearchLessons.merge(
        const ['undefined symbol α', 'missing observed='],
        const ['undefined symbol α'],
      );
      expect(merged, hasLength(2));
      expect(merged.last, 'undefined symbol α');
    });

    test('the memory keeps only the last fifteen lessons', () {
      final merged = ResearchLessons.merge(
        const [],
        [for (var index = 0; index < 20; index++) 'lesson $index'],
      );
      expect(merged, hasLength(ResearchLessons.maxLessons));
      expect(merged.last, 'lesson 19');
      expect(merged, isNot(contains('lesson 0')));
    });

    test('the prompt block is empty until a lesson is learned', () {
      expect(
        const ResearchLessons().promptBlock(isEnglish: true),
        isEmpty,
      );
      expect(
        const ResearchLessons(['missing observed= in the likelihood'])
            .promptBlock(isEnglish: true),
        contains('missing observed='),
      );
    });

    test('lessons are derived from a finished audit', () {
      final lessons = ResearchLessons.derive(
        isEnglish: true,
        undefinedSymbols: const ['η'],
        missingObserved: true,
        offDomainDiscarded: 3,
        criticObjections: const ['A3 full-rank design is unstated.'],
      );
      expect(lessons, isNotEmpty);
      expect(lessons.join(' ').toLowerCase(), contains('η'));
      expect(lessons.join(' ').toLowerCase(), contains('observed'));
    });
  });

  group('Task-complexity routing', () {
    test('formal math and simulation sections are heavy', () {
      expect(
        ResearchTaskRouter.classForChapter(2, chapterCount: 11),
        ResearchTaskClass.heavy,
      );
      expect(
        ResearchTaskRouter.classForChapter(9, chapterCount: 11),
        ResearchTaskClass.heavy,
      );
      expect(
        ResearchTaskRouter.classForChapter(0, chapterCount: 11),
        ResearchTaskClass.light,
      );
      expect(
        ResearchTaskRouter.classForChapter(10, chapterCount: 11),
        ResearchTaskClass.light,
      );
    });

    test('heavy tasks prefer a high-capacity provider and model order', () {
      expect(
        ResearchTaskRouter.groqModels(ResearchTaskClass.heavy).first,
        'llama-3.3-70b-versatile',
      );
      expect(
        ResearchTaskRouter.groqModels(ResearchTaskClass.light).first,
        'llama-3.1-8b-instant',
      );
      expect(
        ResearchTaskRouter.providerFor(
          const [
            ResearchProvider.google,
            ResearchProvider.groq,
          ],
          ResearchTaskClass.heavy,
        ),
        ResearchProvider.groq,
      );
      expect(
        ResearchTaskRouter.providerFor(
          const [ResearchProvider.google, ResearchProvider.groq],
          ResearchTaskClass.light,
        ),
        ResearchProvider.google,
      );
    });
  });

  group('Domain negative-keyword filter', () {
    test('an unrelated domain paper is rejected', () {
      expect(
        LiteratureEngine.isNegativeDomain(
          _card(
            number: 1,
            title: 'Salmon stock assessment in the North Atlantic',
            abstractText: 'Fishery management under climate change.',
          ),
          requested: const ['seasonal state space forecasting'],
        ),
        isTrue,
      );
    });

    test('the same paper is kept when the user asked for that domain', () {
      expect(
        LiteratureEngine.isNegativeDomain(
          _card(
            number: 1,
            title: 'Salmon stock assessment in the North Atlantic',
          ),
          requested: const ['salmon stock assessment'],
        ),
        isFalse,
      );
    });

    test('an on-domain statistical paper is never rejected', () {
      expect(
        LiteratureEngine.isNegativeDomain(
          _card(
            number: 2,
            title: 'Hierarchical Bayesian seasonal forecasting',
            abstractText: 'A state-space model with partial pooling.',
          ),
          requested: const ['seasonal forecasting'],
        ),
        isFalse,
      );
    });
  });

  group('Engine 4 self-healing', () {
    const engine = ExperimentsEngine();
    const contract = ModelContract(modelForm: 'additive');

    test('a runtime traceback is patched and re-run until stdout appears', () async {
      final runner = _ScriptedRunner([
        const PythonExecutionResult(
          ok: false,
          error: 'Traceback: NameError: name observations is not defined',
        ),
        const PythonExecutionResult(
          ok: true,
          stdout: 'RMSE: 0.421\nMAE: 0.331\n',
          pngBase64: 'iVBORw0KGgo=',
        ),
      ]);
      final repairs = <String>[];
      final run = await engine.execute(
        sectionText: 'Prose only, no code yet.',
        contract: contract,
        isEnglish: true,
        runner: runner,
        sectionNumber: 7,
        repair: ({required code, required error, required attempt, required sectionNumber}) async {
          repairs.add(error);
          return '# patched\nprint("RMSE: 0.421")\nplt.savefig("x.png")\n';
        },
      );

      expect(repairs.single, contains('NameError'));
      expect(run.executed, isTrue);
      expect(run.healAttempts, 1);
      expect(run.metrics['RMSE'], '0.421');
      expect(run.pngBase64, 'iVBORw0KGgo=');
      expect(run.figureName, 'figure_sec7.png');
    });

    test('self-healing stops after three failed repair rounds', () async {
      final runner = _ScriptedRunner([
        const PythonExecutionResult(ok: false, error: 'SyntaxError: bad input'),
        const PythonExecutionResult(ok: false, error: 'SyntaxError: still bad'),
        const PythonExecutionResult(ok: false, error: 'SyntaxError: worse'),
        const PythonExecutionResult(ok: false, error: 'SyntaxError: hopeless'),
      ]);
      var repairs = 0;
      final run = await engine.execute(
        sectionText: 'Prose only.',
        contract: contract,
        isEnglish: true,
        runner: runner,
        sectionNumber: 8,
        repair: ({required code, required error, required attempt, required sectionNumber}) async {
          repairs++;
          return 'print(attempt: $attempt)';
        },
      );

      expect(repairs, 3);
      expect(run.healAttempts, 3);
      expect(run.executed, isFalse);
      expect(run.lastError, contains('hopeless'));
    });

    test('each section keeps its own figure filename', () {
      expect(ExperimentsEngine.figureNameForSection(7), 'figure_sec7.png');
      expect(ExperimentsEngine.figureNameForSection(8), 'figure_sec8.png');
      expect(ExperimentsEngine.figureNameForSection(9), 'figure_sec9.png');
      expect(
        engine.applyFigureName(
          'plt.savefig("figure1.png")\nplt.savefig("extra.png")',
          'figure_sec7.png',
        ),
        'plt.savefig("figure_sec7.png")\n'
        'plt.savefig("figure_sec7_2.png")',
      );
    });
  });

  group('PDF math glyphs', () {
    test('every relation survives the Unicode conversion', () {
      final out = ResearchText.toUnicodeMath(
        r'y_t = Z_t \alpha_t + \epsilon_t',
      );
      expect(out, contains('α'));
      expect(out, contains('ε'));
      expect(out.contains(r'\epsilon'), isFalse);
      expect(out, isNot(contains('a_t')));

      expect(ResearchText.toUnicodeMath(r'\propto'), '∝');
      expect(ResearchText.toUnicodeMath(r'\mid'), '∣');
      expect(ResearchText.toUnicodeMath(r'\subset'), '⊂');
      expect(ResearchText.toUnicodeMath(r'\subseteq'), '⊆');
      expect(ResearchText.toUnicodeMath(r'\Theta'), 'Θ');
      expect(ResearchText.toUnicodeMath(r'\eta'), 'η');
      expect(ResearchText.toUnicodeMath(r'\hat{R}'), 'R̂');
    });

    test('a command that prefixes another never eats it', () {
      expect(
        ResearchText.toUnicodeMath(r'A \subseteq B \subset C'),
        'A ⊆ B ⊂ C',
      );
    });
  });

  group('Leaked prompt notes', () {
    test('the echoed conflict marker is stripped from prose', () {
      final cleaned = ResearchText.stripLeakedPromptNotes(
        'The two results disagree [1] [2] (Note: this bracketed conflict '
        'marker is retained verbatim in the final output). The synthesis '
        'follows.',
      );
      expect(cleaned, isNot(contains('retained verbatim')));
      expect(cleaned, isNot(contains('Note:')));
      expect(cleaned, contains('The two results disagree'));
    });

    test('ordinary parentheses are preserved', () {
      const text = 'The posterior (see Section 3) is proper.';
      expect(ResearchText.stripLeakedPromptNotes(text), text);
    });
  });

  group('Notation guard whitelist', () {
    test('standard spaces, matrices and English words are not reported', () {
      const enforcer = NotationContractEnforcer();
      final report = enforcer.run(
        text:
            'The matrix R and the set X with KL divergence, the metric I(θ), '
            'T steps and the word this are all standard.',
        symbols: const {'θ': 'latent state'},
      );
      expect(report.undefinedSymbols, isEmpty);
    });

    test('a genuinely undeclared symbol is still reported', () {
      const enforcer = NotationContractEnforcer();
      final report = enforcer.run(
        text: 'The latent field ξ enters the likelihood.',
        symbols: const {'θ': 'latent state'},
      );
      expect(report.undefinedSymbols, contains('ξ'));
    });
  });

  group('Duplicate notation tables', () {
    test('the canonical table survives only in Section 1', () {
      const engine = FoundationsEngine();
      final result = engine.stripDuplicateNotationTables({
        0: '## 1. Foundations\n\n### Canonical Notation and Dimensionality '
            'Contract\n\n| Symbol | Meaning |\n| --- | --- |\n| θ | state |\n',
        1: '## 2. Literature\n\n### Unified Symbol Dictionary\n\n'
            '| Symbol | Meaning |\n| --- | --- |\n| θ | state |\n',
      });
      expect(result.removed, 1);
      expect(
        result.chapters[0],
        contains('Canonical Notation and Dimensionality Contract'),
      );
      expect(result.chapters[1], isNot(contains('Unified Symbol Dictionary')));
    });
  });
}
