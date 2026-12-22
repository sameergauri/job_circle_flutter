// ignore_for_file: use_null_aware_elements

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/enum.dart';
import 'package:job_circle/src/model/integrated_chat/chat_connection_models.dart';
import 'package:job_circle/src/model/integrated_chat/chat_connections_overview_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_conversation_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/model/integrated_chat/chat_label_model.dart';
import 'package:job_circle/src/model/integrated_chat/connect_by_phone_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_media_upload_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_reaction_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_presence_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_request_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_starred_message_model.dart';
import 'package:job_circle/src/model/integrated_chat/quick_reply_model.dart';
import 'package:job_circle/src/services/auth/token_refresh_service.dart';
import 'package:job_circle/src/utils/shared_preference/shared_preference.dart';

const _kRestTimeout = Duration(seconds: 30);

/// 2 MB, exactly as the backend enforces it (`2,097,152` bytes).
const _kMaxDocumentBytes = 2 * 1024 * 1024;

/// Extensions the 2 MB cap applies to — images/video/audio/APK stay up to
/// the server's general 100 MB limit.
const _kSizeLimitedDocumentExtensions = {
  'pdf',
  'doc',
  'docx',
  'xls',
  'xlsx',
  'csv',
  'txt',
  'zip',
};

/// Thrown by [IntegratedChatApiService.setPin] when the backend rejects a
/// pin with `CHAT_PIN_LIMIT_EXCEEDED` (or the client-side pre-check in
/// [IntegratedChatProvider.setPin] already caught it before the call).
class ChatPinLimitExceededException implements Exception {
  @override
  String toString() => 'You can pin up to 3 chats only';
}

/// Thrown by [IntegratedChatApiService.createQuickReply] when the backend
/// rejects a save with `CHAT_QUICK_REPLY_LIMIT_EXCEEDED` (max 100 per user).
class ChatQuickReplyLimitExceededException implements Exception {
  @override
  String toString() => 'You can save up to 100 quick replies only';
}

/// Thrown by every custom-chat-label call in this service on any of the
/// backend's documented label error codes (`CHAT_VALIDATION_FAILED`,
/// `CHAT_LABEL_NAME_RESERVED`, `CHAT_LABEL_LIMIT_EXCEEDED`,
/// `CHAT_FORBIDDEN`, `CHAT_CONVERSATION_NOT_FOUND`, `CHAT_LABEL_NOT_FOUND`,
/// `CHAT_LABEL_ALREADY_EXISTS`) so the UI can show one clean message
/// instead of a raw status/body dump.
class ChatLabelException implements Exception {
  final String code;
  final String message;

  ChatLabelException(this.code, this.message);

  factory ChatLabelException.fromResponseBody(String body) {
    const messages = {
      'CHAT_VALIDATION_FAILED':
          'Label name must be 1-60 characters on a single line',
      'CHAT_LABEL_NAME_RESERVED': '"All", "Unread" and "Favourite" are reserved names',
      'CHAT_LABEL_LIMIT_EXCEEDED': 'You can create up to 50 labels only',
      'CHAT_FORBIDDEN': 'You don\'t have permission to do that',
      'CHAT_CONVERSATION_NOT_FOUND': 'One of the selected chats no longer exists',
      'CHAT_LABEL_NOT_FOUND': 'This label no longer exists',
      'CHAT_LABEL_ALREADY_EXISTS': 'A label with this name already exists',
    };
    for (final entry in messages.entries) {
      if (body.contains(entry.key)) {
        return ChatLabelException(entry.key, entry.value);
      }
    }
    return ChatLabelException('CHAT_LABEL_ERROR', 'Could not save label changes');
  }

  @override
  String toString() => message;
}

/// Thrown by [IntegratedChatApiService.withdrawChatRequest] on a 409
/// (`CHAT_REQUEST_ALREADY_ANSWERED`) — the other side already
/// accepted/declined the request before the withdraw reached the backend.
class ChatRequestAlreadyAnsweredException implements Exception {
  @override
  String toString() => 'This request has already been responded to';
}

/// Thrown by [IntegratedChatApiService.connectByPhone] on a 404
/// (`CHAT_USER_NOT_FOUND`) — no active JobCircle user has this phone.
class ChatUserNotFoundException implements Exception {
  @override
  String toString() => 'Ye recruiter abhi JobCircle pe nahi hai';
}

/// Thrown by [IntegratedChatApiService.sendMessageViaRest] on a 403
/// (`CHAT_USER_UNAVAILABLE`) — the other side's account was deleted,
/// blocked, or deactivated since this conversation was opened. Carries the
/// backend's own [message] (e.g. "User not connected with JobCircle") so
/// the caller can surface it without hardcoding a copy here too.
class ChatUserUnavailableException implements Exception {
  final String message;

  ChatUserUnavailableException(this.message);

  @override
  String toString() => message;
}

/// Thrown by [IntegratedChatApiService.pinMessage] when the backend rejects
/// a pin with `CHAT_MESSAGE_PIN_LIMIT_EXCEEDED` (max 4 pinned messages per
/// conversation, shared across all participants) and the caller didn't
/// already pass `replaceOldestIfFull: true`.
class ChatMessagePinLimitExceededException implements Exception {
  @override
  String toString() => 'You can pin up to 4 messages only';
}

/// Thrown by [IntegratedChatApiService.uploadAttachment] when a document
/// (pdf/doc/docx/xls/xlsx/csv/txt/zip) is over the 2 MB limit — checked
/// client-side before the upload even starts, and also raised if the
/// backend still rejects it with `CHAT_FILE_TOO_LARGE` / 400.
class ChatFileTooLargeException implements Exception {
  final int maxBytes;
  final int actualBytes;

  ChatFileTooLargeException({required this.maxBytes, required this.actualBytes});

  @override
  String toString() =>
      'File is too large. Maximum allowed size is ${(maxBytes / (1024 * 1024)).toStringAsFixed(0)} MB';
}

/// Result of `POST /api/v1/chat/messages/star`.
class StarMessagesResult {
  final List<int> messageIds;
  final bool starred;
  final int changedCount;
  final DateTime starredAt;

  const StarMessagesResult({
    required this.messageIds,
    required this.starred,
    required this.changedCount,
    required this.starredAt,
  });
}

/// Result of `GET /api/v1/chat/conversations/{conversationId}/messages/pinned`.
class PinnedMessagesResult {
  final int conversationId;
  final int pinnedCount;
  final int maxPinned;
  final List<ChatMessage> messages;

  const PinnedMessagesResult({
    required this.conversationId,
    required this.pinnedCount,
    required this.maxPinned,
    required this.messages,
  });
}

/// Result of `DELETE /api/v1/chat/conversations/{conversationId}` — a
/// per-user "clear from inbox", not a destructive delete: the other
/// participant's copy is untouched, and the backend brings this
/// conversation back into `getConversations()` on its own once a new
/// message arrives after [clearedAt].
class ChatConversationClearResult {
  final int conversationId;
  final DateTime clearedAt;

  const ChatConversationClearResult({
    required this.conversationId,
    required this.clearedAt,
  });
}

/// Result of `POST /api/v1/chat/conversations/{conversationId}/clear` —
/// "Clear Chat": wipes this conversation's messages (both sides, in real
/// time via `CONVERSATION_CLEARED`) while the conversation itself stays in
/// the inbox. Not the same as [ChatConversationClearResult] above, which is
/// "Delete Chat" (a per-user inbox hide, no messages touched).
class ChatClearResult {
  final int conversationId;
  final bool cleared;
  final DateTime clearedAt;
  final int unreadCount;

  /// Partial — the backend's `conversation` echo only carries a handful of
  /// fields (see the contract), not a full `ChatConversation`. Only
  /// `favorite`/`pinned` are actually read from it; everything else about
  /// the conversation already loaded locally is left alone.
  final Map<String, dynamic>? conversation;

  const ChatClearResult({
    required this.conversationId,
    required this.cleared,
    required this.clearedAt,
    required this.unreadCount,
    this.conversation,
  });
}

/// Pure REST transport for the integrated chat feature — no ChangeNotifier,
/// no BuildContext. Unlike the rest of this app's services, this backend
/// requires an explicit `Authorization: Bearer <token>` header on every
/// call (REST and STOMP both) — it is never added automatically, so every
/// request here goes through [_authHeaders].
class IntegratedChatApiService {
  /// 2 MB — the exact document size cap, exposed so callers can pre-check
  /// a picked file before ever starting the upload.
  static const int maxDocumentBytes = _kMaxDocumentBytes;

  /// Whether [extension] (no leading dot) is one of the document types the
  /// 2 MB cap applies to (images/video/audio/APK are unaffected).
  static bool isSizeLimitedDocumentExtension(String extension) =>
      _kSizeLimitedDocumentExtensions.contains(extension.toLowerCase());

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
    if (response.statusCode == 403) {
      Map<String, dynamic>? body;
      try {
        body = _unwrap(response);
      } catch (_) {
        body = null;
      }
      final code = body?['errorCode']?.toString() ?? body?['code']?.toString();
      if (code == 'CHAT_USER_UNAVAILABLE') {
        throw ChatUserUnavailableException(
          body?['message']?.toString() ?? 'User not connected with JobCircle',
        );
      }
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
    String? caption,
    void Function(int sent, int total)? onProgress,
  }) async {
    final total = await file.length();

    final extension = file.path.split('.').last.toLowerCase();
    if (_kSizeLimitedDocumentExtensions.contains(extension) &&
        total > _kMaxDocumentBytes) {
      throw ChatFileTooLargeException(maxBytes: _kMaxDocumentBytes, actualBytes: total);
    }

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
      if (caption != null && caption.isNotEmpty) {
        request.fields['caption'] = caption;
      }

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
    if (response.statusCode == 400 &&
        response.body.contains('CHAT_FILE_TOO_LARGE')) {
      throw ChatFileTooLargeException(maxBytes: _kMaxDocumentBytes, actualBytes: total);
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

  /// `DELETE /api/v1/chat/requests/{requestId}` — withdraws a chat request
  /// THIS user sent while it's still pending. Same base URL as
  /// [respondToChatRequest], just the bare requestId with no `/respond`
  /// suffix and no body.
  static Future<ChatRequestResult> withdrawChatRequest(int requestId) async {
    final uri = Uri.parse('${GlobalConstants.integratedChatRequestUrl}$requestId');
    final response = await _sendWithRefresh(
      () => http
          .delete(uri, headers: _authHeaders(extra: {'Accept': '*/*'}))
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data = decoded['resultData'] ?? decoded['data'] ?? decoded;
      return ChatRequestResult.fromJson(data as Map<String, dynamic>);
    }
    if (response.statusCode == 409) {
      throw ChatRequestAlreadyAnsweredException();
    }
    throw Exception(
      'Failed to withdraw chat request. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `PATCH /api/v1/chat/messages/{messageId}` — exactly one of [content]
  /// (TEXT messages) or [caption] (media messages) must be passed; never
  /// both, matching the contract's per-type body shape.
  static Future<ChatMessage> editMessage({
    required int messageId,
    String? content,
    String? caption,
  }) async {
    final uri = Uri.parse('${GlobalConstants.integratedChatMessageUrl}$messageId');
    final response = await _sendWithRefresh(
      () => http
          .patch(
            uri,
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode({
              if (content != null) 'content': content,
              if (caption != null) 'caption': caption,
            }),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data = decoded['resultData'] ?? decoded['data'] ?? decoded;
      return ChatMessage.fromJson(data as Map<String, dynamic>);
    }
    throw Exception(
      'Failed to edit message. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `DELETE /api/v1/chat/messages/{messageId}?forEveryone=true|false`.
  static Future<void> deleteMessage({
    required int messageId,
    required bool forEveryone,
  }) async {
    final uri = Uri.parse('${GlobalConstants.integratedChatMessageUrl}$messageId')
        .replace(queryParameters: {'forEveryone': forEveryone.toString()});
    final response = await _sendWithRefresh(
      () => http
          .delete(uri, headers: _authHeaders(extra: {'Accept': '*/*'}))
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200 || response.statusCode == 204) return;
    throw Exception(
      'Failed to delete message. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `POST /api/v1/chat/messages/{messageId}/reactions` with
  /// `{"emoji": emoji}` — the single react/toggle/update endpoint: no prior
  /// reaction -> `ADDED`, a different emoji -> `UPDATED`, the same emoji
  /// again -> `REMOVED`. Callers never need to pre-decide which of those
  /// this call is — just always POST the tapped emoji.
  static Future<MessageReactionEvent> reactToMessage({
    required int messageId,
    required String emoji,
  }) async {
    final uri = Uri.parse(
      '${GlobalConstants.integratedChatMessageUrl}$messageId/reactions',
    );
    final response = await _sendWithRefresh(
      () => http
          .post(
            uri,
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode({'emoji': emoji}),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data = (decoded['resultData'] ?? decoded['data'] ?? decoded)
          as Map<String, dynamic>;
      return MessageReactionEvent.fromJson(data);
    }
    throw Exception(
      'Failed to react to message. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `DELETE /api/v1/chat/messages/{messageId}/reactions` — idempotent when
  /// there's no reaction to remove (`changed: false`, no event raised).
  static Future<MessageReactionEvent> removeMessageReaction(
    int messageId,
  ) async {
    final uri = Uri.parse(
      '${GlobalConstants.integratedChatMessageUrl}$messageId/reactions',
    );
    final response = await _sendWithRefresh(
      () => http
          .delete(uri, headers: _authHeaders(extra: {'Accept': '*/*'}))
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data = (decoded['resultData'] ?? decoded['data'] ?? decoded)
          as Map<String, dynamic>;
      return MessageReactionEvent.fromJson(data);
    }
    throw Exception(
      'Failed to remove reaction. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `DELETE /api/v1/chat/conversations/{conversationId}` — clears the
  /// conversation from this user's inbox only.
  static Future<ChatConversationClearResult> deleteConversation(
    int conversationId,
  ) async {
    final uri = Uri.parse(
      '${GlobalConstants.integratedChatConversationUrl}$conversationId',
    );
    final response = await _sendWithRefresh(
      () => http
          .delete(uri, headers: _authHeaders(extra: {'Accept': '*/*'}))
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data =
          (decoded['resultData'] ?? decoded['data'] ?? decoded)
              as Map<String, dynamic>;
      return ChatConversationClearResult(
        conversationId: data['conversationId'] is int
            ? data['conversationId'] as int
            : conversationId,
        clearedAt: parseUtcTimestamp(data['clearedAt']) ?? DateTime.now(),
      );
    }
    throw Exception(
      'Failed to delete conversation. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `POST /api/v1/chat/conversations/{conversationId}/clear` — "Clear
  /// Chat": wipes this conversation's messages for both participants
  /// (unlike [deleteConversation], which only hides it from this user's
  /// inbox). No request body.
  static Future<ChatClearResult> clearChat(int conversationId) async {
    final uri = Uri.parse(
      '${GlobalConstants.integratedChatConversationUrl}$conversationId/clear',
    );
    final response = await _sendWithRefresh(
      () => http
          .post(
            uri,
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data =
          (decoded['resultData'] ?? decoded['data'] ?? decoded)
              as Map<String, dynamic>;
      return ChatClearResult(
        conversationId: data['conversationId'] is int
            ? data['conversationId'] as int
            : conversationId,
        cleared: data['cleared'] == true,
        clearedAt: parseUtcTimestamp(data['clearedAt']) ?? DateTime.now(),
        unreadCount: data['unreadCount'] is int ? data['unreadCount'] as int : 0,
        conversation: data['conversation'] is Map<String, dynamic>
            ? data['conversation'] as Map<String, dynamic>
            : null,
      );
    }
    throw Exception(
      'Failed to clear chat. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `PATCH /api/v1/chat/conversations/{conversationId}/favorite`.
  static Future<void> setFavorite({
    required int conversationId,
    required bool favorite,
  }) async {
    final uri = Uri.parse(
      '${GlobalConstants.integratedChatConversationUrl}$conversationId/favorite',
    );
    final response = await _sendWithRefresh(
      () => http
          .patch(
            uri,
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode({'favorite': favorite}),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) return;
    throw Exception(
      'Failed to update favorite. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `PATCH /api/v1/chat/conversations/{conversationId}/pin`. Throws
  /// [ChatPinLimitExceededException] if the backend reports
  /// `CHAT_PIN_LIMIT_EXCEEDED` (the provider also pre-checks the 3-pin
  /// limit client-side before ever making this call).
  static Future<void> setPin({
    required int conversationId,
    required bool pin,
  }) async {
    final uri = Uri.parse(
      '${GlobalConstants.integratedChatConversationUrl}$conversationId/pin',
    );
    final response = await _sendWithRefresh(
      () => http
          .patch(
            uri,
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode({'pin': pin}),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) return;
    if (response.body.contains('CHAT_PIN_LIMIT_EXCEEDED')) {
      throw ChatPinLimitExceededException();
    }
    throw Exception(
      'Failed to update pin. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `POST /api/v1/chat/messages/star` — stars or unstars 1-100 messages
  /// at once.
  static Future<StarMessagesResult> starMessages({
    required List<int> messageIds,
    required bool starred,
  }) async {
    final response = await _sendWithRefresh(
      () => http
          .post(
            Uri.parse(GlobalConstants.integratedChatStarMessagesUrl),
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode({'messageIds': messageIds, 'starred': starred}),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data =
          (decoded['resultData'] ?? decoded['data'] ?? decoded)
              as Map<String, dynamic>;
      final ids = (data['messageIds'] is List ? data['messageIds'] as List : [])
          .map((e) => e is int ? e : int.tryParse(e.toString()) ?? 0)
          .toList();
      return StarMessagesResult(
        messageIds: ids,
        starred: data['starred'] == true,
        changedCount: data['changedCount'] is int
            ? data['changedCount'] as int
            : ids.length,
        starredAt: parseUtcTimestamp(data['starredAt']) ?? DateTime.now(),
      );
    }
    throw Exception(
      'Failed to update starred messages. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `GET /api/v1/chat/messages/starred` — ordered by `starredAt DESC`.
  static Future<List<StarredMessageItem>> getStarredMessages({
    int page = 0,
    int size = 30,
    String? query,
    int? conversationId,
  }) async {
    final uri = Uri.parse(GlobalConstants.integratedChatStarredMessagesUrl)
        .replace(
          queryParameters: {
            'page': page.toString(),
            'size': size.toString(),
            if (query != null && query.trim().isNotEmpty) 'q': query.trim(),
            if (conversationId != null)
              'conversationId': conversationId.toString(),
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
          .map((e) => StarredMessageItem.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw Exception(
      'Failed to load starred messages. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `DELETE /api/v1/chat/messages/starred` (+ `?conversationId=`) — unstars
  /// every starred message, or only those in one conversation. Returns the
  /// number of messages that were cleared.
  static Future<int> unstarAllMessages({int? conversationId}) async {
    final uri = Uri.parse(GlobalConstants.integratedChatStarredMessagesUrl)
        .replace(
          queryParameters: conversationId != null
              ? {'conversationId': conversationId.toString()}
              : null,
        );
    final response = await _sendWithRefresh(
      () => http
          .delete(uri, headers: _authHeaders(extra: {'Accept': '*/*'}))
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data =
          (decoded['resultData'] ?? decoded['data'] ?? decoded)
              as Map<String, dynamic>;
      return data['clearedCount'] is int ? data['clearedCount'] as int : 0;
    }
    throw Exception(
      'Failed to unstar all messages. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `POST /api/v1/chat/messages/{messageId}/pin`. Re-pinning an
  /// already-pinned message restarts it with the new [duration] without
  /// consuming an extra slot. Throws [ChatMessagePinLimitExceededException]
  /// on `409 CHAT_MESSAGE_PIN_LIMIT_EXCEEDED` when [replaceOldestIfFull] is
  /// false and the conversation already has 4 active pins.
  static Future<ChatMessage> pinMessage({
    required int messageId,
    PinDuration duration = PinDuration.always,
    bool replaceOldestIfFull = false,
  }) async {
    final uri = Uri.parse(
      '${GlobalConstants.integratedChatMessageUrl}$messageId/pin',
    );
    final response = await _sendWithRefresh(
      () => http
          .post(
            uri,
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode({
              'pinned': true,
              'duration': duration.apiValue,
              'replaceOldestIfFull': replaceOldestIfFull,
            }),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data = decoded['resultData'] ?? decoded['data'] ?? decoded;
      return ChatMessage.fromJson(data as Map<String, dynamic>);
    }
    if (response.statusCode == 409 &&
        response.body.contains('CHAT_MESSAGE_PIN_LIMIT_EXCEEDED')) {
      throw ChatMessagePinLimitExceededException();
    }
    throw Exception(
      'Failed to pin message. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `DELETE /api/v1/chat/messages/{messageId}/pin`.
  static Future<ChatMessage> unpinMessage({required int messageId}) async {
    final uri = Uri.parse(
      '${GlobalConstants.integratedChatMessageUrl}$messageId/pin',
    );
    final response = await _sendWithRefresh(
      () => http
          .delete(uri, headers: _authHeaders(extra: {'Accept': '*/*'}))
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data = decoded['resultData'] ?? decoded['data'] ?? decoded;
      return ChatMessage.fromJson(data as Map<String, dynamic>);
    }
    throw Exception(
      'Failed to unpin message. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `GET /api/v1/chat/conversations/{conversationId}/messages/pinned` —
  /// `messages` omits ones deleted for me or cleared; `pinnedCount` counts
  /// every active pin regardless of that.
  static Future<PinnedMessagesResult> getPinnedMessages(
    int conversationId,
  ) async {
    final uri = Uri.parse(
      '${GlobalConstants.integratedChatConversationUrl}$conversationId/messages/pinned',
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
      final list = _extractList(data['messages']);
      return PinnedMessagesResult(
        conversationId: data['conversationId'] is int
            ? data['conversationId'] as int
            : conversationId,
        pinnedCount: data['pinnedCount'] is int ? data['pinnedCount'] as int : 0,
        maxPinned: data['maxPinned'] is int ? data['maxPinned'] as int : 4,
        messages: list
            .map((e) => ChatMessage.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
    }
    throw Exception(
      'Failed to load pinned messages. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `GET /api/v1/chat/quick-replies` (+ `?q=`) — ordered by `sortOrder ASC,
  /// updatedAt DESC`, max 100 items, not paged.
  static Future<List<QuickReplyModel>> getQuickReplies({String? query}) async {
    final uri = Uri.parse(GlobalConstants.integratedChatQuickRepliesUrl).replace(
      queryParameters: query != null && query.trim().isNotEmpty
          ? {'q': query.trim()}
          : null,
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
          .map((e) => QuickReplyModel.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw Exception(
      'Failed to load quick replies. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `POST /api/v1/chat/quick-replies`. Throws
  /// [ChatQuickReplyLimitExceededException] on `CHAT_QUICK_REPLY_LIMIT_EXCEEDED`.
  static Future<QuickReplyModel> createQuickReply({
    required String title,
    required String replyText,
    int sortOrder = 0,
  }) async {
    final response = await _sendWithRefresh(
      () => http
          .post(
            Uri.parse(GlobalConstants.integratedChatQuickRepliesUrl),
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode({
              'title': title,
              'replyText': replyText,
              'sortOrder': sortOrder,
            }),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200 || response.statusCode == 201) {
      final decoded = _unwrap(response);
      final data = decoded['resultData'] ?? decoded['data'] ?? decoded;
      return QuickReplyModel.fromJson(data as Map<String, dynamic>);
    }
    if (response.body.contains('CHAT_QUICK_REPLY_LIMIT_EXCEEDED')) {
      throw ChatQuickReplyLimitExceededException();
    }
    throw Exception(
      'Failed to save quick reply. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `PATCH /api/v1/chat/quick-replies/{id}`.
  static Future<QuickReplyModel> updateQuickReply({
    required int id,
    required String title,
    required String replyText,
  }) async {
    final uri = Uri.parse('${GlobalConstants.integratedChatQuickReplyUrl}$id');
    final response = await _sendWithRefresh(
      () => http
          .patch(
            uri,
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode({'title': title, 'replyText': replyText}),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data = decoded['resultData'] ?? decoded['data'] ?? decoded;
      return QuickReplyModel.fromJson(data as Map<String, dynamic>);
    }
    throw Exception(
      'Failed to update quick reply. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `DELETE /api/v1/chat/quick-replies/{id}`.
  static Future<void> deleteQuickReply(int id) async {
    final uri = Uri.parse('${GlobalConstants.integratedChatQuickReplyUrl}$id');
    final response = await _sendWithRefresh(
      () => http
          .delete(uri, headers: _authHeaders(extra: {'Accept': '*/*'}))
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200 || response.statusCode == 204) return;
    throw Exception(
      'Failed to delete quick reply. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  // ---- Custom chat labels ----

  /// `GET /api/v1/chat/labels` — ordered `sortOrder ASC, createdAt ASC, id ASC`.
  static Future<List<ChatLabel>> fetchLabels() async {
    final response = await _sendWithRefresh(
      () => http
          .get(
            Uri.parse(GlobalConstants.integratedChatLabelsUrl),
            headers: _authHeaders(extra: {'Accept': '*/*'}),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final list = _extractList(decoded['resultData'] ?? decoded['data']);
      return list
          .map((e) => ChatLabel.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw Exception(
      'Failed to load labels. Status: ${response.statusCode}, Body: ${response.body}',
    );
  }

  /// `POST /api/v1/chat/labels`. Throws [ChatLabelException] on any of the
  /// backend's documented validation/limit/duplicate error codes.
  static Future<ChatLabel> createLabel({
    required String name,
    List<int>? conversationIds,
  }) async {
    final response = await _sendWithRefresh(
      () => http
          .post(
            Uri.parse(GlobalConstants.integratedChatLabelsUrl),
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode({
              'name': name,
              'conversationIds': conversationIds ?? [],
            }),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200 || response.statusCode == 201) {
      final decoded = _unwrap(response);
      final data = decoded['resultData'] ?? decoded['data'] ?? decoded;
      return ChatLabel.fromJson(data as Map<String, dynamic>);
    }
    throw ChatLabelException.fromResponseBody(response.body);
  }

  /// `PATCH /api/v1/chat/labels/{labelId}` — renames a label (the Edit
  /// Label sheet's name field). Throws [ChatLabelException] on any of the
  /// backend's documented validation/duplicate error codes.
  static Future<ChatLabel> renameLabel({
    required int labelId,
    required String name,
  }) async {
    final uri = Uri.parse('${GlobalConstants.integratedChatLabelUrl}$labelId');
    final response = await _sendWithRefresh(
      () => http
          .patch(
            uri,
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode({'name': name}),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data = decoded['resultData'] ?? decoded['data'] ?? decoded;
      return ChatLabel.fromJson(data as Map<String, dynamic>);
    }
    throw ChatLabelException.fromResponseBody(response.body);
  }

  /// `PUT /api/v1/chat/conversations/{conversationId}/labels` — sets the
  /// exact label set for one chat (the "Choose label" sheet's single-chat
  /// path). Returns the full, refreshed label list to replace locally.
  static Future<ChatLabelAssignmentResponse> setConversationLabels({
    required int conversationId,
    required List<int> labelIds,
  }) async {
    final uri = Uri.parse(
      '${GlobalConstants.integratedChatConversationUrl}$conversationId/labels',
    );
    final response = await _sendWithRefresh(
      () => http
          .put(
            uri,
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode({'labelIds': labelIds}),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data = decoded['resultData'] ?? decoded['data'] ?? decoded;
      return ChatLabelAssignmentResponse.fromJson(data as Map<String, dynamic>);
    }
    throw ChatLabelException.fromResponseBody(response.body);
  }

  /// `PUT /api/v1/chat/labels/assignments` — bulk add/remove labels across
  /// multiple chats at once (the "Choose label" sheet's multi-select path).
  static Future<ChatLabelBulkAssignmentResponse> bulkAssignLabels({
    required List<int> conversationIds,
    List<int> addLabelIds = const [],
    List<int> removeLabelIds = const [],
  }) async {
    final response = await _sendWithRefresh(
      () => http
          .put(
            Uri.parse(GlobalConstants.integratedChatLabelAssignmentsUrl),
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode({
              'conversationIds': conversationIds,
              'addLabelIds': addLabelIds,
              'removeLabelIds': removeLabelIds,
            }),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data = decoded['resultData'] ?? decoded['data'] ?? decoded;
      return ChatLabelBulkAssignmentResponse.fromJson(
        data as Map<String, dynamic>,
      );
    }
    throw ChatLabelException.fromResponseBody(response.body);
  }

  /// `DELETE /api/v1/chat/labels/{labelId}` — unlinks every conversation
  /// from the label without touching any conversation or message.
  static Future<ChatLabelDeleteResponse> deleteLabel(int labelId) async {
    final uri = Uri.parse('${GlobalConstants.integratedChatLabelUrl}$labelId');
    final response = await _sendWithRefresh(
      () => http
          .delete(uri, headers: _authHeaders(extra: {'Accept': '*/*'}))
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data = decoded['resultData'] ?? decoded['data'] ?? decoded;
      return ChatLabelDeleteResponse.fromJson(data as Map<String, dynamic>);
    }
    throw ChatLabelException.fromResponseBody(response.body);
  }

  /// `PUT /api/v1/chat/labels/reorder` — body `{"labelIds": [...]}`, every
  /// one of the current user's custom label ids, each once, in the new
  /// order (index 0 = sortOrder 0). Returns the full custom-label list in
  /// that new order. Throws [ChatLabelException] on `CHAT_VALIDATION_FAILED`
  /// (400), `CHAT_FORBIDDEN` (403), or `CHAT_LABEL_NOT_FOUND` (404).
  static Future<List<ChatLabel>> reorderLabels(List<int> labelIds) async {
    final response = await _sendWithRefresh(
      () => http
          .put(
            Uri.parse(GlobalConstants.integratedChatLabelsReorderUrl),
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode({'labelIds': labelIds}),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final list = _extractList(decoded['resultData'] ?? decoded['data']);
      return list
          .map((e) => ChatLabel.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    throw ChatLabelException.fromResponseBody(response.body);
  }

  /// `POST /api/v1/chat/connect-by-phone` — the Job Detail page's Chat
  /// button: connects to any user purely by phone number (any Indian
  /// format), without needing an existing synced contact or conversation
  /// first. [message] (optional, trimmed, max 500 chars) is only ever
  /// attached when this call actually creates a brand-new request.
  /// Throws [ChatUserNotFoundException] on a 404
  /// (`CHAT_USER_NOT_FOUND`) — every other non-200 status throws a plain
  /// [Exception] carrying the backend's own `message` field so the caller
  /// can show it as-is.
  static Future<ConnectByPhoneResponse> connectByPhone({
    required String phone,
    String? message,
  }) async {
    final trimmedMessage = message?.trim();
    final response = await _sendWithRefresh(
      () => http
          .post(
            Uri.parse(GlobalConstants.integratedChatConnectByPhoneUrl),
            headers: _authHeaders(
              extra: {'Content-Type': 'application/json', 'Accept': '*/*'},
            ),
            body: jsonEncode({
              'phone': phone,
              if (trimmedMessage != null && trimmedMessage.isNotEmpty)
                'message': trimmedMessage,
            }),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data = decoded['resultData'] ?? decoded['data'] ?? decoded;
      return ConnectByPhoneResponse.fromJson(data as Map<String, dynamic>);
    }
    if (response.statusCode == 404) {
      throw ChatUserNotFoundException();
    }
    String errorMessage;
    try {
      errorMessage =
          _unwrap(response)['message']?.toString() ??
          'Something went wrong, please try again.';
    } catch (_) {
      errorMessage = 'Something went wrong, please try again.';
    }
    throw Exception(errorMessage);
  }

  /// `POST /api/v1/chat/connections/{targetUserId}/disconnect` — no body.
  static Future<ChatDisconnectResult> disconnectConnection(
    int targetUserId,
  ) async {
    final response = await _sendWithRefresh(
      () => http
          .post(
            Uri.parse(
              '${GlobalConstants.integratedChatConnectionsUrl}/$targetUserId/disconnect',
            ),
            headers: _authHeaders(),
          )
          .timeout(_kRestTimeout),
    );
    if (response.statusCode == 200) {
      final decoded = _unwrap(response);
      final data = decoded['data'] ?? decoded['resultData'] ?? decoded;
      return ChatDisconnectResult.fromJson(data as Map<String, dynamic>);
    }
    String errorMessage;
    try {
      errorMessage =
          _unwrap(response)['message']?.toString() ??
          'Could not disconnect. Please try again.';
    } catch (_) {
      errorMessage = 'Could not disconnect. Please try again.';
    }
    throw Exception(errorMessage);
  }

  /// `GET /api/v1/chat/connections/overview` — the unified "Connection /
  /// Recieved Req / Sent Req" data source, also used by [ChatRequestsScreen]
  /// and the new-chat contact screen's My Circle tab, so all three read the
  /// exact same lists + counts instead of each keeping its own partial view.
  static Future<ConnectionsOverviewResponse> getConnectionsOverview({
    String tab = 'ALL',
    String? q,
    int page = 0,
    int? size,
  }) async {
    final uri = Uri.parse(GlobalConstants.integratedChatConnectionsOverviewUrl)
        .replace(
          queryParameters: {
            'tab': tab,
            if (q != null && q.isNotEmpty) 'q': q,
            'page': page.toString(),
            if (size != null) 'size': size.toString(),
          },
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
      return ConnectionsOverviewResponse.fromJson(data);
    }
    String errorMessage;
    try {
      final body = _unwrap(response);
      final code = body['errorCode']?.toString() ?? body['code']?.toString();
      errorMessage = switch (code) {
        'CHAT_VALIDATION_FAILED' =>
          "That search isn't valid — try a shorter term.",
        'CHAT_INVALID_PAGE' => 'That page is out of range.',
        'CHAT_UNAUTHORIZED' => 'Please log in again to see your connections.',
        _ =>
          body['message']?.toString() ??
              'Could not load connections. Please try again.',
      };
    } catch (_) {
      errorMessage = 'Could not load connections. Please try again.';
    }
    throw Exception(errorMessage);
  }
}
