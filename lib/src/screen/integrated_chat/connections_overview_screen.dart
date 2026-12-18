import 'dart:async';

import 'package:flutter/material.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/integrated_chat/chat_connections_overview_model.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/provider/user_profile/user_profile_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/connection_profile_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/integrated_chat_detail_screen.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

/// Opened from the user's own profile page's "X Connection" line — three
/// tabs ("Connection" / "Recieved Request" / "Sent Request") all sourced
/// from the single unified `GET /api/v1/chat/connections/overview` endpoint
/// (via [IntegratedChatProvider.fetchConnectionsOverview]), so none of them
/// need the device-contacts/phonebook permission at all. Every row is
/// tappable straight into [ConnectionProfileScreen]. Kept entirely separate
/// from [ChatRequestsScreen] (used elsewhere for the bell-icon/"Invitation
/// Manager" flow) so that screen's own title and entry points stay
/// completely untouched, even though both now read the same provider state.
class ConnectionsOverviewScreen extends StatefulWidget {
  /// 0 = Connection (default), 1 = Recieved Req, 2 = Sent Req.
  final int initialTabIndex;

  const ConnectionsOverviewScreen({super.key, this.initialTabIndex = 0});

  @override
  State<ConnectionsOverviewScreen> createState() =>
      _ConnectionsOverviewScreenState();
}

class _ConnectionsOverviewScreenState extends State<ConnectionsOverviewScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final Set<int> _busyRequestIds = {};
  final Set<int> _busyUserIds = {};
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<IntegratedChatProvider>().fetchConnectionsOverview();
    });
    // Backup for the live socket push (CONNECTIONS_CHANGED) — catches up a
    // missed event within 15s instead of needing a manual pull-to-refresh.
    _refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted) return;
      context.read<IntegratedChatProvider>().fetchConnectionsOverview();
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  // ---- Shared avatar/bio rendering (self-contained — not reused from
  // ChatRequestsScreen/NewChatContactsScreen so neither of those files
  // needs touching). ----

  Widget _avatarInitial(String label, AppColors colors) => customText(
    title: label.isNotEmpty ? label[0].toUpperCase() : '?',
    color: colors.chatIconColor,
    fontWeight: FontWeight.bold,
  );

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

  void _openProfile({required int? userId, Widget? actionButton}) {
    if (userId == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ConnectionProfileScreen(
          userId: userId,
          anotherUserId: context.read<IntegratedChatProvider>().currentUserId,
          actionButton: actionButton,
        ),
      ),
    );
  }

  // ---- Connection tab ----

  void _openChat(ChatCircleUser user) {
    final otherUserId = user.otherUserId;
    final conversationId = user.conversationId;
    if (otherUserId == null || conversationId == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => IntegratedChatDetailScreen(
          conversationId: conversationId,
          title: user.fullName,
          avatarUrl: user.profileImageUrl,
          gender: user.gender,
          receiverId: otherUserId,
        ),
      ),
    );
  }

  Widget _chatButton(ChatCircleUser user, AppColors colors) {
    return IconButton(
      tooltip: 'Chat',
      icon: Image.asset(CustomAssetUrl.wschat, height: 22, width: 22),
      onPressed: () => _openChat(user),
    );
  }

  Future<void> _confirmDisconnect(ChatCircleUser user) async {
    final userId = user.otherUserId;
    if (userId == null || _busyUserIds.contains(userId)) return;
    final colors = context.appColors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.bottomsheetbgColor,
        title: customText(
          title: 'Disconnect from ${user.fullName}?',
          color: colors.headingColor,
        ),
        content: customText(
          title:
              "You won't be able to message each other until one of you sends a new chat request. Your existing chat history stays as it is.",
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
              title: 'Disconnect',
              color: Colors.redAccent,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyUserIds.add(userId));
    final provider = context.read<IntegratedChatProvider>();
    try {
      await provider.disconnectUser(userId);
      unawaited(provider.fetchConnectionsOverview());
      // The disconnect endpoint returns fresh connection counts, but those
      // are shown on the user's own profile page (a separate provider) —
      // refresh it now so that count is correct next time it's visible,
      // rather than waiting for its own next unrelated fetch.
      if (mounted) {
        try {
          unawaited(context.read<ProfileProvider>().fetchProfile());
        } catch (_) {
          // ProfileProvider not reachable from here for some reason —
          // harmless, its own screen refreshes this count on its own.
        }
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not disconnect: $e')));
    } finally {
      if (mounted) setState(() => _busyUserIds.remove(userId));
    }
  }

  /// Row-level 3-dot menu — Chat jumps straight into the conversation same
  /// as [_chatButton]; Disconnect asks for confirmation, then calls
  /// [IntegratedChatProvider.disconnectUser].
  Widget _connectionMenuButton(ChatCircleUser user, AppColors colors) {
    return PopupMenuButton<String>(
      tooltip: 'More options',
      icon: Icon(Icons.more_vert, color: colors.subTitleColor),
      color: colors.bottomsheetbgColor,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      onSelected: (value) {
        if (value == 'chat') {
          _openChat(user);
        } else if (value == 'disconnect') {
          _confirmDisconnect(user);
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'chat',
          child: customText(title: 'Chat', color: colors.headingColor),
        ),
        PopupMenuItem(
          value: 'disconnect',
          child: customText(title: 'Disconnect', color: Colors.redAccent),
        ),
      ],
    );
  }

  /// Sourced from [IntegratedChatProvider.overviewConnections] — the
  /// unified connections-overview endpoint (REST only), not the
  /// device-contacts sync, so this tab never needs the phonebook
  /// permission to show it.
  Widget _buildConnectionList(
    IntegratedChatProvider provider,
    AppColors colors,
  ) {
    if (provider.isLoadingOverview && provider.overviewConnections.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    final connections = provider.overviewConnections;
    if (connections.isEmpty) {
      return Center(
        child: customText(
          title: provider.overviewError ?? 'No connections yet',
          color: colors.subTitleColor,
          textAlign: TextAlign.center,
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: provider.fetchConnectionsOverview,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: connections.length,
        separatorBuilder: (_, _) => const SizedBox.shrink(),
        itemBuilder: (context, index) {
          final user = connections[index];
          final otherUserId = user.otherUserId;
          final bioLine = _bioLine(user, colors);
          return Padding(
            padding: EdgeInsets.only(
              left: 20,
              bottom: bioLine == null ? 10 : 0,
            ),
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              onTap: () => _openProfile(
                userId: otherUserId,
                actionButton: _chatButton(user, colors),
              ),
              leading: CircleAvatar(
                radius: 24,
                backgroundColor: colors.darkBlue?.withValues(alpha: 0.15),
                child: _avatarContent(
                  profileImageUrl: user.profileImageUrl,
                  gender: user.gender,
                  label: user.fullName,
                  colors: colors,
                  size: 48,
                ),
              ),
              title: customText(
                title: user.fullName,
                fontWeight: FontWeight.w600,
                color: colors.headingColor,
              ),
              subtitle: _bioLine(user, colors),
              trailing:
                  otherUserId != null && _busyUserIds.contains(otherUserId)
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : _connectionMenuButton(user, colors),
            ),
          );
        },
      ),
    );
  }

  // ---- Recieved Req tab ----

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
      await provider.respondToRequest(requestId: requestId, accept: accept);
      unawaited(provider.fetchConnectionsOverview());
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
          onTap: () => _respondFromProfile(profileContext, user, accept: false),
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
                InkWell(
                  onTap: () => _openProfile(
                    userId: user.otherUserId,
                    actionButton: Builder(
                      builder: (profileContext) =>
                          _acceptRejectButton(profileContext, user, colors),
                    ),
                  ),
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
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: customText(
                                    title: user.fullName,
                                    fontWeight: FontWeight.bold,
                                    color: colors.headingColor,
                                    fontSize: 14,
                                    overflow: TextOverflow.ellipsis,
                                  ),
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
                              onTap: () => _respond(user, accept: true),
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
                                  title: 'Accept',
                                  fontSize: 14,
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () => _respond(user, accept: false),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                  horizontal: 12,
                                ),
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: colors.headingColor ?? Colors.black,
                                  ),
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
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ---- Sent Req tab ----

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

  Widget _requestSentPill(AppColors colors) => Container(
    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 12),
    decoration: BoxDecoration(
      color: colors.bottomsheerCard1Color,
      borderRadius: BorderRadius.circular(8),
    ),
    child: customText(
      title: 'Request Sent',
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: colors.subTitleColor,
    ),
  );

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
            onTap: () => _openProfile(
              userId: user.otherUserId,
              actionButton: _requestSentPill(colors),
            ),
            leading: CircleAvatar(
              radius: 24,
              backgroundColor: colors.darkBlue?.withValues(alpha: 0.15),
              child: _avatarContent(
                profileImageUrl: user.profileImageUrl,
                gender: user.gender,
                label: user.fullName,
                colors: colors,
                size: 48,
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
                : PopupMenuButton<String>(
                    tooltip: 'More options',
                    icon: Icon(Icons.more_vert, color: colors.subTitleColor),
                    color: colors.bottomsheetbgColor,
                    elevation: 4,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    onSelected: (_) => _withdraw(user),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'withdraw',
                        child: customText(
                          title: 'Withdraw',
                          color: colors.headingColor,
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
          title: 'MyCircle',
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: colors.headingColor,
        ),
      ),
      body: Consumer<IntegratedChatProvider>(
        builder: (context, provider, _) {
          final counts = provider.overviewCounts;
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
                tabs: [
                  Tab(
                    text: counts.connectionsCount > 0
                        ? 'Connection (${counts.connectionsCount})'
                        : 'Connection',
                  ),
                  Tab(
                    text: counts.receivedCount > 0
                        ? 'Recieved Request (${counts.receivedCount})'
                        : 'Recieved Request',
                  ),
                  Tab(
                    text: counts.sentCount > 0
                        ? 'Sent Request (${counts.sentCount})'
                        : 'Sent Request',
                  ),
                ],
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildConnectionList(provider, colors),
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
