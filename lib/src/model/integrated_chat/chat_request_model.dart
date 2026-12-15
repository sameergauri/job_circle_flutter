import 'package:job_circle/src/model/integrated_chat/chat_conversation_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/model/integrated_chat/synced_contact_model.dart';

/// One row of `GET /api/v1/chat/requests/incoming` — someone who sent the
/// signed-in user a chat request that's still pending.
class IncomingChatRequest {
  final int requestId;
  final int senderId;
  final String senderName;
  final String? senderMobile;
  final String? senderRole;
  final String? senderUsertype;
  final String? senderProfileImageUrl;
  final DateTime createdAt;
  final String? gender;
  final String? profileHeadline;
  final LatestExperience? latestExperience;
  final LatestEducation? latestEducation;
  final String? city;
  final String? state;
  final int connectionCount;
  final int mutualConnectionCount;

  /// Optional note the sender attached when the request was created (e.g.
  /// via `connect-by-phone`'s optional `message`, max 500 chars) — null on
  /// older requests that never had one, and on every request card this
  /// must keep rendering fine either way.
  final String? message;

  const IncomingChatRequest({
    required this.requestId,
    required this.senderId,
    required this.senderName,
    this.senderMobile,
    this.senderRole,
    this.senderUsertype,
    this.senderProfileImageUrl,
    required this.createdAt,
    this.gender,
    this.profileHeadline,
    this.latestExperience,
    this.latestEducation,
    this.city,
    this.state,
    this.connectionCount = 0,
    this.mutualConnectionCount = 0,
    this.message,
  });

  factory IncomingChatRequest.fromJson(Map<String, dynamic> json) {
    return IncomingChatRequest(
      requestId: _asInt(json['requestId']) ?? 0,
      senderId: _asInt(json['senderId']) ?? 0,
      senderName: json['senderName']?.toString() ?? '',
      senderMobile: json['senderMobile']?.toString(),
      senderRole: json['senderRole']?.toString(),
      senderUsertype: json['senderUsertype']?.toString(),
      senderProfileImageUrl: cleanNullableUrl(json['senderProfileImageUrl']),
      createdAt: parseUtcTimestamp(json['createdAt']) ?? DateTime.now(),
      gender: json['gender']?.toString(),
      profileHeadline: json['profileHeadline']?.toString(),
      latestExperience: json['latestExperience'] is Map
          ? LatestExperience.fromJson(
              json['latestExperience'] as Map<String, dynamic>,
            )
          : null,
      latestEducation: json['latestEducation'] is Map
          ? LatestEducation.fromJson(
              json['latestEducation'] as Map<String, dynamic>,
            )
          : null,
      city: json['city']?.toString(),
      state: json['state']?.toString(),
      connectionCount: _asInt(json['connectionCount']) ?? 0,
      mutualConnectionCount: _asInt(json['mutualConnectionCount']) ?? 0,
      message: json['message']?.toString(),
    );
  }
}

/// A page of incoming requests, plus the total pending count that drives
/// the Bell badge (not necessarily the same as `requests.length` — the
/// count is of ALL pending requests, the list is just this page).
class IncomingRequestsPage {
  final int pendingCount;
  final bool hasMore;
  final List<IncomingChatRequest> requests;

  const IncomingRequestsPage({
    required this.pendingCount,
    required this.hasMore,
    required this.requests,
  });
}

/// Result of `POST /api/v1/chat/requests` or
/// `POST /api/v1/chat/requests/{id}/respond`.
class ChatRequestResult {
  final String status; // REQUEST_SENT | CONNECTED | ACCEPTED | CANCELLED
  final int? requestId;
  final int? senderId;
  final int? receiverId;
  final int? conversationId;
  final ChatConversation? conversation;

  const ChatRequestResult({
    required this.status,
    this.requestId,
    this.senderId,
    this.receiverId,
    this.conversationId,
    this.conversation,
  });

  bool get isConnected {
    final s = status.toUpperCase();
    return s == 'CONNECTED' || s == 'ACCEPTED';
  }

  factory ChatRequestResult.fromJson(Map<String, dynamic> json) {
    return ChatRequestResult(
      status: json['status']?.toString() ?? '',
      requestId: _asInt(json['requestId']),
      senderId: _asInt(json['senderId']),
      receiverId: _asInt(json['receiverId']),
      conversationId: _asInt(json['conversationId']),
      conversation: json['conversation'] is Map<String, dynamic>
          ? ChatConversation.fromJson(json['conversation'] as Map<String, dynamic>)
          : null,
    );
  }
}

int? _asInt(dynamic value) {
  if (value is int) return value;
  if (value == null) return null;
  return int.tryParse(value.toString());
}
