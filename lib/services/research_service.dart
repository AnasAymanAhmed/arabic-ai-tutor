import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/chat_attachment.dart';
import '../models/research_evidence_drawer.dart';
import '../storage/app_storage.dart';
import 'research_search_providers.dart';

enum ResearchProvider { google, groq, openRouter }

enum ResearchPath { school, academic }

enum ResearchDepth { low, medium, high }

class ResearchKeys {
  final List<String> google;
  final List<String> groq;
  final List<String> openRouter;
  final List<String> tavily;

  const ResearchKeys({
    this.google = const [],
    this.groq = const [],
    this.openRouter = const [],
    this.tavily = const [],
  });

  factory ResearchKeys.fromSettings(Map<String, dynamic> settings) {
    List<String> split(Object? value) => (value?.toString() ?? '')
        .split(RegExp(r'[\s,;]+'))
        .map((key) => key.trim())
        .where((key) => key.isNotEmpty)
        .toSet()
        .toList(growable: false);

    final configuredKeys = [
      ...split(settings['researchGoogleKeys']),
      ...split(settings['researchGroqKeys']),
      ...split(settings['researchOpenRouterKeys']),
    ];
    final researchGoogle = configuredKeys
        .where((key) => providerForKey(key) == ResearchProvider.google)
        .toList(growable: false);
    final basicGoogle = split([
      AppStorage.resolveGeminiKey(settings['geminiGeneralKey']),
      settings['geminiCurriculumKey1'],
      settings['geminiCurriculumKey2'],
    ].join(',')).where((key) => providerForKey(key) == ResearchProvider.google);
    return ResearchKeys(
      google: researchGoogle.isNotEmpty
          ? researchGoogle
          : basicGoogle.toList(growable: false),
      groq: configuredKeys
          .where((key) => providerForKey(key) == ResearchProvider.groq)
          .toList(growable: false),
      openRouter: configuredKeys
          .where((key) => providerForKey(key) == ResearchProvider.openRouter)
          .toList(growable: false),
      tavily: split(settings['researchTavilyKeys'])
          .where((key) => key.startsWith('tvly-'))
          .toList(growable: false),
    );
  }

  static ResearchProvider? providerForKey(String key) {
    if (key.startsWith('AQ.') || key.startsWith('AIza')) {
      return ResearchProvider.google;
    }
    if (key.startsWith('gsk_')) return ResearchProvider.groq;
    if (key.startsWith('sk-or-')) return ResearchProvider.openRouter;
    return null;
  }

  List<String> get textProviderKeys => [...groq, ...openRouter];
}

class ResearchSource {
  final String title;
  final String? uri;
  final String? snippet;
  final String type;
  final String? fileName;
  final int? page;
  final List<String> authors;
  final int? year;

  const ResearchSource({
    required this.title,
    this.uri,
    this.snippet,
    this.type = 'web',
    this.fileName,
    this.page,
    this.authors = const [],
    this.year,
  });

  Map<String, dynamic> toJson() => {
        'title': title,
        if (uri != null) 'uri': uri,
        if (snippet != null) 'snippet': snippet,
        'type': type,
        if (fileName != null) 'fileName': fileName,
        if (page != null) 'page': page,
        if (authors.isNotEmpty) 'authors': authors,
        if (year != null) 'year': year,
      };

  factory ResearchSource.fromJson(Map value) => ResearchSource(
        title: value['title'] as String? ?? 'مصدر',
        uri: value['uri'] as String?,
        snippet: value['snippet'] as String?,
        type: value['type'] as String? ?? 'web',
        fileName: value['fileName'] as String?,
        page: value['page'] as int?,
        authors: (value['authors'] as List?)?.whereType<String>().toList() ??
            const [],
        year: value['year'] as int?,
      );
}

class ResearchResult {
  final String text;
  final List<ResearchSource> sources;
  final bool verified;
  final String? provider;
  final String? evidence;

  const ResearchResult({
    required this.text,
    this.sources = const [],
    this.verified = false,
    this.provider,
    this.evidence,
  });

  Map<String, dynamic> toMetadata() => {
        'researchVerified': verified,
        'researchSources': sources.map((source) => source.toJson()).toList(),
        if (provider != null) 'researchProvider': provider,
        if (evidence != null) 'researchEvidence': evidence,
      };
}

class ResearchService {
  ResearchService({http.Client? client}) : _client = client ?? http.Client() {
    _searchProviders = ResearchSearchProviders(client: _client);
  }

  static const _googleModel = 'gemini-3.5-flash-lite';
  static const _groqModels = [
    'llama-3.3-70b-versatile',
    'llama-3.1-8b-instant',
  ];
  static const _openRouterModels = [
    'openrouter/free',
    'google/gemma-3-27b-it:free',
    'meta-llama/llama-3.3-70b-instruct:free',
    'deepseek/deepseek-r1:free',
  ];

  final http.Client _client;
  late final ResearchSearchProviders _searchProviders;

  void close() {
    _client.close();
    _searchProviders.close();
  }

  Future<ResearchResult> answer({
    required String prompt,
    required ResearchPath path,
    required ResearchDepth depth,
    required ResearchKeys keys,
    List<ChatAttachment> attachments = const [],
    void Function(String stage)? onProgress,
  }) async {
    final pathLabel = path == ResearchPath.school
        ? 'بحث مدرسي أو عرض تقديمي'
        : 'بحث أكاديمي معمّق';
    final depthLabel = depth.name;
    final sources = _fileSources(attachments);
    onProgress?.call('جاري البحث في المصادر الرسمية والأكاديمية...');
    final searchResults = await _searchProviders.search(
      query: prompt,
      tavilyKeys: keys.tavily,
      googleKeys: keys.google,
    );
    if (searchResults.sources.isEmpty && searchResults.errors.isNotEmpty) {
      throw StateError(
        'تعذر الوصول إلى مزودي البحث: ${searchResults.errors.join('؛ ')}',
      );
    }
    final liveSources = _sourcesFromEvidence(searchResults.sources);
    final request = [
      if (depth != ResearchDepth.low)
        'أنشئ خطة فقط من 3 إلى 5 محاور ولا تكتب البحث النهائي.',
      'المسار: $pathLabel. مستوى العمق: $depthLabel.',
      _formattingRules(path),
      if (sources.isNotEmpty) _fileSourceInstructions(sources),
      if (searchResults.evidence.isNotEmpty)
        'أدلة البحث الحي:\n${searchResults.evidence}',
      if (liveSources.isNotEmpty)
        'المصادر الحقيقية:\n${_sourceContext(liveSources)}',
      'طلب المستخدم:\n$prompt',
    ].join('\n\n');

    if (attachments.any((attachment) => attachment.isImage)) {
      onProgress?.call('جاري تحليل الصور والملفات عبر Google...');
      if (keys.google.isEmpty) {
        throw StateError(
          'تحليل الصور وملفات PDF المصورة يتطلب مفتاح Google. أضف مفتاحًا في إعدادات وضع البحوث أو مفاتيح Google الأساسية.',
        );
      }
      Object? googleError;
      final result = await _googleGenerateWithFallback(
        keys.google,
        request,
        attachments: attachments.where((a) => a.isImage).toList(),
        useSearch: true,
        onError: (error) => googleError = error,
      );
      if (result == null) {
        throw StateError(
          'تعذر تحليل الصور باستخدام مفاتيح Google المتاحة: $googleError',
        );
      }
      final combined = _withFileSources(result, [...liveSources, ...sources]);
      return ResearchResult(
        text: combined.text,
        sources: combined.sources,
        verified: combined.verified,
        provider: combined.provider,
        evidence: searchResults.evidence,
      );
    }

    onProgress?.call('جاري جمع المصادر وصياغة الرد...');
    return _answerOnce(
      request,
      keys,
      fileSources: [...liveSources, ...sources],
      evidence: searchResults.evidence,
    );
  }

  Future<ResearchResult> createPlan({
    required String prompt,
    required ResearchPath path,
    required ResearchDepth depth,
    required ResearchKeys keys,
    List<ChatAttachment> attachments = const [],
    void Function(String stage)? onProgress,
  }) async {
    final fileSources = _fileSources(attachments);
    onProgress?.call('جاري البحث في المصادر الرسمية والأكاديمية...');
    final evidenceResult = await _searchProviders.search(
      query: prompt,
      tavilyKeys: keys.tavily,
      googleKeys: keys.google,
    );
    if (evidenceResult.sources.isEmpty && evidenceResult.errors.isNotEmpty) {
      throw StateError(
        'تعذر الوصول إلى مزودي البحث: ${evidenceResult.errors.join('؛ ')}',
      );
    }
    final liveSources = _sourcesFromEvidence(evidenceResult.sources);
    final request = [
      'المسار: ${path.name}. مستوى العمق: ${depth.name}.',
      _formattingRules(path),
      'موضوع البحث:\n$prompt',
      if (fileSources.isNotEmpty) _fileSourceInstructions(fileSources),
      if (evidenceResult.evidence.isNotEmpty)
        'أدلة البحث الحي:\n${evidenceResult.evidence}',
      if (liveSources.isNotEmpty)
        'المصادر الحقيقية:\n${_sourceContext(liveSources)}',
    ].join('\n\n');
    if (attachments.any((attachment) => attachment.isImage)) {
      onProgress?.call('جاري تحليل الصور وإعداد الخطة...');
      if (keys.google.isEmpty) {
        throw StateError('إعداد خطة من الصور يتطلب مفتاح Google.');
      }
      Object? googleError;
      final result = await _googleGenerateWithFallback(
        keys.google,
        'أنشئ خطة من 3 إلى 5 محاور فقط للطلب التالي. لا تكتب البحث النهائي.\n$request',
        attachments: attachments.where((item) => item.isImage).toList(),
        useSearch: true,
        onError: (error) => googleError = error,
      );
      if (result == null) {
        throw StateError(
          'تعذر إعداد الخطة من الصور باستخدام مفاتيح Google المتاحة: $googleError',
        );
      }
      final combinedSources = [
        ...result.sources,
        ...liveSources,
        ...fileSources,
      ];
      return ResearchResult(
        text: _sanitizeReferences(result.text, combinedSources),
        sources: combinedSources,
        verified: combinedSources.any(
          (source) => source.type == 'web' || source.type == 'academic',
        ),
        provider: result.provider,
        evidence: evidenceResult.evidence,
      );
    }

    onProgress?.call('جاري إعداد الخطة للمراجعة...');
    final evidence = evidenceResult.evidence;
    final plan = await _completeWithFallback(
      keys,
      system: 'أنت مخطط بحثي. اكتب خطة قابلة للتنفيذ من 3 إلى 5 محاور فقط. لا تكتب البحث النهائي ولا تخترع مصادر.',
      user: [
        request,
        if (evidence.isEmpty)
          'لم تتوفر أدلة بحث حي؛ اكتب خطة عامة فقط ولا تخترع أي مصدر.',
      ].join('\n\n'),
    );
    return ResearchResult(
      text: _sanitizeReferences(plan, [...liveSources, ...fileSources]),
      sources: [...liveSources, ...fileSources],
      verified: liveSources.any((source) => source.type == 'web' || source.type == 'academic'),
      provider: liveSources.isEmpty ? 'text-fallback' : 'research-search',
      evidence: evidence,
    );
  }

  Future<ResearchResult> executePlan({
    required String prompt,
    required String plan,
    required ResearchPath path,
    required ResearchDepth depth,
    required ResearchKeys keys,
    required List<ResearchSource> sources,
    String? evidence,
    void Function(String stage)? onProgress,
  }) async {
    if (depth == ResearchDepth.high &&
        (keys.google + keys.groq + keys.openRouter).toSet().length < 2) {
      throw StateError(
        'مستوى High يحتاج مفتاحين مستقلين على الأقل لفصل الكتابة عن التدقيق العلمي. أضف مفتاحًا ثانيًا أو اختر Medium.',
      );
    }
    final sections = _planSections(plan);
    final sourceContext = _sourceContext(sources);
    final writerKeys = <String>{};
    onProgress?.call('جاري صياغة المحاور بالتوازي...');
    final drafts = await Future.wait([
      for (var index = 0; index < sections.length; index++)
        _completeWithFallback(
          keys,
          system: _writerInstructions(path, depth, sources.isNotEmpty),
          user: [
            'موضوع البحث: $prompt',
            'المحور المطلوب: ${sections[index]}',
            if (sourceContext.isNotEmpty) 'المصادر المتاحة فقط:\n$sourceContext',
            if (evidence != null && evidence.isNotEmpty)
              'ملخص الأدلة الموثقة:\n$evidence',
            'اكتب هذا المحور متماسكًا. لا تنشئ روابط أو بيانات مرجعية غير موجودة في المصادر المعطاة.',
          ].join('\n\n'),
          onProviderUsed: (key) {
            writerKeys.add(key);
          },
          preferredOpenRouterModel: depth == ResearchDepth.high
              ? _openRouterModels[index % _openRouterModels.length]
              : null,
        ),
    ]);

    if (depth == ResearchDepth.high) {
      onProgress?.call('جاري التدقيق العلمي والمنطقي...');
      final critique = await _completeWithFallback(
        _independentKeys(keys, writerKeys),
        system: 'أنت مدقق علمي. افحص المسودة بحثًا عن تناقضات منطقية أو أرقام/مراجع غير مسندة. لا تضف حقائق أو مصادر جديدة.',
        user: [
          if (sourceContext.isNotEmpty) 'المصادر المسموح بها:\n$sourceContext',
          if (evidence != null && evidence.isNotEmpty)
            'ملخص الأدلة:\n$evidence',
          'المسودة:\n${drafts.join('\n\n')}',
        ].join('\n\n'),
        preferredOpenRouterModel: _openRouterModels.first,
      );
      onProgress?.call('جاري تنسيق البحث النهائي...');
      final finalText = await _completeWithFallback(
        keys,
        system: _writerInstructions(path, depth, sources.isNotEmpty),
        user: [
          'ادمج المحاور في بحث واحد منسق عن: $prompt',
          'الخطة المعتمدة:\n$plan',
          'المسودات:\n${drafts.join('\n\n')}',
          if (evidence != null && evidence.isNotEmpty)
            'ملخص الأدلة الموثقة:\n$evidence',
          'ملاحظات المدقق:\n$critique',
          if (sourceContext.isNotEmpty) 'المصادر المسموح بها:\n$sourceContext',
          'لا تضف أسئلة مناقشة. لا تنشئ مراجع أو روابط جديدة.',
        ].join('\n\n'),
        preferredOpenRouterModel: _openRouterModels.last,
      );
      return ResearchResult(
        text: _appendReferences(_sanitizeReferences(finalText, sources), sources),
        sources: sources,
        verified: _hasWebSources(sources),
        provider: 'research-team',
      );
    }

    onProgress?.call('جاري تنسيق البحث النهائي...');
    final finalText = await _completeWithFallback(
      keys,
      system: _writerInstructions(path, depth, sources.isNotEmpty),
      user: [
        'ادمج المحاور التالية في بحث واحد متماسك عن: $prompt',
        'الخطة المعتمدة:\n$plan',
        drafts.join('\n\n'),
        if (evidence != null && evidence.isNotEmpty)
          'ملخص الأدلة الموثقة:\n$evidence',
        if (sourceContext.isNotEmpty) 'المصادر المسموح بها:\n$sourceContext',
        'لا تضف أسئلة مناقشة ولا تنشئ مراجع غير موجودة.',
      ].join('\n\n'),
    );
    return ResearchResult(
      text: _appendReferences(_sanitizeReferences(finalText, sources), sources),
      sources: sources,
      verified: _hasWebSources(sources),
      provider: 'parallel-writers',
    );
  }

  Future<ResearchResult> _answerOnce(
    String prompt,
    ResearchKeys keys, {
    required List<ResearchSource> fileSources,
    required String evidence,
  }) async {
    final draft = await _completeWithFallback(
      keys,
      system: 'أنت مساعد بحثي. اكتب إجابة منظمة اعتمادًا على الأدلة المرفقة عند توفرها. لا تختلق مراجع أو روابط أو أرقام مصادر.',
      user: prompt,
    );
    final combinedSources = fileSources;
    return ResearchResult(
      text: _appendReferences(_sanitizeReferences(draft, combinedSources), combinedSources),
      sources: combinedSources,
      verified: combinedSources.any(
        (source) => source.type == 'web' || source.type == 'academic',
      ),
      provider: evidence.isEmpty ? 'text-fallback' : 'search-evidence',
      evidence: evidence.isEmpty ? null : evidence,
    );
  }

  Future<ResearchResult> _googleGenerate(
    String key,
    String prompt, {
    List<ChatAttachment> attachments = const [],
    required bool useSearch,
  }) async {
    final uri = Uri.https(
      'generativelanguage.googleapis.com',
      '/v1beta/models/$_googleModel:generateContent',
      {'key': key},
    );
    final parts = <Map<String, dynamic>>[
      {'text': prompt},
      for (final attachment in attachments)
        {
          'inline_data': {
            'mime_type': attachment.mimeType,
            'data': base64Encode(attachment.bytes),
          },
        },
    ];
    final body = <String, dynamic>{
      'system_instruction': {
        'parts': [
          {'text': _researchSystemInstruction},
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': parts,
        },
      ],
      'generationConfig': {'temperature': 0.35},
      if (useSearch)
        'tools': [
          {'google_search': <String, dynamic>{}},
        ],
    };
    final response = await _client
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 90));
    final decoded = _decodeResponse(response);
    final text = _googleText(decoded);
    if (text.isEmpty) {
      throw const ResearchProviderException('لم يُرجع Gemini محتوى.');
    }
    final candidates = decoded['candidates'];
    final grounding = candidates is List &&
            candidates.isNotEmpty &&
            candidates.first is Map
        ? (candidates.first as Map)['groundingMetadata']
        : null;
    final sources = _googleSources(grounding);
    final citedText = _applyGroundingCitations(text, grounding);
    final verified = useSearch && sources.isNotEmpty;
    return ResearchResult(
      text: citedText,
      sources: sources,
      verified: verified,
      provider: 'google',
    );
  }

  Future<ResearchResult?> _googleGenerateWithFallback(
    Iterable<String> keys,
    String prompt, {
    List<ChatAttachment> attachments = const [],
    required bool useSearch,
    void Function(Object error)? onError,
    void Function(String key)? onSuccess,
  }) async {
    for (final key in keys) {
      try {
        final result = await _googleGenerate(
          key,
          prompt,
          attachments: attachments,
          useSearch: useSearch,
        );
        onSuccess?.call(key);
        return result;
      } on ResearchProviderException catch (error) {
        onError?.call(error);
      } on TimeoutException catch (error) {
        onError?.call(error);
      } on http.ClientException catch (error) {
        onError?.call(error);
      }
    }
    return null;
  }

  Future<String> _completeWithFallback(
    ResearchKeys keys, {
    required String system,
    required String user,
    void Function(String key)? onProviderUsed,
    String? preferredOpenRouterModel,
  }) async {
    Object? lastError;
    final googleResult = await _googleGenerateWithFallback(
      keys.google,
      '$system\n\n$user',
      useSearch: false,
      onError: (error) => lastError = error,
      onSuccess: onProviderUsed,
    );
    if (googleResult != null) return googleResult.text;

    Future<String?> tryGroq() async {
      for (final key in keys.groq) {
        for (final model in _groqModels) {
          try {
            final result = await _openAiCompletion(
              key,
              endpoint: 'https://api.groq.com/openai/v1/chat/completions',
              model: model,
              system: system,
              user: user,
            );
            onProviderUsed?.call(key);
            return result;
          } on ResearchProviderException catch (error) {
            lastError = error;
          } on TimeoutException catch (error) {
            lastError = error;
          } on http.ClientException catch (error) {
            lastError = error;
          }
        }
      }
      return null;
    }

    Future<String?> tryOpenRouter() async {
      final models = <String>[
        if (preferredOpenRouterModel != null) preferredOpenRouterModel,
        ..._openRouterModels.where(
          (model) => model != preferredOpenRouterModel,
        ),
      ];
      for (final key in keys.openRouter) {
        for (final model in models) {
          try {
            final result = await _openAiCompletion(
              key,
              endpoint: 'https://openrouter.ai/api/v1/chat/completions',
              model: model,
              system: system,
              user: user,
            );
            onProviderUsed?.call(key);
            return result;
          } on ResearchProviderException catch (error) {
            lastError = error;
          } on TimeoutException catch (error) {
            lastError = error;
          } on http.ClientException catch (error) {
            lastError = error;
          }
        }
      }
      return null;
    }

    final groqResult = await tryGroq();
    if (groqResult != null) return groqResult;
    final openRouterResult = await tryOpenRouter();
    if (openRouterResult != null) return openRouterResult;
    if (lastError != null) {
      throw StateError('تعذر الاتصال بمزودي وضع البحوث: $lastError');
    }
    throw StateError(
      'لا توجد مفاتيح صالحة لوضع البحوث. أضف مفاتيح Google أو Groq أو OpenRouter في الإعدادات.',
    );
  }

  Future<String> _openAiCompletion(
    String key, {
    required String endpoint,
    required String model,
    required String system,
    required String user,
  }) async {
    final response = await _client
        .post(
          Uri.parse(endpoint),
          headers: {
            'Authorization': 'Bearer $key',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'model': model,
            'messages': [
              {'role': 'system', 'content': system},
              {'role': 'user', 'content': user},
            ],
            'temperature': 0.35,
          }),
        )
        .timeout(const Duration(seconds: 90));
    final decoded = _decodeResponse(response);
    final choices = decoded['choices'];
    if (choices is List && choices.isNotEmpty) {
      final choice = choices.first;
      final message = choice is Map ? choice['message'] : null;
      final content = message is Map ? message['content'] : null;
      if (content is String && content.trim().isNotEmpty) return content.trim();
    }
    throw ResearchProviderException('لم يُرجع المزود محتوى للموديل $model.');
  }

  Map<String, dynamic> _decodeResponse(http.Response response) {
    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw ResearchProviderException(
        'استجابة غير مفهومة من مزود البحث (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final error = decoded is Map && decoded['error'] is Map
          ? (decoded['error'] as Map)['message']?.toString()
          : null;
      throw ResearchProviderException(
        error ?? 'رفض مزود البحث الطلب (HTTP ${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw const ResearchProviderException('صيغة استجابة مزود البحث غير صالحة.');
    }
    return decoded;
  }

  String _googleText(Map<String, dynamic> response) {
    final candidates = response['candidates'];
    if (candidates is! List ||
        candidates.isEmpty ||
        candidates.first is! Map) {
      return '';
    }
    final content = (candidates.first as Map)['content'];
    if (content is! Map || content['parts'] is! List) return '';
    return (content['parts'] as List)
        .whereType<Map>()
        .map((part) => part['text']?.toString() ?? '')
        .where((part) => part.isNotEmpty)
        .join();
  }

  List<ResearchSource> _googleSources(Object? metadata) {
    if (metadata is! Map || metadata['groundingChunks'] is! List) return [];
    final sources = <ResearchSource>[];
    for (final chunk in metadata['groundingChunks'] as List) {
      if (chunk is! Map || chunk['web'] is! Map) continue;
      final web = chunk['web'] as Map;
      final uri = web['uri']?.toString();
      final title = web['title']?.toString();
      final parsedUri = uri == null ? null : Uri.tryParse(uri);
      if (uri == null ||
          uri.isEmpty ||
          parsedUri == null ||
          !{'http', 'https'}.contains(parsedUri.scheme)) {
        continue;
      }
      sources.add(ResearchSource(
        title: title?.isNotEmpty == true ? title! : uri,
        uri: uri,
      ));
    }
    return sources;
  }

  String _applyGroundingCitations(String text, Object? metadata) {
    if (metadata is! Map || metadata['groundingSupports'] is! List) return text;
    final annotations = <({int end, List<int> sources})>[];
    for (final support in metadata['groundingSupports'] as List) {
      if (support is! Map || support['segment'] is! Map) continue;
      final segment = support['segment'] as Map;
      final end = segment['endIndex'];
      final indices = support['groundingChunkIndices'];
      if (end is int && indices is List) {
        annotations.add((
          end: end,
          sources: indices.whereType<int>().toList(),
        ));
      }
    }
    annotations.sort((a, b) => b.end.compareTo(a.end));
    var result = text;
    for (final annotation in annotations) {
      if (annotation.end < 0 || annotation.end > result.length) continue;
      final marker = annotation.sources.map((index) => '[${index + 1}]').join();
      result = '${result.substring(0, annotation.end)}$marker'
          '${result.substring(annotation.end)}';
    }
    return result;
  }

  List<ResearchSource> _fileSources(List<ChatAttachment> attachments) => [
        for (final attachment in attachments)
          if (attachment.isPdfText || attachment.pdfName != null)
            ResearchSource(
              title: attachment.pdfName ?? attachment.fileName ?? 'ملف PDF مرفق',
              type: 'file',
              fileName: attachment.pdfName ?? attachment.fileName,
            ),
      ];

  ResearchResult _withFileSources(
    ResearchResult result,
    List<ResearchSource> fileSources,
  ) {
    final sources = [...result.sources, ...fileSources];
    return ResearchResult(
      text: _appendReferences(_sanitizeReferences(result.text, sources), sources),
      sources: sources,
      verified: result.verified,
      provider: result.provider,
    );
  }

  List<String> _planSections(String plan) {
    final lines = plan
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .where((line) => RegExp(r'^(?:#{1,3}\s+|[-*•]\s+|\d+[.)]\s*)').hasMatch(line))
        .map((line) => line.replaceFirst(RegExp(r'^(?:#{1,3}\s+|[-*•]\s+|\d+[.)]\s*)'), ''))
        .where((line) => line.isNotEmpty)
        .take(5)
        .toList();
    if (lines.length >= 2) return lines;
    return [
      'المقدمة والخلفية',
      'المحاور الأساسية والأدلة',
      'الخلاصة والمراجع المتاحة',
    ];
  }

  List<ResearchSource> _sourcesFromEvidence(
    List<ResearchEvidenceCard> cards,
  ) =>
      [
        for (final card in cards)
          ResearchSource(
            title: card.title,
            uri: card.uri,
            snippet: card.excerpt,
            type: card.type,
            authors: card.authors,
            year: card.year,
          ),
      ];

  String _sourceContext(List<ResearchSource> sources) => [
        for (var index = 0; index < sources.length; index++)
          '[${index + 1}] ${sources[index].title}'
              '${sources[index].authors.isEmpty ? '' : ' — ${sources[index].authors.join(', ')}'}'
              '${sources[index].year == null ? '' : ' (${sources[index].year})'}'
              '${sources[index].uri == null ? '' : ' — ${sources[index].uri}'}'
              '${sources[index].snippet == null ? '' : '\n${sources[index].snippet}'}',
      ].join('\n');

  String _appendReferences(String text, List<ResearchSource> sources) {
    final drawer = ResearchEvidenceDrawer([
      for (final source in sources)
        ResearchEvidenceCard(
          number: 0,
          title: source.title,
          uri: source.uri,
          excerpt: source.snippet,
          type: source.type,
          authors: source.authors,
          year: source.year,
        ),
    ]);
    return drawer.appendReferences(text);
  }

  bool _hasWebSources(List<ResearchSource> sources) =>
      sources.any(
        (source) => source.type == 'web' || source.type == 'academic',
      );

  String _fileSourceInstructions(List<ResearchSource> sources) =>
      'ملفات المستخدم المرجعية: '
      '${sources.map((source) => source.fileName ?? source.title).join('، ')}. '
      'ميّزها عن مصادر الويب، ولا تخترع أرقام صفحات.';

  String _formattingRules(ResearchPath path) => [
        'اكتب بالعربية الواضحة بعناوين Markdown هرمية وجداول عند فائدتها.',
        'استخدم الاقتباس لإبراز الخلاصات والملاحظات.',
        if (path == ResearchPath.school)
          'إذا كان المطلوب عرضًا تقديميًا، أنشئ شرائح مرقمة بعناوين ونقاط شاشة وملاحظات متحدث.'
        else
          'في الموضوع الأكاديمي استخدم بيانات المؤلف والتاريخ المتاحة في المصادر فقط. لا تضع حقولًا بديلة للمؤلف ولا تخترع بيانات أو روابط مرجعية.',
      ].join('\n');

  String _writerInstructions(
    ResearchPath path,
    ResearchDepth depth,
    bool hasSources,
  ) =>
      [
        _researchSystemInstruction,
        'المسار: ${path.name}. مستوى العمق: ${depth.name}.',
        if (hasSources)
          'استخدم المصادر المعطاة فقط للاستشهادات، وميّز أي استنتاج غير مباشر. لا تضف روابط أو مراجع.'
        else
          'لا توجد مصادر متحققة. اكتب إجابة مفيدة ولا تنشئ مراجع أو روابط.',
        _formattingRules(path),
      ].join('\n');

  String _sanitizeReferences(String text, List<ResearchSource> sources) {
    final codeBlocks = <String>[];
    var result = text.replaceAllMapped(RegExp(r'```[\s\S]*?```'), (match) {
      codeBlocks.add(match.group(0)!);
      return '___RESEARCH_CODE_${codeBlocks.length - 1}___';
    });
    result = result
        .replaceAll('[بدون مؤلف]', '')
        .replaceAll(
          RegExp(r'⚠️\s*\*\*مسودة غير موثقة:\*\*[^\n]*'),
          '',
        )
        .replaceAll(
          RegExp(
            r'\n#{1,3}\s*أسئلة(?:\s+(?:للمناقشة|مناقشة|المناقشة))[^\n]*\n[\s\S]*?(?=\n#{1,3}\s|$)',
          ),
          '',
        );
    final allowedUris = sources
        .map((source) => source.uri)
        .whereType<String>()
        .toSet();
    result = result.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\(([^)\s]+)\)'),
      (match) {
        final label = match.group(1)!;
        final uri = match.group(2)!;
        return allowedUris.contains(uri) ? match.group(0)! : label;
      },
    );
    result = result.replaceAllMapped(
      RegExp(r'https?://[^\s<>)\]]+'),
      (match) => allowedUris.contains(match.group(0)) ? match.group(0)! : '',
    );
    result = result.replaceAllMapped(
      RegExp(r'\[(\d+)\]'),
      (match) {
        final index = int.tryParse(match.group(1)!);
        return index != null && index > 0 && index <= sources.length
            ? match.group(0)!
            : '';
      },
    );
    for (var index = 0; index < codeBlocks.length; index++) {
      result = result.replaceFirst(
        '___RESEARCH_CODE_${index}___',
        codeBlocks[index],
      );
    }
    return result;
  }

  ResearchKeys _independentKeys(ResearchKeys keys, Set<String> avoidKeys) =>
      ResearchKeys(
        google: keys.google.where((key) => !avoidKeys.contains(key)).toList(),
        groq: keys.groq.where((key) => !avoidKeys.contains(key)).toList(),
        openRouter: keys.openRouter
            .where((key) => !avoidKeys.contains(key))
            .toList(),
      );

  static const String _researchSystemInstruction =
      'أنت مساعد بحثي دقيق. لا تدّعِ تصفح مصدر لم يتم تزويدك به، ولا تختلق روابط أو مراجع أو اقتباسات.';
}

class ResearchProviderException implements Exception {
  final String message;
  final int? statusCode;

  const ResearchProviderException(this.message, {this.statusCode});

  @override
  String toString() => message;
}
