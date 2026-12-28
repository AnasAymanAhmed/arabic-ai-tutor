class ChatMessage {
  final Map<String, dynamic> data;

  ChatMessage(this.data);

  String get role => data['role'] as String? ?? '';
  String get text => data['text'] as String? ?? '';
  String? get modelId => data['modelId'] as String?;

  Map<String, dynamic> toMap() => data;
}
