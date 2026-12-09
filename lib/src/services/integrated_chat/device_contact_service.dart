import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:job_circle/src/model/integrated_chat/synced_contact_model.dart';
import 'package:job_circle/src/services/integrated_chat/contact_cache_service.dart';
import 'package:url_launcher/url_launcher.dart';

/// What [DeviceContactService.loadAll] found — kept distinct from a bare
/// empty list so the UI can tell "permission denied" apart from "granted,
/// but this device genuinely has zero contacts" instead of showing the
/// same "allow contacts access" message for both.
class ContactsLoadResult {
  final PermissionStatus permissionStatus;
  final List<SyncedContact> contacts;

  const ContactsLoadResult({
    required this.permissionStatus,
    required this.contacts,
  });

  bool get permissionGranted =>
      permissionStatus == PermissionStatus.granted ||
      permissionStatus == PermissionStatus.limited;
}

/// What [DeviceContactService.loadAllForSharing] found — same
/// permission-vs-empty distinction as [ContactsLoadResult], but carrying
/// full device [Contact] objects (name/phones/email/organization) for the
/// chat contact-share picker instead of [SyncedContact]s.
class ContactsPickResult {
  final PermissionStatus permissionStatus;
  final List<Contact> contacts;

  const ContactsPickResult({
    required this.permissionStatus,
    required this.contacts,
  });

  bool get permissionGranted =>
      permissionStatus == PermissionStatus.granted ||
      permissionStatus == PermissionStatus.limited;
}

/// Device phonebook access (`flutter_contacts`) and the SMS invite composer
/// (`url_launcher`). Pure device I/O — no `ChangeNotifier`/UI/BuildContext;
/// [IntegratedChatProvider] is the only caller.
class DeviceContactService {
  /// Requests full read/write contacts permission (add/edit need write, so
  /// every caller here — including plain reads — asks for the same level
  /// rather than juggling two permission states). Never throws: a
  /// `PlatformException` from the plugin (e.g. "no activity available",
  /// or a second request while one is already in flight) is treated as
  /// [PermissionStatus.denied] instead of bubbling up — left uncaught,
  /// that exception would otherwise be swallowed by the generic try/catch
  /// further up in [IntegratedChatProvider.refreshContacts] and look
  /// exactly like "0 contacts" to the UI, which is the bug this is fixing.
  static Future<PermissionStatus> requestPermission() async {
    try {
      return await FlutterContacts.permissions.request(
        PermissionType.readWrite,
      );
    } catch (_) {
      return PermissionStatus.denied;
    }
  }

  static bool _isGranted(PermissionStatus status) =>
      status == PermissionStatus.granted || status == PermissionStatus.limited;

  /// Kept for call sites that only need a yes/no (add/edit contact).
  static Future<bool> hasPermission() async =>
      _isGranted(await requestPermission());

  /// Opens the device's app-settings page — the only way out of
  /// [PermissionStatus.permanentlyDenied]/[PermissionStatus.restricted],
  /// where re-requesting shows no dialog at all.
  static Future<void> openSettings() =>
      FlutterContacts.permissions.openSettings();

  /// Every phone number across every device contact, deduplicated by
  /// normalized number. A contact with two numbers yields two entries —
  /// each is matched against the backend independently. Requests
  /// permission itself and reports the exact status back so the caller
  /// can distinguish "denied" from "granted, nothing on the device".
  static Future<ContactsLoadResult> loadAll() async {
    final status = await requestPermission();
    if (!_isGranted(status)) {
      return ContactsLoadResult(permissionStatus: status, contacts: const []);
    }

    try {
      final contacts = await FlutterContacts.getAll(
        properties: {ContactProperty.phone},
      );
      final seen = <String>{};
      final out = <SyncedContact>[];
      for (final contact in contacts) {
        final id = contact.id;
        if (id == null) continue;
        for (final phone in contact.phones) {
          final normalized = ContactCacheService.normalizePhone(phone.number);
          if (normalized.length < 10 || !seen.add(normalized)) continue;
          out.add(
            SyncedContact.fromDevice(
              deviceContactId: id,
              displayName: contact.displayName ?? '',
              phone: phone.number,
              normalizedPhone: normalized,
            ),
          );
        }
      }
      return ContactsLoadResult(permissionStatus: status, contacts: out);
    } catch (_) {
      return ContactsLoadResult(permissionStatus: status, contacts: const []);
    }
  }

  /// Returns the new contact's real device id on success (needed so a
  /// later Edit can find it again via [FlutterContacts.get]), or null if
  /// it couldn't be saved.
  static Future<String?> addContact({
    required String name,
    required String phone,
  }) async {
    if (!await hasPermission()) return null;
    try {
      final contact = Contact(
        name: Name(first: name),
        phones: [Phone(number: phone)],
      );
      return await FlutterContacts.create(contact);
    } catch (_) {
      return null;
    }
  }

  static Future<bool> editContact({
    required String deviceContactId,
    required String name,
    required String phone,
  }) async {
    if (!await hasPermission()) return false;
    try {
      // Must fetch with the same properties being changed first — update()
      // only touches properties that were actually fetched, and needs the
      // fetched metadata to know which existing phone entry to overwrite
      // rather than add a new one alongside it.
      final existing = await FlutterContacts.get(
        deviceContactId,
        properties: {ContactProperty.name, ContactProperty.phone},
      );
      if (existing == null) return false;
      final updatedName = (existing.name ?? const Name()).copyWith(
        first: name,
      );
      final updatedPhones = existing.phones.isEmpty
          ? [Phone(number: phone)]
          : [
              existing.phones.first.copyWith(number: phone),
              ...existing.phones.skip(1),
            ];
      await FlutterContacts.update(
        existing.copyWith(name: updatedName, phones: updatedPhones),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Every device contact with at least a name or a phone number, carrying
  /// phone/email/organization properties for the in-app contact-share
  /// picker. Distinct from [loadAll] (which only reads phones, and merges
  /// against the backend's sync response) — sharing a contact in chat needs
  /// the raw device [Contact], not a [SyncedContact].
  static Future<ContactsPickResult> loadAllForSharing() async {
    final status = await requestPermission();
    if (!_isGranted(status)) {
      return ContactsPickResult(permissionStatus: status, contacts: const []);
    }
    try {
      final contacts = await FlutterContacts.getAll(
        properties: {
          ContactProperty.name,
          ContactProperty.phone,
          ContactProperty.email,
          ContactProperty.organization,
        },
      );
      contacts.sort(
        (a, b) => (a.displayName ?? '').toLowerCase().compareTo(
          (b.displayName ?? '').toLowerCase(),
        ),
      );
      return ContactsPickResult(permissionStatus: status, contacts: contacts);
    } catch (_) {
      return ContactsPickResult(permissionStatus: status, contacts: const []);
    }
  }

  /// Saves a contact shared over chat into the device's phonebook. Returns
  /// false if permission was denied or the save failed for any other
  /// reason — the caller shows the same plain failure message either way.
  static Future<bool> saveSharedContact({
    required String fullName,
    required List<String> phones,
    String? email,
    String? organization,
  }) async {
    if (!await hasPermission()) return false;
    try {
      final contact = Contact(
        name: Name(first: fullName),
        phones: phones.map((p) => Phone(number: p)).toList(),
        emails: email != null && email.isNotEmpty
            ? [Email(address: email)]
            : const [],
        organizations: organization != null && organization.isNotEmpty
            ? [Organization(name: organization)]
            : const [],
      );
      await FlutterContacts.create(contact);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Opens the device's SMS composer pre-filled with an invite — never
  /// sends anything on its own; the user still has to review and tap send.
  static Future<bool> sendInviteSms(String phone) {
    final clean = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    const body =
        "Hey! I'm using Job Circle to connect with you and share job opportunities. "
        'Join me here: '
        'https://play.google.com/store/apps/details?id=com.job_circle_flutter';
    final uri = Uri(
      scheme: 'sms',
      path: clean,
      queryParameters: {'body': body},
    );
    return launchUrl(uri);
  }
}
