/// One emoji's aggregate on a message (e.g. 👍 reacted by 2 people).
/// `reactedByMe` is parsed as-sent but the provider always recomputes it
/// from `userIds.contains(currentUserId)` before storing — a socket
/// `MESSAGE`/`MESSAGE_EDITED` echo's shared payload always carries it as
/// `false`, same situation as the existing `starred` field.
class MessageReactionSummary {
  final String emoji;
  final int count;
  final List<int> userIds;
  final bool reactedByMe;

  const MessageReactionSummary({
    required this.emoji,
    required this.count,
    required this.userIds,
    required this.reactedByMe,
  });

  factory MessageReactionSummary.fromJson(Map<String, dynamic> json) {
    final ids = (json['userIds'] as List? ?? [])
        .map((e) => e is int ? e : int.tryParse(e.toString()) ?? 0)
        .toList();
    return MessageReactionSummary(
      emoji: json['emoji']?.toString() ?? '',
      count: json['count'] is int ? json['count'] as int : ids.length,
      userIds: ids,
      reactedByMe: json['reactedByMe'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'emoji': emoji,
    'count': count,
    'userIds': userIds,
    'reactedByMe': reactedByMe,
  };

  MessageReactionSummary copyWith({bool? reactedByMe}) {
    return MessageReactionSummary(
      emoji: emoji,
      count: count,
      userIds: userIds,
      reactedByMe: reactedByMe ?? this.reactedByMe,
    );
  }
}

/// `ConversationResponseDTO.lastReaction` — who reacted, with what, and to
/// which message; paired with `lastReactionPreview` to drive the inbox
/// tile's preview line while a reaction is the most recent activity.
class LastReactionInfo {
  final int messageId;
  final int actorUserId;
  final String actorName;
  final String emoji;
  final DateTime reactedAt;

  const LastReactionInfo({
    required this.messageId,
    required this.actorUserId,
    required this.actorName,
    required this.emoji,
    required this.reactedAt,
  });

  factory LastReactionInfo.fromJson(Map<String, dynamic> json) {
    return LastReactionInfo(
      messageId: json['messageId'] is int
          ? json['messageId'] as int
          : int.tryParse(json['messageId']?.toString() ?? '') ?? 0,
      actorUserId: json['actorUserId'] is int
          ? json['actorUserId'] as int
          : int.tryParse(json['actorUserId']?.toString() ?? '') ?? 0,
      actorName: json['actorName']?.toString() ?? '',
      emoji: json['emoji']?.toString() ?? '',
      reactedAt:
          DateTime.tryParse(json['reactedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'messageId': messageId,
    'actorUserId': actorUserId,
    'actorName': actorName,
    'emoji': emoji,
    'reactedAt': reactedAt.toIso8601String(),
  };
}

/// Response of `POST`/`DELETE .../messages/{messageId}/reactions`, and the
/// shape of the live `MESSAGE_REACTION` socket event.
class MessageReactionEvent {
  final int conversationId;
  final int messageId;
  final int actorUserId;
  final String actorName;
  final String? emoji;
  final String? previousEmoji;

  /// `"ADDED"` | `"UPDATED"` | `"REMOVED"`.
  final String action;
  final bool changed;
  final List<MessageReactionSummary> reactions;
  final String? targetMessageSnippet;
  final int? targetMessageSenderId;
  final String? targetMessageType;
  final DateTime reactedAt;
  final String? previewText;

  /// Null on the third-person `/topic/conversations.{id}` broadcast;
  /// set to the recipient's own id on the personalized
  /// `/user/queue/messages` echo.
  final int? viewerUserId;

  const MessageReactionEvent({
    required this.conversationId,
    required this.messageId,
    required this.actorUserId,
    required this.actorName,
    this.emoji,
    this.previousEmoji,
    required this.action,
    required this.changed,
    this.reactions = const [],
    this.targetMessageSnippet,
    this.targetMessageSenderId,
    this.targetMessageType,
    required this.reactedAt,
    this.previewText,
    this.viewerUserId,
  });

  factory MessageReactionEvent.fromJson(Map<String, dynamic> json) {
    return MessageReactionEvent(
      conversationId: json['conversationId'] is int
          ? json['conversationId'] as int
          : int.tryParse(json['conversationId']?.toString() ?? '') ?? 0,
      messageId: json['messageId'] is int
          ? json['messageId'] as int
          : int.tryParse(json['messageId']?.toString() ?? '') ?? 0,
      actorUserId: json['actorUserId'] is int
          ? json['actorUserId'] as int
          : int.tryParse(json['actorUserId']?.toString() ?? '') ?? 0,
      actorName: json['actorName']?.toString() ?? '',
      emoji: json['emoji']?.toString(),
      previousEmoji: json['previousEmoji']?.toString(),
      action: json['action']?.toString() ?? 'ADDED',
      changed: json['changed'] == true,
      reactions: (json['reactions'] as List? ?? [])
          .map((e) => MessageReactionSummary.fromJson(e as Map<String, dynamic>))
          .toList(),
      targetMessageSnippet: json['targetMessageSnippet']?.toString(),
      targetMessageSenderId: json['targetMessageSenderId'] is int
          ? json['targetMessageSenderId'] as int
          : int.tryParse(json['targetMessageSenderId']?.toString() ?? ''),
      targetMessageType: json['targetMessageType']?.toString(),
      reactedAt:
          DateTime.tryParse(json['reactedAt']?.toString() ?? '') ??
          DateTime.now(),
      previewText: json['previewText']?.toString(),
      viewerUserId: json['viewerUserId'] is int
          ? json['viewerUserId'] as int
          : int.tryParse(json['viewerUserId']?.toString() ?? ''),
    );
  }
}
