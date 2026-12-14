import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_metadata.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_reaction_model.dart';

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

  /// Who deleted this message "for everyone" — null for a "for me"
  /// delete or when the message isn't deleted at all. Drives "You deleted
  /// this message" (deletedByUserId == currentUserId) vs "This message
  /// was deleted" in the bubble.
  final int? deletedByUserId;

  /// Set only when [messageType] is [MessageType.location]. Mutually
  /// exclusive with [contactMetadata].
  final LocationMetadata? locationMetadata;

  /// Set only when [messageType] is [MessageType.contact]. Mutually
  /// exclusive with [locationMetadata].
  final ContactMetadata? contactMetadata;

  final bool starred;
  final DateTime? starredAt;

  /// Message pin fields — shared across every participant of the
  /// conversation (max 4 at once), separate from the per-user starred flag.
  final bool pinned;
  final DateTime? pinnedAt;
  final DateTime? pinExpiresAt;
  final PinDuration? pinDuration;
  final int? pinnedByUserId;

  /// Always `[]` when [deletedForEveryone] is true. `reactedByMe` on each
  /// item is parsed as-sent but the provider always recomputes it from
  /// `userIds.contains(currentUserId)` before this reaches the UI.
  final List<MessageReactionSummary> reactions;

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
    this.deletedByUserId,
    this.locationMetadata,
    this.contactMetadata,
    this.starred = false,
    this.starredAt,
    this.pinned = false,
    this.pinnedAt,
    this.pinExpiresAt,
    this.pinDuration,
    this.pinnedByUserId,
    this.reactions = const [],
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final messageType = MessageType.fromApi(json['messageType']);
    final metadata = json['metadata'] is Map<String, dynamic>
        ? json['metadata'] as Map<String, dynamic>
        : null;
    return ChatMessage(
      id: json['id'],
      clientMessageId: json['clientMessageId'] ?? '',
      conversationId: json['conversationId'] ?? 0,
      senderId: json['senderId'] ?? 0,
      messageType: messageType,
      content: json['content'],
      mediaUrl: cleanNullableUrl(json['mediaUrl']),
      fileName: json['fileName'],
      mimeType: json['mimeType'],
      fileSizeBytes: json['fileSizeBytes'],
      durationSeconds: json['durationSeconds'],
      status: MessageStatus.fromApi(json['status']),
      createdAt: parseUtcTimestamp(json['createdAt']) ?? DateTime.now(),
      caption: json['caption'],
      replyToMessageId: json['replyToMessageId'],
      replyTo: json['replyTo'] is Map<String, dynamic>
          ? ChatReplyPreview.fromJson(json['replyTo'] as Map<String, dynamic>)
          : null,
      edited: json['edited'] == true,
      editedAt: parseUtcTimestamp(json['editedAt']),
      deleted: json['deleted'] == true,
      deletedForEveryone: json['deletedForEveryone'] == true,
      deletedAt: parseUtcTimestamp(json['deletedAt']),
      deletedByUserId: _asInt(json['deletedByUserId'] ?? json['deletedBy']),
      locationMetadata: metadata != null && messageType == MessageType.location
          ? LocationMetadata.fromJson(metadata)
          : null,
      contactMetadata: metadata != null && messageType == MessageType.contact
          ? ContactMetadata.fromJson(metadata)
          : null,
      starred: json['starred'] == true,
      starredAt: parseUtcTimestamp(json['starredAt']),
      pinned: json['pinned'] == true,
      pinnedAt: parseUtcTimestamp(json['pinnedAt']),
      pinExpiresAt: parseUtcTimestamp(json['pinExpiresAt']),
      pinDuration: json['pinDuration'] != null
          ? PinDuration.fromApi(json['pinDuration']?.toString())
          : null,
      pinnedByUserId: json['pinnedByUserId'],
      reactions: json['deletedForEveryone'] == true
          ? const []
          : (json['reactions'] as List? ?? [])
                .map(
                  (e) =>
                      MessageReactionSummary.fromJson(e as Map<String, dynamic>),
                )
                .toList(),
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
    'deletedByUserId': deletedByUserId,
    'metadata': locationMetadata?.toJson() ?? contactMetadata?.toJson(),
    'starred': starred,
    'starredAt': starredAt?.toIso8601String(),
    'pinned': pinned,
    'pinnedAt': pinnedAt?.toIso8601String(),
    'pinExpiresAt': pinExpiresAt?.toIso8601String(),
    'pinDuration': pinDuration?.apiValue,
    'pinnedByUserId': pinnedByUserId,
    'reactions': reactions.map((r) => r.toJson()).toList(),
  };

  /// Whichever rendering should show as "deleted" on screen — "for me" and
  /// "for everyone" both leave the bubble in place showing the same
  /// placeholder; only the local-removal behavior for "for me" differs
  /// (handled by the provider removing it from the in-memory list instead
  /// of keeping it rendered as deleted).
  bool get isDeleted => deleted || deletedForEveryone;

  /// Whether this pin should still show as active right now — a pin with
  /// a past [pinExpiresAt] is hidden locally without waiting on a fresh
  /// `MESSAGE_UNPINNED` event.
  bool get isPinnedActive {
    if (!pinned) return false;
    final expiry = pinExpiresAt;
    if (expiry == null) return true;
    return DateTime.now().isBefore(expiry);
  }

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
    } else if (messageType == MessageType.location) {
      payload['metadata'] = locationMetadata?.toJson();
    } else if (messageType == MessageType.contact) {
      payload['metadata'] = contactMetadata?.toJson();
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
    int? deletedByUserId,
    bool? starred,
    DateTime? starredAt,
    bool? pinned,
    DateTime? pinnedAt,
    DateTime? pinExpiresAt,
    PinDuration? pinDuration,
    int? pinnedByUserId,
    bool clearPin = false,
    List<MessageReactionSummary>? reactions,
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
      deletedByUserId: deletedByUserId ?? this.deletedByUserId,
      status: status ?? this.status,
      createdAt: createdAt,
      locationMetadata: locationMetadata,
      contactMetadata: contactMetadata,
      starred: starred ?? this.starred,
      starredAt: starredAt ?? this.starredAt,
      pinned: clearPin ? false : (pinned ?? this.pinned),
      pinnedAt: clearPin ? null : (pinnedAt ?? this.pinnedAt),
      pinExpiresAt: clearPin ? null : (pinExpiresAt ?? this.pinExpiresAt),
      pinDuration: clearPin ? null : (pinDuration ?? this.pinDuration),
      pinnedByUserId: clearPin ? null : (pinnedByUserId ?? this.pinnedByUserId),
      reactions: reactions ?? this.reactions,
    );
  }
}

/// Short preview text for the inbox list and reply-quote blocks. Assumes
/// the caller has already checked [ChatMessage.isDeleted] — each call site
/// renders its own "This message was deleted" string instead.
extension ChatMessagePreview on ChatMessage {
  String get previewText {
    switch (messageType) {
      case MessageType.location:
        final place = locationMetadata?.placeName;
        return '📍 ${(place != null && place.trim().isNotEmpty) ? place : 'Location'}';
      case MessageType.contact:
        return '👤 ${contactMetadata?.fullName ?? 'Contact'}';
      case MessageType.text:
        return content ?? '';
      default:
        return caption ?? fileName ?? messageType.apiValue;
    }
  }
}

int? _asInt(dynamic value) {
  if (value is int) return value;
  if (value == null) return null;
  return int.tryParse(value.toString());
}
