// ignore_for_file: use_build_context_synchronously

import 'package:flutter/material.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/constants/custom_loading.dart';
import 'package:job_circle/src/constants/custom_snackbar.dart';
import 'package:job_circle/src/constants/enum.dart';
import 'package:job_circle/src/provider/career_preference_provider.dart';
import 'package:job_circle/src/services/navigation/navigation_services.dart';
import 'package:job_circle/src/widgets/button/custom_button_for_save.dart';
import 'package:job_circle/src/widgets/button/custom_full_size_button.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:job_circle/src/widgets/text_field/custom_text_field_for_career_pref.dart';
import 'package:job_circle/src/widgets/text_field/custom_textfield_for_skills.dart';
import 'package:provider/provider.dart';

class CareerPreference extends StatefulWidget {
  final bool isFromDrawer;
  const CareerPreference({super.key, required this.isFromDrawer});

  @override
  State<CareerPreference> createState() => _CareerPreferenceState();
}

class _CareerPreferenceState extends State<CareerPreference> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      Provider.of<CareerPreferenceProvider>(
        context,
        listen: false,
      ).fetchCareerPreference(widget.isFromDrawer);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Consumer<CareerPreferenceProvider>(
      builder: (context, provider, child) {
        {
          return Stack(
            children: [
              Scaffold(
                // Slightly tinted vs. the section cards' own surfaceColor so
                // cards visibly separate from the page even when both would
                // otherwise resolve to the same white in Light mode.
                backgroundColor: Color.alphaBlend(
                  Colors.black.withValues(alpha: 0.035),
                  colors.bgColor ?? Colors.white,
                ),
                appBar: AppBar(
                  automaticallyImplyLeading: true,
                  backgroundColor: colors.appbarColor,
                  elevation: 0,
                  title: customText(
                    title: 'Career Preference',
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: colors.headingColor,
                  ),
                  actions: [
                    IconButton(
                      icon: Icon(
                        Icons.info_outline_rounded,
                        color: colors.headingColor,
                      ),
                      onPressed: () {
                        showDialog(
                          context: context,
                          builder: (dialogContext) => AlertDialog(
                            backgroundColor: colors.bottomsheetbgColor,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            title: customText(
                              title: 'Why set preferences?',
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: colors.headingColor,
                            ),
                            content: customText(
                              title:
                                  'Setting your career preferences helps us personalise job recommendations that truly match your goals.',
                              fontSize: 13,
                              color: colors.subTitleColor,
                            ),
                            actions: [
                              TextButton(
                                onPressed: () =>
                                    Navigator.of(dialogContext).pop(),
                                child: customText(
                                  title: 'Got it',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: colors.darkBlue ?? Constants.darkBlue,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
                body: Form(
                  key: provider.formKey,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [
                        // Top banner
                        _topBanner(colors),

                        // Preferred Job Role
                        _sectionCard(
                          trailing: "(Max 3)",
                          colors: colors,
                          icon: Icons.work_outline_rounded,
                          iconColor: chatAvatarPalette[1],
                          title: 'Preferred Job Role*',
                          subtitle: 'Select job roles you are interested in',
                          child: CustomTextFieldForCareerPreference(
                            title: "Job Role",
                            initialList: provider.selectedJobRole,
                            onListChnaged: provider.updateJobRole,
                            controller: provider.jobRoleController,
                            name: PrefTextFieldType.JobRole,
                            hintText:
                                "Relationship Manager, Customer Support Executive, Credit Analyst",
                            focusNode: provider.jobRoleFocusNode,
                            maxSelection: 3,
                            maxSelectionMessage:
                                "You can select a maximum of 3 job roles",
                          ),
                        ),

                        // Preferred Job Functional Area
                        _sectionCard(
                          trailing: "(Max 3)",
                          colors: colors,
                          icon: Icons.category_outlined,
                          iconColor: chatAvatarPalette[4],
                          title: 'Preferred Functional Area',
                          subtitle: 'Choose your preferred functional areas',
                          child: CustomTextFieldForCareerPreference(
                            title: "Functional Area",
                            initialList: provider.selectedFunctionalAreas,
                            onListChnaged: provider.updateFunctionalAreas,
                            controller: provider.functionalAreaController,
                            name: PrefTextFieldType.FunctionalArea,
                            hintText:
                                "Banking Operations, Voice Process, Retail Sales",
                            focusNode: provider.functionalAreaFocusNode,
                            maxSelection: 3,
                            maxSelectionMessage:
                                "You can select a maximum of 3 functional areas",
                          ),
                        ),

                        // Skills
                        _sectionCard(
                          trailing: '',
                          colors: colors,
                          icon: Icons.star_outline_rounded,
                          iconColor: chatAvatarPalette[3],
                          title: 'Add skills that highlight your expertise',
                          subtitle:
                              'Add atleast 3 skills for better recommendation.',
                          child: CustomTextFieldForSkills(
                            preSkill: true,
                            controller: provider.skillsController,
                            title: "Add Skills",
                            hintText:
                                "Banking Operations, Customer Service, Telsales.......",
                            name: "skills",
                            initialSkills: provider.initialSkills,
                            onSkillsChanged: provider.onSkillsChanged,
                          ),
                        ),

                        // Preferred Industry
                        _sectionCard(
                          trailing: "(Max 2)",
                          colors: colors,
                          icon: Icons.apartment_outlined,
                          iconColor: chatAvatarPalette[5],
                          title: 'Preferred Industry',
                          subtitle: "Choose industries you'd like to work in",
                          child: CustomTextFieldForCareerPreference(
                            title: "Industries",
                            initialList: provider.selectedIndustries,
                            onListChnaged: provider.updateIndustry,
                            controller: provider.industriesController,
                            name: PrefTextFieldType.Industry,
                            hintText: "BFSI, BPO / KPO, FinTech, Insurance",
                            focusNode: provider.industriesFocusNode,
                            maxSelection: 2,
                            maxSelectionMessage:
                                "You can select a maximum of 2 industries",
                          ),
                        ),

                        // Employment Type
                        _sectionCard(
                          trailing: '',
                          colors: colors,
                          icon: Icons.badge_outlined,
                          iconColor: chatAvatarPalette[6],
                          title: 'Employment Type',
                          subtitle: 'Choose your preferred work type',
                          child: Wrap(
                            children: [
                              CustomToggleButton(
                                isSelect: provider.fullTime,
                                title: "Full Time",
                                onTap: () =>
                                    provider.selectEmploymentType("fullTime"),
                              ),
                              CustomToggleButton(
                                isSelect: provider.partTime,
                                title: "Part Time",
                                onTap: () =>
                                    provider.selectEmploymentType("partTime"),
                              ),
                              CustomToggleButton(
                                isSelect: provider.contractJob,
                                title: "Contract",
                                onTap: () =>
                                    provider.selectEmploymentType("contract"),
                              ),
                              CustomToggleButton(
                                isSelect: provider.freelance,
                                title: "Freelance",
                                onTap: () =>
                                    provider.selectEmploymentType("freelance"),
                              ),
                              CustomToggleButton(
                                isSelect: provider.internship,
                                title: "Internship",
                                onTap: () =>
                                    provider.selectEmploymentType("internship"),
                              ),
                            ],
                          ),
                        ),

                        // Shift Time
                        _sectionCard(
                          trailing: '',
                          colors: colors,
                          icon: Icons.schedule_outlined,
                          iconColor: chatAvatarPalette[7],
                          title: 'Shift Time',
                          subtitle: 'Select your preferred shift timing',
                          child: SingleChildScrollView(
                            physics: const BouncingScrollPhysics(),
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                CustomToggleButton(
                                  isSelect: provider.day ?? false,
                                  title: "Day",
                                  onTap: () => provider.setShiftTime("day"),
                                ),
                                CustomToggleButton(
                                  isSelect: provider.night ?? false,
                                  title: "Night",
                                  onTap: () => provider.setShiftTime("night"),
                                ),
                                CustomToggleButton(
                                  isSelect: provider.rotational ?? false,
                                  title: "Rotational",
                                  onTap: () =>
                                      provider.setShiftTime("rotational"),
                                ),
                                CustomToggleButton(
                                  isSelect: provider.flexibleShift ?? false,
                                  title: "Flexible",
                                  onTap: () =>
                                      provider.setShiftTime("flexible"),
                                ),
                              ],
                            ),
                          ),
                        ),

                        // Preferred Work Mode
                        _sectionCard(
                          trailing: '',
                          colors: colors,
                          icon: Icons.laptop_mac_outlined,
                          iconColor: chatAvatarPalette[1],
                          title: 'Preferred Work Mode',
                          subtitle: 'Select your preferred work mode',
                          child: Wrap(
                            children: [
                              CustomToggleButton(
                                isSelect: provider.workFromOffice,
                                title: "OnSite(WFO)",
                                onTap: () => provider.toggleWorkMode("office"),
                              ),
                              CustomToggleButton(
                                isSelect: provider.workFromHome,
                                title: "Remote(WFH)",
                                onTap: () => provider.toggleWorkMode("home"),
                              ),
                              CustomToggleButton(
                                isSelect: provider.hybrid,
                                title: "Hybrid",
                                onTap: () => provider.toggleWorkMode("hybrid"),
                              ),
                            ],
                          ),
                        ),

                        // Preferred Location
                        _sectionCard(
                          trailing: '',
                          colors: colors,
                          icon: Icons.location_on_outlined,
                          iconColor: chatAvatarPalette[2],
                          title: 'Preferred City',
                          subtitle: 'Select your preferred location',
                          child: CustomTextFieldForCareerPreference(
                            title: "Preferred Locations",
                            initialList: provider.preferredLocations,
                            onListChnaged: provider.updatePreferredLocation,
                            controller: provider.preferredLocationController,
                            name: PrefTextFieldType.Location,
                            hintText: "Mumbai, Thane, Navi Mumbai, Pune",
                            focusNode: provider.preferredLocationFocusNode,
                          ),
                        ),

                        // Relocation
                        _switch(
                          colors: colors,
                          icon: Icons.flight_takeoff_rounded,
                          iconColor: chatAvatarPalette[0],
                          title: "Open to Relocation",
                          subtitle:
                              'Are you willing to relocate for the right role?',
                          value: provider.openToRelocation,
                          onChanged: provider.updateRelocation,
                        ),

                        // Salary Range
                        _sectionCard(
                          trailing: '',
                          colors: colors,
                          icon: Icons.currency_rupee_rounded,
                          iconColor: chatAvatarPalette[2],
                          title: 'Expected Salary Range (Annual)',
                          subtitle: 'Select your expected annual salary range',
                          child: Column(
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  _salaryBadge(
                                    colors: colors,
                                    label: "Min",
                                    value:
                                        "₹${(provider.salaryRange.start / 100000).toStringAsFixed(1)} LPA",
                                  ),
                                  Icon(
                                    Icons.arrow_right_alt_rounded,
                                    color: colors.subTitleColor,
                                  ),
                                  _salaryBadge(
                                    colors: colors,
                                    label: "Max",
                                    value:
                                        "₹${(provider.salaryRange.end / 100000).toStringAsFixed(1)} LPA",
                                  ),
                                ],
                              ),
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  activeTrackColor:
                                      colors.darkBlue ?? Constants.darkBlue,
                                  inactiveTrackColor:
                                      (colors.darkBlue ?? Constants.darkBlue)
                                          .withValues(alpha: 0.15),
                                  thumbColor:
                                      colors.darkBlue ?? Constants.darkBlue,
                                  overlayColor:
                                      (colors.darkBlue ?? Constants.darkBlue)
                                          .withValues(alpha: 0.12),
                                ),
                                child: RangeSlider(
                                  padding: EdgeInsets.zero,
                                  /*  labels: RangeLabels(
                                    "₹${provider.salaryRange.start.toInt()}",
                                    "₹${provider.salaryRange.end.toInt()}",
                                  ), */
                                  values: provider.salaryRange,
                                  min: 0,
                                  max: 5000000,
                                  divisions: 100,
                                  onChanged: provider.updateSalaryRange,
                                  activeColor:
                                      colors.darkBlue ?? Constants.darkBlue,
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Immediate Joiner
                        /*  _switch(
                          "Immediate Joiner",
                          provider.immediateJoiner,
                          provider.updateImmediateJoiner,
                        ), */
                        _sectionCard(
                          trailing: "",
                          colors: colors,
                          icon: Icons.event_available_outlined,
                          iconColor: chatAvatarPalette[4],
                          title: 'Joining Availability*',
                          subtitle: 'Choose your notice period',
                          child: Wrap(
                            children: [
                              CustomToggleButton(
                                isSelect: provider.immediateJoiner,
                                title: "Immediate",
                                onTap: () =>
                                    provider.selectNoticePeriod("immediate"),
                              ),
                              CustomToggleButton(
                                isSelect: provider.fifteenDays,
                                title: "15 Days",
                                onTap: () =>
                                    provider.selectNoticePeriod("fifteenDays"),
                              ),
                              CustomToggleButton(
                                isSelect: provider.thirtyDays,
                                title: "30 Days",
                                onTap: () =>
                                    provider.selectNoticePeriod("thirtyDays"),
                              ),
                              CustomToggleButton(
                                isSelect: provider.fortyFiveDays,
                                title: "45 Days",
                                onTap: () => provider.selectNoticePeriod(
                                  "fortyFiveDays",
                                ),
                              ),
                              CustomToggleButton(
                                isSelect: provider.sixtyDays,
                                title: "60 Days",
                                onTap: () =>
                                    provider.selectNoticePeriod("sixtyDays"),
                              ),
                              CustomToggleButton(
                                isSelect: provider.ninetyDays,
                                title: "90 Days",
                                onTap: () =>
                                    provider.selectNoticePeriod("ninetyDays"),
                              ),
                            ],
                          ),
                        ),

                        _hintBanner(
                          colors: colors,
                          text:
                              'Your preferences help us show you the most relevant job opportunities.',
                        ),

                        // Save Button
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: CustomButtonForSave(
                            isPading: false,
                            onTap: () async {
                              if (!provider.immediateJoiner &&
                                  !provider.fifteenDays &&
                                  !provider.thirtyDays &&
                                  !provider.fortyFiveDays &&
                                  !provider.sixtyDays &&
                                  !provider.ninetyDays) {
                                CustomSnackbar.show(
                                  "Please select notice period",
                                  true,
                                );
                                return;
                              } else if (provider.selectedJobRole.isEmpty) {
                                CustomSnackbar.show(
                                  "Please select atleast one role",
                                  true,
                                );
                                return;
                              }
                              await provider.savePreferences(
                                context,
                                isFromDrawer: widget.isFromDrawer,
                              );
                              NavigationService.pop();
                            },
                            title: "Save",
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                    ),
                  ),
                ),
              ),
              if (provider.isLoading) CustomLoadingIndicator(),
            ],
          );
        }
      },
    );
  }

  /// Lightbulb hint banner shown once at the end of the form — purely
  /// informational, same tinted-pill style as [_topBanner] so it reads as
  /// part of the same design language.
  Widget _hintBanner({required AppColors colors, required String text}) {
    final accent = colors.darkBlue ?? Constants.darkBlue;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lightbulb_outline_rounded, size: 20, color: accent),
          const SizedBox(width: 10),
          Expanded(
            child: customText(
              title: text,
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: accent,
              softwrap: true,
            ),
          ),
        ],
      ),
    );
  }

  /// Top intro banner — illustration + short copy, purely decorative (no
  /// functional data), mirrors the reference design's hero section.
  Widget _topBanner(AppColors colors) {
    return ClipRRect(
      borderRadius: BorderRadiusGeometry.circular(14),
      child: Image.asset(
        CustomAssetUrl.careerprefbannericon,
        fit: BoxFit.contain,
      ),
    );
  }

  /// Shared themed wrapper card used for every section on this page so the
  /// whole form reads as one consistent, elevated design in both Light and
  /// Dark mode (colors all come from [AppColors], nothing hardcoded); the
  /// per-section [iconColor] comes from the theme-independent
  /// [chatAvatarPalette] so every icon badge stays vividly colorful in both
  /// themes, same as the chat avatars do.
  Widget _sectionCard({
    required AppColors colors,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required Widget child,
    required String trailing,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: _cardDecoration(colors),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionHeader(
            colors: colors,
            icon: icon,
            iconColor: iconColor,
            title: title,
            subtitle: subtitle,
            trailing: trailing,
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  /// Clearly separates each section card from the page and from its
  /// neighbours with a visible soft drop-shadow (rather than relying only
  /// on a faint border), since [AppColors.surfaceColor] and
  /// [AppColors.bgColor] are identical white in Light mode and a border
  /// alone doesn't read as "elevated" there.
  BoxDecoration _cardDecoration(AppColors colors) {
    final shadow = colors.shadowColor ?? Colors.black;
    return BoxDecoration(
      color: colors.surfaceColor,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: shadow.withValues(alpha: 0.06)),
      boxShadow: [
        BoxShadow(
          color: shadow.withValues(alpha: 0.14),
          blurRadius: 18,
          spreadRadius: -2,
          offset: const Offset(0, 6),
        ),
        BoxShadow(
          color: shadow.withValues(alpha: 0.06),
          blurRadius: 4,
          offset: const Offset(0, 1),
        ),
      ],
    );
  }

  Widget _sectionHeader({
    required AppColors colors,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required String trailing,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.15),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 18, color: iconColor),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  customText(
                    title: title,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: colors.headingColor,
                  ),
                  customText(
                    title: trailing,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colors.darkBlue,
                  ),
                ],
              ),
              customText(
                title: subtitle,
                fontSize: 11,
                color: colors.subTitleColor,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _salaryBadge({
    required AppColors colors,
    required String label,
    required String value,
  }) {
    final accent = colors.darkBlue ?? Constants.darkBlue;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          customText(title: label, fontSize: 10, color: colors.subTitleColor),
          customText(
            title: value,
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: accent,
          ),
        ],
      ),
    );
  }

  Widget _switch({
    required AppColors colors,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool value,
    required Function(bool) onChanged,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: _cardDecoration(colors),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: _sectionHeader(
              colors: colors,
              icon: icon,
              iconColor: iconColor,
              title: title,
              subtitle: subtitle,
              trailing: "",
            ),
          ),
          Transform.scale(
            scale: 0.85,
            child: Switch(
              value: value,
              activeThumbColor: colors.darkBlue ?? Constants.darkBlue,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}
