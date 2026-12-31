import 'package:flutter/material.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/provider/job_provider/job_page_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/chat_requests_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/integrated_chat_list_screen.dart';
import 'package:job_circle/src/widgets/custom_network_image.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:job_circle/src/widgets/text_field/custom_dynamic_text_field.dart';
import 'package:provider/provider.dart';

/// The one AppBar shared by every page that should look/behave like the
/// Jobs home tab's AppBar (currently: Jobs home tab + the standalone Home
/// screen). Everything here is identical across every caller — the
/// profile-avatar/drawer-opener leading button, the bell (chat requests)
/// and chat (inbox) icons with their live unread badges, and the overall
/// styling — this was extracted verbatim from [JobHomePage]'s previous
/// inline `AppBar`, so moving a page onto this widget must not change its
/// behavior at all.
///
/// Only the search field varies per page: pass in that page's own
/// [searchController]/[searchFocusNode]/[onSearchChanged] plus, if that
/// page searches something other than jobs, its own [searchHint] /
/// [dynamicHintWords] / [staticHintPrefix] (these three are optional and
/// default to the Jobs home tab's exact current wording, so existing
/// callers don't need to pass them).
class HomeAppBar extends StatelessWidget implements PreferredSizeWidget {
  final GlobalKey<ScaffoldState> scaffoldKey;
  final TextEditingController searchController;
  final FocusNode? searchFocusNode;
  final String searchHint;
  final ValueChanged<String> onSearchChanged;
  final List<String>? dynamicHintWords;
  final String? staticHintPrefix;

  const HomeAppBar({
    super.key,
    required this.scaffoldKey,
    required this.searchController,
    required this.searchHint,
    required this.onSearchChanged,
    this.searchFocusNode,
    this.dynamicHintWords,
    this.staticHintPrefix,
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final customColors = Theme.of(context).extension<AppColors>()!;
    final userData = context.watch<JobProvider>().userData;

    return AppBar(
      elevation: 0,
      backgroundColor: customColors.appbarColor,
      titleSpacing: 0,
      leading: IconButton(
        onPressed: () => scaffoldKey.currentState?.openDrawer(),
        icon: CircleAvatar(
          radius: 30,
          backgroundColor: Constants.white,
          child: CircleAvatar(
            radius: 28,
            backgroundColor: customColors.circlebgColor,
            backgroundImage:
                userData?.userProfilePic != null &&
                    userData?.userProfilePic != " " &&
                    userData!.userProfilePic != "" &&
                    userData.userProfilePic != "null"
                ? NetworkImage(
                    "${GlobalConstants.Image_url}${userData.userProfilePic}",
                  )
                : userData?.userGender == "Male"
                ? const AssetImage(CustomAssetUrl.maleicon) as ImageProvider
                : userData?.userGender == "Female"
                ? const AssetImage(CustomAssetUrl.femalicon) as ImageProvider
                : NetworkImage(CustomIconUrl.usericon),
          ),
        ),
      ),
      title: Padding(
        padding: const EdgeInsets.only(right: 10),
        child: DynamicHintTextField(
          focusNode: searchFocusNode,
          isGmail: true,
          onChanged: onSearchChanged,
          controller: searchController,
          hint: searchHint,
          dynamicHintWords: dynamicHintWords,
          staticHintPrefix: staticHintPrefix,
        ),
      ),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 12, left: 8),
          child: Row(
            children: [
              Consumer<IntegratedChatProvider>(
                builder: (context, provider, _) => InkWell(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const ChatRequestsScreen(),
                      ),
                    );
                  },
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      CustomNetworkImage(
                        height: 20,
                        width: 20,
                        imageUrl: CustomIconUrl.bellicon,
                        defaultIcon: Icons.notifications_outlined,
                        color: customColors.orangeLine,
                      ),
                      if (provider.pendingRequestCount > 0)
                        Positioned(
                          top: -4,
                          right: -6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 1,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: customColors.orangeLine,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            constraints: const BoxConstraints(minWidth: 12),
                            child: customText(
                              title: provider.pendingRequestCount > 99
                                  ? '99+'
                                  : '${provider.pendingRequestCount}',
                              fontSize: 6,
                              color: Colors.white,
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 20),
              Consumer<IntegratedChatProvider>(
                builder: (context, provider, _) => InkWell(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const IntegratedChatListScreen(),
                      ),
                    );
                  },
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      Image.asset(CustomAssetUrl.wschat, height: 24),
                      if (provider.totalUnreadCount > 0)
                        Positioned(
                          top: -4,
                          right: -6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 1,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: customColors.orangeLine,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            constraints: const BoxConstraints(minWidth: 12),
                            child: customText(
                              title: provider.totalUnreadCount > 99
                                  ? '99+'
                                  : '${provider.totalUnreadCount}',
                              fontSize: 6,
                              color: Colors.white,
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
