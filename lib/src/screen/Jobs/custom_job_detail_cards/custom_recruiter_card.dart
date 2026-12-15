import 'package:flutter/material.dart';
import 'package:flutter_phone_direct_caller/flutter_phone_direct_caller.dart';
import 'package:job_circle/custom_icon_url.dart';
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/integrated_chat/connect_by_phone_model.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/screen/integrated_chat/chat_requests_screen.dart';
import 'package:job_circle/src/screen/integrated_chat/integrated_chat_detail_screen.dart';
import 'package:job_circle/src/services/integrated_chat/integrated_chat_api_service.dart'
    show ChatUserNotFoundException;
import 'package:job_circle/src/widgets/button/custom_call_sms_button.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

class RecruiterDetailsCard extends StatelessWidget {
  final String title;
  final String recruiterName;
  final String designation;
  final String location;
  final String email;
  final String profilepic;
  final int contactNumber;
  final String jobTitle;
  final int recruiterid;

  const RecruiterDetailsCard({
    super.key,
    required this.title,
    required this.recruiterName,
    required this.designation,
    required this.location,
    required this.contactNumber,
    required this.email,
    required this.profilepic,
    required this.jobTitle,
    required this.recruiterid,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          customText(title: title, fontSize: 14, fontWeight: FontWeight.w700),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: colors.recruiterCardBgColor,
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: colors.shadowColor!,
                  blurRadius: 8,
                  spreadRadius: 4,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    radius: 30,
                    backgroundColor: Constants.white,
                    child: CircleAvatar(
                      radius: 28,
                      backgroundColor: Constants.lightdull,
                      backgroundImage: profilepic != " "
                          ? NetworkImage(
                              "${GlobalConstants.Image_url}$profilepic",
                            )
                          : const NetworkImage(CustomIconUrl.usericon)
                                as ImageProvider,
                    ),
                  ),
                  title: Row(
                    children: [
                      customText(
                        title: recruiterName,
                        fontWeight: FontWeight.w700,
                        color: colors.headingColor,
                      ),
                      const SizedBox(width: 5),
                      const Icon(
                        Icons.verified,
                        color: Constants.darkBlue,
                        size: 14,
                      ),
                    ],
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      customText(
                        title: designation,
                        color: colors.jobdetailGreyColor,
                      ),
                      if (location.isNotEmpty && location != "null")
                        customText(
                          title: location,
                          color: colors.jobdetailGreyColor,
                        ),
                    ],
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    CustomcallsmsButton(
                      color: colors.mailCallIconColor!,
                      imageUrl:
                          "https://cdn-icons-png.flaticon.com/128/16866/16866136.png",
                      label: "Email",
                      onTap: () async {
                        final whatsappUrl = "mailto:$email";
                        await launchUrl(Uri.parse(whatsappUrl));
                      },
                    ),
                    const SizedBox(width: 15),
                    CustomcallsmsButton(
                      color: colors.mailCallIconColor!,
                      imageUrl:
                          "https://cdn-icons-png.flaticon.com/128/9821/9821767.png",
                      label: "Call",
                      onTap: () => _handleCallPermission(context),
                    ),
                    const SizedBox(width: 15),
                    CustomcallsmsButton(
                      color: colors.chatIconColor!,
                      imageUrl:
                          "https://cdn-icons-png.flaticon.com/128/9821/9821763.png",
                      label: "Chat",
                      onTap: () => _handleChatByPhone(context),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Tapping "Chat" — connects to this recruiter purely by phone number
  /// via `POST /api/v1/chat/connect-by-phone`, then routes to whichever
  /// outcome the backend reports (already connected, request just sent /
  /// already pending, or the recruiter already sent a request of their
  /// own) with a polished dialog for each.
  Future<void> _handleChatByPhone(BuildContext context) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    ConnectByPhoneResponse? response;
    Object? error;
    try {
      response = await context.read<IntegratedChatProvider>().connectByPhone(
        phone: contactNumber.toString(),
      );
    } catch (e) {
      error = e;
    }

    if (!context.mounted) return;
    Navigator.pop(context);

    if (error != null) {
      _showConnectErrorDialog(context, error);
      return;
    }

    switch (response!.action) {
      case ConnectByPhoneAction.openChat:
        _openChatDetail(
          context,
          conversationId:
              response.conversationId ?? response.conversation?.id ?? 0,
          targetUserId: response.targetUserId,
          targetName: response.targetName ?? recruiterName,
          targetAvatar: _resolvedAvatarUrl(response.targetProfileImageUrl),
        );
        break;
      case ConnectByPhoneAction.requestSent:
        _showRequestSentDialog(context, response);
        break;
      case ConnectByPhoneAction.requestReceived:
        _showRequestReceivedDialog(context, response);
        break;
    }
  }

  /// Prefers the backend's own [targetProfileImageUrl]; falls back to this
  /// job's already-known recruiter photo (same resolution the leading
  /// avatar above already uses) so the dialog never shows a blank image
  /// just because the backend happened to omit one.
  String? _resolvedAvatarUrl(String? targetProfileImageUrl) {
    if (targetProfileImageUrl != null && targetProfileImageUrl.isNotEmpty) {
      return targetProfileImageUrl;
    }
    return profilepic != " " ? "${GlobalConstants.Image_url}$profilepic" : null;
  }

  void _openChatDetail(
    BuildContext context, {
    required int conversationId,
    required int targetUserId,
    required String targetName,
    String? targetAvatar,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => IntegratedChatDetailScreen(
          conversationId: conversationId,
          title: targetName,
          avatarUrl: targetAvatar,
          receiverId: targetUserId,
        ),
      ),
    );
  }

  Widget _dialogAvatar(String? avatarUrl) {
    return CircleAvatar(
      radius: 32,
      backgroundColor: Constants.lightdull,
      backgroundImage:
          (avatarUrl != null && avatarUrl.isNotEmpty && avatarUrl != "null")
          ? NetworkImage(GlobalConstants.Image_url + avatarUrl)
          : const NetworkImage(CustomIconUrl.usericon) as ImageProvider,
    );
  }

  /// 404 `CHAT_USER_NOT_FOUND` gets its own clean Hindi message; every
  /// other failure (400 validation, network, etc.) shows the backend's own
  /// message as-is. Either way, only a single Cancel action.
  void _showConnectErrorDialog(BuildContext context, Object error) {
    final colors = context.appColors;
    final isNotFound = error is ChatUserNotFoundException;
    final message = error.toString().replaceFirst('Exception: ', '');
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.bottomsheetbgColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: (isNotFound ? Colors.blueGrey : Colors.redAccent)
                    .withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                isNotFound ? Icons.info_outline : Icons.error_outline,
                color: isNotFound ? Colors.blueGrey : Colors.redAccent,
                size: 28,
              ),
            ),
            const SizedBox(height: 16),
            customText(
              title: message,
              textAlign: TextAlign.center,
              color: colors.headingColor,
              fontWeight: FontWeight.w600,
            ),
          ],
        ),
        actionsAlignment: MainAxisAlignment.end,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: customText(title: 'Cancel', color: colors.subTitleColor),
          ),
        ],
      ),
    );
  }

  /// Covers both `alreadyPending == false` (just sent) and `== true`
  /// (already pending) — same layout, different title/body text — with a
  /// primary action that opens [ChatRequestsScreen]'s Sent tab directly.
  void _showRequestSentDialog(
    BuildContext context,
    ConnectByPhoneResponse response,
  ) {
    final colors = context.appColors;
    final alreadyPending = response.alreadyPending;
    final name = response.targetName ?? recruiterName;
    final avatarUrl = _resolvedAvatarUrl(response.targetProfileImageUrl);
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.bottomsheetbgColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _dialogAvatar(avatarUrl),
            const SizedBox(height: 14),
            customText(
              title: alreadyPending
                  ? 'Request Already Sent'
                  : 'Chat Request Sent',
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: colors.headingColor,
            ),
            const SizedBox(height: 8),
            customText(
              title: alreadyPending
                  ? '$name already has a pending chat request from you.'
                  : 'Your chat request has been sent to $name. You\'ll be notified once they accept.',
              textAlign: TextAlign.center,
              color: colors.subTitleColor,
            ),
          ],
        ),
        actionsAlignment: MainAxisAlignment.end,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: customText(title: 'Cancel', color: colors.subTitleColor),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const ChatRequestsScreen(initialTabIndex: 1),
                ),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Constants.darkBlue,
              foregroundColor: Colors.white,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              textStyle: const TextStyle(fontSize: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: const Text('View Request'),
          ),
        ],
      ),
    );
  }

  /// This recruiter already sent the signed-in user a request —
  /// Accept/Decline reuse the exact same
  /// `POST /requests/{id}/respond` flow as [ChatRequestsScreen]'s own
  /// Received tab.
  void _showRequestReceivedDialog(
    BuildContext context,
    ConnectByPhoneResponse response,
  ) {
    final colors = context.appColors;
    final requestId = response.requestId;
    final name = response.targetName ?? recruiterName;
    final avatarUrl = _resolvedAvatarUrl(response.targetProfileImageUrl);

    showDialog(
      context: context,
      builder: (dialogContext) {
        var busy = false;
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            Future<void> respond(bool accept) async {
              if (requestId == null || busy) return;
              setDialogState(() => busy = true);
              try {
                final result = await context
                    .read<IntegratedChatProvider>()
                    .respondToRequest(requestId: requestId, accept: accept);
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                if (accept && context.mounted) {
                  _openChatDetail(
                    context,
                    conversationId:
                        result.conversationId ?? result.conversation?.id ?? 0,
                    targetUserId: response.targetUserId,
                    targetName: name,
                    targetAvatar: avatarUrl,
                  );
                }
              } catch (e) {
                setDialogState(() => busy = false);
                if (dialogContext.mounted) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(content: Text('Could not respond: $e')),
                  );
                }
              }
            }

            return AlertDialog(
              backgroundColor: colors.bottomsheetbgColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _dialogAvatar(avatarUrl),
                  const SizedBox(height: 14),
                  customText(
                    title: name,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: colors.headingColor,
                  ),
                  const SizedBox(height: 8),
                  customText(
                    title: 'This user already sent you a chat request',
                    textAlign: TextAlign.center,
                    color: colors.subTitleColor,
                  ),
                ],
              ),
              actionsAlignment: MainAxisAlignment.end,
              actions: busy
                  ? [
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    ]
                  : [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: customText(
                          title: 'Cancel',
                          color: colors.subTitleColor,
                        ),
                      ),
                      TextButton(
                        onPressed: () => respond(false),
                        child: customText(
                          title: 'Decline',
                          color: Colors.redAccent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      ElevatedButton(
                        onPressed: () => respond(true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Constants.darkBlue,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text('Accept'),
                      ),
                    ],
            );
          },
        );
      },
    );
  }

  Future<void> _handleCallPermission(BuildContext context) async {
    final status = await Permission.phone.status;

    if (status.isGranted) {
      await FlutterPhoneDirectCaller.callNumber(contactNumber.toString());
      return;
    }

    if (status.isPermanentlyDenied) {
      // System dialog won't appear — show our dialog with settings option
      if (context.mounted) _showCallPermissionDialog(context);
      return;
    }

    // Status is denied/undetermined — show system dialog only, never our custom dialog here
    final result = await Permission.phone.request();
    if (!context.mounted) return;

    if (result.isGranted) {
      await FlutterPhoneDirectCaller.callNumber(contactNumber.toString());
    }
    // Any denial from system dialog → do nothing; next tap will show our custom dialog
  }

  void _showCallPermissionDialog(BuildContext context) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          elevation: 0,
          backgroundColor: Colors.transparent,
          child: Container(
            decoration: BoxDecoration(
              color: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xFF1E1E2E)
                  : Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.15),
                  blurRadius: 30,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: Constants.darkBlue.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.phone_rounded,
                      color: Constants.darkBlue,
                      size: 36,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    "Phone Permission Required",
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).brightness == Brightness.dark
                          ? Colors.white
                          : const Color(0xFF1A1A2E),
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Constants.darkBlue.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Constants.darkBlue.withValues(alpha: 0.15),
                        width: 1,
                      ),
                    ),
                    child: Text(
                      "Phone permission has been permanently denied. Please enable it from app settings to make direct calls.",
                      style: TextStyle(
                        fontSize: 14,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.white70
                            : Colors.grey.shade700,
                        height: 1.6,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.grey.shade600,
                            side: BorderSide(
                              color: Colors.grey.shade300,
                              width: 1.5,
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            "Cancel",
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () async {
                            Navigator.of(ctx).pop();
                            await openAppSettings();
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Constants.darkBlue,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            "Open Settings",
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
