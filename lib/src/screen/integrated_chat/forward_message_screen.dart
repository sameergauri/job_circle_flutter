import 'package:flutter/material.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_model.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

/// "Forward to" picker — lists existing chats, multi-select, optional note,
/// then sends each forwarded message's text as a fresh text message to
/// every selected conversation. Text messages only for now: there's no
/// backend "forward" endpoint yet, and media can't just be resent with its
/// existing mediaUrl (the backend ties a mediaUrl to the conversation it
/// was uploaded for).
class ForwardMessageScreen extends StatefulWidget {
  final List<ChatMessage> messages;

  const ForwardMessageScreen({super.key, required this.messages});

  @override
  State<ForwardMessageScreen> createState() => _ForwardMessageScreenState();
}

class _ForwardMessageScreenState extends State<ForwardMessageScreen> {
  final Set<int> _selectedConversationIds = {};
  final _noteController = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  void _toggle(int conversationId) {
    setState(() {
      if (!_selectedConversationIds.remove(conversationId)) {
        _selectedConversationIds.add(conversationId);
      }
    });
  }

  Future<void> _send(IntegratedChatProvider provider, int currentUserId) async {
    if (_selectedConversationIds.isEmpty || _sending) return;
    setState(() => _sending = true);
    final note = _noteController.text.trim();
    final targets = provider.conversations
        .where((c) => _selectedConversationIds.contains(c.id))
        .toList();

    for (final conversation in targets) {
      final receiverId =
          conversation.otherParticipant(currentUserId)?.userId ?? 0;
      if (note.isNotEmpty) {
        await provider.sendTextMessage(
          conversationId: conversation.id,
          text: note,
          receiverId: receiverId,
        );
      }
      for (final message in widget.messages) {
        await provider.sendTextMessage(
          conversationId: conversation.id,
          text: message.content ?? '',
          receiverId: receiverId,
        );
      }
    }

    if (!mounted) return;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final provider = context.watch<IntegratedChatProvider>();
    final currentUserId = provider.currentUserId ?? 0;
    final selectedConversations = provider.conversations
        .where((c) => _selectedConversationIds.contains(c.id))
        .toList();

    return Scaffold(
      backgroundColor: colors.bgColor,
      appBar: AppBar(
        backgroundColor: colors.appbarColor,
        elevation: 0,
        iconTheme: IconThemeData(color: colors.headingColor),
        title: customText(
          title: 'Forward to',
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: colors.headingColor,
        ),
      ),
      body: ListView.builder(
        itemCount: provider.conversations.length,
        itemBuilder: (context, index) {
          final conversation = provider.conversations[index];
          final title = conversation.displayTitle(currentUserId);
          final avatar = conversation.displayAvatar(currentUserId);
          final selected = _selectedConversationIds.contains(conversation.id);
          return ListTile(
            leading: CircleAvatar(
              backgroundColor: chatAvatarColorFor(
                conversation.id,
              ).withValues(alpha: 0.18),
              backgroundImage: (avatar != null && avatar.isNotEmpty)
                  ? NetworkImage(avatar)
                  : null,
              child: (avatar == null || avatar.isEmpty)
                  ? customText(
                      title: title.isNotEmpty ? title[0].toUpperCase() : '?',
                      color: chatAvatarColorFor(conversation.id),
                      fontWeight: FontWeight.bold,
                    )
                  : null,
            ),
            title: customText(
              title: title,
              fontWeight: FontWeight.w600,
              color: colors.headingColor,
            ),
            trailing: Icon(
              selected ? Icons.check_circle : Icons.radio_button_unchecked,
              color: selected ? colors.selectedNavTabColor : colors.subTitleColor,
            ),
            onTap: () => _toggle(conversation.id),
          );
        },
      ),
      bottomNavigationBar: selectedConversations.isEmpty
          ? null
          : SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: BoxDecoration(
                  color: colors.appbarColor,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 6,
                      offset: const Offset(0, -2),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 22,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          customText(
                            title: selectedConversations
                                .map((c) => c.displayTitle(currentUserId))
                                .join(', '),
                            color: colors.subTitleColor,
                            fontSize: 12,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _noteController,
                            style: TextStyle(color: colors.headingColor),
                            decoration: InputDecoration(
                              hintText: 'Add a message',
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
                          child: _sending
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : IconButton(
                                  icon: const Icon(
                                    Icons.send_rounded,
                                    color: Colors.white,
                                  ),
                                  onPressed: () => _send(provider, currentUserId),
                                ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
