import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/model/integrated_chat/chat_participant_model.dart';

class ChatConversation {
  final int id;
  final ConversationType conversationType;
  final String? title; // only meaningful for GROUP
  final int? jobId;
  final String? lastMessagePreview;
  final MessageType? lastMessageType;
  final DateTime? lastMessageAt;
  final int unreadCount;
  final List<ChatParticipant> participants;
  final bool favorite;
  final bool pinned;
  final DateTime? pinnedAt;

  ChatConversation({
    required this.id,
    required this.conversationType,
    this.title,
    this.jobId,
    this.lastMessagePreview,
    this.lastMessageType,
    this.lastMessageAt,
    this.unreadCount = 0,
    this.participants = const [],
    this.favorite = false,
    this.pinned = false,
    this.pinnedAt,
  });

  factory ChatConversation.fromJson(Map<String, dynamic> json) {
    return ChatConversation(
      id: json['id'] ?? 0,
      conversationType: ConversationType.fromApi(json['conversationType']),
      title: json['title'],
      jobId: json['jobId'],
      lastMessagePreview: json['lastMessagePreview'],
      lastMessageType: json['lastMessageType'] != null
          ? MessageType.fromApi(json['lastMessageType'])
          : null,
      lastMessageAt: json['lastMessageAt'] != null
          ? DateTime.tryParse(json['lastMessageAt'].toString())
          : null,
      unreadCount: json['unreadCount'] ?? 0,
      participants: (json['participants'] as List? ?? [])
          .map((p) => ChatParticipant.fromJson(p as Map<String, dynamic>))
          .toList(),
      favorite: json['favorite'] == true,
      pinned: json['pinned'] == true,
      pinnedAt: json['pinnedAt'] != null
          ? DateTime.tryParse(json['pinnedAt'].toString())
          : null,
    );
  }

  /// For a DIRECT conversation, the other side's participant record (the one
  /// that isn't the signed-in user). Returns null for GROUP conversations or
  /// if the participant list hasn't loaded yet.
  ChatParticipant? otherParticipant(int currentUserId) {
    if (conversationType != ConversationType.direct) return null;
    for (final p in participants) {
      if (p.userId != currentUserId) return p;
    }
    return participants.isNotEmpty ? participants.first : null;
  }

  String displayTitle(int currentUserId) {
    if (conversationType == ConversationType.group) {
      return (title == null || title!.isEmpty) ? 'Group Chat' : title!;
    }
    return otherParticipant(currentUserId)?.name ?? 'Unknown';
  }

  String? displayAvatar(int currentUserId) {
    if (conversationType == ConversationType.group) return null;
    return otherParticipant(currentUserId)?.profileImageUrl;
  }

  ChatConversation copyWith({
    String? lastMessagePreview,
    MessageType? lastMessageType,
    DateTime? lastMessageAt,
    int? unreadCount,
    List<ChatParticipant>? participants,
    bool? favorite,
    bool? pinned,
    DateTime? pinnedAt,
    bool clearPinnedAt = false,
  }) {
    return ChatConversation(
      id: id,
      conversationType: conversationType,
      title: title,
      jobId: jobId,
      lastMessagePreview: lastMessagePreview ?? this.lastMessagePreview,
      lastMessageType: lastMessageType ?? this.lastMessageType,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      unreadCount: unreadCount ?? this.unreadCount,
      participants: participants ?? this.participants,
      favorite: favorite ?? this.favorite,
      pinned: pinned ?? this.pinned,
      pinnedAt: clearPinnedAt ? null : (pinnedAt ?? this.pinnedAt),
    );
  }
}
