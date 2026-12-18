import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/model/integrated_chat/synced_contact_model.dart';

/// One row of `GET /api/v1/chat/connections/overview` — the same shape is
/// shared across all three lists (`connections`, `receivedRequests`,
/// `sentRequests`); which fields are actually populated depends on
/// [itemType] and which list this row came from.
class ChatCircleUser {
  /// "CONNECTION" | "RECEIVED_REQUEST" | "SENT_REQUEST", as sent by the
  /// backend for this row — null is tolerated since the row's originating
  /// list already tells the caller which kind it is.
  final String? itemType;
  final int? requestId;
  final int? userId;
  final int? peerUserId;
  final int? senderId;
  final int? receiverId;
  final String fullName;
  final String? profileImageUrl;
  final String? gender;
  final String? role;
  final String? companyName;
  final String? userRole;
  final String? usertype;
  final String? city;
  final String? state;
  final String? headline;
  final String? profileHeadline;
  final LatestExperience? latestExperience;
  final LatestEducation? latestEducation;
  final String? phone;
  final String? message;
  final int? conversationId;
  final bool? connected;
  final String? connectionStatus;
  final DateTime? createdAt;
  final DateTime? respondedAt;
  final int connectionCount;
  final int mutualConnectionCount;

  const ChatCircleUser({
    this.itemType,
    this.requestId,
    this.userId,
    this.peerUserId,
    this.senderId,
    this.receiverId,
    required this.fullName,
    this.profileImageUrl,
    this.gender,
    this.role,
    this.companyName,
    this.userRole,
    this.usertype,
    this.city,
    this.state,
    this.headline,
    this.profileHeadline,
    this.latestExperience,
    this.latestEducation,
    this.phone,
    this.message,
    this.conversationId,
    this.connected,
    this.connectionStatus,
    this.createdAt,
    this.respondedAt,
    this.connectionCount = 0,
    this.mutualConnectionCount = 0,
  });

  /// The other side's user id, regardless of which specific field the
  /// backend populated for this row's [itemType] — prefers [peerUserId],
  /// then whichever of [userId]/[senderId]/[receiverId] is actually set.
  int? get otherUserId => peerUserId ?? userId ?? senderId ?? receiverId;

  /// Same fallback chain used elsewhere in this module's contact/request
  /// cards: profile headline, else latest experience, else latest
  /// education, else null.
  String? get bioLine {
    final headlineText = (headline ?? profileHeadline)?.trim();
    if (headlineText != null &&
        headlineText.isNotEmpty &&
        headlineText != 'null' &&
        headlineText != 'NULL') {
      return headlineText;
    }
    final expRole = latestExperience?.role?.trim() ?? '';
    final expCompany = latestExperience?.companyName?.trim() ?? '';
    if (expRole.isNotEmpty || expCompany.isNotEmpty) {
      return [
        expRole,
        expCompany,
      ].where((s) => s.isNotEmpty).join(' || ');
    }
    final degree = latestEducation?.degreeSpc?.trim() ?? '';
    final university = latestEducation?.university?.trim() ?? '';
    if (degree.isNotEmpty || university.isNotEmpty) {
      return degree.isNotEmpty && university.isNotEmpty
          ? '$degree from $university'
          : (degree.isNotEmpty ? degree : university);
    }
    return null;
  }

  factory ChatCircleUser.fromJson(Map<String, dynamic> json) {
    return ChatCircleUser(
      itemType: json['itemType']?.toString(),
      requestId: _asInt(json['requestId']),
      userId: _asInt(json['userId']),
      peerUserId: _asInt(json['peerUserId']),
      senderId: _asInt(json['senderId']),
      receiverId: _asInt(json['receiverId']),
      fullName: json['fullName']?.toString() ?? '',
      profileImageUrl: cleanNullableUrl(json['profileImageUrl']),
      gender: json['gender']?.toString(),
      role: json['role']?.toString(),
      companyName: json['companyName']?.toString(),
      userRole: json['userRole']?.toString(),
      usertype: json['usertype']?.toString(),
      city: json['city']?.toString(),
      state: json['state']?.toString(),
      headline: json['headline']?.toString(),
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
      phone: json['phone']?.toString(),
      message: json['message']?.toString(),
      conversationId: _asInt(json['conversationId']),
      connected: json['connected'] is bool ? json['connected'] as bool : null,
      connectionStatus: json['connectionStatus']?.toString(),
      createdAt: parseUtcTimestamp(json['createdAt']),
      respondedAt: parseUtcTimestamp(json['respondedAt']),
      connectionCount: _asInt(json['connectionCount']) ?? 0,
      mutualConnectionCount: _asInt(json['mutualConnectionCount']) ?? 0,
    );
  }
}

/// `counts` block of the overview response — drives the 3 tab badges.
class ConnectionsOverviewCounts {
  final int connectionsCount;
  final int receivedCount;
  final int sentCount;

  const ConnectionsOverviewCounts({
    this.connectionsCount = 0,
    this.receivedCount = 0,
    this.sentCount = 0,
  });

  factory ConnectionsOverviewCounts.fromJson(Map<String, dynamic> json) =>
      ConnectionsOverviewCounts(
        connectionsCount: _asInt(json['connectionsCount']) ?? 0,
        receivedCount: _asInt(json['receivedCount']) ?? 0,
        sentCount: _asInt(json['sentCount']) ?? 0,
      );
}

/// One tab's pagination metadata — `connectionsPage`/`receivedPage`/
/// `sentPage` in the overview response.
class ConnectionsPageMeta {
  final int page;
  final int size;
  final bool hasMore;
  final int? totalElements;

  const ConnectionsPageMeta({
    required this.page,
    required this.size,
    required this.hasMore,
    this.totalElements,
  });

  factory ConnectionsPageMeta.fromJson(Map<String, dynamic> json) =>
      ConnectionsPageMeta(
        page: _asInt(json['page']) ?? 0,
        size: _asInt(json['size']) ?? 0,
        hasMore: json['hasMore'] == true,
        totalElements: _asInt(json['totalElements']),
      );
}

/// `GET /api/v1/chat/connections/overview`'s full `data` payload.
class ConnectionsOverviewResponse {
  final String tab;
  final String? q;
  final ConnectionsOverviewCounts counts;
  final List<ChatCircleUser> connections;
  final List<ChatCircleUser> receivedRequests;
  final List<ChatCircleUser> sentRequests;
  final ConnectionsPageMeta? connectionsPage;
  final ConnectionsPageMeta? receivedPage;
  final ConnectionsPageMeta? sentPage;

  const ConnectionsOverviewResponse({
    required this.tab,
    this.q,
    required this.counts,
    this.connections = const [],
    this.receivedRequests = const [],
    this.sentRequests = const [],
    this.connectionsPage,
    this.receivedPage,
    this.sentPage,
  });

  factory ConnectionsOverviewResponse.fromJson(Map<String, dynamic> json) {
    List<ChatCircleUser> parseList(dynamic value) {
      if (value is! List) return const [];
      return value
          .whereType<Map>()
          .map((e) => ChatCircleUser.fromJson(e.cast<String, dynamic>()))
          .toList();
    }

    ConnectionsPageMeta? parsePage(dynamic value) => value is Map
        ? ConnectionsPageMeta.fromJson(value as Map<String, dynamic>)
        : null;

    return ConnectionsOverviewResponse(
      tab: json['tab']?.toString() ?? 'ALL',
      q: json['q']?.toString(),
      counts: json['counts'] is Map
          ? ConnectionsOverviewCounts.fromJson(
              json['counts'] as Map<String, dynamic>,
            )
          : const ConnectionsOverviewCounts(),
      connections: parseList(json['connections']),
      receivedRequests: parseList(json['receivedRequests']),
      sentRequests: parseList(json['sentRequests']),
      connectionsPage: parsePage(json['connectionsPage']),
      receivedPage: parsePage(json['receivedPage']),
      sentPage: parsePage(json['sentPage']),
    );
  }

  /// Used by the `CONNECTIONS_CHANGED` socket handler to apply the fresh
  /// badge counts instantly, ahead of the follow-up re-fetch filling in the
  /// lists themselves.
  ConnectionsOverviewResponse copyWithCounts(
    ConnectionsOverviewCounts newCounts,
  ) {
    return ConnectionsOverviewResponse(
      tab: tab,
      q: q,
      counts: newCounts,
      connections: connections,
      receivedRequests: receivedRequests,
      sentRequests: sentRequests,
      connectionsPage: connectionsPage,
      receivedPage: receivedPage,
      sentPage: sentPage,
    );
  }
}

int? _asInt(dynamic value) {
  if (value is int) return value;
  if (value == null) return null;
  return int.tryParse(value.toString());
}
