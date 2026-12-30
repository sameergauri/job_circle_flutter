// Static UI only (per request) — matches the provided reference mockup.
// No data wiring, no navigation side effects; every tap target here is
// purely decorative until this screen is actually hooked into the app.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static const List<_DemoJob> _sampleJobs = [
    _DemoJob(
      logoText: 'ABC',
      logoColor: Color(0xFF2F6FED),
      title: 'Customer Service Executive',
      company: 'ABC Insurance Ltd',
      location: 'Mumbai',
      experience: '2-5 yrs',
      salary: '₹3 – 5 LPA',
      matchPercent: 92,
    ),
    _DemoJob(
      logoText: 'T',
      logoColor: Color(0xFF8E24AA),
      title: 'Product Manager',
      company: 'TechNova Solutions',
      location: 'Pune',
      experience: '3-6 yrs',
      salary: '₹8 – 12 LPA',
      matchPercent: 87,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Scaffold(
      backgroundColor: colors.bgColor,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _topBar(colors),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _searchBar(colors),
                    const SizedBox(height: 16),
                    _matchReferBanner(colors),
                    const SizedBox(height: 8),
                    _sectionTitleRow(colors),
                    const SizedBox(height: 10),
                    for (final job in _sampleJobs)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _jobCard(colors, job),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      //bottomNavigationBar: _bottomNavBar(colors),
    );
  }

  // ---------------------------------------------------------------------
  // App bar: brand mark + "Job Circle", search icon, bell/mail with badges
  // ---------------------------------------------------------------------
  Widget _topBar(AppColors colors) {
    final accent = colors.darkBlue ?? Constants.darkBlue;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 6),
      child: Row(
        children: [
          Icon(Icons.groups_rounded, color: accent, size: 26),
          const SizedBox(width: 8),
          customText(
            title: 'Job Circle',
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: accent,
          ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Icon(
              Icons.search_rounded,
              size: 23,
              color: colors.headingColor,
            ),
          ),
          _badgeIcon(colors, Icons.notifications_none_rounded, 2),
          _badgeIcon(colors, Icons.mail_outline_rounded, 2),
        ],
      ),
    );
  }

  Widget _badgeIcon(AppColors colors, IconData icon, int count) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: SizedBox(
        width: 28,
        height: 28,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Center(child: Icon(icon, size: 22, color: colors.headingColor)),
            if (count > 0)
              Positioned(
                right: -3,
                top: -3,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  constraints: const BoxConstraints(
                    minWidth: 16,
                    minHeight: 16,
                  ),
                  decoration: const BoxDecoration(
                    color: Colors.redAccent,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: customText(
                      title: '$count',
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Search bar (static — no TextField, purely visual on this page)
  // ---------------------------------------------------------------------
  Widget _searchBar(AppColors colors) {
    final shadow = colors.shadowColor ?? Colors.black;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surfaceColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: shadow.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 20, color: colors.subtitleTextColor),
          const SizedBox(width: 10),
          Expanded(
            child: customText(
              title: 'Search jobs, people, companies...',
              fontSize: 13,
              color: colors.subtitleTextColor,
            ),
          ),
        ],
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
      padding: const EdgeInsets.only(bottom: 22),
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
  // "Recommended Jobs" section
  // ---------------------------------------------------------------------
  Widget _sectionTitleRow(AppColors colors) {
    final accent = colors.darkBlue ?? Constants.darkBlue;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        customText(
          title: 'Recommended Jobs',
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: colors.headingColor,
        ),
        Row(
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
      ],
    );
  }

  Widget _jobCard(AppColors colors, _DemoJob job) {
    final shadow = colors.shadowColor ?? Colors.black;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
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
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: job.logoColor,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: customText(
                  title: job.logoText,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    customText(
                      title: job.title,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: colors.headingColor,
                    ),
                    const SizedBox(height: 2),
                    customText(
                      title: job.company,
                      fontSize: 12,
                      color: colors.subtitleTextColor,
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.bookmark_border_rounded,
                size: 20,
                color: colors.subtitleTextColor,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                Icons.location_on_outlined,
                size: 14,
                color: colors.subtitleTextColor,
              ),
              const SizedBox(width: 4),
              customText(
                title: '${job.location} • ${job.experience}',
                fontSize: 11,
                color: colors.subtitleTextColor,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              customText(
                title: job.salary,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: colors.headingColor,
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF16A34A).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: customText(
                  title: 'Match ${job.matchPercent}%',
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF16A34A),
                ),
              ),
            ],
          ),
        ],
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

/// Hardcoded sample content for this static mockup — no provider/service
/// wiring, matches the reference image's two example job listings.
class _DemoJob {
  final String logoText;
  final Color logoColor;
  final String title;
  final String company;
  final String location;
  final String experience;
  final String salary;
  final int matchPercent;

  const _DemoJob({
    required this.logoText,
    required this.logoColor,
    required this.title,
    required this.company,
    required this.location,
    required this.experience,
    required this.salary,
    required this.matchPercent,
  });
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
          top: 14,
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
