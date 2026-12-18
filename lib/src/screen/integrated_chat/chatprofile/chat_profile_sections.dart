import 'package:flutter/material.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/user_profile/user_model.dart';
import 'package:job_circle/src/utils/add_bullet_point.dart';
import 'package:job_circle/src/utils/custom_get_month.dart';
import 'package:job_circle/src/utils/utils.dart';
import 'package:job_circle/src/widgets/custom_network_image.dart';
import 'package:job_circle/src/widgets/list_tile/custom_list_tile.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:job_circle/src/widgets/text/expandable_text_widget.dart';

/// Read-only counterparts of the `custom_*.dart` profile section widgets,
/// for viewing someone else's profile (e.g. from a chat request / My
/// Circle connection) — never wired to [ProfileProvider], so there's no
/// add/edit affordance that could ever touch the signed-in user's own
/// profile data. Purely a function of whatever [ProfileModel] was fetched
/// for the OTHER user being viewed.
Widget chatProfileSectionCard(AppColors colors, {required List<Widget> children}) {
  return Container(
    padding: const EdgeInsets.only(bottom: 5, top: 5),
    margin: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      color: colors.bgColor,
      borderRadius: BorderRadius.circular(15),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
  );
}

Widget chatProfileSectionHeader(
  AppColors colors, {
  required String title,
  required String iconUrl,
  IconData defaultIcon = Icons.info_outline,
}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 14, top: 5),
    child: Row(
      children: [
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: CustomNetworkImage(
            imageUrl: iconUrl,
            defaultIcon: defaultIcon,
            color: colors.subTitleColor,
          ),
        ),
        const SizedBox(width: 5),
        customText(
          title: title,
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: colors.headingColor,
        ),
      ],
    ),
  );
}

class ChatProfileSummarySection extends StatelessWidget {
  final String bio;

  const ChatProfileSummarySection({super.key, required this.bio});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return chatProfileSectionCard(
      colors,
      children: [
        chatProfileSectionHeader(
          colors,
          title: 'Summary',
          iconUrl: CustomIconUrl.summaryicon,
          defaultIcon: Icons.cast_for_education,
        ),
        Container(
          margin: const EdgeInsets.only(right: 10),
          padding: const EdgeInsets.only(right: 4, top: 4, bottom: 4),
          child: ExpandableTextWidget(
            isSummary: true,
            initialMaxLines: 5,
            text: bio,
          ),
        ),
      ],
    );
  }
}

class ChatProfileExperienceSection extends StatelessWidget {
  final List<Experience> experiences;

  const ChatProfileExperienceSection({super.key, required this.experiences});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final sorted = [...experiences]
      ..sort((a, b) {
        final periodA = a.workingPeriod?.toLowerCase() ?? '';
        final periodB = b.workingPeriod?.toLowerCase() ?? '';
        final isPresentA = periodA.contains('present');
        final isPresentB = periodB.contains('present');
        if (isPresentA && !isPresentB) return -1;
        if (!isPresentA && isPresentB) return 1;

        int extractYear(String period) {
          final parts = period.split(' - ');
          if (parts.length < 2) return 0;
          final match = RegExp(r'\b\d{4}\b').firstMatch(parts.last);
          return match != null ? int.parse(match.group(0)!) : 0;
        }

        return extractYear(periodB).compareTo(extractYear(periodA));
      });

    return chatProfileSectionCard(
      colors,
      children: [
        chatProfileSectionHeader(
          colors,
          title: 'Experience',
          iconUrl: CustomAssetUrl.jobicon,
          defaultIcon: Icons.work_outline,
        ),
        ListView.separated(
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          separatorBuilder: (context, index) => const Padding(
            padding: EdgeInsets.symmetric(vertical: 2),
            child: Divider(thickness: 1.0),
          ),
          itemCount: sorted.length,
          itemBuilder: (context, index) {
            final data = sorted[index];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CustomNewListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 0,
                  ),
                  leading: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 4,
                      horizontal: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Constants.lightdull,
                      border: Border.all(color: Constants.lightdull),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    width: 50,
                    height: 50,
                    child:
                        (data.companyLogo != null &&
                            data.companyLogo!.isNotEmpty)
                        ? CustomNetworkImage(
                            imageUrl:
                                "${GlobalConstants.Image_url}${data.companyLogo}",
                            defaultIcon: Icons.home,
                          )
                        : CustomNetworkImage(
                            imageUrl: CustomIconUrl.companyicon,
                            defaultIcon: Icons.business,
                            color: Constants.subtitleclr,
                          ),
                  ),
                  title: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      customText(
                        title: data.jobTitle ?? "",
                        overflow: TextOverflow.ellipsis,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.headingColor,
                      ),
                      customText(
                        title: "${data.companyName ?? ""} - ${data.empType ?? ""}",
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        overflow: TextOverflow.ellipsis,
                        color: colors.headingColor,
                      ),
                    ],
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (data.workingPeriod != null && data.workingPeriod != "")
                        customText(
                          title: data.workingPeriod!
                              .split(',')
                              .map((part) => part.trim())
                              .toList()
                              .asMap()
                              .map(
                                (i, part) => i == 1
                                    ? MapEntry(i, '($part)')
                                    : MapEntry(i, part),
                              )
                              .values
                              .join(' ')
                              .replaceAll('months', 'mos'),
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: colors.subTitleColor,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (data.jobLocation != null &&
                          data.jobLocation!.isNotEmpty)
                        customText(
                          title:
                              '${data.jobLocation ?? ""} • ${data.workType ?? ""}',
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: colors.subTitleColor,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                if (data.jobRole != null && data.jobRole!.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 4),
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      color: colors.bottomsheerCard1Color,
                    ),
                    child: ExpandableTextWidget(
                      initialMaxLines: 5,
                      hangingIndentBullets: true,
                      text: BulletFormatter.formatWithBullets(data.jobRole!),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class ChatProfileEducationSection extends StatelessWidget {
  final List<EducationDetail> educationDetails;

  const ChatProfileEducationSection({super.key, required this.educationDetails});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return chatProfileSectionCard(
      colors,
      children: [
        chatProfileSectionHeader(
          colors,
          title: 'Education',
          iconUrl: CustomIconUrl.profileeducation,
          defaultIcon: Icons.school,
        ),
        ListView.separated(
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          separatorBuilder: (context, index) => const Padding(
            padding: EdgeInsets.symmetric(vertical: 2),
            child: Divider(thickness: 1.0),
          ),
          itemCount: educationDetails.length,
          itemBuilder: (context, index) {
            final data = educationDetails[index];
            return CustomNewListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 0,
              ),
              leading: Container(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                decoration: BoxDecoration(
                  color: Constants.lightdull,
                  border: Border.all(color: Constants.lightdull),
                  borderRadius: BorderRadius.circular(8),
                ),
                width: 50,
                height: 50,
                child:
                    (data.universityLogo != null &&
                        data.universityLogo!.trim().isNotEmpty)
                    ? CustomNetworkImage(
                        imageUrl:
                            "${GlobalConstants.Image_url}${data.universityLogo}",
                        defaultIcon: Icons.bungalow_outlined,
                      )
                    : CustomNetworkImage(
                        imageUrl: CustomIconUrl.universityicon,
                        defaultIcon: Icons.school,
                        color: Constants.subtitleclr,
                      ),
              ),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  customText(
                    title: data.degreeSpc ?? "",
                    overflow: TextOverflow.ellipsis,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.headingColor,
                  ),
                  customText(
                    title: data.university ?? "",
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    overflow: TextOverflow.ellipsis,
                    color: colors.headingColor,
                  ),
                ],
              ),
              subtitle: data.isCurrent == 1
                  ? customText(
                      title: "Pursuing",
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.subTitleColor,
                      overflow: TextOverflow.ellipsis,
                    )
                  : data.passingYear != null
                  ? customText(
                      title: data.passingYear.toString(),
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.subTitleColor,
                      overflow: TextOverflow.ellipsis,
                    )
                  : const SizedBox.shrink(),
            );
          },
        ),
      ],
    );
  }
}

class ChatProfileCertificationSection extends StatelessWidget {
  final List<CertificationDetailModel> certifications;

  const ChatProfileCertificationSection({super.key, required this.certifications});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    const monthMap = {
      "January": 1, "February": 2, "March": 3, "April": 4,
      "May": 5, "June": 6, "July": 7, "August": 8,
      "September": 9, "October": 10, "November": 11, "December": 12,
    };
    final sorted = [...certifications]
      ..sort((a, b) {
        final yearA = int.tryParse(a.startYear?.toString() ?? '0') ?? 0;
        final yearB = int.tryParse(b.startYear?.toString() ?? '0') ?? 0;
        if (yearA == yearB) {
          final monthA = monthMap[a.startMonth?.toString() ?? 'January'] ?? 1;
          final monthB = monthMap[b.startMonth?.toString() ?? 'January'] ?? 1;
          return monthB.compareTo(monthA);
        }
        return yearB.compareTo(yearA);
      });

    return chatProfileSectionCard(
      colors,
      children: [
        chatProfileSectionHeader(
          colors,
          title: 'Certifications',
          iconUrl: CustomIconUrl.certificateicon,
          defaultIcon: Icons.card_membership,
        ),
        ListView.separated(
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          separatorBuilder: (context, index) => const Padding(
            padding: EdgeInsets.symmetric(vertical: 2),
            child: Divider(thickness: 1.0),
          ),
          itemCount: sorted.length,
          itemBuilder: (context, index) {
            final data = sorted[index];
            return CustomNewListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: Container(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                decoration: BoxDecoration(
                  color: Constants.lightdull,
                  border: Border.all(color: Constants.lightdull),
                  borderRadius: BorderRadius.circular(8),
                ),
                width: 50,
                height: 50,
                child: (data.certLogo != null && data.certLogo!.trim().isNotEmpty)
                    ? Image.network(
                        "${GlobalConstants.Image_url}${data.certLogo}",
                        fit: BoxFit.contain,
                      )
                    : CustomNetworkImage(
                        imageUrl: CustomIconUrl.certificateiicon,
                        defaultIcon: Icons.card_membership,
                      ),
              ),
              title: Padding(
                padding: const EdgeInsets.only(right: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    customText(
                      title: (data.certificationName ?? '').toTitleCase(),
                      overflow: TextOverflow.ellipsis,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.headingColor,
                    ),
                    customText(
                      title: data.issuingOrganization ?? '',
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      overflow: TextOverflow.ellipsis,
                      color: colors.headingColor,
                    ),
                  ],
                ),
              ),
              subtitle: customText(
                title:
                    "${MonthNameConverter.getShortMonthName(data.startMonth)} - ${data.startYear}",
                fontSize: 12,
                fontWeight: FontWeight.w500,
                overflow: TextOverflow.ellipsis,
                color: colors.subTitleColor,
              ),
            );
          },
        ),
      ],
    );
  }
}

class ChatProfileProjectSection extends StatelessWidget {
  final List<ProjectModel> projects;

  const ChatProfileProjectSection({super.key, required this.projects});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return chatProfileSectionCard(
      colors,
      children: [
        chatProfileSectionHeader(
          colors,
          title: 'Projects',
          iconUrl: CustomIconUrl.projecticon,
          defaultIcon: Icons.work_outline,
        ),
        ListView.separated(
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          separatorBuilder: (context, index) => const Padding(
            padding: EdgeInsets.symmetric(vertical: 2),
            child: Divider(thickness: 1.0),
          ),
          itemCount: projects.length,
          itemBuilder: (context, index) {
            final data = projects[index];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CustomNewListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 4,
                      horizontal: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Constants.lightdull,
                      border: Border.all(color: Constants.lightdull),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    width: 50,
                    height: 50,
                    child: CustomNetworkImage(
                      imageUrl: CustomIconUrl.projectConstantIcon,
                      defaultIcon: Icons.cast_for_education,
                      color: Constants.subtitleclr,
                    ),
                  ),
                  title: Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        customText(
                          title: data.projectTitle ?? '',
                          overflow: TextOverflow.ellipsis,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: colors.headingColor,
                        ),
                        if (data.role != null)
                          customText(
                            title: data.role ?? '',
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: colors.subTitleColor,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                  subtitle: data.duration != null && data.duration != 'null'
                      ? customText(
                          title: MonthRangeFormatter.formatMonthRange(
                            data.duration!,
                          ),
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: colors.subTitleColor,
                          overflow: TextOverflow.ellipsis,
                        )
                      : const SizedBox.shrink(),
                ),
                if (data.description != null && data.description!.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.all(4),
                    margin: const EdgeInsets.only(top: 4),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      color: colors.bottomsheerCard1Color,
                    ),
                    child: ExpandableTextWidget(
                      initialMaxLines: 5,
                      text: BulletFormatterFromFullStop.formatWithBullets(
                        data.description!,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class ChatProfileAwardSection extends StatelessWidget {
  final List<AwardsAndAchievementsModel> awards;

  const ChatProfileAwardSection({super.key, required this.awards});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return chatProfileSectionCard(
      colors,
      children: [
        chatProfileSectionHeader(
          colors,
          title: 'Awards & Achievements',
          iconUrl: CustomIconUrl.awatdsIcon,
          defaultIcon: Icons.emoji_events_outlined,
        ),
        ListView.separated(
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          separatorBuilder: (context, index) => const SizedBox(height: 2),
          itemCount: awards.length,
          itemBuilder: (context, index) {
            final data = awards[index];
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '•  ',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.headingColor,
                      ),
                    ),
                    TextSpan(
                      text: "${data.title} : ",
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.headingColor,
                      ),
                    ),
                    TextSpan(
                      text: data.description,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.normal,
                        color: colors.subTitleColor,
                      ),
                    ),
                  ],
                ),
                overflow: TextOverflow.ellipsis,
                maxLines: 4,
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Shared by both Skills and Technical Skills — same chip layout, only the
/// title/icon/source list differ.
class ChatProfileSkillChipsSection extends StatelessWidget {
  final String title;
  final String iconUrl;
  final List<String> skills;

  const ChatProfileSkillChipsSection({
    super.key,
    required this.title,
    required this.iconUrl,
    required this.skills,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return chatProfileSectionCard(
      colors,
      children: [
        chatProfileSectionHeader(
          colors,
          title: title,
          iconUrl: iconUrl,
          defaultIcon: Icons.star_outline,
        ),
        Wrap(
          spacing: 3,
          runSpacing: 0.0,
          children: skills.map((skill) {
            return Container(
              margin: const EdgeInsets.only(top: 10, right: 4, left: 5),
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
              decoration: BoxDecoration(
                color: colors.bottomsheerCard1Color,
                borderRadius: BorderRadius.circular(8),
              ),
              child: customText(
                title: skill,
                color: colors.headingColor,
                fontWeight: FontWeight.w500,
                fontSize: 12,
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}

class ChatProfileLanguageSection extends StatelessWidget {
  final List<String> languages;

  const ChatProfileLanguageSection({super.key, required this.languages});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return chatProfileSectionCard(
      colors,
      children: [
        chatProfileSectionHeader(
          colors,
          title: 'Language Known',
          iconUrl: CustomIconUrl.languageicon,
          defaultIcon: Icons.language,
        ),
        Wrap(
          spacing: 3,
          runSpacing: 0.0,
          children: languages.map((lang) {
            return Container(
              margin: const EdgeInsets.only(top: 10, right: 4, left: 5),
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
              decoration: BoxDecoration(
                color: colors.bottomsheerCard1Color,
                borderRadius: BorderRadius.circular(8),
              ),
              child: customText(
                title: lang,
                color: colors.headingColor,
                fontWeight: FontWeight.w500,
                fontSize: 12,
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

/// Mirrors [ProfileProvider.mergedSkills] without needing the provider —
/// `allSkills` plus every experience's own `skillsExp`, de-duplicated
/// case-insensitively.
List<String> mergeChatProfileSkills(ProfileModel profile) {
  final merged = <String>[];
  final seenLower = <String>{};
  void addSkill(String skill) {
    final trimmed = skill.trim();
    if (trimmed.isEmpty) return;
    if (seenLower.add(trimmed.toLowerCase())) merged.add(trimmed);
  }

  for (final skill in profile.allSkills ?? <String>[]) {
    addSkill(skill);
  }
  for (final exp in profile.experiences ?? <Experience>[]) {
    for (final skill in exp.skillsExp ?? <String>[]) {
      addSkill(skill);
    }
  }
  return merged;
}
