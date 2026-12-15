import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_metadata.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_starred_message_model.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/chat_avatar.dart';
import 'package:job_circle/src/screen/integrated_chat/integrated_chat_detail_screen.dart';
import 'package:job_circle/src/services/integrated_chat/integrated_chat_api_service.dart';
import 'package:job_circle/src/widgets/custom_network_image.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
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

  // ---- Voice message playback (same single-shared-player pattern as the
  // chat detail screen's in-app audio player). ----
  final AudioPlayer _audioPlayer = AudioPlayer();
  String? _playingMessageId;
  PlayerState _playerState = PlayerState.stopped;
  Duration _playbackPosition = Duration.zero;
  Duration _playbackDuration = Duration.zero;
  final Set<String> _preparingAudioIds = {};
  final Set<String> _downloadingMessageIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<IntegratedChatProvider>().loadStarredMessages();
    });
    _scrollController.addListener(_onScroll);
    _searchController.addListener(_onSearchChanged);

    _audioPlayer.onPlayerStateChanged.listen((state) {
      if (!mounted) return;
      setState(() => _playerState = state);
    });
    _audioPlayer.onPositionChanged.listen((position) {
      if (!mounted) return;
      setState(() => _playbackPosition = position);
    });
    _audioPlayer.onDurationChanged.listen((duration) {
      if (!mounted) return;
      setState(() => _playbackDuration = duration);
    });
    _audioPlayer.onPlayerComplete.listen((_) {
      if (!mounted) return;
      setState(() {
        _playerState = PlayerState.stopped;
        _playbackPosition = Duration.zero;
      });
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _scrollController.dispose();
    _searchController.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  bool _isLocalFile(String path) {
    if (path.startsWith('http://') || path.startsWith('https://')) return false;
    return File(path).existsSync();
  }

  Future<void> _toggleAudioPlayback(ChatMessage message) async {
    final isLoaded = _playingMessageId == message.clientMessageId;
    if (isLoaded && _playerState == PlayerState.playing) {
      await _audioPlayer.pause();
      return;
    }
    if (isLoaded && _playerState == PlayerState.paused) {
      await _audioPlayer.resume();
      return;
    }

    final mediaUrl = message.mediaUrl;
    if (mediaUrl == null) return;

    String? localPath;
    if (_isLocalFile(mediaUrl)) {
      localPath = mediaUrl;
    } else {
      if (_preparingAudioIds.contains(message.clientMessageId)) return;
      setState(() => _preparingAudioIds.add(message.clientMessageId));
      try {
        final dir = await getTemporaryDirectory();
        final savePath = '${dir.path}/voice_${message.clientMessageId}.m4a';
        final cached = File(savePath);
        if (await cached.exists()) {
          localPath = savePath;
        } else {
          final resolvedUrl = IntegratedChatApiService.resolveMediaUrl(
            mediaUrl,
          );
          final file = await IntegratedChatApiService.downloadFile(
            mediaUrl: resolvedUrl,
            savePath: savePath,
          );
          localPath = file.path;
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not play voice message: $e')),
          );
        }
      } finally {
        if (mounted) {
          setState(() => _preparingAudioIds.remove(message.clientMessageId));
        }
      }
    }

    if (localPath == null || !mounted) return;
    setState(() {
      _playingMessageId = message.clientMessageId;
      _playbackPosition = Duration.zero;
      _playbackDuration = Duration(seconds: message.durationSeconds ?? 0);
    });
    await _audioPlayer.play(DeviceFileSource(localPath));
  }

  Future<void> _openAttachment(ChatMessage message) async {
    final mediaUrl = message.mediaUrl;
    if (mediaUrl == null) return;

    if (_isLocalFile(mediaUrl)) {
      await OpenFile.open(mediaUrl);
      return;
    }

    if (_downloadingMessageIds.contains(message.clientMessageId)) return;
    setState(() => _downloadingMessageIds.add(message.clientMessageId));

    try {
      final resolvedUrl = IntegratedChatApiService.resolveMediaUrl(mediaUrl);
      final dir = await getTemporaryDirectory();
      final fileName = message.fileName ?? resolvedUrl.split('/').last;
      final savePath = '${dir.path}/$fileName';
      final file = await IntegratedChatApiService.downloadFile(
        mediaUrl: resolvedUrl,
        savePath: savePath,
      );
      await OpenFile.open(file.path);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not open file: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => _downloadingMessageIds.remove(message.clientMessageId));
      }
    }
  }

  void _openImagePreview(String url) {
    showDialog(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(8),
        child: InteractiveViewer(
          child: Image.network(
            url,
            headers: IntegratedChatApiService.authHeadersForMedia(),
          ),
        ),
      ),
    );
  }

  Future<void> _showContactDetailsSheet(ContactMetadata? contact) async {
    if (contact == null) return;
    final colors = context.appColors;
    await showModalBottomSheet(
      context: context,
      backgroundColor: colors.bottomsheetbgColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 28,
                      backgroundColor: colors.chatIconColor?.withValues(
                        alpha: 0.15,
                      ),
                      child: Text(
                        contact.fullName.isNotEmpty
                            ? contact.fullName[0].toUpperCase()
                            : '?',
                        style: TextStyle(
                          color: colors.chatIconColor,
                          fontSize: 22,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: customText(
                        title: contact.fullName,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: colors.headingColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                for (final phone
                    in contact.phones.isNotEmpty
                        ? contact.phones
                        : [contact.phone])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Icon(
                          Icons.phone,
                          size: 18,
                          color: colors.chatIconColor,
                        ),
                        const SizedBox(width: 10),
                        customText(title: phone, color: colors.headingColor),
                      ],
                    ),
                  ),
                if (contact.email != null && contact.email!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Icon(
                          Icons.email_outlined,
                          size: 18,
                          color: colors.chatIconColor,
                        ),
                        const SizedBox(width: 10),
                        customText(
                          title: contact.email!,
                          color: colors.headingColor,
                        ),
                      ],
                    ),
                  ),
                if (contact.organization != null &&
                    contact.organization!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Icon(
                          Icons.business_outlined,
                          size: 18,
                          color: colors.chatIconColor,
                        ),
                        const SizedBox(width: 10),
                        customText(
                          title: contact.organization!,
                          color: colors.headingColor,
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () async {
                      final saved = await context
                          .read<IntegratedChatProvider>()
                          .saveSharedContactToDevice(contact);
                      if (!sheetContext.mounted) return;
                      Navigator.pop(sheetContext);
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            saved
                                ? 'Saved to phone contacts'
                                : 'Could not save contact',
                          ),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.selectedNavTabColor,
                      foregroundColor: colors.buttonTextColor,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      elevation: 0,
                    ),
                    child: const Text('Save Contact'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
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
          gender: item.peerGender,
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
              final clientMessageId = item.message.clientMessageId;
              return _StarredRow(
                item: item,
                onTap: () => _openInChat(item),
                isAudioLoaded: _playingMessageId == clientMessageId,
                isAudioPlaying:
                    _playingMessageId == clientMessageId &&
                    _playerState == PlayerState.playing,
                isAudioPreparing: _preparingAudioIds.contains(clientMessageId),
                isDownloading: _downloadingMessageIds.contains(
                  clientMessageId,
                ),
                audioPosition: _playingMessageId == clientMessageId
                    ? _playbackPosition
                    : Duration.zero,
                audioDuration: _playingMessageId == clientMessageId
                    ? _playbackDuration
                    : Duration.zero,
                onToggleAudioPlay: () =>
                    _toggleAudioPlayback(item.message),
                onSeekAudio: (position) => _audioPlayer.seek(position),
                onTapImage: _openImagePreview,
                onTapAttachment: () => _openAttachment(item.message),
                onTapContact: () =>
                    _showContactDetailsSheet(item.message.contactMetadata),
              );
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
  final bool isAudioLoaded;
  final bool isAudioPlaying;
  final bool isAudioPreparing;
  final bool isDownloading;
  final Duration audioPosition;
  final Duration audioDuration;
  final VoidCallback onToggleAudioPlay;
  final ValueChanged<Duration> onSeekAudio;
  final ValueChanged<String> onTapImage;
  final VoidCallback onTapAttachment;
  final VoidCallback onTapContact;

  const _StarredRow({
    required this.item,
    required this.onTap,
    required this.isAudioLoaded,
    required this.isAudioPlaying,
    required this.isAudioPreparing,
    required this.isDownloading,
    required this.audioPosition,
    required this.audioDuration,
    required this.onToggleAudioPlay,
    required this.onSeekAudio,
    required this.onTapImage,
    required this.onTapAttachment,
    required this.onTapContact,
  });

  /// Today's messages show the send/receive time; the past week shows
  /// "Yesterday" or the weekday name; anything older keeps the plain date.
  String _dateLabel() {
    final dt = item.message.createdAt.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final that = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(that).inDays;
    if (diff == 0) return DateFormat('h:mm a').format(dt);
    if (diff == 1) return 'Yesterday';
    if (diff <= 6) return DateFormat('EEEE').format(dt);
    return DateFormat('dd MMM yyyy').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final avatarUrl = item.sentByMe ? null : item.senderProfilePic;
    final gender = item.sentByMe ? null : item.senderGender;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ChatAvatar(
                  radius: 14,
                  avatarUrl: avatarUrl,
                  gender: gender,
                  title: item.senderName,
                  color: colors.chatAccentColor,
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
              // mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _StarredBubblePreview(
                  message: item.message,
                  isMe: item.sentByMe,
                  isAudioLoaded: isAudioLoaded,
                  isAudioPlaying: isAudioPlaying,
                  isAudioPreparing: isAudioPreparing,
                  isDownloading: isDownloading,
                  audioPosition: audioPosition,
                  audioDuration: audioDuration,
                  onToggleAudioPlay: onToggleAudioPlay,
                  onSeekAudio: onSeekAudio,
                  onTapImage: onTapImage,
                  onTapAttachment: onTapAttachment,
                  onTapContact: onTapContact,
                ),
                // const SizedBox(width: 8),
                /* CircleAvatar(
                  radius: 15,
                  backgroundColor: colors.bottomsheerCard1Color,
                  child: Icon(
                    Icons.shortcut,
                    size: 16,
                    color: colors.chatAccentColor,
                  ),
                ), */
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Message-bubble preview used on the Starred screen — a sent bubble uses
/// the appbar/theme surface color here instead of the chat detail screen's
/// own green sent-bubble color, since this screen has no wallpaper backdrop
/// for that green to sit against. Audio plays in place, image/document
/// previews open in place, and a contact preview opens its details sheet —
/// tapping anywhere else in the row (avatar, name, text bubble) still jumps
/// to the real conversation, same as before.
class _StarredBubblePreview extends StatelessWidget {
  final ChatMessage message;
  final bool isMe;
  final bool isAudioLoaded;
  final bool isAudioPlaying;
  final bool isAudioPreparing;
  final bool isDownloading;
  final Duration audioPosition;
  final Duration audioDuration;
  final VoidCallback onToggleAudioPlay;
  final ValueChanged<Duration> onSeekAudio;
  final ValueChanged<String> onTapImage;
  final VoidCallback onTapAttachment;
  final VoidCallback onTapContact;

  const _StarredBubblePreview({
    required this.message,
    required this.isMe,
    required this.isAudioLoaded,
    required this.isAudioPlaying,
    required this.isAudioPreparing,
    required this.isDownloading,
    required this.audioPosition,
    required this.audioDuration,
    required this.onToggleAudioPlay,
    required this.onSeekAudio,
    required this.onTapImage,
    required this.onTapAttachment,
    required this.onTapContact,
  });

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

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.toString().padLeft(2, '0');
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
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
      content = GestureDetector(
        onTap: resolvedUrl != null ? () => onTapImage(resolvedUrl) : null,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: resolvedUrl != null
              ? RetryableChatImage(url: resolvedUrl, width: 140)
              : const SizedBox(width: 140, height: 90),
        ),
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
      content = GestureDetector(
        onTap: onTapContact,
        child: Row(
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
        ),
      );
    } else if (message.messageType == MessageType.text) {
      content = customText(
        title: message.content ?? '',
        color: textColor,
        fontSize: 13,
        maxlines: 3,
        overflow: TextOverflow.ellipsis,
      );
    } else if (message.messageType == MessageType.audio) {
      final total = audioDuration > Duration.zero
          ? audioDuration
          : Duration(seconds: message.durationSeconds ?? 0);
      final sliderMax = total.inMilliseconds > 0
          ? total.inMilliseconds.toDouble()
          : 1.0;
      final sliderValue = isAudioLoaded
          ? audioPosition.inMilliseconds.clamp(0, sliderMax.toInt()).toDouble()
          : 0.0;
      content = SizedBox(
        width: 180,
        child: Row(
          children: [
            isAudioPreparing
                ? Padding(
                    padding: const EdgeInsets.all(6),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: textColor,
                      ),
                    ),
                  )
                : IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(),
                    icon: Icon(
                      isAudioPlaying
                          ? Icons.pause_circle_filled_rounded
                          : Icons.play_circle_fill_rounded,
                      size: 30,
                      color: textColor,
                    ),
                    onPressed: onToggleAudioPlay,
                  ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 2,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 4,
                      ),
                      overlayShape: SliderComponentShape.noOverlay,
                    ),
                    child: Slider(
                      value: sliderValue,
                      max: sliderMax,
                      activeColor: textColor,
                      inactiveColor: textColor.withValues(alpha: 0.3),
                      onChanged: isAudioLoaded
                          ? (value) => onSeekAudio(
                              Duration(milliseconds: value.toInt()),
                            )
                          : null,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: customText(
                      title: _formatDuration(
                        isAudioLoaded ? audioPosition : total,
                      ),
                      fontSize: 9,
                      color: textColor.withValues(alpha: 0.8),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    } else {
      content = GestureDetector(
        onTap: onTapAttachment,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            isDownloading
                ? Padding(
                    padding: const EdgeInsets.all(2),
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: textColor,
                      ),
                    ),
                  )
                : Icon(_fileIcon(), size: 18, color: textColor),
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
        ),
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
            // mainAxisSize: MainAxisSize.min,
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
