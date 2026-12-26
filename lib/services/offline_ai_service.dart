import 'dart:io';

import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_mediapipe/flutter_edge_ai_mediapipe.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class OfflineAiService {
  static const String modelFilename = 'Qwen2.5-1.5B-Instruct_seq128_q8_ekv1280.task';
  static const String _modelKeyPrefix = 'qwen2.5-1.5b-instruct';
  static const String _modelPathKey = 'offline_model_path';
  static const int _contextLength = 1280;

  static bool _isInitialized = false;
  static InferenceModel? _model;
  static String? _loadedModelPath;
  static String? _installedModelId;
  static bool _isGenerating = false;

  static Future<void> _ensureInitialized() async {
    if (_isInitialized) return;
    await FlutterEdgeAi.initialize(
      inferenceEngines: [MediaPipeEngine()],
    );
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
        final name = entity.path.split(Platform.pathSeparator).last.toLowerCase();
        if (!name.endsWith('.task')) continue;
        final matchesQwen = name.contains(_modelKeyPrefix) ||
            (name.contains('qwen2.5') && name.contains('1.5b'));
        if (matchesQwen && await _isValidModel(entity)) {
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
    final model = _model;
    _model = null;
    _loadedModelPath = null;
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
    if (_isGenerating) throw StateError('لا يمكن إلغاء ربط النموذج أثناء تشغيله.');
    await _releaseLoadedModel();
    final installedId = _installedModelId;
    _installedModelId = null;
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

  static Stream<String> generate({
    required String modelPath,
    required String systemPrompt,
    required List<dynamic> history,
    required String userText,
  }) async* {
    if (_isGenerating) throw StateError('النموذج يعمل بالفعل.');
    _isGenerating = true;
    InferenceModelSession? session;
    try {
      await _ensureInitialized();
      if (_model == null || _loadedModelPath != modelPath || _model!.isClosed) {
        await _releaseLoadedModel();
        final installation = await FlutterEdgeAi.installModel(
          modelType: ModelType.qwen,
          fileType: ModelFileType.task,
        ).fromFile(modelPath).install();
        _installedModelId = installation.installationId;
        _model = await FlutterEdgeAi.getActiveModel(
          maxTokens: _contextLength,
        );
        _loadedModelPath = modelPath;
      }

      session = await _model!.openSession(
        systemInstruction: systemPrompt,
        temperature: 0.7,
      );

      final priorMessages = history.isEmpty
          ? const <dynamic>[]
          : history.sublist(0, history.length - 1);
      final recentMessages = priorMessages.length > 4
          ? priorMessages.sublist(priorMessages.length - 4)
          : priorMessages;

      for (final message in recentMessages) {
        if (message is! Map) continue;
        final text = (message['text'] as String? ?? '').trim();
        if (text.isEmpty) continue;
        await session.addQueryChunk(
          Message.text(
            text: text,
            isUser: message['role'] == 'user',
          ),
        );
      }

      await session.addQueryChunk(Message.text(text: userText, isUser: true));

      var fullResponse = '';
      await for (final chunk in session.getResponseAsync()) {
        if (chunk.isNotEmpty) {
          fullResponse += chunk;
          yield fullResponse;
        }
      }
    } finally {
      if (session != null && !session.isClosed) {
        try {
          await session.stopGeneration();
        } catch (_) {}
        try {
          await session.close();
        } catch (_) {}
      }
      _isGenerating = false;
    }
  }
}
