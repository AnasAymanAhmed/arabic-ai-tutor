class ChatHistory {
  static const int maxOnlineMessages = 12;
  static const int maxOnlineImages = 2;
  static const int maxOnlineMessageCharacters = 2000;
  static const int maxCurrentPromptCharacters = 12000;
  static const int maxCurrentQuestionCharacters = 4000;
  /// The on-device model is stateless between turns (the session is closed
  /// after every reply), so the previous exchanges travel as a text block.
  static const int offlineExchanges = 2;
  static const int offlineQuestionCharacters = 400;
  static const int offlineAnswerCharacters = 600;
  static const int offlineContextCharacters = 1600;
  static const String middleEllipsis = '…';

  /// Keeps the head and the tail of [text] and replaces the middle with an
  /// ellipsis, so the beginning and the end of a long turn both survive.
  static String trimMiddle(String text, int limit) {
    if (limit <= 0) return '';
    if (text.length <= limit) return text;
    if (limit <= middleEllipsis.length) {
      return middleEllipsis.substring(0, limit);
    }
    final keep = limit - middleEllipsis.length;
    final head = (keep / 2).ceil();
    final tail = keep - head;
    final prefix = text.substring(0, head);
    return '$prefix$middleEllipsis${tail == 0 ? '' : text.substring(text.length - tail)}';
  }

  static List<Map<String, dynamic>> forModel({
    required List messages,
    required int currentUserIndex,
    required String modelId,
  }) {
    final currentMessage = Map<String, dynamic>.from(
      messages[currentUserIndex] as Map,
    );

    if (modelId == 'offline-model') {
      final context = _previousExchanges(messages, currentUserIndex);
      return [...context, currentMessage];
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

/// The previous exchanges of an offline turn, oldest first: at most
/// [ChatHistory.offlineExchanges] turns, questions bounded to 400 characters
/// and answers to 600, the whole block capped at 1600 characters. An errored
/// answer ends the chain, because a broken turn cannot be continued.
List<Map<String, dynamic>> _previousExchanges(
  List messages,
  int currentUserIndex,
) {
  final exchanges = <List<Map<String, dynamic>>>[];
  var cursor = currentUserIndex;
  while (exchanges.length < ChatHistory.offlineExchanges) {
    var answerIndex = -1;
    for (var index = cursor - 1; index >= 0; index--) {
      final message = messages[index];
      if (message is Map && message['role'] == 'ai') {
        if (message['isError'] == true) break;
        answerIndex = index;
        break;
      }
    }
    if (answerIndex < 1) break;
    var questionIndex = -1;
    for (var index = answerIndex - 1; index >= 0; index--) {
      final message = messages[index];
      if (message is Map && message['role'] == 'user') {
        questionIndex = index;
        break;
      }
    }
    if (questionIndex < 0) break;
    exchanges.add([
      _boundedMessage(
        messages[questionIndex],
        ChatHistory.offlineQuestionCharacters,
        dropImages: true,
      ),
      _boundedMessage(
        messages[answerIndex],
        ChatHistory.offlineAnswerCharacters,
      ),
    ]);
    cursor = questionIndex;
  }
  if (exchanges.isEmpty) return const [];

  final ordered = exchanges.reversed.expand((turn) => turn).toList();
  var total = ordered.fold<int>(
    0,
    (sum, message) => sum + ((message['text'] as String?)?.length ?? 0),
  );
  for (var index = 0; index < ordered.length && total > ChatHistory.offlineContextCharacters; index++) {
    final message = ordered[index];
    final text = message['text'] as String? ?? '';
    final overflow = total - ChatHistory.offlineContextCharacters;
    final limit = text.length - overflow;
    if (limit >= text.length) continue;
    message['text'] = ChatHistory.trimMiddle(text, limit < 0 ? 0 : limit);
    total -= text.length - (message['text'] as String).length;
  }
  return ordered;
}

Map<String, dynamic> _boundedMessage(
  dynamic message,
  int limit, {
  bool dropImages = false,
}) {
  final copy = message is Map
      ? Map<String, dynamic>.from(message)
      : <String, dynamic>{};
  if (dropImages) {
    copy.removeWhere(
      (key, _) => const {
        'images',
        'imagePath',
        'imageBase64',
        'imageMimeType',
      }.contains(key),
    );
  }
  final text = copy['text'] is String ? copy['text'] as String : '';
  copy['text'] = ChatHistory.trimMiddle(text, limit);
  return copy;
}
