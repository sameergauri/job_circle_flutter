import 'dart:async';

import 'package:flutter/material.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/constants/enum.dart';
import 'package:job_circle/src/model/integrated_chat/chat_request_model.dart';
import 'package:job_circle/src/model/integrated_chat/synced_contact_model.dart';
import 'package:job_circle/src/screen/integrated_chat/connection_profile_screen.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/integrated_chat_detail_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/integrated_chat_list_screen.dart';
import 'package:job_circle/src/utils/shared_preference/shared_preference.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

/// Chat requests — "Received" (someone wants to chat with you: Accept
/// opens the new conversation right away, Cancel just dismisses it) and
/// "Sent" (requests you sent that are still pending: a trash icon
/// withdraws one, same as the New Chat screen's per-row "Withdrawn").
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
  final Set<String> _busyPhones = {};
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

  /// Profile headline (max 2 lines, ellipsis), else latest experience
  /// ("role || company"), else latest education ("degree from
  /// university"), else nothing — shared by Received and Sent.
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
        return ListTile(
          leading: CircleAvatar(
            radius: 20,
            backgroundColor: colors.chatIconColor?.withValues(alpha: 0.15),
            child: _avatarContent(
              profileImageUrl: contact.profileImageUrl,
              gender: contact.gender,
              label: contact.label,
              colors: colors,
              size: 40,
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

  Future<void> _respond(
    IncomingChatRequest request, {
    required bool accept,
  }) async {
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

  /// Same underlying accept/reject call as [_respond], used by the
  /// profile screen's own Accept/Reject buttons — the one difference is
  /// that it closes the profile screen right away on success instead of
  /// ever pushing into the new conversation, since opening a profile is a
  /// side trip the user explicitly wants to land back out of, not
  /// forward into a chat.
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

  void _openRequestProfile(IncomingChatRequest request) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (profileContext) => ConnectionProfileScreen(
          actionButton: _acceptRejectButton(
            profileContext,
            request,
            profileContext.appColors,
          ),
          userId: request.senderId,
          anotherUserId: SharedPrefsHelper.getInt(ESharedPreferences.user_id),
        ),
      ),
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
                // Tapping the avatar/name/headline opens the full profile.
                // The Accept/Reject row below is a sibling, NOT a
                // descendant, of this InkWell — nesting it inside would
                // fire both this row's onTap AND the button's own onTap
                // on the same tap.
                InkWell(
                  onTap: () => _openRequestProfile(request),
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
                              mainAxisAlignment:
                                  MainAxisAlignment.spaceBetween,
                              children: [
                                customText(
                                  title: request.senderName,
                                  fontWeight: FontWeight.bold,
                                  color: colors.headingColor,
                                  fontSize: 14,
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
                              onTap: () {
                                _respond(request, accept: true);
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
                                _respond(request, accept: false);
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
