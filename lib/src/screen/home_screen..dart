// The "Match & Refer" banner stays static (per request); the job list below
// it is wired to the real recommendations API. The job card itself
// (`RecommendedJobCard`) is shared with the "See all" full-list page
// (`RecommendViewMore`) so both stay visually and behaviorally identical.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/job_model/job_filter_model.dart';
import 'package:job_circle/src/model/job_model/job_home_page_model.dart';
import 'package:job_circle/src/model/job_model/recommend_job_model.dart';
import 'package:job_circle/src/provider/job_provider/job_page_provider.dart';
import 'package:job_circle/src/screen/career_preference.dart';
import 'package:job_circle/src/screen/recommend_view_more.dart';
import 'package:job_circle/src/screen/user_profile/user_profile.dart';
import 'package:job_circle/src/services/navigation/navigation_services.dart';
import 'package:job_circle/src/widgets/custom/home_app_bar.dart';
import 'package:job_circle/src/widgets/job/recommended_job_card.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:provider/provider.dart';

class HomeScreen extends StatefulWidget {
  // Same pattern as JobHomePage: the drawer belongs to BottomNavBar's outer
  // Scaffold (the one that also owns the bottom nav bar), so this screen
  // must open THAT key rather than own a separate nested Scaffold+drawer —
  // otherwise its drawer only overlays its own nested Scaffold's bounds and
  // renders behind the bottom nav bar instead of above it.
  final GlobalKey<ScaffoldState> scaffoldKey;

  const HomeScreen({super.key, required this.scaffoldKey});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchController = TextEditingController();

  // Single shared horizontal gutter for this page's content (banner,
  // section headings, empty-state container) so every edge lines up —
  // previously these each hardcoded their own close-but-different value
  // (16 / 10 / 15).
  static const double _pageHPadding = 10;

  // Recommendation sections only ever show a short preview here — the rest
  // is behind each section's "See all" link (RecommendViewMore). The plain
  // fallback list (no recommendation data at all) keeps its own in-place
  // "View More" pagination since it isn't one of that page's tabs.
  static const int _previewCount = 4;
  static const int _initialVisibleCount = 4;
  static const int _loadMoreStep = 3;

  int _fallbackVisibleCount = _initialVisibleCount;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _onRefresh(JobProvider jobProvider) async {
    await jobProvider.fetchJobs(isRefresh: true, applyCityFilter: true);
    if (!mounted) return;
    setState(() {
      _fallbackVisibleCount = _initialVisibleCount;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Scaffold(
      backgroundColor: colors.bgColor,
      appBar: HomeAppBar(
        scaffoldKey: widget.scaffoldKey,
        searchController: _searchController,
        searchHint: 'Search jobs, people, companies...',
        dynamicHintWords: const ['Jobs', 'People', 'Companies'],
        onSearchChanged: (_) {},
      ),
      body: Consumer<JobProvider>(
        builder: (context, jobProvider, _) {
          return RefreshIndicator(
            color: colors.darkBlue ?? Constants.darkBlue,
            onRefresh: () => _onRefresh(jobProvider),
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                _pageHPadding,
                0,
                _pageHPadding,
                16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _matchReferBanner(colors),
                  const SizedBox(height: 8),
                  _buildJobRecommendations(colors, jobProvider),
                ],
              ),
            ),
          );
        },
      ),
      //bottomNavigationBar: _bottomNavBar(colors),
    );
  }

  // ---------------------------------------------------------------------
  // Job list — grouped by the recommendations API's `matchSource`
  // ("PROFILE" / "CAREER_PREFERENCE" / "BOTH"), highest matchScore first.
  // `mixJobs` is every recommended row regardless of source, so it's a
  // superset of `profileJobs`/`careerPrefJobs` — meaning "no recommendation
  // data at all" (AI disabled, or nothing matched) is exactly "mixJobs is
  // empty". The Profile/Career-preference sections always show their own
  // list-or-empty-container independently; only the AI-matching slot falls
  // back to the Jobs tab's plain job list when there's nothing to show.
  // ---------------------------------------------------------------------
  Widget _buildJobRecommendations(AppColors colors, JobProvider jobProvider) {
    final userData = jobProvider.userData;
    final profileJobs = jobProvider.profileRecommendedJobs;
    final careerPrefJobs = jobProvider.careerPrefRecommendedJobs;
    final mixJobs = jobProvider.mixRecommendedJobs;

    if (jobProvider.recommendLoading && mixJobs.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(
          child: CircularProgressIndicator(color: Constants.darkBlue),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (profileJobs.isNotEmpty)
          _buildJobSection(
            colors: colors,
            heading: 'Jobs Based on Profile',
            tabTitle: 'Profile Based',
            subtitle:
                "Jobs matching your education, skills and work experience.",
            jobs: profileJobs,
            userData: userData,
          )
        else
          _emptyRecommendationContainer(
            onTab: () {
              NavigationService.push(UserProfile());
            },
            colors,
            icon: Icons.person_outline_rounded,
            message: 'Complete Your Profile For Job Recommendation',
          ),
        const SizedBox(height: 20),
        if (careerPrefJobs.isNotEmpty)
          _buildJobSection(
            colors: colors,
            heading: 'Jobs Based on Career Preference',
            tabTitle: 'Career Preference Based',
            subtitle:
                "Jobs matching your preferred roles and career interests.",
            jobs: careerPrefJobs,
            userData: userData,
          )
        else
          _emptyRecommendationContainer(
            onTab: () {
              NavigationService.push(CareerPreference(isFromDrawer: false));
            },
            colors,
            icon: Icons.tune_rounded,
            message: 'Complete Preference Detail For Recommendation',
          ),
        const SizedBox(height: 20),
        if (mixJobs.isNotEmpty)
          _buildJobSection(
            colors: colors,
            heading: 'AI Matching',
            tabTitle: 'AI Matching',
            subtitle:
                "AI-recommended jobs based on your career preferences and profile.",
            jobs: mixJobs,
            userData: userData,
          )
        else
          _buildFallbackJobsList(colors, jobProvider.jobs, userData),
      ],
    );
  }

  /// Shows a fixed short preview (`_previewCount`) of [jobs]; the rest lives
  /// behind the "See all" link next to [heading], which opens
  /// [RecommendViewMore] pre-selected to [tabTitle]'s tab.
  Widget _buildJobSection({
    required AppColors colors,
    required String heading,
    required String tabTitle,
    required List<RecommendedJobEntry> jobs,
    required UserData? userData,
    required String subtitle,
  }) {
    final visibleJobs = jobs.take(_previewCount).toList();
    final hasMore = jobs.length > visibleJobs.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  customText(
                    title: heading,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: colors.headingColor,
                  ),
                  customText(
                    title: subtitle,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.subTitleColor,
                    fontStyle: FontStyle.italic,
                  ),
                ],
              ),
            ),
            if (hasMore) _seeAllLink(colors, tabTitle),
          ],
        ),
        const SizedBox(height: 10),
        for (int i = 0; i < visibleJobs.length; i++) ...[
          RecommendedJobCard(
            job: visibleJobs[i].job,
            userData: userData,
            matchScore: visibleJobs[i].matchScore,
            matchLabel: visibleJobs[i].matchLabel,
          ),
          if (i != visibleJobs.length - 1) Divider(thickness: 1.0),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _seeAllLink(AppColors colors, String tabTitle) {
    final accent = colors.darkBlue ?? Constants.darkBlue;
    return Padding(
      padding: const EdgeInsets.only(left: 8, top: 2),
      child: InkWell(
        onTap: () => NavigationService.push(
          RecommendViewMore(initialTabTitle: tabTitle),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            customText(
              title: 'See all',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: accent,
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: accent),
          ],
        ),
      ),
    );
  }

  Widget _buildFallbackJobsList(
    AppColors colors,
    List<JobContent> jobs,
    UserData? userData,
  ) {
    if (jobs.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: customText(
            title: 'No jobs found',
            fontSize: 13,
            color: colors.subtitleTextColor,
          ),
        ),
      );
    }

    final visibleJobs = jobs.take(_fallbackVisibleCount).toList();
    final hasMore = jobs.length > visibleJobs.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int i = 0; i < visibleJobs.length; i++) ...[
          RecommendedJobCard(job: visibleJobs[i], userData: userData),
          if (i != visibleJobs.length - 1)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Divider(thickness: 1.0),
            ),
          const SizedBox(height: 10),
        ],
        if (hasMore)
          _viewMoreButton(
            colors,
            () => setState(() => _fallbackVisibleCount += _loadMoreStep),
          ),
      ],
    );
  }

  Widget _viewMoreButton(AppColors colors, VoidCallback onTap) {
    final accent = colors.darkBlue ?? Constants.darkBlue;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Center(
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: accent.withValues(alpha: 0.25)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                customText(
                  title: 'View More',
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: accent,
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: accent,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _emptyRecommendationContainer(
    AppColors colors, {
    required Function() onTab,
    required IconData icon,
    required String message,
  }) {
    return InkWell(
      onTap: onTab,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
        decoration: BoxDecoration(
          color: colors.surfaceColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.darkBlue!),
        ),
        child: Column(
          children: [
            Icon(icon, size: 30, color: colors.subtitleTextColor),
            const SizedBox(height: 10),
            customText(
              title: message,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colors.subtitleTextColor,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // "Match & Refer" hero banner — auto-scrolling carousel background with
  // the upload button floating in a Stack, overflowing past the card's
  // bottom edge.
  // ---------------------------------------------------------------------
  Widget _matchReferBanner(AppColors colors) {
    final accent = colors.darkBlue ?? Constants.darkBlue;
    return Padding(
      padding: const EdgeInsets.only(bottom: 22, top: 10),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              height: 150,
              width: double.infinity,
              child: const _MatchReferCarousel(),
            ),
          ),
          Positioned(
            left: 18,
            right: 18,
            bottom: -18,
            child: _uploadReferralButton(accent),
          ),
        ],
      ),
    );
  }

  Widget _uploadReferralButton(Color accent) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.35),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {},
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.cloud_upload_outlined,
                  color: Colors.white,
                  size: 18,
                ),
                const SizedBox(width: 8),
                customText(
                  title: 'Upload Referral Resume',
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Bottom nav bar: Home / ATS / floating + / Network / Profile
  // ---------------------------------------------------------------------
  Widget _bottomNavBar(AppColors colors) {
    final accent = colors.darkBlue ?? Constants.darkBlue;
    final shadow = colors.shadowColor ?? Colors.black;
    return SizedBox(
      height: 72,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(top: 10, bottom: 10),
            decoration: BoxDecoration(
              color: colors.appbarColor,
              boxShadow: [
                BoxShadow(
                  color: shadow.withValues(alpha: 0.10),
                  blurRadius: 14,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _navItem(colors, Icons.home_rounded, 'Home', true),
                _navItem(colors, Icons.work_outline_rounded, 'ATS', false),
                const SizedBox(width: 48),
                _navItem(colors, Icons.diversity_3_rounded, 'Network', false),
                _navItem(
                  colors,
                  Icons.person_outline_rounded,
                  'Profile',
                  false,
                ),
              ],
            ),
          ),
          Positioned(
            top: -14,
            child: Container(
              height: 52,
              width: 52,
              decoration: BoxDecoration(
                color: accent,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.4),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: const Icon(
                Icons.add_rounded,
                color: Colors.white,
                size: 26,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _navItem(AppColors colors, IconData icon, String label, bool active) {
    final activeColor = colors.darkBlue ?? Constants.darkBlue;
    final inactiveColor = colors.subtitleTextColor ?? Colors.grey;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 22, color: active ? activeColor : inactiveColor),
        const SizedBox(height: 2),
        customText(
          title: label,
          fontSize: 10,
          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          color: active ? activeColor : inactiveColor,
        ),
      ],
    );
  }
}

class _CarouselSlideData {
  final IconData icon;
  final String heading;
  final String subtitle;
  final Color color;

  const _CarouselSlideData({
    required this.icon,
    required this.heading,
    required this.subtitle,
    required this.color,
  });
}

/// Auto-advancing background for the "Match & Refer" banner — 4 slides,
/// each a vivid tinted panel (colors from the app's theme-independent
/// [chatAvatarPalette], same palette already used for chat avatars/career
/// preference icons) so it stays legible in both Light and Dark mode. Page
/// dots sit near the top since the bottom edge is where the floating
/// upload button overlaps.
class _MatchReferCarousel extends StatefulWidget {
  const _MatchReferCarousel();

  @override
  State<_MatchReferCarousel> createState() => _MatchReferCarouselState();
}

class _MatchReferCarouselState extends State<_MatchReferCarousel> {
  static final List<_CarouselSlideData> _slides = [
    _CarouselSlideData(
      icon: Icons.person_search_rounded,
      heading: 'Match & Refer',
      subtitle: 'Upload a resume and find the best job matches to refer',
      color: chatAvatarPalette[1],
    ),
    _CarouselSlideData(
      icon: Icons.auto_awesome_rounded,
      heading: 'Smart AI Matching',
      subtitle: 'Get job matches ranked by real compatibility score',
      color: chatAvatarPalette[3],
    ),
    _CarouselSlideData(
      icon: Icons.volunteer_activism_rounded,
      heading: 'Refer & Earn',
      subtitle: 'Help your network land jobs and earn rewards',
      color: chatAvatarPalette[5],
    ),
    _CarouselSlideData(
      icon: Icons.trending_up_rounded,
      heading: 'Grow Your Career',
      subtitle: 'Discover roles that match your skills and goals',
      color: chatAvatarPalette[2],
    ),
  ];

  late final PageController _pageController;
  Timer? _timer;
  int _currentPage = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      final next = (_currentPage + 1) % _slides.length;
      _pageController.animateToPage(
        next,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        PageView.builder(
          controller: _pageController,
          itemCount: _slides.length,
          onPageChanged: (index) => setState(() => _currentPage = index),
          itemBuilder: (context, index) => _slide(_slides[index]),
        ),
        Positioned(
          top: 5,
          right: 16,
          child: Row(
            children: List.generate(_slides.length, (i) {
              final active = i == _currentPage;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                margin: const EdgeInsets.symmetric(horizontal: 2),
                width: active ? 14 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: active
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(3),
                ),
              );
            }),
          ),
        ),
      ],
    );
  }

  Widget _slide(_CarouselSlideData slide) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 34),
      color: slide.color,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                customText(
                  title: slide.heading,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
                const SizedBox(height: 6),
                customText(
                  title: slide.subtitle,
                  fontSize: 12,
                  color: Colors.white.withValues(alpha: 0.92),
                  softwrap: true,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            height: 56,
            width: 56,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: Icon(slide.icon, color: Colors.white, size: 28),
          ),
        ],
      ),
    );
  }
}
