import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';

class ChatParticipant {
  final int userId;
  final String name;
  final String role; // e.g. JOBSEEKER / RECRUITER
  final String? profileImageUrl;
  final int unreadCount;
  final int? lastReadMessageId;

  /// "MALE" / "FEMALE" / "OTHER" / null, as sent by the backend — used only
  /// to pick a fallback avatar icon when [profileImageUrl] is absent.
  final String? gender;

  /// Presence seed from `ConversationResponseDTO.participants[]` — lets the
  /// chat detail AppBar show a last-known online/last-seen status the
  /// instant a conversation opens, before the dedicated presence endpoint
  /// (or the live `/topic/presence.{userId}` subscription) has a chance to
  /// respond. Null means the conversation payload didn't include it; the
  /// dedicated presence fetch is still the source of truth once it lands.
  final bool? online;
  final DateTime? lastSeenAt;

  /// Unknown/unavailable user handling (`FLUTTER_UNKNOWN_USER_CONTRACT`) —
  /// [available] mirrors the conversation-level `peerActive` for this
  /// specific participant, and [accountStatus] is "ACTIVE" | "DELETED" |
  /// "BLOCKED" | "INACTIVE". Both null on older payloads that don't send
  /// this block yet. Not currently used to drive display on its own (the
  /// conversation-level fields already do, via [ChatConversation
  /// .isDirectUnavailable]) — parsed and preserved here purely so this
  /// finer-grained, per-participant info survives round-trips for any
  /// future/GROUP-chat use.
  final bool? available;
  final String? accountStatus;

  ChatParticipant({
    required this.userId,
    required this.name,
    required this.role,
    this.profileImageUrl,
    this.unreadCount = 0,
    this.lastReadMessageId,
    this.online,
    this.lastSeenAt,
    this.gender,
    this.available,
    this.accountStatus,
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
      lastSeenAt: parseUtcTimestamp(json['lastSeenAt']),
      gender: json['gender']?.toString(),
      available: json['available'] is bool ? json['available'] as bool : null,
      accountStatus: json['accountStatus']?.toString(),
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
    'gender': gender,
    'available': available,
    'accountStatus': accountStatus,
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
      gender: gender,
      available: available,
      accountStatus: accountStatus,
    );
  }
}
