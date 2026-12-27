import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

class ChatImageStorage {
  static Future<Directory> _directory() async {
    final support = await getApplicationSupportDirectory();
    final directory = Directory(path.join(support.path, 'chat_images'));
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  static Future<String> save(Uint8List bytes) async {
    final directory = await _directory();
    final name = 'image-${DateTime.now().microsecondsSinceEpoch}.jpg';
    final file = File(path.join(directory.path, name));
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  static Future<void> deleteFromMessages(Iterable<dynamic> messages) async {
    final directory = await _directory();
    final root = path.normalize(directory.absolute.path);
    final separator = path.separator;
    for (final message in messages) {
      if (message is! Map) continue;
      final images = message['images'];
      if (images is List) {
        for (final image in images) {
          if (image is Map && image['imagePath'] is String) {
            await _deletePath(root, separator, image['imagePath'] as String);
          }
        }
      }
      if (message['imagePath'] is String) {
        await _deletePath(root, separator, message['imagePath'] as String);
      }
    }
  }

  static Future<void> _deletePath(String root, String separator, String value) async {
    final normalized = path.normalize(File(value).absolute.path);
    if (!normalized.startsWith('$root$separator')) return;
    final file = File(normalized);
    if (await file.exists()) await file.delete();
  }
}
