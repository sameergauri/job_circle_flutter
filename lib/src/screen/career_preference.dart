// ignore_for_file: use_build_context_synchronously

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/constants/custom_loading.dart';
import 'package:job_circle/src/constants/custom_snackbar.dart';
import 'package:job_circle/src/provider/career_preference_provider.dart';
import 'package:job_circle/src/services/navigation/navigation_services.dart';
import 'package:job_circle/src/widgets/button/custom_button_for_save.dart';
import 'package:job_circle/src/widgets/button/custom_full_size_button.dart';
import 'package:job_circle/src/widgets/custom/custom_multi_select_bottom_sheet_field.dart';
import 'package:job_circle/src/widgets/custom/fallback_dropdown_multi_select_field.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

class CareerPreference extends StatefulWidget {
  final bool isFromDrawer;
  const CareerPreference({super.key, required this.isFromDrawer});

  @override
  State<CareerPreference> createState() => _CareerPreferenceState();
}

class _CareerPreferenceState extends State<CareerPreference> {
  // ---- Completion-percentage weights (purely a UI/read-only indicator —
  // doesn't affect saving, validation, or any existing behavior). Each
  // section below reports whether it is "filled" (full weight) or empty (0),
  // except Skills which has its own graduated formula.
  static const double _roleMax = 10;
  static const double _faMax = 10;
  static const double _skillMax = 40;
  static const double _industryMax = 5;
  static const double _empTypeMax = 5;
  static const double _shiftTimeMax = 5;
  static const double _workModeMax = 5;
  static const double _locationMax = 5;
  static const double _relocationMax = 5;
  static const double _salaryMax = 5;
  static const double _availabilityMax = 5;
  static const double _totalMax =
      _roleMax +
      _faMax +
      _skillMax +
      _industryMax +
      _empTypeMax +
      _shiftTimeMax +
      _workModeMax +
      _locationMax +
      _relocationMax +
      _salaryMax +
      _availabilityMax;

  /// Skills score graduated: first 5 added skills count 5% each (up to 25),
  /// the next 5 count 3% each (up to +15), for a 40% max — matches
  /// [_skillMax]. The field's own maxSelection cap (10) means this never
  /// needs to handle more than 10 anyway.
  static double _skillCompletionScore(int count) {
    if (count <= 0) return 0;
    if (count <= 5) return count * 5.0;
    final extra = (count - 5).clamp(0, 5);
    return 25.0 + extra * 3.0;
  }

  /// Red → green, continuous with the percentage — used for every per-field
  /// badge and the overall AppBar ring so color alone communicates progress.
  static Color _percentColor(double percent) {
    final t = (percent / 100).clamp(0.0, 1.0);
    return Color.lerp(const Color(0xFFE53935), const Color(0xFF2BA84A), t)!;
  }

  /// Section icon circle, optionally wrapped in a completion ring with a
  /// small percent label sitting on the ring's border — this is the
  /// per-field completion indicator, placed right where the existing icon
  /// already was instead of a separate floating badge.
  Widget _iconWithProgress({
    required AppColors colors,
    required IconData icon,
    required Color iconColor,
    double? completionPercent,
  }) {
    const size = 36.0;
    final iconCircle = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: iconColor.withValues(alpha: 0.15),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 18, color: iconColor),
    );
    if (completionPercent == null) return iconCircle;

    final ringColor = _percentColor(completionPercent);
    return SizedBox(
      width: size + 10,
      height: size + 10,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: size + 6,
            height: size + 6,
            child: CircularProgressIndicator(
              value: completionPercent / 100,
              strokeWidth: 2.5,
              backgroundColor: iconColor.withValues(alpha: 0.15),
              valueColor: AlwaysStoppedAnimation<Color>(ringColor),
            ),
          ),
          iconCircle,
          Positioned(
            bottom: -4,
            right: -6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: colors.surfaceColor ?? Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: ringColor, width: 1.2),
              ),
              child: customText(
                title: '${completionPercent.round()}%',
                fontSize: 7,
                fontWeight: FontWeight.bold,
                color: ringColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Live overall completion ring shown in the AppBar, before the info
  /// button — fill and color animate smoothly whenever the underlying
  /// provider fields change.
  Widget _overallPercentIndicator(
    double percent,
    AppColors colors, {
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: percent),
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOut,
        builder: (context, value, _) {
          final color = _percentColor(value);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: SizedBox(
              width: 25,
              height: 25,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 25,
                    height: 25,
                    child: CircularProgressIndicator(
                      value: value / 100,
                      strokeWidth: 3,
                      backgroundColor: (colors.subTitleColor ?? Colors.grey)
                          .withValues(alpha: 0.2),
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                    ),
                  ),
                  customText(
                    title: '${value.round()}',
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Explains what the AppBar ring is and exactly how [overallPercent] was
  /// computed — a per-section breakdown using the same live percents already
  /// driving each card's own icon ring, so this is never out of sync with
  /// what's actually on screen.
  void _showOverallPercentInfo({
    required BuildContext context,
    required AppColors colors,
    required double overallPercent,
    required List<(String, double, double)> breakdown,
  }) {
    final accent = colors.darkBlue ?? Constants.darkBlue;
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.bottomsheetbgColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            Icon(Icons.donut_large_rounded, color: accent, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: customText(
                title: 'Profile Completion — ${overallPercent.round()}%',
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: colors.headingColor,
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                customText(
                  title:
                      'This ring shows how completely you have filled your career preferences. Each section below contributes a fixed weight toward the 100% total.',
                  fontSize: 12,
                  color: colors.subTitleColor,
                  softwrap: true,
                ),
                /* const SizedBox(height: 8),
                customText(
                  title:
                      'Skills work a little differently: your first 5 added skills count 5% each, and the next 5 count 3% each — up to a 40% max.',
                  fontSize: 11,
                  fontStyle: FontStyle.italic,
                  color: colors.subTitleColor,
                  softwrap: true,
                ), */
                const SizedBox(height: 14),
                ...breakdown.map((row) {
                  final (label, weight, percent) = row;
                  final achieved = percent / 100 * weight;
                  final rowColor = _percentColor(percent);
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          percent >= 100
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          size: 16,
                          color: rowColor,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: customText(
                            title: label,
                            fontSize: 12,
                            color: colors.headingColor,
                          ),
                        ),
                        customText(
                          title:
                              '${achieved.toStringAsFixed(achieved == achieved.roundToDouble() ? 0 : 1)}/${weight.toStringAsFixed(0)}',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: rowColor,
                        ),
                      ],
                    ),
                  );
                }),
                /*  const Divider(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: customText(
                        title: 'Total',
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: colors.headingColor,
                      ),
                    ),
                    customText(
                      title: '${overallPercent.round()}%',
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: _percentColor(overallPercent),
                    ),
                  ],
                ), */
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: customText(
              title: 'Got it',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }

  /// Full-list fetchers for the [CustomMultiSelectField] bottom sheets below
  /// — same endpoints / response shapes the old per-field textfields used
  /// (search filtering happens client-side inside the sheet, exactly like
  /// those textfields already did, since none of these endpoints accept a
  /// search term).
  Future<List<String>> _fetchDropdownOptions(String url) async {
    final response = await http.get(Uri.parse(url));
    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      return (data as List).map((e) => e.toString()).toList();
    }
    throw Exception('Failed to retrieve suggestions');
  }

  Future<List<String>> _fetchLocationOptions() =>
      _fetchDropdownOptions(GlobalConstants.getLocation);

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
          final hasEmpType =
              provider.fullTime ||
              provider.partTime ||
              provider.contractJob ||
              provider.freelance ||
              provider.internship;
          final hasShiftTime =
              (provider.day ?? false) ||
              (provider.night ?? false) ||
              (provider.rotational ?? false) ||
              (provider.flexibleShift ?? false);
          final hasWorkMode =
              provider.workFromOffice ||
              provider.workFromHome ||
              provider.hybrid;
          final hasNoticePeriod =
              provider.immediateJoiner ||
              provider.fifteenDays ||
              provider.thirtyDays ||
              provider.fortyFiveDays ||
              provider.sixtyDays ||
              provider.ninetyDays;

          final rolePercent = provider.selectedJobRole.isNotEmpty ? 100.0 : 0.0;
          final faPercent = provider.selectedFunctionalAreas.isNotEmpty
              ? 100.0
              : 0.0;
          final skillAchieved = _skillCompletionScore(
            provider.initialSkills.length,
          );
          final skillPercent = skillAchieved / _skillMax * 100;
          final industryPercent = provider.selectedIndustries.isNotEmpty
              ? 100.0
              : 0.0;
          final empTypePercent = hasEmpType ? 100.0 : 0.0;
          final shiftTimePercent = hasShiftTime ? 100.0 : 0.0;
          final workModePercent = hasWorkMode ? 100.0 : 0.0;
          final locationPercent = provider.preferredLocations.isNotEmpty
              ? 100.0
              : 0.0;
          const relocationPercent = 100.0; // always full, true or false
          // Extra safety net on top of the provider's own clamp-on-load: no
          // matter what ends up in provider.salaryRange (bad persisted data,
          // a future regression, etc.), the slider and badges below always
          // read from this already-bounded copy instead, so this screen can
          // never crash on RangeSlider's own min/max assertion again.
          final safeSalaryRange = RangeValues(
            provider.salaryRange.start.clamp(0.0, 5000000.0),
            provider.salaryRange.end.clamp(0.0, 5000000.0),
          );
          final salaryPercent =
              (safeSalaryRange.start == 0 && safeSalaryRange.end == 0)
              ? 0.0
              : 100.0;
          final availabilityPercent = hasNoticePeriod ? 100.0 : 0.0;

          final totalAchieved =
              (rolePercent / 100 * _roleMax) +
              (faPercent / 100 * _faMax) +
              skillAchieved +
              (industryPercent / 100 * _industryMax) +
              (empTypePercent / 100 * _empTypeMax) +
              (shiftTimePercent / 100 * _shiftTimeMax) +
              (workModePercent / 100 * _workModeMax) +
              (locationPercent / 100 * _locationMax) +
              _relocationMax +
              (salaryPercent / 100 * _salaryMax) +
              (availabilityPercent / 100 * _availabilityMax);
          final overallPercent = (totalAchieved / _totalMax * 100).clamp(
            0.0,
            100.0,
          );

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
                    _overallPercentIndicator(
                      overallPercent,
                      colors,
                      onTap: () => _showOverallPercentInfo(
                        context: context,
                        colors: colors,
                        overallPercent: overallPercent,
                        breakdown: [
                          ('Job Role', _roleMax, rolePercent),
                          ('Functional Area', _faMax, faPercent),
                          ('Skills', _skillMax, skillPercent),
                          ('Industry', _industryMax, industryPercent),
                          ('Employment Type', _empTypeMax, empTypePercent),
                          ('Shift Time', _shiftTimeMax, shiftTimePercent),
                          ('Work Mode', _workModeMax, workModePercent),
                          ('City', _locationMax, locationPercent),
                          ('Relocation', _relocationMax, relocationPercent),
                          ('Salary', _salaryMax, salaryPercent),
                          (
                            'Joining Availability',
                            _availabilityMax,
                            availabilityPercent,
                          ),
                        ],
                      ),
                    ),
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
                          completionPercent: rolePercent,
                          trailing: "(Max 3)",
                          colors: colors,
                          icon: Icons.work_outline_rounded,
                          iconColor: chatAvatarPalette[1],
                          title: 'Role*',
                          subtitle: 'Select job roles you are interested in',
                          child: FallbackDropdownMultiSelectField(
                            sheetTitle: 'Role',
                            sheetSubtitle:
                                'Select job roles you are interested in',
                            hintText: "Tap to select job roles",
                            maxSelection: 3,
                            maxSelectionMessage:
                                "You can select a maximum of 3 job roles",
                            selectedOf: (p) => p.selectedJobRole,
                            onChanged: (p, v) => p.updateJobRole(v),
                            optionsOf: (p) => p.jobRoleOptions,
                            isLoadingOf: (p) => p.isLoadingRoles,
                            errorOf: (p) => p.rolesError,
                            fallbackUsedOf: (p) => p.rolesFallbackUsed,
                            fetchOf: (p, {q}) => p.fetchJobRoleOptions(q: q),
                            searchOf: (p, q) => p.searchJobRoles(q),
                          ),
                        ),

                        // Preferred Job Functional Area
                        _sectionCard(
                          completionPercent: faPercent,
                          trailing: "(Max 3)",
                          colors: colors,
                          icon: Icons.category_outlined,
                          iconColor: chatAvatarPalette[4],
                          title: 'Functional Area',
                          subtitle: 'Choose your preferred functional areas',
                          child: FallbackDropdownMultiSelectField(
                            sheetTitle: 'Functional Area',
                            sheetSubtitle:
                                'Choose your preferred functional areas',
                            hintText: "Tap to select functional areas",
                            maxSelection: 3,
                            maxSelectionMessage:
                                "You can select a maximum of 3 functional areas",
                            selectedOf: (p) => p.selectedFunctionalAreas,
                            onChanged: (p, v) => p.updateFunctionalAreas(v),
                            optionsOf: (p) => p.functionalAreaOptions,
                            isLoadingOf: (p) => p.isLoadingFunctionalAreas,
                            errorOf: (p) => p.functionalAreaError,
                            fallbackUsedOf: (p) => p.functionalAreaFallbackUsed,
                            fetchOf: (p, {q}) =>
                                p.fetchFunctionalAreaOptions(q: q),
                            searchOf: (p, q) => p.searchFunctionalAreas(q),
                          ),
                        ),

                        // Skills
                        _sectionCard(
                          completionPercent: skillPercent,
                          trailing: "(Max 10)",
                          colors: colors,
                          icon: Icons.star_outline_rounded,
                          iconColor: chatAvatarPalette[3],
                          title: 'Highlight your expertise/Skills',
                          subtitle:
                              'Add atleast 3 skills for better recommendation.',
                          child: FallbackDropdownMultiSelectField(
                            sheetTitle: 'Skills',
                            sheetSubtitle:
                                'Add atleast 3 skills for better recommendation.',
                            hintText: "Tap to add skills",
                            maxSelection: 10,
                            maxSelectionMessage:
                                "You can select a maximum of 10 skill",
                            selectedOf: (p) => p.initialSkills,
                            onChanged: (p, v) => p.onSkillsChanged(v),
                            optionsOf: (p) => p.skillOptions,
                            isLoadingOf: (p) => p.isLoadingSkills,
                            errorOf: (p) => p.skillError,
                            fallbackUsedOf: (p) => p.skillFallbackUsed,
                            fetchOf: (p, {q}) =>
                                p.fetchSkillOptionsWithFallback(q: q),
                            searchOf: (p, q) => p.searchSkills(q),
                          ),
                        ),

                        // Preferred Industry
                        _sectionCard(
                          completionPercent: industryPercent,
                          trailing: "(Max 2)",
                          colors: colors,
                          icon: Icons.apartment_outlined,
                          iconColor: chatAvatarPalette[5],
                          title: 'Industry',
                          subtitle: "Choose industries you'd like to work in",
                          child: FallbackDropdownMultiSelectField(
                            sheetTitle: 'Industry',
                            sheetSubtitle:
                                "Choose industries you'd like to work in",
                            hintText: "Tap to select industries",
                            maxSelection: 2,
                            maxSelectionMessage:
                                "You can select a maximum of 2 industries",
                            selectedOf: (p) => p.selectedIndustries,
                            onChanged: (p, v) => p.updateIndustry(v),
                            optionsOf: (p) => p.industryOptions,
                            isLoadingOf: (p) => p.isLoadingIndustries,
                            errorOf: (p) => p.industryError,
                            fallbackUsedOf: (p) => p.industryFallbackUsed,
                            fetchOf: (p, {q}) =>
                                p.fetchIndustryOptionsWithFallback(q: q),
                            searchOf: (p, q) => p.searchIndustries(q),
                          ),
                        ),

                        // Employment Type
                        _sectionCard(
                          completionPercent: empTypePercent,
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
                          completionPercent: shiftTimePercent,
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
                          completionPercent: workModePercent,
                          trailing: '',
                          colors: colors,
                          icon: Icons.laptop_mac_outlined,
                          iconColor: chatAvatarPalette[1],
                          title: 'Work Mode',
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
                          completionPercent: locationPercent,
                          trailing: "(Max 5)",
                          colors: colors,
                          icon: Icons.location_on_outlined,
                          iconColor: chatAvatarPalette[2],
                          title: 'City',
                          subtitle: 'Select your preferred location',
                          child: CustomMultiSelectField(
                            title: 'City',
                            subtitle: 'Select your preferred location',
                            hintText: "Tap to select preferred cities",
                            selectedItems: provider.preferredLocations,
                            onChanged: provider.updatePreferredLocation,
                            fetchAllOptions: _fetchLocationOptions,
                            maxSelection: 5,
                            maxSelectionMessage:
                                "You can select a maximum of 5 city",
                          ),
                        ),

                        // Relocation
                        _switch(
                          completionPercent: relocationPercent,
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
                          completionPercent: salaryPercent,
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
                                  _SalaryEditableBadge(
                                    colors: colors,
                                    label: "Min",
                                    valueLpa: safeSalaryRange.start / 100000,
                                    onSubmitted: (lpa) {
                                      final currentEndLpa =
                                          safeSalaryRange.end / 100000;
                                      final clamped = lpa.clamp(0.0, 50.0);
                                      final newStartLpa =
                                          clamped > currentEndLpa
                                          ? currentEndLpa
                                          : clamped;
                                      provider.updateSalaryRange(
                                        RangeValues(
                                          newStartLpa * 100000,
                                          safeSalaryRange.end,
                                        ),
                                      );
                                    },
                                  ),
                                  Icon(
                                    Icons.arrow_right_alt_rounded,
                                    color: colors.subTitleColor,
                                  ),
                                  _SalaryEditableBadge(
                                    colors: colors,
                                    label: "Max",
                                    valueLpa: safeSalaryRange.end / 100000,
                                    onSubmitted: (lpa) {
                                      final currentStartLpa =
                                          safeSalaryRange.start / 100000;
                                      final clamped = lpa.clamp(0.0, 50.0);
                                      final newEndLpa =
                                          clamped < currentStartLpa
                                          ? currentStartLpa
                                          : clamped;
                                      provider.updateSalaryRange(
                                        RangeValues(
                                          safeSalaryRange.start,
                                          newEndLpa * 100000,
                                        ),
                                      );
                                    },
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
                                  values: safeSalaryRange,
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
                          completionPercent: availabilityPercent,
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
                              } else if (provider.selectedSkills.isEmpty) {
                                CustomSnackbar.show(
                                  "Please select atleast one skill",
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
    double? completionPercent,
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
            completionPercent: completionPercent,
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
    double? completionPercent,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _iconWithProgress(
          colors: colors,
          icon: icon,
          iconColor: iconColor,
          completionPercent: completionPercent,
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

  Widget _switch({
    required AppColors colors,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool value,
    required Function(bool) onChanged,
    double? completionPercent,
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
              completionPercent: completionPercent,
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

/// Tap-to-edit Min/Max salary badge — shows "₹X.X LPA" normally, and swaps to
/// a numeric-only text field in place when tapped. Committing (on blur, or
/// when the keyboard/screen is tapped away) parses the typed LPA value and
/// reports it back via [onSubmitted]; nothing else about the salary section
/// (the slider, its range, its colors) is touched.
class _SalaryEditableBadge extends StatefulWidget {
  final AppColors colors;
  final String label;
  final double valueLpa;
  final ValueChanged<double> onSubmitted;

  const _SalaryEditableBadge({
    required this.colors,
    required this.label,
    required this.valueLpa,
    required this.onSubmitted,
  });

  @override
  State<_SalaryEditableBadge> createState() => _SalaryEditableBadgeState();
}

class _SalaryEditableBadgeState extends State<_SalaryEditableBadge> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_handleFocusChange);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_handleFocusChange);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    // Losing focus — whether from the keyboard closing or tapping elsewhere
    // on screen — commits and exits edit mode.
    if (!_focusNode.hasFocus && _editing) {
      _commit();
    }
  }

  String _displayValue(double value) {
    final isWhole = value == value.roundToDouble();
    return isWhole ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
  }

  void _startEditing() {
    _controller.text = _displayValue(widget.valueLpa);
    _controller.selection = TextSelection.collapsed(
      offset: _controller.text.length,
    );
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  void _commit() {
    final parsed = double.tryParse(_controller.text.trim());
    setState(() => _editing = false);
    if (parsed != null && parsed != widget.valueLpa) {
      widget.onSubmitted(parsed);
    }
  }

  /// Moves the slider live as the user types, instead of waiting for the
  /// field to lose focus — every valid intermediate number (e.g. "7", then
  /// "7.5") is applied immediately so the thumb visibly tracks what's typed.
  void _handleLiveChange(String text) {
    final parsed = double.tryParse(text.trim());
    if (parsed != null && parsed != widget.valueLpa) {
      widget.onSubmitted(parsed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.colors.darkBlue ?? Constants.darkBlue;
    return GestureDetector(
      onTap: _editing ? null : _startEditing,
      child: Container(
        // Fixed width so switching into/out of edit mode never resizes the
        // badge — comfortably fits both "₹XX.X LPA" display text and the
        // bare-number edit field.
        width: 100,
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
            customText(
              title: widget.label,
              fontSize: 10,
              color: widget.colors.subTitleColor,
            ),
            _editing
                ? SizedBox(
                    height: 20,
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [_SalaryInputFormatter()],
                      onChanged: _handleLiveChange,
                      onSubmitted: (_) => _focusNode.unfocus(),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: accent,
                      ),
                      decoration: const InputDecoration(
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                        border: InputBorder.none,
                      ),
                    ),
                  )
                : customText(
                    title: "₹${_displayValue(widget.valueLpa)} LPA",
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: accent,
                  ),
          ],
        ),
      ),
    );
  }
}

/// Enforces, per keystroke: no leading ".", at most 2 digits when there's no
/// decimal point, and when a "." is present it may only appear right after
/// exactly 1 digit with at most 1 digit following it (so "7", "45", and
/// "7.5" are valid; ".5", "123", and "12.5" are not).
class _SalaryInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (text.isEmpty) return newValue;
    if (!RegExp(r'^[0-9.]*$').hasMatch(text)) return oldValue;
    if (text.startsWith('.')) return oldValue;
    final dotCount = '.'.allMatches(text).length;
    if (dotCount > 1) return oldValue;
    if (dotCount == 0) {
      return text.length > 2 ? oldValue : newValue;
    }
    final parts = text.split('.');
    final before = parts[0];
    final after = parts.length > 1 ? parts[1] : '';
    if (before.length != 1 || after.length > 1) return oldValue;
    return newValue;
  }
}
