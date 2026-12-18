// ignore_for_file: unused_field, must_be_immutable

import 'package:flutter/material.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/provider/user_profile/user_profile_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/connections_overview_screen.dart';
import 'package:job_circle/src/services/navigation/navigation_services.dart';
import 'package:job_circle/src/widgets/custom_network_image.dart';
import 'package:job_circle/src/widgets/profile/profile_edit.dart/profile_basic_info_edit.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';

/// Location / connection count / edit icon — the part of the profile header
/// that stays in the normal scrolling body. The cover photo, avatar, name,
/// and subheadline used to live right above this in the same widget; they
/// now live in [CustomProfileSliverHeaderDelegate] (a collapsing sliver
/// header above the scroll view) instead, so they can go edge-to-edge and
/// collapse with scrolling without also scrolling away separately here.
class CustomBasicInfoContainer extends StatelessWidget {
  final ProfileProvider profileProvider;

  const CustomBasicInfoContainer({super.key, required this.profileProvider});
  final bool _localLoading = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final profile = profileProvider.profile;

    return Container(
      decoration: BoxDecoration(color: colors.bgColor),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          /// ---------------- Profile Info Section ----------------
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const SizedBox(width: 20), // placeholder for left space
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Name + subheadline now live in the collapsing cover
                    // header above (CustomProfileSliverHeaderDelegate) —
                    // they stay there through scroll instead of also
                    // scrolling away here.
                    if (profile?.userLocation != null) ...[
                      customText(
                        title: capitalizeFirstLetter(
                          formatLocality(profile!.userLocation.toString()),
                        ),
                        softwrap: true,
                        maxlines: 3,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: colors.subTitleColor,
                      ),
                    ],
                    if (profile?.connectionCount != null &&
                        profile!.connectionCount! > 0) ...[
                      SizedBox(height: 10),
                      InkWell(
                        onTap: () {
                          NavigationService.push(
                            const ConnectionsOverviewScreen(),
                          );
                        },
                        child: customText(
                          title: '${profile.connectionCount} Connection',
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          fontStyle: FontStyle.italic,
                          color: colors.darkBlue,
                          textAlign: TextAlign.center,
                          maxlines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              InkWell(
                onTap: () {
                  profileProvider.assignDataFromModelToController();
                  NavigationService.push(ProfileBasicInforEdit());
                },
                child: Container(
                  margin: const EdgeInsets.only(right: 10),
                  child: CustomNetworkImage(
                    imageUrl: CustomIconUrl.editicon,
                    defaultIcon: Icons.cast_for_education,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String capitalizeFirstLetter(String? text) {
    if (text == null || text.isEmpty) {
      return '';
    }
    return text[0].toUpperCase() + text.substring(1);
  }

  String formatLocality(String locality) {
    List<String> parts = locality.split(',');
    if (parts.length >= 2) {
      String part1 = parts[0].trim();
      String part2 = parts[1].trim();
      return '$part1, $part2';
    }
    return locality;
  }
}
