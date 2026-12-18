import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/user_profile/user_model.dart';
import 'package:job_circle/src/screen/integrated_chat/chatprofile/chat_profile_sections.dart';
import 'package:job_circle/src/services/navigation/navigation_services.dart';
import 'package:job_circle/src/services/user_services/user_services.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';

class ConnectionProfileScreen extends StatefulWidget {
  final Widget? actionButton;

  /// The profile being viewed — this screen's entire header and body are
  /// driven by this user's full profile (`GET /api/v1/users/{userId}`),
  /// fetched fresh here rather than from any summary passed in.
  final int? userId;

  /// The signed-in (viewing) user's id — passed through to the fetch as
  /// `mutualWithUserId`/`viewerUserId` so the backend can compute this
  /// profile's connection/mutual-connection counts relative to them.
  final int? anotherUserId;

  const ConnectionProfileScreen({
    super.key,
    this.actionButton,
    this.userId,
    this.anotherUserId,
  });

  @override
  State<ConnectionProfileScreen> createState() =>
      _ConnectionProfileScreenState();
}

class _ConnectionProfileScreenState extends State<ConnectionProfileScreen> {
  ProfileModel? _fetchedProfile;
  bool _isLoadingProfile = false;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    final userId = widget.userId;
    if (userId != null && userId > 0) {
      _isLoadingProfile = true;
      UserServices.getUserDetailById(
            userId,
            anotherUserId: widget.anotherUserId,
          )
          .then((value) {
            if (!mounted) return;
            setState(() {
              _fetchedProfile = value;
              _isLoadingProfile = false;
            });
          })
          .catchError((_) {
            if (!mounted) return;
            setState(() => _isLoadingProfile = false);
          });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// If the user lets go mid-collapse (neither fully expanded nor fully
  /// collapsed), snap the cover header the rest of the way to whichever
  /// end it's closer to, instead of leaving it stuck half-collapsed.
  bool _onHeaderScrollEnd(
    ScrollEndNotification notification,
    double collapseRange,
  ) {
    if (!_scrollController.hasClients || collapseRange <= 0) return false;
    final offset = _scrollController.offset;
    if (offset > 0 && offset < collapseRange) {
      final target = offset < collapseRange / 2 ? 0.0 : collapseRange;
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
    return false;
  }

  int get _connectionCount => _fetchedProfile?.connectionCount ?? 0;
  int get _mutualConnectionCount => _fetchedProfile?.mutualConnectionCount ?? 0;

  double _responsiveAvatarSize(double screenWidth) {
    return (screenWidth * 0.24).clamp(78.0, 108.0);
  }

  double _responsiveBannerHeight(double avatarSize) {
    return (avatarSize * 1.15).clamp(96.0, 128.0);
  }

  double _responsiveScale(BuildContext context, double screenWidth) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final widthScale = (screenWidth / 375.0).clamp(0.88, 1.15);
    return (widthScale / textScale.clamp(0.85, 1.35)).clamp(0.75, 1.12);
  }

  Widget _genderFallbackAvatar(double size, AppColors colors) {
    final gender = _fetchedProfile?.gender?.trim().toLowerCase();
    final ringColor = colors.darkBlue ?? const Color(0xFF1877F2);
    if (gender == 'male') {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: ringColor, width: 2.5),
        ),
        child: ClipOval(
          child: Image(
            image: const AssetImage(CustomAssetUrl.maleicon),
            width: size,
            height: size,
            fit: BoxFit.cover,
          ),
        ),
      );
    }
    if (gender == 'female') {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: ringColor, width: 2.5),
        ),
        child: ClipOval(
          child: Image(
            image: const AssetImage(CustomAssetUrl.femalicon),
            width: size,
            height: size,
            fit: BoxFit.cover,
          ),
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors.bgColor ?? Colors.white,
        border: Border.all(color: ringColor, width: 2.5),
      ),
      child: Icon(Icons.person, size: size * 0.62, color: ringColor),
    );
  }

  Widget _avatar(double size, AppColors colors) {
    final avatar = _fetchedProfile?.profilePic?.trim();
    if (avatar == null ||
        avatar.isEmpty ||
        avatar == 'null' ||
        avatar == 'NULL') {
      return _genderFallbackAvatar(size, colors);
    }
    final resolvedUrl =
        avatar.startsWith('http://') || avatar.startsWith('https://')
        ? avatar
        : '${GlobalConstants.Image_url}$avatar';
    final ringColor = colors.darkBlue ?? const Color(0xFF1877F2);

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: ringColor, width: 2.5),
      ),
      child: ClipOval(
        child: Image.network(
          resolvedUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _genderFallbackAvatar(size, colors),
        ),
      ),
    );
  }

  /// Same fallback chain as the user's own profile page's subheadline:
  /// headline, else latest experience ("job title at company"), else
  /// latest education ("degree from university").
  String _subHeadlineText() {
    final profile = _fetchedProfile;
    if (profile == null) return '';
    final headline = profile.profileHeadline?.trim();
    if (headline != null && headline.isNotEmpty && headline != 'null') {
      return headline;
    }
    final experiences = profile.experiences;
    if (experiences != null && experiences.isNotEmpty) {
      final exp = experiences.first;
      return "${exp.jobTitle ?? ''} at ${exp.companyName ?? ''}".trim();
    }
    final education = profile.educationDetails;
    if (education != null && education.isNotEmpty) {
      final edu = education.first;
      return "${edu.degreeSpc ?? ''} from ${edu.university ?? ''}".trim();
    }
    return '';
  }

  String _capitalizeFirstLetter(String text) {
    if (text.isEmpty) return '';
    return text[0].toUpperCase() + text.substring(1);
  }

  String _formatLocality(String locality) {
    final parts = locality.split(',');
    if (parts.length >= 2) {
      return '${parts[0].trim()}, ${parts[1].trim()}';
    }
    return locality;
  }

  /// The viewed user's cover photo as the banner background when they have
  /// one; otherwise just the existing plain banner color, unchanged.
  Widget _coverBanner(double height, Color fallbackColor) {
    final coverUrl = _fetchedProfile?.coverPhotoUrl?.trim();
    final hasCover =
        coverUrl != null &&
        coverUrl.isNotEmpty &&
        coverUrl != 'null' &&
        coverUrl != 'NULL';
    if (!hasCover) {
      return Container(
        width: double.infinity,
        height: height,
        color: fallbackColor,
      );
    }
    final resolvedUrl =
        coverUrl.startsWith('http://') || coverUrl.startsWith('https://')
        ? coverUrl
        : '${GlobalConstants.Image_url}$coverUrl';
    return SizedBox(
      width: double.infinity,
      height: height,
      child: Image.network(
        resolvedUrl,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Container(
          width: double.infinity,
          height: height,
          color: fallbackColor,
        ),
      ),
    );
  }

  Widget? _locationLine(AppColors colors, double scale) {
    final location = _fetchedProfile?.userLocation?.trim();
    if (location == null ||
        location.isEmpty ||
        location == 'null' ||
        location == 'NULL') {
      return null;
    }
    final text = _capitalizeFirstLetter(_formatLocality(location));
    if (text.isEmpty) return null;

    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.location_on, size: 14 * scale, color: colors.subTitleColor),
        const SizedBox(width: 3),
        Flexible(
          child: customText(
            title: text,
            softwrap: true,
            maxlines: 2,
            fontSize: 13 * scale,
            fontWeight: FontWeight.w500,
            color: colors.subTitleColor,
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final subHeadlineText = _subHeadlineText();

    // Reference image ke hisaab se top bar aur header banner ka matching grey tone
    final headerSurfaceColor =
        colors.bottomsheerCard1Color ?? const Color(0xFFB3B3B3);
    final headerTextColor = headerSurfaceColor.computeLuminance() > 0.5
        ? Colors.black87
        : Colors.white;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: colors.bgColor,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth > 0
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
            final scale = _responsiveScale(context, width);
            final avatarSize = _responsiveAvatarSize(width);
            final bannerHeight = _responsiveBannerHeight(avatarSize);
            final overlap = avatarSize * 0.45;
            final horizontalPad = (width * 0.06).clamp(16.0, 32.0);
            final locationLine = _locationLine(colors, scale);
            final verifiedColor = colors.darkBlue ?? const Color(0xFF1877F2);
            final name = _fetchedProfile == null
                ? ''
                : '${_fetchedProfile!.firstName ?? ''} ${_fetchedProfile!.lastName ?? ''}'
                      .trim();
            final topPadding = MediaQuery.of(context).padding.top;
            final collapsedHeight = kToolbarHeight + topPadding;
            final expandedHeight =
                bannerHeight +
                overlap +
                _ConnectionCoverHeaderDelegate.nameBlockHeight;

            return NotificationListener<ScrollEndNotification>(
              onNotification: (notification) => _onHeaderScrollEnd(
                notification,
                expandedHeight - collapsedHeight,
              ),
              child: CustomScrollView(
              controller: _scrollController,
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _ConnectionCoverHeaderDelegate(
                    expandedHeight: expandedHeight,
                    collapsedHeight: collapsedHeight,
                    topPadding: topPadding,
                    coverHeight: bannerHeight,
                    overlap: overlap,
                    avatarSize: avatarSize,
                    coverBanner: _coverBanner(bannerHeight, headerSurfaceColor),
                    avatarBuilder: (size) => _avatar(size, colors),
                    name: name,
                    subtitle: subHeadlineText,
                    isVerified: _fetchedProfile?.isUserVerified == true,
                    verifiedColor: verifiedColor,
                    colors: colors,
                    headerSurfaceColor: headerSurfaceColor,
                    headerTextColor: headerTextColor,
                  ),
                ),
                SliverToBoxAdapter(
                  child: SafeArea(
                    top: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        SizedBox(height: 6 * scale),
                        if (_fetchedProfile == null && _isLoadingProfile)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 12),
                            child: CircularProgressIndicator(),
                          )
                        else ...[
                          // Name + subheadline now live in the collapsing
                          // cover header above (_ConnectionCoverHeaderDelegate)
                          // — they stay there through scroll instead of also
                          // scrolling away here.
                          if (locationLine != null) ...[
                            SizedBox(height: 6 * scale),
                            Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: horizontalPad,
                              ),
                              child: locationLine,
                            ),
                          ],
                          SizedBox(height: 8 * scale),
                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: horizontalPad,
                            ),
                            child: customText(
                              title: '$_connectionCount Connection',
                              fontSize: 12 * scale,
                              fontWeight: FontWeight.bold,
                              color: verifiedColor,
                              textAlign: TextAlign.center,
                              fontStyle: FontStyle.italic,
                              maxlines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          SizedBox(height: 2 * scale),
                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: horizontalPad,
                            ),
                            child: customText(
                              title:
                                  '$_mutualConnectionCount Mutual Connection',
                              fontSize: 12 * scale,
                              fontStyle: FontStyle.italic,
                              color: colors.subTitleColor,
                              textAlign: TextAlign.center,
                              maxlines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                        if (widget.actionButton != null) ...[
                          SizedBox(height: 12 * scale),
                          Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: horizontalPad,
                            ),
                            child: widget.actionButton!,
                          ),
                        ],
                        //SizedBox(height: 16 * scale),
                        if (_fetchedProfile != null)
                          ..._profileSections(colors),
                        SizedBox(height: 24 * scale),
                      ],
                    ),
                  ),
                ),
              ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// Read-only section view — mirrors the order/visibility rules of the
  /// user's own profile page, minus Career Preference (salary/notice
  /// period expectations aren't shown on someone else's connection
  /// profile) and with zero edit affordances anywhere.
  List<Widget> _profileSections(AppColors colors) {
    final data = _fetchedProfile!;
    final divider = Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Divider(color: colors.bottomsheerCard1Color, thickness: 6),
    );
    final mergedSkills = mergeChatProfileSkills(data);
    final sections = <Widget>[];

    final bio = data.bio?.trim();
    if (bio != null && bio.isNotEmpty && bio != 'null') {
      sections.add(divider);
      sections.add(ChatProfileSummarySection(bio: bio));
    }
    if (data.experiences != null && data.experiences!.isNotEmpty) {
      sections.add(divider);
      sections.add(
        ChatProfileExperienceSection(experiences: data.experiences!),
      );
    }
    if (data.educationDetails != null && data.educationDetails!.isNotEmpty) {
      sections.add(divider);
      sections.add(
        ChatProfileEducationSection(educationDetails: data.educationDetails!),
      );
    }
    if (data.certifications != null && data.certifications!.isNotEmpty) {
      sections.add(divider);
      sections.add(
        ChatProfileCertificationSection(certifications: data.certifications!),
      );
    }
    if (data.projects != null && data.projects!.isNotEmpty) {
      sections.add(divider);
      sections.add(ChatProfileProjectSection(projects: data.projects!));
    }
    if (data.awardsAndAchievements != null &&
        data.awardsAndAchievements!.isNotEmpty) {
      sections.add(divider);
      sections.add(
        ChatProfileAwardSection(awards: data.awardsAndAchievements!),
      );
    }
    if (mergedSkills.isNotEmpty) {
      sections.add(divider);
      sections.add(
        ChatProfileSkillChipsSection(
          title: 'Skills',
          iconUrl: CustomAssetUrl.skillicon,
          skills: mergedSkills,
        ),
      );
    }
    if (data.technicalSkills != null && data.technicalSkills!.isNotEmpty) {
      sections.add(divider);
      sections.add(
        ChatProfileSkillChipsSection(
          title: 'Technical Skills',
          iconUrl: CustomIconUrl.techSkillIcon,
          skills: data.technicalSkills!,
        ),
      );
    }
    if (data.languagesKnown != null && data.languagesKnown!.isNotEmpty) {
      sections.add(divider);
      sections.add(ChatProfileLanguageSection(languages: data.languagesKnown!));
    }
    return sections;
  }
}

/// Collapsing cover-photo header for [ConnectionProfileScreen] — same
/// fade/collapse behavior as the signed-in user's own profile header
/// ([CustomProfileSliverHeaderDelegate]), minus the search bar and
/// settings button (not present on this screen) and with zero avatar
/// edit/upload affordance (this is a read-only view of someone else's
/// profile).
class _ConnectionCoverHeaderDelegate extends SliverPersistentHeaderDelegate {
  /// Extra space reserved below the avatar for the name + subheadline
  /// block — must be added to `bannerHeight + overlap` when computing this
  /// delegate's `expandedHeight`.
  static const double nameBlockHeight = 54.0;

  final double expandedHeight;
  final double collapsedHeight;
  final double topPadding;
  final double coverHeight;
  final double overlap;
  final double avatarSize;
  final Widget coverBanner;
  final Widget Function(double size) avatarBuilder;
  final String name;
  final String subtitle;
  final bool isVerified;
  final Color verifiedColor;
  final AppColors colors;
  final Color headerSurfaceColor;
  final Color headerTextColor;

  _ConnectionCoverHeaderDelegate({
    required this.expandedHeight,
    required this.collapsedHeight,
    required this.topPadding,
    required this.coverHeight,
    required this.overlap,
    required this.avatarSize,
    required this.coverBanner,
    required this.avatarBuilder,
    required this.name,
    required this.subtitle,
    required this.isVerified,
    required this.verifiedColor,
    required this.colors,
    required this.headerSurfaceColor,
    required this.headerTextColor,
  });

  @override
  double get maxExtent => expandedHeight;

  @override
  double get minExtent => collapsedHeight;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final collapseRange = (maxExtent - minExtent).clamp(1.0, double.infinity);
    final t = (shrinkOffset / collapseRange).clamp(0.0, 1.0);
    final iconColor =
        Color.lerp(Colors.white, headerTextColor, t) ?? Colors.white;
    final collapsedTextColor =
        Color.lerp(Colors.white, headerTextColor, t) ?? Colors.white;
    final collapsedSubtitleColor =
        Color.lerp(
          Colors.white70,
          headerTextColor.withValues(alpha: 0.75),
          t,
        ) ??
        Colors.white70;

    return SizedBox(
      height: maxExtent,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // ---- Expanded: cover photo + centered overlapping avatar ----
          // Fades out completely on scroll instead of staying visually
          // stuck behind the pinned top bar (the Sliver only clips this
          // box from the bottom as it shrinks).
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Opacity(opacity: 1 - t, child: coverBanner),
          ),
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
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: colors.bgColor,
                    shape: BoxShape.circle,
                  ),
                  child: avatarBuilder(avatarSize),
                ),
              ),
            ),
          ),
          // ---- Name + subheadline, directly under the avatar — collapses
          // into the pinned mini header below instead of living separately
          // in the scrolling body. ----
          Positioned(
            top: coverHeight - overlap + avatarSize + 6 + 8,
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
                      if (isVerified)
                        Padding(
                          padding: const EdgeInsets.only(left: 5),
                          child: Image.asset(
                            CustomAssetUrl.verifyIcon,
                            height: 16,
                            color: verifiedColor,
                          ),
                        ),
                    ],
                  ),
                  if (subtitle.isNotEmpty)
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
          // ---- Pinned top bar: Back only, with the collapsed mini
          // avatar/name/subtitle fading in as the cover photo scrolls
          // away. No search/settings — this screen never had them. ----
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: minExtent,
            child: Container(
              padding: EdgeInsets.only(top: topPadding),
              color: Color.lerp(Colors.transparent, headerSurfaceColor, t),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(Icons.arrow_back, color: iconColor),
                    onPressed: () => NavigationService.pop(),
                  ),
                  Expanded(
                    child: ClipRect(
                      child: Opacity(
                        opacity: t,
                        child: t < 0.2
                            ? const SizedBox.shrink()
                            : Row(
                                children: [
                                  SizedBox(
                                    width: 32,
                                    height: 32,
                                    child: avatarBuilder(32),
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
                                          color: collapsedTextColor,
                                          maxlines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        if (subtitle.isNotEmpty)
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
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _ConnectionCoverHeaderDelegate oldDelegate) {
    return oldDelegate.name != name ||
        oldDelegate.subtitle != subtitle ||
        oldDelegate.expandedHeight != expandedHeight ||
        oldDelegate.collapsedHeight != collapsedHeight;
  }
}
