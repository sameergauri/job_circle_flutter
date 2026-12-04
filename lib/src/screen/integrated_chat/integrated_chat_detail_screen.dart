import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_presence_model.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/services/integrated_chat/integrated_chat_api_service.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';

class IntegratedChatDetailScreen extends StatefulWidget {
  final int conversationId;
  final String title;
  final String? avatarUrl;
  final int receiverId;
  final int? jobId;

  const IntegratedChatDetailScreen({
    super.key,
    required this.conversationId,
    required this.title,
    required this.receiverId,
    this.avatarUrl,
    this.jobId,
  });

  @override
  State<IntegratedChatDetailScreen> createState() =>
      _IntegratedChatDetailScreenState();
}

class _IntegratedChatDetailScreenState
    extends State<IntegratedChatDetailScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final Set<String> _downloadingMessageIds = {};
  Timer? _typingStopTimer;
  Timer? _typingPingTimer;
  bool _typingSent = false;
  bool _showEmojiPicker = false;
  bool _hasText = false;
  late final IntegratedChatProvider _provider;

  // ---- Voice recording (WhatsApp-style press/slide-to-cancel/lock) ----
  final AudioRecorder _audioRecorder = AudioRecorder();
  bool _isRecording = false;
  bool _isLocked = false;
  Duration _recordDuration = Duration.zero;
  Timer? _recordTicker;
  double _dragDx = 0;
  double _dragDy = 0;
  static const double _cancelDragThreshold = -90;
  static const double _lockDragThreshold = -70;

  // ---- Voice message playback (WhatsApp-style in-chat player) ----
  // A single shared player: only one voice message plays at a time, and
  // starting another one naturally stops whichever was playing.
  final AudioPlayer _audioPlayer = AudioPlayer();
  String? _playingMessageId; // clientMessageId this player is loaded with
  PlayerState _playerState = PlayerState.stopped;
  Duration _playbackPosition = Duration.zero;
  Duration _playbackDuration = Duration.zero;
  final Set<String> _preparingAudioIds = {};

  @override
  void initState() {
    super.initState();
    // Was previously assigned in didChangeDependencies(), which Flutter
    // can call more than once on the same State (observed with Android's
    // predictive back gesture on the hardware back button, which doesn't
    // happen with a plain Navigator.pop() from the AppBar) — a second call
    // threw on this being `late final` and already set. initState() is
    // guaranteed to run exactly once, so it can't double-assign.
    _provider = context.read<IntegratedChatProvider>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<IntegratedChatProvider>().openConversation(
        widget.conversationId,
        partnerId: widget.receiverId,
      );
    });
    _controller.addListener(_onTextChanged);
    _scrollController.addListener(_onScroll);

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

  void _onTextChanged() {
    final hasText = _controller.text.trim().isNotEmpty;
    if (hasText != _hasText) {
      setState(() => _hasText = hasText);
    }
    if (hasText) {
      if (!_typingSent) {
        _typingSent = true;
        _provider.sendTyping(
          conversationId: widget.conversationId,
          isTyping: true,
        );
        // Keep re-asserting "typing" every 2s for as long as the user keeps
        // typing, instead of a single ping at the start of the burst — a
        // long message shouldn't make the indicator time out on the other
        // end partway through.
        _typingPingTimer ??= Timer.periodic(const Duration(seconds: 2), (_) {
          _provider.sendTyping(
            conversationId: widget.conversationId,
            isTyping: true,
          );
        });
      }
    }
    _typingStopTimer?.cancel();
    _typingStopTimer = Timer(const Duration(milliseconds: 2500), () {
      if (!mounted) return;
      _stopTyping();
    });
  }

  void _stopTyping() {
    _typingSent = false;
    _typingPingTimer?.cancel();
    _typingPingTimer = null;
    _provider.sendTyping(conversationId: widget.conversationId, isTyping: false);
  }

  void _onScroll() {
    // Reversed list: scrolling toward maxScrollExtent means the user is
    // approaching the (visually top, chronologically oldest) end.
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 200) {
      _provider.loadMoreMessages(widget.conversationId);
    }
  }

  @override
  void dispose() {
    _typingStopTimer?.cancel();
    _typingPingTimer?.cancel();
    _recordTicker?.cancel();
    if (_isRecording) _audioRecorder.cancel();
    _audioRecorder.dispose();
    _audioPlayer.dispose();
    _controller.dispose();
    _scrollController.dispose();
    _provider.closeConversation(widget.conversationId, partnerId: widget.receiverId);
    super.dispose();
  }

  Future<void> _startRecording() async {
    if (_isRecording) return;
    final hasPermission = await _audioRecorder.hasPermission();
    if (!hasPermission) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Microphone permission is needed to record voice messages.',
            ),
          ),
        );
      }
      return;
    }

    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _audioRecorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc, numChannels: 1),
      path: path,
    );
    if (!mounted) return;

    _recordTicker?.cancel();
    _recordTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _recordDuration += const Duration(seconds: 1));
    });
    setState(() {
      _isRecording = true;
      _isLocked = false;
      _recordDuration = Duration.zero;
      _dragDx = 0;
      _dragDy = 0;
    });
  }

  void _updateRecordDrag(Offset offset) {
    if (!_isRecording || _isLocked) return;
    setState(() {
      _dragDx = offset.dx;
      _dragDy = offset.dy;
    });
    if (_dragDx < _cancelDragThreshold) {
      _finishRecording(send: false);
    } else if (_dragDy < _lockDragThreshold) {
      setState(() => _isLocked = true);
    }
  }

  void _endRecordGesture() {
    if (!_isRecording || _isLocked) return;
    // Released without crossing the cancel or lock thresholds — a short
    // press-and-release sends immediately, same as WhatsApp.
    _finishRecording(send: true);
  }

  Future<void> _finishRecording({required bool send}) async {
    if (!_isRecording) return;
    _recordTicker?.cancel();
    _recordTicker = null;
    final duration = _recordDuration;
    final path = await _audioRecorder.stop();
    if (mounted) {
      setState(() {
        _isRecording = false;
        _isLocked = false;
        _dragDx = 0;
        _dragDy = 0;
      });
    }

    // A near-zero-length recording is almost always an accidental tap, not
    // an intentional voice message — discard it like WhatsApp does.
    if (!send || path == null || duration.inSeconds < 1) {
      if (path != null) {
        final file = File(path);
        if (await file.exists()) await file.delete();
      }
      return;
    }

    await _provider.sendAttachment(
      conversationId: widget.conversationId,
      receiverId: widget.receiverId,
      file: File(path),
      fileName: 'voice_${DateTime.now().millisecondsSinceEpoch}.m4a',
      messageType: MessageType.audio,
      durationSeconds: duration.inSeconds,
    );
  }

  String _formatRecordDuration(Duration d) {
    final minutes = d.inMinutes.toString().padLeft(2, '0');
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  void _send() {
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    _provider.sendTextMessage(
      conversationId: widget.conversationId,
      text: text,
      receiverId: widget.receiverId,
    );
    _controller.clear();
    _typingStopTimer?.cancel();
    _stopTyping();
  }

  void _toggleEmojiPicker() {
    setState(() => _showEmojiPicker = !_showEmojiPicker);
    if (_showEmojiPicker) FocusScope.of(context).unfocus();
  }

  void _insertEmoji(Category? category, Emoji emoji) {
    final text = _controller.text;
    final selection = _controller.selection;
    final cursor = selection.start >= 0 ? selection.start : text.length;
    final newText = text.replaceRange(cursor, selection.end >= 0 ? selection.end : cursor, emoji.emoji);
    _controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: cursor + emoji.emoji.length),
    );
  }

  String? _presenceLabel(ChatPresence? presence) {
    if (presence == null) return null;
    if (presence.online) return 'Online';
    final seen = presence.lastSeenAt;
    if (seen == null) return null;
    return 'Last seen ${_dayLabel(seen) == 'Today' ? _timeLabel(seen) : '${_dayLabel(seen)} ${_timeLabel(seen)}'}';
  }

  Future<void> _pickAndSend(MessageType type) async {
    final FileType pickerType = switch (type) {
      MessageType.image => FileType.image,
      MessageType.video => FileType.video,
      MessageType.audio => FileType.audio,
      MessageType.apk => FileType.custom,
      _ => FileType.custom,
    };
    final List<String>? allowedExtensions = switch (type) {
      MessageType.apk => const ['apk'],
      MessageType.document => const [
        'pdf',
        'doc',
        'docx',
        'xls',
        'xlsx',
        'csv',
        'txt',
        'zip',
        'ppt',
        'pptx',
      ],
      _ => null,
    };

    final files = await FilePicker.pickFiles(
      type: pickerType,
      allowedExtensions: allowedExtensions,
    );
    if (files.isEmpty || files.first.path == null) return;
    if (!mounted) return;

    final picked = files.first;
    await _provider.sendAttachment(
      conversationId: widget.conversationId,
      receiverId: widget.receiverId,
      file: File(picked.path!),
      fileName: picked.name,
      messageType: type,
    );
  }

  void _openAttachmentPicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final colors = context.appColors;
        Widget option(IconData icon, String label, MessageType type) {
          return InkWell(
            onTap: () {
              Navigator.pop(sheetContext);
              _pickAndSend(type);
            },
            borderRadius: BorderRadius.circular(14),
            child: Container(
              width: 72,
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: colors.chatIconColor?.withValues(
                      alpha: 0.15,
                    ),
                    child: Icon(icon, color: colors.chatIconColor),
                  ),
                  const SizedBox(height: 6),
                  customText(
                    title: label,
                    fontSize: 11,
                    color: colors.headingColor,
                  ),
                ],
              ),
            ),
          );
        }

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.bottomsheetbgColor,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(20),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Wrap(
              alignment: WrapAlignment.spaceEvenly,
              children: [
                option(Icons.image_rounded, 'Photo', MessageType.image),
                option(Icons.videocam_rounded, 'Video', MessageType.video),
                option(Icons.mic_rounded, 'Audio', MessageType.audio),
                option(
                  Icons.insert_drive_file_rounded,
                  'Document',
                  MessageType.document,
                ),
                option(Icons.android_rounded, 'APK', MessageType.apk),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Distinguishes a still-uploading optimistic message (mediaUrl is a real
  /// path on THIS device) from a server-issued mediaUrl. Can't just check
  /// for an "http" prefix — the backend sometimes returns a path relative
  /// to its own host (e.g. "/api/v1/chat/files/1/xyz.jpg"), which also
  /// doesn't start with "http" but is just as much a remote value. Whether
  /// the string is actually a file sitting on this device right now is the
  /// one check that can't misclassify either case.
  bool _isLocalFile(String path) {
    if (path.startsWith('http://') || path.startsWith('https://')) return false;
    return File(path).existsSync();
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

  /// Play/pause a voice message in-app, WhatsApp style — never hands audio
  /// off to another app. `audioplayers`'s native players can't attach the
  /// Authorization header this backend's files need (no headers param on
  /// UrlSource), so a remote voice note is downloaded once via the already
  /// authenticated [IntegratedChatApiService.downloadFile] (same as other
  /// attachments) and cached locally, then played from that local file.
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

  String _dayLabel(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final that = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(that).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
  }

  String _timeLabel(DateTime dt) {
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$hour:$minute ${dt.hour >= 12 ? 'PM' : 'AM'}';
  }

  Widget _buildRecordingInfo(AppColors colors) {
    final cancelProgress = (-_dragDx / _cancelDragThreshold.abs()).clamp(
      0.0,
      1.0,
    );
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          margin: const EdgeInsets.only(right: 8),
          decoration: const BoxDecoration(
            color: Colors.redAccent,
            shape: BoxShape.circle,
          ),
        ),
        customText(
          title: _formatRecordDuration(_recordDuration),
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: colors.headingColor,
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Opacity(
            opacity: 1 - cancelProgress,
            child: Transform.translate(
              offset: Offset(-cancelProgress * 30, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.chevron_left_rounded,
                    size: 18,
                    color: colors.subTitleColor,
                  ),
                  customText(
                    title: 'Slide to cancel',
                    fontSize: 12,
                    color: colors.subTitleColor,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLockHint(AppColors colors) {
    final lockProgress = (-_dragDy / _lockDragThreshold.abs()).clamp(
      0.0,
      1.0,
    );
    return Positioned(
      right: 10,
      bottom: 52 + lockProgress * 34,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: colors.bottomsheerCard1Color,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.keyboard_arrow_up_rounded,
              size: 16,
              color: colors.subTitleColor,
            ),
            Icon(
              Icons.lock_outline_rounded,
              size: 16,
              color: colors.chatIconColor,
            ),
          ],
        ),
      ),
    );
  }

  /// This stays the exact same GestureDetector across the whole press →
  /// drag → release sequence (only its decoration/icon color changes) so
  /// the live long-press gesture never gets torn down mid-recording. Once
  /// locked, the gesture is irrelevant (recording now continues on its own)
  /// so swapping to separate delete/send buttons at that point is safe.
  Widget _buildTrailingSlot(AppColors colors) {
    if (_isLocked) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
            onPressed: () => _finishRecording(send: false),
          ),
          IconButton(
            icon: Icon(Icons.send_rounded, color: colors.chatIconColor),
            onPressed: () => _finishRecording(send: true),
          ),
        ],
      );
    }
    if (_hasText) {
      return IconButton(
        icon: Icon(Icons.send_rounded, color: colors.chatIconColor),
        onPressed: _send,
      );
    }
    return GestureDetector(
      onLongPressStart: (_) => _startRecording(),
      onLongPressMoveUpdate: (details) =>
          _updateRecordDrag(details.localOffsetFromOrigin),
      onLongPressEnd: (_) => _endRecordGesture(),
      onLongPressCancel: _endRecordGesture,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: _isRecording
            ? BoxDecoration(
                color: Colors.redAccent.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              )
            : null,
        child: Icon(
          Icons.mic_rounded,
          color: _isRecording ? Colors.redAccent : colors.chatIconColor,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Scaffold(
      backgroundColor: colors.bgColor,
      appBar: AppBar(
        backgroundColor: colors.appbarColor,
        elevation: 0,
        iconTheme: IconThemeData(color: colors.headingColor),
        titleSpacing: 0,
        title: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: colors.chatIconColor?.withValues(alpha: 0.15),
              backgroundImage:
                  (widget.avatarUrl != null && widget.avatarUrl!.isNotEmpty)
                  ? NetworkImage(widget.avatarUrl!)
                  : null,
              child: (widget.avatarUrl == null || widget.avatarUrl!.isEmpty)
                  ? customText(
                      title: widget.title.isNotEmpty
                          ? widget.title[0].toUpperCase()
                          : '?',
                      color: colors.chatIconColor,
                      fontWeight: FontWeight.bold,
                    )
                  : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Consumer<IntegratedChatProvider>(
                builder: (context, provider, _) {
                  final typing = provider.isOtherPartyTyping(
                    widget.conversationId,
                  );
                  final presenceLabel = _presenceLabel(
                    provider.presenceFor(widget.receiverId),
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      customText(
                        title: widget.title,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: colors.headingColor,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (typing)
                        customText(
                          title: 'typing...',
                          fontSize: 11,
                          color: colors.chatIconColor,
                        )
                      else if (presenceLabel != null)
                        customText(
                          title: presenceLabel,
                          fontSize: 11,
                          color: colors.subTitleColor,
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: Consumer<IntegratedChatProvider>(
              builder: (context, provider, _) {
                final messages = provider.messagesFor(widget.conversationId);
                if (messages.isEmpty &&
                    provider.isLoadingMessages(widget.conversationId)) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (messages.isEmpty) {
                  return Center(
                    child: customText(
                      title: 'Say hello 👋',
                      color: colors.subTitleColor,
                    ),
                  );
                }

                final reversed = messages.reversed.toList();
                return ListView.builder(
                  controller: _scrollController,
                  reverse: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  itemCount: reversed.length,
                  itemBuilder: (context, index) {
                    final message = reversed[index];
                    final isMe = message.senderId == provider.currentUserId;

                    final isNewDay =
                        index == reversed.length - 1 ||
                        _dayLabel(reversed[index + 1].createdAt) !=
                            _dayLabel(message.createdAt);

                    return Column(
                      children: [
                        _MessageBubble(
                          message: message,
                          isMe: isMe,
                          isDownloading: _downloadingMessageIds.contains(
                            message.clientMessageId,
                          ),
                          onTapAttachment: () => _openAttachment(message),
                          onTapImage: (url) => _openImagePreview(url),
                          onRetry: () => _provider.retrySend(
                            conversationId: widget.conversationId,
                            clientMessageId: message.clientMessageId,
                            receiverId: widget.receiverId,
                          ),
                          timeLabel: _timeLabel(message.createdAt),
                          isAudioLoaded:
                              _playingMessageId == message.clientMessageId,
                          isAudioPlaying:
                              _playingMessageId == message.clientMessageId &&
                              _playerState == PlayerState.playing,
                          isAudioPreparing: _preparingAudioIds.contains(
                            message.clientMessageId,
                          ),
                          audioPosition:
                              _playingMessageId == message.clientMessageId
                              ? _playbackPosition
                              : Duration.zero,
                          audioDuration:
                              _playingMessageId == message.clientMessageId &&
                                  _playbackDuration > Duration.zero
                              ? _playbackDuration
                              : Duration(seconds: message.durationSeconds ?? 0),
                          onToggleAudioPlay: () =>
                              _toggleAudioPlayback(message),
                          onSeekAudio: (position) =>
                              _audioPlayer.seek(position),
                        ),
                        if (isNewDay)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: colors.bottomsheerCard1Color,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: customText(
                                title: _dayLabel(message.createdAt),
                                fontSize: 11,
                                color: colors.subTitleColor,
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              color: colors.appbarColor,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        if (!_isRecording)
                          IconButton(
                            icon: Icon(
                              _showEmojiPicker
                                  ? Icons.keyboard_rounded
                                  : Icons.emoji_emotions_outlined,
                              color: colors.chatIconColor,
                            ),
                            onPressed: _toggleEmojiPicker,
                          )
                        else
                          const SizedBox.shrink(),
                        if (!_isRecording)
                          IconButton(
                            icon: Icon(
                              Icons.attach_file_rounded,
                              color: colors.chatIconColor,
                            ),
                            onPressed: _openAttachmentPicker,
                          )
                        else
                          const SizedBox.shrink(),
                        Expanded(
                          child: _isRecording
                              ? _buildRecordingInfo(colors)
                              : TextField(
                                  controller: _controller,
                                  minLines: 1,
                                  maxLines: 5,
                                  onTap: () {
                                    if (_showEmojiPicker) {
                                      setState(() => _showEmojiPicker = false);
                                    }
                                  },
                                  decoration: InputDecoration(
                                    hintText: 'Type a message...',
                                    filled: true,
                                    fillColor: colors.bottomsheerCard1Color,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(24),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                        ),
                        const SizedBox(width: 6),
                        _buildTrailingSlot(colors),
                      ],
                    ),
                  ),
                  if (_isRecording && !_isLocked) _buildLockHint(colors),
                ],
              ),
            ),
          ),
          Offstage(
            offstage: !_showEmojiPicker,
            child: SizedBox(
              height: 280,
              child: EmojiPicker(
                onEmojiSelected: _insertEmoji,
                config: Config(
                  emojiViewConfig: EmojiViewConfig(
                    backgroundColor: colors.bgColor ?? Colors.transparent,
                  ),
                  categoryViewConfig: CategoryViewConfig(
                    backgroundColor: colors.appbarColor ?? Colors.transparent,
                    indicatorColor: colors.chatIconColor ?? Colors.indigo,
                    iconColor: colors.subTitleColor ?? Colors.grey,
                    iconColorSelected: colors.chatIconColor ?? Colors.indigo,
                  ),
                  bottomActionBarConfig: BottomActionBarConfig(
                    backgroundColor: colors.appbarColor ?? Colors.transparent,
                    buttonColor: colors.chatIconColor ?? Colors.indigo,
                  ),
                  searchViewConfig: SearchViewConfig(
                    backgroundColor: colors.appbarColor ?? Colors.transparent,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final ChatMessage message;
  final bool isMe;
  final bool isDownloading;
  final VoidCallback onTapAttachment;
  final ValueChanged<String> onTapImage;
  final VoidCallback onRetry;
  final String timeLabel;
  final bool isAudioLoaded;
  final bool isAudioPlaying;
  final bool isAudioPreparing;
  final Duration audioPosition;
  final Duration audioDuration;
  final VoidCallback onToggleAudioPlay;
  final ValueChanged<Duration> onSeekAudio;

  const _MessageBubble({
    required this.message,
    required this.isMe,
    required this.isDownloading,
    required this.onTapAttachment,
    required this.onTapImage,
    required this.onRetry,
    required this.timeLabel,
    required this.isAudioLoaded,
    required this.isAudioPlaying,
    required this.isAudioPreparing,
    required this.audioPosition,
    required this.audioDuration,
    required this.onToggleAudioPlay,
    required this.onSeekAudio,
  });

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.toString().padLeft(2, '0');
    final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Color _bubbleColor(AppColors colors) =>
      isMe ? (colors.chatIconColor ?? Colors.indigo) : (colors.bottomsheerCard1Color ?? Colors.grey.shade200);

  Color _textColor() => isMe ? Colors.white : Colors.black87;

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

  Widget _statusIcon() {
    switch (message.status) {
      case MessageStatus.sending:
        return const SizedBox(
          width: 10,
          height: 10,
          child: CircularProgressIndicator(strokeWidth: 1.5, color: Colors.white70),
        );
      case MessageStatus.sent:
        return const Icon(Icons.check, size: 14, color: Colors.white70);
      case MessageStatus.delivered:
        return const Icon(Icons.done_all, size: 14, color: Colors.white70);
      case MessageStatus.read:
        return const Icon(Icons.done_all, size: 14, color: Colors.lightBlueAccent);
      case MessageStatus.failed:
        return GestureDetector(
          onTap: onRetry,
          child: const Icon(Icons.error_outline, size: 14, color: Colors.redAccent),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    Widget content;
    if (message.messageType == MessageType.image) {
      final url = message.mediaUrl;
      // Not just an "http" prefix check: the backend sometimes returns a
      // mediaUrl relative to its own host (e.g. "/api/v1/chat/files/1/x.jpg"),
      // which also fails that check but is just as much a remote value as
      // an absolute one — whether it's an actual file on this device is
      // the only thing that reliably tells "still uploading" apart from
      // "server URL".
      final isLocal = url != null &&
          !url.startsWith('http://') &&
          !url.startsWith('https://') &&
          File(url).existsSync();
      final resolvedUrl = (url != null && !isLocal)
          ? IntegratedChatApiService.resolveMediaUrl(url)
          : null;
      content = GestureDetector(
        onTap: resolvedUrl != null ? () => onTapImage(resolvedUrl) : null,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: url == null
              ? const SizedBox(
                  width: 160,
                  height: 160,
                  child: Center(child: CircularProgressIndicator()),
                )
              : isLocal
              ? Image.file(File(url), width: 200, fit: BoxFit.cover)
              : Image.network(
                  resolvedUrl!,
                  width: 200,
                  fit: BoxFit.cover,
                  headers: IntegratedChatApiService.authHeadersForMedia(),
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.broken_image_outlined),
                ),
        ),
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
        width: 220,
        child: Row(
          children: [
            isAudioPreparing
                ? Padding(
                    padding: const EdgeInsets.all(8),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: _textColor(),
                      ),
                    ),
                  )
                : IconButton(
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      isAudioPlaying
                          ? Icons.pause_circle_filled_rounded
                          : Icons.play_circle_fill_rounded,
                      size: 36,
                      color: _textColor(),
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
                        enabledThumbRadius: 5,
                      ),
                      overlayShape: SliderComponentShape.noOverlay,
                    ),
                    child: Slider(
                      value: sliderValue,
                      max: sliderMax,
                      activeColor: _textColor(),
                      inactiveColor: _textColor().withValues(alpha: 0.3),
                      onChanged: isAudioLoaded
                          ? (value) =>
                                onSeekAudio(Duration(milliseconds: value.toInt()))
                          : null,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: customText(
                      title: _formatDuration(isAudioLoaded ? audioPosition : total),
                      fontSize: 10,
                      color: _textColor().withValues(alpha: 0.8),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    } else if (message.messageType.isMedia) {
      content = InkWell(
        onTap: onTapAttachment,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 220,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              isDownloading
                  ? SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: _textColor(),
                      ),
                    )
                  : Icon(_fileIcon(), color: _textColor()),
              const SizedBox(width: 10),
              Expanded(
                child: customText(
                  title: message.fileName ?? 'Attachment',
                  fontSize: 12,
                  color: _textColor(),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      content = customText(
        title: message.content ?? '',
        color: _textColor(),
        fontSize: 13,
      );
    }

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.78,
        ),
        decoration: BoxDecoration(
          color: _bubbleColor(colors),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            content,
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                customText(
                  title: timeLabel,
                  fontSize: 9,
                  color: _textColor().withValues(alpha: 0.7),
                ),
                if (isMe) ...[const SizedBox(width: 4), _statusIcon()],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
