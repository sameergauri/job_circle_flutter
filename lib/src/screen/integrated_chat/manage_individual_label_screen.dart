import 'package:flutter/material.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/integrated_chat/chat_conversation_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_label_model.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/chat_label_sheets.dart';
import 'package:job_circle/src/widgets/custom_network_image.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

/// Dedicated management screen for one custom label — opened from the
/// "Manage {label}" footer at the end of that label's tab on
/// [IntegratedChatListScreen]. AppBar title/Edit/Delete; body is add-only
/// (removing a chat from the label is only ever done from
/// [EditLabelSheet]).
class ManageIndividualLabelScreen extends StatefulWidget {
  final int labelId;

  const ManageIndividualLabelScreen({super.key, required this.labelId});

  @override
  State<ManageIndividualLabelScreen> createState() => _ManageIndividualLabelScreenState();
}

class _ManageIndividualLabelScreenState extends State<ManageIndividualLabelScreen> {
  bool _deleting = false;

  Future<void> _openEditSheet(ChatLabel label) async {
    await showEditLabelSheet(context, label: label);
  }

  Future<void> _openAddChats(ChatLabel label) async {
    final selected = await Navigator.push<Set<int>>(
      context,
      MaterialPageRoute(
        builder: (_) => ChatMultiPickerScreen(
          title: 'Add chats',
          excludeConversationIds: label.conversationIds.toSet(),
        ),
      ),
    );
    if (selected == null || selected.isEmpty || !mounted) return;
    try {
      await context.read<IntegratedChatProvider>().bulkAssignLabels(
        conversationIds: selected.toList(),
        addLabelIds: [label.id],
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not add chats: $e')));
      }
    }
  }

  Future<void> _confirmDelete(ChatLabel label) async {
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
    setState(() => _deleting = true);
    try {
      // No explicit pop here — deleting makes provider.labelById(widget.labelId)
      // return null on the very next rebuild, and the build() branch below
      // already pops this screen reactively. Popping both here AND there
      // double-pops (lands on Home instead of the chat list).
      await context.read<IntegratedChatProvider>().deleteLabel(label.id);
    } catch (e) {
      if (mounted) {
        setState(() => _deleting = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not delete label: $e')));
      }
    }
  }

  String _previewText(ChatConversation conversation) {
    final preview = conversation.lastMessagePreview;
    if (preview == null || preview.isEmpty) return 'No messages yet';
    return preview;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final provider = context.watch<IntegratedChatProvider>();
    final label = provider.labelById(widget.labelId);

    if (label == null) {
      // The label was deleted from elsewhere (e.g. the tab's own
      // long-press delete) while this screen was open — just back out.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop();
      });
      return Scaffold(
        backgroundColor: colors.bgColor,
        body: const SizedBox.shrink(),
      );
    }

    final currentUserId = provider.currentUserId ?? 0;
    final memberChats = provider.conversations
        .where((c) => label.conversationIds.contains(c.id))
        .toList();

    return Scaffold(
      backgroundColor: colors.bgColor,
      appBar: AppBar(
        backgroundColor: colors.appbarColor,
        elevation: 0,
        iconTheme: IconThemeData(color: colors.headingColor),
        title: customText(
          title: label.name,
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: colors.headingColor,
          maxlines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Edit',
            icon: CustomNetworkImage(
              imageUrl: CustomIconUrl.chatediticon,
              defaultIcon: Icons.delete_outline,
              height: 22,
              width: 22,
              color: colors.headingColor,
            ),
            onPressed: () => _openEditSheet(label),
          ),
          IconButton(
            tooltip: 'Delete',
            icon: _deleting
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.headingColor,
                    ),
                  )
                : CustomNetworkImage(
                    imageUrl: CustomIconUrl.chatDeleteIcon,
                    defaultIcon: Icons.delete_outline,
                    height: 22,
                    width: 22,
                    color: colors.headingColor,
                  ),
            onPressed: _deleting ? null : () => _confirmDelete(label),
          ),
        ],
      ),
      body: ListView.builder(
        itemCount: memberChats.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return ListTile(
              leading: CircleAvatar(
                backgroundColor: (colors.darkBlue ?? const Color(0xFF0D47A1))
                    .withValues(alpha: 0.15),
                child: Icon(Icons.add, color: colors.darkBlue),
              ),
              title: customText(
                title: 'Add chats',
                fontWeight: FontWeight.w600,
                color: colors.darkBlue ?? const Color(0xFF0D47A1),
              ),
              onTap: () => _openAddChats(label),
            );
          }
          final chat = memberChats[index - 1];
          final title = chat.displayTitle(currentUserId);
          final avatar = chat.displayAvatar(currentUserId);
          return ListTile(
            leading: CircleAvatar(
              backgroundColor: chatAvatarColorFor(
                chat.id,
              ).withValues(alpha: 0.18),
              backgroundImage: (avatar != null && avatar.isNotEmpty)
                  ? NetworkImage(avatar)
                  : null,
              child: (avatar == null || avatar.isEmpty)
                  ? customText(
                      title: title.isNotEmpty ? title[0].toUpperCase() : '?',
                      color: chatAvatarColorFor(chat.id),
                      fontWeight: FontWeight.bold,
                    )
                  : null,
            ),
            title: customText(
              title: title,
              fontWeight: FontWeight.w600,
              color: colors.headingColor,
              maxlines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: customText(
              title: _previewText(chat),
              color: colors.subTitleColor,
              maxlines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          );
        },
      ),
    );
  }
}
