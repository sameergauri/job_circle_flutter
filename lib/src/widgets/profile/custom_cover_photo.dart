import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/constants/custom_snackbar.dart';
import 'package:job_circle/src/provider/user_profile/user_profile_provider.dart';
import 'package:job_circle/src/services/file_upload_service.dart';
import 'package:job_circle/src/utils/utils.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';

/// Banner-style cover photo shown behind the profile picture, same spot
/// [ConnectionProfileScreen] already shows a plain banner color — here it's
/// an actual uploadable image, cropped to this fixed aspect ratio so it
/// always fills the banner cleanly once uploaded.
class CustomCoverPhotoContainer extends StatefulWidget {
  final ProfileProvider profileProvider;
  final double height;

  const CustomCoverPhotoContainer({
    super.key,
    required this.profileProvider,
    required this.height,
  });

  /// Width:height — locked in the cropper so whatever the user picks
  /// always comes back fit for this exact banner shape.
  static const double aspectRatio = 16 / 6;

  @override
  State<CustomCoverPhotoContainer> createState() =>
      _CustomCoverPhotoContainerState();
}

class _CustomCoverPhotoContainerState extends State<CustomCoverPhotoContainer> {
  bool _isBusy = false;

  bool _hasCover(String? url) =>
      url != null && url.trim().isNotEmpty && url != 'null' && url != ' ';

  Future<void> _pickCropAndUpload() async {
    if (_isBusy) return;
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 95,
    );
    if (picked == null) return;
    if (!mounted) return;

    final colors = context.appColors;
    final cropped = await ImageCropper().cropImage(
      sourcePath: picked.path,
      aspectRatio: const CropAspectRatio(ratioX: 16, ratioY: 6),
      compressQuality: 90,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: 'Adjust Cover Photo',
          toolbarColor: colors.appbarColor,
          toolbarWidgetColor: colors.headingColor,
          lockAspectRatio: true,
          hideBottomControls: false,
        ),
        IOSUiSettings(
          title: 'Adjust Cover Photo',
          aspectRatioLockEnabled: true,
        ),
      ],
    );
    if (cropped == null || !mounted) return;

    setState(() => _isBusy = true);
    Utils.showLoaderDialog(context, 'Uploading cover photo...');
    try {
      final result = await FileUploadService().uploadSingleFile(
        'cover_photo',
        File(cropped.path),
      );
      if (!mounted) return;
      Navigator.of(context).pop(); // close loader
      if (result != null &&
          result['resultKey'] == 'SUCCESS' &&
          result['resultData']?['files'] != null &&
          (result['resultData']['files'] as List).isNotEmpty) {
        final String? filename = result['resultData']['files'][0]['fileName'];
        await widget.profileProvider.updateCoverPhoto(
          widget.profileProvider.profile!,
          filename,
        );
      } else {
        CustomSnackbar.show('Could not upload cover photo', true);
      }
    } catch (e) {
      if (mounted) Navigator.of(context).pop();
      CustomSnackbar.show('Could not upload cover photo', true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _confirmDelete() async {
    final colors = context.appColors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.bottomsheetbgColor,
        title: customText(
          title: 'Remove cover photo?',
          color: colors.headingColor,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: customText(title: 'Cancel', color: colors.subTitleColor),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: customText(
              title: 'Remove',
              color: Colors.redAccent,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await widget.profileProvider.deleteCoverPhoto(
      widget.profileProvider.profile!,
    );
  }

  /// Same look as the app's other action sheets (e.g. "Add Resume" on this
  /// same page) — rounded card, title row with a close icon, and icon-box
  /// option rows — instead of a plain default-styled [ListTile] sheet.
  void _showOptions() {
    final colors = context.appColors;
    showModalBottomSheet(
      barrierColor: (colors.headingColor ?? Colors.black).withValues(
        alpha: 0.3,
      ),
      backgroundColor: Colors.transparent,
      elevation: 1,
      context: context,
      builder: (sheetContext) {
        return Container(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
          decoration: BoxDecoration(
            color: colors.bottomsheetbgColor,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    customText(
                      title: 'Cover Photo',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: colors.darkBlue,
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: Icon(
                        Icons.cancel_outlined,
                        color: colors.headingColor,
                      ),
                    ),
                  ],
                ),
                _coverOptionTile(
                  colors,
                  icon: Icons.photo_library_outlined,
                  iconColor: colors.darkBlue ?? Constants.darkBlue,
                  title: 'Change Cover Photo',
                  subtitle: 'Pick a new photo from your gallery',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _pickCropAndUpload();
                  },
                ),
                _coverOptionTile(
                  colors,
                  icon: Icons.delete_outline,
                  iconColor: Colors.redAccent,
                  title: 'Remove Cover Photo',
                  subtitle: 'Delete your current cover photo',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _confirmDelete();
                  },
                ),
                const SizedBox(height: 6),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _coverOptionTile(
    AppColors colors, {
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: Container(
          height: 40,
          width: 40,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: iconColor),
        ),
        title: customText(
          title: title,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: colors.headingColor,
        ),
        subtitle: customText(
          title: subtitle,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: colors.subTitleColor,
        ),
        onTap: onTap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final coverUrl = widget.profileProvider.profile?.coverPhotoUrl;
    final hasCover = _hasCover(coverUrl);

    return GestureDetector(
      onTap: _isBusy
          ? null
          : hasCover
          ? _showOptions
          : _pickCropAndUpload,
      child: SizedBox(
        width: double.infinity,
        height: widget.height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            hasCover
                ? Image.network(
                    "${GlobalConstants.Image_url}$coverUrl",
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => _placeholder(colors),
                  )
                : _placeholder(colors),
            Positioned(
              right: 10,
              bottom: 10,
              child: CircleAvatar(
                radius: 16,
                backgroundColor: Colors.black38,
                child: Icon(
                  hasCover ? Icons.edit : Icons.add_a_photo_outlined,
                  size: 16,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _placeholder(AppColors colors) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            (colors.darkBlue ?? Constants.darkBlue).withValues(alpha: 0.18),
            colors.bottomsheerCard1Color ?? Constants.lightdull,
          ],
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.add_photo_alternate_outlined,
              size: 30,
              color: colors.subTitleColor,
            ),
            const SizedBox(height: 4),
            customText(
              title: 'Add Cover Photo',
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: colors.subTitleColor,
            ),
          ],
        ),
      ),
    );
  }
}
