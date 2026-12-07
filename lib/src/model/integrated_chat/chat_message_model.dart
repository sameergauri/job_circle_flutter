import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';

/// The quoted-message preview carried on a reply (`replyTo` in
/// `MessageResponseDTO`) — just enough to render the quote block inside a
/// bubble, not the full original message.
class ChatReplyPreview {
  final int messageId;
  final int senderId;
  final String senderName;
  final MessageType messageType;
  final String? previewText;
  final bool deleted;

  const ChatReplyPreview({
    required this.messageId,
    required this.senderId,
    required this.senderName,
    required this.messageType,
    this.previewText,
    this.deleted = false,
  });

  factory ChatReplyPreview.fromJson(Map<String, dynamic> json) {
    return ChatReplyPreview(
      messageId: json['messageId'] ?? 0,
      senderId: json['senderId'] ?? 0,
      senderName: json['senderName'] ?? '',
      messageType: MessageType.fromApi(json['messageType']),
      previewText: json['previewText'],
      deleted: json['deleted'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'messageId': messageId,
    'senderId': senderId,
    'senderName': senderName,
    'messageType': messageType.apiValue,
    'previewText': previewText,
    'deleted': deleted,
  };
}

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

  /// Caption on a media message (never set on TEXT messages).
  final String? caption;
  final int? replyToMessageId;
  final ChatReplyPreview? replyTo;
  final bool edited;
  final DateTime? editedAt;
  final bool deleted;
  final bool deletedForEveryone;
  final DateTime? deletedAt;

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
    this.caption,
    this.replyToMessageId,
    this.replyTo,
    this.edited = false,
    this.editedAt,
    this.deleted = false,
    this.deletedForEveryone = false,
    this.deletedAt,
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
      caption: json['caption'],
      replyToMessageId: json['replyToMessageId'],
      replyTo: json['replyTo'] is Map<String, dynamic>
          ? ChatReplyPreview.fromJson(json['replyTo'] as Map<String, dynamic>)
          : null,
      edited: json['edited'] == true,
      editedAt: DateTime.tryParse(json['editedAt']?.toString() ?? ''),
      deleted: json['deleted'] == true,
      deletedForEveryone: json['deletedForEveryone'] == true,
      deletedAt: DateTime.tryParse(json['deletedAt']?.toString() ?? ''),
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
    'caption': caption,
    'replyToMessageId': replyToMessageId,
    'replyTo': replyTo?.toJson(),
    'edited': edited,
    'editedAt': editedAt?.toIso8601String(),
    'deleted': deleted,
    'deletedForEveryone': deletedForEveryone,
    'deletedAt': deletedAt?.toIso8601String(),
  };

  /// Whichever rendering should show as "deleted" on screen — "for me" and
  /// "for everyone" both leave the bubble in place showing the same
  /// placeholder; only the local-removal behavior for "for me" differs
  /// (handled by the provider removing it from the in-memory list instead
  /// of keeping it rendered as deleted).
  bool get isDeleted => deleted || deletedForEveryone;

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
    if (replyToMessageId != null) {
      payload['replyToMessageId'] = replyToMessageId;
    }
    if (messageType.isMedia) {
      payload['mediaUrl'] = mediaUrl;
      payload['fileName'] = fileName;
      // Caption only ever applies to media — never sent on TEXT messages.
      if (caption != null && caption!.isNotEmpty) {
        payload['caption'] = caption;
      }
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
    String? caption,
    ChatReplyPreview? replyTo,
    bool? edited,
    DateTime? editedAt,
    bool? deleted,
    bool? deletedForEveryone,
    DateTime? deletedAt,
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
      caption: caption ?? this.caption,
      replyToMessageId: replyToMessageId,
      replyTo: replyTo ?? this.replyTo,
      edited: edited ?? this.edited,
      editedAt: editedAt ?? this.editedAt,
      deleted: deleted ?? this.deleted,
      deletedForEveryone: deletedForEveryone ?? this.deletedForEveryone,
      deletedAt: deletedAt ?? this.deletedAt,
      status: status ?? this.status,
      createdAt: createdAt,
    );
  }
}
