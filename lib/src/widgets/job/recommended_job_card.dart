// ignore_for_file: use_build_context_synchronously

import 'package:flutter/material.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/constants/custom_snackbar.dart';
import 'package:job_circle/src/constants/enum.dart';
import 'package:job_circle/src/model/job_model/job_filter_model.dart';
import 'package:job_circle/src/model/job_model/job_home_page_model.dart';
import 'package:job_circle/src/provider/job_provider/job_page_provider.dart';
import 'package:job_circle/src/screen/Jobs/job_detail_page.dart';
import 'package:job_circle/src/services/navigation/navigation_services.dart';
import 'package:job_circle/src/utils/shared_preference/shared_preference.dart';
import 'package:job_circle/src/widgets/custom_network_image.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

/// Compact job card shared by the Home screen's recommendation sections and
/// their "See all" full-list page ([RecommendViewMore]): logo, headline/
/// company, location + experience, salary, and — bottom-right — a
/// match-score pill colored by the API's `matchLabel` tier ("Excellent" /
/// "Strong" / "Good" / "Potential"). Tap-to-detail and the save/favorite
/// icon call the exact same `JobProvider` methods with the same validation
/// as `CustomJobCard` (the Jobs home tab's card) — only the layout differs.
class RecommendedJobCard extends StatelessWidget {
  final JobContent job;
  final UserData? userData;
  final double? matchScore;
  final String? matchLabel;

  const RecommendedJobCard({
    super.key,
    required this.job,
    required this.userData,
    this.matchScore,
    this.matchLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final shadow = colors.shadowColor ?? Colors.black;
    final isLoading = ValueNotifier<bool>(false);
    final locationAndExperience = [
      if ((job.locationWithWorkType ?? '').trim().isNotEmpty)
        job.locationWithWorkType!.replaceAll('(OnSite)', '(Onsite)'),
      if (job.experienceRequired != null &&
          job.experienceRequired!.trim().isNotEmpty)
        _formatExperience(job.experienceRequired!.replaceAll('Years', 'yrs')),
    ].join(' • ');
    final salaryText = _formatSalary(job.salaryRange);

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        NavigationService.push(
          JobDetailPage(
            resume: userData?.cv_link ?? '',
            jobId: job.id!,
            fromWhere: FromWhere.homePage,
          ),
        );
      },
      child: Container(
        width: double.infinity,
        // padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.surfaceColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: shadow.withValues(alpha: 0.06)),
          boxShadow: [
            BoxShadow(
              color: shadow.withValues(alpha: 0.10),
              blurRadius: 14,
              spreadRadius: -2,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  height: 40,
                  width: 40,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Constants.lightdull,
                    border: Border.all(color: colors.textColor!),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: (job.companyIcon ?? '').trim().isNotEmpty
                      ? CustomNetworkImage(
                          imageUrl:
                              "${GlobalConstants.Image_url}${job.companyIcon}",
                          defaultIcon: Icons.home,
                        )
                      : Image.network(
                          CustomIconUrl.companyicon,
                          fit: BoxFit.contain,
                          color: colors.unselectedNavTabIconColor,
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      customText(
                        title: job.jobHeadline ?? '',
                        fontSize: job.jobHeadline != null
                            ? job.jobHeadline!.length < 30
                                  ? 16
                                  : 14
                            : 14,
                        fontWeight: FontWeight.w700,
                        maxlines: 2,
                        overflow: TextOverflow.ellipsis,
                        color: colors.headingColor,
                      ),
                      if ((job.companyName ?? '').trim().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        customText(
                          title: job.companyName!,
                          fontSize: 12,
                          color: colors.subtitleTextColor,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                ValueListenableBuilder<bool>(
                  valueListenable: isLoading,
                  builder: (context, loading, child) {
                    if (loading) {
                      return const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Constants.darkBlue,
                        ),
                      );
                    }
                    return InkWell(
                      onTap: () => _toggleSaveJob(context, job, isLoading),
                      child: CustomNetworkImage(
                        height: 20,
                        width: 20,
                        color: job.isFavorite == true
                            ? Constants.darkBlue
                            : Constants.subtitleclr,
                        imageUrl: job.isFavorite == true
                            ? CustomIconUrl.savedicon
                            : CustomIconUrl.saveicon,
                        defaultIcon: job.isFavorite == true
                            ? Icons.bookmark_outlined
                            : Icons.bookmark_border_outlined,
                      ),
                    );
                  },
                ),
              ],
            ),
            if (locationAndExperience.isNotEmpty) ...[
              const SizedBox(height: 10),
              _buildInfoRow(
                Icons.location_on_outlined,
                locationAndExperience,
                colors,
              ),
            ],
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: _buildInfoRow(
                    Icons.currency_rupee,
                    salaryText,
                    colors,
                  ),
                ),
                if (matchScore != null) ...[
                  const SizedBox(width: 8),
                  _matchScorePill(matchScore!, matchLabel),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(IconData icon, String text, AppColors colors) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: Constants.subtitleclr),
        const SizedBox(width: 5),
        Expanded(
          child: customText(
            title: text.replaceAll('(OnSite)', '(Onsite)'),
            fontSize: 12,
            color: colors.headingColor,
          ),
        ),
      ],
    );
  }

  /// Same validation/provider calls as `CustomJobCard`'s save icon.
  Future<void> _toggleSaveJob(
    BuildContext context,
    JobContent job,
    ValueNotifier<bool> isLoading,
  ) async {
    final userId = SharedPrefsHelper.getInt(ESharedPreferences.user_id);
    if (job.id == null || (job.isFavorite == true && job.favJobId == null)) {
      CustomSnackbar.show("Invalid JobData", true);
      return;
    }

    isLoading.value = true;
    final jobProvider = Provider.of<JobProvider>(context, listen: false);
    if (job.isFavorite == true) {
      await jobProvider.removeFavoriteJob(favId: job.favJobId ?? 0);
    } else {
      await jobProvider.saveFavoriteJob(
        userId: int.parse(userId.toString()),
        jobId: job.id ?? 0,
      );
    }
    isLoading.value = false;
  }

  Widget _matchScorePill(double matchScore, String? matchLabel) {
    final score = matchScore.round().clamp(0, 100);
    final tierColor = _matchLabelColor(matchLabel);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: tierColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: customText(
        title: 'Match $score%',
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: tierColor,
      ),
    );
  }

  /// One fixed color per `matchLabel` tier the recommendations API sends
  /// ("Excellent Match" / "Strong Match" / "Good Match" / "Potential
  /// Match") — matched by keyword so the exact backend wording doesn't
  /// have to be hardcoded in full. Falls back to a neutral grey for any
  /// other/missing label.
  Color _matchLabelColor(String? matchLabel) {
    final label = (matchLabel ?? '').toLowerCase();
    if (label.contains('excellent')) return const Color(0xFF16A34A);
    if (label.contains('strong')) return const Color(0xFF2F6FED);
    if (label.contains('good')) return const Color(0xFFCA8A04);
    if (label.contains('potential')) return const Color(0xFF9333EA);
    return const Color(0xFF64748B);
  }

  String _formatExperience(String exp) {
    final regex = RegExp(r'^(\d+)\s*-\s*& above yrs$');
    final match = regex.firstMatch(exp);
    if (exp.contains("6 months & Above")) return "6 months and above";
    if (match != null) return "${match.group(1)}yrs and above";
    return exp;
  }

  String _formatSalary(String? salaryRange) {
    if (salaryRange == null || salaryRange.isEmpty) return '';

    String suffix = '';
    if (salaryRange.endsWith(' 0')) {
      suffix = ' LPA';
      salaryRange = salaryRange.replaceFirst(RegExp(r'\s0$'), '');
    } else if (salaryRange.endsWith(' 1')) {
      suffix = ' per month';
      salaryRange = salaryRange.replaceFirst(RegExp(r'\s1$'), '');
    }

    final parts = salaryRange.split('-').map((e) => e.trim()).toList();

    String formatAmount(String str) {
      final amount = int.tryParse(str);
      if (amount == null || amount == 0) return '';
      if (amount >= 100000) {
        final lacs = amount / 100000;
        return lacs.toStringAsFixed(lacs % 1 == 0 ? 0 : 1);
      } else if (amount >= 1000) {
        final thousands = amount / 1000;
        return '${thousands.toStringAsFixed(thousands % 1 == 0 ? 0 : 1)}K';
      }
      return amount.toString();
    }

    if (parts.length == 2) {
      final start = formatAmount(parts[0]);
      final end = formatAmount(parts[1]);
      return end.isEmpty ? '$start$suffix' : '$start - $end$suffix';
    }
    return formatAmount(parts[0]) + suffix;
  }
}
