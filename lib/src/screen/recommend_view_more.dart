import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/job_model/job_filter_model.dart';
import 'package:job_circle/src/model/job_model/recommend_job_model.dart';
import 'package:job_circle/src/provider/job_provider/job_page_provider.dart';
import 'package:job_circle/src/widgets/job/recommended_job_card.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:job_circle/src/widgets/text_field/custom_dynamic_text_field.dart';
import 'package:provider/provider.dart';

/// Full list behind the Home screen's "See all" links — one tab per
/// recommendation source that actually has data ("Profile Based" /
/// "Career Preference Based" / "AI Matching"), each showing every job for
/// that source (not just the Home screen's short preview), with a local
/// search box. Card look, save/favorite behavior and job-detail navigation
/// are the exact same [RecommendedJobCard] used on the Home screen.
class RecommendViewMore extends StatefulWidget {
  /// Which tab to open on first — matched against the tab titles below.
  /// Falls back to the first available tab if this doesn't match any
  /// (e.g. that section had no data after all).
  final String? initialTabTitle;

  const RecommendViewMore({super.key, this.initialTabTitle});

  @override
  State<RecommendViewMore> createState() => _RecommendViewMoreState();
}

class _RecommendViewMoreState extends State<RecommendViewMore> {
  final TextEditingController _searchController = TextEditingController();
  // Owned here (not left to DynamicHintTextField's own internal one) so
  // typing stays focused even when a tab disappearing mid-search forces
  // TabController/TabBar churn above this field — a fresh internal
  // FocusNode on every such rebuild was dropping keyboard focus.
  final FocusNode _searchFocusNode = FocusNode();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  /// Which tabs exist is decided from the *unfiltered* buckets, so typing a
  /// search never changes the tab count — only each tab's job list/count
  /// (via [_filtered]) narrows live. Keeping the tab count itself stable
  /// avoids rebuilding `TabController` on every keystroke, which was
  /// dropping the search field's keyboard focus whenever a tab would
  /// otherwise have appeared/disappeared mid-search.
  List<_RecommendTab> _buildTabs(JobProvider jobProvider) {
    final tabs = <_RecommendTab>[];

    if (jobProvider.profileRecommendedJobs.isNotEmpty) {
      tabs.add(
        _RecommendTab(
          'Profile Based',
          _filtered(jobProvider.profileRecommendedJobs),
        ),
      );
    }

    if (jobProvider.careerPrefRecommendedJobs.isNotEmpty) {
      tabs.add(
        _RecommendTab(
          'Career Preference Based',
          _filtered(jobProvider.careerPrefRecommendedJobs),
        ),
      );
    }

    if (jobProvider.mixRecommendedJobs.isNotEmpty) {
      tabs.add(
        _RecommendTab('AI Matching', _filtered(jobProvider.mixRecommendedJobs)),
      );
    }

    return tabs;
  }

  /// Same fields/tags the Jobs tab's own search already matches on
  /// (`JobProvider._applyLocalFilters`) — role, headline, process, skills
  /// and the backend's role/industry/seniority search-keyword tags — plus
  /// location, which that search doesn't cover but this page's brief asks
  /// for explicitly.
  List<RecommendedJobEntry> _filtered(List<RecommendedJobEntry> jobs) {
    final query = _searchQuery.trim().toLowerCase();
    if (query.isEmpty) return jobs;
    return jobs.where((entry) {
      final job = entry.job;
      final matchesSearchKeywords =
          job.search_keywords?.allKeywords.any(
            (keyword) => keyword.toLowerCase().contains(query),
          ) ??
          false;
      return (job.rolename?.toLowerCase().contains(query) ?? false) ||
          (job.jobHeadline?.toLowerCase().contains(query) ?? false) ||
          (job.companyName?.toLowerCase().contains(query) ?? false) ||
          (job.process?.toLowerCase().contains(query) ?? false) ||
          (job.skills?.toLowerCase().contains(query) ?? false) ||
          (job.locationWithWorkType?.toLowerCase().contains(query) ?? false) ||
          (job.city?.toLowerCase().contains(query) ?? false) ||
          (job.location?.toLowerCase().contains(query) ?? false) ||
          matchesSearchKeywords;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final jobProvider = context.watch<JobProvider>();
    final userData = jobProvider.userData;
    final tabs = _buildTabs(jobProvider);
    final initialIndex = tabs.indexWhere(
      (t) => t.title == widget.initialTabTitle,
    );

    return DefaultTabController(
      length: tabs.isEmpty ? 1 : tabs.length,
      initialIndex: initialIndex >= 0 ? initialIndex : 0,
      child: Scaffold(
        backgroundColor: colors.bgColor,
        appBar: AppBar(
          backgroundColor: colors.appbarColor,
          elevation: 0,
          titleSpacing: 0,
          title: Padding(
            padding: const EdgeInsets.only(right: 12),
            child: DynamicHintTextField(
              isGmail: true,
              focusNode: _searchFocusNode,
              controller: _searchController,
              onChanged: (value) => setState(() => _searchQuery = value),
              hint: 'Search recommended jobs',
              dynamicHintWords: const [
                'Role',
                'Headline',
                'Industry',
                'Location',
              ],
            ),
          ),
          bottom: tabs.isEmpty
              ? null
              : TabBar(
                  overlayColor: WidgetStateProperty.all(Colors.transparent),
                  tabAlignment: TabAlignment.start,
                  isScrollable: true,
                  indicatorSize: TabBarIndicatorSize.label,
                  labelColor: colors.atsTabTextColor,
                  unselectedLabelColor: Constants.subtitleclr,
                  indicatorColor: colors.orangeLine,
                  labelStyle: GoogleFonts.merriweather(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colors.subtabTitleColor,
                  ),
                  unselectedLabelStyle: GoogleFonts.merriweather(
                    fontSize: 12,
                    fontWeight: FontWeight.normal,
                    color: colors.subtitleTextColor,
                  ),
                  tabs: tabs
                      .map((t) => Tab(text: '${t.title} (${t.jobs.length})'))
                      .toList(),
                ),
        ),
        body: tabs.isEmpty
            ? Center(
                child: customText(
                  title: 'No recommendations yet',
                  fontSize: 13,
                  color: colors.subtitleTextColor,
                ),
              )
            : TabBarView(
                children: tabs
                    .map((t) => _buildJobList(colors, t.jobs, userData))
                    .toList(),
              ),
      ),
    );
  }

  Widget _buildJobList(
    AppColors colors,
    List<RecommendedJobEntry> jobs,
    UserData? userData,
  ) {
    if (jobs.isEmpty) {
      return Center(
        child: customText(
          title: 'No jobs found',
          fontSize: 13,
          color: colors.subtitleTextColor,
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(top: 10, bottom: 10, left: 10, right: 10),
      itemCount: jobs.length,
      itemBuilder: (context, index) {
        final entry = jobs[index];
        return Column(
          children: [
            RecommendedJobCard(
              job: entry.job,
              userData: userData,
              matchScore: entry.matchScore,
              matchLabel: entry.matchLabel,
            ),
            if (index != jobs.length - 1) const Divider(thickness: 1.0),
          ],
        );
      },
    );
  }
}

class _RecommendTab {
  final String title;
  final List<RecommendedJobEntry> jobs;

  _RecommendTab(this.title, this.jobs);
}
