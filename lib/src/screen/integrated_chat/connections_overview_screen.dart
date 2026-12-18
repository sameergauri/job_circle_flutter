import 'dart:async';

import 'package:flutter/material.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/constants/enum.dart';
import 'package:job_circle/src/model/integrated_chat/chat_request_model.dart';
import 'package:job_circle/src/model/integrated_chat/synced_contact_model.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/provider/user_profile/user_profile_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/connection_profile_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/integrated_chat_detail_screen.dart';
import 'package:job_circle/src/utils/shared_preference/shared_preference.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

/// Opened from the user's own profile page's "X Connection" line — three
/// tabs over the SAME underlying data [ChatRequestsScreen] and the New Chat
/// screen already use (My Circle / incoming / outgoing requests), just
/// reframed as "everyone connected with me" plus both pending-request
/// directions, with every row tappable straight into [ConnectionProfileScreen].
/// Kept entirely separate from [ChatRequestsScreen] (used elsewhere for the
/// bell-icon/"Invitation Manager" flow) so that screen's own title, 2-tab
/// layout and entry points stay completely untouched.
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
  final Set<String> _busyPhones = {};
  final Set<int> _busyUserIds = {};
  Timer? _refreshTimer;

  int? get _currentUserId =>
      SharedPrefsHelper.getInt(ESharedPreferences.user_id);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<IntegratedChatProvider>();
      provider.loadContactsSmooth();
      provider.loadIncomingRequests();
    });
    // Backup for the live socket push — catches up a missed CHAT_REQUEST
    // notification within 15s instead of needing a manual pull-to-refresh.
    _refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted) return;
      context.read<IntegratedChatProvider>().loadIncomingRequests();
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

  Widget? _bioLine({
    required String? profileHeadline,
    required LatestExperience? latestExperience,
    required LatestEducation? latestEducation,
    required AppColors colors,
  }) {
    final headline = profileHeadline?.trim();
    if (headline != null && headline.isNotEmpty) {
      return customText(
        title: headline,
        fontSize: 12,
        color: colors.headingColor,
        maxlines: 2,
        overflow: TextOverflow.ellipsis,
      );
    }

    final role = latestExperience?.role?.trim() ?? '';
    final company = latestExperience?.companyName?.trim() ?? '';
    if (role.isNotEmpty || company.isNotEmpty) {
      final text = [role, company].where((s) => s.isNotEmpty).join(' || ');
      return customText(
        title: text,
        fontSize: 12,
        color: colors.headingColor,
        maxlines: 2,
        overflow: TextOverflow.ellipsis,
      );
    }

    final degree = latestEducation?.degreeSpc?.trim() ?? '';
    final university = latestEducation?.university?.trim() ?? '';
    if (degree.isNotEmpty || university.isNotEmpty) {
      final text = degree.isNotEmpty && university.isNotEmpty
          ? '$degree from $university'
          : (degree.isNotEmpty ? degree : university);
      return customText(
        title: text,
        fontSize: 12,
        color: colors.headingColor,
        maxlines: 2,
        overflow: TextOverflow.ellipsis,
      );
    }
    return null;
  }

  // ---- Connection tab ----

  void _openProfile({required int? userId, Widget? actionButton}) {
    if (userId == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ConnectionProfileScreen(
          userId: userId,
          anotherUserId: _currentUserId,
          actionButton: actionButton,
        ),
      ),
    );
  }

  void _openChat(SyncedContact contact) {
    if (contact.userId == null || contact.conversationId == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => IntegratedChatDetailScreen(
          conversationId: contact.conversationId!,
          title: contact.label,
          avatarUrl: contact.profileImageUrl,
          gender: contact.gender,
          receiverId: contact.userId!,
        ),
      ),
    );
  }

  Widget _chatButton(SyncedContact contact, AppColors colors) {
    return IconButton(
      tooltip: 'Chat',
      icon: Image.asset(CustomAssetUrl.wschat, height: 22, width: 22),
      onPressed: () => _openChat(contact),
    );
  }

  Future<void> _confirmDisconnect(SyncedContact contact) async {
    final userId = contact.userId;
    if (userId == null || _busyUserIds.contains(userId)) return;
    final colors = context.appColors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.bottomsheetbgColor,
        title: customText(
          title: 'Disconnect from ${contact.label}?',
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
    try {
      await context.read<IntegratedChatProvider>().disconnectUser(userId);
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
  Widget _connectionMenuButton(SyncedContact contact, AppColors colors) {
    return PopupMenuButton<String>(
      tooltip: 'More options',
      icon: Icon(Icons.more_vert, color: colors.subTitleColor),
      color: colors.bottomsheetbgColor,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      onSelected: (value) {
        if (value == 'chat') {
          _openChat(contact);
        } else if (value == 'disconnect') {
          _confirmDisconnect(contact);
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

  Widget _buildConnectionList(
    IntegratedChatProvider provider,
    AppColors colors,
  ) {
    if (provider.isLoadingContacts && provider.circleContacts.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    final connections = provider.circleContacts;
    if (connections.isEmpty) {
      return Center(
        child: customText(
          title: 'No connections yet',
          color: colors.subTitleColor,
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: provider.refreshContacts,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: connections.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final contact = connections[index];
          return ListTile(
            onTap: () => _openProfile(
              userId: contact.userId,
              actionButton: _chatButton(contact, colors),
            ),
            leading: CircleAvatar(
              radius: 24,
              backgroundColor: colors.darkBlue?.withValues(alpha: 0.15),
              child: _avatarContent(
                profileImageUrl: contact.profileImageUrl,
                gender: contact.gender,
                label: contact.label,
                colors: colors,
                size: 48,
              ),
            ),
            title: customText(
              title: contact.label,
              fontWeight: FontWeight.w600,
              color: colors.headingColor,
            ),
            subtitle: _bioLine(
              profileHeadline: contact.profileHeadline,
              latestExperience: contact.latestExperience,
              latestEducation: contact.latestEducation,
              colors: colors,
            ),
            trailing:
                contact.userId != null && _busyUserIds.contains(contact.userId)
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : _connectionMenuButton(contact, colors),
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

  Future<void> _respond(
    IncomingChatRequest request, {
    required bool accept,
  }) async {
    if (_busyRequestIds.contains(request.requestId)) return;
    setState(() => _busyRequestIds.add(request.requestId));
    final provider = context.read<IntegratedChatProvider>();
    try {
      await provider.respondToRequest(
        requestId: request.requestId,
        accept: accept,
      );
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
      if (mounted) setState(() => _busyRequestIds.remove(request.requestId));
    }
  }

  Future<void> _respondFromProfile(
    BuildContext profileContext,
    IncomingChatRequest request, {
    required bool accept,
  }) async {
    if (_busyRequestIds.contains(request.requestId)) return;
    setState(() => _busyRequestIds.add(request.requestId));
    final provider = context.read<IntegratedChatProvider>();
    try {
      await provider.respondToRequest(
        requestId: request.requestId,
        accept: accept,
      );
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
      if (mounted) setState(() => _busyRequestIds.remove(request.requestId));
    }
  }

  Widget _acceptRejectButton(
    BuildContext profileContext,
    IncomingChatRequest request,
    AppColors colors,
  ) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        InkWell(
          onTap: () =>
              _respondFromProfile(profileContext, request, accept: true),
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
              _respondFromProfile(profileContext, request, accept: false),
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
    if (provider.isLoadingIncomingRequests &&
        provider.incomingRequests.isEmpty) {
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
          final bioLine = _bioLine(
            profileHeadline: request.profileHeadline,
            latestExperience: request.latestExperience,
            latestEducation: request.latestEducation,
            colors: colors,
          );
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  onTap: () => _openProfile(
                    userId: request.senderId,
                    actionButton: Builder(
                      builder: (profileContext) =>
                          _acceptRejectButton(profileContext, request, colors),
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
                          profileImageUrl: request.senderProfileImageUrl,
                          gender: request.gender,
                          label: request.senderName,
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
                                    title: request.senderName,
                                    fontWeight: FontWeight.bold,
                                    color: colors.headingColor,
                                    fontSize: 14,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                customText(
                                  title: _timeAgo(request.createdAt),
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
                              onTap: () => _respond(request, accept: true),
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
                              onTap: () => _respond(request, accept: false),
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
    if (provider.isLoadingContacts && provider.sentRequestContacts.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    final sent = provider.sentRequestContacts;
    if (sent.isEmpty) {
      return Center(
        child: customText(
          title: 'No sent requests',
          color: colors.subTitleColor,
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: provider.refreshContacts,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: sent.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final contact = sent[index];
          final busy = _busyPhones.contains(contact.normalizedPhone);
          return ListTile(
            onTap: () => _openProfile(
              userId: contact.userId,
              actionButton: _requestSentPill(colors),
            ),
            leading: CircleAvatar(
              radius: 24,
              backgroundColor: colors.darkBlue?.withValues(alpha: 0.15),
              child: _avatarContent(
                profileImageUrl: contact.profileImageUrl,
                gender: contact.gender,
                label: contact.label,
                colors: colors,
                size: 48,
              ),
            ),
            title: customText(
              title: contact.label,
              fontWeight: FontWeight.w600,
              color: colors.headingColor,
            ),
            subtitle: _bioLine(
              profileHeadline: contact.profileHeadline,
              latestExperience: contact.latestExperience,
              latestEducation: contact.latestEducation,
              colors: colors,
            ),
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
                    onSelected: (_) => _withdraw(contact),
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
                  Tab(text: 'Connection'),
                  Tab(text: 'Recieved Request'),
                  Tab(text: 'Sent Request'),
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
