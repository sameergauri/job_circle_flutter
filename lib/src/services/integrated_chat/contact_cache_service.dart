import 'dart:convert';
import 'dart:io';

import 'package:job_circle/src/model/integrated_chat/synced_contact_model.dart';
import 'package:path_provider/path_provider.dart';

/// What [ContactCacheService.read] hands back — the cached list plus when
/// it was last synced (null if there's no cache file yet).
class ContactCacheSnapshot {
  final List<SyncedContact> contacts;
  final DateTime? syncedAt;

  const ContactCacheSnapshot(this.contacts, this.syncedAt);
}

/// Per-signed-in-user local JSON cache of synced contacts, read instantly
/// when the New Chat screen opens so it's never blank behind a loader, and
/// phone-number normalization shared by every caller that needs to match a
/// device number against a backend one. Pure file I/O — no
/// ChangeNotifier/UI code.
class ContactCacheService {
  static const Duration staleAfter = Duration(minutes: 15);

  static Future<File> _fileFor(int userId) async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/integrated_chat_contacts_$userId.json');
  }

  static Future<ContactCacheSnapshot> read(int userId) async {
    try {
      final file = await _fileFor(userId);
      if (!await file.exists()) return const ContactCacheSnapshot([], null);
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) {
        return const ContactCacheSnapshot([], null);
      }
      final list = (decoded['contacts'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(SyncedContact.fromCacheJson)
          .toList();
      final syncedAt = DateTime.tryParse(
        decoded['syncedAt']?.toString() ?? '',
      );
      return ContactCacheSnapshot(list, syncedAt);
    } catch (_) {
      return const ContactCacheSnapshot([], null);
    }
  }

  static Future<void> write(
    int userId,
    List<SyncedContact> contacts,
    DateTime syncedAt,
  ) async {
    try {
      final file = await _fileFor(userId);
      await file.create(recursive: true);
      await file.writeAsString(
        jsonEncode({
          'syncedAt': syncedAt.toIso8601String(),
          'contacts': contacts.map((c) => c.toCacheJson()).toList(),
        }),
      );
    } catch (_) {
      // Non-critical — worst case the next open re-syncs from scratch.
    }
  }

  static bool isStale(DateTime? syncedAt) =>
      syncedAt == null || DateTime.now().difference(syncedAt) > staleAfter;

  /// Good enough to dedupe/match Indian mobile numbers: strips everything
  /// but digits, then keeps only the last 10 — so "+91 98765 43210",
  /// "09876543210" and "9876543210" all normalize to the same key, matching
  /// what the backend's own phone normalization would produce.
  static String normalizePhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.length > 10
        ? digits.substring(digits.length - 10)
        : digits;
  }
}
