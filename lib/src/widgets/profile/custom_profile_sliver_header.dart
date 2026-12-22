import 'package:flutter/material.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/user_profile/user_model.dart';
import 'package:job_circle/src/provider/job_provider/job_page_provider.dart';
import 'package:job_circle/src/provider/user_profile/user_profile_provider.dart';
import 'package:job_circle/src/services/navigation/navigation_services.dart';
import 'package:job_circle/src/utils/upload_file.dart';
import 'package:job_circle/src/widgets/custom_network_image.dart';
import 'package:job_circle/src/widgets/profile/custom_cover_photo.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

/// Collapsing cover-photo header for [UserProfile] — replaces the old plain
/// [CustomAppBar] + the cover/avatar block that used to live at the top of
/// [CustomBasicInfoContainer]. Name + subheadline now live here too (right
/// under the avatar, collapsing into the pinned mini header) instead of in
/// the normal scrolling body, so they don't scroll away separately from the
/// mini copy already shown once collapsed. Location, connection count, and
/// the edit icon stay in the body, untouched.
class CustomProfileSliverHeaderDelegate extends SliverPersistentHeaderDelegate {
  /// Avatar circle's vertical overlap into the cover photo — add to the raw
  /// cover photo height (plus [nameBlockHeight]) to get the `expandedHeight`
  /// this delegate needs as its `maxExtent`.
  static const double avatarOverlap = 40.0;

  /// Extra space reserved below the avatar for the name + subheadline block
  /// — also required when computing `expandedHeight` from the raw cover
  /// photo height. Use this when [subHeadlineText] is non-empty.
  static const double nameBlockHeight = 54.0;

  /// Same as [nameBlockHeight] but for profiles with no subheadline to show
  /// — avoids reserving blank space where the subheadline line would have
  /// been.
  static const double nameOnlyBlockHeight = 34.0;

  final ProfileProvider profileProvider;
  final double coverHeight;
  final double expandedHeight;
  final double collapsedHeight;
  final double topPadding;
  final bool isSearching;
  final TextEditingController searchController;
  final VoidCallback onToggleSearch;
  final VoidCallback onCloseSearch;

  CustomProfileSliverHeaderDelegate({
    required this.profileProvider,
    required this.coverHeight,
    required this.expandedHeight,
    required this.collapsedHeight,
    required this.topPadding,
    required this.isSearching,
    required this.searchController,
    required this.onToggleSearch,
    required this.onCloseSearch,
  });

  @override
  double get maxExtent => expandedHeight;

  @override
  double get minExtent => collapsedHeight;

  String _subHeadlineText() => subHeadlineText(profileProvider.profile);

  /// Same fallback chain as the instance method above, exposed statically so
  /// callers (e.g. [UserProfile] computing `expandedHeight`) can check
  /// whether a profile will show a subheadline without duplicating the logic.
  static String subHeadlineText(ProfileModel? profile) {
    if (profile == null) return '';
    if (profile.profileHeadline != null &&
        profile.profileHeadline!.isNotEmpty &&
        profile.profileHeadline != 'null') {
      return profile.profileHeadline!;
    }
    if (profile.experiences != null && profile.experiences!.isNotEmpty) {
      final exp = profile.experiences!.first;
      return '${exp.jobTitle} at ${exp.companyName}';
    }
    if (profile.educationDetails != null &&
        profile.educationDetails!.isNotEmpty) {
      final edu = profile.educationDetails!.first;
      return '${edu.degreeSpc} from ${edu.university}';
    }
    return '';
  }

  ImageProvider _avatarImage() {
    final profile = profileProvider.profile;
    final pic = profile?.profilePic;
    if (pic != null && pic != ' ' && pic != 'null') {
      return NetworkImage('${GlobalConstants.Image_url}$pic');
    }
    if (profile?.gender == 'Male')
      return const AssetImage(CustomAssetUrl.maleicon);
    if (profile?.gender == 'Female') {
      return const AssetImage(CustomAssetUrl.femalicon);
    }
    return NetworkImage(CustomIconUrl.usericon);
  }

  bool get _hasProfilePic {
    final pic = profileProvider.profile?.profilePic;
    return pic != null && pic != ' ' && pic != 'null';
  }

  void _openFullAvatar(BuildContext context) {
    if (!_hasProfilePic) return;
    final jobProvider = Provider.of<JobProvider>(context, listen: false);
    showDialog(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                backgroundColor: Constants.themeBgColor,
                radius: MediaQuery.of(dialogContext).size.height / 6,
                backgroundImage: _avatarImage(),
              ),
              CircleAvatar(
                backgroundColor: Colors.white,
                child: IconButton(
                  onPressed: () async {
                    NavigationService.pop();
                    await profileProvider.deleteProfilePic(
                      profileProvider.profile!,
                    );
                    jobProvider.fetchJobs(applyCityFilter: true);
                  },
                  icon: CustomNetworkImage(
                    imageUrl: CustomIconUrl.deleteicon,
                    defaultIcon: Icons.cast_for_education,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _uploadAvatar(BuildContext context) async {
    final jobProvider = Provider.of<JobProvider>(context, listen: false);
    final fileUploader = FileUploader();
    final data = await fileUploader.uploadFile(context, [
      'jpeg',
      'jpg',
      'png',
    ], 'profile_pic');
    if (data != null) {
      await profileProvider.updateProfilePic(profileProvider.profile!, data);
      jobProvider.fetchJobs(applyCityFilter: true);
    }
  }

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final colors = context.appColors;
    final collapseRange = (maxExtent - minExtent).clamp(1.0, double.infinity);
    final t = (shrinkOffset / collapseRange).clamp(0.0, 1.0);
    final avatarSize = 90.0;
    final overlap = avatarOverlap;
    final name = profileProvider.profile == null
        ? ''
        : '${profileProvider.profile!.firstName ?? ''} ${profileProvider.profile!.lastName ?? ''}'
              .trim();
    final subtitle = _subHeadlineText();
    final iconColor =
        Color.lerp(Colors.white, colors.subtitleTextColor, t) ?? Colors.white;
    final collapsedNameColor =
        Color.lerp(Colors.white, colors.headingColor, t) ?? Colors.white;
    final collapsedSubtitleColor =
        Color.lerp(Colors.white70, colors.subtitleTextColor, t) ??
        Colors.white70;
    // Search box: stays fully transparent over the cover photo (expanded)
    // and only picks up the themed solid look once the cover photo has
    // scrolled away and the appbar is collapsed.
    final searchBoxColor = Color.lerp(
      Colors.transparent,
      colors.surfaceColor ?? colors.bgColor ?? Colors.white,
      t,
    );
    final searchBorderColor = Color.lerp(
      Colors.white.withValues(alpha: 0.5),
      (colors.subtitleTextColor ?? Colors.grey).withValues(alpha: 0.4),
      t,
    );
    final searchTextColor =
        Color.lerp(
          Colors.white,
          colors.textfieldTextColor ?? colors.headingColor,
          t,
        ) ??
        Colors.white;
    final searchHintColor =
        Color.lerp(Colors.white70, colors.subtitleTextColor, t) ??
        Colors.white70;

    return SizedBox(
      height: maxExtent,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // ---- Expanded: cover photo + centered overlapping avatar ----
          // Fades out completely as the user scrolls, instead of staying
          // visually frozen behind the pinned top bar (the Sliver only
          // clips this box from the bottom as it shrinks, so without the
          // fade the cover photo's top slice would otherwise look stuck).
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Opacity(
              opacity: 1 - t,
              child: CustomCoverPhotoContainer(
                profileProvider: profileProvider,
                height: coverHeight,
              ),
            ),
          ),
          // Top/bottom scrim so the Back/Search/Settings icons (and the
          // status bar icons drawn over this same area) stay legible
          // whether the cover photo underneath is bright or dark.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: coverHeight,
            child: Opacity(
              opacity: 1 - t,
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.38),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.6],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: coverHeight - overlap,
            left: 0,
            right: 0,
            child: Center(
              child: Opacity(
                opacity: 1 - t,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => _hasProfilePic
                      ? _openFullAvatar(context)
                      : _uploadAvatar(context),
                  child: Stack(
                    children: [
                      Container(
                        //  padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: colors.bgColor,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: colors.darkBlue ?? const Color(0xFF1877F2),
                            width: 2.5,
                          ),
                        ),
                        child: CircleAvatar(
                          backgroundColor: Constants.borderColor,
                          radius: avatarSize / 2,
                          backgroundImage: _avatarImage(),
                        ),
                      ),
                      // Only shown when there's no real profile photo yet —
                      // once one is set, tapping the avatar opens it instead
                      // of uploading, so this "add" affordance goes away.
                      if (!_hasProfilePic)
                        const Positioned(
                          right: 4,
                          bottom: 4,
                          child: IgnorePointer(
                            child: CircleAvatar(
                              radius: 9,
                              backgroundColor: Colors.white,
                              child: CircleAvatar(
                                radius: 8,
                                backgroundColor: Colors.white,
                                child: Icon(
                                  Icons.add_circle_outlined,
                                  size: 15,
                                  color: Constants.themeBgColor,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // ---- Name + subheadline, directly under the avatar — collapses
          // into the pinned mini header below instead of living separately
          // in the scrolling body. ----
          Positioned(
            top: coverHeight - overlap + avatarSize + 8,
            left: 16,
            right: 16,
            child: Opacity(
              opacity: 1 - t,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: customText(
                          title: name,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: colors.headingColor,
                          textAlign: TextAlign.center,
                          maxlines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (profileProvider.profile?.isUserVerified == true)
                        Padding(
                          padding: const EdgeInsets.only(left: 5),
                          child: Image.asset(
                            CustomAssetUrl.verifyIcon,
                            height: 18,
                            color: colors.darkBlue,
                          ),
                        ),
                    ],
                  ),
                  if (subtitle.isNotEmpty &&
                      subtitle != 'null' &&
                      subtitle != "")
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: customText(
                        title: subtitle,
                        fontSize: 13,
                        fontWeight: FontWeight.normal,
                        color: colors.headingColor,
                        textAlign: TextAlign.center,
                        maxlines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            ),
          ),
          // ---- Pinned top bar: Back + Search/Settings (or inline search),
          // with the collapsed mini avatar/name/subtitle fading in as the
          // cover photo scrolls away. ----
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: minExtent,
            child: Container(
              padding: EdgeInsets.only(top: topPadding),
              color: Color.lerp(
                Colors.transparent,
                colors.appbarColor ?? Colors.black,
                t,
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(Icons.arrow_back, color: iconColor),
                    onPressed: () => NavigationService.pop(),
                  ),
                  if (isSearching)
                    Expanded(
                      child: Container(
                        height: 36,
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: searchBoxColor,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: searchBorderColor!),
                        ),
                        child: Center(
                          child: TextField(
                            controller: searchController,
                            autofocus: true,
                            style: TextStyle(
                              color: searchTextColor,
                              fontSize: 14,
                            ),
                            cursorColor: searchTextColor,
                            decoration: InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              hintText: 'Search',
                              hintStyle: TextStyle(color: searchHintColor),
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    Expanded(
                      child: ClipRect(
                        child: Opacity(
                          opacity: t,
                          child: t < 0.2
                              ? const SizedBox.shrink()
                              : Row(
                                  children: [
                                    Container(
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color:
                                              colors.darkBlue ??
                                              const Color(0xFF1877F2),
                                          width: 1.1,
                                        ),
                                      ),
                                      child: CircleAvatar(
                                        radius: 16,
                                        backgroundColor: Constants.borderColor,
                                        backgroundImage: _avatarImage(),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          customText(
                                            title: name,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: collapsedNameColor,
                                            maxlines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          if (subtitle.isNotEmpty &&
                                              subtitle != 'null' &&
                                              subtitle != "")
                                            customText(
                                              title: subtitle,
                                              fontSize: 11,
                                              color: collapsedSubtitleColor,
                                              maxlines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                    ),
                  if (isSearching)
                    IconButton(
                      icon: Icon(Icons.close, color: iconColor),
                      onPressed: onCloseSearch,
                    )
                  else ...[
                    /*  InkWell(
                      onTap: onToggleSearch,
                      child: CircleAvatar(
                        radius: 15,
                        backgroundColor: Colors.black54,
                        child: Icon(
                          Icons.search,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                    ), */
                    /* IconButton(
                      icon: CustomNetworkImage(
                        imageUrl: CustomIconUrl.settingicon,
                        defaultIcon: Icons.settings_outlined,
                        color: iconColor,
                      ),
                      onPressed: () {
                        NavigationService.push(
                          SettingHomePage(profile: profileProvider.profile!),
                        );
                      },
                    ), */
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant CustomProfileSliverHeaderDelegate oldDelegate) {
    // `oldDelegate.profileProvider` and `profileProvider` are the same
    // singleton ChangeNotifier instance (not a per-build snapshot), so
    // comparing `oldDelegate.profileProvider.profile != profileProvider
    // .profile` always reads the *same* current value on both sides and
    // never detects a change — meaning a new avatar/cover photo (or any
    // other profile field) never actually repainted this header until the
    // whole page was torn down and rebuilt from scratch (e.g. by
    // navigating away and back). Since this header is only ever rebuilt
    // when [UserProfile]'s own Consumer already decided something relevant
    // changed, it's safe — and correct — to just always rebuild here too.
    return true;
  }
}
