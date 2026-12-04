import 'dart:async';

import 'package:flutter/material.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/integrated_chat/chat_conversation_model.dart';
import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/integrated_chat_detail_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/new_chat_contacts_screen.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

class IntegratedChatListScreen extends StatefulWidget {
  const IntegratedChatListScreen({super.key});

  @override
  State<IntegratedChatListScreen> createState() =>
      _IntegratedChatListScreenState();
}

class _IntegratedChatListScreenState extends State<IntegratedChatListScreen> {
  Timer? _refreshTimer;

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
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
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

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Scaffold(
      backgroundColor: colors.bgColor,
      appBar: AppBar(
        backgroundColor: colors.appbarColor,
        elevation: 0,
        iconTheme: IconThemeData(color: colors.headingColor),
        title: customText(
          title: 'Chats',
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: colors.headingColor,
        ),
        actions: [
          /* Consumer<IntegratedChatProvider>(
            builder: (context, provider, _) => Stack(
              alignment: Alignment.center,
              children: [
                IconButton(
                  tooltip: 'Chat requests',
                  icon: Icon(
                    Icons.notifications_outlined,
                    color: colors.headingColor,
                  ),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const ChatRequestsScreen(),
                    ),
                  ),
                ),
                if (provider.pendingRequestCount > 0)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDC2626),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      constraints: const BoxConstraints(minWidth: 16),
                      child: customText(
                        title: provider.pendingRequestCount > 99
                            ? '99+'
                            : '${provider.pendingRequestCount}',
                        fontSize: 10,
                        color: Colors.white,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
              ],
            ),
          ), */
          Consumer<IntegratedChatProvider>(
            builder: (context, provider, _) => IconButton(
              tooltip: provider.socketConnected
                  ? 'Connected'
                  : 'Reconnecting...',
              icon: Icon(
                Icons.circle,
                size: 10,
                color: provider.socketConnected
                    ? const Color(0xFF16A34A)
                    : const Color(0xFFDC2626),
              ),
              onPressed: () => provider.loadConversations(),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: colors.selectedNavTabColor,
        tooltip: 'New Chat',
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const NewChatContactsScreen()),
        ),
        child: const Icon(Icons.chat, color: Colors.white),
      ),
      body: Consumer<IntegratedChatProvider>(
        builder: (context, provider, _) {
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

          return RefreshIndicator(
            onRefresh: provider.loadConversations,
            child: ListView.separated(
              itemCount: provider.conversations.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final currentUserId = provider.currentUserId ?? 0;
                final conversation = provider.conversations[index];
                final title = conversation.displayTitle(currentUserId);
                final avatar = conversation.displayAvatar(currentUserId);

                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: colors.chatIconColor?.withValues(
                      alpha: 0.15,
                    ),
                    backgroundImage: (avatar != null && avatar.isNotEmpty)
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
                  title: customText(
                    title: title,
                    fontWeight: FontWeight.w600,
                    color: colors.headingColor,
                  ),
                  subtitle: customText(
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
                        title: _timeLabel(conversation.lastMessageAt),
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
          );
        },
      ),
    );
  }
}
