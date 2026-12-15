import 'package:flutter/material.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';

/// Shared avatar for [IntegratedChatListScreen] rows and the
/// [IntegratedChatDetailScreen] header. Fallback priority:
/// 1. Network profile image (if it fails to load, falls back live to 2/3).
/// 2. Gender icon (`MALE`/`FEMALE`) when there's no profile image.
/// 3. The existing multi-color first-letter initial avatar.
class ChatAvatar extends StatefulWidget {
  final String? avatarUrl;
  final String? gender;
  final String title;
  final int colorSeed;
  final double radius;

  /// Overrides the [colorSeed]-derived multi-color tint — used where a
  /// screen already has its own fixed accent color for this avatar (e.g.
  /// the Starred Messages screen) and shouldn't visually change.
  final Color? color;

  const ChatAvatar({
    super.key,
    required this.avatarUrl,
    required this.gender,
    required this.title,
    this.colorSeed = 0,
    this.radius = 20,
    this.color,
  });

  @override
  State<ChatAvatar> createState() => _ChatAvatarState();
}

class _ChatAvatarState extends State<ChatAvatar> {
  bool _networkImageFailed = false;

  @override
  void didUpdateWidget(covariant ChatAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.avatarUrl != widget.avatarUrl) {
      _networkImageFailed = false;
    }
  }

  bool get _hasNetworkImage =>
      !_networkImageFailed &&
      widget.avatarUrl != null &&
      widget.avatarUrl != 'null' &&
      widget.avatarUrl!.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? chatAvatarColorFor(widget.colorSeed);

    if (_hasNetworkImage) {
      return CircleAvatar(
        radius: widget.radius,
        backgroundColor: color.withValues(alpha: 0.18),
        backgroundImage: NetworkImage(
          "${GlobalConstants.Image_url}${widget.avatarUrl}",
        ),
        onBackgroundImageError: (_, _) {
          if (!mounted) return;
          setState(() => _networkImageFailed = true);
        },
      );
    }

    final normalizedGender = widget.gender?.trim().toUpperCase();
    if (normalizedGender == 'MALE') {
      return CircleAvatar(
        radius: widget.radius,
        backgroundColor: color.withValues(alpha: 0.18),
        backgroundImage: const AssetImage(CustomAssetUrl.maleicon),
      );
    }
    if (normalizedGender == 'FEMALE') {
      return CircleAvatar(
        radius: widget.radius,
        backgroundColor: color.withValues(alpha: 0.18),
        backgroundImage: const AssetImage(CustomAssetUrl.femalicon),
      );
    }

    return CircleAvatar(
      radius: widget.radius,
      backgroundColor: color.withValues(alpha: 0.18),
      child: customText(
        title: widget.title.isNotEmpty ? widget.title[0].toUpperCase() : '?',
        color: color,
        fontWeight: FontWeight.bold,
      ),
    );
  }
}
