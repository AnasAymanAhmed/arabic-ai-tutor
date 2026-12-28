import 'chat_message.dart';

class ChatSession {
  final Map<String, dynamic> data;

  ChatSession(this.data);

  String get id => data['id']?.toString() ?? '';
  String get title => data['title'] as String? ?? 'محادثة جديدة';
  bool get pinned => data['pinned'] == true;
  bool get messagesLoaded => data['messagesLoaded'] == true;

  List<ChatMessage> get messages {
    final value = data['messages'];
    if (value is! List) return const [];
    return value
        .whereType<Map<String, dynamic>>()
        .map(ChatMessage.new)
        .toList(growable: false);
  }

  Map<String, dynamic> toMap() => data;
}
