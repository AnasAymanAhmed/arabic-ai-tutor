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

  test('offline history contains the previous two completed turns', () {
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

    expect(history, hasLength(5));
    expect(history[0]['text'], 'first question');
    expect(history[1]['text'], 'first answer');
    expect(history[2]['text'], 'second question');
    expect(history[2].containsKey('images'), isFalse);
    expect(history[3]['text'], 'second answer');
    expect(history[4]['text'], 'current question');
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

  test('offline history carries the previous two exchanges', () {
    final messages = [
      {'role': 'user', 'text': 'q1'},
      {'role': 'ai', 'text': 'a1'},
      {'role': 'user', 'text': 'q2'},
      {'role': 'ai', 'text': 'a2'},
      {'role': 'user', 'text': 'q3'},
      {'role': 'ai', 'text': 'a3'},
      {'role': 'user', 'text': 'current question'},
    ];

    final history = ChatHistory.forModel(
      messages: messages,
      currentUserIndex: messages.length - 1,
      modelId: 'offline-model',
    );

    expect(history.map((message) => message['text']).toList(), [
      'q2',
      'a2',
      'q3',
      'a3',
      'current question',
    ]);
  });

  test('offline history bounds each turn to 400 and 600 characters', () {
    final messages = [
      {'role': 'user', 'text': 'Q' * 900},
      {'role': 'ai', 'text': 'A' * 1500},
      {'role': 'user', 'text': 'current question'},
    ];

    final history = ChatHistory.forModel(
      messages: messages,
      currentUserIndex: messages.length - 1,
      modelId: 'offline-model',
    );

    expect(
      (history[0]['text'] as String).length,
      lessThanOrEqualTo(ChatHistory.offlineQuestionCharacters),
    );
    expect(
      (history[1]['text'] as String).length,
      lessThanOrEqualTo(ChatHistory.offlineAnswerCharacters),
    );
    // Trimmed from the middle, so both ends survive.
    expect(history[0]['text'] as String, startsWith('Q'));
    expect(history[0]['text'] as String, contains(ChatHistory.middleEllipsis));
    expect(history[0]['text'] as String, endsWith('Q'));
  });

  test('the offline block never exceeds 1600 characters', () {
    final messages = [
      {'role': 'user', 'text': 'Q' * 400},
      {'role': 'ai', 'text': 'A' * 600},
      {'role': 'user', 'text': 'R' * 400},
      {'role': 'ai', 'text': 'B' * 600},
      {'role': 'user', 'text': 'current question'},
    ];

    final history = ChatHistory.forModel(
      messages: messages,
      currentUserIndex: messages.length - 1,
      modelId: 'offline-model',
    );
    final total = history
        .take(history.length - 1)
        .fold<int>(0, (sum, message) => sum + (message['text'] as String).length);

    expect(total, lessThanOrEqualTo(ChatHistory.offlineContextCharacters));
    // The newest exchange keeps its full budget.
    expect((history[3]['text'] as String).length, 600);
    expect((history[2]['text'] as String).length, 400);
  });

  test('an errored answer breaks the two-turn chain', () {
    final messages = [
      {'role': 'user', 'text': 'q1'},
      {'role': 'ai', 'text': 'a1'},
      {'role': 'user', 'text': 'q2'},
      {'role': 'ai', 'text': 'boom', 'isError': true},
      {'role': 'user', 'text': 'current question'},
    ];

    final history = ChatHistory.forModel(
      messages: messages,
      currentUserIndex: messages.length - 1,
      modelId: 'offline-model',
    );

    expect(history, hasLength(1));
  });
}
