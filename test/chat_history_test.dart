import 'package:flutter_test/flutter_test.dart';
import 'package:arabic_ai_tutor/utils/chat_history.dart';

void main() {
  test('bounds online history and retains only the newest two images', () {
    final messages = <Map<String, dynamic>>[];
    for (var index = 0; index < 8; index++) {
      messages
        ..add({
          'role': 'user',
          'text': 'question $index',
          'modelText': 'full question $index',
          'images': [
            {'imagePath': '$index-old.jpg'},
            {'imagePath': '$index-new.jpg'},
          ],
        })
        ..add({
          'role': 'ai',
          'text': 'answer $index ${List.filled(2100, 'x').join()}',
        });
    }
    messages.add({'role': 'user', 'text': 'current question'});

    final history = ChatHistory.forModel(
      messages: messages,
      currentUserIndex: messages.length - 1,
      modelId: 'general-mode',
    );
    final previous = history.take(history.length - 1).toList();
    final retainedImages = previous
        .where((message) => message['role'] == 'user')
        .expand((message) => message['images'] as List? ?? const [])
        .toList();

    expect(previous.length, lessThanOrEqualTo(ChatHistory.maxOnlineMessages));
    expect(previous.first['role'], 'user');
    expect(retainedImages, hasLength(ChatHistory.maxOnlineImages));
    expect(history.last['text'], 'current question');
    expect(previous.last['text'].length, lessThanOrEqualTo(2001));
  });

  test('offline history contains only the previous completed turn', () {
    final messages = [
      {'role': 'user', 'text': 'first question'},
      {'role': 'ai', 'text': 'first answer'},
      {
        'role': 'user',
        'text': 'second question',
        'images': [
          {'imagePath': 'old.jpg'},
        ],
      },
      {'role': 'ai', 'text': 'second answer'},
      {'role': 'user', 'text': 'current question'},
    ];

    final history = ChatHistory.forModel(
      messages: messages,
      currentUserIndex: messages.length - 1,
      modelId: 'offline-model',
    );

    expect(history, hasLength(3));
    expect(history[0]['text'], 'second question');
    expect(history[0].containsKey('images'), isFalse);
    expect(history[1]['text'], 'second answer');
    expect(history[2]['text'], 'current question');
  });

  test('offline history skips a failed previous answer', () {
    final messages = [
      {'role': 'user', 'text': 'failed question'},
      {'role': 'ai', 'text': 'error', 'isError': true},
      {'role': 'user', 'text': 'current question'},
    ];

    final history = ChatHistory.forModel(
      messages: messages,
      currentUserIndex: messages.length - 1,
      modelId: 'offline-model',
    );

    expect(history, hasLength(1));
    expect(history.single['text'], 'current question');
  });
}
