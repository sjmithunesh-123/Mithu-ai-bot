import 'dart:typed_data';

class ChatMessage {
  const ChatMessage({
    required this.role,
    required this.content,
    this.attachmentName,
    this.attachmentBytes,
  });

  final String role;
  final String content;
  final String? attachmentName;
  final Uint8List? attachmentBytes;

  bool get isUser => role == 'user';

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        role: json['role'] as String? ?? 'assistant',
        content: json['content'] as String? ?? '',
      );
}
