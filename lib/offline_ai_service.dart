import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:llamadart/llamadart.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class OfflineAiService {
  static const String modelFilename = 'qwen2.5-1.5b-instruct-q4_k_m.gguf';
  static const String modelUrl =
      'https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf';
  static const String _modelPathKey = 'offline_model_path';

  static final http.Client _client = http.Client();
  static LlamaEngine? _engine;
  static String? _loadedModelPath;
  static bool _isGenerating = false;

  static Future<File> _modelFile({bool requestPublicAccess = false}) async {
    if (Platform.isAndroid && await _hasPublicStorageAccess(request: requestPublicAccess)) {
      const publicDirectory = '/storage/emulated/0/Download/ArabicAITutor';
      return File('$publicDirectory/$modelFilename');
    }
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}/$modelFilename');
  }

  static Future<bool> _hasPublicStorageAccess({bool request = false}) async {
    if (!Platform.isAndroid) return false;
    var status = await Permission.manageExternalStorage.status;
    if (!status.isGranted && request) {
      status = await Permission.manageExternalStorage.request();
    }
    if (status.isGranted) return true;
    status = await Permission.storage.status;
    if (!status.isGranted && request) status = await Permission.storage.request();
    return status.isGranted;
  }

  static Future<String?> downloadedModelPath() async {
    final prefs = await SharedPreferences.getInstance();
    final linkedPath = prefs.getString(_modelPathKey);
    if (linkedPath != null && await _isValidModel(File(linkedPath))) return linkedPath;
    final candidates = <File>[];
    if (Platform.isAndroid) {
      candidates.add(File('/storage/emulated/0/Download/ArabicAITutor/$modelFilename'));
      candidates.add(File('/storage/emulated/0/Download/$modelFilename'));
    }
    final documents = await getApplicationDocumentsDirectory();
    candidates.add(File('${documents.path}/$modelFilename'));
    // Support models downloaded by earlier app versions.
    final support = await getApplicationSupportDirectory();
    candidates.add(File('${support.path}/$modelFilename'));
    for (final file in candidates) {
      if (await _isValidModel(file)) {
        await prefs.setString(_modelPathKey, file.path);
        return file.path;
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
      throw FileSystemException('الملف المحدد ليس نموذج GGUF صالحًا.', path);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_modelPathKey, file.path);
  }

  static Future<String?> linkedModelPath() async {
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString(_modelPathKey);
    if (path == null || !await _isValidModel(File(path))) return null;
    return path;
  }

  static Future<int?> modelFileSize(String path) async {
    final file = File(path);
    return await file.exists() ? file.length() : null;
  }

  static Future<bool> _isValidModel(File file) async {
    if (!await file.exists() || await file.length() < 4) return false;
    final header = await file.openRead(0, 4).fold<List<int>>(
      <int>[],
      (bytes, chunk) => bytes..addAll(chunk),
    );
    return String.fromCharCodes(header) == 'GGUF';
  }

  static Future<bool> isModelDownloaded() async => downloadedModelPath() != null;
  static Future<bool> isUsingPersistentPublicStorage() async =>
      Platform.isAndroid && await _hasPublicStorageAccess();

  static Future<void> downloadModel(
    void Function(double progress, int receivedBytes, int? totalBytes) onProgress, {
    String? directoryPath,
  }) async {
    final file = directoryPath == null
        ? await _modelFile(requestPublicAccess: true)
        : File('$directoryPath/$modelFilename');
    await file.parent.create(recursive: true);
    final partialFile = File('${file.path}.part');
    if (await partialFile.exists()) await partialFile.delete();

    final uri = Uri.parse(modelUrl);
    final response = await _client.send(http.Request('GET', uri));
    if (response.statusCode != HttpStatus.ok) {
      await response.stream.drain<void>();
      throw HttpException('تنزيل النموذج فشل برمز HTTP ${response.statusCode}.', uri: uri);
    }

    final sink = partialFile.openWrite();
    var receivedBytes = 0;
    try {
      await for (final chunk in response.stream) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        final totalBytes = response.contentLength;
        if (totalBytes != null && totalBytes > 0) {
          onProgress((receivedBytes / totalBytes).clamp(0.0, 0.99).toDouble(), receivedBytes, totalBytes);
        } else {
          onProgress(0, receivedBytes, null);
        }
      }
      await sink.flush();
    } catch (_) {
      await sink.close();
      if (await partialFile.exists()) await partialFile.delete();
      rethrow;
    }
    await sink.close();

    try {
      if (receivedBytes == 0 ||
          (response.contentLength != null && receivedBytes != response.contentLength)) {
        throw FileSystemException('تنزيل النموذج غير مكتمل.');
      }
      final modelHeader = await partialFile.openRead(0, 4).fold<List<int>>(
        <int>[],
        (bytes, chunk) => bytes..addAll(chunk),
      );
      if (String.fromCharCodes(modelHeader) != 'GGUF') {
        throw FileSystemException('الملف الذي تم تنزيله ليس نموذج GGUF صالحًا.');
      }
      if (await file.exists()) await file.delete();
      await partialFile.rename(file.path);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_modelPathKey, file.path);
      onProgress(1, receivedBytes, response.contentLength);
    } catch (_) {
      if (await partialFile.exists()) await partialFile.delete();
      rethrow;
    }
  }

  static Future<void> deleteModel() async {
    if (_isGenerating) throw StateError('لا يمكن حذف النموذج أثناء تشغيله.');
    await _engine?.dispose();
    _engine = null;
    _loadedModelPath = null;
    final prefs = await SharedPreferences.getInstance();
    final activePath = prefs.getString(_modelPathKey);
    final modelFile = activePath == null ? await _modelFile() : File(activePath);
    if (await modelFile.exists()) await modelFile.delete();
    final partialFile = File('${modelFile.path}.part');
    if (await partialFile.exists()) await partialFile.delete();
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
    try {
      if (_engine == null || _loadedModelPath != modelPath) {
        await _engine?.dispose();
        _engine = await LlamaEngine.load(LlamaModel(ModelSource.path(modelPath)));
        _loadedModelPath = modelPath;
      }

      final messages = <LlamaChatMessage>[
        LlamaChatMessage.fromText(role: LlamaChatRole.system, text: systemPrompt),
        for (final message in history.take(history.isEmpty ? 0 : history.length - 1))
          LlamaChatMessage.fromText(
            role: message['role'] == 'user' ? LlamaChatRole.user : LlamaChatRole.assistant,
            text: message['text'] as String,
          ),
        LlamaChatMessage.fromText(role: LlamaChatRole.user, text: userText),
      ];

      var fullResponse = '';
      await for (final chunk in _engine!.create(
        messages,
        params: const GenerationParams(maxTokens: 512, temp: 0.7),
        enableThinking: false,
      )) {
        if (chunk.text.isNotEmpty) {
          fullResponse += chunk.text;
          yield fullResponse;
        }
      }
    } finally {
      _isGenerating = false;
    }
  }
}
