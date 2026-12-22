import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart' show PermissionStatus;
import 'package:geolocator/geolocator.dart' show Position;
import 'package:job_circle/src/constants/enum.dart';
import 'package:job_circle/src/model/integrated_chat/chat_connection_models.dart';
import 'package:job_circle/src/model/integrated_chat/chat_connections_overview_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_conversation_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/model/integrated_chat/chat_label_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_metadata.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_reaction_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_presence_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_request_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_starred_message_model.dart';
import 'package:job_circle/src/model/integrated_chat/connect_by_phone_model.dart';
import 'package:job_circle/src/model/integrated_chat/quick_reply_model.dart';
import 'package:job_circle/src/model/integrated_chat/synced_contact_model.dart';
import 'package:job_circle/src/services/auth/token_refresh_service.dart';
import 'package:job_circle/src/services/integrated_chat/chat_location_service.dart';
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

  ChatConversation? conversationById(int id) {
    for (final c in _conversations) {
      if (c.id == id) return c;
    }
    return null;
  }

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
  final Map<int, Timer> _typingExpiryTimers = {};
  int? _openConversationId;

  // ---- Starred messages ----
  List<StarredMessageItem> _starredMessages = [];
  List<StarredMessageItem> get starredMessages => _starredMessages;

  bool _isLoadingStarred = false;
  bool get isLoadingStarred => _isLoadingStarred;

  bool _hasMoreStarred = true;
  bool get hasMoreStarred => _hasMoreStarred;

  int _starredPage = 0;
  String _starredQuery = '';

  // ---- Message pinning (shared across conversation participants) ----
  static const int maxPinnedMessagesPerConversation = 4;
  final Map<int, List<ChatMessage>> _pinnedMessagesByConversation = {};
  final Map<int, int> _pinnedMaxByConversation = {};
  final Map<int, Timer> _pinExpiryTimers = {};

  // ---- Message reactions ----
  static const List<String> defaultQuickReactionEmojis = [
    '👍',
    '❤️',
    '😂',
    '😮',
    '😢',
    '🙏',
  ];
  static const int _maxQuickReactionEmojis = 7;
  List<String> _quickReactionEmojis = List.of(defaultQuickReactionEmojis);
  List<String> get quickReactionEmojis => _quickReactionEmojis;

  /// Dedupes a `MESSAGE_REACTION` event delivered on both
  /// `/topic/conversations.{id}` and `/user/queue/messages` for the inbox
  /// preview specifically — keyed by messageId, recording the key of
  /// whichever personalized (`viewerUserId == currentUserId`) frame was
  /// last applied so a later third-person echo of the same event doesn't
  /// overwrite it with the generic preview text.
  final Map<int, String> _personalizedReactionEventKeys = {};

  // ---- Quick replies ----
  List<QuickReplyModel> _quickReplies = [];
  List<QuickReplyModel> get quickReplies => _quickReplies;

  bool _isLoadingQuickReplies = false;
  bool get isLoadingQuickReplies => _isLoadingQuickReplies;

  bool _isSavingQuickReply = false;
  bool get isSavingQuickReply => _isSavingQuickReply;

  String? _quickReplyError;
  String? get quickReplyError => _quickReplyError;

  // ---- Custom chat labels (lists) ----
  List<ChatLabel> _labels = [];
  List<ChatLabel> get labels => _labels;

  bool _isLoadingLabels = false;
  bool get isLoadingLabels => _isLoadingLabels;

  bool _isSavingLabel = false;
  bool get isSavingLabel => _isSavingLabel;

  /// The open conversation's other participant — remembered (not just
  /// passed through transiently) so a socket reconnect can re-subscribe
  /// `/topic/presence.{id}` for whoever is still on screen.
  int? _openPartnerId;

  /// One-shot signal for "this conversation was just deleted/cleared" —
  /// set right before a [notifyListeners] call so any open
  /// [IntegratedChatDetailScreen] listening for it can pop itself, then
  /// cleared again immediately after that same call returns. Never stays
  /// set past the notify cycle that announced it, so a conversation id
  /// getting reused later (e.g. a fresh chat started again with the same
  /// person) can never see a stale match and self-pop on open.
  int? _lastDeletedConversationId;
  int? get lastDeletedConversationId => _lastDeletedConversationId;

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

  /// "My Circle" = contacts the user already has an active chat with (the
  /// ones showing a direct Chat button); everyone else — Request/
  /// Requested/Accept/Invite — is "Phone Contact".
  bool _isCircleContact(SyncedContact c) =>
      c.relationship == ContactRelationship.connected && c.conversationId != null;

  bool get hasCircleContacts => _contacts.any(_isCircleContact);
  List<SyncedContact> get circleContacts =>
      _contacts.where(_isCircleContact).toList();
  List<SyncedContact> get phoneContacts =>
      _contacts.where((c) => !_isCircleContact(c)).toList();

  /// Direct conversations that represent an active connection — the
  /// phonebook-free equivalent of [circleContacts] for screens that only
  /// need "who am I already connected with" and must NOT trigger the
  /// device contacts permission prompt to show it (sourced purely from
  /// [loadConversations], a plain REST call).
  List<ChatConversation> get connectedConversations => _conversations
      .where(
        (c) =>
            c.conversationType == ConversationType.direct &&
            c.connectionStatus != 'DISCONNECTED' &&
            c.connected != false &&
            c.canSendMessage,
      )
      .toList();

  /// Chat requests THIS user sent that are still pending — mirrors the
  /// "Requested" rows on the New Chat screen's Phone Contact tab (same
  /// underlying phonebook-synced data). [overviewSentRequests] below is the
  /// phonebook-free equivalent now used by [ChatRequestsScreen] and the
  /// 3-tab connections overview screen.
  List<SyncedContact> get sentRequestContacts => _contacts
      .where((c) => c.relationship == ContactRelationship.requestSent)
      .toList();

  // ---- Unified connections overview (GET /chat/connections/overview) ----
  // Powers the 3-tab connections overview screen, ChatRequestsScreen, and
  // the New Chat screen's My Circle tab — a single REST-only source for
  // "who I'm connected with" / "requests I've received" / "requests I've
  // sent", independent of the device-contacts sync used elsewhere in this
  // provider. Kept entirely separate from [_contacts]/[circleContacts]/
  // [sentRequestContacts]/[incomingRequests] — none of those are touched by
  // anything below, so every existing caller of those keeps working as-is.
  ConnectionsOverviewResponse? _connectionsOverview;
  bool _isLoadingOverview = false;
  String? _overviewError;
  String _overviewQuery = '';
  int _overviewRequestToken = 0;

  ConnectionsOverviewResponse? get connectionsOverview => _connectionsOverview;
  bool get isLoadingOverview => _isLoadingOverview;
  String? get overviewError => _overviewError;
  String get overviewQuery => _overviewQuery;

  List<ChatCircleUser> get overviewConnections =>
      _connectionsOverview?.connections ?? const [];
  List<ChatCircleUser> get overviewReceivedRequests =>
      _connectionsOverview?.receivedRequests ?? const [];
  List<ChatCircleUser> get overviewSentRequests =>
      _connectionsOverview?.sentRequests ?? const [];
  ConnectionsOverviewCounts get overviewCounts =>
      _connectionsOverview?.counts ?? const ConnectionsOverviewCounts();

  /// Fetches `GET /api/v1/chat/connections/overview`. Always requests the
  /// full `ALL` payload (every list + the counts together) regardless of
  /// which single tab triggered the call — the three tabs/screens that use
  /// this share one cached response, so a partial/tab-scoped fetch would
  /// risk wiping the other two lists' already-loaded data on the next
  /// render. [q] is trimmed and clamped to 100 chars, matching the
  /// backend's own limit; omitted/empty clears the filter.
  ///
  /// A monotonically increasing request token guards against a slow
  /// earlier call overwriting a newer one's result (e.g. firing again
  /// right after a pull-to-refresh). On failure, [_overviewError] is set
  /// but [_connectionsOverview] is left exactly as it was — the previous
  /// lists stay on screen instead of the UI going blank.
  Future<void> fetchConnectionsOverview({String? q, int page = 0}) async {
    final trimmed = (q ?? _overviewQuery).trim();
    final clamped = trimmed.length > 100 ? trimmed.substring(0, 100) : trimmed;
    _overviewQuery = clamped;
    final token = ++_overviewRequestToken;
    _isLoadingOverview = true;
    _overviewError = null;
    notifyListeners();

    try {
      final result = await IntegratedChatApiService.getConnectionsOverview(
        tab: 'ALL',
        q: clamped.isEmpty ? null : clamped,
        page: page,
      );
      if (token != _overviewRequestToken) return;
      _connectionsOverview = result;
    } catch (e) {
      if (token != _overviewRequestToken) return;
      _overviewError = e.toString().replaceAll('Exception: ', '');
    } finally {
      if (token == _overviewRequestToken) {
        _isLoadingOverview = false;
        notifyListeners();
      }
    }
  }

  /// Withdraws a Sent request shown via [overviewSentRequests] — same
  /// underlying `DELETE /requests/{id}` call [withdrawChatRequest] uses for
  /// the phonebook-based Sent list, just addressed by bare `requestId`
  /// since a [ChatCircleUser] row isn't tied to a device contact. Re-fetches
  /// the overview afterward (success or failure) so the three lists/counts
  /// resync with the server either way.
  Future<void> withdrawOverviewRequest(int requestId) async {
    try {
      await IntegratedChatApiService.withdrawChatRequest(requestId);
    } finally {
      unawaited(fetchConnectionsOverview());
    }
  }

  /// `CONNECTIONS_CHANGED` socket event — applies the fresh badge counts
  /// immediately from `data.counts`, then re-fetches the overview so the
  /// three lists catch up too. Only acts if the overview has been loaded at
  /// least once this session (nothing to keep in sync otherwise).
  void _handleConnectionsChangedEvent(Map<String, dynamic> data) {
    if (_connectionsOverview == null) return;
    final counts = data['counts'];
    if (counts is Map) {
      _connectionsOverview = _connectionsOverview!.copyWithCounts(
        ConnectionsOverviewCounts.fromJson(counts as Map<String, dynamic>),
      );
      notifyListeners();
    }
    unawaited(fetchConnectionsOverview());
  }

  /// Live client-side search within whichever contact list the caller is
  /// currently showing (My Circle or Phone Contact) — no API call.
  List<SyncedContact> searchContacts(List<SyncedContact> source, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return source;
    return source
        .where((c) => c.label.toLowerCase().contains(q) || c.phone.contains(q))
        .toList();
  }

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
      unawaited(loadLabels());
      return;
    }
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);
    _loadRecentReactionEmojis();

    _currentUserId = SharedPrefsHelper.getInt(ESharedPreferences.user_id);
    if (_currentUserId == null || _currentUserId == 0) return;

    _socket.connect(
      onPersonalMessage: _handleSocketEvent,
      onServerError: _handleServerError,
      onConnected: () {
        _authExpired = false;
        _socketConnected = true;
        _resubscribeOpenTopics();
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
    unawaited(loadLabels());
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
    unawaited(loadLabels());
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
      _conversations = result.map(_mergeLocalPreviewTicks).toList();
      _resortConversations();
      _subscribeAllConversationTopics();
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

  /// A conversations REST/socket (`CONVERSATION`) payload doesn't always
  /// reliably carry `lastMessageId`/`lastMessageSenderId`/
  /// `lastMessageStatus`, but a live `MESSAGE`/`STATUS` socket event does
  /// set them locally (see [_bumpConversationPreview]/[_applyStatusUpdate])
  /// — without this, the periodic 15s refresh (pull-to-refresh, or a
  /// `CONVERSATION` upsert) would wipe that tick state back to null moments
  /// after a live update set it, just from re-fetching the same
  /// still-current conversation. Only preserved when the fresh fetch
  /// doesn't already supply its own values and the last message hasn't
  /// actually changed since.
  ChatConversation _mergeLocalPreviewTicks(ChatConversation fresh) {
    if (fresh.lastMessageSenderId != null || fresh.lastMessageStatus != null) {
      return fresh;
    }
    ChatConversation? existing;
    for (final c in _conversations) {
      if (c.id == fresh.id) {
        existing = c;
        break;
      }
    }
    if (existing == null || existing.lastMessageAt != fresh.lastMessageAt) {
      return fresh;
    }
    return fresh.copyWith(
      lastMessageId: existing.lastMessageId,
      lastMessageSenderId: existing.lastMessageSenderId,
      lastMessageStatus: existing.lastMessageStatus,
    );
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

    // Deliberately NOT inserted into the inbox list yet — a brand new (or
    // still-empty) direct conversation only belongs in the inbox once a
    // message has actually been sent in it (see `_bumpConversationPreview`,
    // which upserts/refreshes the inbox tile the moment that happens). If
    // it's already a known conversation (has prior messages), refresh its
    // existing inbox entry so stale favorite/pin/preview state doesn't
    // linger — but still don't insert a brand new one.
    final existingIndex = _conversations.indexWhere((c) => c.id == conversation.id);
    if (existingIndex != -1) {
      _conversations[existingIndex] = conversation;
      notifyListeners();
    }
    return conversation;
  }

  // ---- Opening / leaving a conversation screen ----

  Future<void> openConversation(int conversationId, {int? partnerId}) async {
    _openConversationId = conversationId;
    _openPartnerId = partnerId;
    if (_socket.isConnected) {
      _socket.subscribeToConversation(
        conversationId: conversationId,
        onMessage: _handleSocketEvent,
      );
    }
    if (partnerId != null) {
      _seedPresenceFromParticipant(conversationId, partnerId);
      _loadPresence(partnerId);
      if (_socket.isConnected) _subscribePresence(partnerId);
    }
    // Always re-fetch (never conditionally skipped just because something's
    // already cached) — e.g. the very first message after a request gets
    // accepted can reach the inbox via a `CONVERSATION`/`MESSAGE` event
    // before this screen ever opens, without ever populating this
    // conversation's own message list. `loadInitialMessages` merges with
    // whatever's already cached rather than replacing it, so this is safe
    // and never loses an already-appended live/optimistic message.
    await loadInitialMessages(conversationId);
    await markRead(conversationId);
  }

  void closeConversation(int conversationId, {int? partnerId}) {
    if (_openConversationId == conversationId) {
      _openConversationId = null;
      _openPartnerId = null;
    }
    // Deliberately NOT unsubscribing from the conversation's topic here —
    // the inbox list (shown right after this) still needs it to keep
    // receiving that conversation's TYPING events for its "typing..."
    // preview. See [_subscribeAllConversationTopics]; the subscription is
    // only ever torn down when the conversation itself is removed from
    // the inbox (see [_removeConversationLocally]).
    if (partnerId != null) _socket.unsubscribeFromPresence(partnerId);
  }

  /// `ConversationResponseDTO.participants[].online` / `lastSeenAt` — an
  /// instant "last known" presence the moment a conversation opens,
  /// before the dedicated `GET .../presence` call (or a live
  /// `/topic/presence` push) has a chance to respond. Never overwrites
  /// presence that's already been loaded — that's always fresher.
  void _seedPresenceFromParticipant(int conversationId, int partnerId) {
    if (_presenceByUserId.containsKey(partnerId)) return;
    ChatConversation? conversation;
    for (final c in _conversations) {
      if (c.id == conversationId) {
        conversation = c;
        break;
      }
    }
    final participant = conversation?.otherParticipant(_currentUserId ?? 0);
    if (participant == null) return;
    if (participant.online == null && participant.lastSeenAt == null) return;
    _presenceByUserId[partnerId] = ChatPresence(
      online: participant.online ?? false,
      lastSeenAt: participant.lastSeenAt,
    );
  }

  /// WhatsApp-style: the inbox list shows a live "typing..." preview for
  /// *any* conversation, not just the one currently open in the detail
  /// screen. The backend only ever broadcasts TYPING on that
  /// conversation's own topic (`/topic/conversations.{id}`), so the only
  /// way to receive it while sitting on the list is to stay subscribed to
  /// every conversation's topic for as long as it's in the inbox — not
  /// just the one that's open. Cheap/safe to call repeatedly:
  /// [IntegratedChatSocketService.subscribeToConversation] replaces any
  /// existing subscription for the same conversation rather than doubling
  /// it up.
  void _subscribeAllConversationTopics() {
    if (!_socket.isConnected) return;
    for (final conversation in _conversations) {
      _socket.subscribeToConversation(
        conversationId: conversation.id,
        onMessage: _handleSocketEvent,
      );
    }
  }

  /// The STOMP client is rebuilt from scratch on every (re)connect (see
  /// [IntegratedChatSocketService]), so any conversation/presence topic
  /// subscribed before a drop is gone — this restores whatever's still
  /// open and resyncs it, so a brief disconnect never leaves the open
  /// chat silently stale. A no-op on the very first connect (nothing's
  /// open yet).
  void _resubscribeOpenTopics() {
    _subscribeAllConversationTopics();
    final conversationId = _openConversationId;
    if (conversationId != null) {
      _socket.subscribeToConversation(
        conversationId: conversationId,
        onMessage: _handleSocketEvent,
      );
      unawaited(loadInitialMessages(conversationId));
      unawaited(markRead(conversationId));
    }
    final partnerId = _openPartnerId;
    if (partnerId != null) {
      _subscribePresence(partnerId);
      unawaited(_loadPresence(partnerId));
    }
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
      // Offset-based pagination can re-return a message already in
      // [existing] if a new one arrived between pages and shifted the
      // offsets — drop those instead of rendering the same message
      // twice (two widgets would then share that message's cached
      // GlobalKey, which crashes with "Multiple widgets used the same
      // GlobalKey").
      final newOnly = page.where(
        (f) => !existing.any(
          (e) =>
              (f.id != null && f.id == e.id) ||
              f.clientMessageId == e.clientMessageId,
        ),
      );
      _messagesByConversation[conversationId] = [
        ...newOnly.toList().reversed,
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
        // Same additive relationship as the DELIVERED call: the proven
        // `/app/chat.status` send stays, `/app/chat.read` is on top of it.
        _socket.sendStatusUpdate(
          conversationId: conversationId,
          messageId: lastMessageId,
          status: MessageStatus.read.apiValue,
        );
        _socket.sendRead(
          conversationId: conversationId,
          lastReadMessageId: lastMessageId,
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

  /// "Read all" overflow-menu action — marks every currently-unread
  /// conversation read in one go, reusing the same per-conversation call
  /// (and its socket status-update/preview-reset side effects) as opening
  /// a chat would.
  Future<void> markAllRead() async {
    final unreadIds = _conversations
        .where((c) => c.unreadCount > 0)
        .map((c) => c.id)
        .toList();
    await Future.wait(unreadIds.map(markRead));
  }

  // ---- Sending ----

  Future<void> sendTextMessage({
    required int conversationId,
    required String text,
    required int receiverId,
    ChatMessage? replyTo,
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
      replyToMessageId: replyTo?.id,
      replyTo: _previewFor(replyTo),
    );
    _appendOptimistic(message);

    // receiverId isn't sent to the backend (the strict /app/chat.send DTO
    // doesn't accept it) — kept in the signature so callers don't need to
    // change if the backend later adds receiver-side push routing.
    _dispatchSend(message);
  }

  /// Builds the local quote preview shown on an optimistic reply straight
  /// away — the real one comes back from the server/socket echo, but the
  /// bubble shouldn't sit without its quote block for however long that
  /// takes to arrive.
  ChatReplyPreview? _previewFor(ChatMessage? original) {
    if (original == null || original.id == null) return null;
    String senderName;
    if (original.senderId == _currentUserId) {
      senderName = 'You';
    } else {
      final conversation = _conversations.firstWhere(
        (c) => c.id == original.conversationId,
        orElse: () =>
            ChatConversation(id: -1, conversationType: ConversationType.direct),
      );
      senderName =
          conversation.otherParticipant(_currentUserId ?? 0)?.name ?? '';
    }
    return ChatReplyPreview(
      messageId: original.id!,
      senderId: original.senderId,
      senderName: senderName,
      messageType: original.messageType,
      previewText: original.previewText,
      deleted: original.isDeleted,
    );
  }

  Future<void> sendAttachment({
    required int conversationId,
    required int receiverId,
    required File file,
    required String fileName,
    required MessageType messageType,
    int? durationSeconds,
    String? caption,
    ChatMessage? replyTo,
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

    final extension = fileName.split('.').last.toLowerCase();
    if (IntegratedChatApiService.isSizeLimitedDocumentExtension(extension) &&
        fileSizeBytes > IntegratedChatApiService.maxDocumentBytes) {
      // Also never got far enough to show a bubble — the caller shows a
      // clear "too large" message instead.
      throw ChatFileTooLargeException(
        maxBytes: IntegratedChatApiService.maxDocumentBytes,
        actualBytes: fileSizeBytes,
      );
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
      caption: caption,
      replyToMessageId: replyTo?.id,
      replyTo: _previewFor(replyTo),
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
        caption: message.caption,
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

  Future<void> sendLocationMessage({
    required int conversationId,
    required int receiverId,
    required double latitude,
    required double longitude,
    String? placeName,
    String? address,
    ChatMessage? replyTo,
  }) async {
    if (_currentUserId == null) return;

    final message = ChatMessage(
      clientMessageId: _uuid.v4(),
      conversationId: conversationId,
      senderId: _currentUserId!,
      messageType: MessageType.location,
      status: MessageStatus.sending,
      createdAt: DateTime.now(),
      replyToMessageId: replyTo?.id,
      replyTo: _previewFor(replyTo),
      locationMetadata: LocationMetadata(
        latitude: latitude,
        longitude: longitude,
        placeName: placeName,
        address: address,
      ),
    );
    _appendOptimistic(message);
    _dispatchSend(message);
  }

  Future<void> sendContactMessage({
    required int conversationId,
    required int receiverId,
    required String fullName,
    required String phone,
    List<String> phones = const [],
    String? email,
    String? organization,
    ChatMessage? replyTo,
  }) async {
    if (_currentUserId == null) return;

    final message = ChatMessage(
      clientMessageId: _uuid.v4(),
      conversationId: conversationId,
      senderId: _currentUserId!,
      messageType: MessageType.contact,
      status: MessageStatus.sending,
      createdAt: DateTime.now(),
      replyToMessageId: replyTo?.id,
      replyTo: _previewFor(replyTo),
      contactMetadata: ContactMetadata(
        fullName: fullName,
        phone: phone,
        phones: phones,
        email: email,
        organization: organization,
        userId: _lookupKnownUserId(phone),
      ),
    );
    _appendOptimistic(message);
    _dispatchSend(message);
  }

  /// Resolves a shared contact's phone to a JobCircle [SyncedContact.userId]
  /// when that number is already in this user's synced contacts — purely a
  /// nice-to-have for the backend, which doesn't require it.
  int? _lookupKnownUserId(String phone) {
    final normalized = ContactCacheService.normalizePhone(phone);
    for (final contact in _contacts) {
      if (contact.normalizedPhone == normalized && contact.userId != null) {
        return contact.userId;
      }
    }
    return null;
  }

  // ---- Location picker & contact-share support ----

  Future<Position?> getCurrentDeviceLocation() =>
      ChatLocationService.getCurrentDeviceLocation();

  Future<List<LocationSearchResult>> searchPlaces(String query) =>
      ChatLocationService.searchPlaces(query);

  Future<ResolvedPlace> reverseGeocodeLocation(
    double latitude,
    double longitude,
  ) => ChatLocationService.reverseGeocode(latitude, longitude);

  Future<ContactsPickResult> loadContactsForSharing() =>
      DeviceContactService.loadAllForSharing();

  /// Saves a contact shared over chat into the device's phonebook. Returns
  /// false on denied permission or any other failure — the caller shows a
  /// plain failure snackbar either way.
  Future<bool> saveSharedContactToDevice(ContactMetadata contact) {
    final phones = contact.phones.isNotEmpty ? contact.phones : [contact.phone];
    return DeviceContactService.saveSharedContact(
      fullName: contact.fullName,
      phones: phones,
      email: contact.email,
      organization: contact.organization,
    );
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
    } on ChatUserUnavailableException catch (e) {
      // The other side's account was deleted/blocked/deactivated since this
      // conversation was opened — keep the failed bubble (never wipe
      // history) and flip the cached conversation to the same
      // locked/no-profile state a disconnect already shows, instead of
      // leaving it looking like any other transient send failure.
      _markFailed(message.conversationId, message.clientMessageId);
      _applyUserUnavailable(message.conversationId, e.message);
    } catch (_) {
      _markFailed(message.conversationId, message.clientMessageId);
    }
  }

  /// Flips a cached conversation to the unavailable/locked state a
  /// `CHAT_USER_UNAVAILABLE` error (REST or STOMP) reports — same
  /// `canSendMessage`/`canViewProfile`/`connectionStatusMessage` fields the
  /// existing disconnect banner already renders, so no separate UI path is
  /// needed. No-ops if the conversation isn't cached (nothing to patch);
  /// `notifyListeners()` only, no `BuildContext`.
  void _applyUserUnavailable(int conversationId, String reason) {
    final index = _conversations.indexWhere((c) => c.id == conversationId);
    if (index == -1) return;
    _conversations[index] = _conversations[index].copyWith(
      canSendMessage: false,
      canViewProfile: false,
      connectionStatusMessage: reason,
    );
    notifyListeners();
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
        _handleTypingEvent(data);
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
      case 'CHAT_REQUEST_WITHDRAWN':
        _handleChatRequestWithdrawnEvent(data);
        break;
      case 'MESSAGE_EDITED':
        _applyIncomingMessage(ChatMessage.fromJson(data));
        break;
      case 'MESSAGE_DELETED':
        _handleMessageDeletedEvent(data);
        break;
      case 'MESSAGE_STARRED':
        _handleMessageStarredEvent(data);
        break;
      case 'MESSAGE_PINNED':
        _handleMessagePinnedEvent(data);
        break;
      case 'MESSAGE_UNPINNED':
        _handleMessageUnpinnedEvent(data);
        break;
      case 'MESSAGE_REACTION':
        _handleMessageReactionEvent(data);
        break;
      case 'CONVERSATION_DELETED':
        _handleConversationDeletedEvent(data);
        break;
      case 'CONVERSATION_CLEARED':
        _handleConversationClearedEvent(data);
        break;
      case 'CONVERSATION':
        // A cleared conversation reappearing after a new message may be
        // announced with the full conversation object first, ahead of the
        // MESSAGE event for the message that revived it — upsert it so
        // that MESSAGE event (processed right after, same personal queue)
        // finds it already in the inbox instead of re-fetching.
        _handleConversationUpsertEvent(data);
        break;
      case 'CONNECTION_DISCONNECTED':
        _applyConnectionStatusEvent(data, connected: false);
        break;
      case 'CONNECTION_RECONNECTED':
        _applyConnectionStatusEvent(data, connected: true);
        break;
      case 'CONNECTIONS_CHANGED':
        _handleConnectionsChangedEvent(data);
        break;
      case 'MESSAGE':
      default:
        _applyIncomingMessage(ChatMessage.fromJson(data));
    }
  }

  /// `TYPING` socket event. Ignores the sender's own echo (some backends
  /// broadcast a typing event to the whole conversation topic, sender
  /// included), and auto-hides after ~5s if the matching "stopped typing"
  /// event never arrives — a dropped frame or the other side backgrounding
  /// mid-keystroke would otherwise leave "typing..." stuck forever.
  void _handleTypingEvent(Map<String, dynamic> data) {
    final conversationId = data['conversationId'];
    if (conversationId is! int) return;

    final eventUserId = data['userId'];
    if (eventUserId != null && eventUserId == _currentUserId) return;

    // Read both spellings defensively — this client always sends
    // "isTyping" (proven working), but tolerates a server that echoes
    // back "typing" instead without caring which one actually shows up.
    final isTyping = data['isTyping'] == true || data['typing'] == true;

    _typingExpiryTimers.remove(conversationId)?.cancel();
    _isTyping[conversationId] = isTyping;
    notifyListeners();

    if (isTyping) {
      _typingExpiryTimers[conversationId] = Timer(
        const Duration(seconds: 5),
        () {
          _typingExpiryTimers.remove(conversationId);
          _isTyping[conversationId] = false;
          notifyListeners();
        },
      );
    }
  }

  /// `MESSAGE_DELETED` socket event. `deletedForEveryone: true` keeps the
  /// bubble on both sides showing "This message was deleted".
  /// `deletedForEveryone: false` is a "for me" delete — removes the
  /// message from the local list entirely instead.
  void _handleMessageDeletedEvent(Map<String, dynamic> data) {
    final forEveryone = data['deletedForEveryone'] == true;
    final rawId = data['id'] ?? data['messageId'];
    final messageId = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
    if (messageId == null) return;

    if (forEveryone) {
      // Some backends broadcast this event as a minimal payload (just the
      // id + the deleted flags), not the full MessageResponseDTO —
      // rebuilding from the ALREADY-KNOWN local message (instead of
      // trusting `ChatMessage.fromJson(data)` to carry a correct
      // senderId/clientMessageId on its own) is what makes
      // `_applyIncomingMessage` match it in place. Trusting an incomplete
      // payload instead let it fail that match and get appended as a
      // brand-new message — rendering as a second, wrong-side phantom
      // "This message was deleted" bubble.
      ChatMessage? previous;
      for (final list in _messagesByConversation.values) {
        final index = list.indexWhere((m) => m.id == messageId);
        if (index != -1) {
          previous = list[index];
          break;
        }
      }
      if (previous == null) {
        // Not currently loaded into any open conversation's message list
        // (e.g. that chat was never opened this session, or the message
        // sits outside the loaded page) — there's no in-memory bubble to
        // convert to a placeholder, but the Starred screen still has to
        // drop it immediately if it was starred.
        final wasStarred = _starredMessages.any(
          (item) => item.message.id == messageId,
        );
        if (wasStarred) {
          _starredMessages.removeWhere(
            (item) => item.message.id == messageId,
          );
          notifyListeners();
        }
        return;
      }
      final rawDeletedBy = data['deletedByUserId'] ?? data['deletedBy'];
      final deletedByUserId = rawDeletedBy is int
          ? rawDeletedBy
          : int.tryParse(rawDeletedBy?.toString() ?? '');
      final deleted = ChatMessage(
        id: previous.id,
        clientMessageId: previous.clientMessageId,
        conversationId: previous.conversationId,
        senderId: previous.senderId,
        messageType: previous.messageType,
        status: previous.status,
        createdAt: previous.createdAt,
        deleted: true,
        deletedForEveryone: true,
        deletedByUserId: deletedByUserId,
        deletedAt: parseUtcTimestamp(data['deletedAt']) ?? DateTime.now(),
      );
      _applyIncomingMessage(deleted);

      // Inbox tile: only touch it when the backend says this deleted
      // message IS the conversation's current latest one — trusting that
      // explicit flag instead of re-deriving it locally. Deliberately
      // leaves lastMessageId/lastMessageSenderId/lastMessageAt/unreadCount
      // untouched and never reorders the conversation list.
      if (data['latestMessage'] == true) {
        final convIndex = _conversations.indexWhere(
          (c) => c.id == deleted.conversationId,
        );
        if (convIndex != -1) {
          _conversations[convIndex] = _conversations[convIndex].copyWith(
            lastMessagePreview:
                data['lastMessagePreview']?.toString() ??
                'This message was deleted',
            lastMessageDeletedForEveryone: true,
          );
          notifyListeners();
        }
      }
      return;
    }

    for (final list in _messagesByConversation.values) {
      list.removeWhere((m) => m.id == messageId);
    }
    _starredMessages.removeWhere((item) => item.message.id == messageId);
    notifyListeners();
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
    } else {
      // Not in our locally cached contacts — resync so My Circle picks
      // them up without needing a manual pull-to-refresh.
      unawaited(refreshContacts());
    }
    // Deliberately NOT upserted into the inbox list yet — an accepted
    // request's conversation only belongs in the inbox once a message is
    // actually sent in it. The conversationId just saved onto the contact
    // above is already enough to open the chat screen directly if the
    // user navigates there from the (now CONNECTED) contact.
    //
    // But if this conversationId IS already in `_conversations` (a
    // reconnect — the same old thread after a disconnect, not a brand new
    // one), that cached copy is still flagged disconnected/canSendMessage
    // false from before, and nothing else would ever refresh it on this
    // side (the requester never calls respondToRequest, which is the only
    // other place that upserts the backend's freshly-reconnected
    // conversation). A real re-fetch — not a local flag flip — both fixes
    // this and surfaces it if the backend itself still has it locked.
    if (conversationId is int &&
        _conversations.any((c) => c.id == conversationId)) {
      unawaited(loadConversations());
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
    final data = raw['data'] is Map<String, dynamic>
        ? raw['data'] as Map<String, dynamic>
        : raw;
    final errorCode = data['errorCode']?.toString() ?? data['code']?.toString();
    for (final entry in _messagesByConversation.entries) {
      final index = entry.value.indexWhere(
        (m) => m.clientMessageId == mostRecentId,
      );
      if (index != -1 && entry.value[index].status == MessageStatus.sending) {
        _pendingSendTimers.remove(mostRecentId)?.cancel();
        if (errorCode == 'CHAT_USER_UNAVAILABLE') {
          // Already know this will 403 again over REST too — skip straight
          // to the same locked state that path ends up in, instead of
          // wasting a doomed retry.
          final conversationId = entry.value[index].conversationId;
          _markFailed(conversationId, mostRecentId);
          _applyUserUnavailable(
            conversationId,
            data['message']?.toString() ?? 'User not connected with JobCircle',
          );
        } else {
          _fallbackToRest(entry.value[index]);
        }
        break;
      }
    }
  }

  void _applyStatusUpdate(Map<String, dynamic> raw) {
    final conversationId = raw['conversationId'];
    if (conversationId is! int) return;
    final status = MessageStatus.fromApi(raw['status']?.toString());
    final eventUserId = raw['userId'];

    // "I (the current user) marked this conversation read from another
    // device" — just clears the unread badge; nothing here is a tick on
    // one of THIS user's own sent messages to upgrade.
    if (eventUserId != null &&
        eventUserId == _currentUserId &&
        status == MessageStatus.read) {
      final index = _conversations.indexWhere((c) => c.id == conversationId);
      if (index != -1 && _conversations[index].unreadCount != 0) {
        _conversations[index] = _conversations[index].copyWith(
          unreadCount: 0,
        );
        notifyListeners();
      }
      return;
    }

    // Precise targeting when the backend provides it; a monotonic
    // "upgrade every one of my own messages in this conversation" is the
    // fallback when it doesn't, preserving the behavior this has always
    // run on.
    final messageIds = (raw['messageIds'] as List?)
        ?.whereType<int>()
        .toSet();
    final ceiling = status == MessageStatus.read
        ? (raw['lastReadMessageId'] is int
            ? raw['lastReadMessageId'] as int
            : null)
        : (raw['upToMessageId'] is int ? raw['upToMessageId'] as int : null);

    var changed = false;
    final list = _messagesByConversation[conversationId];
    if (list != null) {
      for (var i = 0; i < list.length; i++) {
        final message = list[i];
        if (message.senderId != _currentUserId) continue;
        if (message.status.index >= status.index) continue;

        final isTargeted = messageIds != null
            ? (message.id != null && messageIds.contains(message.id))
            : ceiling != null
            ? (message.id != null && message.id! <= ceiling)
            : true;
        if (!isTargeted) continue;

        list[i] = message.copyWith(status: status);
        changed = true;
      }
    }

    // The inbox tick update is independent of whether this conversation's
    // messages are even loaded (`list` above) — a STATUS event must still
    // move the list-screen tick for a conversation that's never been
    // opened this session. Prefers the frame's own explicit
    // `lastMessageStatus` (the backend's direct answer for "what's the
    // last message's status now"); falls back to the generic `status`
    // only once confirmed (via `lastMessageId`/`messageId`/
    // `upToMessageId`/`lastReadMessageId`/`messageIds`) to be about the
    // conversation's current last message.
    final convIndex = _conversations.indexWhere((c) => c.id == conversationId);
    if (convIndex != -1) {
      final conversation = _conversations[convIndex];
      if (conversation.lastMessageSenderId == _currentUserId) {
        final rawRichStatus = raw['lastMessageStatus'];
        final richStatus = rawRichStatus != null
            ? MessageStatus.fromApi(rawRichStatus.toString())
            : null;
        final rawLastMessageId = raw['lastMessageId'];
        final lastMessageId = rawLastMessageId is int
            ? rawLastMessageId
            : int.tryParse(rawLastMessageId?.toString() ?? '');

        MessageStatus? resolvedStatus;
        if (richStatus != null) {
          resolvedStatus = richStatus;
        } else {
          final isAboutLastMessage =
              conversation.lastMessageId == null ||
              conversation.lastMessageId == lastMessageId ||
              conversation.lastMessageId == raw['messageId'] ||
              conversation.lastMessageId == ceiling ||
              (messageIds?.contains(conversation.lastMessageId) ?? false);
          if (isAboutLastMessage) resolvedStatus = status;
        }

        final currentStatus = conversation.lastMessageStatus;
        if (resolvedStatus != null &&
            (currentStatus == null || currentStatus.index < resolvedStatus.index)) {
          _conversations[convIndex] = conversation.copyWith(
            lastMessageStatus: resolvedStatus,
            lastMessageId: lastMessageId ?? conversation.lastMessageId,
          );
          changed = true;
        }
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
    final isNewMessage = byServerId == -1 && byClientId == -1;

    // `MESSAGE`/`MESSAGE_EDITED` socket payloads always carry `starred:
    // false` (it's a shared broadcast payload, not aware of this user's
    // own starred state) — preserve whatever was already known locally
    // instead of letting it clobber a real "starred" flag, unless the
    // message just got deleted for everyone (that always unstars it).
    ChatMessage applied = incoming;
    final existingIndex = byServerId != -1 ? byServerId : byClientId;
    if (existingIndex != -1) {
      final previous = list[existingIndex];
      applied = incoming.copyWith(
        starred: incoming.deletedForEveryone ? false : previous.starred,
        starredAt: incoming.deletedForEveryone ? null : previous.starredAt,
        pinned: incoming.deletedForEveryone ? false : previous.pinned,
        pinnedAt: incoming.deletedForEveryone ? null : previous.pinnedAt,
        pinExpiresAt: incoming.deletedForEveryone ? null : previous.pinExpiresAt,
        pinDuration: incoming.deletedForEveryone ? null : previous.pinDuration,
        pinnedByUserId: incoming.deletedForEveryone ? null : previous.pinnedByUserId,
        // A `MESSAGE_EDITED`/generic `MESSAGE` echo's shared payload can
        // omit reactions entirely — don't let that wipe out ones already
        // known locally. Deleting for everyone always clears them though.
        reactions: incoming.deletedForEveryone
            ? const []
            : (incoming.reactions.isNotEmpty
                  ? incoming.reactions
                  : previous.reactions),
      );
    }
    // `reactedByMe` on a shared broadcast payload is never trustworthy as
    // sent — always recompute it from `userIds.contains(currentUserId)`.
    applied = applied.copyWith(reactions: _resolveReactedByMe(applied.reactions));

    if (byServerId != -1) {
      list[byServerId] = applied;
    } else if (byClientId != -1) {
      list[byClientId] = applied;
    } else {
      list.add(applied);
    }
    _syncStarredListEntry(applied);
    _syncPinnedListEntry(conversationId, applied);

    _updateReplyPreviewsFor(incoming);

    final isFromOtherUser = incoming.senderId != _currentUserId;
    if (isFromOtherUser && incoming.id != null) {
      // The app is active and the message just landed in memory — that's
      // the definition of "delivered". Sent on both the proven
      // `/app/chat.status` destination and the dedicated
      // `/app/chat.delivered` one — additive, not a replacement.
      _socket.sendStatusUpdate(
        conversationId: conversationId,
        messageId: incoming.id!,
        status: MessageStatus.delivered.apiValue,
      );
      _socket.sendDelivered(
        conversationId: conversationId,
        messageIds: [incoming.id!],
      );
      if (_openConversationId == conversationId) {
        // The conversation is actually on screen right now — immediately
        // promote to read rather than waiting for the next screen-open.
        markRead(conversationId);
      }
    }

    // An edit/delete on a message that ISN'T the conversation's latest
    // one must never be treated as new activity — that would overwrite
    // the inbox preview with stale content and bump the conversation to
    // the top for no real reason. Only a genuinely new message always
    // counts; an update only counts if it happens to BE the latest one.
    if (isNewMessage) {
      _bumpConversationPreview(incoming);
    } else {
      _refreshPreviewIfLatest(incoming);
    }
    notifyListeners();
  }

  /// Keeps every other already-loaded message's quoted `replyTo` preview
  /// in sync when the message it quotes gets edited or deleted.
  void _updateReplyPreviewsFor(ChatMessage source) {
    if (source.id == null) return;
    final previewText = _previewTextFor(source);
    for (final list in _messagesByConversation.values) {
      for (var i = 0; i < list.length; i++) {
        final reply = list[i].replyTo;
        if (reply == null || reply.messageId != source.id) continue;
        list[i] = list[i].copyWith(
          replyTo: ChatReplyPreview(
            messageId: reply.messageId,
            senderId: reply.senderId,
            senderName: reply.senderName,
            messageType: reply.messageType,
            previewText: previewText,
            deleted: source.isDeleted,
          ),
        );
      }
    }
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
    if (index == -1) {
      // Not currently in the inbox — most likely this user cleared it
      // (deleteConversation) and a fresh message just revived it. The
      // backend is the source of truth for what belongs in the inbox now
      // (it only returns a cleared conversation again once there's new
      // activity past clearedAt), so re-fetch instead of hand-building a
      // ChatConversation from a bare message that's missing participant
      // details, title, etc.
      unawaited(loadConversations());
      return;
    }

    final isIncoming = message.senderId != _currentUserId;
    final isOpen = _openConversationId == message.conversationId;
    final conversation = _conversations[index];

    _conversations[index] = conversation.copyWith(
      lastMessagePreview: _previewTextFor(message),
      lastMessageType: message.messageType,
      lastMessageAt: message.createdAt,
      unreadCount: (isIncoming && !isOpen)
          ? conversation.unreadCount + 1
          : conversation.unreadCount,
      lastMessageId: message.id,
      lastMessageSenderId: message.senderId,
      lastMessageStatus: message.status,
      // A genuinely new message is never a stand-in for a deleted one.
      lastMessageDeletedForEveryone: false,
      // A genuinely new message always replaces whatever reaction preview
      // was showing — it's no longer the most recent activity.
      clearLastReaction: true,
    );
    _resortConversations();
  }

  /// An edit/delete that landed on what's still the conversation's latest
  /// message — refresh just the preview text, no reordering (no new
  /// activity actually happened).
  void _refreshPreviewIfLatest(ChatMessage message) {
    final index = _conversations.indexWhere(
      (c) => c.id == message.conversationId,
    );
    if (index == -1) return;
    final conversation = _conversations[index];
    if (conversation.lastMessageAt != message.createdAt) return;
    _conversations[index] = conversation.copyWith(
      lastMessagePreview: _previewTextFor(message),
      lastMessageType: message.messageType,
      lastMessageId: message.id,
      lastMessageSenderId: message.senderId,
      lastMessageStatus: message.status,
    );
  }

  String? _previewTextFor(ChatMessage message) {
    if (message.isDeleted) return 'This message was deleted';
    return message.previewText;
  }

  void _upsertConversation(ChatConversation conversation) {
    final index = _conversations.indexWhere((c) => c.id == conversation.id);
    if (index == -1) {
      _conversations.insert(0, _mergeLocalPreviewTicks(conversation));
    } else {
      _conversations[index] = _mergeLocalPreviewTicks(conversation);
    }
    _resortConversations();
    if (_socket.isConnected) {
      _socket.subscribeToConversation(
        conversationId: conversation.id,
        onMessage: _handleSocketEvent,
      );
    }
  }

  /// Pinned chats first (most-recently-pinned first), then everyone else
  /// by most recent activity — the single ordering rule every mutation
  /// that touches `_conversations` funnels through.
  void _resortConversations() {
    _conversations.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      if (a.pinned && b.pinned) {
        final aPin = a.pinnedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final bPin = b.pinnedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
        final pinCompare = bPin.compareTo(aPin);
        if (pinCompare != 0) return pinCompare;
      }
      final aDate = a.lastMessageAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bDate = b.lastMessageAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bDate.compareTo(aDate);
    });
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
    // Captured before the removal below — used to upsert a My Circle entry
    // directly from the request's own sender fields when this person isn't
    // already in `_contacts` (see `_upsertAcceptedContact`'s doc comment for
    // why that's needed instead of just calling `refreshContacts()`).
    IncomingChatRequest? sourceRequest;
    for (final r in _incomingRequests) {
      if (r.requestId == requestId) {
        sourceRequest = r;
        break;
      }
    }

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
    } else if (accept) {
      final conversationId = result.conversationId ?? result.conversation?.id;
      if (sourceRequest != null && conversationId != null) {
        // The request's sender isn't in our locally cached contacts (e.g.
        // they aren't in this device's own phonebook at all) — upsert them
        // into My Circle directly from the request's own fields so they
        // show up immediately, instead of depending on `refreshContacts()`
        // (which only ever matches the device's phonebook and would never
        // surface someone who isn't in it).
        _upsertAcceptedContact(sourceRequest, conversationId);
      } else {
        unawaited(refreshContacts());
      }
    }
    if (accept && result.conversation != null) {
      _upsertConversation(result.conversation!);
    }
    notifyListeners();
    return result;
  }

  /// Upserts the sender of an accepted incoming request into [_contacts] as
  /// CONNECTED, deduplicating by phone (when the request carries one) or by
  /// `userId` otherwise — mirrors [_applySentRequestToContact]'s synthetic
  /// insert for the same reason: this person may not be in the device's own
  /// phonebook, so a plain [refreshContacts] would never surface them (and
  /// would even silently drop a synthetic entry already inserted here, since
  /// it rebuilds `_contacts` strictly from the device's phonebook).
  void _upsertAcceptedContact(IncomingChatRequest request, int conversationId) {
    final normalizedPhone =
        request.senderMobile != null && request.senderMobile!.isNotEmpty
        ? ContactCacheService.normalizePhone(request.senderMobile!)
        : null;

    int index = (normalizedPhone != null && normalizedPhone.isNotEmpty)
        ? _contacts.indexWhere((c) => c.normalizedPhone == normalizedPhone)
        : -1;
    if (index == -1) {
      index = _contacts.indexWhere((c) => c.userId == request.senderId);
    }

    if (index != -1) {
      _contacts[index] = _contacts[index].copyWith(
        fullName: request.senderName,
        profileImageUrl: request.senderProfileImageUrl,
        relationship: ContactRelationship.connected,
        conversationId: conversationId,
        clearRequestId: true,
      );
    } else {
      _contacts.insert(
        0,
        SyncedContact(
          deviceContactId: normalizedPhone ?? 'user-${request.senderId}',
          displayName: request.senderName,
          phone: request.senderMobile ?? '',
          normalizedPhone: normalizedPhone ?? '',
          userId: request.senderId,
          fullName: request.senderName,
          profileImageUrl: request.senderProfileImageUrl,
          usertype: request.senderUsertype,
          role: request.senderRole,
          relationship: ContactRelationship.connected,
          conversationId: conversationId,
          profileHeadline: request.profileHeadline,
          latestExperience: request.latestExperience,
          latestEducation: request.latestEducation,
          city: request.city,
          state: request.state,
          connectionCount: request.connectionCount,
          mutualConnectionCount: request.mutualConnectionCount,
          gender: request.gender,
        ),
      );
    }
    _persistContactCache();
  }

  /// `POST /api/v1/chat/connect-by-phone` — the Job Detail page's Chat
  /// button: connects to a recruiter purely by phone number, with no
  /// existing synced contact or conversation needed first. Keeps
  /// conversations/contacts state in sync with whichever `action` the
  /// backend returns; left uncaught so the caller's dialog flow can react
  /// to [ConnectByPhoneAction] directly (and show [ChatUserNotFoundException]
  /// or any other error cleanly).
  Future<ConnectByPhoneResponse> connectByPhone({
    required String phone,
    String? message,
  }) async {
    final response = await IntegratedChatApiService.connectByPhone(
      phone: phone,
      message: message,
    );
    if (response.conversation != null) {
      _upsertConversation(response.conversation!);
    }
    if (response.action == ConnectByPhoneAction.requestSent) {
      _applySentRequestToContact(response);
    }
    notifyListeners();
    return response;
  }

  /// Reflects a freshly-sent (or already-pending) `connect-by-phone`
  /// request onto [_contacts] so it shows up on the New Chat screen's
  /// "Requested" rows and [ChatRequestsScreen]'s Sent tab immediately —
  /// the target phone may not be in the device's own contacts at all, so
  /// this upserts a synthetic entry rather than relying on [refreshContacts]
  /// (which only ever matches the device's own phonebook).
  void _applySentRequestToContact(ConnectByPhoneResponse response) {
    final normalizedPhone = response.normalizedPhone;
    if (normalizedPhone == null || normalizedPhone.isEmpty) return;
    final index = _contacts.indexWhere(
      (c) => c.normalizedPhone == normalizedPhone,
    );
    if (index != -1) {
      _contacts[index] = _contacts[index].copyWith(
        fullName: response.targetName,
        profileImageUrl: response.targetProfileImageUrl,
        relationship: ContactRelationship.requestSent,
        requestId: response.requestId,
      );
    } else {
      _contacts.insert(
        0,
        SyncedContact(
          deviceContactId: normalizedPhone,
          displayName: response.targetName ?? normalizedPhone,
          phone: normalizedPhone,
          normalizedPhone: normalizedPhone,
          userId: response.targetUserId,
          fullName: response.targetName,
          profileImageUrl: response.targetProfileImageUrl,
          usertype: response.targetUsertype?.toString(),
          relationship: ContactRelationship.requestSent,
          requestId: response.requestId,
        ),
      );
    }
    _persistContactCache();
  }

  /// Withdraws a chat request THIS user sent (REQUEST_SENT → CAN_REQUEST),
  /// from the contact's own 3-dot "Withdrawn" menu. There's no separate
  /// withdraw-specific endpoint — a CANCEL on `/requests/{id}/respond` is
  /// symmetric regardless of which side of the pending request acts on
  /// it, so this reuses the exact same call [respondToRequest] uses for
  /// the receiver's decline.
  Future<void> withdrawChatRequest(SyncedContact contact) async {
    final requestId = contact.requestId;
    if (requestId == null) return;
    try {
      await IntegratedChatApiService.withdrawChatRequest(requestId);
    } on ChatRequestAlreadyAnsweredException {
      // The other side already accepted/declined it before this reached
      // the backend — resync this one number instead of trusting our
      // optimistic CAN_REQUEST guess, then let the caller know why
      // nothing changed to what they expected.
      await _resyncContactByPhone(contact.normalizedPhone);
      rethrow;
    }
    _applyWithdrawnToContact(requestId);
  }

  void _applyWithdrawnToContact(int requestId) {
    final index = _contacts.indexWhere((c) => c.requestId == requestId);
    if (index != -1) {
      _contacts[index] = _contacts[index].copyWith(
        relationship: ContactRelationship.canRequest,
        clearRequestId: true,
      );
      _persistContactCache();
    }
    notifyListeners();
  }

  /// `CHAT_REQUEST_WITHDRAWN` socket event — fires for both the sender
  /// (their own contact row flips back to CAN_REQUEST) and the receiver
  /// (the now-withdrawn request disappears from their incoming list and
  /// Bell badge). Whichever side this client is on, only the matching
  /// branch below finds anything to update; the other is a harmless no-op.
  void _handleChatRequestWithdrawnEvent(Map<String, dynamic> data) {
    final requestId = data['requestId'];
    if (requestId is! int) return;

    final hadContact = _contacts.any((c) => c.requestId == requestId);
    if (hadContact) _applyWithdrawnToContact(requestId);

    final hadIncoming = _incomingRequests.any((r) => r.requestId == requestId);
    if (hadIncoming) {
      _incomingRequests.removeWhere((r) => r.requestId == requestId);
      if (_pendingRequestCount > 0) _pendingRequestCount--;
      notifyListeners();
    }
  }

  /// Re-pulls just one phone number's backend match state — used when an
  /// optimistic local update (e.g. after a withdraw the backend actually
  /// rejected as already-answered) might not reflect reality.
  Future<void> _resyncContactByPhone(String normalizedPhone) async {
    try {
      final matches = await IntegratedChatApiService.syncContacts([
        normalizedPhone,
      ]);
      if (matches.isEmpty) return;
      final index = _contacts.indexWhere(
        (c) => c.normalizedPhone == normalizedPhone,
      );
      if (index == -1) return;
      _contacts[index] = SyncedContact.fromMatchJson(
        matches.first,
        deviceContactId: _contacts[index].deviceContactId,
        displayName: _contacts[index].displayName,
      );
      _persistContactCache();
      notifyListeners();
    } catch (_) {
      // Best-effort — the next full refresh will catch it up regardless.
    }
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

  // ---- Chat V2: edit/delete, favorite/pin, inbox search & tabs, presence ----

  static const int maxPinnedConversations = 3;

  /// Edits a TEXT message's `content` or a media message's `caption`
  /// (never both — matches the contract's per-type body). Applies the
  /// server's returned `MessageResponseDTO` the same way a live
  /// `MESSAGE_EDITED` socket echo would, so the "edited" tag and inbox
  /// preview update identically whether this call's response or the
  /// socket echo (which may also arrive) lands first.
  Future<void> editMessage({
    required ChatMessage message,
    required String newText,
  }) async {
    final trimmed = newText.trim();
    if (trimmed.isEmpty || message.id == null) return;
    final isCaption = message.messageType != MessageType.text;
    final updated = await IntegratedChatApiService.editMessage(
      messageId: message.id!,
      content: isCaption ? null : trimmed,
      caption: isCaption ? trimmed : null,
    );
    _applyIncomingMessage(updated);
  }

  /// `forEveryone: false` ("Delete for me") removes the message from this
  /// device's in-memory list only — nothing changes for the other side.
  /// `forEveryone: true` ("Delete for all") keeps the bubble but flips it
  /// to the deleted state on both sides.
  Future<void> deleteMessage({
    required ChatMessage message,
    required bool forEveryone,
  }) async {
    if (message.id == null) return;
    await IntegratedChatApiService.deleteMessage(
      messageId: message.id!,
      forEveryone: forEveryone,
    );
    if (!forEveryone) {
      final list = _messagesByConversation[message.conversationId];
      list?.removeWhere((m) => m.id == message.id);
      _starredMessages.removeWhere((item) => item.message.id == message.id);
      notifyListeners();
      return;
    }
    // A fresh ChatMessage (not copyWith) — copyWith only ever merges, it
    // can't null out content/mediaUrl/caption, and a deleted-for-everyone
    // message must hide all of that, not just flip a flag next to it.
    final deleted = ChatMessage(
      id: message.id,
      clientMessageId: message.clientMessageId,
      conversationId: message.conversationId,
      senderId: message.senderId,
      messageType: message.messageType,
      status: message.status,
      createdAt: message.createdAt,
      deleted: true,
      deletedForEveryone: true,
      deletedAt: DateTime.now(),
    );
    _applyIncomingMessage(deleted);
  }

  Future<void> setFavorite({
    required int conversationId,
    required bool favorite,
  }) async {
    await IntegratedChatApiService.setFavorite(
      conversationId: conversationId,
      favorite: favorite,
    );
    final index = _conversations.indexWhere((c) => c.id == conversationId);
    if (index != -1) {
      _conversations[index] = _conversations[index].copyWith(
        favorite: favorite,
      );
      notifyListeners();
    }
  }

  /// Enforces the 3-pinned-chats limit client-side before ever calling the
  /// backend (which also enforces it and would reject with
  /// `CHAT_PIN_LIMIT_EXCEEDED` — [IntegratedChatApiService.setPin] turns
  /// that into the same [ChatPinLimitExceededException] this throws, so
  /// callers only need to handle the one exception type either way).
  Future<void> setPin({required int conversationId, required bool pin}) async {
    final index = _conversations.indexWhere((c) => c.id == conversationId);
    final alreadyPinned = index != -1 && _conversations[index].pinned;
    if (pin && !alreadyPinned) {
      final pinnedCount = _conversations.where((c) => c.pinned).length;
      if (pinnedCount >= maxPinnedConversations) {
        throw ChatPinLimitExceededException();
      }
    }
    await IntegratedChatApiService.setPin(conversationId: conversationId, pin: pin);
    if (index != -1) {
      _conversations[index] = _conversations[index].copyWith(
        pinned: pin,
        pinnedAt: pin ? DateTime.now() : null,
        clearPinnedAt: !pin,
      );
      _resortConversations();
      notifyListeners();
    }
  }

  // ---- Starred messages ----

  /// Stars or unstars [messageIds] (1-100 at once). Updates every matching
  /// message already loaded in [_messagesByConversation] and keeps
  /// [_starredMessages] in sync, the same way a live `MESSAGE_STARRED`
  /// socket echo would (which may also arrive for this same change).
  Future<void> toggleStarMessages(
    List<int> messageIds, {
    required bool starred,
  }) async {
    if (messageIds.isEmpty) return;
    final result = await IntegratedChatApiService.starMessages(
      messageIds: messageIds,
      starred: starred,
    );
    _applyStarredChange(
      messageIds: result.messageIds,
      starred: result.starred,
      starredAt: result.starredAt,
    );
  }

  void _applyStarredChange({
    required List<int> messageIds,
    required bool starred,
    required DateTime starredAt,
  }) {
    final idSet = messageIds.toSet();
    for (final list in _messagesByConversation.values) {
      for (var i = 0; i < list.length; i++) {
        if (!idSet.contains(list[i].id)) continue;
        list[i] = list[i].copyWith(starred: starred, starredAt: starredAt);
        _syncStarredListEntry(list[i]);
      }
    }
    notifyListeners();
  }

  /// Keeps [_starredMessages] (the dedicated Starred screen list) matching
  /// what [message]'s own `starred`/deleted state now says — removes it if
  /// it's no longer starred (or got deleted), otherwise refreshes the
  /// in-place copy so the Starred screen never shows stale content.
  void _syncStarredListEntry(ChatMessage message) {
    final index = _starredMessages.indexWhere(
      (item) => item.message.id == message.id,
    );
    if (!message.starred || message.isDeleted) {
      if (index != -1) _starredMessages.removeAt(index);
      return;
    }
    if (index != -1) {
      final existing = _starredMessages[index];
      _starredMessages[index] = StarredMessageItem(
        message: message,
        conversationType: existing.conversationType,
        conversationTitle: existing.conversationTitle,
        sentByMe: existing.sentByMe,
        senderName: existing.senderName,
        senderProfilePic: existing.senderProfilePic,
        peerUserId: existing.peerUserId,
        peerName: existing.peerName,
        peerPhone: existing.peerPhone,
        peerProfilePic: existing.peerProfilePic,
        senderGender: existing.senderGender,
        peerGender: existing.peerGender,
      );
    }
    // A newly-starred message not yet in the list isn't inserted here —
    // its conversation/sender/peer context isn't known locally; the next
    // [loadStarredMessages] refresh (or the Starred screen's own socket
    // handling) picks it up with the real data from the backend.
  }

  /// `MESSAGE_STARRED` socket event — someone starred/unstarred these
  /// message(s) from another device/session.
  void _handleMessageStarredEvent(Map<String, dynamic> data) {
    final rawIds = data['messageIds'];
    if (rawIds is! List) return;
    final ids = rawIds
        .map((e) => e is int ? e : int.tryParse(e.toString()) ?? 0)
        .where((id) => id != 0)
        .toList();
    if (ids.isEmpty) return;
    _applyStarredChange(
      messageIds: ids,
      starred: data['starred'] == true,
      starredAt: parseUtcTimestamp(data['starredAt']) ?? DateTime.now(),
    );
  }

  /// Loads page 0 of the Starred screen (or re-runs the current [query]
  /// against page 0 when [query] changes). Safe to call repeatedly — a
  /// call already loading is ignored.
  Future<void> loadStarredMessages({String? query}) async {
    if (_isLoadingStarred) return;
    _starredQuery = query ?? _starredQuery;
    _isLoadingStarred = true;
    notifyListeners();

    try {
      final page = await IntegratedChatApiService.getStarredMessages(
        page: 0,
        size: _pageSize,
        query: _starredQuery,
      );
      _starredMessages = page;
      _hasMoreStarred = page.length == _pageSize;
      _starredPage = 1;
    } catch (_) {
      _starredMessages = [];
      _hasMoreStarred = false;
    } finally {
      _isLoadingStarred = false;
      notifyListeners();
    }
  }

  Future<void> loadMoreStarredMessages() async {
    if (_isLoadingStarred || !_hasMoreStarred) return;
    _isLoadingStarred = true;
    notifyListeners();

    try {
      final page = await IntegratedChatApiService.getStarredMessages(
        page: _starredPage,
        size: _pageSize,
        query: _starredQuery,
      );
      _starredMessages = [..._starredMessages, ...page];
      _hasMoreStarred = page.length == _pageSize;
      _starredPage += 1;
    } catch (_) {
      // Keep whatever was already loaded; the user can retry by scrolling.
    } finally {
      _isLoadingStarred = false;
      notifyListeners();
    }
  }

  /// `DELETE /api/v1/chat/messages/starred` (+ conversationId). Clears the
  /// Starred screen's list and every loaded message's `starred` flag to
  /// match.
  Future<void> unstarAllMessages({int? conversationId}) async {
    await IntegratedChatApiService.unstarAllMessages(
      conversationId: conversationId,
    );
    for (final list in _messagesByConversation.values) {
      for (var i = 0; i < list.length; i++) {
        if (!list[i].starred) continue;
        if (conversationId != null && list[i].conversationId != conversationId) {
          continue;
        }
        list[i] = list[i].copyWith(starred: false);
      }
    }
    _starredMessages = conversationId == null
        ? []
        : _starredMessages
              .where((item) => item.message.conversationId != conversationId)
              .toList();
    notifyListeners();
  }

  // ---- Message pinning (shared across conversation participants) ----

  /// Active (non-expired) pinned messages for [conversationId], oldest pin
  /// first — the same order the "replace the oldest pinned message" flow
  /// picks from.
  List<ChatMessage> pinnedMessagesFor(int conversationId) {
    final list = _pinnedMessagesByConversation[conversationId] ?? const [];
    final active = list.where((m) => m.isPinnedActive).toList();
    active.sort(
      (a, b) =>
          (a.pinnedAt ?? a.createdAt).compareTo(b.pinnedAt ?? b.createdAt),
    );
    return active;
  }

  int maxPinnedMessagesFor(int conversationId) =>
      _pinnedMaxByConversation[conversationId] ?? maxPinnedMessagesPerConversation;

  /// Loads the pinned-messages banner for [conversationId]. Safe to call
  /// repeatedly (e.g. every time the chat detail screen opens).
  Future<void> loadPinnedMessages(int conversationId) async {
    try {
      final result = await IntegratedChatApiService.getPinnedMessages(
        conversationId,
      );
      _pinnedMessagesByConversation[conversationId] = result.messages;
      _pinnedMaxByConversation[conversationId] = result.maxPinned;
      for (final message in result.messages) {
        _schedulePinExpiry(message);
      }
      notifyListeners();
    } catch (_) {
      // Keep whatever was already loaded; the banner just won't refresh.
    }
  }

  /// Pins [message] for [duration]. Throws
  /// [ChatMessagePinLimitExceededException] when the conversation already
  /// has [maxPinnedMessagesPerConversation] active pins and
  /// [replaceOldestIfFull] is false — the caller shows the "replace oldest
  /// or cancel" dialog and retries with `replaceOldestIfFull: true`.
  Future<void> pinMessage({
    required ChatMessage message,
    required PinDuration duration,
    bool replaceOldestIfFull = false,
  }) async {
    if (message.id == null) return;
    await IntegratedChatApiService.pinMessage(
      messageId: message.id!,
      duration: duration,
      replaceOldestIfFull: replaceOldestIfFull,
    );
    // Update immediately from what's already known locally and
    // notifyListeners() right away — the pin icon must not wait on a
    // second round-trip (getPinnedMessages) before it can show up.
    // pinExpiresAt here is only an approximation of the exact
    // server-computed instant; _refreshPinStateFor corrects it
    // shortly after in the background.
    _applyLocalPinState(message, pinned: true, duration: duration);
    unawaited(_refreshPinStateFor(message.conversationId));
  }

  Future<void> unpinMessage(ChatMessage message) async {
    if (message.id == null) return;
    await IntegratedChatApiService.unpinMessage(messageId: message.id!);
    _applyLocalPinState(message, pinned: false, duration: null);
    unawaited(_refreshPinStateFor(message.conversationId));
  }

  DateTime? _approximatePinExpiry(PinDuration duration) {
    switch (duration) {
      case PinDuration.hours24:
        return DateTime.now().add(const Duration(hours: 24));
      case PinDuration.days7:
        return DateTime.now().add(const Duration(days: 7));
      case PinDuration.always:
        return null;
    }
  }

  /// Immediate, optimistic pin/unpin — applied the instant the REST call
  /// succeeds, independent of [_refreshPinStateFor]'s own round-trip, so
  /// the pin icon (and the pinned-messages banner, via
  /// [_syncPinnedListEntry]) reflects the change right away without
  /// needing to leave and re-enter the chat.
  void _applyLocalPinState(
    ChatMessage message, {
    required bool pinned,
    required PinDuration? duration,
  }) {
    final list = _messagesByConversation[message.conversationId];
    ChatMessage? applied;
    if (list != null) {
      final index = list.indexWhere((m) => m.id == message.id);
      if (index != -1) {
        applied = pinned
            ? list[index].copyWith(
                pinned: true,
                pinnedAt: DateTime.now(),
                pinExpiresAt: _approximatePinExpiry(duration!),
                pinDuration: duration,
                pinnedByUserId: _currentUserId,
              )
            : list[index].copyWith(clearPin: true);
        list[index] = applied;
      }
    }
    applied ??= pinned
        ? message.copyWith(
            pinned: true,
            pinnedAt: DateTime.now(),
            pinExpiresAt: _approximatePinExpiry(duration!),
            pinDuration: duration,
            pinnedByUserId: _currentUserId,
          )
        : message.copyWith(clearPin: true);
    _syncPinnedListEntry(message.conversationId, applied);
    _schedulePinExpiry(applied);
    notifyListeners();
  }

  /// Reconciles every loaded message's pin state (and the pinned-messages
  /// banner) for [conversationId] against the authoritative
  /// `GET .../messages/pinned` list, instead of trusting the pin/unpin
  /// REST call's own response — the pin contract never pins down that
  /// response's shape the way it does for the list endpoint, and in
  /// practice it doesn't reliably carry the full message (content, etc.),
  /// which was leaving the pin icon unset and the banner blank until the
  /// next full reload.
  Future<void> _refreshPinStateFor(int conversationId) async {
    final result = await IntegratedChatApiService.getPinnedMessages(
      conversationId,
    );
    final pinnedById = {
      for (final m in result.messages)
        if (m.id != null) m.id: m,
    };
    final list = _messagesByConversation[conversationId];
    if (list != null) {
      for (var i = 0; i < list.length; i++) {
        final message = list[i];
        final pinnedMatch = message.id != null ? pinnedById[message.id] : null;
        if (pinnedMatch != null) {
          list[i] = message.copyWith(
            pinned: true,
            pinnedAt: pinnedMatch.pinnedAt,
            pinExpiresAt: pinnedMatch.pinExpiresAt,
            pinDuration: pinnedMatch.pinDuration,
            pinnedByUserId: pinnedMatch.pinnedByUserId,
          );
          _schedulePinExpiry(list[i]);
        } else if (message.pinned) {
          list[i] = message.copyWith(clearPin: true);
          _pinExpiryTimers.remove(message.id)?.cancel();
        }
      }
    }
    _pinnedMessagesByConversation[conversationId] = result.messages;
    _pinnedMaxByConversation[conversationId] = result.maxPinned;
    notifyListeners();
  }

  /// Keeps [_pinnedMessagesByConversation] matching what [message]'s own
  /// pin state now says — removes it if it's no longer actively pinned,
  /// otherwise upserts the fresh copy.
  void _syncPinnedListEntry(int conversationId, ChatMessage message) {
    final list = _pinnedMessagesByConversation.putIfAbsent(
      conversationId,
      () => [],
    );
    final index = list.indexWhere((m) => m.id == message.id);
    if (!message.isPinnedActive) {
      if (index != -1) list.removeAt(index);
      _pinExpiryTimers.remove(message.id)?.cancel();
      return;
    }
    if (index != -1) {
      list[index] = message;
    } else {
      list.add(message);
    }
  }

  /// Schedules (or cancels, if no longer applicable) the local auto-hide
  /// for [message]'s pin once [ChatMessage.pinExpiresAt] passes — hides it
  /// immediately without waiting on a fresh `MESSAGE_UNPINNED` event.
  void _schedulePinExpiry(ChatMessage message) {
    final id = message.id;
    _pinExpiryTimers.remove(id)?.cancel();
    final expiry = message.pinExpiresAt;
    if (id == null || !message.pinned || expiry == null) return;
    final remaining = expiry.difference(DateTime.now());
    if (remaining.isNegative) {
      _expirePinLocally(message.conversationId, id);
      return;
    }
    _pinExpiryTimers[id] = Timer(
      remaining,
      () => _expirePinLocally(message.conversationId, id),
    );
  }

  void _expirePinLocally(int conversationId, int messageId) {
    _pinExpiryTimers.remove(messageId)?.cancel();
    final list = _messagesByConversation[conversationId];
    if (list != null) {
      final index = list.indexWhere((m) => m.id == messageId);
      if (index != -1) {
        list[index] = list[index].copyWith(clearPin: true);
      }
    }
    _pinnedMessagesByConversation[conversationId]?.removeWhere(
      (m) => m.id == messageId,
    );
    notifyListeners();
  }

  /// `MESSAGE_PINNED` socket event — delivered on both the conversation
  /// topic and `/user/queue/messages`; applying it more than once is
  /// harmless since it's always the same authoritative fields.
  /// `MESSAGE_PINNED` / `MESSAGE_UNPINNED` are shared, pin-is-conversation-
  /// wide events — both participants get the same broadcast, whichever one
  /// actually pinned/unpinned it. Reconciles against the authoritative
  /// `GET .../messages/pinned` list (via [_refreshPinStateFor]) instead of
  /// trusting this event's own payload shape, for the same reason the
  /// REST pin/unpin path does: it's not guaranteed to carry the full
  /// message (content, etc.), which would otherwise leave the receiving
  /// side's banner blank or its bubble missing the pin icon.
  void _handleMessagePinnedEvent(Map<String, dynamic> data) {
    final conversationId = _resolvePinEventConversationId(data);
    if (conversationId == null) return;
    _applyPinEventPayload(conversationId, data, pinned: true);
    unawaited(_refreshPinStateFor(conversationId));
  }

  /// `reason` (`UNPINNED` | `EXPIRED` | `REPLACED` | `DELETED`) doesn't
  /// change the handling — the message just stops being pinned either way.
  void _handleMessageUnpinnedEvent(Map<String, dynamic> data) {
    final conversationId = _resolvePinEventConversationId(data);
    if (conversationId == null) return;
    _applyPinEventPayload(conversationId, data, pinned: false);
    unawaited(_refreshPinStateFor(conversationId));
  }

  /// Applies whatever pin fields a live `MESSAGE_PINNED`/`MESSAGE_UNPINNED`
  /// socket payload carries immediately — deduplicating is naturally
  /// idempotent here (re-applying the same authoritative values twice is
  /// harmless), so this doesn't wait on [_refreshPinStateFor]'s own
  /// round-trip for the pin icon (or the banner) to update. Only a no-op
  /// when the message isn't loaded locally at all, in which case
  /// [_refreshPinStateFor] alone still catches it up.
  void _applyPinEventPayload(
    int conversationId,
    Map<String, dynamic> data, {
    required bool pinned,
  }) {
    final rawMessageId = data['id'] ?? data['messageId'];
    final messageId = rawMessageId is int
        ? rawMessageId
        : int.tryParse(rawMessageId?.toString() ?? '');
    if (messageId == null) return;
    final list = _messagesByConversation[conversationId];
    if (list == null) return;
    final index = list.indexWhere((m) => m.id == messageId);
    if (index == -1) return;

    final current = list[index];
    final applied = pinned
        ? current.copyWith(
            pinned: true,
            pinnedAt: parseUtcTimestamp(data['pinnedAt']) ?? DateTime.now(),
            pinExpiresAt: parseUtcTimestamp(data['pinExpiresAt']),
            pinDuration: data['pinDuration'] != null
                ? PinDuration.fromApi(data['pinDuration']?.toString())
                : current.pinDuration,
            pinnedByUserId: data['pinnedByUserId'] is int
                ? data['pinnedByUserId'] as int
                : current.pinnedByUserId,
          )
        : current.copyWith(clearPin: true);
    list[index] = applied;
    _syncPinnedListEntry(conversationId, applied);
    _schedulePinExpiry(applied);
    notifyListeners();
  }

  /// Prefers the event's own `conversationId`; falls back to scanning
  /// already-loaded messages for the matching `id`/`messageId` when a
  /// payload omits it.
  int? _resolvePinEventConversationId(Map<String, dynamic> data) {
    final rawConversationId = data['conversationId'];
    final conversationId = rawConversationId is int
        ? rawConversationId
        : int.tryParse(rawConversationId?.toString() ?? '');
    if (conversationId != null) return conversationId;

    final rawId = data['id'] ?? data['messageId'];
    final messageId = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
    if (messageId == null) return null;
    for (final entry in _messagesByConversation.entries) {
      if (entry.value.any((m) => m.id == messageId)) return entry.key;
    }
    return null;
  }

  // ---- Message reactions ----

  List<MessageReactionSummary> _resolveReactedByMe(
    List<MessageReactionSummary> reactions,
  ) {
    if (_currentUserId == null) return reactions;
    return reactions
        .map((r) => r.copyWith(reactedByMe: r.userIds.contains(_currentUserId)))
        .toList();
  }

  void _loadRecentReactionEmojis() {
    final raw = SharedPrefsHelper.getString(
      ESharedPreferences.chat_recent_reaction_emojis,
    );
    if (raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final list = decoded.map((e) => e.toString()).toList();
        if (list.isNotEmpty) _quickReactionEmojis = list;
      }
    } catch (_) {
      // Keep the default set — a corrupt/old-format value isn't fatal.
    }
  }

  void _recordRecentEmoji(String emoji) {
    final updated = [
      emoji,
      ..._quickReactionEmojis.where((e) => e != emoji),
    ];
    _quickReactionEmojis = updated.take(_maxQuickReactionEmojis).toList();
    unawaited(
      SharedPrefsHelper.setPreference(
        ESharedPreferences.chat_recent_reaction_emojis,
        jsonEncode(_quickReactionEmojis),
      ),
    );
    notifyListeners();
  }

  /// Always POST the tapped emoji regardless of [message]'s current
  /// reaction state — the backend decides ADDED/UPDATED/REMOVED (same
  /// emoji again toggles it off), so callers never need to pre-compute
  /// which of those this call actually is.
  Future<void> reactToMessage({
    required ChatMessage message,
    required String emoji,
  }) async {
    if (message.id == null) return;
    final event = await IntegratedChatApiService.reactToMessage(
      messageId: message.id!,
      emoji: emoji,
    );
    _applyReactionToMessage(event);
    _applyReactionToInboxTile(event);
    _recordRecentEmoji(emoji);
  }

  Future<void> removeMessageReaction(ChatMessage message) async {
    if (message.id == null) return;
    final event = await IntegratedChatApiService.removeMessageReaction(
      message.id!,
    );
    if (!event.changed) return;
    _applyReactionToMessage(event);
    _applyReactionToInboxTile(event);
  }

  void _applyReactionToMessage(MessageReactionEvent event) {
    final list = _messagesByConversation[event.conversationId];
    if (list == null) return;
    final index = list.indexWhere((m) => m.id == event.messageId);
    if (index == -1) return;
    list[index] = list[index].copyWith(
      reactions: _resolveReactedByMe(event.reactions),
    );
    notifyListeners();
  }

  void _applyReactionToInboxTile(MessageReactionEvent event) {
    final index = _conversations.indexWhere(
      (c) => c.id == event.conversationId,
    );
    if (index == -1) return;
    final conversation = _conversations[index];

    if (event.action == 'REMOVED') {
      if (conversation.lastReaction?.messageId == event.messageId &&
          conversation.lastReaction?.actorUserId == event.actorUserId) {
        _conversations[index] = conversation.copyWith(clearLastReaction: true);
        notifyListeners();
      }
      return;
    }

    _conversations[index] = conversation.copyWith(
      lastReactionPreview: event.previewText,
      lastReaction: LastReactionInfo(
        messageId: event.messageId,
        actorUserId: event.actorUserId,
        actorName: event.actorName,
        emoji: event.emoji ?? '',
        reactedAt: event.reactedAt,
      ),
    );
    notifyListeners();
  }

  /// `MESSAGE_REACTION` socket event — delivered on both the conversation
  /// topic (third-person preview, `viewerUserId == null`) and this user's
  /// personal queue (personalized preview, `viewerUserId == currentUserId`)
  /// when a chat is open. The bubble update is idempotent either way; only
  /// the inbox preview needs the personalized-frame preference.
  void _handleMessageReactionEvent(Map<String, dynamic> raw) {
    final event = MessageReactionEvent.fromJson(raw);
    _applyReactionToMessage(event);

    final isPersonalized = event.viewerUserId == _currentUserId;
    final key =
        '${event.actorUserId}|${event.action}|${event.reactedAt.toIso8601String()}';
    final alreadyPersonalized =
        _personalizedReactionEventKeys[event.messageId] == key;
    if (!isPersonalized && alreadyPersonalized) return;
    if (isPersonalized) _personalizedReactionEventKeys[event.messageId] = key;
    _applyReactionToInboxTile(event);
  }

  // ---- Quick replies ----

  Future<void> loadQuickReplies() async {
    _isLoadingQuickReplies = true;
    _quickReplyError = null;
    notifyListeners();
    try {
      _quickReplies = await IntegratedChatApiService.getQuickReplies();
    } catch (e) {
      _quickReplyError = e.toString().replaceAll('Exception: ', '');
    } finally {
      _isLoadingQuickReplies = false;
      notifyListeners();
    }
  }

  /// Live client-side search over the already-loaded list (max 100 items —
  /// never worth a network round-trip per keystroke), matching how
  /// [searchContacts]/[searchConversations] already work in this provider.
  List<QuickReplyModel> searchQuickReplies(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return _quickReplies;
    return _quickReplies
        .where(
          (r) =>
              r.title.toLowerCase().contains(q) ||
              r.replyText.toLowerCase().contains(q),
        )
        .toList();
  }

  void _sortQuickReplies() {
    _quickReplies.sort((a, b) {
      final bySortOrder = a.sortOrder.compareTo(b.sortOrder);
      if (bySortOrder != 0) return bySortOrder;
      return (b.updatedAt ?? DateTime(0)).compareTo(a.updatedAt ?? DateTime(0));
    });
  }

  /// Throws [ChatQuickReplyLimitExceededException] on the backend's 100-per-
  /// user limit — left uncaught so the caller can show that exact message.
  Future<void> createQuickReply({
    required String title,
    required String replyText,
  }) async {
    _isSavingQuickReply = true;
    notifyListeners();
    try {
      final created = await IntegratedChatApiService.createQuickReply(
        title: title.trim(),
        replyText: replyText,
        sortOrder: _quickReplies.length,
      );
      _quickReplies = [..._quickReplies, created];
      _sortQuickReplies();
    } finally {
      _isSavingQuickReply = false;
      notifyListeners();
    }
  }

  Future<void> updateQuickReply({
    required int id,
    required String title,
    required String replyText,
  }) async {
    _isSavingQuickReply = true;
    notifyListeners();
    try {
      final updated = await IntegratedChatApiService.updateQuickReply(
        id: id,
        title: title.trim(),
        replyText: replyText,
      );
      final index = _quickReplies.indexWhere((r) => r.id == id);
      if (index != -1) {
        _quickReplies[index] = updated;
        _sortQuickReplies();
      }
    } finally {
      _isSavingQuickReply = false;
      notifyListeners();
    }
  }

  Future<void> deleteQuickReply(int id) async {
    await IntegratedChatApiService.deleteQuickReply(id);
    _quickReplies.removeWhere((r) => r.id == id);
    notifyListeners();
  }

  // ---- Custom chat labels (lists) ----

  ChatLabel? labelById(int id) {
    for (final l in _labels) {
      if (l.id == id) return l;
    }
    return null;
  }

  void _sortLabels() {
    _labels.sort((a, b) {
      final bySortOrder = a.sortOrder.compareTo(b.sortOrder);
      if (bySortOrder != 0) return bySortOrder;
      final byCreatedAt = (a.createdAt ?? DateTime(0)).compareTo(
        b.createdAt ?? DateTime(0),
      );
      if (byCreatedAt != 0) return byCreatedAt;
      return a.id.compareTo(b.id);
    });
  }

  /// Called on chat list load / app resume — no socket event exists for
  /// labels, so this is the only way the client ever learns about a label
  /// created/renamed/deleted from elsewhere. Fails silently: labels are an
  /// enhancement on top of the inbox, not essential to it, so the built-in
  /// All/Unread/Favourite tabs must keep working even if this call fails.
  Future<void> loadLabels() async {
    _isLoadingLabels = true;
    notifyListeners();
    try {
      _labels = await IntegratedChatApiService.fetchLabels();
      _sortLabels();
    } catch (_) {
      // Intentionally swallowed — see doc comment above.
    } finally {
      _isLoadingLabels = false;
      notifyListeners();
    }
  }

  /// Conversations from [source] that belong to [label] — drives a custom
  /// label tab's filtered list on [IntegratedChatListScreen].
  List<ChatConversation> conversationsForLabel(
    ChatLabel label,
    List<ChatConversation> source,
  ) {
    return source.where((c) => label.conversationIds.contains(c.id)).toList();
  }

  /// Throws [ChatLabelException] on any backend validation/limit/duplicate
  /// error — left uncaught so the caller can show that exact message.
  Future<ChatLabel> createLabel({
    required String name,
    List<int> conversationIds = const [],
  }) async {
    _isSavingLabel = true;
    notifyListeners();
    try {
      final created = await IntegratedChatApiService.createLabel(
        name: name.trim(),
        conversationIds: conversationIds,
      );
      _labels = [..._labels, created];
      _sortLabels();
      return created;
    } finally {
      _isSavingLabel = false;
      notifyListeners();
    }
  }

  /// Sets the exact label set for one chat (the "Choose label" sheet's
  /// single-chat path) — replaces the local label list with the backend's
  /// fresh copy per the sync rule.
  Future<void> setConversationLabels({
    required int conversationId,
    required List<int> labelIds,
  }) async {
    _isSavingLabel = true;
    notifyListeners();
    try {
      final response = await IntegratedChatApiService.setConversationLabels(
        conversationId: conversationId,
        labelIds: labelIds,
      );
      _labels = response.labels;
      _sortLabels();
    } finally {
      _isSavingLabel = false;
      notifyListeners();
    }
  }

  /// Bulk add/remove labels across multiple chats at once (the "Choose
  /// label" sheet's multi-select path).
  Future<void> bulkAssignLabels({
    required List<int> conversationIds,
    List<int> addLabelIds = const [],
    List<int> removeLabelIds = const [],
  }) async {
    _isSavingLabel = true;
    notifyListeners();
    try {
      final response = await IntegratedChatApiService.bulkAssignLabels(
        conversationIds: conversationIds,
        addLabelIds: addLabelIds,
        removeLabelIds: removeLabelIds,
      );
      _labels = response.labels;
      _sortLabels();
    } finally {
      _isSavingLabel = false;
      notifyListeners();
    }
  }

  Future<void> _renameLabel(int labelId, String name) async {
    final renamed = await IntegratedChatApiService.renameLabel(
      labelId: labelId,
      name: name,
    );
    final index = _labels.indexWhere((l) => l.id == labelId);
    if (index != -1) {
      _labels[index] = renamed;
    } else {
      _labels = [..._labels, renamed];
    }
    _sortLabels();
  }

  /// Everything the Edit Label sheet's single ✓ (save) action needs in one
  /// call: renames the label (only if [name] actually changed) and syncs
  /// its membership — [addedConversationIds] get the label added,
  /// [removedConversationIds] get it removed — via two bulk-assignment
  /// calls (the backend's bulk endpoint applies one add/remove pair to one
  /// conversationId set, so a rename that both adds and removes chats
  /// needs the add and remove halves issued separately). Throws
  /// [ChatLabelException] on any backend validation/duplicate error.
  Future<void> saveLabelEdits({
    required int labelId,
    required String name,
    required Set<int> addedConversationIds,
    required Set<int> removedConversationIds,
  }) async {
    _isSavingLabel = true;
    notifyListeners();
    try {
      final current = labelById(labelId);
      if (current != null && name.trim() != current.name) {
        await _renameLabel(labelId, name.trim());
      }
      if (addedConversationIds.isNotEmpty) {
        final response = await IntegratedChatApiService.bulkAssignLabels(
          conversationIds: addedConversationIds.toList(),
          addLabelIds: [labelId],
        );
        _labels = response.labels;
        _sortLabels();
      }
      if (removedConversationIds.isNotEmpty) {
        final response = await IntegratedChatApiService.bulkAssignLabels(
          conversationIds: removedConversationIds.toList(),
          removeLabelIds: [labelId],
        );
        _labels = response.labels;
        _sortLabels();
      }
    } finally {
      _isSavingLabel = false;
      notifyListeners();
    }
  }

  /// Deletes the label (unlinking its chats without deleting them) and
  /// removes its tab.
  Future<void> deleteLabel(int labelId) async {
    await IntegratedChatApiService.deleteLabel(labelId);
    _labels.removeWhere((l) => l.id == labelId);
    notifyListeners();
  }

  /// `PUT /api/v1/chat/labels/reorder` (Manage Labels screen's reorder
  /// mode) — [labelIds] must contain every one of the current user's
  /// custom label ids, each once, in the new order. On success, replaces
  /// the local labels with the backend's fresh copy (already in that
  /// order). On `CHAT_VALIDATION_FAILED` (stale/incomplete id list vs. the
  /// server's current labels), re-syncs via [loadLabels] so the caller can
  /// show the latest list and let the user retry, then rethrows
  /// [ChatLabelException] either way so the caller can surface the exact
  /// message.
  Future<void> reorderLabels(List<int> labelIds) async {
    _isSavingLabel = true;
    notifyListeners();
    try {
      _labels = await IntegratedChatApiService.reorderLabels(labelIds);
      _sortLabels();
    } on ChatLabelException catch (e) {
      if (e.code == 'CHAT_VALIDATION_FAILED') {
        await loadLabels();
      }
      rethrow;
    } finally {
      _isSavingLabel = false;
      notifyListeners();
    }
  }

  /// "Delete chat" (long-press selection → AppBar Delete). Per-user clear
  /// from inbox, not a destructive delete — the other participant's copy
  /// is untouched, and the backend brings it back into
  /// [IntegratedChatApiService.getConversations] on its own once a new
  /// message arrives (see [_bumpConversationPreview]'s re-fetch path).
  /// Starting a fresh chat with the same person via New Chat already works
  /// without any special-casing here too: [startDirectConversation] /
  /// [sendChatRequest] / [respondToRequest] all unconditionally upsert the
  /// conversation they get back, regardless of whether it was previously
  /// cleared.
  Future<void> deleteConversation(int conversationId) async {
    final result = await IntegratedChatApiService.deleteConversation(
      conversationId,
    );
    _removeConversationLocally(result.conversationId);
  }

  /// `CONVERSATION_DELETED` socket event — e.g. cleared from another of
  /// this user's own devices.
  void _handleConversationDeletedEvent(Map<String, dynamic> data) {
    final conversationId = data['conversationId'];
    if (conversationId is! int) return;
    _removeConversationLocally(conversationId);
  }

  /// `POST /api/v1/chat/conversations/{conversationId}/clear` — "Clear
  /// Chat": wipes this conversation's messages for both participants; the
  /// conversation itself stays in the inbox (unlike [deleteConversation]).
  Future<void> clearChat(int conversationId) async {
    final result = await IntegratedChatApiService.clearChat(conversationId);
    final conversationJson = result.conversation;
    _applyChatCleared(
      conversationId: result.conversationId,
      unreadCount: result.unreadCount,
      favorite: conversationJson != null
          ? conversationJson['favorite'] == true
          : null,
      pinned: conversationJson != null
          ? conversationJson['pinned'] == true
          : null,
    );
  }

  /// `CONVERSATION_CLEARED` socket event — the other participant (or
  /// another of this user's own devices) just cleared this chat.
  void _handleConversationClearedEvent(Map<String, dynamic> data) {
    final rawConversationId = data['conversationId'];
    final conversationId = rawConversationId is int
        ? rawConversationId
        : int.tryParse(rawConversationId?.toString() ?? '');
    if (conversationId == null) return;
    final conversationJson = data['conversation'];
    final favorite = conversationJson is Map
        ? conversationJson['favorite'] == true
        : null;
    final pinned = conversationJson is Map
        ? conversationJson['pinned'] == true
        : null;
    _applyChatCleared(
      conversationId: conversationId,
      unreadCount: data['unreadCount'] is int ? data['unreadCount'] as int : 0,
      favorite: favorite,
      pinned: pinned,
    );
  }

  /// Shared by the REST [clearChat] response and the live
  /// `CONVERSATION_CLEARED` socket echo — resets the inbox preview and
  /// wipes every loaded message/pin/star for [conversationId], without
  /// touching any other field of the conversation (title, participants,
  /// jobId, etc. are left exactly as already known locally since the
  /// backend's clear response only ever echoes a handful of fields).
  void _applyChatCleared({
    required int conversationId,
    required int unreadCount,
    bool? favorite,
    bool? pinned,
  }) {
    final index = _conversations.indexWhere((c) => c.id == conversationId);
    if (index != -1) {
      _conversations[index] = _conversations[index].copyWith(
        clearLastMessage: true,
        unreadCount: unreadCount,
        favorite: favorite,
        pinned: pinned,
      );
      _resortConversations();
    }
    _messagesByConversation[conversationId]?.clear();
    _hasMoreMessages[conversationId] = false;
    _messagePageLoaded.remove(conversationId);
    _pinnedMessagesByConversation.remove(conversationId);
    _starredMessages.removeWhere(
      (item) => item.message.conversationId == conversationId,
    );
    notifyListeners();
  }

  void _handleConversationUpsertEvent(Map<String, dynamic> data) {
    try {
      _upsertConversation(ChatConversation.fromJson(data));
      notifyListeners();
    } catch (_) {
      // Malformed/unexpected shape — the next loadConversations() call
      // (background 15s refresh, pull-to-refresh, or the MESSAGE event's
      // own not-found fallback) reconciles the real state regardless.
    }
  }

  /// `POST /api/v1/chat/connections/{targetUserId}/disconnect` — the
  /// Connections tab's Disconnect action. Applies the result locally
  /// (conversation stays, messages stay, just locked) instead of waiting
  /// for the next full refresh, and removes [targetUserId] from the
  /// Connection list (they're `canRequest` again, same as anyone never
  /// connected — exactly what lets [sendChatRequest] reconnect later).
  Future<ChatDisconnectResult> disconnectUser(int targetUserId) async {
    final result = await IntegratedChatApiService.disconnectConnection(
      targetUserId,
    );
    _applyDisconnectLocally(targetUserId, result);
    return result;
  }

  void _applyDisconnectLocally(int targetUserId, ChatDisconnectResult result) {
    if (result.conversation != null) {
      _upsertConversation(result.conversation!);
    } else {
      final message =
          result.message ?? 'No more connection with the user';
      final ids = <int>{
        ...result.conversationIds,
        if (result.conversationId != null) result.conversationId!,
      };
      for (final id in ids) {
        final index = _conversations.indexWhere((c) => c.id == id);
        if (index == -1) continue;
        _conversations[index] = _conversations[index].copyWith(
          connected: false,
          connectionStatus: 'DISCONNECTED',
          connectionStatusMessage: message,
          disconnectedByUserId: result.disconnectedByUserId,
          disconnectedAt: result.disconnectedAt,
          canSendMessage: false,
          canViewProfile: false,
        );
      }
    }

    final contactIndex = _contacts.indexWhere((c) => c.userId == targetUserId);
    if (contactIndex != -1) {
      _contacts[contactIndex] = _contacts[contactIndex].copyWith(
        relationship: ContactRelationship.canRequest,
      );
      _persistContactCache();
    }
    notifyListeners();
  }

  /// `CONNECTION_DISCONNECTED` / `CONNECTION_RECONNECTED` STOMP event —
  /// sent to both participants, so whichever side didn't initiate it still
  /// locks/unlocks its own chat list + chat detail screen immediately.
  void _applyConnectionStatusEvent(
    Map<String, dynamic> data, {
    required bool connected,
  }) {
    final event = ChatConnectionStatusEvent.fromJson(data);
    if (event.conversation != null) {
      _upsertConversation(event.conversation!);
    } else {
      final ids = <int>{
        ...event.conversationIds,
        if (event.conversationId != null) event.conversationId!,
      };
      for (final id in ids) {
        final index = _conversations.indexWhere((c) => c.id == id);
        if (index == -1) continue;
        _conversations[index] = _conversations[index].copyWith(
          connected: connected,
          connectionStatus: connected ? 'CONNECTED' : 'DISCONNECTED',
          connectionStatusMessage:
              event.message ?? 'No more connection with the user',
          clearConnectionStatusMessage: connected,
          canSendMessage: connected,
          canViewProfile: connected,
        );
      }
    }

    // Whichever of actorUserId/otherUserId isn't this signed-in user is the
    // counterpart whose My Circle entry needs updating.
    final counterpart = event.actorUserId != _currentUserId
        ? event.actorUserId
        : event.otherUserId;
    if (counterpart != null) {
      final contactIndex = _contacts.indexWhere((c) => c.userId == counterpart);
      if (contactIndex != -1) {
        _contacts[contactIndex] = _contacts[contactIndex].copyWith(
          relationship: connected
              ? ContactRelationship.connected
              : ContactRelationship.canRequest,
          conversationId: event.conversationId,
        );
        _persistContactCache();
      }
    }
    notifyListeners();
  }

  void _removeConversationLocally(int conversationId) {
    _conversations.removeWhere((c) => c.id == conversationId);
    _messagesByConversation.remove(conversationId);
    _isLoadingMessages.remove(conversationId);
    _hasMoreMessages.remove(conversationId);
    _messagePageLoaded.remove(conversationId);
    _isTyping.remove(conversationId);
    _starredMessages.removeWhere(
      (item) => item.message.conversationId == conversationId,
    );
    _socket.unsubscribeFromConversation(conversationId);
    if (_openConversationId == conversationId) _openConversationId = null;

    _lastDeletedConversationId = conversationId;
    notifyListeners();
    // One-shot: every listener synchronously reacted to the notify above
    // (that's how ChangeNotifier works) by the time control gets back
    // here, so it's safe to clear it right away rather than leave it
    // sitting around for a later, unrelated rebuild to misread.
    _lastDeletedConversationId = null;
  }

  // ---- Inbox tabs & search (All / Unread / Favorites) ----

  bool get hasUnreadConversations => _conversations.any((c) => c.unreadCount > 0);
  bool get hasFavoriteConversations => _conversations.any((c) => c.favorite);

  List<ChatConversation> get unreadConversations =>
      _conversations.where((c) => c.unreadCount > 0).toList();
  List<ChatConversation> get favoriteConversations =>
      _conversations.where((c) => c.favorite).toList();

  /// Live client-side filter by participant name/title/last-message
  /// preview — the inbox search bar's only data source, no API call.
  List<ChatConversation> searchConversations(
    String query, {
    required int currentUserId,
  }) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return _conversations;
    return _conversations.where((c) {
      final title = c.displayTitle(currentUserId).toLowerCase();
      final preview = (c.lastMessagePreview ?? '').toLowerCase();
      return title.contains(q) || preview.contains(q);
    }).toList();
  }

  // ---- Presence / date formatting (pure — no state) ----

  static const _weekdayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  static const _monthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static String _formatTime(DateTime dt) {
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$hour:$minute ${dt.hour >= 12 ? 'PM' : 'AM'}';
  }

  static int _daysAgo(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final that = DateTime(dt.year, dt.month, dt.day);
    return today.difference(that).inDays;
  }

  /// AppBar subtitle for a direct chat: `"typing..."`, `"online"`, or the
  /// formatted `"last seen ..."` string. [isTyping] takes priority over
  /// both, matching how the chat detail screen's AppBar already treats it.
  static String formatPresence(ChatPresence presence, {bool isTyping = false}) {
    if (isTyping) return 'typing...';
    if (presence.online) return 'online';
    final seen = presence.lastSeenAt;
    if (seen == null) return '';
    final diff = _daysAgo(seen);
    final day = diff == 0
        ? 'today'
        : diff == 1
        ? 'yesterday'
        : diff <= 6
        ? _weekdayNames[seen.weekday - 1]
        : '${seen.day} ${_monthNames[seen.month - 1]} ${seen.year}';
    return 'last seen $day at ${_formatTime(seen)}';
  }

  /// Date-separator pill text in the message timeline: "Today",
  /// "Yesterday", a weekday name for the past week, or "30 Nov 2026" for
  /// anything older — no time, unlike [formatPresence].
  static String formatDateSeparator(DateTime dt) {
    final diff = _daysAgo(dt);
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    if (diff <= 6) return _weekdayNames[dt.weekday - 1];
    return '${dt.day} ${_monthNames[dt.month - 1]} ${dt.year}';
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    for (final timer in _pendingSendTimers.values) {
      timer.cancel();
    }
    _pendingSendTimers.clear();
    for (final timer in _typingExpiryTimers.values) {
      timer.cancel();
    }
    _typingExpiryTimers.clear();
    for (final timer in _pinExpiryTimers.values) {
      timer.cancel();
    }
    _pinExpiryTimers.clear();
    _socket.disconnect();
    super.dispose();
  }
}
