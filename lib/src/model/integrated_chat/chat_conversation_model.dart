import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_reaction_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_participant_model.dart';

class ChatConversation {
  final int id;
  final ConversationType conversationType;
  final String? title; // only meaningful for GROUP
  final int? jobId;
  final String? lastMessagePreview;
  final MessageType? lastMessageType;
  final DateTime? lastMessageAt;
  final int unreadCount;
  final List<ChatParticipant> participants;
  final bool favorite;
  final bool pinned;
  final DateTime? pinnedAt;

  /// Id, sender, and delivery status of [lastMessagePreview] — used to show
  /// the same Sent/Delivered/Read ticks on the inbox row's preview that
  /// show inside the chat detail screen, only when this user sent it.
  /// [lastMessageId] also confirms a live `STATUS` event is actually about
  /// this conversation's current last message, not a stale earlier one.
  /// All three are null together exactly when there's no visible last
  /// message (empty or cleared chat).
  final int? lastMessageId;
  final int? lastMessageSenderId;
  final MessageStatus? lastMessageStatus;

  /// True when [lastMessagePreview] is actually standing in for a message
  /// that was deleted for everyone — the inbox tile shows "You
  /// deleted this message"/"This message was deleted" with a muted block
  /// icon instead of the normal preview + delivery ticks. Reset to false
  /// whenever a new message arrives or the chat is cleared.
  final bool lastMessageDeletedForEveryone;

  /// When set, this overlays [lastMessagePreview] in the inbox row (e.g.
  /// "You reacted 👍 to ...") until a new message arrives or the reaction
  /// is removed — never changes sort order or [unreadCount].
  final LastReactionInfo? lastReaction;
  final String? lastReactionPreview;

  /// "MALE" / "FEMALE" / "OTHER" / null — only populated for DIRECT chats;
  /// used only to pick a fallback avatar icon when there's no profile
  /// image. Prefer [displayGender] over reading this directly.
  final String? otherUserGender;

  /// Disconnect/reconnect state — null/"CONNECTED" for a normal DIRECT
  /// chat (and always null for GROUP). Once either side disconnects,
  /// [canSendMessage] and [canViewProfile] go false but the conversation
  /// and its messages stay exactly where they are; reconnecting (a new
  /// request, accepted) flips them back to true on this SAME conversation.
  final bool? connected;
  final String? connectionStatus;
  final String? connectionStatusMessage;
  final int? disconnectedByUserId;
  final DateTime? disconnectedAt;
  final bool canSendMessage;
  final bool canViewProfile;

  /// Unknown/unavailable peer handling (`FLUTTER_UNKNOWN_USER_CONTRACT`) —
  /// all null for GROUP conversations, and for DIRECT ones from older
  /// payloads that don't send this block yet.
  ///
  /// [peerExists]: false only when the `users` row backing the other side
  /// is missing entirely. [peerActive]: true only when
  /// [peerAccountStatus] == "ACTIVE"; null (not false) means the backend
  /// didn't say — [isDirectUnavailable] deliberately treats that as
  /// "available" rather than guessing unavailable.
  final bool? peerExists;
  final bool? peerActive;
  final String? peerAccountStatus; // ACTIVE | DELETED | BLOCKED | INACTIVE
  final String? unavailableReason;

  /// Top-level mirrors of the other side's name/photo for a DIRECT chat,
  /// present once the backend ships this contract — preferred over the
  /// participant-derived value only when the peer is unavailable (see
  /// [displayTitle]/[displayAvatar]), so an already-working active-user
  /// chat keeps reading from the participant list exactly as before.
  final String? otherUserName;
  final String? otherUserProfileImageUrl;

  ChatConversation({
    required this.id,
    required this.conversationType,
    this.title,
    this.jobId,
    this.lastMessagePreview,
    this.lastMessageType,
    this.lastMessageAt,
    this.unreadCount = 0,
    this.participants = const [],
    this.favorite = false,
    this.pinned = false,
    this.pinnedAt,
    this.lastMessageId,
    this.lastMessageSenderId,
    this.lastMessageStatus,
    this.lastMessageDeletedForEveryone = false,
    this.lastReaction,
    this.lastReactionPreview,
    this.otherUserGender,
    this.connected,
    this.connectionStatus,
    this.connectionStatusMessage,
    this.disconnectedByUserId,
    this.disconnectedAt,
    this.canSendMessage = true,
    this.canViewProfile = true,
    this.peerExists,
    this.peerActive,
    this.peerAccountStatus,
    this.unavailableReason,
    this.otherUserName,
    this.otherUserProfileImageUrl,
  });

  /// True only for a DIRECT conversation whose other side is confirmed
  /// unavailable (`peerActive == false`) — a missing/null [peerActive]
  /// (older payloads, or GROUP chats where it's always null) is never
  /// treated as unavailable.
  bool get isDirectUnavailable =>
      conversationType == ConversationType.direct && peerActive == false;

  factory ChatConversation.fromJson(Map<String, dynamic> json) {
    return ChatConversation(
      id: json['id'] ?? 0,
      conversationType: ConversationType.fromApi(json['conversationType']),
      title: json['title'],
      jobId: json['jobId'],
      lastMessagePreview: json['lastMessagePreview'],
      lastMessageType: json['lastMessageType'] != null
          ? MessageType.fromApi(json['lastMessageType'])
          : null,
      lastMessageAt: parseUtcTimestamp(json['lastMessageAt']),
      unreadCount: json['unreadCount'] ?? 0,
      participants: (json['participants'] as List? ?? [])
          .map((p) => ChatParticipant.fromJson(p as Map<String, dynamic>))
          .toList(),
      favorite: json['favorite'] == true,
      pinned: json['pinned'] == true,
      pinnedAt: parseUtcTimestamp(json['pinnedAt']),
      lastMessageId: json['lastMessageId'],
      lastMessageSenderId: json['lastMessageSenderId'],
      lastMessageStatus: json['lastMessageStatus'] != null
          ? MessageStatus.fromApi(json['lastMessageStatus']?.toString())
          : null,
      lastMessageDeletedForEveryone:
          json['lastMessageDeletedForEveryone'] == true,
      lastReaction: json['lastReaction'] is Map<String, dynamic>
          ? LastReactionInfo.fromJson(json['lastReaction'] as Map<String, dynamic>)
          : null,
      lastReactionPreview: json['lastReactionPreview']?.toString(),
      otherUserGender: json['otherUserGender']?.toString(),
      connected: json['connected'] is bool ? json['connected'] as bool : null,
      connectionStatus: json['connectionStatus']?.toString(),
      connectionStatusMessage: json['connectionStatusMessage']?.toString(),
      disconnectedByUserId: json['disconnectedByUserId'] is int
          ? json['disconnectedByUserId'] as int
          : int.tryParse(json['disconnectedByUserId']?.toString() ?? ''),
      disconnectedAt: parseUtcTimestamp(json['disconnectedAt']),
      canSendMessage: json['canSendMessage'] == null
          ? true
          : json['canSendMessage'] == true,
      canViewProfile: json['canViewProfile'] == null
          ? true
          : json['canViewProfile'] == true,
      peerExists: json['peerExists'] is bool ? json['peerExists'] as bool : null,
      peerActive: json['peerActive'] is bool ? json['peerActive'] as bool : null,
      peerAccountStatus: json['peerAccountStatus']?.toString(),
      unavailableReason: json['unavailableReason']?.toString(),
      otherUserName: json['otherUserName']?.toString(),
      otherUserProfileImageUrl: cleanNullableUrl(json['otherUserProfileImageUrl']),
    );
  }

  /// For a DIRECT conversation, the other side's participant record (the one
  /// that isn't the signed-in user). Returns null for GROUP conversations or
  /// if the participant list hasn't loaded yet.
  ChatParticipant? otherParticipant(int currentUserId) {
    if (conversationType != ConversationType.direct) return null;
    for (final p in participants) {
      if (p.userId != currentUserId) return p;
    }
    return participants.isNotEmpty ? participants.first : null;
  }

  String displayTitle(int currentUserId) {
    if (conversationType == ConversationType.group) {
      return (title == null || title!.isEmpty) ? 'Group Chat' : title!;
    }
    if (isDirectUnavailable) return otherUserName ?? 'Unknown User';
    return otherParticipant(currentUserId)?.name ?? 'Unknown';
  }

  String? displayAvatar(int currentUserId) {
    if (conversationType == ConversationType.group) return null;
    // Never show a real (possibly stale) photo for an unavailable peer —
    // render the neutral placeholder [ChatAvatar] falls back to instead.
    if (isDirectUnavailable) return null;
    return otherParticipant(currentUserId)?.profileImageUrl;
  }

  /// "MALE" / "FEMALE" / "OTHER" / null for the other side of a DIRECT chat
  /// — null for GROUP chats (same as [displayAvatar]). Prefers the
  /// conversation-level [otherUserGender] (always present when the backend
  /// sends it) and falls back to the matching participant's own gender.
  String? displayGender(int currentUserId) {
    if (conversationType == ConversationType.group) return null;
    // No gender-based fallback icon either for an unavailable peer — only
    // the neutral placeholder.
    if (isDirectUnavailable) return null;
    return otherUserGender ?? otherParticipant(currentUserId)?.gender;
  }

  ChatConversation copyWith({
    String? lastMessagePreview,
    MessageType? lastMessageType,
    DateTime? lastMessageAt,
    int? unreadCount,
    List<ChatParticipant>? participants,
    bool? favorite,
    bool? pinned,
    DateTime? pinnedAt,
    bool clearPinnedAt = false,
    int? lastMessageId,
    int? lastMessageSenderId,
    MessageStatus? lastMessageStatus,
    bool? lastMessageDeletedForEveryone,
    bool clearLastMessage = false,
    LastReactionInfo? lastReaction,
    String? lastReactionPreview,
    bool clearLastReaction = false,
    bool? connected,
    String? connectionStatus,
    String? connectionStatusMessage,
    bool clearConnectionStatusMessage = false,
    int? disconnectedByUserId,
    DateTime? disconnectedAt,
    bool? canSendMessage,
    bool? canViewProfile,
  }) {
    return ChatConversation(
      id: id,
      conversationType: conversationType,
      title: title,
      jobId: jobId,
      lastMessagePreview: clearLastMessage
          ? null
          : (lastMessagePreview ?? this.lastMessagePreview),
      lastMessageType: clearLastMessage
          ? null
          : (lastMessageType ?? this.lastMessageType),
      lastMessageAt: clearLastMessage
          ? null
          : (lastMessageAt ?? this.lastMessageAt),
      unreadCount: unreadCount ?? this.unreadCount,
      participants: participants ?? this.participants,
      favorite: favorite ?? this.favorite,
      pinned: pinned ?? this.pinned,
      pinnedAt: clearPinnedAt ? null : (pinnedAt ?? this.pinnedAt),
      lastMessageId: clearLastMessage
          ? null
          : (lastMessageId ?? this.lastMessageId),
      lastMessageSenderId: clearLastMessage
          ? null
          : (lastMessageSenderId ?? this.lastMessageSenderId),
      lastMessageStatus: clearLastMessage
          ? null
          : (lastMessageStatus ?? this.lastMessageStatus),
      lastMessageDeletedForEveryone: clearLastMessage
          ? false
          : (lastMessageDeletedForEveryone ??
                this.lastMessageDeletedForEveryone),
      lastReaction: (clearLastMessage || clearLastReaction)
          ? null
          : (lastReaction ?? this.lastReaction),
      lastReactionPreview: (clearLastMessage || clearLastReaction)
          ? null
          : (lastReactionPreview ?? this.lastReactionPreview),
      otherUserGender: otherUserGender,
      connected: connected ?? this.connected,
      connectionStatus: connectionStatus ?? this.connectionStatus,
      connectionStatusMessage: clearConnectionStatusMessage
          ? null
          : (connectionStatusMessage ?? this.connectionStatusMessage),
      disconnectedByUserId: disconnectedByUserId ?? this.disconnectedByUserId,
      disconnectedAt: disconnectedAt ?? this.disconnectedAt,
      canSendMessage: canSendMessage ?? this.canSendMessage,
      canViewProfile: canViewProfile ?? this.canViewProfile,
      peerExists: peerExists,
      peerActive: peerActive,
      peerAccountStatus: peerAccountStatus,
      unavailableReason: unavailableReason,
      otherUserName: otherUserName,
      otherUserProfileImageUrl: otherUserProfileImageUrl,
    );
  }
}
