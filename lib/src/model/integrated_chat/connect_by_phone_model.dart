import 'package:job_circle/src/model/integrated_chat/chat_conversation_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';

/// What `POST /api/v1/chat/connect-by-phone` decided to do with the given
/// phone number.
enum ConnectByPhoneAction {
  /// Already connected — a conversation already exists (or was created)
  /// and should just be opened.
  openChat,

  /// A new (or still-pending) request was sent to this phone's owner.
  requestSent,

  /// This phone's owner already sent the current user a request.
  requestReceived;

  static ConnectByPhoneAction fromApi(String? value) {
    switch ((value ?? '').toUpperCase()) {
      case 'OPEN_CHAT':
        return ConnectByPhoneAction.openChat;
      case 'REQUEST_RECEIVED':
        return ConnectByPhoneAction.requestReceived;
      case 'REQUEST_SENT':
      default:
        return ConnectByPhoneAction.requestSent;
    }
  }
}

/// Result of `POST /api/v1/chat/connect-by-phone` — pure model/JSON, no
/// business logic. Drives the Job Detail page's Chat button: connect to
/// any user purely by phone number, without needing an existing synced
/// contact or conversation first.
class ConnectByPhoneResponse {
  final ConnectByPhoneAction action;
  final int targetUserId;
  final String? targetName;
  final String? targetProfileImageUrl;
  final int? targetUsertype;
  final String? normalizedPhone;
  final bool alreadyPending;
  final int? requestId;
  final DateTime? requestCreatedAt;
  final int? conversationId;
  final ChatConversation? conversation;

  const ConnectByPhoneResponse({
    required this.action,
    required this.targetUserId,
    this.targetName,
    this.targetProfileImageUrl,
    this.targetUsertype,
    this.normalizedPhone,
    this.alreadyPending = false,
    this.requestId,
    this.requestCreatedAt,
    this.conversationId,
    this.conversation,
  });

  factory ConnectByPhoneResponse.fromJson(Map<String, dynamic> json) {
    return ConnectByPhoneResponse(
      action: ConnectByPhoneAction.fromApi(json['action']?.toString()),
      targetUserId: _asInt(json['targetUserId']) ?? 0,
      targetName: json['targetName']?.toString(),
      targetProfileImageUrl: cleanNullableUrl(json['targetProfileImageUrl']),
      targetUsertype: _asInt(json['targetUsertype']),
      normalizedPhone: json['normalizedPhone']?.toString(),
      alreadyPending: json['alreadyPending'] == true,
      requestId: _asInt(json['requestId']),
      requestCreatedAt: parseUtcTimestamp(json['requestCreatedAt']),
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
