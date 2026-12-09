import 'dart:async';

import 'package:flutter/material.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/integrated_chat/chat_request_model.dart';
import 'package:job_circle/src/model/integrated_chat/synced_contact_model.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/integrated_chat_detail_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/integrated_chat_list_screen.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

/// Chat requests — "Received" (someone wants to chat with you: Accept
/// opens the new conversation right away, Cancel just dismisses it) and
/// "Sent" (requests you sent that are still pending: a trash icon
/// withdraws one, same as the New Chat screen's per-row "Withdrawn").
class ChatRequestsScreen extends StatefulWidget {
  const ChatRequestsScreen({super.key});

  @override
  State<ChatRequestsScreen> createState() => _ChatRequestsScreenState();
}

class _ChatRequestsScreenState extends State<ChatRequestsScreen>
    with SingleTickerProviderStateMixin {
  final Set<int> _busyRequestIds = {};
  final Set<String> _busyPhones = {};
  Timer? _refreshTimer;
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<IntegratedChatProvider>();
      provider.loadIncomingRequests();
      // This screen can be opened straight from the home page's bell icon
      // without ever visiting the New Chat screen first — the "Sent" tab
      // needs the contact cache/sync loaded too, not just incoming
      // requests, or it would have nothing to show.
      provider.loadContactsSmooth();
    });
    // Backup for the live socket push — catches up a missed CHAT_REQUEST
    // notification within 15s instead of needing a manual pull-to-refresh.
    _refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      context.read<IntegratedChatProvider>().loadIncomingRequests();
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _withdraw(SyncedContact contact) async {
    if (_busyPhones.contains(contact.normalizedPhone)) return;
    setState(() => _busyPhones.add(contact.normalizedPhone));
    try {
      await context.read<IntegratedChatProvider>().withdrawChatRequest(contact);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not withdraw request: $e')));
    } finally {
      if (mounted) setState(() => _busyPhones.remove(contact.normalizedPhone));
    }
  }

  Widget _avatarInitial(String label, AppColors colors) => customText(
    title: label.isNotEmpty ? label[0].toUpperCase() : '?',
    color: colors.chatIconColor,
    fontWeight: FontWeight.bold,
  );

  Widget _buildSentList(IntegratedChatProvider provider, AppColors colors) {
    final sent = provider.sentRequestContacts;
    if (sent.isEmpty) {
      return Center(
        child: customText(
          title: 'No sent requests',
          color: colors.subTitleColor,
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: sent.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final contact = sent[index];
        final busy = _busyPhones.contains(contact.normalizedPhone);
        final avatar = contact.profileImageUrl;
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: colors.chatIconColor?.withValues(alpha: 0.15),
            backgroundImage: (avatar != null && avatar.isNotEmpty)
                ? NetworkImage(avatar)
                : null,
            child: (avatar == null || avatar.isEmpty)
                ? _avatarInitial(contact.label, colors)
                : null,
          ),
          title: customText(
            title: contact.label,
            fontWeight: FontWeight.w600,
            color: colors.headingColor,
          ),
          subtitle: customText(
            title: contact.phone,
            fontSize: 12,
            color: colors.subTitleColor,
          ),
          trailing: busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : IconButton(
                  tooltip: 'Withdraw request',
                  icon: Icon(Icons.delete_outline, color: colors.subTitleColor),
                  onPressed: () => _withdraw(contact),
                ),
        );
      },
    );
  }

  String _timeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  Future<void> _respond(IncomingChatRequest request, {required bool accept}) async {
    if (_busyRequestIds.contains(request.requestId)) return;
    setState(() => _busyRequestIds.add(request.requestId));
    final provider = context.read<IntegratedChatProvider>();
    try {
      final result = await provider.respondToRequest(
        requestId: request.requestId,
        accept: accept,
      );
      if (!mounted) return;
      final conversationId = result.conversationId ?? result.conversation?.id;
      if (accept && conversationId != null) {
        // This screen was pushed straight from the home page's bell icon,
        // bypassing the chat list entirely. Replace it with the chat list
        // first, then push the conversation on top — so back from the
        // chat goes to the chat list, and back from the chat list goes
        // to the home page, instead of skipping the list altogether.
        final navigator = Navigator.of(context);
        navigator.pushReplacement(
          MaterialPageRoute(builder: (_) => const IntegratedChatListScreen()),
        );
        navigator.push(
          MaterialPageRoute(
            builder: (_) => IntegratedChatDetailScreen(
              conversationId: conversationId,
              title: request.senderName,
              avatarUrl: request.senderProfileImageUrl,
              receiverId: request.senderId,
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not ${accept ? 'accept' : 'cancel'} request: $e')),
      );
    } finally {
      if (mounted) setState(() => _busyRequestIds.remove(request.requestId));
    }
  }

  Widget _buildReceivedList(IntegratedChatProvider provider, AppColors colors) {
    if (provider.isLoadingIncomingRequests && provider.incomingRequests.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (provider.incomingRequests.isEmpty) {
      return Center(
        child: customText(
          title: 'No pending requests',
          color: colors.subTitleColor,
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: provider.loadIncomingRequests,
      child: ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: provider.incomingRequests.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final request = provider.incomingRequests[index];
                final busy = _busyRequestIds.contains(request.requestId);
                final avatar = request.senderProfileImageUrl;
                final subtitleParts = [
                  if (request.senderMobile != null && request.senderMobile!.isNotEmpty)
                    request.senderMobile!,
                  if (request.senderRole != null && request.senderRole!.isNotEmpty)
                    request.senderRole!,
                ];

                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: colors.chatIconColor?.withValues(alpha: 0.15),
                        backgroundImage: (avatar != null && avatar.isNotEmpty)
                            ? NetworkImage(avatar)
                            : null,
                        child: (avatar == null || avatar.isEmpty)
                            ? customText(
                                title: request.senderName.isNotEmpty
                                    ? request.senderName[0].toUpperCase()
                                    : '?',
                                color: colors.chatIconColor,
                                fontWeight: FontWeight.bold,
                              )
                            : null,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            customText(
                              title: request.senderName,
                              fontWeight: FontWeight.w600,
                              color: colors.headingColor,
                            ),
                            if (subtitleParts.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              customText(
                                title: subtitleParts.join(' · '),
                                fontSize: 12,
                                color: colors.subTitleColor,
                                maxlines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                            const SizedBox(height: 2),
                            customText(
                              title: _timeAgo(request.createdAt),
                              fontSize: 11,
                              color: colors.subTitleColor,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (busy)
                        const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        Row(
                          children: [
                            TextButton(
                              onPressed: () => _respond(request, accept: false),
                              child: customText(
                                title: 'Cancel',
                                color: colors.subTitleColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            ElevatedButton(
                              onPressed: () => _respond(request, accept: true),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: colors.selectedNavTabColor,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                elevation: 0,
                              ),
                              child: customText(
                                title: 'Accept',
                                color: colors.buttonTextColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                );
              },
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
        title: customText(
          title: 'Chat Requests',
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: colors.headingColor,
        ),
      ),
      body: Consumer<IntegratedChatProvider>(
        builder: (context, provider, _) {
          return Column(
            children: [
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
                labelStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
                splashFactory: NoSplash.splashFactory,
                unselectedLabelStyle: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.normal,
                ),
                tabs: const [Tab(text: 'Received'), Tab(text: 'Sent')],
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildReceivedList(provider, colors),
                    _buildSentList(provider, colors),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
