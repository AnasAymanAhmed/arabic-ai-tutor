class ChatHistory {
  static const int maxOnlineMessages = 12;
  static const int maxOnlineImages = 2;
  static const int maxOnlineMessageCharacters = 2000;
  static const int maxCurrentPromptCharacters = 12000;
  static const int maxCurrentQuestionCharacters = 4000;

  static List<Map<String, dynamic>> forModel({
    required List messages,
    required int currentUserIndex,
    required String modelId,
  }) {
    final currentMessage = Map<String, dynamic>.from(
      messages[currentUserIndex] as Map,
    );

    if (modelId == 'offline-model') {
      var answerIndex = -1;
      for (var index = currentUserIndex - 1; index >= 0; index--) {
        final message = messages[index];
        if (message is Map && message['role'] == 'ai') {
          if (message['isError'] == true) break;
          answerIndex = index;
          break;
        }
      }
      if (answerIndex < 1) return [currentMessage];

      var questionIndex = -1;
      for (var index = answerIndex - 1; index >= 0; index--) {
        final message = messages[index];
        if (message is Map && message['role'] == 'user') {
          questionIndex = index;
          break;
        }
      }
      if (questionIndex < 0) return [currentMessage];

      final previousQuestion = Map<String, dynamic>.from(
        messages[questionIndex] as Map,
      )..removeWhere(
        (key, _) => const {
          'images',
          'imagePath',
          'imageBase64',
          'imageMimeType',
        }.contains(key),
      );
      return [
        previousQuestion,
        Map<String, dynamic>.from(messages[answerIndex] as Map),
        currentMessage,
      ];
    }

    var start = currentUserIndex > maxOnlineMessages
        ? currentUserIndex - maxOnlineMessages
        : 0;
    final first = start < currentUserIndex ? messages[start] : null;
    if (first is Map && first['role'] != 'user') start++;

    final selected = <Map<String, dynamic>>[];
    for (var index = start; index < currentUserIndex; index++) {
      final message = messages[index];
      if (message is Map) selected.add(Map<String, dynamic>.from(message));
    }

    var remainingImages = maxOnlineImages;
    for (var index = selected.length - 1; index >= 0; index--) {
      final message = selected[index];
      final rawImages = message['images'];
      if (rawImages is List) {
        final images = rawImages.whereType<Map>().toList(growable: false);
        final keptCount = images.length < remainingImages
            ? images.length
            : remainingImages;
        message['images'] = images.skip(images.length - keptCount).toList();
        remainingImages -= keptCount;
        if (keptCount == 0) message.remove('images');
      } else if (message['imagePath'] is String ||
          message['imageBase64'] is String) {
        if (remainingImages > 0) {
          remainingImages--;
        } else {
          message.remove('imagePath');
          message.remove('imageBase64');
          message.remove('imageMimeType');
        }
      }
      final modelText =
          message['modelText'] as String? ?? message['text'] as String? ?? '';
      message
        ..remove('modelText')
        ..['text'] = modelText.length <= maxOnlineMessageCharacters
            ? modelText
            : '${modelText.substring(0, maxOnlineMessageCharacters).trimRight()}…';
    }
    return [...selected, currentMessage];
  }
}
