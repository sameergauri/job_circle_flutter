import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';

/// A saved canned reply (`GET/POST/PATCH/DELETE
/// /api/v1/chat/quick-replies`) — pure model/JSON, no business logic.
class QuickReplyModel {
  final int id;
  final String title;
  final String replyText;
  final int sortOrder;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const QuickReplyModel({
    required this.id,
    required this.title,
    required this.replyText,
    required this.sortOrder,
    this.createdAt,
    this.updatedAt,
  });

  factory QuickReplyModel.fromJson(Map<String, dynamic> json) {
    return QuickReplyModel(
      id: json['id'] is int ? json['id'] as int : 0,
      title: json['title'] ?? '',
      replyText: json['replyText'] ?? '',
      sortOrder: json['sortOrder'] is int ? json['sortOrder'] as int : 0,
      createdAt: parseUtcTimestamp(json['createdAt']),
      updatedAt: parseUtcTimestamp(json['updatedAt']),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'replyText': replyText,
    'sortOrder': sortOrder,
    'createdAt': createdAt?.toIso8601String(),
    'updatedAt': updatedAt?.toIso8601String(),
  };
}
