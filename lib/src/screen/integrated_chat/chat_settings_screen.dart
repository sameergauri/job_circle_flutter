import 'package:flutter/material.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/screen/integrated_chat/quick_replies_screen.dart';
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
          title: 'Settings',
          fontSize: 16,
          fontWeight: FontWeight.bold,
          color: colors.headingColor,
        ),
      ),
      body: ListView(
        children: [
          ListTile(
            leading: Icon(Icons.bolt_rounded, color: colors.chatAccentColor),
            title: customText(
              title: 'Quick Reply',
              fontWeight: FontWeight.w600,
              color: colors.headingColor,
            ),
            trailing: Icon(Icons.chevron_right, color: colors.subTitleColor),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const QuickRepliesScreen()),
            ),
          ),
        ],
      ),
    );
  }
}
