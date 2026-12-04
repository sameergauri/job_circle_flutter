import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart' show PermissionStatus;
import 'package:job_circle/src/constants/enum.dart';
import 'package:job_circle/src/model/integrated_chat/chat_conversation_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_presence_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_request_model.dart';
import 'package:job_circle/src/model/integrated_chat/synced_contact_model.dart';
import 'package:job_circle/src/services/auth/token_refresh_service.dart';
import 'package:job_circle/src/services/integrated_chat/contact_cache_service.dart';
import 'package:job_circle/src/services/integrated_chat/device_contact_service.dart';
import 'package:job_circle/src/services/integrated_chat/integrated_chat_api_service.dart';
import 'package:job_circle/src/services/integrated_chat/integrated_chat_socket_service.dart';
import 'package:job_circle/src/utils/shared_preference/shared_preference.dart';
import 'package:uuid/uuid.dart';

/// Single source of truth for the integrated chat feature: conversations
/// list, per-conversation paginated messages, optimistic sending, typing
/// indicators and read receipts. Pure state/business logic — no
/// BuildContext here.
class IntegratedChatProvider extends ChangeNotifier with WidgetsBindingObserver {
  final IntegratedChatSocketService _socket = IntegratedChatSocketService();
  final Uuid _uuid = const Uuid();
  static const int _pageSize = 30;

  int? _currentUserId;
  int? get currentUserId => _currentUserId;

  bool _socketConnected = false;
  bool get socketConnected => _socketConnected;

  /// Set when the socket rejects the current token (STOMP ERROR frame) —
  /// reconnecting with the same token will keep failing, so the UI should
  /// prompt the user to sign in again rather than retry silently.
  bool _authExpired = false;
  bool get authExpired => _authExpired;

  /// Guards against piling up overlapping silent-refresh attempts if the
  /// socket fires more than one auth error in quick succession.
  bool _handlingSocketAuthError = false;

  bool _initialized = false;

  // ---- Conversations ----
  List<ChatConversation> _conversations = [];
  List<ChatConversation> get conversations => _conversations;

  /// Sum of every conversation's `unreadCount` — drives the unread badge
  /// on the chat icon wherever it's shown outside the chat list itself
  /// (e.g. the home page AppBar).
  int get totalUnreadCount =>
      _conversations.fold(0, (sum, c) => sum + c.unreadCount);

  bool _isLoadingConversations = false;
  bool get isLoadingConversations => _isLoadingConversations;

  String? _conversationsError;
  String? get conversationsError => _conversationsError;

  // ---- Messages (per conversation) ----
  final Map<int, List<ChatMessage>> _messagesByConversation = {};
  final Map<int, bool> _isLoadingMessages = {};
  final Map<int, bool> _hasMoreMessages = {};
  final Map<int, int> _messagePageLoaded = {};
  final Map<int, bool> _isTyping = {};
  int? _openConversationId;

  /// One timeout timer per in-flight send, keyed by clientMessageId.
  /// Cancelled as soon as the server echoes the message back (confirmed) or
  /// `/user/queue/errors` reports it rejected; if it ever fires, no
  /// confirmation arrived within the deadline so the message is marked
  /// FAILED instead of being silently assumed to have succeeded.
  final Map<String, Timer> _pendingSendTimers = {};

  // ---- Presence (online / last seen) ----
  final Map<int, ChatPresence> _presenceByUserId = {};
  ChatPresence? presenceFor(int userId) => _presenceByUserId[userId];

  // ---- Contact sync (New Chat screen) ----
  List<SyncedContact> _contacts = [];
  List<SyncedContact> get contacts => _contacts;

  /// True only while there's nothing cached yet to show (first-ever open,
  /// or permission was never granted) — a background refresh of an
  /// already-populated list never flips this, so it never blanks the
  /// screen the user is looking at.
  bool _isLoadingContacts = false;
  bool get isLoadingContacts => _isLoadingContacts;

  bool _isSyncingContacts = false;
  bool get isSyncingContacts => _isSyncingContacts;

  /// Null until the first permission check/request; lets the UI tell
  /// "never asked yet" apart from an actual denial.
  PermissionStatus? _contactsPermissionStatus;
  PermissionStatus? get contactsPermissionStatus => _contactsPermissionStatus;

  bool get contactsPermissionDenied =>
      _contactsPermissionStatus != null &&
      _contactsPermissionStatus != PermissionStatus.granted &&
      _contactsPermissionStatus != PermissionStatus.limited;

  DateTime? _contactsSyncedAt;

  // ---- Chat requests (Bell badge + Chat Requests screen) ----
  List<IncomingChatRequest> _incomingRequests = [];
  List<IncomingChatRequest> get incomingRequests => _incomingRequests;

  int _pendingRequestCount = 0;
  int get pendingRequestCount => _pendingRequestCount;

  bool _isLoadingIncomingRequests = false;
  bool get isLoadingIncomingRequests => _isLoadingIncomingRequests;

  List<ChatMessage> messagesFor(int conversationId) =>
      _messagesByConversation[conversationId] ?? const [];

  bool isLoadingMessages(int conversationId) =>
      _isLoadingMessages[conversationId] ?? false;

  bool hasMoreMessages(int conversationId) =>
      _hasMoreMessages[conversationId] ?? true;

  bool isOtherPartyTyping(int conversationId) =>
      _isTyping[conversationId] ?? false;

  /// Safe to call every time the inbox screen mounts — only connects the
  /// socket and loads the first page once per app session.
  Future<void> init() async {
    if (_initialized) {
      await loadConversations();
      return;
    }
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);

    _currentUserId = SharedPrefsHelper.getInt(ESharedPreferences.user_id);
    if (_currentUserId == null || _currentUserId == 0) return;

    _socket.connect(
      onPersonalMessage: _handleSocketEvent,
      onServerError: _handleServerError,
      onConnected: () {
        _authExpired = false;
        _socketConnected = true;
        notifyListeners();
      },
      onError: (_) {
        _socketConnected = false;
        notifyListeners();
      },
      onAuthError: _handleSocketAuthError,
    );

    await loadConversations();
    unawaited(loadIncomingRequests());
  }

  /// Lightweight alternative to [init] for screens that only need the
  /// unread/request badge counts (e.g. the home page) and shouldn't pay
  /// for a live socket connection just for that — pure REST, never
  /// touches the socket. Safe to call even after [init] already ran (or
  /// runs later): it only ever reads [_currentUserId], never overwrites a
  /// live connection.
  Future<void> refreshBadgeCounts() async {
    _currentUserId ??= SharedPrefsHelper.getInt(ESharedPreferences.user_id);
    if (_currentUserId == null || _currentUserId == 0) return;
    await Future.wait([loadConversations(), loadIncomingRequests()]);
  }

  /// Call after a fresh login (new token saved) to clear the expired-auth
  /// state and reconnect.
  void reconnectAfterLogin() {
    _authExpired = false;
    _initialized = false;
    init();
  }

  /// The socket's STOMP ERROR frame almost always means the token it
  /// connected with is now rejected — try a silent refresh first (the
  /// access token may have simply expired while a valid refresh token is
  /// still on device) and only surface [authExpired] to the UI if that
  /// refresh itself fails.
  Future<void> _handleSocketAuthError() async {
    _socketConnected = false;
    notifyListeners();

    if (_handlingSocketAuthError) return;
    _handlingSocketAuthError = true;
    try {
      final refreshed = await TokenRefreshService.refreshAccessToken();
      if (refreshed) {
        reconnectAfterLogin();
      } else {
        _authExpired = true;
        notifyListeners();
      }
    } finally {
      _handlingSocketAuthError = false;
    }
  }

  /// A backgrounded app's socket is very often already dead by the time
  /// it's foregrounded again — reconnect and refresh whatever conversation
  /// is on screen rather than leaving the user staring at a stale chat.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    _socket.reconnectIfNeeded();
    if (_openConversationId != null) {
      loadInitialMessages(_openConversationId!);
    }
    // Catches the "denied contacts permission, went to Android App
    // Settings, granted it there, came back" path — without this, nothing
    // else ever re-asks, so the New Chat screen would stay on the denied
    // state until the user manually pulls to refresh.
    if (contactsPermissionDenied) {
      unawaited(refreshContacts());
    }
  }

  Future<void> loadConversations() async {
    if (_currentUserId == null) return;
    _isLoadingConversations = true;
    _conversationsError = null;
    notifyListeners();

    try {
      final result = await IntegratedChatApiService.getConversations(
        currentUserId: _currentUserId!,
      );
      result.sort((a, b) {
        final aDate = a.lastMessageAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bDate = b.lastMessageAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        return bDate.compareTo(aDate);
      });
      _conversations = result;
    } catch (e) {
      final message = e.toString().replaceAll('Exception: ', '');
      _conversationsError = message;
      if (message.contains('401') || message.contains('403')) {
        _authExpired = true;
      }
    } finally {
      _isLoadingConversations = false;
      notifyListeners();
    }
  }

  /// Finds (or asks the backend to create) the 1:1 conversation with
  /// [targetUserId], used by "Message this person" entry points anywhere in
  /// the app.
  Future<ChatConversation> startDirectConversation({
    required int targetUserId,
    int? jobId,
  }) async {
    final conversation = await IntegratedChatApiService.createOrGetDirectConversation(
      currentUserId: _currentUserId!,
      targetUserId: targetUserId,
      jobId: jobId,
    );

    final existingIndex = _conversations.indexWhere((c) => c.id == conversation.id);
    if (existingIndex == -1) {
      _conversations.insert(0, conversation);
    } else {
      _conversations[existingIndex] = conversation;
    }
    notifyListeners();
    return conversation;
  }

  // ---- Opening / leaving a conversation screen ----

  Future<void> openConversation(int conversationId, {int? partnerId}) async {
    _openConversationId = conversationId;
    if (_socket.isConnected) {
      _socket.subscribeToConversation(
        conversationId: conversationId,
        onMessage: _handleSocketEvent,
      );
    }
    if (partnerId != null) {
      _loadPresence(partnerId);
      if (_socket.isConnected) _subscribePresence(partnerId);
    }
    if (!_messagesByConversation.containsKey(conversationId)) {
      await loadInitialMessages(conversationId);
    }
    await markRead(conversationId);
  }

  void closeConversation(int conversationId, {int? partnerId}) {
    if (_openConversationId == conversationId) _openConversationId = null;
    _socket.unsubscribeFromConversation(conversationId);
    if (partnerId != null) _socket.unsubscribeFromPresence(partnerId);
  }

  Future<void> _loadPresence(int userId) async {
    try {
      _presenceByUserId[userId] = await IntegratedChatApiService.getUserPresence(
        userId,
      );
      notifyListeners();
    } catch (_) {
      // Non-critical — the AppBar just won't show an online/last-seen label.
    }
  }

  void _subscribePresence(int userId) {
    _socket.subscribeToPresence(
      userId: userId,
      onUpdate: (raw) {
        final data = raw['data'] is Map<String, dynamic>
            ? raw['data'] as Map<String, dynamic>
            : raw;
        _presenceByUserId[userId] = ChatPresence.fromJson(data);
        notifyListeners();
      },
    );
  }

  Future<void> loadInitialMessages(int conversationId) async {
    _isLoadingMessages[conversationId] = true;
    _messagePageLoaded[conversationId] = 0;
    notifyListeners();

    try {
      final page = await IntegratedChatApiService.getMessages(
        conversationId: conversationId,
        page: 0,
        size: _pageSize,
      );
      // Server returns newest-first per page; keep the in-memory list in
      // chronological order (oldest first) so the UI can render it
      // top-to-bottom with a reversed ListView.
      final fetched = page.reversed.toList();
      // A message can arrive over the socket (and get appended by
      // _applyIncomingMessage) WHILE this REST call is still in flight —
      // e.g. right as a conversation is opened. Overwriting the list below
      // would silently drop that live message even though it already
      // bumped the conversation preview, which is exactly the "shows in
      // inbox but missing from the open chat" bug. Merge instead of
      // replacing so nothing already-present gets lost.
      final existing = _messagesByConversation[conversationId] ?? const [];
      final liveOnly = existing.where(
        (live) => !fetched.any(
          (f) =>
              (f.id != null && f.id == live.id) ||
              f.clientMessageId == live.clientMessageId,
        ),
      );
      _messagesByConversation[conversationId] = [...fetched, ...liveOnly]
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      _hasMoreMessages[conversationId] = page.length == _pageSize;
      _messagePageLoaded[conversationId] = 1;
    } catch (_) {
      _messagesByConversation[conversationId] ??= [];
    } finally {
      _isLoadingMessages[conversationId] = false;
      notifyListeners();
    }
  }

  Future<void> loadMoreMessages(int conversationId) async {
    if (isLoadingMessages(conversationId) || !hasMoreMessages(conversationId)) {
      return;
    }
    final nextPage = _messagePageLoaded[conversationId] ?? 0;
    _isLoadingMessages[conversationId] = true;
    notifyListeners();

    try {
      final page = await IntegratedChatApiService.getMessages(
        conversationId: conversationId,
        page: nextPage,
        size: _pageSize,
      );
      final existing = _messagesByConversation[conversationId] ?? [];
      _messagesByConversation[conversationId] = [
        ...page.reversed,
        ...existing,
      ];
      _hasMoreMessages[conversationId] = page.length == _pageSize;
      _messagePageLoaded[conversationId] = nextPage + 1;
    } catch (_) {
      // Keep whatever was already loaded; the user can pull-to-retry.
    } finally {
      _isLoadingMessages[conversationId] = false;
      notifyListeners();
    }
  }

  Future<void> markRead(int conversationId) async {
    if (_currentUserId == null) return;
    try {
      await IntegratedChatApiService.markConversationRead(
        conversationId: conversationId,
        currentUserId: _currentUserId!,
      );
      final messages = _messagesByConversation[conversationId];
      final lastMessageId = (messages != null && messages.isNotEmpty)
          ? messages.last.id
          : null;
      if (lastMessageId != null) {
        _socket.sendStatusUpdate(
          conversationId: conversationId,
          messageId: lastMessageId,
          status: MessageStatus.read.apiValue,
        );
      }
      final index = _conversations.indexWhere((c) => c.id == conversationId);
      if (index != -1 && _conversations[index].unreadCount != 0) {
        _conversations[index] = _conversations[index].copyWith(unreadCount: 0);
        notifyListeners();
      }
    } catch (_) {
      // Non-critical — the next successful call will catch it up.
    }
  }

  // ---- Sending ----

  Future<void> sendTextMessage({
    required int conversationId,
    required String text,
    required int receiverId,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _currentUserId == null) return;

    final message = ChatMessage(
      clientMessageId: _uuid.v4(),
      conversationId: conversationId,
      senderId: _currentUserId!,
      messageType: MessageType.text,
      content: trimmed,
      status: MessageStatus.sending,
      createdAt: DateTime.now(),
    );
    _appendOptimistic(message);

    // receiverId isn't sent to the backend (the strict /app/chat.send DTO
    // doesn't accept it) — kept in the signature so callers don't need to
    // change if the backend later adds receiver-side push routing.
    _dispatchSend(message);
  }

  Future<void> sendAttachment({
    required int conversationId,
    required int receiverId,
    required File file,
    required String fileName,
    required MessageType messageType,
    int? durationSeconds,
  }) async {
    if (_currentUserId == null) return;

    int fileSizeBytes;
    try {
      if (!await file.exists()) throw Exception('File not found');
      fileSizeBytes = await file.length();
      if (fileSizeBytes <= 0) throw Exception('File is empty');
    } catch (_) {
      return; // Never got far enough to show a bubble — nothing to fail.
    }

    final clientMessageId = _uuid.v4();
    var message = ChatMessage(
      clientMessageId: clientMessageId,
      conversationId: conversationId,
      senderId: _currentUserId!,
      messageType: messageType,
      fileName: fileName,
      mediaUrl: file.path, // local path shown immediately while uploading
      fileSizeBytes: fileSizeBytes,
      durationSeconds: durationSeconds,
      status: MessageStatus.sending,
      createdAt: DateTime.now(),
    );
    _appendOptimistic(message);
    await _uploadThenSend(message: message, file: file);
  }

  /// Uploads [file] for [message]'s conversation and, only on success with a
  /// real `mediaUrl`, dispatches the send — never publishes a message whose
  /// mediaUrl didn't actually come back from the upload API (that's exactly
  /// what the backend's "mediaUrl must come from the chat upload API"
  /// rejection is guarding against).
  Future<void> _uploadThenSend({
    required ChatMessage message,
    required File file,
  }) async {
    try {
      final uploaded = await IntegratedChatApiService.uploadAttachment(
        conversationId: message.conversationId,
        file: file,
        messageType: message.messageType,
      );
      if (uploaded.mediaUrl.isEmpty) {
        throw Exception('Upload API returned an empty mediaUrl');
      }
      final confirmed = message.copyWith(mediaUrl: uploaded.mediaUrl);
      _replaceByClientId(
        message.conversationId,
        message.clientMessageId,
        confirmed,
      );
      _dispatchSend(confirmed);
    } catch (_) {
      _markFailed(message.conversationId, message.clientMessageId);
    }
  }

  Future<void> retrySend({
    required int conversationId,
    required String clientMessageId,
    required int receiverId,
  }) async {
    final list = _messagesByConversation[conversationId];
    if (list == null) return;
    final index = list.indexWhere((m) => m.clientMessageId == clientMessageId);
    if (index == -1) return;

    final message = list[index].copyWith(status: MessageStatus.sending);
    list[index] = message;
    notifyListeners();

    // A media message whose mediaUrl is still a local path never made it
    // through the upload API the first time (upload itself failed) — resend
    // would just forward that local path as "mediaUrl", which the backend
    // rejects outright. Re-upload first, same clientMessageId throughout so
    // nothing gets duplicated.
    final isUnuploadedMedia =
        message.messageType.isMedia &&
        !(message.mediaUrl?.startsWith('http') ?? false);
    if (!isUnuploadedMedia) {
      _dispatchSend(message);
      return;
    }

    final localPath = message.mediaUrl;
    final localFile = localPath != null ? File(localPath) : null;
    if (localFile == null || !await localFile.exists()) {
      _markFailed(conversationId, clientMessageId);
      return;
    }
    await _uploadThenSend(message: message, file: localFile);
  }

  void _dispatchSend(ChatMessage message) {
    if (!_socket.isConnected) {
      // No point waiting out the timeout when we already know the socket
      // is down — go straight to the REST path.
      _fallbackToRest(message);
      return;
    }
    _socket.sendMessage(message.toSendPayload());
    // The server echoes the persisted message back over
    // `/user/queue/messages` and `/topic/conversations.{id}`, matched by
    // clientMessageId in _applyIncomingMessage (which cancels this timer).
    // If that confirmation never arrives in time — dropped frame, socket
    // died mid-flight — fall back to REST with the same clientMessageId
    // instead of leaving the bubble stuck on a spinner.
    _pendingSendTimers.remove(message.clientMessageId)?.cancel();
    _pendingSendTimers[message.clientMessageId] = Timer(
      const Duration(seconds: 4),
      () {
        _pendingSendTimers.remove(message.clientMessageId);
        _fallbackToRest(message);
      },
    );
  }

  /// REST retry for a send the socket didn't confirm in time (or errored,
  /// or wasn't connected). Uses the same `clientMessageId` the socket
  /// attempt used — the backend is idempotent on it, so this can't create
  /// a duplicate even if the socket attempt actually landed just after the
  /// timeout fired. Only marks FAILED (with retry) if this also fails —
  /// i.e. both transports were tried.
  Future<void> _fallbackToRest(ChatMessage message) async {
    _pendingSendTimers.remove(message.clientMessageId)?.cancel();
    final list = _messagesByConversation[message.conversationId];
    final index =
        list?.indexWhere((m) => m.clientMessageId == message.clientMessageId) ??
        -1;
    if (index == -1 || list![index].status != MessageStatus.sending) {
      return; // Already confirmed (or already resolved another way).
    }

    try {
      final confirmed = await IntegratedChatApiService.sendMessageViaRest(
        message,
      );
      _applyIncomingMessage(confirmed);
    } catch (_) {
      _markFailed(message.conversationId, message.clientMessageId);
    }
  }

  void sendTyping({required int conversationId, required bool isTyping}) {
    if (_currentUserId == null) return;
    _socket.sendTyping(conversationId: conversationId, isTyping: isTyping);
  }

  // ---- Incoming socket events ----

  void _handleSocketEvent(Map<String, dynamic> raw) {
    final type = (raw['type'] ?? raw['eventType'] ?? 'MESSAGE')
        .toString()
        .toUpperCase();
    // Server events (like /user/queue/errors) wrap the real payload under
    // a `data` key; be tolerant of a flat shape too in case a particular
    // event doesn't.
    final data = raw['data'] is Map<String, dynamic>
        ? raw['data'] as Map<String, dynamic>
        : raw;

    switch (type) {
      case 'TYPING':
        final conversationId = data['conversationId'];
        if (conversationId is int) {
          _isTyping[conversationId] = data['isTyping'] == true;
          notifyListeners();
        }
        break;
      case 'STATUS':
        _applyStatusUpdate(data);
        break;
      case 'CHAT_REQUEST':
        _handleIncomingChatRequestEvent(data);
        break;
      case 'CHAT_REQUEST_ACCEPTED':
        _handleChatRequestAcceptedEvent(data);
        break;
      case 'MESSAGE':
      default:
        _applyIncomingMessage(ChatMessage.fromJson(data));
    }
  }

  /// `/user/queue/messages` event `CHAT_REQUEST` — someone just sent the
  /// signed-in user a request; bumps the Bell badge live.
  void _handleIncomingChatRequestEvent(Map<String, dynamic> data) {
    try {
      final request = IncomingChatRequest.fromJson(data);
      if (_incomingRequests.any((r) => r.requestId == request.requestId)) {
        return;
      }
      _incomingRequests.insert(0, request);
      _pendingRequestCount++;
      notifyListeners();
    } catch (_) {
      // Malformed event — nothing to apply, next loadIncomingRequests()
      // call will reconcile the real state.
    }
  }

  /// `/user/queue/messages` event `CHAT_REQUEST_ACCEPTED` — a request the
  /// signed-in user sent just got accepted; flips that contact to
  /// CONNECTED and surfaces the new conversation immediately.
  void _handleChatRequestAcceptedEvent(Map<String, dynamic> data) {
    final requestId = data['requestId'];
    final conversationId = data['conversationId'];
    final contactIndex = _contacts.indexWhere(
      (c) => c.requestId != null && c.requestId == requestId,
    );
    if (contactIndex != -1) {
      _contacts[contactIndex] = _contacts[contactIndex].copyWith(
        relationship: ContactRelationship.connected,
        conversationId: conversationId is int ? conversationId : null,
      );
      _persistContactCache();
    }
    if (data['conversation'] is Map<String, dynamic>) {
      _upsertConversation(
        ChatConversation.fromJson(data['conversation'] as Map<String, dynamic>),
      );
    }
    notifyListeners();
  }

  /// `/user/queue/errors` payload: `{"type":"ERROR","data":{"errorCode":
  /// "...","message":"..."}}`. The backend gives no id correlating an error
  /// to a specific send, so the most recently dispatched still-pending
  /// message is the one it almost always belongs to.
  void _handleServerError(Map<String, dynamic> raw) {
    if (_pendingSendTimers.isEmpty) return;
    final mostRecentId = _pendingSendTimers.keys.last;
    for (final entry in _messagesByConversation.entries) {
      final index = entry.value.indexWhere(
        (m) => m.clientMessageId == mostRecentId,
      );
      if (index != -1 && entry.value[index].status == MessageStatus.sending) {
        _pendingSendTimers.remove(mostRecentId)?.cancel();
        _fallbackToRest(entry.value[index]);
        break;
      }
    }
  }

  void _applyStatusUpdate(Map<String, dynamic> raw) {
    final conversationId = raw['conversationId'];
    final status = MessageStatus.fromApi(raw['status']?.toString());
    if (conversationId is! int) return;

    final list = _messagesByConversation[conversationId];
    if (list == null) return;
    var changed = false;
    for (var i = 0; i < list.length; i++) {
      if (list[i].senderId == _currentUserId &&
          list[i].status.index < status.index) {
        list[i] = list[i].copyWith(status: status);
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  void _applyIncomingMessage(ChatMessage incoming) {
    _pendingSendTimers.remove(incoming.clientMessageId)?.cancel();
    final conversationId = incoming.conversationId;
    final list = _messagesByConversation.putIfAbsent(conversationId, () => []);

    final byServerId = incoming.id != null
        ? list.indexWhere((m) => m.id == incoming.id)
        : -1;
    final byClientId = list.indexWhere(
      (m) => m.clientMessageId == incoming.clientMessageId,
    );

    if (byServerId != -1) {
      list[byServerId] = incoming;
    } else if (byClientId != -1) {
      list[byClientId] = incoming;
    } else {
      list.add(incoming);
    }

    final isFromOtherUser = incoming.senderId != _currentUserId;
    if (isFromOtherUser && incoming.id != null) {
      // The app is active and the message just landed in memory — that's
      // the definition of "delivered".
      _socket.sendStatusUpdate(
        conversationId: conversationId,
        messageId: incoming.id!,
        status: MessageStatus.delivered.apiValue,
      );
      if (_openConversationId == conversationId) {
        // The conversation is actually on screen right now — immediately
        // promote to read rather than waiting for the next screen-open.
        markRead(conversationId);
      }
    }

    _bumpConversationPreview(incoming);
    notifyListeners();
  }

  void _appendOptimistic(ChatMessage message) {
    final list = _messagesByConversation.putIfAbsent(
      message.conversationId,
      () => [],
    );
    list.add(message);
    _bumpConversationPreview(message);
    notifyListeners();
  }

  void _replaceByClientId(
    int conversationId,
    String clientMessageId,
    ChatMessage replacement,
  ) {
    final list = _messagesByConversation[conversationId];
    if (list == null) return;
    final index = list.indexWhere((m) => m.clientMessageId == clientMessageId);
    if (index != -1) list[index] = replacement;
    notifyListeners();
  }

  void _markFailed(int conversationId, String clientMessageId) {
    _pendingSendTimers.remove(clientMessageId)?.cancel();
    final list = _messagesByConversation[conversationId];
    if (list == null) return;
    final index = list.indexWhere((m) => m.clientMessageId == clientMessageId);
    if (index != -1) {
      list[index] = list[index].copyWith(status: MessageStatus.failed);
      notifyListeners();
    }
  }

  void _bumpConversationPreview(ChatMessage message) {
    final index = _conversations.indexWhere(
      (c) => c.id == message.conversationId,
    );
    if (index == -1) return;

    final isIncoming = message.senderId != _currentUserId;
    final isOpen = _openConversationId == message.conversationId;
    final conversation = _conversations[index];

    _conversations[index] = conversation.copyWith(
      lastMessagePreview: message.messageType == MessageType.text
          ? message.content
          : message.fileName ?? message.messageType.apiValue,
      lastMessageType: message.messageType,
      lastMessageAt: message.createdAt,
      unreadCount: (isIncoming && !isOpen)
          ? conversation.unreadCount + 1
          : conversation.unreadCount,
    );

    if (index != 0) {
      final moved = _conversations.removeAt(index);
      _conversations.insert(0, moved);
    }
  }

  void _upsertConversation(ChatConversation conversation) {
    final index = _conversations.indexWhere((c) => c.id == conversation.id);
    if (index == -1) {
      _conversations.insert(0, conversation);
    } else {
      _conversations[index] = conversation;
    }
  }

  // ---- Contact sync (New Chat screen) ----

  void _persistContactCache() {
    if (_currentUserId == null) return;
    ContactCacheService.write(
      _currentUserId!,
      _contacts,
      _contactsSyncedAt ?? DateTime.now(),
    );
  }

  /// Shows cached contacts instantly (0 ms open), then syncs in the
  /// background if the cache is empty or older than
  /// [ContactCacheService.staleAfter] — never blocks an already-populated
  /// screen behind a full loader.
  Future<void> loadContactsSmooth() async {
    if (_currentUserId == null) return;
    final snapshot = await ContactCacheService.read(_currentUserId!);
    _contacts = snapshot.contacts;
    _contactsSyncedAt = snapshot.syncedAt;
    notifyListeners();

    if (_contacts.isEmpty) {
      await refreshContacts();
    } else if (ContactCacheService.isStale(_contactsSyncedAt)) {
      unawaited(refreshContacts());
    }
  }

  /// Re-reads the device phonebook, syncs it with the backend and
  /// persists the merged result. Used for the first-ever load, the
  /// Refresh action and pull-to-refresh. Only shows the full-screen loader
  /// when there's nothing on screen yet — once contacts are showing, a
  /// refresh runs quietly behind [isSyncingContacts] instead.
  Future<void> refreshContacts() async {
    if (_currentUserId == null) return;
    final showLoader = _contacts.isEmpty;
    if (showLoader) _isLoadingContacts = true;
    _isSyncingContacts = true;
    notifyListeners();

    try {
      final loaded = await DeviceContactService.loadAll();
      _contactsPermissionStatus = loaded.permissionStatus;
      if (!loaded.permissionGranted || loaded.contacts.isEmpty) return;
      final device = loaded.contacts;

      final phones = device.map((c) => c.normalizedPhone).toSet().toList();
      final matches = await IntegratedChatApiService.syncContacts(phones);
      final byPhone = <String, Map<String, dynamic>>{};
      for (final match in matches) {
        final key = (match['normalizedPhone'] ?? match['phone'] ?? '')
            .toString();
        if (key.isNotEmpty) byPhone[key] = match;
      }

      final merged = <String, SyncedContact>{};
      for (final deviceContact in device) {
        final match = byPhone[deviceContact.normalizedPhone];
        merged[deviceContact.normalizedPhone] = match == null
            ? deviceContact
            : SyncedContact.fromMatchJson(
                match,
                deviceContactId: deviceContact.deviceContactId,
                displayName: deviceContact.displayName,
              );
      }
      _contacts = merged.values.toList()
        ..sort(
          (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
        );
      _contactsSyncedAt = DateTime.now();
      _persistContactCache();
    } catch (_) {
      // Keep whatever was already shown (cache or previous sync); the
      // Refresh action / pull-to-refresh can be tried again.
    } finally {
      _isLoadingContacts = false;
      _isSyncingContacts = false;
      notifyListeners();
    }
  }

  /// `POST /api/v1/chat/requests` for a CAN_REQUEST contact. Updates just
  /// that contact in place instead of a full resync. Rethrows on failure
  /// so the tile's own button can show a retry affordance.
  Future<void> sendChatRequest(SyncedContact contact) async {
    if (contact.userId == null) return;
    final result = await IntegratedChatApiService.sendChatRequest(
      contact.userId!,
    );
    final index = _contacts.indexWhere(
      (c) => c.normalizedPhone == contact.normalizedPhone,
    );
    if (index != -1) {
      _contacts[index] = _contacts[index].copyWith(
        relationship: result.isConnected
            ? ContactRelationship.connected
            : ContactRelationship.requestSent,
        requestId: result.requestId,
        conversationId: result.conversationId ?? result.conversation?.id,
      );
      _persistContactCache();
    }
    if (result.conversation != null) _upsertConversation(result.conversation!);
    notifyListeners();
  }

  /// Accepts or cancels an incoming request (REQUEST_RECEIVED on a contact
  /// tile, or from [ChatRequestsScreen]). Returns the result so the caller
  /// can navigate straight into the new conversation on accept.
  Future<ChatRequestResult> respondToRequest({
    required int requestId,
    required bool accept,
  }) async {
    final result = await IntegratedChatApiService.respondToChatRequest(
      requestId: requestId,
      accept: accept,
    );

    _incomingRequests.removeWhere((r) => r.requestId == requestId);
    if (_pendingRequestCount > 0) _pendingRequestCount--;

    final contactIndex = _contacts.indexWhere(
      (c) => c.requestId == requestId,
    );
    if (contactIndex != -1) {
      _contacts[contactIndex] = accept
          ? _contacts[contactIndex].copyWith(
              relationship: ContactRelationship.connected,
              conversationId:
                  result.conversationId ?? result.conversation?.id,
            )
          : _contacts[contactIndex].copyWith(
              relationship: ContactRelationship.canRequest,
              clearRequestId: true,
            );
      _persistContactCache();
    }
    if (accept && result.conversation != null) {
      _upsertConversation(result.conversation!);
    }
    notifyListeners();
    return result;
  }

  /// Adds a brand-new device contact, then syncs just that number with the
  /// backend so its registration status shows up without a full resync.
  Future<bool> addContact({required String name, required String phone}) async {
    final deviceContactId = await DeviceContactService.addContact(
      name: name,
      phone: phone,
    );
    if (deviceContactId == null) return false;
    await _syncSingleNumber(
      phone,
      displayName: name,
      deviceContactId: deviceContactId,
    );
    return true;
  }

  /// Edits an existing device contact's name/number, then re-syncs that
  /// number the same way [addContact] does.
  Future<bool> editContact({
    required String deviceContactId,
    required String name,
    required String phone,
  }) async {
    final edited = await DeviceContactService.editContact(
      deviceContactId: deviceContactId,
      name: name,
      phone: phone,
    );
    if (!edited) return false;
    await _syncSingleNumber(
      phone,
      displayName: name,
      deviceContactId: deviceContactId,
    );
    return true;
  }

  /// Opens the SMS invite composer for a NOT_REGISTERED contact. Routed
  /// through the provider (rather than the screen calling
  /// [DeviceContactService] directly) so every device/API touchpoint for
  /// this feature goes through one place.
  Future<bool> inviteContact(String phone) => DeviceContactService.sendInviteSms(phone);

  /// Opens the device's app-settings page — used by the New Chat screen's
  /// "Open Settings" action when the contacts permission is
  /// permanently denied/restricted, where re-requesting shows no dialog.
  Future<void> openContactsSettings() => DeviceContactService.openSettings();

  /// Updates the cache instantly with the name/number just saved on-device
  /// (so the user sees it right away), then syncs just that number with
  /// the backend so its userId/relationship fills in without a full
  /// resync.
  Future<void> _syncSingleNumber(
    String phone, {
    required String displayName,
    String? deviceContactId,
  }) async {
    final normalized = ContactCacheService.normalizePhone(phone);
    final localIndex = deviceContactId == null
        ? -1
        : _contacts.indexWhere((c) => c.deviceContactId == deviceContactId);
    final localEntry = SyncedContact(
      deviceContactId: deviceContactId ?? normalized,
      displayName: displayName,
      phone: phone,
      normalizedPhone: normalized,
    );
    if (localIndex != -1) {
      _contacts[localIndex] = localEntry;
    } else {
      _contacts.insert(0, localEntry);
    }
    notifyListeners();

    try {
      final matches = await IntegratedChatApiService.syncContacts([
        normalized,
      ]);
      if (matches.isNotEmpty) {
        final matched = SyncedContact.fromMatchJson(
          matches.first,
          deviceContactId: localEntry.deviceContactId,
          displayName: displayName,
        );
        final i = _contacts.indexWhere(
          (c) => c.deviceContactId == localEntry.deviceContactId,
        );
        if (i != -1) _contacts[i] = matched;
      }
    } catch (_) {
      // On-device save already succeeded; the next full refresh will
      // catch up the backend match if this call failed.
    }
    _persistContactCache();
    notifyListeners();
  }

  // ---- Chat requests (Bell badge + Chat Requests screen) ----

  Future<void> loadIncomingRequests() async {
    _isLoadingIncomingRequests = true;
    notifyListeners();
    try {
      final page = await IntegratedChatApiService.getIncomingRequests();
      _incomingRequests = page.requests;
      _pendingRequestCount = page.pendingCount;
    } catch (_) {
      // Keep whatever was already shown; the screen's own retry/pull will
      // try again.
    } finally {
      _isLoadingIncomingRequests = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final timer in _pendingSendTimers.values) {
      timer.cancel();
    }
    _pendingSendTimers.clear();
    _socket.disconnect();
    super.dispose();
  }
}
