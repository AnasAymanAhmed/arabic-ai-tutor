import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_mediapipe/flutter_edge_ai_mediapipe.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/assistant_text.dart';

class OfflineAiService {
  static const String modelFilename = 'gemma-3n-E2B-it-int4.task';
  static const String _modelKeyPrefix = 'gemma-3n';
  static const String _modelPathKey = 'offline_model_path';
  static const int _maxShortResponseTokens = 768;
  static const int _maxMediumResponseTokens = 1536;
  static const int _maxLongResponseTokens = 2048;
  static const Duration _opTimeout = Duration(seconds: 45);
  static const List<String> _stopTokens = ['<end_of_turn>', '<eos>'];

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
    if (_isGenerating)
      throw StateError('لا يمكن إلغاء ربط النموذج أثناء تشغيله.');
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
    if (_installedModelId == null || _installedModelPath != modelPath) {
      final installation = await FlutterEdgeAi.installModel(
        modelType: _modelTypeForPath(modelPath),
        fileType: ModelFileType.task,
      ).fromFile(modelPath).install().timeout(_opTimeout);
      _installedModelId = installation.installationId;
      _installedModelPath = modelPath;
    }
    final model = await FlutterEdgeAi.getActiveModel(
      maxTokens: maxTokens,
      preferredBackend: backend,
      supportImage: true,
      maxNumImages: 4,
    ).timeout(_opTimeout);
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
    await for (final chunk in session.getResponseAsync()) {
      if (chunk.isEmpty) continue;
      producedText = true;
      fullResponse += chunk;
      if (_containsStopToken(fullResponse)) {
        final cleaned = _trimAtStopToken(fullResponse);
        if (cleaned.isNotEmpty)
          yield AssistantText.formatOfflineResponse(cleaned);
        break;
      }
      yield AssistantText.formatOfflineResponse(fullResponse);
    }

    if (!producedText) {
      await _releaseLoadedModel();
      yield '⚠️ النموذج المحلي لم يُرجع أي نص. جرّب إغلاق التطبيقات الأخرى لتفريغ الرام أو تقليل حجم الصورة.';
    }
  }

  static Stream<String> generate({
    required String modelPath,
    required String systemPrompt,
    required List<dynamic> history,
    required String userText,
    List<Uint8List> images = const [],
  }) async* {
    if (_isGenerating) throw StateError('النموذج يعمل بالفعل.');
    _isGenerating = true;
    try {
      await _ensureInitialized();
      final maxTokens = images.isNotEmpty || userText.trim().length <= 350
          ? _maxShortResponseTokens
          : userText.trim().length >= 1200
          ? _maxLongResponseTokens
          : _maxMediumResponseTokens;
      // Always close any previous session before starting a new one.
      await _closeCurrentSession();
      final preparedImages = <Uint8List>[];
      for (final image in images) {
        final compressed = await FlutterImageCompress.compressWithList(
          image,
          minWidth: 1440,
          minHeight: 1440,
          quality: 88,
          autoCorrectionAngle: true,
          format: CompressFormat.jpeg,
        );
        if (compressed.isEmpty)
          throw StateError('تعذر تجهيز الصورة للنموذج المحلي.');
        preparedImages.add(compressed);
      }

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
          debugPrint(
            'تعذر تشغيل النموذج المحلي على GPU، ستتم إعادة المحاولة على CPU: $error',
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
    } on TimeoutException {
      await _releaseLoadedModel();
      yield '⚠️ انتهت المهلة (45 ثانية) أثناء تجهيز النموذج على هذا الجهاز. جرّب إغلاق التطبيقات الأخرى لتفريغ الرام.';
    } catch (error) {
      await _releaseLoadedModel();
      debugPrint('تعذر تشغيل النموذج المحلي: $error');
      yield '⚠️ تعذر تشغيل النموذج المحلي. تأكد من سلامة ملف النموذج وتوفر ذاكرة كافية ثم حاول مرة أخرى.\n'
          'تفاصيل الخطأ: $error';
    } finally {
      await _closeCurrentSession();
      _isGenerating = false;
    }
  }
}
