import 'package:flutter/material.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/screen/integrated_chat/manage_labels_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/quick_replies_screen.dart';
import 'package:job_circle/src/widgets/custom_network_image.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';

/// Chat-scoped settings, opened from the chat inbox's 3-dot menu —
/// currently holds just "Quick Reply", moved here out of the top-level
/// overflow menu.
class ChatSettingsScreen extends StatelessWidget {
  const ChatSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Scaffold(
      backgroundColor: colors.bgColor,
      appBar: AppBar(
        backgroundColor: colors.appbarColor,
        elevation: 0,
        iconTheme: IconThemeData(color: colors.headingColor),
        title: customText(
          title: 'Message Settings',
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: colors.headingColor,
        ),
      ),
      body: ListView(
        children: [
          ListTile(
            leading: CustomNetworkImage(
              imageUrl: CustomIconUrl.quickrepliesicon,
              color: colors.darkBlue,
              defaultIcon: Icons.bolt_outlined,
              height: 35,
              width: 35,
            ),
            title: customText(
              title: 'Quick Replies',
              fontWeight: FontWeight.w600,
              color: colors.headingColor,
            ),
            subtitle: customText(
              title: 'Manage your quick replies',
              fontSize: 12,
              color: colors.subTitleColor,
            ),
            // trailing: Icon(Icons.chevron_right, color: colors.subTitleColor),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const QuickRepliesScreen()),
            ),
          ),
          ListTile(
            leading: CustomNetworkImage(
              imageUrl: CustomIconUrl.labelicon,
              color: colors.darkBlue,
              defaultIcon: Icons.bolt_outlined,
              height: 35,
              width: 35,
            ),
            title: customText(
              title: 'Manage Labels',
              fontWeight: FontWeight.w600,
              color: colors.headingColor,
            ),
            subtitle: customText(
              title: 'Manage your labels',
              fontSize: 12,
              color: colors.subTitleColor,
            ),
            // trailing: Icon(Icons.chevron_right, color: colors.subTitleColor),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ManageLabelsScreen()),
            ),
          ),
        ],
      ),
    );
  }
}
