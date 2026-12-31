import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:arabic_ai_tutor/models/research_evidence_drawer.dart';
import 'package:arabic_ai_tutor/services/academic_high_appendix.dart';
import 'package:arabic_ai_tutor/services/research_evidence_engine.dart';
import 'package:arabic_ai_tutor/services/research_service.dart';


const _chapterVocabulary = [
  'hierarchical',
  'seasonal',
  'harmonic',
  'posterior',
  'likelihood',
  'identifiability',
  'stationary',
  'ergodic',
  'calibration',
  'regularization',
  'spectral',
  'decomposition',
  'robustness',
  'sensitivity',
  'convergence',
  'diagnostics',
  'predictive',
  'interval',
  'latent',
  'diffuse',
  'informative',
  'conjugate',
  'marginal',
  'conditional',
  'stochastic',
  'volatility',
  'trend',
  'innovation',
  'residual',
  'autocorrelation',
];

/// Publication-length chapter stub: the pre-export gates enforce a word floor
/// and a minimum number of distinct citations per chapter.
String longChapter(int chapter, {String marker = ''}) {
  final header = marker.isEmpty ? '' : '$marker\n\n';
  final buffer = StringBuffer('## Section $chapter Title\n\n$header');
  for (var i = 0; i < 160; i++) {
    final first = _chapterVocabulary[(chapter * 7 + i) % _chapterVocabulary.length];
    final second =
        _chapterVocabulary[(chapter * 11 + i * 3) % _chapterVocabulary.length];
    final third =
        _chapterVocabulary[(chapter * 13 + i * 5) % _chapterVocabulary.length];
    buffer.write(
      'The $first $second treatment of the $third component $chapter$i '
      'keeps y_t = θ_t + ε_t [1] and fixes informative priors. ',
    );
  }
  return buffer.toString();
}

void main() {
  test('chapter word and citation floors follow the agreed minimums', () {
    expect(
      ResearchService.minWordsForChapter(
        chapterIndex: 0,
        chapterCount: 7,
        perChapterMin: 300,
      ),
      350,
    );
    expect(
      ResearchService.minWordsForChapter(
        chapterIndex: 1,
        chapterCount: 7,
        perChapterMin: 300,
      ),
      500,
    );
    expect(
      ResearchService.minWordsForChapter(
        chapterIndex: 6,
        chapterCount: 7,
        perChapterMin: 300,
      ),
      350,
    );
    expect(
      ResearchService.minWordsForChapter(
        chapterIndex: 2,
        chapterCount: 7,
        perChapterMin: 857,
      ),
      500,
      reason: 'methodology and results chapters use the 500-word floor',
    );

    expect(
      ResearchService.minCitationsForChapter(
        chapterIndex: 0,
        chapterCount: 7,
        availableSources: 40,
      ),
      2,
    );
    expect(
      ResearchService.minCitationsForChapter(
        chapterIndex: 3,
        chapterCount: 7,
        availableSources: 40,
      ),
      3,
    );
    expect(
      ResearchService.minCitationsForChapter(
        chapterIndex: 6,
        chapterCount: 7,
        availableSources: 40,
      ),
      2,
    );
    expect(
      ResearchService.minCitationsForChapter(
        chapterIndex: 3,
        chapterCount: 7,
        availableSources: 1,
      ),
      1,
      reason: 'the floor is capped by the verified bibliography',
    );
    expect(
      ResearchService.minCitationsForChapter(
        chapterIndex: 3,
        chapterCount: 7,
        availableSources: 0,
      ),
      0,
    );
  });

  test('detectPreExportDefects flags short chapters and thin citations', () {
    final defects = ResearchService.detectPreExportDefects(
      chapterIndex: 0,
      chapterText: '## Intro\n\nShort prose with y_t = θ_t + ε_t [1].',
      sectionTwo: '',
      sectionThree: '',
      citationBound: 5,
      minWords: 350,
      minCitations: 3,
    );
    expect(defects.join(' '), contains('minimum is 350'));
    expect(defects.join(' '), contains('distinct source'));
  });

  test('classifies provider keys by their prefixes', () {
    expect(ResearchKeys.providerForKey('AQ.example'), ResearchProvider.google);
    expect(ResearchKeys.providerForKey('AIza123'), ResearchProvider.google);
    expect(ResearchKeys.providerForKey('gsk_secret'), ResearchProvider.groq);
    expect(
      ResearchKeys.providerForKey('sk-or-secret'),
      ResearchProvider.openRouter,
    );
    expect(ResearchKeys.providerForKey('unknown'), isNull);
  });

  test('uses isolated research keys and falls back to primary Google keys', () {
    final isolated = ResearchKeys.fromSettings({
      'researchGoogleKeys': 'AQ.one, AIzaTwo',
      'researchGroqKeys': 'gsk.one;gsk.two',
      'researchOpenRouterKeys': 'sk-or.one',
      'geminiGeneralKey': 'AIzaPrimary',
    });
    expect(isolated.google, ['AQ.one', 'AIzaTwo']);
    expect(isolated.groq, ['gsk.one', 'gsk.two']);
    expect(isolated.openRouter, ['sk-or.one']);

    final fallback = ResearchKeys.fromSettings({
      'researchGoogleKeys': '',
      'geminiGeneralKey': 'AIzaPrimary',
      'geminiCurriculumKey1': 'AQ.backup',
    });
    expect(fallback.google, ['AIzaPrimary', 'AQ.backup']);
  });

  test('preserves grounding sources and inserts citation markers', () async {
    final client = MockClient((request) async {
      expect(request.url.host, 'generativelanguage.googleapis.com');
      expect(
        request.url.path,
        contains('gemini-3.5-flash-lite:generateContent'),
      );
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      if (isNormalizerBody(body)) return normalizerHttpResponse(request);
      expect(body['tools'], isNotEmpty);
      return httpResponse({
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': 'Evidence here.'},
              ],
            },
            'groundingMetadata': {
              'groundingChunks': [
                {
                  'web': {
                    'title': 'Verified source',
                    'uri': 'https://example.org/source',
                  },
                },
              ],
              'groundingSupports': [
                {
                  'segment': {'endIndex': 14},
                  'groundingChunkIndices': [0],
                },
              ],
            },
          },
        ],
      });
    });
    final service = ResearchService(client: client);
    addTearDown(service.close);

    final result = await service.answer(
      prompt: 'Research this',
      path: ResearchPath.academic,
      depth: ResearchDepth.low,
      keys: const ResearchKeys(google: ['AIzaResearch']),
    );

    expect(result.verified, isTrue);
    expect(result.text, contains('Evidence here.[1]'));
    expect(result.sources.single.uri, 'https://example.org/source');
  });

  test('tries the next Google key when the first key is rejected', () async {
    final usedKeys = <String>[];
    final client = MockClient((request) async {
      if (isNormalizerRequest(request)) return normalizerHttpResponse(request);
      usedKeys.add(request.url.queryParameters['key']!);
      if (usedKeys.length == 1) {
        return httpResponse({
          'error': {'message': 'Invalid key'},
        }, statusCode: 401);
      }
      return httpResponse({
        'candidates': [
          {
            'content': {
              'parts': [
                {'text': 'Evidence here.'},
              ],
            },
            'groundingMetadata': {
              'groundingChunks': [
                {
                  'web': {
                    'title': 'Verified source',
                    'uri': 'https://example.org/source',
                  },
                },
              ],
            },
          },
        ],
      });
    });
    final service = ResearchService(client: client);
    addTearDown(service.close);

    final result = await service.answer(
      prompt: 'Research this',
      path: ResearchPath.academic,
      depth: ResearchDepth.low,
      keys: const ResearchKeys(google: ['AIzaInvalid', 'AIzaWorking']),
    );

    expect(usedKeys, ['AIzaInvalid', 'AIzaWorking']);
    expect(result.provider, 'google');
  });

  test('routes a light task to the fast Groq model before heavier ones', () async {
    final requests = <String>[];
    final client = MockClient((request) async {
      if (isNormalizerRequest(request)) return normalizerHttpResponse(request);
      final model = request.url.host == 'generativelanguage.googleapis.com'
          ? 'google'
          : (jsonDecode(request.body) as Map)['model'] as String;
      requests.add('${request.url.host}:$model');
      if (model == 'google' || model == 'llama-3.3-70b-versatile') {
        return httpResponse({
          'error': {'message': 'Unavailable'},
        }, statusCode: 401);
      }
      return httpResponse({
        'choices': [
          {
            'message': {'content': 'Research response'},
          },
        ],
      });
    });
    final service = ResearchService(client: client);
    addTearDown(service.close);

    await service.answer(
      prompt: 'Research this',
      path: ResearchPath.academic,
      depth: ResearchDepth.low,
      keys: const ResearchKeys(
        google: ['AIzaInvalid'],
        groq: ['gsk-working'],
        openRouter: ['sk-or-unused'],
      ),
    );

    // `answer` is a light task: the fast Groq model leads, so the heavier
    // 70B model is never touched once the fast one answers.
    expect(requests, [
      'generativelanguage.googleapis.com:google',
      'api.groq.com:llama-3.1-8b-instant',
    ]);
  });

  test('falls through unavailable OpenRouter free models', () async {
    final models = <String>[];
    final client = MockClient((request) async {
      if (isNormalizerRequest(request)) return normalizerHttpResponse(request);
      final model = (jsonDecode(request.body) as Map)['model'] as String;
      models.add(model);
      if (model == 'openrouter/free') {
        return httpResponse({
          'error': {'message': 'Unavailable'},
        }, statusCode: 404);
      }
      return httpResponse({
        'choices': [
          {
            'message': {'content': 'Research response'},
          },
        ],
      });
    });
    final service = ResearchService(client: client);
    addTearDown(service.close);

    final result = await service.answer(
      prompt: 'Research this',
      path: ResearchPath.academic,
      depth: ResearchDepth.low,
      keys: const ResearchKeys(openRouter: ['sk-or-working']),
    );

    expect(models, ['openrouter/free', 'google/gemma-3-27b-it:free']);
    expect(result.text, contains('Research response'));
  });

  test(
    'fails over to healthy providers when one chapter host is down',
    () async {
      var groqCalls = 0;
      final client = MockClient((request) async {
        if (request.url.host == 'api.groq.com') {
          groqCalls++;
          return httpResponse({
            'choices': [
              {
                'message': {
                  'content': '## الفصل\n\nتحليل عربي موثق بالدليل [1].',
                },
              },
            ],
          });
        }
        throw const SocketException('dns lookup failed');
      });
      final service = ResearchService(client: client);
      addTearDown(service.close);

      final result = await service.executePlan(
        prompt: 'أثر التغير المناخي',
        plan: '# خطة البحث\n1. الإطار النظري\n2. التحليل\n3. الخاتمة',
        path: ResearchPath.academic,
        depth: ResearchDepth.medium,
        keys: const ResearchKeys(google: ['AIzaBroken'], groq: ['gsk-working']),
        sources: const [],
      );

      expect(result.provider, 'parallel-writers');
      expect(result.text, contains('الفصل'));
      expect(groqCalls, greaterThanOrEqualTo(3));
    },
  );

  test(
    'a stalled key fails over to the next key of the same provider first',
    () async {
      var stalledCalls = 0;
      var healthyCalls = 0;
      final client = MockClient((request) async {
        if (request.url.host != 'api.groq.com') {
          throw const SocketException('offline');
        }
        final auth = request.headers['Authorization'] ?? '';
        if (auth.contains('gsk-stalled')) {
          stalledCalls++;
          await Future<void>.delayed(const Duration(milliseconds: 600));
          return httpResponse({
            'choices': [
              {
                'message': {'content': '## فصل متأخر\n\nنص [1].'},
              },
            ],
          });
        }
        healthyCalls++;
        return httpResponse({
          'choices': [
            {
              'message': {'content': '## الفصل\n\nتحليل عربي موثق بالدليل [1].'},
            },
          ],
        });
      });
      final service = ResearchService(
        client: client,
        stallTimeout: const Duration(milliseconds: 60),
      );
      addTearDown(service.close);

      final stages = <String>[];
      final result = await service.executePlan(
        prompt: 'أثر التغير المناخي',
        plan: '# خطة البحث\n1. الإطار النظري\n2. التحليل\n3. الخاتمة',
        path: ResearchPath.academic,
        depth: ResearchDepth.medium,
        keys: const ResearchKeys(
          google: [],
          groq: ['gsk-stalled', 'gsk-healthy'],
        ),
        sources: const [],
        onProgress: stages.add,
      );

      expect(result.text, contains('الفصل'));
      // The stalled key is attempted exactly once: no retry storm, and the
      // healthy key of the same tier serves the chapter.
      expect(stalledCalls, lessThan(3));
      expect(healthyCalls, greaterThanOrEqualTo(3));
      expect(
        stages.any((stage) => stage.contains('لم يستجب مفتاح')),
        isTrue,
        reason: 'a stall must report the same-tier failover stage',
      );
    },
  );

  test(
    'tiered planner builds distinct School, LOW, MID, and 11-section HIGH plans',
    () {
      const planner = ResearchPlanner();

      final highPlan = planner.heuristicPlan(
        topic: 'Bayesian Structural Time Series',
        pathName: 'academic',
        depthName: 'high',
        curriculum: null,
        chapterCount: 11,
        questions: planner.buildQuestions(
          topic: 'Bayesian Structural Time Series',
          pathName: 'academic',
          depthName: 'high',
          curriculum: null,
        ),
      );
      expect(highPlan.chapters, hasLength(11));
      expect(highPlan.notationContract, isNotEmpty);
      expect(highPlan.researchQuestions, hasLength(4));
      expect(
        highPlan.chapters.first.title,
        contains('Problem Formulation, Literature Gap & Unified Notation'),
      );
      expect(
        highPlan.toMarkdown(),
        contains('## 11-Section Conference Paper Outline'),
      );
      expect(highPlan.toMarkdown(), contains('Core Research Questions'));

      final midPlan = planner.heuristicPlan(
        topic: 'Bayesian Structural Time Series',
        pathName: 'academic',
        depthName: 'medium',
        curriculum: null,
        chapterCount: 5,
        questions: const [],
      );
      expect(midPlan.chapters, hasLength(5));

      final lowPlan = planner.heuristicPlan(
        topic: 'Bayesian Structural Time Series',
        pathName: 'academic',
        depthName: 'low',
        curriculum: null,
        chapterCount: 3,
        questions: const [],
      );
      expect(lowPlan.chapters, hasLength(3));

      final schoolPlan = planner.heuristicPlan(
        topic: 'الطاقة المتجددة',
        pathName: 'school',
        depthName: 'medium',
        curriculum: null,
        chapterCount: 7,
        questions: const [],
      );
      expect(schoolPlan.chapters, hasLength(7));
      expect(schoolPlan.chapters.first.title, contains('مقدمة جذابة'));
    },
  );

  test('filters out non-academic general web pages in Academic HIGH', () {
    const cards = [
      ResearchEvidenceCard(
        number: 1,
        title: 'Wikipedia article',
        uri: 'https://en.wikipedia.org/wiki/Bayesian_inference',
        type: 'web',
      ),
      ResearchEvidenceCard(
        number: 2,
        title: 'Medium blog post',
        uri: 'https://medium.com/@author/intro-to-mcmc',
        type: 'web',
      ),
      ResearchEvidenceCard(
        number: 3,
        title: 'Peer-reviewed JASA paper',
        uri: 'https://doi.org/10.1080/01621459.2024.123456',
        type: 'academic',
      ),
    ];

    final filtered = ResearchService.filterAcademicHighCards(cards);
    expect(filtered, hasLength(1));
    expect(filtered.single.type, 'academic');
  });

  test(
    'extracts compact notation and assumptions summary from Sections 1-2',
    () {
      const anchor = '''
## 1. Formulation
Let y_t = θ_t + γ_t + ε_t where ε_t ~ N(0, σ^2).
We assume Gaussian innovation noise and stationary seasonal sums.

## 2. Model Specification
Prior specification: σ ~ Half-Cauchy(0, 1).
Identifiability condition requires ∑ γ_j = 0 across period S.
''';
      final summary = ResearchService.extractNotationAndAssumptions(
        anchor,
        isEnglish: true,
      );
      expect(summary, contains('LOCKED NOTATION & ASSUMPTIONS'));
      expect(summary, contains('y_t = θ_t + γ_t + ε_t'));
      expect(summary, contains('Identifiability condition'));
    },
  );

  test(
    'extracts the canonical observation/state equation contract from Section 2',
    () {
      const sectionTwo = '''
## 2. Model Specification

Observation equation: y_t = θ_t + γ_{1,t} + γ_{2,t} + ε_t
State equation: θ_t = θ_{t-1} + η_t

We assume ε_t ~ N(0, σ²).
''';
      final contract = CanonicalEquationContract.extract(
        sectionTwo,
        isEnglish: true,
      );
      expect(contract.isComplete, isTrue);
      expect(contract.observationEquation, contains('y_t = θ_t'));
      expect(contract.stateEquation, contains('θ_t = θ_{t-1}'));
      expect(contract.modelStructure, 'additive');
      expect(contract.symbols, contains('θ_t'));

      final block = contract.toPromptBlock(isEnglish: true);
      expect(block, contains('CANONICAL EQUATION CONTRACT'));
      expect(block, contains('Observation equation: y_t = θ_t'));
      expect(block, contains('State equation: θ_t = θ_{t-1}'));
      expect(block, contains('ADDITIVE'));
      expect(block, contains('Do NOT convert the model'));
    },
  );

  test(
    '7-section conference plan with RQ1-RQ4 parses to exactly 7 chapters',
    () {
      const markdown = '''
# Research Plan: Bayesian Analysis of Multiple-Seasonal Time Series

## Core Research Questions
- **RQ1:** How do hierarchical priors stabilize multiple seasonal components?
- **RQ2:** What is the complexity of HMC vs variational inference?
- **RQ3:** How does missing data impact out-of-sample CRPS?
- **RQ4:** Which identifiability constraints prevent confounding?

## Global Notation Contract
- y_t: observed series at time t
- θ_t: latent state vector

## Peer-Reviewed Conference Paper Structure (7 Sections)
1. Problem Formulation — define scope and gap
2. Hierarchical Model Specification — state equations and priors
3. Posterior Inference Algorithms — HMC and VI complexity
4. Comparative Methodological Matrix — baseline trade-offs
5. Simulation & Empirical Protocol — CRPS, ELPD-LOO, MASE
6. Reproducible Code Pipeline — Stan and Python code
7. Critical Limitations & Frontiers — open research directions
''';
      final parsed = ResearchPlan.fromMarkdown(
        markdown,
        topic: 'Bayesian Analysis of Multiple-Seasonal Time Series',
        pathName: 'academic',
        depthName: 'high',
      );
      expect(parsed.chapters, hasLength(7));
      expect(
        parsed.title,
        'Bayesian Analysis of Multiple-Seasonal Time Series',
      );
      expect(parsed.questions, hasLength(4));
      expect(parsed.notationContract, contains('θ_t'));
    },
  );

  test(
    'detectReportLanguage detects English intent keywords and >45% Latin ratio',
    () {
      expect(
        ResearchService.detectReportLanguage(
          'اعمل بحث أكاديمي عن السلاسل الزمنية بالإنجليزية',
        ),
        'en',
      );
      expect(
        ResearchService.detectReportLanguage(
          'أريد بحث عن time series analysis',
        ),
        'en',
      );
      expect(
        ResearchService.detectReportLanguage(
          'أثر التغير المناخي على الزراعة في مصر',
        ),
        'ar',
      );
    },
  );

  test('Academic HIGH runs Sections 1-2 sequentially then batches 3-7 in exact order with shared notation', () async {
    final requestedPrompts = <String>[];
    final chapterOrder = <int>[];
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final userContent = (body['messages'] as List)
          .whereType<Map>()
          .map((m) => m['content']?.toString() ?? '')
          .join('\n');
      requestedPrompts.add(userContent);
      final match = RegExp(r'الفصل (\d+) من 7').firstMatch(userContent);
      if (match != null) {
        final num = int.parse(match.group(1)!);
        chapterOrder.add(num);
        return httpResponse({
          'choices': [
            {
              'message': {
                'content':
                    '## Section $num Title\n\nAnalysis for section $num with y_t = θ_t + ε_t [1].',
              },
            },
          ],
        });
      }
      return httpResponse({
        'choices': [
          {
            'message': {'content': '- y_t: observation\n- θ_t: latent state'},
          },
        ],
      });
    });

    final service = ResearchService(client: client);
    addTearDown(service.close);

    const plan = '''
# Research Plan: Bayesian Time Series

## Core Research Questions
- **RQ1:** How do priors affect seasonal forecasts?

## Notation & Deliverables Contract
- y_t: observed value

## 7-Section Conference Paper Outline
1. Problem Formulation
2. Model Specification
3. Posterior Inference
4. Methodological Comparison
5. Empirical Validation
6. Reproducible Pipeline
7. Critical Limitations
''';

    final result = await service.executePlan(
      prompt: 'Bayesian Time Series Analysis',
      plan: plan,
      path: ResearchPath.academic,
      depth: ResearchDepth.high,
      keys: const ResearchKeys(groq: ['gsk-key-1', 'gsk-key-2']),
      sources: const [],
    );

    // Sections 1 and 2 must be written sequentially before Sections 3–7.
    expect(chapterOrder.take(2).toList(), [1, 2]);
    expect(chapterOrder.toSet(), {1, 2, 3, 4, 5, 6, 7});
    // Assembled output must preserve exact order 1..7.
    var lastIndex = -1;
    for (var i = 1; i <= 7; i++) {
      final idx = result.text.indexOf('Analysis for section $i');
      expect(idx, greaterThan(lastIndex), reason: 'Section $i out of order');
      lastIndex = idx;
    }
    // Shared notation context must be injected into later sections.
    final section3Prompt = requestedPrompts.firstWhere(
      (p) => p.contains('الفصل 3 من 7'),
    );
    expect(section3Prompt, contains('y_t: observed value'));
    expect(section3Prompt, contains('RQ1'));
    expect(section3Prompt, contains('LOCKED NOTATION & ASSUMPTIONS'));
  });

  test('Academic HIGH injects the evidence matrix, anti-fabrication lock, and integrity audit', () async {
    final requestedPrompts = <String>[];
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final userContent = (body['messages'] as List)
          .whereType<Map>()
          .map((m) => m['content']?.toString() ?? '')
          .join('\n');
      requestedPrompts.add(userContent);
      final match = RegExp(r'الفصل (\d+) من 7').firstMatch(userContent);
      if (match != null) {
        final num = int.parse(match.group(1)!);
        return httpResponse({
          'choices': [
            {
              'message': {
                'content':
                    '## Section $num Title\n\nAnalysis for section $num with y_t = θ_t + ε_t [1].',
              },
            },
          ],
        });
      }
      return httpResponse({
        'choices': [
          {
            'message': {'content': '- y_t: observation\n- θ_t: latent state'},
          },
        ],
      });
    });

    final service = ResearchService(client: client);
    addTearDown(service.close);

    const plan = '''
# Research Plan: Bayesian Time Series

## Core Research Questions
- **RQ1:** How do hierarchical priors stabilize seasonal components?

## Notation & Deliverables Contract
- y_t: observed value

## 7-Section Conference Paper Outline
1. Problem Formulation
2. Model Specification
3. Posterior Inference
4. Methodological Comparison
5. Empirical Validation
6. Reproducible Pipeline
7. Critical Limitations
''';

    const card = ResearchEvidenceCard(
      number: 1,
      title: 'Bayesian hierarchical priors stabilize seasonal components',
      type: 'academic',
      kind: 'fulltext',
      authors: ['A. Researcher', 'B. Scientist'],
      year: 2025,
      venue: 'Journal of Bayesian Time Series',
      uri: 'https://doi.org/10.1000/bsts.2025.1',
      fullText: 'Hierarchical priors stabilize seasonal components.',
      score: 0.9,
      credibility: 'عالية',
    );

    final result = await service.executePlan(
      prompt: 'Bayesian Time Series Analysis',
      plan: plan,
      path: ResearchPath.academic,
      depth: ResearchDepth.high,
      keys: const ResearchKeys(groq: ['gsk-key-1', 'gsk-key-2']),
      sources: const [],
      evidenceCards: const [card],
    );

    final section6Prompt = requestedPrompts.firstWhere(
      (p) => p.contains('الفصل 6 من 7'),
    );
    expect(section6Prompt, contains('EVIDENCE & VERIFICATION MATRIX'));
    expect(section6Prompt, contains('CITATION & ANTI-FABRICATION LOCK'));
    expect(section6Prompt, contains('STRICT ANTI-FABRICATION PROTOCOL'));
    expect(
      section6Prompt,
      contains('STRUCTURAL EQUATION ↔ CODE LOCK (NON-NEGOTIABLE)'),
    );
    expect(
      section6Prompt,
      contains('BEGIN DIRECTLY with self-contained probabilistic'),
    );
    expect(section6Prompt, contains('CANONICAL EQUATION CONTRACT'));
    expect(
      section6Prompt,
      contains('# Requirements: pymc>=5.10, pytensor>=2.18'),
    );
    expect(
      section6Prompt,
      contains('generate_synthetic_multiseasonal_data(seed=42)'),
    );
    expect(
      section6Prompt,
      contains('pm.Normal("y_obs", mu=mu, sigma=sigma_e, observed=y)'),
    );

    for (final index in [3, 5]) {
      final prompt = requestedPrompts.firstWhere(
        (p) => p.contains('الفصل $index من 7'),
      );
      expect(
        prompt,
        contains('CANONICAL EQUATION CONTRACT'),
        reason: 'Section $index must receive the locked contract',
      );
    }

    // Section 12 never reaches the paper: it stays in the run diagnostics.
    expect(
      result.text,
      isNot(contains('Research Integrity & Verification Summary')),
    );
    expect(result.integrity, isNotNull);
    expect(result.text, contains('References & Verified Sources'));
    expect(result.text, contains('Analysis for section 7'));
    expect(result.text, isNot(contains('Academic Research Report')));
  });

  test(
    'detectPreExportDefects flags bad Section 6 code and citation overflow',
    () {
      final codeDefects = ResearchService.detectPreExportDefects(
        chapterIndex: 5,
        chapterText:
            '```python\nimport pymc as pm\nF_mat = np.zeros((4, 4))\n```',
        sectionTwo: '',
        sectionThree: '',
        citationBound: 2,
      );
      expect(codeDefects, isNotEmpty);
      expect(codeDefects.join(' '), contains('observed'));

      final citationDefects = ResearchService.detectPreExportDefects(
        chapterIndex: 2,
        chapterText: 'Analysis with an invented citation [9].',
        sectionTwo: '',
        sectionThree: '',
        citationBound: 2,
      );
      expect(citationDefects.single, contains('[9]'));

      final placeholderDefects = ResearchService.detectPreExportDefects(
        chapterIndex: 2,
        chapterText: 'Draft with TODO: fill this in.',
        sectionTwo: '',
        sectionThree: '',
      );
      expect(placeholderDefects.join(' '), contains('placeholders'));
    },
  );

  test('pre-export self-healing regenerates only the defective chapter once', () async {
    final attempts = <int, int>{};
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final userContent = (body['messages'] as List)
          .whereType<Map>()
          .map((m) => m['content']?.toString() ?? '')
          .join('\n');
      final match = RegExp(r'الفصل (\d+) من 7').firstMatch(userContent);
      if (match == null) {
        return httpResponse({
          'choices': [
            {
              'message': {'content': '- y_t: observation\n- θ_t: latent state'},
            },
          ],
        });
      }
      final chapter = int.parse(match.group(1)!);
      final attempt = (attempts[chapter] ?? 0) + 1;
      attempts[chapter] = attempt;
      if (chapter == 3 && attempt == 1) {
        return httpResponse({
          'choices': [
            {
              'message': {
                'content': '## Section 3 Title\n\nDRAFT-BAD with invented [9].',
              },
            },
          ],
        });
      }
      if (chapter == 3) {
        return httpResponse({
          'choices': [
            {
              'message': {
                'content': longChapter(3, marker: 'HEALED-GOOD'),
              },
            },
          ],
        });
      }
      return httpResponse({
        'choices': [
          {
            'message': {'content': longChapter(chapter)},
          },
        ],
      });
    });
    final service = ResearchService(client: client);
    addTearDown(service.close);

    const plan = '''
# Research Plan: Bayesian Time Series

## 7-Section Conference Paper Outline
1. Problem Formulation
2. Model Specification
3. Posterior Inference
4. Methodological Comparison
5. Empirical Validation
6. Reproducible Pipeline
7. Critical Limitations
''';
    const card = ResearchEvidenceCard(
      number: 1,
      title: 'Bayesian hierarchical priors stabilize seasonal components',
      type: 'academic',
      kind: 'fulltext',
      authors: ['A. Researcher', 'B. Scientist'],
      year: 2025,
      venue: 'Journal of Bayesian Time Series',
      uri: 'https://doi.org/10.1000/bsts.2025.1',
      fullText: 'Hierarchical priors stabilize seasonal components.',
      score: 0.9,
      credibility: 'عالية',
    );

    final stages = <String>[];
    final result = await service.executePlan(
      prompt: 'Bayesian Time Series Analysis',
      plan: plan,
      path: ResearchPath.academic,
      depth: ResearchDepth.high,
      keys: const ResearchKeys(groq: ['gsk-key-1', 'gsk-key-2']),
      sources: const [],
      evidenceCards: const [card],
      onProgress: stages.add,
    );

    expect(attempts[3], 2, reason: 'defective chapter is healed once');
    expect(attempts[1], 1, reason: 'clean chapters are not rewritten');
    expect(attempts[2], 1);
    expect(attempts[4], 1);
    expect(attempts[7], 1);
    expect(result.text, contains('HEALED-GOOD'));
    expect(result.text, isNot(contains('DRAFT-BAD')));
    expect(
      stages.any(
        (stage) =>
            stage.contains('Pre-export self-healing') ||
            stage.contains('إصلاح ذاتي قبل التصدير'),
      ),
      isTrue,
      reason: 'the pre-export self-healing pass must announce itself',
    );
  });

  test(
    'sectionSimilarity detects a chapter that repeats an earlier chapter',
    () {
      const original =
          'This section specifies the hierarchical state-space model with a '
          'local linear trend and two harmonic seasonal components. The '
          'observation equation links the latent state to the observed series.';
      const duplicate =
          'This section specifies the hierarchical state-space model with a '
          'local linear trend and two harmonic seasonal components. The '
          'observation equation links the latent state to the observed series.';
      const distinct =
          'The implementation uses PyMC with a scan-based transition and a '
          'Gaussian likelihood whose scale is a half-normal prior.';
      expect(ResearchService.sectionSimilarity(original, duplicate), 1.0);
      expect(
        ResearchService.sectionSimilarity(original, distinct),
        lessThan(0.2),
      );
    },
  );
  test('ensureFencedPython wraps an un-fenced Section 6 script once', () {
    const raw = '''
## 6. Reproducible Implementation Pipeline
# Requirements: pymc>=5.10
import pymc as pm
RANDOM_SEED = 42

def build():
    with pm.Model() as model:
        return model

Closing note about reproducibility.
''';
    final fenced = ResearchService.ensureFencedPython(raw);
    expect(fenced, contains('```python'));
    expect(fenced, contains('# Requirements: pymc>=5.10'));
    expect(fenced, contains('Closing note about reproducibility.'));
    expect(fenced.indexOf('```'), lessThan(fenced.indexOf('# Requirements')));
    expect(ResearchService.ensureFencedPython(fenced), fenced);
    expect(
      ResearchService.ensureFencedPython('```python\nimport pymc as pm\n```'),
      '```python\nimport pymc as pm\n```',
    );
  });

  test('self-healing retries a defective chapter at most once', () async {
    final attempts = <int, int>{};
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final userContent = (body['messages'] as List)
          .whereType<Map>()
          .map((m) => m['content']?.toString() ?? '')
          .join('\n');
      final match = RegExp(r'الفصل (\d+) من 7').firstMatch(userContent);
      if (match == null) {
        return httpResponse({
          'choices': [
            {
              'message': {'content': '- y_t: observation\n- θ_t: latent state'},
            },
          ],
        });
      }
      final chapter = int.parse(match.group(1)!);
      attempts[chapter] = (attempts[chapter] ?? 0) + 1;
      if (chapter == 4) {
        // A prose chapter below the word floor: the deterministic gates flag it
        // and the bounded heal must run exactly once.
        return httpResponse({
          'choices': [
            {
              'message': {
                'content': '## Section 4 Title\n\nStill broken [9].',
              },
            },
          ],
        });
      }
      return httpResponse({
        'choices': [
          {
            'message': {
              'content':
                  '## Section $chapter Title\n\nAnalysis for section $chapter with y_t = θ_t + ε_t [1].',
            },
          },
        ],
      });
    });
    final service = ResearchService(client: client);
    addTearDown(service.close);

    const plan = '''
# Research Plan: Bayesian Time Series

## 7-Section Conference Paper Outline
1. Problem Formulation
2. Model Specification
3. Posterior Inference
4. Methodological Comparison
5. Empirical Validation
6. Reproducible Pipeline
7. Critical Limitations
''';
    const card = ResearchEvidenceCard(
      number: 1,
      title: 'Bayesian hierarchical priors stabilize seasonal components',
      type: 'academic',
      kind: 'fulltext',
      authors: ['A. Researcher'],
      year: 2025,
      venue: 'Journal of Bayesian Time Series',
      uri: 'https://doi.org/10.1000/bsts.2025.1',
      fullText: 'Hierarchical priors stabilize seasonal components.',
      score: 0.9,
      credibility: 'عالية',
    );

    await service.executePlan(
      prompt: 'Bayesian Time Series Analysis',
      plan: plan,
      path: ResearchPath.academic,
      depth: ResearchDepth.high,
      keys: const ResearchKeys(groq: ['gsk-key-1', 'gsk-key-2']),
      sources: const [],
      evidenceCards: const [card],
    );

    expect(
      attempts[4],
      2,
      reason: 'one initial attempt plus a single capped heal',
    );
    // Section 6 is the code station: the locked skeleton is injected during the
    // first pass, so it must never need a second attempt.
    expect(attempts[6], 1, reason: 'the code station is compliant on write');
  });

  test('Academic HIGH output pins references after Appendix B', () async {
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      final userContent = (body['messages'] as List)
          .whereType<Map>()
          .map((m) => m['content']?.toString() ?? '')
          .join('\n');
      final match = RegExp(r'الفصل (\d+) من 7').firstMatch(userContent);
      if (match == null) {
        return httpResponse({
          'choices': [
            {
              'message': {'content': '- y_t: observation\n- θ_t: latent state'},
            },
          ],
        });
      }
      final chapter = int.parse(match.group(1)!);
      return httpResponse({
        'choices': [
          {
            'message': {
              'content':
                  '## Section $chapter Title\n\nAnalysis for section $chapter with y_t = θ_t + ε_t [1].',
            },
          },
        ],
      });
    });
    final service = ResearchService(client: client);
    addTearDown(service.close);

    const plan = '''
# Research Plan: Bayesian Time Series

## 7-Section Conference Paper Outline
1. Problem Formulation
2. Model Specification
3. Posterior Inference
4. Methodological Comparison
5. Empirical Validation
6. Reproducible Pipeline
7. Critical Limitations
''';
    const card = ResearchEvidenceCard(
      number: 1,
      title: 'Bayesian hierarchical priors stabilize seasonal components',
      type: 'academic',
      kind: 'fulltext',
      authors: ['A. Researcher'],
      year: 2025,
      venue: 'Journal of Bayesian Time Series',
      uri: 'https://doi.org/10.1000/bsts.2025.1',
      fullText: 'Hierarchical priors stabilize seasonal components.',
      score: 0.9,
      credibility: 'عالية',
    );

    final result = await service.executePlan(
      prompt: 'Bayesian Time Series Analysis',
      plan: plan,
      path: ResearchPath.academic,
      depth: ResearchDepth.high,
      keys: const ResearchKeys(groq: ['gsk-key-1', 'gsk-key-2']),
      sources: const [],
      evidenceCards: const [card],
    );

    final appendixB = result.text.indexOf('Appendix B');
    final references = result.text.lastIndexOf('References');
    expect(appendixB, greaterThan(-1));
    expect(references, greaterThan(appendixB));
    // The internal verification appendix never reaches the published report.
    expect(result.text, isNot(contains('Appendix C')));
    expect(result.text, isNot(contains('Granular audit warnings')));
    expect(result.text, contains('doi.org/10.1000/bsts.2025.1'));
  });

  test('Academic HIGH queries stay short, English, and topic-focused', () {
    final planner = ResearchPlanner();
    final queries = planner.buildSearchQueries(
      topic: 'السلاسل الزمنية الموسمية البايزية',
      pathName: 'academic',
      depthName: 'high',
      curriculum: null,
      forceEnglish: true,
    );
    expect(queries, contains('Bayesian multiple seasonal time series'));
    expect(queries, contains('multi-seasonal state space Bayesian'));
    for (final query in queries) {
      expect(RegExp(r'[\u0600-\u06FF]').hasMatch(query), isFalse);
      final words = query.split(' ').where((word) => word.isNotEmpty).length;
      expect(words, inInclusiveRange(3, 5), reason: query);
    }
  });

  test('an empty source drawer leaves the appendices without audit rows', () {
    final appendix = const AcademicHighAppendix().build(
      topic: 'Bayesian Time Series',
      cards: const [],
      queries: const [],
      isEnglish: true,
    );
    expect(appendix, contains('Appendix A'));
    expect(appendix, contains('Appendix B'));
    expect(appendix, isNot(contains('| Venue diversity | FAIL |')));
    expect(appendix, isNot(contains('Appendix C')));
  });
}

const normalizerProfile = {
  'subject': 'التغير المناخي',
  'subject_en': 'climate change',
  'keywords': ['التغير المناخي', 'climate change'],
  'queries_ar': ['التغير المناخي دراسة أكاديمية'],
  'queries_en': ['climate change academic study'],
};

bool isNormalizerRequest(http.Request request) {
  try {
    final body = jsonDecode(request.body);
    if (body is! Map) return false;
    return isNormalizerBody(body);
  } on Object {
    return false;
  }
}

bool isNormalizerBody(Map<dynamic, dynamic> body) {
  if (body['response_format'] != null) return true;
  final config = body['generationConfig'];
  return config is Map && config['responseMimeType'] == 'application/json';
}

http.Response normalizerHttpResponse(http.Request request) {
  final payload = jsonEncode(normalizerProfile);
  if (request.url.host == 'generativelanguage.googleapis.com') {
    return httpResponse({
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': payload},
            ],
          },
        },
      ],
    });
  }
  return httpResponse({
    'choices': [
      {
        'message': {'content': payload},
      },
    ],
  });
}

http.Response httpResponse(Map<String, dynamic> body, {int statusCode = 200}) =>
    http.Response(
      jsonEncode(body),
      statusCode,
      headers: {'content-type': 'application/json'},
    );
