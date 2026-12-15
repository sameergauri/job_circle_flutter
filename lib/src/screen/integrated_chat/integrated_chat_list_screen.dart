import 'dart:async';

import 'package:flutter/material.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/constants/custom_snackbar.dart';
import 'package:job_circle/src/model/integrated_chat/chat_conversation_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/model/integrated_chat/chat_label_model.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/chat_avatar.dart';
import 'package:job_circle/src/screen/integrated_chat/chat_label_sheets.dart';
import 'package:job_circle/src/screen/integrated_chat/chat_settings_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/integrated_chat_detail_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/manage_individual_label_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/new_chat_contacts_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/starred_messages_screen.dart';
import 'package:job_circle/src/services/integrated_chat/integrated_chat_api_service.dart';
import 'package:job_circle/src/widgets/custom_network_image.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

enum _InboxTab { all, unread, favorites }

/// A tab on the inbox screen — either one of the 3 built-ins or a custom
/// label (from [IntegratedChatProvider.labels]). Wrapping both in one type
/// lets the existing TabController/TabBarView plumbing treat label tabs
/// exactly like the built-in ones.
class _ChatTab {
  final _InboxTab? builtin;
  final ChatLabel? label;
  final bool isAddButton;

  const _ChatTab.builtin(_InboxTab tab)
    : builtin = tab,
      label = null,
      isAddButton = false;

  _ChatTab.label(ChatLabel value)
    : builtin = null,
      label = value,
      isAddButton = false;

  /// The "+" entry always pinned last in the tab row — a real tab (so it
  /// scrolls along with the rest) that never actually becomes the active
  /// page; tapping it just opens the New Label sheet (see `onTap` on the
  /// `TabBar` in `build()`).
  const _ChatTab.addButton() : builtin = null, label = null, isAddButton = true;

  bool get isCustomLabel => label != null;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _ChatTab) return false;
    if (isAddButton || other.isAddButton) {
      return isAddButton == other.isAddButton;
    }
    if (builtin != null || other.builtin != null) {
      return builtin == other.builtin;
    }
    return label!.id == other.label!.id;
  }

  @override
  int get hashCode {
    if (isAddButton) return Object.hash('addButton', 0);
    return builtin?.hashCode ?? Object.hash('label', label!.id);
  }
}

class IntegratedChatListScreen extends StatefulWidget {
  const IntegratedChatListScreen({super.key});

  @override
  State<IntegratedChatListScreen> createState() =>
      _IntegratedChatListScreenState();
}

class _IntegratedChatListScreenState extends State<IntegratedChatListScreen>
    with TickerProviderStateMixin {
  Timer? _refreshTimer;
  _ChatTab _activeTab = const _ChatTab.builtin(_InboxTab.all);
  bool _isSearching = false;
  final _searchController = TextEditingController();
  String _query = '';

  // ---- Swipeable tabs (All / Unread / Favorites / custom labels) ----
  TabController? _tabController;
  List<_ChatTab> _tabKeys = const [_ChatTab.builtin(_InboxTab.all)];

  // ---- WhatsApp-style multi-select (long-press) ----
  final Set<int> _selectedIds = {};
  bool get _isSelecting => _selectedIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<IntegratedChatProvider>().init();
    });
    // Backup for the live socket push: if a message/request notification
    // ever doesn't make it through live, this catches it up within 15s
    // instead of requiring a manual pull-to-refresh.
    _refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      context.read<IntegratedChatProvider>().loadConversations();
    });
    _searchController.addListener(() {
      setState(() => _query = _searchController.text);
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _searchController.dispose();
    _tabController?.dispose();
    super.dispose();
  }

  String _tabLabel(_ChatTab tab) {
    if (tab.label != null) return tab.label!.name;
    switch (tab.builtin!) {
      case _InboxTab.unread:
        return 'Unread';
      case _InboxTab.favorites:
        return 'Favourites';
      case _InboxTab.all:
        return 'All';
    }
  }

  List<ChatConversation> _filterForTab(
    _ChatTab tab,
    List<ChatConversation> source,
    IntegratedChatProvider provider,
  ) {
    if (tab.isAddButton) return const [];
    if (tab.label != null) {
      return provider.conversationsForLabel(tab.label!, source);
    }
    switch (tab.builtin!) {
      case _InboxTab.unread:
        return source.where((c) => c.unreadCount > 0).toList();
      case _InboxTab.favorites:
        return source.where((c) => c.favorite).toList();
      case _InboxTab.all:
        return source;
    }
  }

  /// Recreates [_tabController] only when the set of available tabs
  /// actually changed (e.g. the Unread badge just cleared, or a label was
  /// created/deleted) — keeps whichever tab was active if it's still
  /// available, falling back to "All" otherwise. Lets `TabBar`/`TabBarView`
  /// swipe between tabs instead of the old manual tap-only underline.
  void _syncTabController(List<_ChatTab> keys) {
    if (_tabController != null && _listEqualsInOrder(_tabKeys, keys)) return;
    final previousTab = _activeTab;
    _tabKeys = keys;
    final restoredIndex = keys.indexOf(previousTab);
    _tabController?.dispose();
    _tabController =
        TabController(
          length: keys.length,
          vsync: this,
          initialIndex: restoredIndex != -1 ? restoredIndex : 0,
        )..addListener(() {
          final index = _tabController!.index;
          if (index < _tabKeys.length && _tabKeys[index] != _activeTab) {
            setState(() => _activeTab = _tabKeys[index]);
          }
        });
    _activeTab = keys[_tabController!.index];
  }

  bool _listEqualsInOrder(List<_ChatTab> a, List<_ChatTab> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  String _timeLabel(DateTime? dt) {
    if (dt == null) return '';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dateOnly = DateTime(dt.year, dt.month, dt.day);
    final dayDiff = today.difference(dateOnly).inDays;

    if (dayDiff == 0) {
      final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
      final minute = dt.minute.toString().padLeft(2, '0');
      return '$hour:$minute ${dt.hour >= 12 ? 'PM' : 'AM'}';
    }
    if (dayDiff == 1) return 'Yesterday';
    if (dayDiff > 1 && dayDiff < 7) {
      const weekdays = [
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
        'Sunday',
      ];
      return weekdays[dt.weekday - 1];
    }
    const months = [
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
    return '${dt.day.toString().padLeft(2, '0')} ${months[dt.month - 1]} ${dt.year}';
  }

  String _previewLabel(ChatConversation c) {
    if (c.lastMessagePreview == null || c.lastMessagePreview!.isEmpty) {
      return 'No messages yet';
    }
    switch (c.lastMessageType) {
      case MessageType.image:
        return '📷 Photo';
      case MessageType.video:
        return '🎬 Video';
      case MessageType.audio:
        return '🎤 Audio';
      case MessageType.document:
        return '📄 ${c.lastMessagePreview}';
      case MessageType.apk:
        return '📦 ${c.lastMessagePreview}';
      default:
        return c.lastMessagePreview!;
    }
  }

  /// Mirrors the delivery tick shown inside the chat detail screen, sized
  /// for the inbox row — only ever shown when the current user sent the
  /// conversation's last message.
  Widget? _previewStatusIcon(MessageStatus? status, AppColors colors) {
    switch (status) {
      case MessageStatus.sending:
        return Icon(Icons.access_time, size: 12, color: colors.subTitleColor);
      case MessageStatus.sent:
        return Icon(Icons.check, size: 14, color: colors.subTitleColor);
      case MessageStatus.delivered:
        return Icon(Icons.done_all, size: 14, color: colors.subTitleColor);
      case MessageStatus.read:
        return const Icon(Icons.done_all, size: 14, color: Color(0xFF53BDEB));
      case MessageStatus.failed:
        return const Icon(
          Icons.error_outline,
          size: 12,
          color: Colors.redAccent,
        );
      case null:
        return null;
    }
  }

  /// Small colored "pill" per label this chat belongs to, shown right
  /// below the inbox row's last-message line — like WhatsApp Business's
  /// label chips. Each label keeps the same color everywhere via
  /// [chatLabelColorFor].
  Widget _labelChipsRow(List<ChatLabel> chatLabels) {
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: chatLabels.map((label) {
        final color = chatLabelColorFor(label.id);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0.1),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(6),
            // border: Border.all(color: color, width: 1),
          ),
          child: customText(
            title: label.name,
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: color,
            maxlines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        );
      }).toList(),
    );
  }

  void _toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) {
        _searchController.clear();
        _query = '';
      }
    });
  }

  // ---- Selection mode ----

  void _toggleSelection(int conversationId) {
    setState(() {
      if (!_selectedIds.remove(conversationId)) {
        _selectedIds.add(conversationId);
      }
    });
  }

  void _clearSelection() => setState(() => _selectedIds.clear());

  void _selectAll(List<ChatConversation> visible) {
    setState(() => _selectedIds.addAll(visible.map((c) => c.id)));
  }

  ChatConversation? _conversationById(IntegratedChatProvider provider, int id) {
    for (final c in provider.conversations) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Whether any currently-selected conversation is already a favorite —
  /// drives whether the AppBar heart icon shows filled (Unfavorite) or
  /// outline (Favorite), and which way tapping it goes.
  bool _anySelectedFavorited(IntegratedChatProvider provider) {
    return _selectedIds.any(
      (id) => _conversationById(provider, id)?.favorite ?? false,
    );
  }

  /// Adds every selected chat to Favorites (no limit) — unless any selected
  /// chat is already favorited, in which case it removes favorite status
  /// from just the already-favorited ones among the selection.
  Future<void> _bulkFavoriteToggle() async {
    final provider = context.read<IntegratedChatProvider>();
    final unfavorite = _anySelectedFavorited(provider);
    final ids = _selectedIds.toList();
    _clearSelection();
    var count = 0;
    for (final id in ids) {
      final conversation = _conversationById(provider, id);
      if (conversation == null) continue;
      if (unfavorite && !conversation.favorite) continue;
      await provider.setFavorite(conversationId: id, favorite: !unfavorite);
      count++;
    }
    if (count == 0) return;
    CustomSnackbar.show(
      unfavorite
          ? (count == 1
                ? 'Removed from favourites'
                : '$count chats removed from favourites')
          : (count == 1
                ? 'Added to favourites'
                : '$count chats added to favourites'),
      false,
    );
  }

  /// Only ever called when exactly one chat is selected — pins it if it
  /// isn't pinned yet, unpins it otherwise.
  Future<void> _toggleSinglePin(ChatConversation conversation) async {
    final provider = context.read<IntegratedChatProvider>();
    _clearSelection();
    try {
      await provider.setPin(
        conversationId: conversation.id,
        pin: !conversation.pinned,
      );
    } on ChatPinLimitExceededException catch (e) {
      CustomSnackbar.show(e.toString(), true);
    }
  }

  Future<void> _bulkDeleteConfirm() async {
    final colors = context.appColors;
    final count = _selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.bottomsheetbgColor,
        title: customText(
          title: count == 1 ? 'Delete chat?' : 'Delete $count chats?',
          color: colors.headingColor,
        ),
        content: customText(
          title: 'This will delete the selected chat${count == 1 ? '' : 's'}.',
          color: colors.subTitleColor,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: customText(title: 'Cancel', color: colors.subTitleColor),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: customText(
              title: 'Delete',
              color: Colors.redAccent,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ids = _selectedIds.toList();
    _clearSelection();
    final provider = context.read<IntegratedChatProvider>();
    var failures = 0;
    for (final id in ids) {
      try {
        await provider.deleteConversation(id);
      } catch (_) {
        failures++;
      }
    }
    if (failures == 0) {
      CustomSnackbar.show(
        ids.length == 1 ? 'Chat deleted' : '${ids.length} chats deleted',
        false,
      );
    } else {
      CustomSnackbar.show(
        failures == ids.length
            ? 'Could not delete the selected chat${ids.length == 1 ? '' : 's'}'
            : 'Deleted ${ids.length - failures} of ${ids.length} chats',
        true,
      );
    }
  }

  void _openSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ChatSettingsScreen()),
    );
  }

  Future<void> _openNewLabelSheet() async {
    await showNewLabelSheet(context);
  }

  /// Long-pressing a custom label tab (never a built-in one) shows a
  /// single "Delete" option right where the finger is.
  Future<void> _handleLabelTabLongPress(
    ChatLabel label,
    Offset globalPosition,
  ) async {
    final colors = context.appColors;
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        globalPosition & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      color: colors.bottomsheetbgColor,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      constraints: const BoxConstraints(minWidth: 0),
      items: [
        PopupMenuItem(
          value: 'delete',
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.delete_outline,
                size: 16,
                color: Colors.redAccent,
              ),
              const SizedBox(width: 8),
              customText(
                title: 'Delete',
                fontSize: 13,
                color: Colors.redAccent,
                fontWeight: FontWeight.w600,
              ),
            ],
          ),
        ),
      ],
    );
    if (selected == 'delete') _confirmDeleteLabel(label);
  }

  /// On confirm, unlinks every chat from the label (none of them are
  /// deleted) and removes its tab.
  Future<void> _confirmDeleteLabel(ChatLabel label) async {
    final colors = context.appColors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.bottomsheetbgColor,
        title: customText(
          title: 'Delete "${label.name}"?',
          color: colors.headingColor,
        ),
        content: customText(
          title:
              'Chats in this label stay untouched — only the label itself is removed.',
          color: colors.subTitleColor,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: customText(title: 'Cancel', color: colors.subTitleColor),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: customText(
              title: 'Delete',
              color: Colors.redAccent,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await context.read<IntegratedChatProvider>().deleteLabel(label.id);
    } catch (_) {
      CustomSnackbar.show('Could not delete label', true);
    }
  }

  Future<void> _openChooseLabelForSelection(
    IntegratedChatProvider provider,
  ) async {
    final chats = _selectedIds
        .map((id) => _conversationById(provider, id))
        .whereType<ChatConversation>()
        .toList();
    if (chats.isEmpty) return;
    _clearSelection();
    if (!mounted) return;
    await showChooseLabelSheet(context, selectedChats: chats);
  }

  void _handleMenuSelection(
    String value,
    IntegratedChatProvider provider,
    List<ChatConversation> visible,
  ) {
    switch (value) {
      case 'settings':
        _openSettings();
        break;
      case 'read_all':
        provider.markAllRead();
        break;
      case 'select_all':
        _selectAll(visible);
        break;
      case 'starred':
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const StarredMessagesScreen()),
        );
        break;
    }
  }

  Widget _overflowMenu(
    AppColors colors,
    IntegratedChatProvider provider,
    List<ChatConversation> visible,
  ) {
    return PopupMenuButton<String>(
      tooltip: 'More options',
      icon: Icon(Icons.more_vert, color: colors.headingColor),
      color: colors.bottomsheetbgColor,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      onSelected: (value) => _handleMenuSelection(value, provider, visible),
      itemBuilder: (context) {
        if (_isSelecting) {
          // "Starred" is hidden entirely while anything is selected, and
          // "Select all" makes no sense when there's only one chat total.
          if (visible.length <= 1) return const [];
          return [
            PopupMenuItem(
              value: 'select_all',
              child: customText(
                title: 'Select all',
                color: colors.headingColor,
              ),
            ),
          ];
        }
        return [
          PopupMenuItem(
            value: 'settings',
            child: customText(title: 'Settings', color: colors.headingColor),
          ),
          if (provider.hasUnreadConversations)
            PopupMenuItem(
              value: 'read_all',
              child: customText(title: 'Read all', color: colors.headingColor),
            ),
          PopupMenuItem(
            value: 'starred',
            child: customText(title: 'Starred', color: colors.headingColor),
          ),
        ];
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final provider = context.watch<IntegratedChatProvider>();

    final currentUserId = provider.currentUserId ?? 0;
    final searchFiltered = _query.trim().isEmpty
        ? provider.conversations
        : provider.searchConversations(_query, currentUserId: currentUserId);

    final tabKeys = <_ChatTab>[
      const _ChatTab.builtin(_InboxTab.all),
      if (provider.hasUnreadConversations)
        const _ChatTab.builtin(_InboxTab.unread),
      const _ChatTab.builtin(_InboxTab.favorites),
      ...provider.labels.map((label) => _ChatTab.label(label)),
      const _ChatTab.addButton(),
    ];
    _syncTabController(tabKeys);

    // The currently-active tab's filtered list — drives the AppBar/overflow
    // menu's selection logic the same way regardless of whether the tab got
    // there by a tap or a swipe.
    final visible = _filterForTab(_activeTab, searchFiltered, provider);

    return Scaffold(
      backgroundColor: colors.bgColor,
      appBar: AppBar(
        backgroundColor: colors.appbarColor,
        elevation: 0,
        iconTheme: IconThemeData(color: colors.headingColor),
        leading: _isSelecting
            ? IconButton(
                icon: Icon(Icons.close, color: colors.headingColor),
                onPressed: _clearSelection,
              )
            : null,
        title: _isSelecting
            ? customText(
                title: '${_selectedIds.length} selected',
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: colors.headingColor,
              )
            : _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                style: TextStyle(color: colors.headingColor),
                decoration: InputDecoration(
                  hintText: 'Search chats',
                  hintStyle: TextStyle(color: colors.subTitleColor),
                  border: InputBorder.none,
                ),
              )
            : customText(
                title: 'Messages',
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: colors.headingColor,
              ),
        actions: _isSelecting
            ? [
                if (_selectedIds.length == 1 &&
                    _conversationById(provider, _selectedIds.first) != null)
                  IconButton(
                    tooltip:
                        _conversationById(provider, _selectedIds.first)!.pinned
                        ? 'Unpin'
                        : 'Pin',
                    icon: CustomNetworkImage(
                      imageUrl:
                          _conversationById(
                            provider,
                            _selectedIds.first,
                          )!.pinned
                          ? CustomIconUrl.chatPinIcon
                          : CustomIconUrl.chatUnpinIcon,
                      defaultIcon: Icons.push_pin,
                      height: 22,
                      width: 22,
                      color:
                          _conversationById(
                            provider,
                            _selectedIds.first,
                          )!.pinned
                          ? Constants.darkBlue
                          : colors.headingColor,
                    ),
                    onPressed: () => _toggleSinglePin(
                      _conversationById(provider, _selectedIds.first)!,
                    ),
                  ),
                IconButton(
                  tooltip: _anySelectedFavorited(provider)
                      ? 'Remove from favourites'
                      : 'Add to favourites',
                  icon: CustomNetworkImage(
                    imageUrl: _anySelectedFavorited(provider)
                        ? CustomIconUrl.chatFavouriteIcon
                        : CustomIconUrl.chatUnfavouriteIcon,
                    defaultIcon: Icons.favorite,
                    height: 22,
                    width: 22,
                    color: _anySelectedFavorited(provider)
                        ? Constants.darkBlue
                        : colors.headingColor,
                  ),
                  onPressed: _bulkFavoriteToggle,
                ),
                IconButton(
                  tooltip: 'Label',
                  icon: CustomNetworkImage(
                    imageUrl: CustomIconUrl.labelicon,
                    defaultIcon: Icons.label_outline,
                    height: 22,
                    width: 22,
                    color: colors.headingColor,
                  ),
                  onPressed: () => _openChooseLabelForSelection(provider),
                ),
                IconButton(
                  tooltip: 'Delete',
                  icon: CustomNetworkImage(
                    imageUrl: CustomIconUrl.chatDeleteIcon,
                    defaultIcon: Icons.delete_outline,
                    height: 22,
                    width: 22,
                    color: colors.headingColor,
                  ),
                  onPressed: _bulkDeleteConfirm,
                ),
                if (visible.length > 1)
                  _overflowMenu(colors, provider, visible),
              ]
            : [
                IconButton(
                  tooltip: _isSearching ? 'Close search' : 'Search',
                  icon: CustomNetworkImage(
                    imageUrl: _isSearching
                        ? CustomIconUrl.cancelicon
                        : CustomIconUrl.searchicon,
                    defaultIcon: Icons.search_rounded,
                    height: 22,
                    width: 22,
                    color: colors.headingColor,
                  ),
                  /* Icon(
                    _isSearching ? Icons.close : Icons.search,
                    color: colors.headingColor,
                  ), */
                  onPressed: _toggleSearch,
                ),
                _overflowMenu(colors, provider, visible),
              ],
      ),
      floatingActionButton: _isSelecting
          ? null
          : FloatingActionButton(
              backgroundColor: colors.selectedNavTabColor,
              tooltip: 'New Chat',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const NewChatContactsScreen(),
                ),
              ),
              child: const Icon(Icons.chat, color: Colors.white),
            ),
      body: Builder(
        builder: (context) {
          if (provider.isLoadingConversations &&
              provider.conversations.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }

          if (provider.conversationsError != null &&
              provider.conversations.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  customText(
                    title: provider.conversationsError!,
                    color: colors.headingColor,
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => provider.loadConversations(),
                    child: const customText(title: 'Retry'),
                  ),
                ],
              ),
            );
          }

          if (provider.conversations.isEmpty) {
            return Center(
              child: customText(
                title: 'No conversations yet',
                color: colors.subTitleColor,
              ),
            );
          }

          return Column(
            children: [
              if (!_isSearching && !_isSelecting)
                TabBar(
                  controller: _tabController,
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  dividerColor: Colors.transparent,
                  indicatorSize: TabBarIndicatorSize.label,
                  indicatorColor: const Color(0xFFE53935),
                  indicatorWeight: 2,
                  labelColor: colors.headingColor,
                  unselectedLabelColor: colors.subTitleColor,
                  splashFactory: NoSplash.splashFactory,
                  labelStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                  unselectedLabelStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.normal,
                  ),
                  onTap: (index) {
                    // The "+" tab never actually becomes the active page —
                    // snap straight back to whatever was active before this
                    // tap (still `_activeTab`, since the listener that
                    // updates it hasn't ticked yet at this point) and open
                    // the New Label sheet instead.
                    if (!tabKeys[index].isAddButton) return;
                    final restoreIndex = tabKeys.indexOf(_activeTab);
                    _tabController!.animateTo(
                      restoreIndex != -1 ? restoreIndex : 0,
                    );
                    _openNewLabelSheet();
                  },
                  tabs: tabKeys.map((tab) {
                    if (tab.isAddButton) {
                      return const Tab(icon: Icon(Icons.add));
                    }
                    if (tab.isCustomLabel) {
                      return Tab(
                        child: GestureDetector(
                          onLongPressStart: (details) =>
                              _handleLabelTabLongPress(
                                tab.label!,
                                details.globalPosition,
                              ),
                          child: Text(_tabLabel(tab)),
                        ),
                      );
                    }
                    return Tab(text: _tabLabel(tab));
                  }).toList(),
                ),
              Expanded(
                child: _isSearching
                    ? _conversationListView(
                        visible,
                        colors,
                        provider,
                        currentUserId,
                      )
                    : TabBarView(
                        controller: _tabController,
                        children: tabKeys
                            .map(
                              (tab) => _conversationListView(
                                _filterForTab(tab, searchFiltered, provider),
                                colors,
                                provider,
                                currentUserId,
                                activeLabel: tab.label,
                              ),
                            )
                            .toList(),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Centered "Manage {label}" link at the end of a custom label tab's
  /// chat list (never shown on All/Unread/Favourite) — opens
  /// [ManageLabelScreen] for that label.
  Widget _manageLabelFooter(ChatLabel label, AppColors colors) {
    return InkWell(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ManageIndividualLabelScreen(labelId: label.id),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: customText(
            title: 'Manage ${label.name}',
            color: colors.darkBlue ?? const Color(0xFF0D47A1),
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _conversationListView(
    List<ChatConversation> visible,
    AppColors colors,
    IntegratedChatProvider provider,
    int currentUserId, {
    ChatLabel? activeLabel,
  }) {
    if (visible.isEmpty && activeLabel == null) {
      return Center(
        child: customText(
          title: 'No conversations here',
          color: colors.subTitleColor,
        ),
      );
    }
    final showEmptyNotice = visible.isEmpty;
    final itemCount =
        (showEmptyNotice ? 1 : visible.length) + (activeLabel != null ? 1 : 0);
    return RefreshIndicator(
      onRefresh: provider.loadConversations,
      child: ListView.separated(
        itemCount: itemCount,
        separatorBuilder: (context, index) => SizedBox.shrink(),
        itemBuilder: (context, index) {
          if (showEmptyNotice && index == 0) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: customText(
                  title: 'No conversations here',
                  color: colors.subTitleColor,
                ),
              ),
            );
          }
          final chatIndex = showEmptyNotice ? index - 1 : index;
          if (activeLabel != null && chatIndex == visible.length) {
            return _manageLabelFooter(activeLabel, colors);
          }
          final conversation = visible[chatIndex];
          final title = conversation.displayTitle(currentUserId);
          final avatar = conversation.displayAvatar(currentUserId);
          final gender = conversation.displayGender(currentUserId);
          final selected = _selectedIds.contains(conversation.id);
          final chatLabels = provider.labels
              .where((l) => l.conversationIds.contains(conversation.id))
              .toList();

          return ListTile(
            dense: true,
            tileColor: selected
                ? colors.selectedNavTabColor?.withValues(alpha: 0.12)
                : null,
            onLongPress: () => _toggleSelection(conversation.id),
            leading: selected
                ? CircleAvatar(
                    backgroundColor: colors.selectedNavTabColor,
                    child: const Icon(Icons.check, color: Colors.white),
                  )
                : ChatAvatar(
                    avatarUrl: avatar,
                    gender: gender,
                    title: title,
                    colorSeed: conversation.id,
                  ),
            title: Row(
              children: [
                Expanded(
                  child: customText(
                    title: title,
                    fontWeight: FontWeight.w600,
                    color: colors.headingColor,
                    maxlines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                /* if (conversation.favorite) ...[  // favorite icone commented becuase its hae a seperate tab for indicator.
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.favorite,
                          size: 14,
                          color: Color(0xFFF5A623),
                        ),
                      ], */
              ],
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                provider.isOtherPartyTyping(conversation.id)
                    ? customText(
                        title: 'typing...',
                        color: const Color(0xFF25D366),
                        fontWeight: FontWeight.w600,
                        maxlines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    : (conversation.lastReactionPreview != null &&
                          conversation.lastReactionPreview!.isNotEmpty)
                    ? customText(
                        title: conversation.lastReactionPreview!,
                        color: colors.subTitleColor,
                        maxlines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    : conversation.lastMessageDeletedForEveryone
                    ? Row(
                        children: [
                          Icon(
                            Icons.block,
                            size: 13,
                            color: colors.subTitleColor,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: customText(
                              title:
                                  conversation.lastMessageSenderId ==
                                      currentUserId
                                  ? 'You deleted this message'
                                  : 'This message was deleted',
                              color: colors.subTitleColor,
                              maxlines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          if (conversation.lastMessageSenderId ==
                                  currentUserId &&
                              _previewStatusIcon(
                                    conversation.lastMessageStatus,
                                    colors,
                                  ) !=
                                  null) ...[
                            _previewStatusIcon(
                              conversation.lastMessageStatus,
                              colors,
                            )!,
                            const SizedBox(width: 4),
                          ],
                          Expanded(
                            child: customText(
                              title: _previewLabel(conversation),
                              color: colors.subTitleColor,
                              maxlines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                if (chatLabels.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  _labelChipsRow(chatLabels),
                ],
              ],
            ),
            trailing: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                customText(
                  title: _timeLabel(conversation.lastMessageAt),
                  fontSize: 11,
                  color: colors.subTitleColor,
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (conversation.pinned) ...[
                      const CustomNetworkImage(
                        imageUrl: CustomIconUrl.chatPinIcon,
                        defaultIcon: Icons.push_pin,
                        height: 13,
                        width: 13,
                        color: Constants.darkBlue,
                      ),
                      if (conversation.unreadCount > 0)
                        const SizedBox(width: 4),
                    ],
                    if (conversation.unreadCount > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.selectedNavTabColor,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: customText(
                          title: '${conversation.unreadCount}',
                          fontSize: 11,
                          color: colors.buttonTextColor,
                        ),
                      ),
                  ],
                ),
              ],
            ),
            onTap: () {
              if (_isSelecting) {
                _toggleSelection(conversation.id);
                return;
              }
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => IntegratedChatDetailScreen(
                    conversationId: conversation.id,
                    title: title,
                    avatarUrl: avatar,
                    gender: gender,
                    receiverId:
                        conversation.otherParticipant(currentUserId)?.userId ??
                        0,
                    jobId: conversation.jobId,
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
