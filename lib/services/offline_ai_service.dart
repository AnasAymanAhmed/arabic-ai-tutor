import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_mediapipe/flutter_edge_ai_mediapipe.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/app_log.dart';
import '../utils/assistant_text.dart';
import '../constants/research_limits.dart';

class OfflineAiService {
  static const String modelFilename = 'gemma-3n-E2B-it-int4.task';
  static const String _modelKeyPrefix = 'gemma-3n';
  static const String _modelPathKey = 'offline_model_path';
  // `InferenceChat.maxTokens` is the TOTAL session budget, not the reply
  // budget: it bounds prompt + history + reply together (`maxTokens - tokenBuffer`
  // is the trim threshold, and the engine refuses the turn when the prompt alone
  // would not fit). Every turn therefore asks for `promptTokens + reply budget`.
  static const int _responseTokenBudget = 2048;
  static const int _maxSessionTokens = 8192;
  static const int _tokenBucket = 1024;
  static const Duration _opTimeout = ResearchLimits.offlineOpTimeout;
  static const Duration _coldStartTimeout = Duration(seconds: 120);
  static const List<String> _stopTokens = ['<end_of_turn>', '<eos>'];
  static const int _repetitionCheckWindow = 1200;
  static const int _repetitionMinNewCharacters = 20;

  static bool _isInitialized = false;
  static InferenceModel? _model;
  static InferenceModelSession? _session;
  static PreferredBackend? _loadedBackend;
  static bool _loadedSupportImage = false;
  static String? _loadedModelPath;
  static int? _loadedMaxTokens;
  static String? _installedModelId;
  static String? _installedModelPath;
  static String? _gpuFallbackModelPath;
  static bool? _lastGpuPreference;
  static bool _isGenerating = false;
  static Duration _timedOutAfter = _opTimeout;

  static Future<void> _ensureInitialized() async {
    if (_isInitialized) return;
    await FlutterEdgeAi.initialize(inferenceEngines: [MediaPipeEngine()]);
    _isInitialized = true;
  }

  static Future<List<Directory>> _candidateDirectories() async {
    final directories = <Directory>[];
    final seenPaths = <String>{};

    void addDir(Directory? dir) {
      if (dir == null) return;
      if (seenPaths.add(dir.path)) directories.add(dir);
    }

    if (Platform.isAndroid) {
      addDir(Directory('/storage/emulated/0/Download'));
      addDir(Directory('/storage/emulated/0/Download/ArabicAITutor'));
      addDir(Directory('/storage/emulated/0/Downloads'));
      try {
        final externalDownloads = await getExternalStorageDirectories(
          type: StorageDirectory.downloads,
        );
        if (externalDownloads != null) {
          for (final dir in externalDownloads) {
            addDir(dir);
          }
        }
      } catch (_) {}
    }

    try {
      addDir(await getDownloadsDirectory());
    } catch (_) {}
    try {
      addDir(await getApplicationDocumentsDirectory());
    } catch (_) {}
    try {
      addDir(await getApplicationSupportDirectory());
    } catch (_) {}

    return directories;
  }

  static Future<String?> _findModelInDirectory(Directory directory) async {
    final exact = File('${directory.path}/$modelFilename');
    if (await _isValidModel(exact)) return exact.path;

    try {
      if (!await directory.exists()) return null;
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.path
            .split(Platform.pathSeparator)
            .last
            .toLowerCase();
        if (!name.endsWith('.task')) continue;
        final matchesSupported =
            name.contains(_modelKeyPrefix) ||
            name.contains('gemma') ||
            (name.contains('qwen2.5') && name.contains('1.5b'));
        if (matchesSupported && await _isValidModel(entity)) {
          return entity.path;
        }
      }
    } on FileSystemException {
      // Scoped storage may block directory listing; exact file check above still runs.
    }
    return null;
  }

  static Future<String?> downloadedModelPath() async {
    final prefs = await SharedPreferences.getInstance();
    final linkedPath = prefs.getString(_modelPathKey);
    if (linkedPath != null) {
      if (await _isValidModel(File(linkedPath))) {
        return linkedPath;
      }
      // Clear stale or legacy non-.task paths automatically.
      await prefs.remove(_modelPathKey);
    }

    final directories = await _candidateDirectories();
    for (final directory in directories) {
      final found = await _findModelInDirectory(directory);
      if (found != null) {
        await prefs.setString(_modelPathKey, found);
        return found;
      }
    }
    return null;
  }

  static Future<void> discoverModelOnStartup() async {
    await downloadedModelPath();
  }

  static Future<void> linkModelFile(String path) async {
    final file = File(path);
    if (!await _isValidModel(file)) {
      throw FileSystemException('الملف المحدد ليس نموذج .task صالحًا.', path);
    }
    if (_loadedModelPath != file.path) {
      await _releaseLoadedModel();
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_modelPathKey, file.path);
  }

  static Future<int?> modelFileSize(String path) async {
    final file = File(path);
    return await file.exists() ? file.length() : null;
  }

  static Future<bool> _isValidModel(File file) async {
    if (!file.path.toLowerCase().endsWith('.task')) return false;
    try {
      return await file.exists() && await file.length() > 0;
    } on FileSystemException {
      return false;
    }
  }

  static Future<void> _releaseLoadedModel() async {
    final session = _session;
    _session = null;
    if (session != null && !session.isClosed) {
      try {
        await session.stopGeneration();
      } catch (_) {}
      try {
        await session.close();
      } catch (_) {}
    }
    final model = _model;
    _model = null;
    _loadedModelPath = null;
    _loadedMaxTokens = null;
    _loadedBackend = null;
    _loadedSupportImage = false;
    if (model != null && !model.isClosed) {
      try {
        await model.close();
      } catch (_) {}
    }
  }

  static Future<bool> _isInsideAppPrivateDir(String path) async {
    final normalized = File(path).absolute.path;
    try {
      final docs = await getApplicationDocumentsDirectory();
      if (normalized.startsWith(docs.absolute.path)) return true;
    } catch (_) {}
    try {
      final support = await getApplicationSupportDirectory();
      if (normalized.startsWith(support.absolute.path)) return true;
    } catch (_) {}
    return false;
  }

  static Future<void> deleteModel() async {
    if (_isGenerating) {
      throw StateError('لا يمكن إلغاء ربط النموذج أثناء تشغيله.');
    }
    await _releaseLoadedModel();
    final installedId = _installedModelId;
    _installedModelId = null;
    _installedModelPath = null;
    _gpuFallbackModelPath = null;
    if (installedId != null && _isInitialized) {
      try {
        await FlutterEdgeAi.uninstallModel(installedId);
      } catch (_) {}
    }
    final prefs = await SharedPreferences.getInstance();
    final activePath = prefs.getString(_modelPathKey);
    if (activePath != null && await _isInsideAppPrivateDir(activePath)) {
      final file = File(activePath);
      if (await file.exists()) await file.delete();
    }
    await prefs.remove(_modelPathKey);
  }

  /// A model that was never installed pays the cold-start budget; a warm load,
  /// `openSession` and `addQueryChunk` keep the short operation timeout.
  @visibleForTesting
  static Duration loadTimeoutFor(String modelPath) =>
      _installedModelId == null || _installedModelPath != modelPath
      ? _coldStartTimeout
      : _opTimeout;

  @visibleForTesting
  static void debugSetInstalledModel(String? id, String? path) {
    _installedModelId = id;
    _installedModelPath = path;
  }

  @visibleForTesting
  static Duration get operationTimeout => _opTimeout;

  static ModelType _modelTypeForPath(String modelPath) {
    final lower = modelPath.split(Platform.pathSeparator).last.toLowerCase();
    return lower.contains('qwen') ? ModelType.qwen : ModelType.gemmaIt;
  }

  static String _trimAtStopToken(String text) {
    var earliest = -1;
    for (final token in _stopTokens) {
      final idx = text.indexOf(token);
      if (idx != -1 && (earliest == -1 || idx < earliest)) {
        earliest = idx;
      }
    }
    final response = earliest == -1 ? text : text.substring(0, earliest);
    return AssistantText.formatOfflineResponse(response);
  }

  static bool _containsStopToken(String text) =>
      _stopTokens.any((token) => text.contains(token));

  /// The session budget for one turn: prompt estimate + reply budget, rounded
  /// up to a bucket so a slightly longer prompt does not reload the model.
  @visibleForTesting
  static int sessionTokensFor(String systemPrompt, String userText) {
    final promptTokens = ((systemPrompt.length + userText.length) / 4).ceil();
    final wanted = promptTokens + _responseTokenBudget + 256;
    final buckets = (wanted / _tokenBucket).ceil() * _tokenBucket;
    return buckets > _maxSessionTokens ? _maxSessionTokens : buckets;
  }

  /// Detects a model that fell into a repetition loop and returns the text cut
  /// back to the end of the first occurrence of the repeated unit, or `null`
  /// when the text is healthy.
  ///
  /// Three shapes are caught: the same sentence or line (40+ chars) three
  /// times, the same token (3..40 chars) ten times consecutively, and two lines
  /// alternating A,B,A,B,A,B with each line 40+ chars.
  static String? trimDegeneration(String text) {
    if (text.length < 40) return null;
    final window = text.length > _repetitionCheckWindow
        ? text.substring(text.length - _repetitionCheckWindow)
        : text;

    // 1. The same sentence or line three times.
    final lines = window.split(RegExp(r'\n+'));
    for (var index = 0; index + 2 < lines.length; index++) {
      final line = lines[index].trim();
      if (line.length < 40) continue;
      if (lines[index + 1].trim() == line && lines[index + 2].trim() == line) {
        final cut = text.indexOf(line);
        if (cut >= 0) return text.substring(0, cut);
      }
    }
    final sentences = window.split(RegExp(r'(?<=[.!?؟])\s+'));
    for (var index = 0; index + 2 < sentences.length; index++) {
      final sentence = sentences[index].trim();
      if (sentence.length < 40) continue;
      if (sentences[index + 1].trim() == sentence &&
          sentences[index + 2].trim() == sentence) {
        final cut = text.indexOf(sentence);
        if (cut >= 0) return text.substring(0, cut);
      }
    }

    // 2. The same short token ten times consecutively.
    final tokens = window.split(RegExp(r'\s+'));
    var run = 1;
    for (var index = 1; index < tokens.length; index++) {
      if (tokens[index].isNotEmpty && tokens[index] == tokens[index - 1]) {
        run++;
        if (run >= 10 && tokens[index].length >= 3 && tokens[index].length <= 40) {
          final unit = tokens[index];
          final cut = text.indexOf(unit);
          if (cut >= 0) return text.substring(0, cut);
        }
      } else {
        run = 1;
      }
    }

    // 3. Two long lines alternating A,B,A,B,A,B.
    if (lines.length >= 6) {
      for (var index = 0; index + 5 < lines.length; index++) {
        final a = lines[index].trim();
        final b = lines[index + 1].trim();
        if (a.length < 40 || b.length < 40 || a == b) continue;
        if (lines[index + 2].trim() == a &&
            lines[index + 3].trim() == b &&
            lines[index + 4].trim() == a &&
            lines[index + 5].trim() == b) {
          final cut = text.indexOf(a);
          if (cut >= 0) return text.substring(0, cut);
        }
      }
    }
    return null;
  }

  static Future<void> _closeCurrentSession() async {
    final previous = _session;
    _session = null;
    if (previous != null && !previous.isClosed) {
      try {
        await previous.stopGeneration();
      } catch (_) {}
      try {
        await previous.close();
      } catch (_) {}
    }
  }

  static Future<InferenceModel> _loadModelWithBackend(
    String modelPath, {
    required PreferredBackend backend,
    required int maxTokens,
  }) async {
    final coldStart = _installedModelId == null || _installedModelPath != modelPath;
    final loadTimeout = loadTimeoutFor(modelPath);
    _timedOutAfter = loadTimeout;
    if (coldStart) {
      final installation = await FlutterEdgeAi.installModel(
        modelType: _modelTypeForPath(modelPath),
        fileType: ModelFileType.task,
      ).fromFile(modelPath).install().timeout(loadTimeout);
      _installedModelId = installation.installationId;
      _installedModelPath = modelPath;
    }
    final model = await FlutterEdgeAi.getActiveModel(
      maxTokens: maxTokens,
      preferredBackend: backend,
      supportImage: true,
      maxNumImages: 4,
    ).timeout(loadTimeout);
    _loadedModelPath = modelPath;
    _loadedMaxTokens = maxTokens;
    _loadedBackend = backend;
    _loadedSupportImage = true;
    return model;
  }

  static Stream<String> _generateWithBackend({
    required String modelPath,
    required PreferredBackend backend,
    required int maxTokens,
    required String systemPrompt,
    required String userText,
    required List<Uint8List> images,
  }) async* {
    final needsReload =
        _model == null ||
        _loadedModelPath != modelPath ||
        _loadedMaxTokens != maxTokens ||
        _model!.isClosed ||
        !_loadedSupportImage ||
        _loadedBackend != backend;
    if (needsReload) {
      yield '⏳ جاري تحميل النموذج في الذاكرة...';
      await _releaseLoadedModel();
      _model = await _loadModelWithBackend(
        modelPath,
        backend: backend,
        maxTokens: maxTokens,
      );
    }

    _timedOutAfter = _opTimeout;
    final session = await _model!
        .openSession(
          systemInstruction: systemPrompt,
          temperature: 0.1,
          enableVisionModality: true,
        )
        .timeout(_opTimeout);
    _session = session;

    if (images.isNotEmpty) {
      await session
          .addQueryChunk(
            Message.imagesOnly(
              text: userText,
              imageBytes: images,
              isUser: true,
            ),
          )
          .timeout(_opTimeout);
    } else {
      await session
          .addQueryChunk(Message.text(text: userText, isUser: true))
          .timeout(_opTimeout);
    }

    var producedText = false;
    var fullResponse = '';
    var checkedLength = 0;
    await for (final chunk in session.getResponseAsync()) {
      if (chunk.isEmpty) continue;
      producedText = true;
      fullResponse += chunk;
      if (_containsStopToken(fullResponse)) {
        final cleaned = _trimAtStopToken(fullResponse);
        if (cleaned.isNotEmpty) {
          yield AssistantText.formatOfflineResponse(cleaned);
        }
        break;
      }
      if (fullResponse.length - checkedLength >= _repetitionMinNewCharacters) {
        checkedLength = fullResponse.length;
        final trimmed = trimDegeneration(fullResponse);
        if (trimmed != null) {
          // Keep what the model wrote before the loop started and end cleanly.
          if (trimmed.isNotEmpty) {
            yield AssistantText.formatOfflineResponse(trimmed);
          }
          break;
        }
      }
      yield AssistantText.formatOfflineResponse(fullResponse);
    }

    if (!producedText) {
      await _releaseLoadedModel();
      throw StateError('النموذج المحلي لم يُرجع أي نص.');
    }
  }

  static Stream<String> generate({
    required String modelPath,
    required String systemPrompt,
    required String userText,
    List<Uint8List> images = const [],
  }) async* {
    if (_isGenerating) throw StateError('النموذج يعمل بالفعل.');
    _isGenerating = true;
    try {
      await _ensureInitialized();
      final maxTokens = sessionTokensFor(systemPrompt, userText);
      // Always close any previous session before starting a new one.
      await _closeCurrentSession();
      final preparedImages = images;

      final prefs = await SharedPreferences.getInstance();
      final useGpu = prefs.getBool('offline_gpu_enabled') ?? true;
      if (_lastGpuPreference != useGpu) {
        if (useGpu) _gpuFallbackModelPath = null;
        _lastGpuPreference = useGpu;
      }
      final preferredBackend = useGpu && _gpuFallbackModelPath != modelPath
          ? PreferredBackend.gpu
          : PreferredBackend.cpu;
      if (preferredBackend == PreferredBackend.gpu) {
        try {
          await for (final partial in _generateWithBackend(
            modelPath: modelPath,
            backend: PreferredBackend.gpu,
            maxTokens: maxTokens,
            systemPrompt: systemPrompt,
            userText: userText,
            images: preparedImages,
          )) {
            yield partial;
          }
        } catch (error) {
          AppLog.error(
            'offline-model',
            error,
            message: 'تعذر تشغيل النموذج المحلي على GPU، إعادة المحاولة على CPU',
          );
          _gpuFallbackModelPath = modelPath;
          await _releaseLoadedModel();
          await for (final partial in _generateWithBackend(
            modelPath: modelPath,
            backend: PreferredBackend.cpu,
            maxTokens: maxTokens,
            systemPrompt: systemPrompt,
            userText: userText,
            images: preparedImages,
          )) {
            yield partial;
          }
        }
      } else {
        await for (final partial in _generateWithBackend(
          modelPath: modelPath,
          backend: PreferredBackend.cpu,
          maxTokens: maxTokens,
          systemPrompt: systemPrompt,
          userText: userText,
          images: preparedImages,
        )) {
          yield partial;
        }
      }
    } on TimeoutException catch (_, stackTrace) {
      await _releaseLoadedModel();
      Error.throwWithStackTrace(
        TimeoutException(
          'انتهت المهلة (${_timedOutAfter.inSeconds} ثانية) أثناء تجهيز '
          'النموذج المحلي.',
        ),
        stackTrace,
      );
    } catch (error, stackTrace) {
      await _releaseLoadedModel();
      AppLog.error(
        'offline-model',
        error,
        stack: stackTrace,
        message: 'تعذر تشغيل النموذج المحلي',
      );
      Error.throwWithStackTrace(
        StateError(
          'تعذر تشغيل النموذج المحلي. تحقق من سلامة ملف .task وتوفر ذاكرة كافية.',
        ),
        stackTrace,
      );
    } finally {
      await _closeCurrentSession();
      _isGenerating = false;
    }
  }
}
