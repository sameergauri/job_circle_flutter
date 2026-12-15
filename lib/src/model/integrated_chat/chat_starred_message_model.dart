import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_model.dart';

/// One row on the Starred Messages screen — the underlying [message] plus
/// the extra conversation/sender/peer context `GET
/// /api/v1/chat/messages/starred` includes that a bare `MessageResponseDTO`
/// doesn't carry (which conversation it's from, who's in it, etc.).
class StarredMessageItem {
  final ChatMessage message;
  final ConversationType conversationType;
  final String conversationTitle;
  final bool sentByMe;
  final String senderName;
  final String? senderProfilePic;
  final int? peerUserId;
  final String? peerName;
  final String? peerPhone;
  final String? peerProfilePic;

  /// "MALE" / "FEMALE" / "OTHER" / null — only used to pick a fallback
  /// avatar icon when there's no profile image.
  final String? senderGender;

  /// Same as [senderGender] but for the peer/recipient side of a DIRECT
  /// chat — always null for GROUP chats.
  final String? peerGender;

  const StarredMessageItem({
    required this.message,
    required this.conversationType,
    required this.conversationTitle,
    required this.sentByMe,
    required this.senderName,
    this.senderProfilePic,
    this.peerUserId,
    this.peerName,
    this.peerPhone,
    this.peerProfilePic,
    this.senderGender,
    this.peerGender,
  });

  factory StarredMessageItem.fromJson(Map<String, dynamic> json) {
    return StarredMessageItem(
      message: ChatMessage.fromJson(json),
      conversationType: ConversationType.fromApi(json['conversationType']),
      conversationTitle: json['conversationTitle'] ?? '',
      sentByMe: json['sentByMe'] == true,
      senderName: json['senderName'] ?? '',
      senderProfilePic: json['senderProfilePic'],
      peerUserId: json['peerUserId'],
      peerName: json['peerName'],
      peerPhone: json['peerPhone'],
      peerProfilePic: json['peerProfilePic'],
      senderGender: json['senderGender']?.toString(),
      peerGender: json['peerGender']?.toString(),
    );
  }

  /// Exact header-text rule from `FLUTTER_STARRED_MESSAGES_CONTRACT`.
  String get headerText => sentByMe
      ? 'You ▸ $conversationTitle'
      : '$senderName ▸ ${conversationType == ConversationType.group ? conversationTitle : "You"}';
}
