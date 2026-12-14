import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';

/// A user-defined chat filter/list (`GET/POST /api/v1/chat/labels`,
/// `DELETE /api/v1/chat/labels/{id}`) — pure model/JSON, no business logic.
/// Rendered as a tab after the built-in All/Unread/Favourite tabs on
/// [IntegratedChatListScreen].
class ChatLabel {
  final int id;
  final String name;
  final int sortOrder;
  final List<int> conversationIds;
  final int conversationCount;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const ChatLabel({
    required this.id,
    required this.name,
    required this.sortOrder,
    required this.conversationIds,
    required this.conversationCount,
    this.createdAt,
    this.updatedAt,
  });

  factory ChatLabel.fromJson(Map<String, dynamic> json) {
    final ids = (json['conversationIds'] as List? ?? const [])
        .map((e) => e is int ? e : int.tryParse(e.toString()) ?? 0)
        .toList();
    return ChatLabel(
      id: json['id'] is int ? json['id'] as int : 0,
      name: json['name']?.toString() ?? '',
      sortOrder: json['sortOrder'] is int ? json['sortOrder'] as int : 0,
      conversationIds: ids,
      conversationCount: json['conversationCount'] is int
          ? json['conversationCount'] as int
          : ids.length,
      createdAt: parseUtcTimestamp(json['createdAt']),
      updatedAt: parseUtcTimestamp(json['updatedAt']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'sortOrder': sortOrder,
    'conversationIds': conversationIds,
    'conversationCount': conversationCount,
    'createdAt': createdAt?.toIso8601String(),
    'updatedAt': updatedAt?.toIso8601String(),
  };

  ChatLabel copyWith({
    String? name,
    int? sortOrder,
    List<int>? conversationIds,
    int? conversationCount,
  }) {
    return ChatLabel(
      id: id,
      name: name ?? this.name,
      sortOrder: sortOrder ?? this.sortOrder,
      conversationIds: conversationIds ?? this.conversationIds,
      conversationCount: conversationCount ?? this.conversationCount,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }
}

/// Result of `PUT /api/v1/chat/conversations/{conversationId}/labels` —
/// the exact label set for that one conversation, plus every label (with
/// updated `conversationIds`) so the caller can replace its local list.
class ChatLabelAssignmentResponse {
  final int conversationId;
  final List<int> labelIds;
  final List<ChatLabel> labels;

  const ChatLabelAssignmentResponse({
    required this.conversationId,
    required this.labelIds,
    required this.labels,
  });

  factory ChatLabelAssignmentResponse.fromJson(Map<String, dynamic> json) {
    return ChatLabelAssignmentResponse(
      conversationId: json['conversationId'] is int
          ? json['conversationId'] as int
          : int.tryParse(json['conversationId']?.toString() ?? '') ?? 0,
      labelIds: (json['labelIds'] as List? ?? const [])
          .map((e) => e is int ? e : int.tryParse(e.toString()) ?? 0)
          .toList(),
      labels: (json['labels'] as List? ?? const [])
          .map((e) => ChatLabel.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// Result of `PUT /api/v1/chat/labels/assignments` (bulk add/remove across
/// multiple chats at once) — `conversationLabelIds` maps each touched
/// conversationId to its resulting label id list.
class ChatLabelBulkAssignmentResponse {
  final List<int> conversationIds;
  final Map<int, List<int>> conversationLabelIds;
  final List<ChatLabel> labels;

  const ChatLabelBulkAssignmentResponse({
    required this.conversationIds,
    required this.conversationLabelIds,
    required this.labels,
  });

  factory ChatLabelBulkAssignmentResponse.fromJson(Map<String, dynamic> json) {
    final rawMap = json['conversationLabelIds'] as Map? ?? const {};
    final map = <int, List<int>>{};
    rawMap.forEach((key, value) {
      final conversationId = key is int ? key : int.tryParse(key.toString());
      if (conversationId == null) return;
      map[conversationId] = (value as List? ?? const [])
          .map((e) => e is int ? e : int.tryParse(e.toString()) ?? 0)
          .toList();
    });
    return ChatLabelBulkAssignmentResponse(
      conversationIds: (json['conversationIds'] as List? ?? const [])
          .map((e) => e is int ? e : int.tryParse(e.toString()) ?? 0)
          .toList(),
      conversationLabelIds: map,
      labels: (json['labels'] as List? ?? const [])
          .map((e) => ChatLabel.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// Result of `DELETE /api/v1/chat/labels/{labelId}` — the label itself is
/// gone, but [unlinkedConversationCount] conversations/messages it used to
/// tag are left completely untouched.
class ChatLabelDeleteResponse {
  final int id;
  final bool deleted;
  final int unlinkedConversationCount;

  const ChatLabelDeleteResponse({
    required this.id,
    required this.deleted,
    required this.unlinkedConversationCount,
  });

  factory ChatLabelDeleteResponse.fromJson(Map<String, dynamic> json) {
    return ChatLabelDeleteResponse(
      id: json['id'] is int ? json['id'] as int : 0,
      deleted: json['deleted'] == true,
      unlinkedConversationCount: json['unlinkedConversationCount'] is int
          ? json['unlinkedConversationCount'] as int
          : 0,
    );
  }
}
