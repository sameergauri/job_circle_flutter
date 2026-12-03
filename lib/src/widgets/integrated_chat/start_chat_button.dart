import 'package:flutter/material.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/integrated_chat_detail_screen.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

/// Drop this anywhere (a job detail page, a recruiter card, a candidate
/// card, ...) to start or resume a direct chat with [targetUserId] and open
/// [IntegratedChatDetailScreen]. Looks like a small icon-only chat button by
/// default; pass [label] to also show text.
class StartChatButton extends StatefulWidget {
  final int targetUserId;
  final String targetName;
  final String? targetAvatarUrl;
  final int? jobId;
  final String? label;
  final double iconSize;

  const StartChatButton({
    super.key,
    required this.targetUserId,
    required this.targetName,
    this.targetAvatarUrl,
    this.jobId,
    this.label,
    this.iconSize = 22,
  });

  @override
  State<StartChatButton> createState() => _StartChatButtonState();
}

class _StartChatButtonState extends State<StartChatButton> {
  bool _loading = false;

  Future<void> _start() async {
    if (_loading) return;
    setState(() => _loading = true);

    try {
      final provider = context.read<IntegratedChatProvider>();
      final conversation = await provider.startDirectConversation(
        targetUserId: widget.targetUserId,
        jobId: widget.jobId,
      );
      if (!mounted) return;

      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => IntegratedChatDetailScreen(
            conversationId: conversation.id,
            title: widget.targetName,
            avatarUrl: widget.targetAvatarUrl,
            receiverId: widget.targetUserId,
            jobId: widget.jobId,
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to open chat: $e')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    if (widget.label == null) {
      return IconButton(
        tooltip: 'Chat',
        onPressed: _start,
        icon: _loading
            ? SizedBox(
                width: widget.iconSize,
                height: widget.iconSize,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.chatIconColor,
                ),
              )
            : Icon(
                Icons.chat_bubble_outline_rounded,
                size: widget.iconSize,
                color: colors.chatIconColor,
              ),
      );
    }

    return InkWell(
      onTap: _start,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _loading
                ? SizedBox(
                    width: widget.iconSize,
                    height: widget.iconSize,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.chatIconColor,
                    ),
                  )
                : Icon(
                    Icons.chat_bubble_outline_rounded,
                    size: widget.iconSize,
                    color: colors.chatIconColor,
                  ),
            const SizedBox(width: 6),
            customText(title: widget.label!, color: colors.chatIconColor),
          ],
        ),
      ),
    );
  }
}
