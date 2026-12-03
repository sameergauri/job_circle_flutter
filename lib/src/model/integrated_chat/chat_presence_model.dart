class ChatPresence {
  final bool online;
  final DateTime? lastSeenAt;

  ChatPresence({required this.online, this.lastSeenAt});

  factory ChatPresence.fromJson(Map<String, dynamic> json) {
    return ChatPresence(
      online: json['online'] == true,
      lastSeenAt: DateTime.tryParse(json['lastSeenAt']?.toString() ?? ''),
    );
  }
}
