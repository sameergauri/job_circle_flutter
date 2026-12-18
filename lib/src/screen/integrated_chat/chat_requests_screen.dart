import 'dart:async';

import 'package:flutter/material.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/integrated_chat/chat_connections_overview_model.dart';
import 'package:job_circle/src/screen/integrated_chat/connection_profile_screen.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/integrated_chat_detail_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/integrated_chat_list_screen.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

/// Chat requests — "Received" (someone wants to chat with you: Accept
/// opens the new conversation right away, Cancel just dismisses it) and
/// "Sent" (requests you sent that are still pending: a trash icon
/// withdraws one, same as the New Chat screen's per-row "Withdrawn"). Both
/// tabs are sourced from the unified `GET /api/v1/chat/connections/overview`
/// endpoint (via [IntegratedChatProvider.fetchConnectionsOverview]), so
/// neither needs the device-contacts/phonebook permission at all.
class ChatRequestsScreen extends StatefulWidget {
  /// 0 = Received (default), 1 = Sent — lets a caller (e.g. the Job Detail
  /// page's "View Request" dialog action) land directly on the Sent tab.
  final int initialTabIndex;

  const ChatRequestsScreen({super.key, this.initialTabIndex = 0});

  @override
  State<ChatRequestsScreen> createState() => _ChatRequestsScreenState();
}

class _ChatRequestsScreenState extends State<ChatRequestsScreen>
    with SingleTickerProviderStateMixin {
  final Set<int> _busyRequestIds = {};
  Timer? _refreshTimer;
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<IntegratedChatProvider>().fetchConnectionsOverview();
    });
    // Backup for the live socket push (CONNECTIONS_CHANGED) — catches up a
    // missed event within 15s instead of needing a manual pull-to-refresh.
    _refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      context.read<IntegratedChatProvider>().fetchConnectionsOverview();
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _withdraw(ChatCircleUser user) async {
    final requestId = user.requestId;
    if (requestId == null || _busyRequestIds.contains(requestId)) return;
    setState(() => _busyRequestIds.add(requestId));
    try {
      await context.read<IntegratedChatProvider>().withdrawOverviewRequest(
        requestId,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not withdraw request: $e')));
    } finally {
      if (mounted) setState(() => _busyRequestIds.remove(requestId));
    }
  }

  Widget _avatarInitial(String label, AppColors colors) => customText(
    title: label.isNotEmpty ? label[0].toUpperCase() : '?',
    color: colors.chatIconColor,
    fontWeight: FontWeight.bold,
  );

  /// Photo if present, else a gender icon, else the plain initial —
  /// shared by Received and Sent.
  Widget _genderFallbackAvatar({
    required String? gender,
    required String label,
    required AppColors colors,
    required double size,
  }) {
    final g = gender?.toLowerCase();
    if (g == 'male') {
      return ClipOval(
        child: Image(
          image: const AssetImage(CustomAssetUrl.maleicon),
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      );
    }
    if (g == 'female') {
      return ClipOval(
        child: Image(
          image: const AssetImage(CustomAssetUrl.femalicon),
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      );
    }
    return _avatarInitial(label, colors);
  }

  Widget _avatarContent({
    required String? profileImageUrl,
    required String? gender,
    required String label,
    required AppColors colors,
    required double size,
  }) {
    final avatar = profileImageUrl;
    if (avatar == null || avatar.isEmpty) {
      return _genderFallbackAvatar(
        gender: gender,
        label: label,
        colors: colors,
        size: size,
      );
    }
    final resolvedUrl =
        avatar.startsWith('http://') || avatar.startsWith('https://')
        ? avatar
        : "${GlobalConstants.Image_url}$avatar";
    return ClipOval(
      child: Image.network(
        resolvedUrl,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _genderFallbackAvatar(
          gender: gender,
          label: label,
          colors: colors,
          size: size,
        ),
      ),
    );
  }

  /// Profile headline, else latest experience ("role || company"), else
  /// latest education ("degree from university"), else nothing — shared by
  /// Received and Sent.
  Widget? _bioLine(ChatCircleUser user, AppColors colors) {
    final text = user.bioLine;
    if (text == null || text.isEmpty) return null;
    return customText(
      title: text,
      fontSize: 12,
      color: colors.headingColor,
      maxlines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _buildSentList(IntegratedChatProvider provider, AppColors colors) {
    if (provider.isLoadingOverview && provider.overviewSentRequests.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    final sent = provider.overviewSentRequests;
    if (sent.isEmpty) {
      return Center(
        child: customText(
          title: provider.overviewError ?? 'No sent requests',
          color: colors.subTitleColor,
          textAlign: TextAlign.center,
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: provider.fetchConnectionsOverview,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: sent.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final user = sent[index];
          final busy =
              user.requestId != null &&
              _busyRequestIds.contains(user.requestId);
          return ListTile(
            leading: CircleAvatar(
              radius: 20,
              backgroundColor: colors.chatIconColor?.withValues(alpha: 0.15),
              child: _avatarContent(
                profileImageUrl: user.profileImageUrl,
                gender: user.gender,
                label: user.fullName,
                colors: colors,
                size: 40,
              ),
            ),
            title: customText(
              title: user.fullName,
              fontWeight: FontWeight.w600,
              color: colors.headingColor,
            ),
            subtitle: _bioLine(user, colors),
            trailing: busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : IconButton(
                    tooltip: 'Withdraw request',
                    icon: Icon(
                      Icons.delete_outline,
                      color: colors.subTitleColor,
                    ),
                    onPressed: () => _withdraw(user),
                  ),
          );
        },
      ),
    );
  }

  String _timeAgo(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  Future<void> _respond(ChatCircleUser user, {required bool accept}) async {
    final requestId = user.requestId;
    if (requestId == null || _busyRequestIds.contains(requestId)) return;
    setState(() => _busyRequestIds.add(requestId));
    final provider = context.read<IntegratedChatProvider>();
    try {
      final result = await provider.respondToRequest(
        requestId: requestId,
        accept: accept,
      );
      unawaited(provider.fetchConnectionsOverview());
      if (!mounted) return;
      final conversationId = result.conversationId ?? result.conversation?.id;
      final otherUserId = user.otherUserId;
      if (accept && conversationId != null && otherUserId != null) {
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
              title: user.fullName,
              avatarUrl: user.profileImageUrl,
              receiverId: otherUserId,
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not ${accept ? 'accept' : 'cancel'} request: $e',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busyRequestIds.remove(requestId));
    }
  }

  /// Same underlying accept/reject call as [_respond], used by the
  /// profile screen's own Accept/Reject buttons — the one difference is
  /// that it closes the profile screen right away on success instead of
  /// ever pushing into the new conversation, since opening a profile is a
  /// side trip the user explicitly wants to land back out of, not
  /// forward into a chat.
  Future<void> _respondFromProfile(
    BuildContext profileContext,
    ChatCircleUser user, {
    required bool accept,
  }) async {
    final requestId = user.requestId;
    if (requestId == null || _busyRequestIds.contains(requestId)) return;
    setState(() => _busyRequestIds.add(requestId));
    final provider = context.read<IntegratedChatProvider>();
    try {
      await provider.respondToRequest(requestId: requestId, accept: accept);
      unawaited(provider.fetchConnectionsOverview());
      if (profileContext.mounted) Navigator.of(profileContext).pop();
    } catch (e) {
      if (profileContext.mounted) {
        ScaffoldMessenger.of(profileContext).showSnackBar(
          SnackBar(
            content: Text(
              'Could not ${accept ? 'accept' : 'cancel'} request: $e',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busyRequestIds.remove(requestId));
    }
  }

  Widget _acceptRejectButton(
    BuildContext profileContext,
    ChatCircleUser user,
    AppColors colors,
  ) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: () => _respondFromProfile(profileContext, user, accept: true),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 20),
            decoration: BoxDecoration(
              color: colors.darkBlue,
              borderRadius: BorderRadius.circular(8),
            ),
            child: customText(
              title: 'Accept',
              fontSize: 14,
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(width: 10),
        InkWell(
          onTap: () =>
              _respondFromProfile(profileContext, user, accept: false),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 20),
            decoration: BoxDecoration(
              border: Border.all(color: colors.headingColor ?? Colors.black),
              borderRadius: BorderRadius.circular(8),
            ),
            child: customText(
              title: 'Reject',
              fontSize: 14,
              color: colors.headingColor ?? Colors.black,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  void _openRequestProfile(ChatCircleUser user) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (profileContext) => ConnectionProfileScreen(
          actionButton: _acceptRejectButton(
            profileContext,
            user,
            profileContext.appColors,
          ),
          userId: user.otherUserId,
          anotherUserId: context.read<IntegratedChatProvider>().currentUserId,
        ),
      ),
    );
  }

  Widget _buildReceivedList(IntegratedChatProvider provider, AppColors colors) {
    if (provider.isLoadingOverview &&
        provider.overviewReceivedRequests.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    final requests = provider.overviewReceivedRequests;
    if (requests.isEmpty) {
      return Center(
        child: customText(
          title: provider.overviewError ?? 'No pending requests',
          color: colors.subTitleColor,
          textAlign: TextAlign.center,
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: provider.fetchConnectionsOverview,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: requests.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final user = requests[index];
          final busy =
              user.requestId != null &&
              _busyRequestIds.contains(user.requestId);
          final bioLine = _bioLine(user, colors);

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Tapping the avatar/name/headline opens the full profile.
                // The Accept/Reject row below is a sibling, NOT a
                // descendant, of this InkWell — nesting it inside would
                // fire both this row's onTap AND the button's own onTap
                // on the same tap.
                InkWell(
                  onTap: () => _openRequestProfile(user),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor: colors.darkBlue?.withValues(
                          alpha: 0.15,
                        ),
                        child: _avatarContent(
                          profileImageUrl: user.profileImageUrl,
                          gender: user.gender,
                          label: user.fullName,
                          colors: colors,
                          size: 48,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment:
                                  MainAxisAlignment.spaceBetween,
                              children: [
                                customText(
                                  title: user.fullName,
                                  fontWeight: FontWeight.bold,
                                  color: colors.headingColor,
                                  fontSize: 14,
                                ),
                                if (user.createdAt != null)
                                  customText(
                                    title: _timeAgo(user.createdAt!),
                                    fontSize: 11,
                                    color: colors.subTitleColor,
                                  ),
                              ],
                            ),
                            if (bioLine != null) ...[
                              const SizedBox(height: 2),
                              bioLine,
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () {
                                _respond(user, accept: true);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                  horizontal: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.darkBlue,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: customText(
                                  title: "Accept",
                                  fontSize: 14,
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            SizedBox(width: 8),
                            InkWell(
                              onTap: () {
                                _respond(user, accept: false);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                  horizontal: 12,
                                ),
                                decoration: BoxDecoration(
                                  //color: colors.darkBlue,
                                  border: Border.all(
                                    color: colors.headingColor ?? Colors.black,
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: customText(
                                  title: "Reject",
                                  fontSize: 14,
                                  color: colors.headingColor ?? Colors.black,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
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
          title: 'Invitation Manager',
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
                tabs: const [
                  Tab(text: 'Received'),
                  Tab(text: 'Sent'),
                ],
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
