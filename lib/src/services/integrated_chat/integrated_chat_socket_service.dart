import 'dart:async';
import 'dart:convert';

import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/enum.dart';
import 'package:job_circle/src/utils/shared_preference/shared_preference.dart';
import 'package:stomp_dart_client/stomp_dart_client.dart';

/// STOMP-over-WebSocket transport for real-time chat. Pure transport layer —
/// no ChangeNotifier/UI — the provider owns state and reacts to the
/// callbacks this service fires.
///
/// Backend is a plain WebSocket (no SockJS), and requires the JWT as
/// `Authorization: Bearer <token>` in the STOMP CONNECT headers — never
/// added automatically, same as the REST side. Destinations:
///   - `/user/queue/messages` — every message addressed to this user. No
///     user id in the path: the server resolves "this user" from the
///     Principal attached to the authenticated STOMP session.
///   - `/user/queue/errors` — validation/forbidden errors for actions this
///     user took.
///   - `/topic/conversations.{conversationId}` — live updates (typing,
///     delivery/read receipts) for one open conversation.
///   - `/app/chat.send`, `/app/chat.typing`, `/app/chat.status` — client to
///     server publish destinations (status covers both delivered and read).
///   - `/app/chat.delivered`, `/app/chat.read` — sent additionally
///     alongside `/app/chat.status`'s equivalent call, never instead of it.
///   - `/topic/presence.{userId}` — live online/last-seen for one other
///     user, subscribed while viewing a direct chat with them.
class IntegratedChatSocketService {
  StompClient? _client;
  final Map<String, StompUnsubscribe> _subscriptions = {};
  Timer? _reconnectTimer;
  bool _wantsConnection = false;

  void Function(Map<String, dynamic> message)? _onPersonalMessage;
  void Function(Map<String, dynamic> error)? _onServerError;
  void Function()? _onConnected;
  void Function(String error)? _onError;
  void Function()? _onAuthError;

  bool get isConnected => _client?.connected ?? false;

  /// Call on `AppLifecycleState.resumed` — a backgrounded app's socket is
  /// very often already dead by the time it's foregrounded again, and
  /// stomp_dart_client doesn't reconnect on its own once we've disabled its
  /// built-in retry (see `_openSocket`'s `reconnectDelay: Duration.zero`).
  void reconnectIfNeeded() {
    if (_wantsConnection && !isConnected) _openSocket();
  }

  void connect({
    required void Function(Map<String, dynamic> message) onPersonalMessage,
    void Function(Map<String, dynamic> error)? onServerError,
    void Function()? onConnected,
    void Function(String error)? onError,
    void Function()? onAuthError,
  }) {
    _wantsConnection = true;
    _onPersonalMessage = onPersonalMessage;
    _onServerError = onServerError;
    _onConnected = onConnected;
    _onError = onError;
    _onAuthError = onAuthError;
    _openSocket();
  }

  void _openSocket() {
    _reconnectTimer?.cancel();
    // Read fresh every (re)connect attempt — the token can have been
    // refreshed (re-login) since the last attempt, and stomp_dart_client
    // reuses the same StompConfig headers across its own built-in
    // reconnects, so we don't rely on that: we rebuild the client instead.
    final token = SharedPrefsHelper.getString(ESharedPreferences.user_token);
    final authHeaders = token.isNotEmpty
        ? {'Authorization': 'Bearer $token'}
        : null;

    _client = StompClient(
      config: StompConfig(
        url: GlobalConstants.integratedChatWsUrl,
        stompConnectHeaders: authHeaders,
        webSocketConnectHeaders: authHeaders,
        heartbeatOutgoing: const Duration(seconds: 10),
        heartbeatIncoming: const Duration(seconds: 10),
        // Reconnection is handled by us (see _scheduleReconnect) instead of
        // the library, specifically so each attempt re-reads the token.
        reconnectDelay: Duration.zero,
        onConnect: (frame) {
          _subscribePersonalQueue();
          _subscribeErrors();
          _onConnected?.call();
        },
        onWebSocketDone: () {
          if (_wantsConnection) _scheduleReconnect();
        },
        onWebSocketError: (dynamic error) => _onError?.call(error.toString()),
        onStompError: (frame) {
          // A STOMP ERROR frame here is almost always a rejected/expired
          // token — reconnecting with the same token would just fail again,
          // so this is surfaced distinctly instead of auto-retried.
          _onAuthError?.call();
          _onError?.call(frame.body ?? 'STOMP protocol error');
        },
      ),
    );
    _client!.activate();
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 5), _openSocket);
  }

  void _subscribePersonalQueue() {
    const destination = '/user/queue/messages';
    _subscriptions.remove(destination)?.call();
    _subscriptions[destination] = _client!.subscribe(
      destination: destination,
      callback: (frame) =>
          _decodeAndDeliver(frame.body, _onPersonalMessage!),
    );
  }

  void _subscribeErrors() {
    const destination = '/user/queue/errors';
    _subscriptions.remove(destination)?.call();
    _subscriptions[destination] = _client!.subscribe(
      destination: destination,
      callback: (frame) {
        if (frame.body == null || frame.body!.isEmpty) return;
        final decoded = jsonDecode(frame.body!);
        if (decoded is Map<String, dynamic>) _onServerError?.call(decoded);
      },
    );
  }

  /// Subscribes to live updates for one open conversation (typing, delivery
  /// receipts, etc.). Safe to call even if the socket isn't connected yet —
  /// it's just skipped (the personal queue still works once it (re)connects;
  /// re-opening the chat screen re-subscribes anyway).
  void subscribeToConversation({
    required int conversationId,
    required void Function(Map<String, dynamic> message) onMessage,
  }) {
    if (!isConnected) return;
    final destination = '/topic/conversations.$conversationId';
    _subscriptions.remove(destination)?.call();
    try {
      _subscriptions[destination] = _client!.subscribe(
        destination: destination,
        callback: (frame) => _decodeAndDeliver(frame.body, onMessage),
      );
    } catch (_) {
      // Connection dropped between the isConnected check and the actual
      // subscribe call — nothing to clean up, just skip it.
    }
  }

  void unsubscribeFromConversation(int conversationId) {
    _subscriptions.remove('/topic/conversations.$conversationId')?.call();
  }

  /// Live online/last-seen updates for one other user — subscribed while
  /// their direct conversation is open on screen.
  void subscribeToPresence({
    required int userId,
    required void Function(Map<String, dynamic> message) onUpdate,
  }) {
    if (!isConnected) return;
    final destination = '/topic/presence.$userId';
    _subscriptions.remove(destination)?.call();
    try {
      _subscriptions[destination] = _client!.subscribe(
        destination: destination,
        callback: (frame) => _decodeAndDeliver(frame.body, onUpdate),
      );
    } catch (_) {}
  }

  void unsubscribeFromPresence(int userId) {
    _subscriptions.remove('/topic/presence.$userId')?.call();
  }

  void _decodeAndDeliver(
    String? body,
    void Function(Map<String, dynamic> message) onMessage,
  ) {
    if (body == null || body.isEmpty) return;
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) onMessage(decoded);
  }

  void sendMessage(Map<String, dynamic> payload) {
    _safeSend(destination: '/app/chat.send', body: jsonEncode(payload));
  }

  // Strict backend DTOs (FAIL_ON_UNKNOWN_PROPERTIES) — only these keys.
  void sendTyping({required int conversationId, required bool isTyping}) {
    _safeSend(
      destination: '/app/chat.typing',
      body: jsonEncode({
        'conversationId': conversationId,
        'isTyping': isTyping,
      }),
    );
  }

  void sendStatusUpdate({
    required int conversationId,
    required int messageId,
    required String status,
  }) {
    _safeSend(
      destination: '/app/chat.status',
      body: jsonEncode({
        'conversationId': conversationId,
        'messageId': messageId,
        'status': status,
      }),
    );
  }

  /// `/app/chat.delivered` — sent alongside (never instead of)
  /// [sendStatusUpdate]'s DELIVERED call: this app's receipts have been
  /// working over `/app/chat.status` all along, so that stays as-is; this
  /// is purely additive in case the backend also/instead expects the
  /// dedicated delivered destination.
  void sendDelivered({required int conversationId, required List<int> messageIds}) {
    _safeSend(
      destination: '/app/chat.delivered',
      body: jsonEncode({'conversationId': conversationId, 'messageIds': messageIds}),
    );
  }

  /// `/app/chat.read` — same additive relationship to [sendStatusUpdate]'s
  /// READ call as [sendDelivered] has to its DELIVERED call.
  void sendRead({required int conversationId, required int lastReadMessageId}) {
    _safeSend(
      destination: '/app/chat.read',
      body: jsonEncode({
        'conversationId': conversationId,
        'lastReadMessageId': lastReadMessageId,
      }),
    );
  }

  /// All sends funnel through here: typing pings, read/delivered status and
  /// even the message send itself are best-effort over a socket that can
  /// drop at any moment (the message itself is already shown optimistically
  /// in the UI, so losing a transmit here just means it'll be retried/synced
  /// on reconnect rather than the app crashing). Without the isConnected
  /// guard, calling send() on a client whose channel just closed throws
  /// StompBadStateException straight out of a TextField listener
  /// (sendTyping) with nothing to catch it.
  void _safeSend({required String destination, required String body}) {
    if (!isConnected) return;
    try {
      _client?.send(destination: destination, body: body);
    } catch (_) {
      // Connection dropped between the isConnected check and the write.
    }
  }

  void disconnect() {
    _wantsConnection = false;
    _reconnectTimer?.cancel();
    _subscriptions.clear();
    _client?.deactivate();
    _client = null;
  }
}
