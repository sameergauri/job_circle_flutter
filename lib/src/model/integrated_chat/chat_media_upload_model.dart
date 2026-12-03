import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';

/// Result of uploading an attachment, ready to attach to a [ChatMessage]
/// send payload.
class ChatMediaUpload {
  final String mediaUrl;
  final String fileName;
  final String? mimeType;
  final int? fileSizeBytes;
  final MessageType messageType;

  ChatMediaUpload({
    required this.mediaUrl,
    required this.fileName,
    this.mimeType,
    this.fileSizeBytes,
    required this.messageType,
  });

  factory ChatMediaUpload.fromJson(
    Map<String, dynamic> json,
    MessageType messageType,
  ) {
    return ChatMediaUpload(
      mediaUrl:
          cleanNullableUrl(
            json['mediaUrl'] ??
                json['fileUrl'] ??
                json['url'] ??
                json['downloadUrl'],
          ) ??
          '',
      fileName: json['fileName'] ?? json['name'] ?? '',
      mimeType: json['mimeType'],
      fileSizeBytes: json['fileSizeBytes'] ?? json['size'],
      messageType: messageType,
    );
  }
}
