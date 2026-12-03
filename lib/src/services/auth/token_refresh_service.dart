import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:job_circle/global.dart';
import 'package:job_circle/src/constants/enum.dart';
import 'package:job_circle/src/screen/login_and_signup/login/login.dart';
import 'package:job_circle/src/services/navigation/navigation_services.dart';
import 'package:job_circle/src/utils/shared_preference/shared_preference.dart';

/// Silent access-token refresh, shared by every caller that hits a 401
/// (integrated chat REST + its STOMP socket today). Single-flight: if
/// several requests 401 at the same moment, only one of them actually calls
/// the refresh endpoint — the rest await that same result and retry with
/// whatever token it produced.
///
/// Only forces logout when the refresh itself is rejected (no refresh
/// token on device, or the backend 401/403s it as expired/revoked) — never
/// just because an access token expired.
class TokenRefreshService {
  static Future<bool>? _inFlight;
  static bool _loggedOut = false;

  static Future<bool> refreshAccessToken() {
    return _inFlight ??= _doRefresh().whenComplete(() => _inFlight = null);
  }

  static Future<bool> _doRefresh() async {
    final refreshToken = SharedPrefsHelper.getString(
      ESharedPreferences.refresh_token,
    );
    if (refreshToken.isEmpty) {
      await _forceLogout();
      return false;
    }

    try {
      final response = await http
          .post(
            Uri.parse(GlobalConstants.authRefreshUrl),
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({'refreshToken': refreshToken}),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 401 || response.statusCode == 403) {
        await _forceLogout();
        return false;
      }
      if (response.statusCode != 200) return false;

      final decoded = jsonDecode(response.body);
      final data = decoded is Map<String, dynamic>
          ? (decoded['resultData'] ?? decoded)
          : null;
      if (decoded is Map<String, dynamic> &&
          decoded['resultKey'] != null &&
          decoded['resultKey'] != 'SUCCESS') {
        await _forceLogout();
        return false;
      }
      if (data is! Map<String, dynamic>) return false;

      final newAccessToken = data['accessToken'] ?? data['token'];
      if (newAccessToken == null || newAccessToken.toString().isEmpty) {
        return false;
      }
      await SharedPrefsHelper.setPreference(
        ESharedPreferences.user_token,
        newAccessToken.toString(),
      );

      final newRefreshToken = data['refreshToken'];
      if (newRefreshToken != null && newRefreshToken.toString().isNotEmpty) {
        await SharedPrefsHelper.setPreference(
          ESharedPreferences.refresh_token,
          newRefreshToken.toString(),
        );
      }
      _loggedOut = false;
      return true;
    } catch (_) {
      // Network/timeout failure refreshing — leave the session as-is so a
      // flaky connection doesn't force a logout; the caller just fails this
      // one request and can retry later.
      return false;
    }
  }

  static Future<void> _forceLogout() async {
    if (_loggedOut) return;
    _loggedOut = true;
    await SharedPrefsHelper.clearAllPreferences();
    NavigationService.pushAndRemoveUntil(const LoginPage());
  }
}
