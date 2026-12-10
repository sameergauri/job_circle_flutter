import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_starred_message_model.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/integrated_chat_detail_screen.dart';
import 'package:job_circle/src/services/integrated_chat/integrated_chat_api_service.dart';
import 'package:job_circle/src/widgets/custom_network_image.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

/// Every message the user has starred, across every conversation —
/// searchable, paginated, with a per-row jump straight back to that message
/// in its own chat thread. Opened from the chat inbox's 3-dot menu.
class StarredMessagesScreen extends StatefulWidget {
  const StarredMessagesScreen({super.key});

  @override
  State<StarredMessagesScreen> createState() => _StarredMessagesScreenState();
}

class _StarredMessagesScreenState extends State<StarredMessagesScreen> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  bool _isSearching = false;
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<IntegratedChatProvider>().loadStarredMessages();
    });
    _scrollController.addListener(_onScroll);
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final nearBottom =
        _scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200;
    if (nearBottom) {
      context.read<IntegratedChatProvider>().loadMoreStarredMessages();
    }
  }

  void _onSearchChanged() {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 400), () {
      context.read<IntegratedChatProvider>().loadStarredMessages(
        query: _searchController.text,
      );
    });
  }

  void _toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) {
        _searchController.clear();
        context.read<IntegratedChatProvider>().loadStarredMessages(query: '');
      }
    });
  }

  Future<void> _confirmUnstarAll() async {
    final colors = context.appColors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.bottomsheetbgColor,
        title: customText(
          title: 'Unstar all messages?',
          color: colors.headingColor,
        ),
        content: customText(
          title: 'This will remove every starred message from this list.',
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
              title: 'Unstar all',
              color: Colors.redAccent,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await context.read<IntegratedChatProvider>().unstarAllMessages();
  }

  void _openInChat(StarredMessageItem item) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => IntegratedChatDetailScreen(
          conversationId: item.message.conversationId,
          title: item.conversationTitle,
          receiverId: item.peerUserId ?? 0,
          avatarUrl: item.peerProfilePic,
          jumpToMessage: item.message,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final provider = context.watch<IntegratedChatProvider>();
    final hasItems = provider.starredMessages.isNotEmpty;

    return Scaffold(
      backgroundColor: colors.bgColor,
      appBar: AppBar(
        backgroundColor: colors.appbarColor,
        elevation: 0,
        iconTheme: IconThemeData(color: colors.headingColor),
        titleSpacing: _isSearching ? 0 : null,
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                style: TextStyle(color: colors.headingColor),
                decoration: InputDecoration(
                  hintText: 'Search starred messages',
                  hintStyle: TextStyle(color: colors.subTitleColor),
                  border: InputBorder.none,
                ),
              )
            : customText(
                title: 'Starred',
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: colors.headingColor,
              ),
        actions: [
          if (hasItems || _isSearching)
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
          if (hasItems && !_isSearching)
            PopupMenuButton<String>(
              tooltip: 'More options',
              icon: Icon(Icons.more_vert, color: colors.headingColor),
              color: colors.bottomsheetbgColor,
              elevation: 4,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              onSelected: (_) => _confirmUnstarAll(),
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'unstar_all',
                  child: customText(
                    title: 'Unstar all',
                    color: colors.headingColor,
                  ),
                ),
              ],
            ),
        ],
      ),
      body: Builder(
        builder: (context) {
          if (provider.isLoadingStarred && provider.starredMessages.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (provider.starredMessages.isEmpty) {
            return _buildEmptyState(colors);
          }
          return ListView.separated(
            controller: _scrollController,
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount:
                provider.starredMessages.length +
                (provider.hasMoreStarred ? 1 : 0),
            separatorBuilder: (context, index) =>
                Divider(height: 1, color: colors.bottomsheerCard1Color),
            itemBuilder: (context, index) {
              if (index >= provider.starredMessages.length) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final item = provider.starredMessages[index];
              return _StarredRow(item: item, onTap: () => _openInChat(item));
            },
          );
        },
      ),
    );
  }

  Widget _buildEmptyState(AppColors colors) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: colors.chatAccentColor ?? Colors.green,
                  width: 2,
                ),
              ),
              child: Icon(
                Icons.star_outline,
                size: 40,
                color: colors.chatAccentColor,
              ),
            ),
            const SizedBox(height: 20),
            customText(
              title:
                  'Touch and hold any message or channel update to star it, so you can easily find it later.',
              color: colors.subTitleColor,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _StarredRow extends StatelessWidget {
  final StarredMessageItem item;
  final VoidCallback onTap;

  const _StarredRow({required this.item, required this.onTap});

  String _dateLabel() =>
      DateFormat('dd/MM/yy').format(item.message.createdAt.toLocal());

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final avatarUrl = item.sentByMe ? null : item.senderProfilePic;
    final initials = item.senderName.isNotEmpty
        ? item.senderName[0].toUpperCase()
        : '?';

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: colors.chatAccentColor?.withValues(
                    alpha: 0.15,
                  ),
                  backgroundImage: (avatarUrl != null && avatarUrl.isNotEmpty)
                      ? NetworkImage(avatarUrl)
                      : null,
                  child: (avatarUrl == null || avatarUrl.isEmpty)
                      ? customText(
                          title: initials,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: colors.chatAccentColor,
                        )
                      : null,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: customText(
                    title: item.headerText,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.headingColor,
                    maxlines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 6),
                customText(
                  title: _dateLabel(),
                  fontSize: 11,
                  color: colors.subTitleColor,
                ),
                Icon(
                  Icons.chevron_right,
                  size: 16,
                  color: colors.subTitleColor,
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: _StarredBubblePreview(
                    message: item.message,
                    isMe: item.sentByMe,
                  ),
                ),
                const SizedBox(width: 8),
                CircleAvatar(
                  radius: 15,
                  backgroundColor: colors.bottomsheerCard1Color,
                  child: Icon(
                    Icons.shortcut,
                    size: 16,
                    color: colors.chatAccentColor,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Read-only message-bubble preview used on the Starred screen — a sent
/// bubble uses the appbar/theme surface color here instead of the chat
/// detail screen's own green sent-bubble color, since this screen has no
/// wallpaper backdrop for that green to sit against. Doesn't support any
/// interaction of its own (tapping the whole row jumps to the real
/// conversation instead, where every normal action is still available).
class _StarredBubblePreview extends StatelessWidget {
  final ChatMessage message;
  final bool isMe;

  const _StarredBubblePreview({required this.message, required this.isMe});

  Color _bubbleColor(AppColors colors) => isMe
      ? (colors.appbarColor ?? Colors.grey.shade200)
      : (colors.bottomsheerCard1Color ?? Colors.grey.shade200);

  Color _textColorFor(Color bubbleColor) => bubbleColor.computeLuminance() > 0.5
      ? const Color(0xFF111B21)
      : Colors.white;

  IconData _fileIcon() {
    switch (message.messageType) {
      case MessageType.video:
        return Icons.videocam_rounded;
      case MessageType.audio:
        return Icons.audiotrack_rounded;
      case MessageType.apk:
        return Icons.android_rounded;
      case MessageType.document:
      default:
        return Icons.insert_drive_file_rounded;
    }
  }

  String _timeLabel() =>
      DateFormat('h:mm a').format(message.createdAt.toLocal()).toLowerCase();

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final bubbleColor = _bubbleColor(colors);
    final textColor = _textColorFor(bubbleColor);

    Widget content;
    if (message.isDeleted) {
      content = customText(
        title: 'This message was deleted',
        fontSize: 12,
        color: textColor.withValues(alpha: 0.75),
        fontStyle: FontStyle.italic,
      );
    } else if (message.messageType == MessageType.image) {
      final url = message.mediaUrl;
      final resolvedUrl = (url != null && url.isNotEmpty)
          ? IntegratedChatApiService.resolveMediaUrl(url)
          : null;
      content = ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: resolvedUrl != null
            ? RetryableChatImage(url: resolvedUrl, width: 140)
            : const SizedBox(width: 140, height: 90),
      );
    } else if (message.messageType == MessageType.location) {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.location_on, size: 16, color: textColor),
          const SizedBox(width: 6),
          Flexible(
            child: customText(
              title: message.locationMetadata?.placeName ?? 'Location',
              color: textColor,
              fontSize: 13,
              maxlines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    } else if (message.messageType == MessageType.contact) {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.person, size: 16, color: textColor),
          const SizedBox(width: 6),
          Flexible(
            child: customText(
              title: message.contactMetadata?.fullName ?? 'Contact',
              color: textColor,
              fontSize: 13,
              maxlines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    } else if (message.messageType == MessageType.text) {
      content = customText(
        title: message.content ?? '',
        color: textColor,
        fontSize: 13,
        maxlines: 3,
        overflow: TextOverflow.ellipsis,
      );
    } else {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_fileIcon(), size: 18, color: textColor),
          const SizedBox(width: 6),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                customText(
                  title: message.fileName ?? message.messageType.apiValue,
                  color: textColor,
                  fontSize: 12,
                  maxlines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (message.fileSizeBytes != null)
                  customText(
                    title: _formatSize(message.fileSizeBytes!),
                    color: textColor.withValues(alpha: 0.7),
                    fontSize: 10,
                  ),
              ],
            ),
          ),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bubbleColor,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          content,
          const SizedBox(height: 4),
          Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Icon(
                Icons.star,
                size: 9,
                color: textColor.withValues(alpha: 0.8),
              ),
              const SizedBox(width: 3),
              customText(
                title: _timeLabel(),
                fontSize: 9,
                color: textColor.withValues(alpha: 0.7),
              ),
              if (isMe) ...[
                const SizedBox(width: 3),
                Icon(
                  message.status == MessageStatus.sent
                      ? Icons.check
                      : Icons.done_all,
                  size: 11,
                  color: message.status == MessageStatus.read
                      ? const Color(0xFF53BDEB)
                      : textColor.withValues(alpha: 0.7),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
