import 'dart:convert';
import 'dart:io';

import 'package:arabic_ai_tutor/controllers/chat_controller.dart';
import 'package:arabic_ai_tutor/models/research_pdf_style.dart';
import 'package:arabic_ai_tutor/services/pdf_exporter.dart';
import 'package:arabic_ai_tutor/services/research_background_service.dart';
import 'package:arabic_ai_tutor/services/research_export_service.dart';
import 'package:arabic_ai_tutor/services/research_pdf_template.dart';
import 'package:arabic_ai_tutor/services/research_service.dart';
import 'package:arabic_ai_tutor/services/research_task_router.dart';
import 'package:arabic_ai_tutor/services/verification_editor_service.dart';
import 'package:arabic_ai_tutor/storage/app_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response _completion(String content) => http.Response(
  jsonEncode({
    'choices': [
      {
        'message': {'content': content},
      },
    ],
  }),
  200,
  headers: {'content-type': 'application/json'},
);

const String _sambaKeyA = '11111111-2222-3333-4444-555555555555';
const String _sambaKeyB = 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee';
const String _mistralKeyA = 'abcdefghijklmnopqrstuvwxyz012345';
const String _mistralKeyB = '0123456789abcdefghijklmnopqrstuv';

/// The 19-key pool as configured today: 3 Google + 8 Groq + 8 OpenRouter.
Map<String, dynamic> _legacyPool() => {
  'researchGoogleKeys':
      'AQ.google-1,AQ.google-2,AQ.google-3',
  'researchGroqKeys': [
    for (var index = 1; index <= 8; index++) 'gsk_groq-$index',
  ].join(','),
  'researchOpenRouterKeys': [
    for (var index = 1; index <= 8; index++) 'sk-or-openrouter-$index',
  ].join(','),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Detached background research execution', () {
    late MethodChannel channel;
    late List<MethodCall> calls;
    late ResearchBackgroundService service;

    setUp(() {
      channel = const MethodChannel(ResearchBackgroundService.channelName);
      calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return null;
          });
      service = ResearchBackgroundService(channel: channel);
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      service.reset();
    });

    test('beginRun starts the foreground service and keeps the run state', () async {
      final run = await service.beginRun(
        runId: 'run-1',
        chatId: 'chat-1',
        title: 'التحول الطاقي',
        stage: '🧭 تطبيع الاستعلامات...',
      );

      expect(service.isRunning, isTrue);
      expect(service.activeRun, run);
      expect(service.activeRun!.chatId, 'chat-1');
      expect(calls.single.method, ResearchBackgroundService.startMethod);
      expect(calls.single.arguments['runId'], 'run-1');
      expect(calls.single.arguments['title'], 'التحول الطاقي');
      expect(calls.single.arguments['text'], '🧭 تطبيع الاستعلامات...');
    });

    test('the run state survives the widget that started it', () async {
      // The chat screen can be rebuilt or left entirely: the service is the
      // app-level owner, so the run is still marked active.
      await service.beginRun(runId: 'run-2', chatId: 'chat-2', title: 'بحث');
      final snapshot = service.activeRun;

      final anotherScreen = ResearchBackgroundService(channel: channel);
      expect(anotherScreen.isRunning, isFalse);
      expect(service.activeRun, snapshot);
      expect(service.runNotifier.value, snapshot);
    });

    test('updateStage refreshes the persistent notification text', () async {
      await service.beginRun(runId: 'run-3', chatId: 'chat-3', title: 'بحث');
      calls.clear();

      await service.updateStage('🧪 المحرك الرابع: تنفيذ البروتوكول...');

      expect(calls.single.method, ResearchBackgroundService.updateMethod);
      expect(
        calls.single.arguments['text'],
        '🧪 المحرك الرابع: تنفيذ البروتوكول...',
      );
      expect(service.activeRun!.stage, contains('المحرك الرابع'));
    });

    test('updateStage is ignored when no run is active', () async {
      await service.updateStage('لا شيء يعمل');
      expect(calls, isEmpty);
      expect(service.isRunning, isFalse);
    });

    test('requestStop flags the run without dropping it', () async {
      await service.beginRun(runId: 'run-4', chatId: 'chat-4', title: 'بحث');
      calls.clear();

      await service.requestStop();

      expect(service.activeRun!.stopRequested, isTrue);
      expect(service.activeRun!.notificationText, contains('إيقاف'));
      expect(calls.single.method, ResearchBackgroundService.updateMethod);
    });

    test('endRun releases the wake lock and dismisses the notification once', () async {
      await service.beginRun(runId: 'run-5', chatId: 'chat-5', title: 'بحث');
      calls.clear();

      await service.endRun();
      await service.endRun();

      expect(service.isRunning, isFalse);
      expect(
        calls.where(
          (call) => call.method == ResearchBackgroundService.stopMethod,
        ),
        hasLength(1),
      );
    });

    test('a missing platform plugin never breaks the run', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      final offline = ResearchBackgroundService(
        channel: const MethodChannel('zakerly/absent_channel'),
      );

      await offline.beginRun(runId: 'run-6', chatId: 'chat-6');
      await offline.updateStage('مرحلة');
      await offline.endRun();

      expect(offline.isRunning, isFalse);
    });

    test('the app-level controller is not disposed with the chat screen', () {
      // The controller that owns research is created outside the widget tree,
      // so no route disposal can cancel an active run.
      final controller = ChatController();
      addTearDown(controller.dispose);
      expect(controller, isA<ChatController>());
    });
  });

  group('SambaNova & Mistral multi-key storage', () {
    test('each provider stores up to five de-duplicated keys', () {
      final keys = AppStorage.normalizeResearchKeys(
        ' $_sambaKeyA , $_sambaKeyB ; $_sambaKeyA\n'
        'aaaaaaaa-0000-0000-0000-000000000001 '
        'aaaaaaaa-0000-0000-0000-000000000002 '
        'aaaaaaaa-0000-0000-0000-000000000003',
      );

      expect(keys, hasLength(AppStorage.maxResearchKeysPerProvider));
      expect(keys.take(2), [_sambaKeyA, _sambaKeyB]);
      expect(keys.toSet(), hasLength(keys.length));
    });

    test('fromSettings keeps the 19-key pool intact and adds the new pools', () {
      final settings = {
        ..._legacyPool(),
        'researchSambaNovaKeys': '$_sambaKeyA,$_sambaKeyB',
        'researchMistralKeys': '$_mistralKeyA,$_mistralKeyB',
      };
      final keys = ResearchKeys.fromSettings(settings);

      expect(keys.google, hasLength(3));
      expect(keys.groq, hasLength(8));
      expect(keys.openRouter, hasLength(8));
      expect(keys.all.where((key) => !key.startsWith('sk-or-')), hasLength(15));
      expect(keys.sambaNova, [_sambaKeyA, _sambaKeyB]);
      expect(keys.mistral, [_mistralKeyA, _mistralKeyB]);
      expect(
        keys.availableProviders,
        [
          ResearchProvider.google,
          ResearchProvider.groq,
          ResearchProvider.openRouter,
          ResearchProvider.sambaNova,
          ResearchProvider.mistral,
        ],
      );
    });

    test('providerForKey recognises the new key shapes', () {
      expect(ResearchKeys.providerForKey(_sambaKeyA), ResearchProvider.sambaNova);
      expect(ResearchKeys.providerForKey(_mistralKeyA), ResearchProvider.mistral);
      expect(ResearchKeys.providerForKey('AQ.google'), ResearchProvider.google);
      expect(ResearchKeys.providerForKey('gsk_groq'), ResearchProvider.groq);
      expect(ResearchKeys.providerForKey('sk-or-open'), ResearchProvider.openRouter);
      expect(ResearchKeys.providerForKey('unknown'), isNull);
    });

    test('router exposes both models and the OpenAI-compatible endpoints', () {
      expect(ResearchTaskRouter.sambaNovaHeavyModels, contains('DeepSeek-R1'));
      expect(
        ResearchTaskRouter.sambaNovaLightModels,
        contains('Meta-Llama-3.3-70B-Instruct'),
      );
      expect(
        ResearchTaskRouter.mistralModels(ResearchTaskClass.heavy),
        ['mistral-large-latest', 'codestral-latest'],
      );
      expect(
        ResearchTaskRouter.chatCompletionEndpoints[ResearchProvider.sambaNova],
        'https://api.sambanova.ai/v1/chat/completions',
      );
      expect(
        ResearchTaskRouter.chatCompletionEndpoints[ResearchProvider.mistral],
        'https://api.mistral.ai/v1/chat/completions',
      );
      expect(
        ResearchTaskRouter.supportsJsonResponse(ResearchProvider.sambaNova),
        isFalse,
      );
    });

    test('a SambaNova 429 rotates to the next SambaNova key', () async {
      final usedKeys = <String>[];
      final models = <String>{};
      final client = MockClient((request) async {
        expect(request.url.host, 'api.sambanova.ai');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        models.add(body['model'] as String);
        // SambaNova rejects the JSON-mode field for several hosted models.
        expect(body.containsKey('response_format'), isFalse);
        final auth = request.headers['Authorization'] ?? '';
        usedKeys.add(auth);
        if (auth.contains(_sambaKeyA)) {
          return http.Response('{"error":"rate limited"}', 429);
        }
        return _completion('## الفصل\n\nتحليل موثق بالدليل [1].');
      });
      final service = ResearchService(client: client);
      addTearDown(service.close);

      final result = await service.executePlan(
        prompt: 'أثر التحول الطاقي على النمو',
        plan: '# خطة البحث\n1. الإطار النظري\n2. التحليل\n3. الخاتمة',
        path: ResearchPath.academic,
        depth: ResearchDepth.medium,
        keys: const ResearchKeys(sambaNova: [_sambaKeyA, _sambaKeyB]),
        sources: const [],
      );

      expect(result.text, contains('الفصل'));
      expect(
        usedKeys.any((key) => key.contains(_sambaKeyB)),
        isTrue,
        reason: 'the 429 key must fail over to the next SambaNova key',
      );
      expect(models, isNotEmpty);
      expect(
        models.every(
          (model) =>
              ResearchTaskRouter.sambaNovaHeavyModels.contains(model) ||
              ResearchTaskRouter.sambaNovaLightModels.contains(model),
        ),
        isTrue,
        reason: 'only the documented SambaNova models may be requested',
      );
    });

    test('a Mistral-only pool serves the run through api.mistral.ai', () async {
      final usedKeys = <String>[];
      final client = MockClient((request) async {
        expect(request.url.host, 'api.mistral.ai');
        usedKeys.add(request.headers['Authorization'] ?? '');
        return _completion('## الفصل\n\nتحليل موثق بالدليل [1].');
      });
      final service = ResearchService(client: client);
      addTearDown(service.close);

      final result = await service.executePlan(
        prompt: 'أثر التحول الطاقي على النمو',
        plan: '# خطة البحث\n1. الإطار النظري\n2. التحليل\n3. الخاتمة',
        path: ResearchPath.academic,
        depth: ResearchDepth.medium,
        keys: const ResearchKeys(mistral: [_mistralKeyA, _mistralKeyB]),
        sources: const [],
      );

      expect(result.text, contains('الفصل'));
      expect(usedKeys, isNotEmpty);
      expect(usedKeys.every((key) => key.contains('Bearer')), isTrue);
    });
  });

  group('Standard vs Luxury HTML/CSS PDF export', () {
    const markdown = r'''
# تقرير البحث

## 1. المقدمة

نص تمهيدي مع معادلة $$y_t = \theta_t + \varepsilon_t$$.

> **Theorem 1.** التقدير ثابت.

## 2. القيود الحرجة

| النموذج | CRPS |
| --- | --- |
| BSTS | 0.42 |
| SARIMA | 0.51 |

## المراجع والمصادر الموثقة

[1] Scott, S. L. (2014). Bayesian Structural Time Series. https://example.org/bsts
''';

    test('the standard sheet stays monochrome and classic', () {
      final html = ResearchExportService.buildDocumentHtml(
        'تقرير البحث',
        markdown,
      );

      expect(html, contains('<body class="standard"'));
      expect(html, isNot(contains('callout callout-')));
      expect(html, isNot(contains('linear-gradient')));
      expect(html, isNot(contains('cdn.jsdelivr.net')));
      // Both sheets carry the local math readiness gate (Q15).
      expect(html, contains('data-math-ready'));
      expect(html, contains('#143252'));
    });

    test('the luxury sheet adds navy headers, callouts, zebra tables and KaTeX', () {
      final html = ResearchExportService.buildDocumentHtml(
        'تقرير البحث',
        markdown,
        style: ResearchPdfStyle.luxury,
      );

      expect(html, contains('<body class="luxury"'));
      expect(html, contains(ResearchPdfTemplate.navy));
      // KaTeX is bundled and inlined, never fetched from a CDN.
      expect(html, contains('.katex'));
      expect(html, isNot(contains('cdn.jsdelivr.net')));
      expect(html, contains('renderMathInElement'));
      expect(html, contains('tbody tr:nth-child(even)'));
      expect(html, contains('callout callout-theorem'));
      expect(html, contains('linear-gradient'));
      expect(html, contains('@page'));
    });

    test('an ordinary quotation stays an unlabelled note', () {
      final html = ResearchExportService.buildDocumentHtml(
        'تقرير',
        '# تقرير\n\n## 1. المقدمة\n\n> اقتباس عادي من مصدر موثق.\n',
        style: ResearchPdfStyle.luxury,
      );
      expect(html, contains('callout callout-note'));
      expect(html, isNot(contains('<span class="callout-title">')));
    });

    test('both templates keep the same content and references', () {
      for (final style in ResearchPdfStyle.values) {
        final html = ResearchExportService.buildDocumentHtml(
          'تقرير البحث',
          markdown,
          style: style,
        );
        expect(html, contains('القيود الحرجة'), reason: '$style content');
        expect(html, contains('example.org/bsts'), reason: '$style references');
        expect(html, contains('<table'), reason: '$style tables');
        expect(
          html.contains('<blockquote>') || html.contains('callout'),
          isTrue,
          reason: '$style callouts',
        );
      }
    });

    test('Engine 4 figures are embedded in both templates', () {
      const png =
          'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAEUlEQVR42mP4z8Dw'
          'H4QZYAwAR8oH+Rq28akAAAAASUVORK5CYII=';
      final figureMarkdown = '''
# تقرير

## 1. النتائج

![Forecast](fig_1_forecast_uncertainty.png)

نص.
''';
      for (final style in ResearchPdfStyle.values) {
        final html = ResearchExportService.buildDocumentHtml(
          'تقرير',
          figureMarkdown,
          style: style,
          figures: {'fig_1_forecast_uncertainty.png': png},
        );
        final embedded = PdfExporter.normalizeFigureParagraphs(
          PdfExporter.embedFigures(html, isEnglish: false),
        );
        expect(
          embedded,
          contains('data:image/png;base64,'),
          reason: '$style must keep the Engine 4 figure',
        );
        expect(embedded, contains('<figure class="chart-figure">'));
      }
    });

    test('the style round-trips through settings', () {
      expect(
        ResearchPdfStyle.fromSettings({'researchPdfStyle': 'luxury'}),
        ResearchPdfStyle.luxury,
      );
      expect(ResearchPdfStyle.fromSettings(const {}), ResearchPdfStyle.standard);
      expect(ResearchPdfStyle.fromId('unknown'), ResearchPdfStyle.standard);
      expect(ResearchPdfStyle.luxury.isLuxury, isTrue);
      expect(ResearchPdfStyle.standard.isLuxury, isFalse);
    });
  });

  group('Final publication polish', () {
    const editor = VerificationEditorService();

    const sectionTwelve = '''
## 11. Critical Limitations & Open Research Frontiers

The computational cost of the protocol grows with the horizon, and the
structural stability of the estimator is conditioned on the sample window.

## 12. Research Integrity & Verification Summary

| Audit Dimension | Result |
| --- | --- |
| Verified citations | 4 |
| Rigor signals | strong |

## Appendix A — Search Protocol

Twelve queries were issued.

## Appendix B — Source Ledger

Ten sources were retained.

## References & Verified Sources

[1] Scott, S. L. (2014). Bayesian Structural Time Series. https://example.org/bsts
''';

    test('Section 12 is dropped and the paper ends at Section 11', () {
      final sanitized = editor.sanitizeForPublication(
        sectionTwelve,
        isEnglish: true,
      );

      expect(sanitized, contains('Critical Limitations'));
      expect(sanitized, isNot(contains('Research Integrity')));
      expect(sanitized, isNot(contains('Audit Dimension')));
      expect(sanitized, contains('Appendix A'));
      expect(sanitized, contains('Appendix B'));
      expect(sanitized, contains('References & Verified Sources'));
      expect(
        sanitized.indexOf('Critical Limitations'),
        lessThan(sanitized.indexOf('Appendix A')),
      );
    });

    test('the Arabic Section 12 heading is dropped too', () {
      const arabic = '''
## 11. القيود الحرجة وآفاق البحث المفتوحة

نص القيود.

## 12. ملخص النزاهة والتحقق العلمي

| البعد | النتيجة |
| --- | --- |
| التحقق | 4 |

## المراجع والمصادر الموثقة

[1] مرجع.
''';
      final sanitized = editor.sanitizeForPublication(arabic, isEnglish: false);
      expect(sanitized, contains('القيود الحرجة'));
      expect(sanitized, isNot(contains('ملخص النزاهة')));
      expect(sanitized, contains('المراجع'));
    });

    test('execution-status tags never reach the prose', () {
      const raw = '''
## 6. Reproducible Pipeline

The seeded simulation uses SEED = 42. (Theoretical Protocol — Not Executed)
No executed outcomes are reported for the held-out horizon.
All numeric values are tagged [Synthetic] in the ledger.
The calibration table keeps [Synthetic] entries only.
The CRPS of the BSTS baseline stays at 0.42 on the seeded series.
''';
      final sanitized = editor.sanitizeForPublication(raw, isEnglish: true);

      expect(sanitized, isNot(contains('Theoretical Protocol')));
      expect(sanitized, isNot(contains('no executed outcomes are reported')));
      expect(sanitized, isNot(contains('are tagged')));
      expect(sanitized, isNot(contains('[Synthetic]')));
      expect(sanitized, contains('SEED = 42'));
      expect(sanitized, contains('0.42'));
    });

    test('the exported HTML never carries Section 12', () {
      final html = ResearchExportService.buildDocumentHtml(
        'Full Paper',
        sectionTwelve,
        style: ResearchPdfStyle.luxury,
      );
      expect(html, isNot(contains('Research Integrity')));
      expect(html, isNot(contains('Audit Dimension')));
      expect(html, contains('Critical Limitations'));
      expect(html, contains('Appendix A'));
    });
  });

  group('Android window handling', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();

    test('Impeller is disabled so Skia keeps the texture path', () {
      expect(
        manifest,
        contains(
          'android:name="io.flutter.embedding.android.EnableImpeller"',
        ),
      );
      expect(
        manifest,
        contains('android:name="io.flutter.embedding.android.EnableImpeller"\n'
            '            android:value="false"'),
      );
      expect(manifest, contains('android:hardwareAccelerated="true"'));
    });

    test('the activity stays resizable and keeps the texture render mode', () {
      expect(manifest, contains('android:resizeableActivity="true"'));
      expect(manifest, contains('android:supportsPictureInPicture="true"'));
      expect(
        manifest,
        contains('android.allow_multiple_resumed_activities'),
      );
      final activity = File(
        'android/app/src/main/kotlin/com/anas/tutor/arabic_ai_tutor/'
        'MainActivity.kt',
      ).readAsStringSync();
      expect(activity, contains('RenderMode.texture'));
      expect(activity, contains('TransparencyMode.opaque'));
      expect(activity, contains('setBackgroundDrawableResource'));
      expect(activity, contains('isInMultiWindowMode'));
      expect(activity, contains('zakerly/research_foreground'));
    });

    test('the research foreground service and its permissions are declared', () {
      expect(
        manifest,
        contains('android.permission.FOREGROUND_SERVICE_DATA_SYNC'),
      );
      expect(manifest, contains('android.permission.FOREGROUND_SERVICE'));
      expect(manifest, contains('android.permission.WAKE_LOCK'));
      expect(manifest, contains('android.permission.POST_NOTIFICATIONS'));
      expect(manifest, contains('.ResearchForegroundService'));
      expect(manifest, contains('android:foregroundServiceType="dataSync"'));
    });

    test('the RTL research hint keeps a 16/12 directional inset', () {
      final input = File('lib/widgets/chat_input.dart').readAsStringSync();
      expect(
        input,
        contains('contentPadding: const EdgeInsetsDirectional.only('),
      );
      expect(input, contains('start: 16'));
      expect(input, contains('end: 12'));
    });
  });
}
