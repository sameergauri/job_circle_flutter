// ignore_for_file: must_be_immutable, unused_local_variable, unrelated_type_equality_checks, unused_element

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/constants/custom_loading.dart';
import 'package:job_circle/src/model/user_profile/user_model.dart';
import 'package:job_circle/src/provider/career_preference_provider.dart';
import 'package:job_circle/src/provider/user_profile/user_profile_provider.dart';
import 'package:job_circle/src/utils/upload_file.dart';
import 'package:job_circle/src/widgets/bottom_sheet/custom_bottom_sheet_for_resume.dart';
import 'package:job_circle/src/widgets/custom_network_image.dart';
import 'package:job_circle/src/widgets/profile/career_preference_view_card.dart';
import 'package:job_circle/src/widgets/profile/custom_award_achivmnt.dart';
import 'package:job_circle/src/widgets/profile/custom_basic_info.dart';
import 'package:job_circle/src/widgets/profile/custom_certificate.dart';
import 'package:job_circle/src/widgets/profile/custom_education.dart';
import 'package:job_circle/src/widgets/profile/custom_experience.dart';
import 'package:job_circle/src/widgets/profile/custom_floating_action_button.dart';
import 'package:job_circle/src/widgets/profile/custom_language.dart';
import 'package:job_circle/src/widgets/profile/custom_missing_info.dart';
import 'package:job_circle/src/widgets/profile/custom_profile_sliver_header.dart';
import 'package:job_circle/src/widgets/profile/custom_projects.dart';
import 'package:job_circle/src/widgets/profile/custom_skill.dart';
import 'package:job_circle/src/widgets/profile/custom_summary.dart';
import 'package:job_circle/src/widgets/profile/custom_technical_skill.dart';
import 'package:provider/provider.dart';

class UserProfile extends StatefulWidget {
  const UserProfile({super.key});

  @override
  State<UserProfile> createState() => _UserProfileState();
}

class _UserProfileState extends State<UserProfile> {
  FileUploader fileUploader = FileUploader();
  final bool _localLoading = false;
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _isSearching = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ProfileProvider>().fetchProfile();
      context.read<CareerPreferenceProvider>().fetchCareerPreference(false);
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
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

  void _toggleSearch() => setState(() => _isSearching = true);

  void _closeSearch() => setState(() {
    _isSearching = false;
    _searchController.clear();
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Consumer2<ProfileProvider, CareerPreferenceProvider>(
      builder: (context, provider, careerPreferenceProvider, child) {
        if (provider.isFetching && provider.profile == null) {
          return Scaffold(
            backgroundColor: colors.bgColor,
            body: Center(
              child: CircularProgressIndicator(color: Constants.darkBlue),
            ),
          );
        }

        final profileData = provider.profile ?? ProfileModel();
        final hasError = provider.profile == null;

        // Whether the Experience section (card + "Add Experience" prompt)
        // should be shown at all.
        // - Once the user has actually added at least one experience entry,
        //   the existing `experience` text field alone decides this (and
        //   everything else about what's displayed), same as before.
        // - Until then (new user, nothing added yet), fall back to
        //   `first_time_experiecne_level` from signup: 0 = Fresher (hide),
        //   1 = Experienced (show, so the "Add Experience" prompt appears).
        //   If that field is missing, keep the previous `experience`-based
        //   behavior as a safe default.
        final bool hasAddedExperience =
            profileData.experiences?.isNotEmpty ?? false;
        final bool showExperienceSection = hasAddedExperience
            ? profileData.experience?.trim().toLowerCase() != 'fresher'
            : switch (profileData.first_time_experiecne_level) {
                0 => false,
                1 => true,
                _ => profileData.experience?.trim().toLowerCase() != 'fresher',
              };

        if (hasError) {
          return Scaffold(
            backgroundColor: colors.bgColor,
            body: Center(
              child: CircularProgressIndicator(color: Constants.themeBgColor),
            ),
          );
        }

        final screenHeight = MediaQuery.of(context).size.height;
        final topPadding = MediaQuery.of(context).padding.top;
        final coverHeight = (screenHeight / 6.5).clamp(110.0, 170.0);
        final collapsedHeight = kToolbarHeight + topPadding;
        final hasSubHeadline =
            CustomProfileSliverHeaderDelegate.subHeadlineText(
              profileData,
            ).isNotEmpty;
        final expandedHeight =
            coverHeight +
            CustomProfileSliverHeaderDelegate.avatarOverlap +
            (hasSubHeadline
                ? CustomProfileSliverHeaderDelegate.nameBlockHeight
                : CustomProfileSliverHeaderDelegate.nameOnlyBlockHeight);

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
          ),
          child: Stack(
            children: [
              Scaffold(
                backgroundColor: colors.bgColor,
                floatingActionButton:
                    profileData.resume != null &&
                        profileData.resume != " " &&
                        profileData.resume != 'null'
                    ? CustomFloatingButton(data: profileData)
                    : FloatingActionButton(
                        backgroundColor: colors.appbarColor,
                        child: CustomNetworkImage(
                          imageUrl: CustomIconUrl.addresumeicon,
                          defaultIcon: Icons.add,
                          color: colors.headingColor,
                        ),
                        onPressed: () {
                          CustomBottomSheetForResume.show(
                            context: context,
                            provider: provider,
                            profileData: profileData,
                          );
                        },
                      ),
                body: RefreshIndicator(
                  color: Constants.darkBlue,
                  onRefresh: () async {
                    await provider.fetchProfile();
                  },
                  child: NotificationListener<ScrollEndNotification>(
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
                          delegate: CustomProfileSliverHeaderDelegate(
                            profileProvider: provider,
                            coverHeight: coverHeight,
                            expandedHeight: expandedHeight,
                            collapsedHeight: collapsedHeight,
                            topPadding: topPadding,
                            isSearching: _isSearching,
                            searchController: _searchController,
                            onToggleSearch: _toggleSearch,
                            onCloseSearch: _closeSearch,
                          ),
                        ),
                        SliverToBoxAdapter(
                          child: Container(
                            // Gives the detail section below the cover photo
                            // a rounded-top "sheet" look (cover photo itself
                            // is untouched) — the boxShadow is what makes
                            // the curve read clearly even where the color
                            // underneath happens to match (e.g. both white
                            // in Light mode).
                            decoration: BoxDecoration(
                              color: colors.bgColor,
                              borderRadius: const BorderRadius.only(
                                topLeft: Radius.circular(24),
                                topRight: Radius.circular(24),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: (colors.shadowColor ?? Colors.black)
                                      .withValues(alpha: 0.12),
                                  blurRadius: 10,
                                  offset: const Offset(0, -3),
                                ),
                              ],
                            ),
                            child: Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Column(
                                children: [
                                CustomBasicInfoContainer(
                                  profileProvider: provider,
                                ),
                                if (_hasMissingInfo(
                                  profileData,
                                  careerPreferenceProvider,
                                ))
                                  CustomMissingInfoContainer(
                                    provider: provider,
                                    careerPreferenceProvider:
                                        careerPreferenceProvider,
                                  ),
                                if ((profileData.bio != null &&
                                        profileData.bio != " " &&
                                        profileData.bio != "null") &&
                                    (profileData.resume != null &&
                                        profileData.resume != " " &&
                                        profileData.allSkills!.isNotEmpty &&
                                        profileData.profilePic != " " &&
                                        profileData.profilePic != null))
                                  Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: Divider(
                                      color: colors.bottomsheerCard1Color,
                                      thickness: 6,
                                    ),
                                  ),
                                if (profileData.bio != null &&
                                    profileData.bio != " " &&
                                    profileData.bio != "" &&
                                    profileData.bio != "null")
                                  CustomSummaryContainer(provider: provider),
                                if (profileData.bio != null &&
                                    profileData.bio != " " &&
                                    profileData.bio != "null" &&
                                    profileData.bio != "")
                                  Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: Divider(
                                      color: colors.bottomsheerCard1Color,
                                      thickness: 6,
                                    ),
                                  ),
                                if (showExperienceSection) ...[
                                  CustomExperienceContainer(
                                    profileProvider: provider,
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.only(top: 10),
                                    child: Divider(
                                      color: colors.bottomsheerCard1Color,
                                      thickness: 6,
                                    ),
                                  ),
                                ],
                                CustomEducationContainer(provider: provider),
                                if (profileData.certifications != null &&
                                    profileData.certifications != "" &&
                                    profileData.certifications != [] &&
                                    profileData.certifications!.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: Divider(
                                      color: colors.bottomsheerCard1Color,
                                      thickness: 6,
                                    ),
                                  ),
                                if (profileData.certifications != null &&
                                    profileData.certifications != "" &&
                                    profileData.certifications != [] &&
                                    profileData.certifications!.isNotEmpty)
                                  CertificationSection(provider: provider),
                                if (profileData.projects != null &&
                                    profileData.projects != "" &&
                                    profileData.projects != [] &&
                                    profileData.projects!.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: Divider(
                                      color: colors.bottomsheerCard1Color,
                                      thickness: 6,
                                    ),
                                  ),
                                if (profileData.projects != null &&
                                    profileData.projects != "" &&
                                    profileData.projects != [] &&
                                    profileData.projects!.isNotEmpty)
                                  ProjectSection(provider: provider),
                                if (profileData.awardsAndAchievements != null &&
                                    profileData.awardsAndAchievements != "" &&
                                    profileData.awardsAndAchievements != [] &&
                                    profileData
                                        .awardsAndAchievements!
                                        .isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: Divider(
                                      color: colors.bottomsheerCard1Color,
                                      thickness: 6,
                                    ),
                                  ),
                                if (profileData.awardsAndAchievements != null &&
                                    profileData.awardsAndAchievements != "" &&
                                    profileData.awardsAndAchievements != [] &&
                                    profileData
                                        .awardsAndAchievements!
                                        .isNotEmpty)
                                  CustomAwardAchievment(provider: provider),
                                if (profileData.allSkills != null &&
                                    profileData.allSkills != "" &&
                                    profileData.allSkills != [] &&
                                    profileData.allSkills!.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: Divider(
                                      color: colors.bottomsheerCard1Color,
                                      thickness: 6,
                                    ),
                                  ),
                                if (profileData.allSkills != null &&
                                    profileData.allSkills != "" &&
                                    profileData.allSkills != [] &&
                                    profileData.allSkills!.isNotEmpty)
                                  SkillsSection(provider: provider),
                                //for technical skills
                                if (profileData.technicalSkills != null &&
                                    profileData.technicalSkills != "" &&
                                    profileData.technicalSkills != [] &&
                                    profileData.technicalSkills!.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: Divider(
                                      color: colors.bottomsheerCard1Color,
                                      thickness: 6,
                                    ),
                                  ),
                                if (profileData.technicalSkills != null &&
                                    profileData.technicalSkills != "" &&
                                    profileData.technicalSkills != [] &&
                                    profileData.technicalSkills!.isNotEmpty)
                                  CustomTechnicalSkill(provider: provider),
                                //
                                if (profileData.languagesKnown != null &&
                                    profileData.languagesKnown!.isNotEmpty) ...[
                                  Divider(
                                    color: colors.bottomsheerCard1Color,
                                    thickness: 6,
                                  ),
                                  CustomLanguageKnownContainer(
                                    profileProvider: provider,
                                  ),
                                ],
                                const SizedBox(height: 10),
                                if (careerPreferenceProvider.hasExistingData)
                                  Divider(
                                    color: colors.bottomsheerCard1Color,
                                    thickness: 6,
                                  ),
                                if (careerPreferenceProvider.hasExistingData)
                                  CareerProfileCard(
                                    // career preference card
                                    careerPreferenceProvider:
                                        careerPreferenceProvider,
                                  ),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    SizedBox(
                                      width:
                                          MediaQuery.of(context).size.width / 3,
                                      child: Divider(
                                        color: colors.appbarColor,
                                        thickness: 6,
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 20),
                              ],
                            ),
                          ),
                        ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (provider.isUpdating || _localLoading)
                CustomLoadingIndicator(),
            ],
          ),
        );
      },
    );
  }

  bool _hasMissingInfo(
    ProfileModel profileData,
    CareerPreferenceProvider careerPreferenceProvider,
  ) {
    return ((profileData.resume == null ||
            profileData.resume == " " ||
            profileData.resume == 'null') ||
        profileData.allSkills!.isEmpty ||
        (profileData.bio == null ||
            profileData.bio == " " ||
            profileData.bio == "" ||
            profileData.bio == "null") ||
        (profileData.profilePic == " " ||
            profileData.profilePic == null ||
            profileData.profilePic == "null") ||
        (profileData.educationDetails == null ||
            profileData.educationDetails == "" ||
            profileData.educationDetails == [] ||
            profileData.educationDetails!.isEmpty) ||
        (profileData.projects == " " ||
            profileData.projects == null ||
            profileData.projects!.isEmpty) ||
        (profileData.certifications == " " ||
            profileData.certifications == null ||
            profileData.certifications == "null" ||
            profileData.certifications!.isEmpty) ||
        (profileData.awardsAndAchievements == " " ||
            profileData.awardsAndAchievements == null ||
            profileData.awardsAndAchievements == "null" ||
            profileData.awardsAndAchievements!.isEmpty) ||
        (!careerPreferenceProvider.hasExistingData) ||
        (careerPreferenceProvider.hasExistingData &&
            (careerPreferenceProvider.model.industry == null ||
                careerPreferenceProvider.model.industry == " " ||
                careerPreferenceProvider.model.industry == "" ||
                careerPreferenceProvider.model.industry == "null" ||
                (careerPreferenceProvider.model.industry is List<String> &&
                    (careerPreferenceProvider.model.industry as List)
                        .isEmpty) ||
                careerPreferenceProvider.model.role == null ||
                careerPreferenceProvider.model.role == " " ||
                careerPreferenceProvider.model.role == "" ||
                careerPreferenceProvider.model.role == "null" ||
                (careerPreferenceProvider.model.role is List<String> &&
                    (careerPreferenceProvider.model.role as List).isEmpty) ||
                careerPreferenceProvider.model.location == null ||
                careerPreferenceProvider.model.location == " " ||
                careerPreferenceProvider.model.location == "" ||
                careerPreferenceProvider.model.location == "null" ||
                (careerPreferenceProvider.model.location is List<String> &&
                    (careerPreferenceProvider.model.location as List)
                        .isEmpty) ||
                careerPreferenceProvider.model.startSalary == null ||
                careerPreferenceProvider.model.startSalary == " " ||
                careerPreferenceProvider.model.startSalary == "" ||
                careerPreferenceProvider.model.startSalary == "null" ||
                careerPreferenceProvider.model.endSalary == null ||
                careerPreferenceProvider.model.endSalary == " " ||
                careerPreferenceProvider.model.endSalary == "" ||
                careerPreferenceProvider.model.endSalary == "null" ||
                careerPreferenceProvider.model.noticePeriod == null ||
                careerPreferenceProvider.model.noticePeriod == " " ||
                careerPreferenceProvider.model.noticePeriod == "" ||
                careerPreferenceProvider.model.noticePeriod == "null" ||
                careerPreferenceProvider.model.empType == null ||
                careerPreferenceProvider.model.empType == " " ||
                careerPreferenceProvider.model.empType == "" ||
                careerPreferenceProvider.model.empType == "null" ||
                (careerPreferenceProvider.model.empType is List<String> &&
                    (careerPreferenceProvider.model.empType as List).isEmpty) ||
                careerPreferenceProvider.model.shiftTime == null ||
                careerPreferenceProvider.model.shiftTime == " " ||
                careerPreferenceProvider.model.shiftTime == "" ||
                careerPreferenceProvider.model.shiftTime == "null" ||
                (careerPreferenceProvider.model.shiftTime is List<String> &&
                    (careerPreferenceProvider.model.shiftTime as List)
                        .isEmpty))));
  }
}
