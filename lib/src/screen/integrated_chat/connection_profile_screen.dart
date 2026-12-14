import 'package:flutter/material.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/integrated_chat/connection_profile_summary.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';

class ConnectionProfileScreen extends StatelessWidget {
  final ConnectionProfileSummary profile;
  final Widget? actionButton;

  const ConnectionProfileScreen({
    super.key,
    required this.profile,
    this.actionButton,
  });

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
    final gender = profile.gender?.trim().toLowerCase();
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
    final avatar = profile.profileImageUrl?.trim();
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

  Widget? _roleLine(AppColors colors, double scale) {
    final role = profile.role?.trim() ?? '';
    final company = profile.companyName?.trim() ?? '';
    if (role.isEmpty && company.isEmpty) return null;

    final cleanRole = (role == 'null' || role == 'NULL') ? '' : role;
    final cleanCompany = (company == 'null' || company == 'NULL')
        ? ''
        : company;
    final text = [
      cleanRole,
      cleanCompany,
    ].where((s) => s.isNotEmpty).join(' - ');
    if (text.isEmpty) return null;

    return customText(
      title: text,
      fontSize: 14 * scale,
      color: colors.headingColor,
      textAlign: TextAlign.center,
      maxlines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget? _locationLine(AppColors colors, double scale) {
    final city = profile.city?.trim() ?? '';
    final state = profile.state?.trim() ?? '';
    final cleanCity = (city == 'null' || city == 'NULL') ? '' : city;
    final cleanState = (state == 'null' || state == 'NULL') ? '' : state;
    final text = [cleanCity, cleanState].where((s) => s.isNotEmpty).join(', ');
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
            fontSize: 13 * scale,
            color: colors.subTitleColor,
            textAlign: TextAlign.center,
            maxlines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _statColumn(
    String value,
    String label,
    AppColors colors,
    double scale,
  ) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            customText(
              title: value,
              fontSize: 18 * scale,
              fontWeight: FontWeight.bold,
              color: colors.headingColor,
              textAlign: TextAlign.center,
              maxlines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 3),
            customText(
              title: label,
              fontSize: 12 * scale,
              color: colors.subTitleColor,
              textAlign: TextAlign.center,
              maxlines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final headline = profile.profileHeadline?.trim();
    final hasHeadline =
        headline != null &&
        headline.isNotEmpty &&
        headline != 'null' &&
        headline != 'NULL';

    // Reference image ke hisaab se top bar aur header banner ka matching grey tone
    final headerSurfaceColor =
        colors.bottomsheerCard1Color ?? const Color(0xFFB3B3B3);
    final headerTextColor = headerSurfaceColor.computeLuminance() > 0.5
        ? Colors.black87
        : Colors.white;

    return Scaffold(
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
          final roleLine = _roleLine(colors, scale);
          final locationLine = _locationLine(colors, scale);
          final verifiedColor = colors.darkBlue ?? const Color(0xFF1877F2);

          return CustomScrollView(
            slivers: [
              SliverAppBar(
                backgroundColor: headerSurfaceColor,
                surfaceTintColor: Colors.transparent,
                elevation: 0,
                iconTheme: IconThemeData(color: headerTextColor),
                pinned: true,
                title: customText(
                  title: 'Job Circle',
                  fontSize: 16 * scale,
                  fontWeight: FontWeight.bold,
                  color: headerTextColor,
                  maxlines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              SliverToBoxAdapter(
                child: SafeArea(
                  top: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        height: bannerHeight + overlap,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              width: double.infinity,
                              height: bannerHeight,
                              color: headerSurfaceColor,
                            ),
                            Positioned(
                              top: bannerHeight - overlap,
                              left: 0,
                              right: 0,
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    color: colors.bgColor,
                                    shape: BoxShape.circle,
                                  ),
                                  child: _avatar(avatarSize, colors),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: 10 * scale),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: horizontalPad,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: customText(
                                title: profile.name,
                                fontSize: 18 * scale,
                                fontWeight: FontWeight.bold,
                                color: colors.headingColor,
                                textAlign: TextAlign.center,
                                maxlines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.verified,
                              size: 18 * scale,
                              color: verifiedColor,
                            ),
                          ],
                        ),
                      ),
                      if (roleLine != null) ...[
                        SizedBox(height: 6 * scale),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: horizontalPad,
                          ),
                          child: roleLine,
                        ),
                      ],
                      if (locationLine != null) ...[
                        SizedBox(height: 4 * scale),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: horizontalPad,
                          ),
                          child: locationLine,
                        ),
                      ],
                      if (hasHeadline) ...[
                        SizedBox(height: 12 * scale),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: (width * 0.075).clamp(18.0, 36.0),
                          ),
                          child: customText(
                            title: headline,
                            fontSize: 13 * scale,
                            color: colors.subTitleColor,
                            textAlign: TextAlign.center,
                            maxlines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                      SizedBox(height: 16 * scale),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: horizontalPad,
                        ),
                        child: customText(
                          title: '${profile.connectionCount} Connection',
                          fontSize: 15 * scale,
                          fontWeight: FontWeight.bold,
                          color: verifiedColor,
                          textAlign: TextAlign.center,
                          maxlines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      SizedBox(height: 3 * scale),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: horizontalPad,
                        ),
                        child: customText(
                          title:
                              '${profile.mutualConnectionCount} Mutual Connection',
                          fontSize: 12 * scale,
                          fontStyle: FontStyle.italic,
                          color: colors.subTitleColor,
                          textAlign: TextAlign.center,
                          maxlines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      SizedBox(height: 20 * scale),
                      Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: horizontalPad * 0.75,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _statColumn(
                              '${profile.connectionCount}',
                              'Connection',
                              colors,
                              scale,
                            ),
                            _statColumn('NA', 'Following', colors, scale),
                            _statColumn('NA', 'Follower', colors, scale),
                          ],
                        ),
                      ),
                      if (actionButton != null) ...[
                        SizedBox(height: 20 * scale),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: horizontalPad,
                          ),
                          child: actionButton!,
                        ),
                      ],
                      SizedBox(height: 24 * scale),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
