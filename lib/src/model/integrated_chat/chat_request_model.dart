import 'package:job_circle/src/model/integrated_chat/chat_conversation_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';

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

  const IncomingChatRequest({
    required this.requestId,
    required this.senderId,
    required this.senderName,
    this.senderMobile,
    this.senderRole,
    this.senderUsertype,
    this.senderProfileImageUrl,
    required this.createdAt,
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
      createdAt:
          DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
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
