import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';

class ChatParticipant {
  final int userId;
  final String name;
  final String role; // e.g. JOBSEEKER / RECRUITER
  final String? profileImageUrl;
  final int unreadCount;
  final int? lastReadMessageId;

  ChatParticipant({
    required this.userId,
    required this.name,
    required this.role,
    this.profileImageUrl,
    this.unreadCount = 0,
    this.lastReadMessageId,
  });

  factory ChatParticipant.fromJson(Map<String, dynamic> json) {
    return ChatParticipant(
      userId: json['userId'] ?? 0,
      name: json['fullName'] ?? '',
      role: json['role'] ?? '',
      profileImageUrl: cleanNullableUrl(json['profilePic']),
      unreadCount: json['unreadCount'] ?? 0,
      lastReadMessageId: json['lastReadMessageId'],
    );
  }

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'name': name,
    'role': role,
    'profileImageUrl': profileImageUrl,
    'unreadCount': unreadCount,
    'lastReadMessageId': lastReadMessageId,
  };

  ChatParticipant copyWith({int? unreadCount, int? lastReadMessageId}) {
    return ChatParticipant(
      userId: userId,
      name: name,
      role: role,
      profileImageUrl: profileImageUrl,
      unreadCount: unreadCount ?? this.unreadCount,
      lastReadMessageId: lastReadMessageId ?? this.lastReadMessageId,
    );
  }
}
