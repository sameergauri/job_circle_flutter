import 'package:job_circle/src/model/integrated_chat/chat_conversation_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';

/// `POST /api/v1/chat/connections/{targetUserId}/disconnect` response data.
class ChatDisconnectResult {
  final String status;
  final bool changed;
  final int? currentUserId;
  final int? targetUserId;
  final int? disconnectedByUserId;
  final DateTime? disconnectedAt;
  final int? conversationId;
  final List<int> conversationIds;
  final ChatConversation? conversation;
  final int? connectionCount;
  final int? targetConnectionCount;
  final String? message;

  const ChatDisconnectResult({
    required this.status,
    required this.changed,
    this.currentUserId,
    this.targetUserId,
    this.disconnectedByUserId,
    this.disconnectedAt,
    this.conversationId,
    this.conversationIds = const [],
    this.conversation,
    this.connectionCount,
    this.targetConnectionCount,
    this.message,
  });

  factory ChatDisconnectResult.fromJson(Map<String, dynamic> json) {
    return ChatDisconnectResult(
      status: json['status']?.toString() ?? 'DISCONNECTED',
      changed: json['changed'] == true,
      currentUserId: _asInt(json['currentUserId']),
      targetUserId: _asInt(json['targetUserId']),
      disconnectedByUserId: _asInt(json['disconnectedByUserId']),
      disconnectedAt: parseUtcTimestamp(json['disconnectedAt']),
      conversationId: _asInt(json['conversationId']),
      conversationIds: json['conversationIds'] is List
          ? (json['conversationIds'] as List)
                .map((e) => _asInt(e))
                .whereType<int>()
                .toList()
          : const [],
      conversation: json['conversation'] is Map<String, dynamic>
          ? ChatConversation.fromJson(json['conversation'] as Map<String, dynamic>)
          : null,
      connectionCount: _asInt(json['connectionCount']),
      targetConnectionCount: _asInt(json['targetConnectionCount']),
      message: json['message']?.toString(),
    );
  }
}

/// The `data` payload of a `CONNECTION_DISCONNECTED` / `CONNECTION_RECONNECTED`
/// STOMP event (sent to both participants' `/user/queue/messages`).
class ChatConnectionStatusEvent {
  final String? connectionStatus;
  final bool connected;
  final int? actorUserId;
  final int? otherUserId;
  final int? conversationId;
  final List<int> conversationIds;
  final ChatConversation? conversation;
  final int? connectionCount;
  final DateTime? changedAt;
  final String? message;

  const ChatConnectionStatusEvent({
    this.connectionStatus,
    required this.connected,
    this.actorUserId,
    this.otherUserId,
    this.conversationId,
    this.conversationIds = const [],
    this.conversation,
    this.connectionCount,
    this.changedAt,
    this.message,
  });

  factory ChatConnectionStatusEvent.fromJson(Map<String, dynamic> json) {
    return ChatConnectionStatusEvent(
      connectionStatus: json['connectionStatus']?.toString(),
      connected: json['connected'] == true,
      actorUserId: _asInt(json['actorUserId']),
      otherUserId: _asInt(json['otherUserId']),
      conversationId: _asInt(json['conversationId']),
      conversationIds: json['conversationIds'] is List
          ? (json['conversationIds'] as List)
                .map((e) => _asInt(e))
                .whereType<int>()
                .toList()
          : const [],
      conversation: json['conversation'] is Map<String, dynamic>
          ? ChatConversation.fromJson(json['conversation'] as Map<String, dynamic>)
          : null,
      connectionCount: _asInt(json['connectionCount']),
      changedAt: parseUtcTimestamp(json['changedAt']),
      message: json['message']?.toString(),
    );
  }
}

int? _asInt(dynamic value) {
  if (value is int) return value;
  if (value == null) return null;
  return int.tryParse(value.toString());
}
