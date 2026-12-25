import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:llamadart/llamadart.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:path_provider/path_provider.dart';

class OfflineAiService {
  static const String modelFilename = 'qwen2.5-1.5b-instruct-q4_k_m.gguf';
  static const String modelUrl =
      'https://huggingface.co/Qwen/Qwen2.5-1.5B-Instruct-GGUF/resolve/main/qwen2.5-1.5b-instruct-q4_k_m.gguf';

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
    final candidates = <File>[];
    if (Platform.isAndroid && await _hasPublicStorageAccess()) {
      candidates.add(File('/storage/emulated/0/Download/ArabicAITutor/$modelFilename'));
    }
    final documents = await getApplicationDocumentsDirectory();
    candidates.add(File('${documents.path}/$modelFilename'));
    // Support models downloaded by earlier app versions.
    final support = await getApplicationSupportDirectory();
    candidates.add(File('${support.path}/$modelFilename'));
    for (final file in candidates) {
      if (await file.exists() && await file.length() > 0) return file.path;
    }
    return null;
  }

  static Future<bool> isModelDownloaded() async => downloadedModelPath() != null;
  static Future<bool> isUsingPersistentPublicStorage() async =>
      Platform.isAndroid && await _hasPublicStorageAccess();

  static Future<void> downloadModel(void Function(double progress) onProgress) async {
    final file = await _modelFile(requestPublicAccess: true);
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
          onProgress((receivedBytes / totalBytes).clamp(0.0, 0.99).toDouble());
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
      onProgress(1);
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
    final file = await _modelFile();
    final candidates = <File>[file];
    final documents = await getApplicationDocumentsDirectory();
    candidates.add(File('${documents.path}/$modelFilename'));
    final support = await getApplicationSupportDirectory();
    candidates.add(File('${support.path}/$modelFilename'));
    if (Platform.isAndroid && await _hasPublicStorageAccess()) {
      candidates.add(File('/storage/emulated/0/Download/ArabicAITutor/$modelFilename'));
    }
    for (final candidate in candidates.toSet()) {
      if (await candidate.exists()) await candidate.delete();
      final partialFile = File('${candidate.path}.part');
      if (await partialFile.exists()) await partialFile.delete();
    }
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
