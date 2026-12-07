import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';

class ChatParticipant {
  final int userId;
  final String name;
  final String role; // e.g. JOBSEEKER / RECRUITER
  final String? profileImageUrl;
  final int unreadCount;
  final int? lastReadMessageId;

  /// Presence seed from `ConversationResponseDTO.participants[]` — lets the
  /// chat detail AppBar show a last-known online/last-seen status the
  /// instant a conversation opens, before the dedicated presence endpoint
  /// (or the live `/topic/presence.{userId}` subscription) has a chance to
  /// respond. Null means the conversation payload didn't include it; the
  /// dedicated presence fetch is still the source of truth once it lands.
  final bool? online;
  final DateTime? lastSeenAt;

  ChatParticipant({
    required this.userId,
    required this.name,
    required this.role,
    this.profileImageUrl,
    this.unreadCount = 0,
    this.lastReadMessageId,
    this.online,
    this.lastSeenAt,
  });

  factory ChatParticipant.fromJson(Map<String, dynamic> json) {
    return ChatParticipant(
      userId: json['userId'] ?? 0,
      name: json['fullName'] ?? '',
      role: json['role'] ?? '',
      profileImageUrl: cleanNullableUrl(json['profilePic']),
      unreadCount: json['unreadCount'] ?? 0,
      lastReadMessageId: json['lastReadMessageId'],
      online: json['online'] is bool ? json['online'] as bool : null,
      lastSeenAt: DateTime.tryParse(json['lastSeenAt']?.toString() ?? ''),
    );
  }

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'name': name,
    'role': role,
    'profileImageUrl': profileImageUrl,
    'unreadCount': unreadCount,
    'lastReadMessageId': lastReadMessageId,
    'online': online,
    'lastSeenAt': lastSeenAt?.toIso8601String(),
  };

  ChatParticipant copyWith({int? unreadCount, int? lastReadMessageId}) {
    return ChatParticipant(
      userId: userId,
      name: name,
      role: role,
      profileImageUrl: profileImageUrl,
      unreadCount: unreadCount ?? this.unreadCount,
      lastReadMessageId: lastReadMessageId ?? this.lastReadMessageId,
      online: online,
      lastSeenAt: lastSeenAt,
    );
  }
}
