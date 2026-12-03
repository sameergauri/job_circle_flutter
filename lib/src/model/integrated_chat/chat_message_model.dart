import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';

class ChatMessage {
  /// Server-assigned id. Null while a message is still only optimistic
  /// (sent locally, not yet ACKed).
  final int? id;

  /// Client-generated id (uuid v4) used to reconcile an optimistic message
  /// with the server/socket echo of the same message, and to de-duplicate
  /// a message that arrives both as an HTTP response and a socket push.
  final String clientMessageId;

  final int conversationId;
  final int senderId;
  final MessageType messageType;
  final String? content;
  final String? mediaUrl;
  final String? fileName;
  final String? mimeType;
  final int? fileSizeBytes;
  final int? durationSeconds;
  final MessageStatus status;
  final DateTime createdAt;

  ChatMessage({
    this.id,
    required this.clientMessageId,
    required this.conversationId,
    required this.senderId,
    required this.messageType,
    this.content,
    this.mediaUrl,
    this.fileName,
    this.mimeType,
    this.fileSizeBytes,
    this.durationSeconds,
    required this.status,
    required this.createdAt,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      id: json['id'],
      clientMessageId: json['clientMessageId'] ?? '',
      conversationId: json['conversationId'] ?? 0,
      senderId: json['senderId'] ?? 0,
      messageType: MessageType.fromApi(json['messageType']),
      content: json['content'],
      mediaUrl: cleanNullableUrl(json['mediaUrl']),
      fileName: json['fileName'],
      mimeType: json['mimeType'],
      fileSizeBytes: json['fileSizeBytes'],
      durationSeconds: json['durationSeconds'],
      status: MessageStatus.fromApi(json['status']),
      createdAt:
          DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'clientMessageId': clientMessageId,
    'conversationId': conversationId,
    'senderId': senderId,
    'messageType': messageType.apiValue,
    'content': content,
    'mediaUrl': mediaUrl,
    'fileName': fileName,
    'mimeType': mimeType,
    'fileSizeBytes': fileSizeBytes,
    'durationSeconds': durationSeconds,
    'status': status.apiValue,
    'createdAt': createdAt.toIso8601String(),
  };

  /// What goes over `/app/chat.send`. The backend's ObjectMapper has
  /// FAIL_ON_UNKNOWN_PROPERTIES = true, so this must send ONLY the keys the
  /// DTO declares — no senderId/receiverId/eventType/mimeType/fileSizeBytes,
  /// or the whole message gets rejected as CHAT_BAD_REQUEST. The server
  /// fills in id/senderId/status/createdAt from the authenticated session.
  Map<String, dynamic> toSendPayload() {
    final payload = <String, dynamic>{
      'conversationId': conversationId,
      'clientMessageId': clientMessageId,
      'messageType': messageType.apiValue,
      'content': content,
    };
    if (messageType.isMedia) {
      payload['mediaUrl'] = mediaUrl;
      payload['fileName'] = fileName;
      if (messageType == MessageType.audio || messageType == MessageType.video) {
        payload['durationSeconds'] = durationSeconds;
      }
    }
    return payload;
  }

  ChatMessage copyWith({
    int? id,
    MessageStatus? status,
    String? mediaUrl,
    String? content,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      clientMessageId: clientMessageId,
      conversationId: conversationId,
      senderId: senderId,
      messageType: messageType,
      content: content ?? this.content,
      mediaUrl: mediaUrl ?? this.mediaUrl,
      fileName: fileName,
      mimeType: mimeType,
      fileSizeBytes: fileSizeBytes,
      durationSeconds: durationSeconds,
      status: status ?? this.status,
      createdAt: createdAt,
    );
  }
}
