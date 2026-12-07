import 'dart:async';

import 'package:flutter/material.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/constants/custom_snackbar.dart';
import 'package:job_circle/src/model/integrated_chat/chat_conversation_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/provider/user_profile/user_profile_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/integrated_chat_detail_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/new_chat_contacts_screen.dart';
import 'package:job_circle/src/screen/settings/settings_home_page.dart';
import 'package:job_circle/src/services/integrated_chat/integrated_chat_api_service.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

enum _InboxTab { all, unread, favorites }

class IntegratedChatListScreen extends StatefulWidget {
  const IntegratedChatListScreen({super.key});

  @override
  State<IntegratedChatListScreen> createState() =>
      _IntegratedChatListScreenState();
}

class _IntegratedChatListScreenState extends State<IntegratedChatListScreen> {
  Timer? _refreshTimer;
  _InboxTab _activeTab = _InboxTab.all;
  bool _isSearching = false;
  final _searchController = TextEditingController();
  String _query = '';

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
    super.dispose();
  }

  String _timeLabel(DateTime? dt) {
    if (dt == null) return '';
    final now = DateTime.now();
    final sameDay =
        dt.year == now.year && dt.month == now.month && dt.day == now.day;
    if (sameDay) {
      final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
      final minute = dt.minute.toString().padLeft(2, '0');
      return '$hour:$minute ${dt.hour >= 12 ? 'PM' : 'AM'}';
    }
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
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

  Future<void> _bulkFavorite() async {
    final provider = context.read<IntegratedChatProvider>();
    final ids = _selectedIds.toList();
    final count = ids.length;
    _clearSelection();
    for (final id in ids) {
      await provider.setFavorite(conversationId: id, favorite: true);
    }
    CustomSnackbar.show(
      count == 1 ? 'Added to favorites' : '$count chats added to favorites',
      false,
    );
  }

  Future<void> _bulkPin() async {
    if (_selectedIds.length > 3) {
      CustomSnackbar.show('You can pin up to 3 chats only', true);
      return;
    }
    final provider = context.read<IntegratedChatProvider>();
    final ids = _selectedIds.toList();
    _clearSelection();
    for (final id in ids) {
      try {
        await provider.setPin(conversationId: id, pin: true);
      } on ChatPinLimitExceededException catch (e) {
        CustomSnackbar.show(e.toString(), true);
        return;
      }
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

  Future<void> _openSettings() async {
    final profile = context.read<ProfileProvider>().profile;
    if (profile == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => SettingHomePage(profile: profile)),
    );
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
        _bulkFavorite();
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
          return [
            PopupMenuItem(
              value: 'select_all',
              child: customText(
                title: 'Select all',
                color: colors.headingColor,
              ),
            ),
            PopupMenuItem(
              value: 'starred',
              child: customText(title: 'Starred', color: colors.headingColor),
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
        ];
      },
    );
  }

  /// Only re-sets state if the tab actually needs to change — never calls
  /// setState unconditionally from build().
  void _fallBackToAllIfTabInvalid(IntegratedChatProvider provider) {
    final stillValid =
        (_activeTab == _InboxTab.unread && provider.hasUnreadConversations) ||
        (_activeTab == _InboxTab.favorites &&
            provider.hasFavoriteConversations) ||
        _activeTab == _InboxTab.all;
    if (stillValid) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _activeTab = _InboxTab.all);
    });
  }

  /// Plain underline-style tab: bold heading-colored text with a short red
  /// bar beneath it when selected, muted regular-weight text with no bar
  /// otherwise — matches the house tab look used elsewhere in the app
  /// rather than a filled/pill chip.
  Widget _tabItem(String label, _InboxTab tab, AppColors colors) {
    final selected = _activeTab == tab;
    return Padding(
      padding: const EdgeInsets.only(right: 24),
      child: InkWell(
        onTap: () => setState(() => _activeTab = tab),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            customText(
              title: label,
              fontSize: 14,
              fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              color: selected ? colors.headingColor : colors.subTitleColor,
            ),
            const SizedBox(height: 6),
            Container(
              height: 2,
              width: 26,
              color: selected ? const Color(0xFFE53935) : Colors.transparent,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final provider = context.watch<IntegratedChatProvider>();

    final currentUserId = provider.currentUserId ?? 0;
    List<ChatConversation> visible = _query.trim().isEmpty
        ? provider.conversations
        : provider.searchConversations(_query, currentUserId: currentUserId);
    if (_activeTab == _InboxTab.unread) {
      visible = visible.where((c) => c.unreadCount > 0).toList();
    } else if (_activeTab == _InboxTab.favorites) {
      visible = visible.where((c) => c.favorite).toList();
    }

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
                IconButton(
                  tooltip: 'Pin',
                  icon: Icon(
                    Icons.push_pin_outlined,
                    color: colors.headingColor,
                  ),
                  onPressed: _bulkPin,
                ),
                IconButton(
                  tooltip: 'Add to favorites',
                  icon: Icon(
                    Icons.star_border_rounded,
                    color: colors.headingColor,
                  ),
                  onPressed: _bulkFavorite,
                ),
                IconButton(
                  tooltip: 'Delete',
                  icon: Icon(Icons.delete_outline, color: colors.headingColor),
                  onPressed: _bulkDeleteConfirm,
                ),
                _overflowMenu(colors, provider, visible),
              ]
            : [
                IconButton(
                  tooltip: _isSearching ? 'Close search' : 'Search',
                  icon: Icon(
                    _isSearching ? Icons.close : Icons.search,
                    color: colors.headingColor,
                  ),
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

          _fallBackToAllIfTabInvalid(provider);

          return Column(
            children: [
              if (!_isSearching &&
                  !_isSelecting &&
                  (provider.hasUnreadConversations ||
                      provider.hasFavoriteConversations))
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color:
                            colors.bottomsheerCard1Color ??
                            Colors.grey.shade300,
                        width: 1,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      _tabItem('All', _InboxTab.all, colors),
                      if (provider.hasUnreadConversations)
                        _tabItem('Unread', _InboxTab.unread, colors),
                      if (provider.hasFavoriteConversations)
                        _tabItem('Favorites', _InboxTab.favorites, colors),
                    ],
                  ),
                ),
              Expanded(
                child: visible.isEmpty
                    ? Center(
                        child: customText(
                          title: 'No conversations here',
                          color: colors.subTitleColor,
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: provider.loadConversations,
                        child: ListView.separated(
                          itemCount: visible.length,
                          separatorBuilder: (context, index) =>
                              SizedBox.shrink(),
                          itemBuilder: (context, index) {
                            final conversation = visible[index];
                            final title = conversation.displayTitle(
                              currentUserId,
                            );
                            final avatar = conversation.displayAvatar(
                              currentUserId,
                            );
                            final selected = _selectedIds.contains(
                              conversation.id,
                            );

                            return ListTile(
                              dense: true,
                              tileColor: selected
                                  ? colors.selectedNavTabColor?.withValues(
                                      alpha: 0.12,
                                    )
                                  : null,
                              onLongPress: () =>
                                  _toggleSelection(conversation.id),
                              leading: selected
                                  ? CircleAvatar(
                                      backgroundColor:
                                          colors.selectedNavTabColor,
                                      child: const Icon(
                                        Icons.check,
                                        color: Colors.white,
                                      ),
                                    )
                                  : CircleAvatar(
                                      backgroundColor: colors.chatIconColor
                                          ?.withValues(alpha: 0.15),
                                      backgroundImage:
                                          (avatar != null && avatar.isNotEmpty)
                                          ? NetworkImage(avatar)
                                          : null,
                                      child: (avatar == null || avatar.isEmpty)
                                          ? customText(
                                              title: title.isNotEmpty
                                                  ? title[0].toUpperCase()
                                                  : '?',
                                              color: colors.chatIconColor,
                                              fontWeight: FontWeight.bold,
                                            )
                                          : null,
                                    ),
                              title: Row(
                                children: [
                                  if (conversation.pinned) ...[
                                    Icon(
                                      Icons.push_pin,
                                      size: 13,
                                      color: colors.subTitleColor,
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                  Expanded(
                                    child: customText(
                                      title: title,
                                      fontWeight: FontWeight.w600,
                                      color: colors.headingColor,
                                      maxlines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (conversation.favorite) ...[
                                    const SizedBox(width: 4),
                                    const Icon(
                                      Icons.star,
                                      size: 14,
                                      color: Color(0xFFF5A623),
                                    ),
                                  ],
                                ],
                              ),
                              subtitle: provider.isOtherPartyTyping(conversation.id)
                                  ? customText(
                                      title: 'typing...',
                                      color: const Color(0xFF25D366),
                                      fontWeight: FontWeight.w600,
                                      maxlines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    )
                                  : customText(
                                      title: _previewLabel(conversation),
                                      color: colors.subTitleColor,
                                      maxlines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                              trailing: Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  customText(
                                    title: _timeLabel(
                                      conversation.lastMessageAt,
                                    ),
                                    fontSize: 11,
                                    color: colors.subTitleColor,
                                  ),
                                  const SizedBox(height: 6),
                                  if (conversation.unreadCount > 0)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.chatIconColor,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: customText(
                                        title: '${conversation.unreadCount}',
                                        fontSize: 11,
                                        color: Colors.white,
                                      ),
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
                                      receiverId:
                                          conversation
                                              .otherParticipant(currentUserId)
                                              ?.userId ??
                                          0,
                                      jobId: conversation.jobId,
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
