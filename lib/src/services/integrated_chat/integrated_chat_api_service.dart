import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/enum.dart';
import 'package:job_circle/src/model/integrated_chat/chat_conversation_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/model/integrated_chat/chat_media_upload_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_presence_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_request_model.dart';
import 'package:job_circle/src/services/auth/token_refresh_service.dart';
import 'package:job_circle/src/utils/shared_preference/shared_preference.dart';

const _kRestTimeout = Duration(seconds: 30);

/// Pure REST transport for the integrated chat feature — no ChangeNotifier,
/// no BuildContext. Unlike the rest of this app's services, this backend
/// requires an explicit `Authorization: Bearer <token>` header on every
/// call (REST and STOMP both) — it is never added automatically, so every
/// request here goes through [_authHeaders].
class IntegratedChatApiService {
  /// Builds the auth header every request needs. Reads the token fresh each
  /// call (not cached) since it can be refreshed after a re-login.
  static Map<String, String> _authHeaders({Map<String, String>? extra}) {
    final token = SharedPrefsHelper.getString(ESharedPreferences.user_token);
    return {
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
      ...?extra,
    };
  }

  /// Public so UI code can attach the same auth header to
  /// `Image.network(url, headers: ...)` — this backend's file endpoints also
  /// require the bearer token.
  static Map<String, String> authHeadersForMedia() => _authHeaders();

  /// Runs [request] (which must build fresh headers via [_authHeaders] each
  /// time it's called, since that's what picks up a refreshed token) and,
  /// on a 401, silently refreshes the access token and retries exactly
  /// once. If the refresh itself fails, the original 401 response is
  /// returned as-is so existing error handling (e.g. the 401/403 string
  /// check in IntegratedChatProvider.loadConversations) still applies.
  static Future<http.Response> _sendWithRefresh(
    Future<http.Response> Function() request,
  ) async {
    final response = await request();
    if (response.statusCode != 401) return response;
    final refreshed = await TokenRefreshService.refreshAccessToken();
    if (!refreshed) return response;
    return request();
  }

  /// Some mediaUrls the backend returns are relative to its own host (e.g.
  /// "/api/v1/chat/files/1/xyz.jpg") rather than absolute. Sent back to
  /// `/app/chat.send` verbatim they're fine — that's the exact value the
  /// backend issued — but Image.network/download need a real absolute URL,
  /// or they fail trying to resolve a server path as a local file. Only
  /// for display/download; never changes what gets sent.
  static String resolveMediaUrl(String url) {
    if (url.isEmpty || url.startsWith('http://') || url.startsWith('https://')) {
      return url;
    }
    return url.startsWith('/')
        ? '${GlobalConstants.integratedChatMediaHostUrl}$url'
        : '${GlobalConstants.integratedChatMediaHostUrl}/$url';
  }

  static Map<String, dynamic> _unwrap(http.Response response) {
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) return decoded;
    return {'resultData': decoded};
  }

  /// Pulls the actual item list out of a paginated payload. The backend
  /// returns a Spring Data `Page` under resultData/data — the real list is
  /// nested one level deeper, under `content` (Spring's own field name for
  /// it), not resultData/data directly.
  static List _extractList(dynamic value) {
    if (value is List) return value;
    if (value is Map) {
      for (final key in ['content', 'items', 'list', 'data']) {
        final nested = value[key];
        if (nested is List) return nested;
      }
    }
    return [];
  }

  static Future<ChatConversation> createOrGetDirectConversation({
    required int currentUserId,
    required int targetUserId,
    int? jobId,
  }) async {
    final response = await _sendWithRefresh(
      () => http
          .post(
            Uri.parse(GlobalConstants.integratedChatDirectConversationUrl),
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode({
              'currentUserId': currentUserId,
              'targetUserId': targetUserId,
              if (jobId != null) 'jobId': jobId,
            }),
          )
          .timeout(_kRestTimeout),
    );

    if (response.statusCode == 200 || response.statusCode == 201) {
      final decoded = _unwrap(response);
      final data = decoded['resultData'] ?? decoded['data'] ?? decoded;
      return ChatConversation.fromJson(data as Map<String, dynamic>);
    }
    throw Exception(
      'Failed to start conversation. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  static Future<List<ChatConversation>> getConversations({
    required int currentUserId,
    int page = 0,
    int size = 20,
  }) async {
    final uri = Uri.parse(GlobalConstants.integratedChatConversationsUrl)
        .replace(
          queryParameters: {
            'userId': currentUserId.toString(),
            'page': page.toString(),
            'size': size.toString(),
          },
        );

    final response = await _sendWithRefresh(
      () => http
          .get(uri, headers: _authHeaders(extra: {'Accept': '*/*'}))
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final list = _extractList(decoded['resultData'] ?? decoded['data']);
      return list
          .map((e) => ChatConversation.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw Exception(
      'Failed to load conversations. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  static Future<List<ChatMessage>> getMessages({
    required int conversationId,
    int page = 0,
    int size = 30,
  }) async {
    final uri =
        Uri.parse(
          '${GlobalConstants.integratedChatConversationUrl}$conversationId/messages',
        ).replace(
          queryParameters: {'page': page.toString(), 'size': size.toString()},
        );

    final response = await _sendWithRefresh(
      () => http
          .get(uri, headers: _authHeaders(extra: {'Accept': '*/*'}))
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final list = _extractList(decoded['resultData'] ?? decoded['data']);
      return list
          .map((e) => ChatMessage.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw Exception(
      'Failed to load messages. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// REST fallback for `/app/chat.send`: used when the socket doesn't
  /// confirm a send within the timeout, or errors out. Sent with the SAME
  /// `clientMessageId` the socket attempt used — the backend is idempotent
  /// on it, so this can never create a duplicate even if the socket attempt
  /// actually did land.
  static Future<ChatMessage> sendMessageViaRest(ChatMessage message) async {
    final uri = Uri.parse(
      '${GlobalConstants.integratedChatConversationUrl}${message.conversationId}/messages',
    );
    final response = await _sendWithRefresh(
      () => http
          .post(
            uri,
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode(message.toSendPayload()),
          )
          .timeout(_kRestTimeout),
    );

    if (response.statusCode == 200 || response.statusCode == 201) {
      final decoded = _unwrap(response);
      final data = decoded['resultData'] ?? decoded['data'] ?? decoded;
      return ChatMessage.fromJson(data as Map<String, dynamic>);
    }
    throw Exception(
      'Failed to send message. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  static Future<void> markConversationRead({
    required int conversationId,
    required int currentUserId,
  }) async {
    final uri = Uri.parse(
      '${GlobalConstants.integratedChatConversationUrl}$conversationId/read',
    ).replace(queryParameters: {'userId': currentUserId.toString()});

    await _sendWithRefresh(
      () => http
          .post(uri, headers: _authHeaders(extra: {'Accept': '*/*'}))
          .timeout(_kRestTimeout),
    );
  }

  static Future<ChatPresence> getUserPresence(int userId) async {
    final uri = Uri.parse(
      '${GlobalConstants.integratedChatUserPresenceUrl}$userId/presence',
    );
    final response = await _sendWithRefresh(
      () => http
          .get(uri, headers: _authHeaders(extra: {'Accept': '*/*'}))
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data =
          (decoded['resultData'] ?? decoded['data'] ?? decoded)
              as Map<String, dynamic>;
      return ChatPresence.fromJson(data);
    }
    throw Exception(
      'Failed to load presence. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// Uploads a picked file as a chat attachment. `onProgress` is best-effort:
  /// package:http doesn't expose real upload progress for a
  /// MultipartRequest, so it only fires at start (0/total) and finish
  /// (total/total) — enough to drive an indeterminate progress indicator.
  static Future<ChatMediaUpload> uploadAttachment({
    required int conversationId,
    required File file,
    required MessageType messageType,
    void Function(int sent, int total)? onProgress,
  }) async {
    final total = await file.length();
    onProgress?.call(0, total);

    // Must be the conversation-scoped upload endpoint, NOT a generic one —
    // the backend ties the returned mediaUrl to this exact conversationId,
    // and /app/chat.send rejects a mediaUrl that wasn't issued for the
    // conversation it's being sent into ("mediaUrl must come from the chat
    // upload API").
    Future<http.Response> doUpload() async {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse(
          '${GlobalConstants.integratedChatConversationUrl}$conversationId/upload',
        ),
      );
      request.headers.addAll(_authHeaders());
      request.files.add(await http.MultipartFile.fromPath('file', file.path));

      // Large videos/APKs on mobile data need real headroom, not the short
      // timeout used for ordinary JSON calls.
      final streamedResponse = await request.send().timeout(
        const Duration(minutes: 5),
      );
      return http.Response.fromStream(streamedResponse);
    }

    final response = await _sendWithRefresh(doUpload);
    onProgress?.call(total, total);

    if (response.statusCode == 200 || response.statusCode == 201) {
      final decoded = _unwrap(response);
      final data =
          (decoded['resultData'] ?? decoded['data'] ?? decoded)
              as Map<String, dynamic>;
      return ChatMediaUpload.fromJson(data, messageType);
    }
    throw Exception(
      'Failed to upload attachment. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// Downloads a chat attachment to local storage, returning the saved
  /// file's path so the caller can open it (e.g. with `open_file`).
  static Future<File> downloadFile({
    required String mediaUrl,
    required String savePath,
  }) async {
    final response = await _sendWithRefresh(
      () => http
          .get(Uri.parse(mediaUrl), headers: _authHeaders())
          .timeout(const Duration(minutes: 5)),
    );
    if (response.statusCode != 200) {
      throw Exception(
        'Failed to download file. Status: ${response.statusCode}',
      );
    }
    final file = File(savePath);
    await file.create(recursive: true);
    await file.writeAsBytes(response.bodyBytes);
    return file;
  }

  /// Submits device phone numbers for backend matching. Chunked at 2000
  /// per call (comfortably under the backend's 5000-per-request limit) so
  /// a huge phonebook never sends one oversized request; returns every
  /// chunk's `matches[]` merged into one list.
  static Future<List<Map<String, dynamic>>> syncContacts(
    List<String> phones,
  ) async {
    final deduped = phones.toSet().toList();
    final matches = <Map<String, dynamic>>[];
    for (var i = 0; i < deduped.length; i += 2000) {
      final end = (i + 2000 < deduped.length) ? i + 2000 : deduped.length;
      final chunk = deduped.sublist(i, end);
      final response = await _sendWithRefresh(
        () => http
            .post(
              Uri.parse(GlobalConstants.integratedChatContactsSyncUrl),
              headers: _authHeaders(
                extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
              ),
              body: jsonEncode({'phones': chunk}),
            )
            .timeout(_kRestTimeout),
      );
      if (response.statusCode != 200) {
        throw Exception(
          'Failed to sync contacts. Status: ${response.statusCode}, Body: ${response.body}',
        );
      }
      final decoded = _unwrap(response);
      final data = decoded['resultData'] ?? decoded['data'] ?? decoded;
      final list = _extractList(data is Map ? data['matches'] : null);
      matches.addAll(list.cast<Map<String, dynamic>>());
    }
    return matches;
  }

  /// `POST /api/v1/chat/requests` — sends a chat request to [receiverId].
  static Future<ChatRequestResult> sendChatRequest(int receiverId) async {
    final response = await _sendWithRefresh(
      () => http
          .post(
            Uri.parse(GlobalConstants.integratedChatRequestsUrl),
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode({'receiverId': receiverId}),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200 || response.statusCode == 201) {
      final decoded = _unwrap(response);
      final data = decoded['resultData'] ?? decoded['data'] ?? decoded;
      return ChatRequestResult.fromJson(data as Map<String, dynamic>);
    }
    throw Exception(
      'Failed to send chat request. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `GET /api/v1/chat/requests/incoming` — pending requests sent TO the
  /// signed-in user, plus the total pending count that drives the Bell
  /// badge.
  static Future<IncomingRequestsPage> getIncomingRequests({
    int page = 0,
    int size = 50,
  }) async {
    final uri = Uri.parse(GlobalConstants.integratedChatIncomingRequestsUrl)
        .replace(
          queryParameters: {'page': page.toString(), 'size': size.toString()},
        );
    final response = await _sendWithRefresh(
      () => http
          .get(uri, headers: _authHeaders(extra: {'Accept': '*/*'}))
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data =
          (decoded['resultData'] ?? decoded['data'] ?? decoded)
              as Map<String, dynamic>;
      final list = _extractList(data['requests']);
      return IncomingRequestsPage(
        pendingCount: data['pendingCount'] is int ? data['pendingCount'] as int : 0,
        hasMore: data['hasMore'] == true,
        requests: list
            .map((e) => IncomingChatRequest.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
    }
    throw Exception(
      'Failed to load chat requests. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `POST /api/v1/chat/requests/{requestId}/respond` with
  /// `{"action": "ACCEPT"}` or `{"action": "CANCEL"}`.
  static Future<ChatRequestResult> respondToChatRequest({
    required int requestId,
    required bool accept,
  }) async {
    final uri = Uri.parse(
      '${GlobalConstants.integratedChatRequestUrl}$requestId/respond',
    );
    final response = await _sendWithRefresh(
      () => http
          .post(
            uri,
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode({'action': accept ? 'ACCEPT' : 'CANCEL'}),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200 || response.statusCode == 201) {
      final decoded = _unwrap(response);
      final data = decoded['resultData'] ?? decoded['data'] ?? decoded;
      return ChatRequestResult.fromJson(data as Map<String, dynamic>);
    }
    throw Exception(
      'Failed to respond to chat request. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }
}
