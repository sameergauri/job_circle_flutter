// ignore_for_file: unused_element

import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart' show PermissionStatus;
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/constants/enum.dart';
import 'package:job_circle/src/model/integrated_chat/chat_connections_overview_model.dart';
import 'package:job_circle/src/model/integrated_chat/synced_contact_model.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/connection_profile_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/integrated_chat_detail_screen.dart';
import 'package:job_circle/src/utils/shared_preference/shared_preference.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:job_circle/src/widgets/text_field/custom_text_fielld_for_all.dart';
import 'package:provider/provider.dart';

enum _ContactsTab { circle, phone }

/// Phone Contact tab avatar background shades — cycled by list position so
/// consecutive tiles don't all look the same.
const List<Color> _phoneAvatarColors = [
  Color(0xFFE57373),
  Color(0xFF64B5F6),
  Color(0xFF81C784),
  Color(0xFFFFB74D),
  Color(0xFFBA68C8),
  Color(0xFF4DB6AC),
  Color(0xFFF06292),
  Color(0xFF9575CD),
  Color(0xFFA1887F),
  Color(0xFF4DD0E1),
  Color(0xFFDCE775),
  Color(0xFFFF8A65),
];

/// Device contacts merged with their Job Circle registration status —
/// start a chat with someone already connected, send/accept a request, or
/// invite someone who isn't on the app yet. Backed by
/// [IntegratedChatProvider]'s smooth local contact cache, so this screen
/// never opens to a blank loader once anything has been cached before.
class NewChatContactsScreen extends StatefulWidget {
  const NewChatContactsScreen({super.key});

  @override
  State<NewChatContactsScreen> createState() => _NewChatContactsScreenState();
}

class _NewChatContactsScreenState extends State<NewChatContactsScreen>
    with TickerProviderStateMixin {
  final _searchController = TextEditingController();
  String _query = '';
  final Set<String> _busyNumbers = {};
  _ContactsTab _activeTab = _ContactsTab.circle;

  TabController? _tabController;
  List<_ContactsTab> _tabKeys = const [_ContactsTab.phone];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<IntegratedChatProvider>();
      provider.loadContactsSmooth();
      // My Circle tab is now sourced from the unified connections-overview
      // endpoint (REST only), independent of the device-contacts sync
      // above — this also means someone connected with the user isn't
      // missed here just because they aren't in this device's own
      // phonebook.
      provider.fetchConnectionsOverview();
    });
    _searchController.addListener(() {
      setState(() => _query = _searchController.text.trim());
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _tabController?.dispose();
    super.dispose();
  }

  void _openChat(SyncedContact contact) {
    if (contact.userId == null || contact.conversationId == null) return;
    // Replace this screen in the stack instead of pushing on top of it —
    // back from the chat should land on the chat list (whoever opened
    // this contacts screen), not bounce back through the contacts list.
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => IntegratedChatDetailScreen(
          conversationId: contact.conversationId!,
          title: contact.label,
          avatarUrl: contact.profileImageUrl,
          receiverId: contact.userId!,
        ),
      ),
    );
  }

  /// My Circle tile tap — same full-profile screen a chat request's
  /// Received row opens, with the same Chat action this tile's own
  /// trailing button already shows (an already-connected contact has
  /// nothing to accept/reject, so that action never appears here).
  void _openCircleUserProfile(ChatCircleUser user, AppColors colors) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ConnectionProfileScreen(
          actionButton: _circleUserChatButton(user),
          userId: user.otherUserId,
          anotherUserId: SharedPrefsHelper.getInt(ESharedPreferences.user_id),
        ),
      ),
    );
  }

  void _openChatForCircleUser(ChatCircleUser user) {
    final otherUserId = user.otherUserId;
    final conversationId = user.conversationId;
    if (otherUserId == null || conversationId == null) return;
    // Replace this screen in the stack instead of pushing on top of it —
    // back from the chat should land on the chat list (whoever opened
    // this contacts screen), not bounce back through the contacts list.
    Navigator.pushReplacement(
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

  Widget _circleUserChatButton(ChatCircleUser user) {
    return IconButton(
      icon: Image.asset(CustomAssetUrl.wschat, height: 22, width: 22),
      onPressed: () => _openChatForCircleUser(user),
    );
  }

  Future<void> _request(SyncedContact contact) async {
    setState(() => _busyNumbers.add(contact.normalizedPhone));
    try {
      await context.read<IntegratedChatProvider>().sendChatRequest(contact);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not send request: $e')));
    } finally {
      if (mounted) {
        setState(() => _busyNumbers.remove(contact.normalizedPhone));
      }
    }
  }

  Future<void> _respond(SyncedContact contact, {required bool accept}) async {
    if (contact.requestId == null) return;
    setState(() => _busyNumbers.add(contact.normalizedPhone));
    final provider = context.read<IntegratedChatProvider>();
    try {
      final result = await provider.respondToRequest(
        requestId: contact.requestId!,
        accept: accept,
      );
      if (!mounted) return;
      final conversationId = result.conversationId ?? result.conversation?.id;
      if (accept && conversationId != null) {
        // Same as the Chat button — replace this screen so back goes to
        // the chat list, not back through the contacts list.
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => IntegratedChatDetailScreen(
              conversationId: conversationId,
              title: contact.label,
              avatarUrl: contact.profileImageUrl,
              receiverId: contact.userId ?? 0,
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
      if (mounted) {
        setState(() => _busyNumbers.remove(contact.normalizedPhone));
      }
    }
  }

  Future<void> _withdraw(SyncedContact contact) async {
    setState(() => _busyNumbers.add(contact.normalizedPhone));
    try {
      await context.read<IntegratedChatProvider>().withdrawChatRequest(contact);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not withdraw request: $e')));
    } finally {
      if (mounted) {
        setState(() => _busyNumbers.remove(contact.normalizedPhone));
      }
    }
  }

  Future<void> _invite(SyncedContact contact) async {
    final opened = await context.read<IntegratedChatProvider>().inviteContact(
      contact.phone,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the SMS app')),
      );
    }
  }

  /// Add Contact only now — the per-row "Edit" entry point is gone (3-dot
  /// is Withdrawn-only now), but Add Contact itself wasn't asked to be
  /// removed, so this (and the AppBar button that calls it, currently
  /// commented out same as before this change) stays available.
  Future<void> _showContactSheet() async {
    final colors = context.appColors;
    final nameController = TextEditingController();
    final phoneController = TextEditingController();

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.bottomsheetbgColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) {
        return Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: 20 + MediaQuery.of(sheetContext).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              customText(
                title: 'Add Contact',
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: colors.headingColor,
              ),
              const SizedBox(height: 16),
              CustomTextFieldforAll(controller: nameController, hint: 'Name'),
              const SizedBox(height: 12),
              CustomTextFieldforAll(
                controller: phoneController,
                hint: 'Phone number',
                isNumber: true,
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: () {
                  if (nameController.text.trim().isEmpty ||
                      phoneController.text.trim().isEmpty) {
                    return;
                  }
                  // Close the keyboard before popping the sheet — closing
                  // both at once races the keyboard-resize animation
                  // against the sheet's own slide-down/dismiss animation.
                  FocusScope.of(sheetContext).unfocus();
                  Navigator.pop(sheetContext, true);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.selectedNavTabColor,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  minimumSize: const Size.fromHeight(46),
                  elevation: 0,
                ),
                child: customText(
                  title: 'Save',
                  color: colors.buttonTextColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        );
      },
    );

    final name = nameController.text.trim();
    final phone = phoneController.text.trim();
    nameController.dispose();
    phoneController.dispose();

    if (saved != true || !mounted) return;
    final ok = await context.read<IntegratedChatProvider>().addContact(
      name: name,
      phone: phone,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Contact saved'
              : 'Could not save contact — check contacts permission',
        ),
      ),
    );
  }

  String _tabLabel(_ContactsTab tab) {
    switch (tab) {
      case _ContactsTab.circle:
        return 'MyCircle';
      case _ContactsTab.phone:
        return 'Phone Contact';
    }
  }

  /// Recreates [_tabController] only when the set of available tabs
  /// actually changed (e.g. "My Circle" just appeared/disappeared) — keeps
  /// whichever tab was active if it's still available, falling back to
  /// "Phone Contact" otherwise. Lets `TabBar`/`TabBarView` swipe between
  /// tabs instead of the old manual tap-only underline.
  void _syncTabController(List<_ContactsTab> keys) {
    if (_tabController != null && _listEqualsInOrder(_tabKeys, keys)) return;
    final previousTab = _activeTab;
    _tabKeys = keys;
    final restoredIndex = keys.indexOf(previousTab);
    _tabController?.dispose();
    _tabController =
        TabController(
          length: keys.length,
          vsync: this,
          initialIndex: restoredIndex != -1
              ? restoredIndex
              : keys.indexOf(_ContactsTab.phone).clamp(0, keys.length - 1),
        )..addListener(() {
          final index = _tabController!.index;
          if (index < _tabKeys.length && _tabKeys[index] != _activeTab) {
            setState(() => _activeTab = _tabKeys[index]);
          }
        });
    _activeTab = keys[_tabController!.index];
  }

  bool _listEqualsInOrder(List<_ContactsTab> a, List<_ContactsTab> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// A query that's digits-only (phone-number-like, no letters at all) —
  /// those should only ever match Phone Contact's not-yet-on-JobCircle
  /// rows, never a name. Anything with a letter in it is a name search and
  /// behaves as before, across both tabs.
  bool _isPhoneSearchQuery(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return false;
    return RegExp(r'\d').hasMatch(trimmed) &&
        !RegExp(r'[a-zA-Z]').hasMatch(trimmed);
  }

  /// My Circle only — same case-insensitive name/phone contains check as
  /// [IntegratedChatProvider.searchContacts], just over [ChatCircleUser]
  /// instead of [SyncedContact].
  List<ChatCircleUser> _filterCircleUsers(
    List<ChatCircleUser> source,
    String query,
  ) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return source;
    return source
        .where(
          (u) =>
              u.fullName.toLowerCase().contains(q) ||
              (u.phone?.contains(q) ?? false),
        )
        .toList();
  }

  Widget _circleListView(IntegratedChatProvider provider, AppColors colors) {
    final filtered = _isPhoneSearchQuery(_query)
        // Number search: My Circle goes empty, same as before — a
        // phone-number-like query is Phone Contact's job only.
        ? const <ChatCircleUser>[]
        : _filterCircleUsers(provider.overviewConnections, _query);
    if (filtered.isEmpty) {
      return Center(
        child: customText(
          title: _query.trim().isEmpty
              ? (provider.isLoadingOverview ? 'Loading…' : 'No chats yet')
              : 'No matches',
          color: colors.subTitleColor,
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: provider.fetchConnectionsOverview,
      child: ListView(
        children: filtered.map((u) => _circleUserTile(u, colors)).toList(),
      ),
    );
  }

  Widget _contactsListView(
    _ContactsTab tab,
    IntegratedChatProvider provider,
    AppColors colors,
  ) {
    if (tab == _ContactsTab.circle) {
      return _circleListView(provider, colors);
    }
    final source = provider.phoneContacts;
    final List<SyncedContact> filtered;
    if (_isPhoneSearchQuery(_query)) {
      filtered = provider.searchContacts(source, _query);
    } else {
      filtered = provider.searchContacts(source, _query);
    }
    return filtered.isEmpty
        ? Center(
            child: customText(
              title: _query.trim().isEmpty ? 'No contacts here' : 'No matches',
              color: colors.subTitleColor,
            ),
          )
        : RefreshIndicator(
            onRefresh: provider.refreshContacts,
            child: _buildPhoneContactList(filtered, colors),
          );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Scaffold(
      backgroundColor: colors.bgColor,
      appBar: AppBar(
        titleSpacing: 0.0,
        backgroundColor: colors.appbarColor,
        elevation: 0,
        iconTheme: IconThemeData(color: colors.headingColor),
        title: Padding(
          padding: const EdgeInsets.only(right: 10),
          child: CustomTextFieldforAll(
            isGmail: true,
            controller: _searchController,
            hint: 'Search by name or number',
            isSearch: true,
          ),
        ),
        /*  actions: [
          Consumer<IntegratedChatProvider>(
            builder: (context, provider, _) => IconButton(
              tooltip: 'Refresh',
              icon: provider.isSyncingContacts
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.headingColor,
                      ),
                    )
                  : Icon(Icons.refresh, color: colors.headingColor),
              onPressed: provider.isSyncingContacts
                  ? null
                  : provider.refreshContacts,
            ),
          ),
          IconButton(
            tooltip: 'Add Contact',
            icon: Icon(Icons.person_add_alt_1, color: colors.headingColor),
            onPressed: () => _showContactSheet(),
          ),
        ], */
      ),
      body: Consumer<IntegratedChatProvider>(
        builder: (context, provider, _) {
          if (provider.isLoadingContacts && provider.contacts.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }

          // A phonebook sync with nothing in it doesn't necessarily mean
          // there's nothing to show — someone already connected with the
          // user (via [IntegratedChatProvider.overviewConnections], the
          // unified connections-overview endpoint) should still be
          // reachable here even if they aren't in this device's own
          // contacts at all.
          if (provider.contacts.isEmpty && provider.overviewConnections.isEmpty) {
            // Permission denied and "granted but this device has 0
            // contacts" are different states — conflating them into one
            // message would tell someone who already tapped "Allow" to go
            // allow access again.
            final permissionDenied = provider.contactsPermissionDenied;
            final message = permissionDenied
                ? 'Contacts permission is needed to find people you know on Job Circle'
                : 'No contacts found on this device';

            return Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    customText(
                      title: message,
                      color: colors.subTitleColor,
                      textAlign: TextAlign.center,
                    ),
                    if (permissionDenied) ...[
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: () {
                          final status = provider.contactsPermissionStatus;
                          if (status == PermissionStatus.permanentlyDenied ||
                              status == PermissionStatus.restricted) {
                            provider.openContactsSettings();
                          } else {
                            provider.refreshContacts();
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: colors.selectedNavTabColor,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          elevation: 0,
                        ),
                        child: customText(
                          title:
                              provider.contactsPermissionStatus ==
                                      PermissionStatus.permanentlyDenied ||
                                  provider.contactsPermissionStatus ==
                                      PermissionStatus.restricted
                              ? 'Open Settings'
                              : 'Allow Access',
                          color: colors.buttonTextColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }

          final hasCircle =
              provider.hasCircleContacts || provider.overviewConnections.isNotEmpty;
          final tabKeys = <_ContactsTab>[
            if (hasCircle) _ContactsTab.circle,
            _ContactsTab.phone,
          ];
          _syncTabController(tabKeys);

          return Column(
            children: [
              if (tabKeys.length > 1)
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
                  tabs: tabKeys
                      .map((tab) => Tab(text: _tabLabel(tab)))
                      .toList(),
                ),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: tabKeys
                      .map((tab) => _contactsListView(tab, provider, colors))
                      .toList(),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildPhoneContactList(
    List<SyncedContact> filtered,
    AppColors colors,
  ) {
    final registered = filtered
        .where((c) => c.relationship != ContactRelationship.notRegistered)
        .toList();
    final notRegistered = filtered
        .where((c) => c.relationship == ContactRelationship.notRegistered)
        .toList();

    var avatarIndex = 0;
    return ListView(
      children: [
        if (registered.isNotEmpty) ...[
          _sectionHeader('Add to MyCircle', colors),
          ...registered.map(
            (c) => _contactTile(
              c,
              colors,
              showPhone: false,
              avatarColorIndex: avatarIndex++,
            ),
          ),
        ],
        if (notRegistered.isNotEmpty) ...[
          _sectionHeader('Invite to Job Circle', colors),
          ...notRegistered.map(
            (c) => _contactTile(c, colors, avatarColorIndex: avatarIndex++),
          ),
        ],
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _sectionHeader(String title, AppColors colors) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
    child: customText(
      title: title,
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: colors.subTitleColor,
    ),
  );

  Widget _avatarInitial(String label, AppColors colors) => customText(
    title: label.isNotEmpty ? label[0].toUpperCase() : '?',
    color: colors.chatIconColor,
    fontWeight: FontWeight.bold,
  );

  /// Photo if present, else a gender icon, else the plain initial — shared
  /// by My Circle (own tile below) and used directly here by Phone
  /// Contact's own avatar helpers.
  Widget _genderFallbackAvatarFor({
    required String? gender,
    required String label,
    required AppColors colors,
    double size = 40,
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

  Widget _circleUserAvatarContent(ChatCircleUser user, AppColors colors) {
    final avatar = user.profileImageUrl;
    if (avatar == null || avatar.isEmpty) {
      return _genderFallbackAvatarFor(
        gender: user.gender,
        label: user.fullName,
        colors: colors,
      );
    }
    // backgroundImage has no error-widget fallback — a dead/forbidden URL
    // (this backend returns some as private S3 keys) would just leave a
    // blank circle instead of recovering. Image.network's own errorBuilder,
    // clipped into the circle, actually recovers.
    return ClipOval(
      child: Image.network(
        "${GlobalConstants.Image_url}$avatar",
        width: 40,
        height: 40,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _genderFallbackAvatarFor(
          gender: user.gender,
          label: user.fullName,
          colors: colors,
        ),
      ),
    );
  }

  /// My Circle only — profile headline, else latest experience ("role ||
  /// company"), else latest education ("degree from university"), else
  /// nothing.
  Widget? _circleUserBioLine(ChatCircleUser user, AppColors colors) {
    final text = user.bioLine;
    if (text == null || text.isEmpty) return null;
    return customText(
      title: text,
      fontSize: 12,
      color: colors.subTitleColor,
      maxlines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }

  /// My Circle row, sourced from [IntegratedChatProvider.overviewConnections]
  /// (the unified connections-overview endpoint) instead of the
  /// device-contacts sync [_contactTile] below reads for Phone Contact —
  /// so someone connected with the user shows up here even if they aren't
  /// in this device's own phonebook at all.
  Widget _circleUserTile(ChatCircleUser user, AppColors colors) {
    return ListTile(
      onTap: () => _openCircleUserProfile(user, colors),
      leading: CircleAvatar(
        backgroundColor: colors.chatIconColor?.withValues(alpha: 0.15),
        child: _circleUserAvatarContent(user, colors),
      ),
      title: customText(
        title: user.fullName,
        fontWeight: FontWeight.w600,
        color: colors.headingColor,
      ),
      subtitle: _circleUserBioLine(user, colors),
      trailing: _circleUserChatButton(user),
    );
  }

  Widget _contactTile(
    SyncedContact contact,
    AppColors colors, {
    bool showPhone = true,
    int avatarColorIndex = 0,
  }) {
    final busy = _busyNumbers.contains(contact.normalizedPhone);
    // Phone Contact (both the "On Job Circle" and "Invite to Job Circle"
    // sections) shows the name exactly as saved in the device's own
    // phonebook.
    final displayName = contact.displayName.isNotEmpty
        ? contact.displayName
        : contact.label;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor:
            _phoneAvatarColors[avatarColorIndex % _phoneAvatarColors.length]
                .withValues(alpha: 0.25),
        child: _avatarInitial(displayName, colors),
      ),
      title: customText(
        title: displayName,
        fontWeight: FontWeight.w600,
        color: colors.headingColor,
      ),
      subtitle: showPhone
          ? customText(
              title: contact.phone,
              fontSize: 12,
              color: colors.subTitleColor,
            )
          : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            _actionFor(contact, colors),
          // Only a pending outgoing request has anything to act on here —
          // every other state's action button already says everything
          // there is to say (Chat / Accept / Request / Invite).
          if (!busy && contact.relationship == ContactRelationship.requestSent)
            PopupMenuButton<String>(
              icon: Icon(
                Icons.more_vert,
                color: colors.subTitleColor,
                size: 20,
              ),
              onSelected: (_) => _withdraw(contact),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'withdraw', child: Text('Withdrawn')),
              ],
            ),
        ],
      ),
    );
  }

  Widget _actionFor(SyncedContact contact, AppColors colors) {
    switch (contact.relationship) {
      case ContactRelationship.connected:
        return IconButton(
          icon: Image.asset(
            CustomAssetUrl.wschat,
            height: 22,
            width: 22,
            //color: colors.headingColor,
          ),
          onPressed: () {
            _openChat(contact);
          },
        );
      /*  _pillButton(
          'Chat',
          background: colors.selectedNavTabColor,
          textColor: colors.buttonTextColor,
          onTap: () => _openChat(contact),
        ); */
      case ContactRelationship.requestSent:
        return _pillButton(
          'Request Sent',
          background: colors.bottomsheerCard1Color,
          textColor: colors.subTitleColor,
          onTap: null,
        );
      case ContactRelationship.requestReceived:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(
              onPressed: () => _respond(contact, accept: false),
              child: customText(
                title: 'Cancel',
                color: colors.subTitleColor,
                fontSize: 12,
              ),
            ),
            _pillButton(
              'Accept',
              background: colors.selectedNavTabColor,
              textColor: colors.buttonTextColor,
              onTap: () => _respond(contact, accept: true),
            ),
          ],
        );
      case ContactRelationship.canRequest:
        return _pillButton(
          'Connect',
          background: colors.selectedNavTabColor,
          textColor: colors.buttonTextColor,
          onTap: () => _request(contact),
        );
      case ContactRelationship.notRegistered:
        return _pillButton(
          'Invite',
          background: Colors.transparent,
          textColor: Constants.darkBlue,
          onTap: () => _invite(contact),
          outlined: true,
        );
    }
  }

  Widget _pillButton(
    String label, {
    Color? background,
    Color? textColor,
    required VoidCallback? onTap,
    bool outlined = false,
  }) {
    return SizedBox(
      height: 32,
      child: ElevatedButton(
        onPressed: onTap,
        style: ElevatedButton.styleFrom(
          backgroundColor: background,
          disabledBackgroundColor: background,
          foregroundColor: textColor,
          disabledForegroundColor: textColor,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: outlined && textColor != null
                ? BorderSide(color: textColor)
                : BorderSide.none,
          ),
        ),
        child: customText(
          title: label,
          color: textColor,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
