import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:emoji_picker_flutter/emoji_picker_flutter.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_model.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/services/integrated_chat/integrated_chat_api_service.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';
import 'package:url_launcher/url_launcher.dart';

// ═══════════════════════════════════════════════════════
// Clickable links / phone numbers inside message text — shared by the
// composer-sent text bubble and media captions.
// ═══════════════════════════════════════════════════════

final RegExp _urlPattern = RegExp(
  r'((?:https?:\/\/|www\.)[^\s]+)',
  caseSensitive: false,
);
final RegExp _phonePattern = RegExp(r'(\+?\d[\d\-\s]{7,}\d)');

enum _LinkType { url, phone }

class _LinkMatch {
  final int start;
  final int end;
  final _LinkType type;
  const _LinkMatch(this.start, this.end, this.type);
}

Future<void> _openLink(String raw, _LinkType type) async {
  if (type == _LinkType.phone) {
    final digits = raw.replaceAll(RegExp(r'[^0-9+]'), '');
    await launchUrl(Uri(scheme: 'tel', path: digits));
    return;
  }
  var url = raw;
  if (!url.startsWith('http://') && !url.startsWith('https://')) {
    url = 'https://$url';
  }
  await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}

/// URLs/phone numbers inside [text] become tappable blue spans; everything
/// else stays plain. Pure text detection — no regard for [highlightQuery].
List<InlineSpan> _linkifyText(String text, {required TextStyle style}) {
  final matches = <_LinkMatch>[];
  for (final m in _urlPattern.allMatches(text)) {
    matches.add(_LinkMatch(m.start, m.end, _LinkType.url));
  }
  for (final m in _phonePattern.allMatches(text)) {
    final overlaps = matches.any((e) => m.start < e.end && m.end > e.start);
    if (!overlaps) matches.add(_LinkMatch(m.start, m.end, _LinkType.phone));
  }
  matches.sort((a, b) => a.start.compareTo(b.start));

  if (matches.isEmpty) return [TextSpan(text: text, style: style)];

  final spans = <InlineSpan>[];
  var cursor = 0;
  for (final match in matches) {
    if (match.start > cursor) {
      spans.add(TextSpan(text: text.substring(cursor, match.start), style: style));
    }
    final raw = text.substring(match.start, match.end);
    spans.add(
      TextSpan(
        text: raw,
        style: style.copyWith(
          color: Colors.blueAccent,
          decoration: TextDecoration.underline,
        ),
        recognizer: TapGestureRecognizer()..onTap = () => _openLink(raw, match.type),
      ),
    );
    cursor = match.end;
  }
  if (cursor < text.length) {
    spans.add(TextSpan(text: text.substring(cursor), style: style));
  }
  return spans;
}

/// Same as [_linkifyText] but highlights every case-insensitive occurrence
/// of [highlightQuery] first — used while the in-chat search bar is open.
List<InlineSpan> _buildMessageSpans(
  String text,
  TextStyle style, {
  String? highlightQuery,
}) {
  if (highlightQuery == null || highlightQuery.isEmpty) {
    return _linkifyText(text, style: style);
  }
  final lower = text.toLowerCase();
  final q = highlightQuery.toLowerCase();
  final spans = <InlineSpan>[];
  var cursor = 0;
  var idx = lower.indexOf(q, cursor);
  while (idx != -1) {
    if (idx > cursor) {
      spans.addAll(_linkifyText(text.substring(cursor, idx), style: style));
    }
    spans.add(
      TextSpan(
        text: text.substring(idx, idx + q.length),
        style: style.copyWith(backgroundColor: Colors.yellow, color: Colors.black),
      ),
    );
    cursor = idx + q.length;
    idx = lower.indexOf(q, cursor);
  }
  if (cursor < text.length) {
    spans.addAll(_linkifyText(text.substring(cursor), style: style));
  }
  return spans;
}

// ═══════════════════════════════════════════════════════
// Retryable chat image — fixes the "flashes a broken-image icon before
// the real image appears" issue: a transient load/decode error gets a
// short backoff retry (new image fetch, not just redrawing the same
// failed state) before finally giving up.
// ═══════════════════════════════════════════════════════

class RetryableChatImage extends StatefulWidget {
  final String url;
  final double width;
  final double? height;
  final BoxFit fit;

  const RetryableChatImage({
    super.key,
    required this.url,
    required this.width,
    this.height,
    this.fit = BoxFit.cover,
  });

  @override
  State<RetryableChatImage> createState() => _RetryableChatImageState();
}

class _RetryableChatImageState extends State<RetryableChatImage> {
  static const _maxRetries = 3;
  int _attempt = 0;
  bool _retryScheduled = false;

  void _scheduleRetry() {
    if (_attempt >= _maxRetries || _retryScheduled) return;
    _retryScheduled = true;
    Future.delayed(Duration(milliseconds: 500 * (_attempt + 1)), () {
      if (!mounted) return;
      setState(() {
        _attempt++;
        _retryScheduled = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final placeholderHeight = widget.height ?? widget.width;
    return Image.network(
      // A changing key forces a brand-new Image element (and therefore a
      // fresh network fetch) on each retry instead of Flutter just
      // redrawing the same already-failed ImageStream.
      widget.url,
      key: ValueKey('${widget.url}_$_attempt'),
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      headers: IntegratedChatApiService.authHeadersForMedia(),
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return SizedBox(
          width: widget.width,
          height: placeholderHeight,
          child: const Center(
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      },
      errorBuilder: (context, error, stackTrace) {
        if (_attempt < _maxRetries) {
          _scheduleRetry();
          return SizedBox(
            width: widget.width,
            height: placeholderHeight,
            child: const Center(
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }
        return SizedBox(
          width: widget.width,
          height: placeholderHeight,
          child: const Icon(Icons.broken_image_outlined),
        );
      },
    );
  }
}

// ═══════════════════════════════════════════════════════
// Swipe-right-to-reply wrapper — WhatsApp-style: drag a bubble right past
// a threshold to start replying to it, snaps back either way.
// ═══════════════════════════════════════════════════════

class _SwipeToReply extends StatefulWidget {
  final Widget child;
  final VoidCallback onReply;

  const _SwipeToReply({required this.child, required this.onReply});

  @override
  State<_SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<_SwipeToReply> {
  static const double _threshold = 60;
  double _dx = 0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onHorizontalDragUpdate: (details) {
        if (details.delta.dx <= 0 && _dx <= 0) return;
        setState(() => _dx = (_dx + details.delta.dx).clamp(0.0, 70.0));
      },
      onHorizontalDragEnd: (_) {
        if (_dx > _threshold) widget.onReply();
        setState(() => _dx = 0);
      },
      child: Stack(
        children: [
          if (_dx > 8)
            Positioned(
              left: 6,
              top: 0,
              bottom: 0,
              child: Opacity(
                opacity: (_dx / _threshold).clamp(0.0, 1.0),
                child: const Icon(
                  Icons.reply_rounded,
                  size: 20,
                  color: Colors.grey,
                ),
              ),
            ),
          Transform.translate(offset: Offset(_dx, 0), child: widget.child),
        ],
      ),
    );
  }
}

/// Three dots bouncing in sequence — the WhatsApp-style typing indicator
/// shown inline in the message list (see `_buildTypingBubbleRow`).
class _TypingDots extends StatefulWidget {
  final Color dotColor;

  const _TypingDots({required this.dotColor});

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            final delay = i * 0.2;
            final t = (_controller.value - delay) % 1.0;
            final bounce = t < 0.5 ? t * 2 : (1 - t) * 2;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Transform.translate(
                offset: Offset(0, -4 * bounce),
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: widget.dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}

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

  // ---- Reply ----
  ChatMessage? _replyingTo;
  final Map<String, GlobalKey> _messageKeys = {};

  // ---- Edit ----
  ChatMessage? _editingMessage;

  // ---- In-chat search ----
  bool _isSearchingMessages = false;
  final TextEditingController _messageSearchController = TextEditingController();
  String _messageSearchQuery = '';
  int _currentMatchIndex = 0;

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
    _provider.addListener(_popIfConversationDeleted);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<IntegratedChatProvider>().openConversation(
        widget.conversationId,
        partnerId: widget.receiverId,
      );
    });
    _controller.addListener(_onTextChanged);
    _scrollController.addListener(_onScroll);
    _messageSearchController.addListener(() {
      setState(() {
        _messageSearchQuery = _messageSearchController.text;
        _currentMatchIndex = 0;
      });
    });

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

  /// This conversation just got cleared from the inbox (by this user
  /// deleting it, or a `CONVERSATION_DELETED` push from another of their
  /// own devices) while this screen was open on it — nothing left to show,
  /// so back out automatically instead of leaving a dead chat on screen.
  void _popIfConversationDeleted() {
    if (!mounted) return;
    if (_provider.lastDeletedConversationId == widget.conversationId) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  void dispose() {
    _provider.removeListener(_popIfConversationDeleted);
    _typingStopTimer?.cancel();
    _typingPingTimer?.cancel();
    _recordTicker?.cancel();
    if (_isRecording) _audioRecorder.cancel();
    _audioRecorder.dispose();
    _audioPlayer.dispose();
    _controller.dispose();
    _scrollController.dispose();
    _messageSearchController.dispose();
    _provider.closeConversation(widget.conversationId, partnerId: widget.receiverId);
    super.dispose();
  }

  // ---- Reply ----

  void _startReply(ChatMessage message) {
    FocusScope.of(context).requestFocus(FocusNode());
    setState(() {
      _editingMessage = null;
      _replyingTo = message;
    });
  }

  void _cancelReply() => setState(() => _replyingTo = null);

  // ---- Edit (reuses the main composer instead of a separate dialog) ----

  void _startEdit(ChatMessage message) {
    final isCaption = message.messageType != MessageType.text;
    final text = isCaption ? (message.caption ?? '') : (message.content ?? '');
    _controller.text = text;
    _controller.selection = TextSelection.collapsed(offset: text.length);
    FocusScope.of(context).requestFocus(FocusNode());
    setState(() {
      _replyingTo = null;
      _editingMessage = message;
    });
  }

  void _cancelEdit() {
    setState(() {
      _editingMessage = null;
      _controller.clear();
    });
  }

  Future<void> _submitEdit(ChatMessage message, String newText) async {
    try {
      await _provider.editMessage(message: message, newText: newText);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not edit message: $e')));
      }
    }
  }

  // ---- In-chat search ----

  List<ChatMessage> get _searchMatches {
    final q = _messageSearchQuery.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return _provider.messagesFor(widget.conversationId).where((m) {
      if (m.isDeleted) return false;
      final text = m.messageType == MessageType.text
          ? (m.content ?? '')
          : (m.caption ?? '');
      return text.toLowerCase().contains(q);
    }).toList();
  }

  void _jumpToMessage(ChatMessage message) {
    final context_ = _messageKeys[message.clientMessageId]?.currentContext;
    if (context_ != null) {
      Scrollable.ensureVisible(
        context_,
        duration: const Duration(milliseconds: 300),
        alignment: 0.5,
      );
      return;
    }
    // Not currently built (scrolled far away) — jump close by an estimated
    // position first, then let a retry on the next frame fine-tune it.
    final reversed = _provider.messagesFor(widget.conversationId).reversed.toList();
    final index = reversed.indexWhere(
      (m) => m.clientMessageId == message.clientMessageId,
    );
    if (index == -1 || !_scrollController.hasClients) return;
    const estimatedExtent = 70.0;
    final target = (index * estimatedExtent).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.jumpTo(target);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final retryContext = _messageKeys[message.clientMessageId]?.currentContext;
      if (retryContext != null) {
        Scrollable.ensureVisible(
          retryContext,
          duration: const Duration(milliseconds: 200),
          alignment: 0.5,
        );
      }
    });
  }

  // ---- Long-press message actions ----

  Future<void> _showMessageActions(ChatMessage message, bool isMe) async {
    if (message.isDeleted) return;
    final colors = context.appColors;
    final canEdit = isMe &&
        message.id != null &&
        (message.messageType == MessageType.text ||
            (message.messageType.isMedia && message.messageType != MessageType.audio));
    final captionOrText = message.messageType == MessageType.text
        ? message.content
        : message.caption;
    final canCopy = captionOrText != null && captionOrText.isNotEmpty;

    await showModalBottomSheet(
      context: context,
      backgroundColor: colors.bottomsheetbgColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: Icon(Icons.reply_rounded, color: colors.headingColor),
                title: customText(title: 'Reply', color: colors.headingColor),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _startReply(message);
                },
              ),
              if (canEdit)
                ListTile(
                  leading: Icon(Icons.edit_outlined, color: colors.headingColor),
                  title: customText(title: 'Edit', color: colors.headingColor),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _startEdit(message);
                  },
                ),
              if (canCopy)
                ListTile(
                  leading: Icon(Icons.copy_outlined, color: colors.headingColor),
                  title: customText(title: 'Copy', color: colors.headingColor),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    Clipboard.setData(ClipboardData(text: captionOrText));
                  },
                ),
              if (message.id != null)
                ListTile(
                  leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
                  title: customText(title: 'Delete', color: Colors.redAccent),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _deleteMessageDialog(message, isMe);
                  },
                ),
            ],
          ),
        );
      },
    );
  }


  Future<void> _deleteMessageDialog(ChatMessage message, bool isMe) async {
    final colors = context.appColors;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: colors.bottomsheetbgColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: customText(title: 'Delete for me', color: colors.headingColor),
                onTap: () => Navigator.pop(sheetContext, 'me'),
              ),
              if (isMe)
                ListTile(
                  title: customText(
                    title: 'Delete for everyone',
                    color: Colors.redAccent,
                  ),
                  onTap: () => Navigator.pop(sheetContext, 'all'),
                ),
            ],
          ),
        );
      },
    );
    if (choice == null || !mounted) return;
    try {
      await _provider.deleteMessage(message: message, forEveryone: choice == 'all');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not delete message: $e')));
      }
    }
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
    _controller.clear();
    _typingStopTimer?.cancel();
    _stopTyping();

    if (_editingMessage != null) {
      // Edits the original message in place — never sends a new one.
      final editing = _editingMessage!;
      setState(() => _editingMessage = null);
      _submitEdit(editing, text);
      return;
    }

    _provider.sendTextMessage(
      conversationId: widget.conversationId,
      text: text,
      receiverId: widget.receiverId,
      replyTo: _replyingTo,
    );
    if (_replyingTo != null) setState(() => _replyingTo = null);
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
    final file = File(picked.path!);
    final caption = await _showCaptionSheet(file: file, type: type);
    if (caption == null || !mounted) return; // user cancelled the sheet

    await _provider.sendAttachment(
      conversationId: widget.conversationId,
      receiverId: widget.receiverId,
      file: file,
      fileName: picked.name,
      messageType: type,
      caption: caption.isEmpty ? null : caption,
      replyTo: _replyingTo,
    );
    if (_replyingTo != null) setState(() => _replyingTo = null);
  }

  /// Preview + optional caption sheet shown before an image/file upload,
  /// WhatsApp-style. Returns the caption text (possibly empty) on Send, or
  /// null if the user backed out without sending.
  Future<String?> _showCaptionSheet({
    required File file,
    required MessageType type,
  }) async {
    final colors = context.appColors;
    final captionController = TextEditingController();
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.bottomsheetbgColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) {
        return Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: 16 + MediaQuery.of(sheetContext).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: type == MessageType.image
                    ? Image.file(file, height: 220, fit: BoxFit.cover)
                    : Container(
                        height: 100,
                        color: colors.bottomsheerCard1Color,
                        child: Center(
                          child: Icon(
                            type == MessageType.video
                                ? Icons.videocam_rounded
                                : type == MessageType.audio
                                ? Icons.audiotrack_rounded
                                : type == MessageType.apk
                                ? Icons.android_rounded
                                : Icons.insert_drive_file_rounded,
                            size: 40,
                            color: colors.chatIconColor,
                          ),
                        ),
                      ),
              ),
              const SizedBox(height: 6),
              customText(
                title: file.path.split(Platform.pathSeparator).last,
                fontSize: 11,
                color: colors.subTitleColor,
                maxlines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: captionController,
                      style: TextStyle(color: colors.headingColor),
                      decoration: InputDecoration(
                        hintText: 'Add a caption...',
                        hintStyle: TextStyle(color: colors.subTitleColor),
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
                  const SizedBox(width: 8),
                  CircleAvatar(
                    backgroundColor: colors.selectedNavTabColor,
                    child: IconButton(
                      icon: const Icon(Icons.send_rounded, color: Colors.white),
                      onPressed: () =>
                          Navigator.pop(sheetContext, captionController.text.trim()),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
    captionController.dispose();
    return result;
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

  /// WhatsApp-style animated typing bubble — same shape/placement as an
  /// incoming message bubble, left-aligned, three dots bouncing in
  /// sequence instead of text.
  Widget _buildTypingBubbleRow(AppColors colors) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: colors.bottomsheerCard1Color ?? Colors.grey.shade200,
          borderRadius: BorderRadius.circular(14),
        ),
        child: _TypingDots(dotColor: colors.subTitleColor ?? Colors.grey),
      ),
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

  Widget _buildEditBanner(AppColors colors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.bottomsheerCard1Color,
        border: Border(
          left: BorderSide(color: colors.chatIconColor ?? Colors.indigo, width: 3),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.edit_outlined, size: 16, color: colors.chatIconColor),
          const SizedBox(width: 8),
          Expanded(
            child: customText(
              title: 'Editing message',
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colors.chatIconColor,
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, size: 18, color: colors.subTitleColor),
            onPressed: _cancelEdit,
          ),
        ],
      ),
    );
  }

  Widget _buildReplyBanner(AppColors colors) {
    final reply = _replyingTo!;
    final isMe = reply.senderId == _provider.currentUserId;
    final previewText = reply.isDeleted
        ? 'This message was deleted'
        : reply.messageType == MessageType.text
        ? (reply.content ?? '')
        : (reply.caption ?? reply.fileName ?? reply.messageType.apiValue);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.bottomsheerCard1Color,
        border: Border(
          left: BorderSide(color: colors.chatIconColor ?? Colors.indigo, width: 3),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                customText(
                  title: isMe ? 'You' : widget.title,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.chatIconColor,
                ),
                customText(
                  title: previewText,
                  fontSize: 12,
                  color: colors.subTitleColor,
                  maxlines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, size: 18, color: colors.subTitleColor),
            onPressed: _cancelReply,
          ),
        ],
      ),
    );
  }

  Widget _buildMessageSearchBar(AppColors colors) {
    final matches = _searchMatches;
    return Container(
      color: colors.appbarColor,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _messageSearchController,
              autofocus: true,
              style: TextStyle(color: colors.headingColor),
              decoration: InputDecoration(
                hintText: 'Search in chat',
                hintStyle: TextStyle(color: colors.subTitleColor),
                border: InputBorder.none,
              ),
            ),
          ),
          if (_messageSearchQuery.trim().isNotEmpty)
            customText(
              title: matches.isEmpty
                  ? '0/0'
                  : '${_currentMatchIndex + 1}/${matches.length}',
              fontSize: 12,
              color: colors.subTitleColor,
            ),
          IconButton(
            icon: Icon(Icons.keyboard_arrow_up, color: colors.headingColor),
            onPressed: matches.isEmpty
                ? null
                : () {
                    setState(
                      () => _currentMatchIndex =
                          (_currentMatchIndex - 1 + matches.length) % matches.length,
                    );
                    _jumpToMessage(matches[_currentMatchIndex]);
                  },
          ),
          IconButton(
            icon: Icon(Icons.keyboard_arrow_down, color: colors.headingColor),
            onPressed: matches.isEmpty
                ? null
                : () {
                    setState(
                      () => _currentMatchIndex =
                          (_currentMatchIndex + 1) % matches.length,
                    );
                    _jumpToMessage(matches[_currentMatchIndex]);
                  },
          ),
        ],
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
                  final presence = provider.presenceFor(widget.receiverId);
                  final presenceLabel = presence != null
                      ? IntegratedChatProvider.formatPresence(
                          presence,
                          isTyping: typing,
                        )
                      : (typing ? 'typing...' : '');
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
                      if (presenceLabel.isNotEmpty)
                        customText(
                          title: presenceLabel,
                          fontSize: 11,
                          color: typing
                              ? colors.chatIconColor
                              : colors.subTitleColor,
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _isSearchingMessages ? 'Close search' : 'Search in chat',
            icon: Icon(
              _isSearchingMessages ? Icons.close : Icons.search,
              color: colors.headingColor,
            ),
            onPressed: () {
              setState(() {
                _isSearchingMessages = !_isSearchingMessages;
                if (!_isSearchingMessages) {
                  _messageSearchController.clear();
                  _messageSearchQuery = '';
                }
              });
            },
          ),
        ],
      ),
      body: Column(
        children: [
          if (_isSearchingMessages) _buildMessageSearchBar(colors),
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
                final highlightQuery = _isSearchingMessages &&
                        _messageSearchQuery.trim().isNotEmpty
                    ? _messageSearchQuery
                    : null;
                // Reversed list: a visually "below the last message"
                // WhatsApp-style typing bubble is list index 0.
                final showTyping = provider.isOtherPartyTyping(
                  widget.conversationId,
                );
                return ListView.builder(
                  controller: _scrollController,
                  reverse: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  itemCount: reversed.length + (showTyping ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (showTyping && index == 0) {
                      return _buildTypingBubbleRow(colors);
                    }
                    final messageIndex = showTyping ? index - 1 : index;
                    final message = reversed[messageIndex];
                    final isMe = message.senderId == provider.currentUserId;
                    final key = _messageKeys.putIfAbsent(
                      message.clientMessageId,
                      () => GlobalKey(),
                    );

                    final isNewDay =
                        messageIndex == reversed.length - 1 ||
                        IntegratedChatProvider.formatDateSeparator(
                              reversed[messageIndex + 1].createdAt,
                            ) !=
                            IntegratedChatProvider.formatDateSeparator(
                              message.createdAt,
                            );

                    return Column(
                      key: key,
                      children: [
                        _SwipeToReply(
                          onReply: () => _startReply(message),
                          child: GestureDetector(
                            onLongPress: () =>
                                _showMessageActions(message, isMe),
                            child: _MessageBubble(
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
                              highlightQuery: highlightQuery,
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
                          ),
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
                                title: IntegratedChatProvider.formatDateSeparator(
                                  message.createdAt,
                                ),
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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_editingMessage != null)
                    _buildEditBanner(colors)
                  else if (_replyingTo != null)
                    _buildReplyBanner(colors),
                  Stack(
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
  final String? highlightQuery;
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
    this.highlightQuery,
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

  Widget _replyQuoteBlock(BuildContext context) {
    final reply = message.replyTo;
    if (reply == null) return const SizedBox.shrink();
    final previewText = reply.deleted
        ? 'This message was deleted'
        : (reply.previewText ?? reply.messageType.apiValue);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border(left: BorderSide(color: _textColor(), width: 3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          customText(
            title: reply.senderName.isNotEmpty ? reply.senderName : 'Message',
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: _textColor(),
          ),
          customText(
            title: previewText,
            fontSize: 11,
            color: _textColor().withValues(alpha: 0.85),
            maxlines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _captionText() {
    if (message.caption == null || message.caption!.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text.rich(
        TextSpan(
          children: _buildMessageSpans(
            message.caption!,
            TextStyle(color: _textColor(), fontSize: 13),
            highlightQuery: highlightQuery,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    Widget content;
    if (message.isDeleted) {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.block, size: 14, color: _textColor().withValues(alpha: 0.6)),
          const SizedBox(width: 6),
          customText(
            title: 'This message was deleted',
            fontSize: 12,
            color: _textColor().withValues(alpha: 0.75),
            fontStyle: FontStyle.italic,
          ),
        ],
      );
    } else if (message.messageType == MessageType.image) {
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
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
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
                  : RetryableChatImage(url: resolvedUrl!, width: 200),
            ),
          ),
          _captionText(),
        ],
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
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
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
          ),
          _captionText(),
        ],
      );
    } else {
      content = Text.rich(
        TextSpan(
          children: _buildMessageSpans(
            message.content ?? '',
            TextStyle(color: _textColor(), fontSize: 13),
            highlightQuery: highlightQuery,
          ),
        ),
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
            if (!message.isDeleted) _replyQuoteBlock(context),
            content,
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (message.edited && !message.isDeleted) ...[
                  customText(
                    title: 'edited',
                    fontSize: 9,
                    color: _textColor().withValues(alpha: 0.6),
                    fontStyle: FontStyle.italic,
                  ),
                  const SizedBox(width: 4),
                ],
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
