import 'package:job_circle/src/model/integrated_chat/chat_enums.dart';

/// Where a device contact stands with the backend, as returned by
/// `POST /api/v1/chat/contacts/sync`. [notRegistered] is never sent by the
/// backend — it's the local default for a device contact that didn't show
/// up in the sync response at all.
enum ContactRelationship {
  connected,
  requestSent,
  requestReceived,
  canRequest,
  notRegistered;

  static ContactRelationship fromApi(String? value) {
    switch ((value ?? '').toUpperCase()) {
      case 'CONNECTED':
        return ContactRelationship.connected;
      case 'REQUEST_SENT':
        return ContactRelationship.requestSent;
      case 'REQUEST_RECEIVED':
        return ContactRelationship.requestReceived;
      case 'CAN_REQUEST':
        return ContactRelationship.canRequest;
      case 'NOT_REGISTERED':
      default:
        return ContactRelationship.notRegistered;
    }
  }
}

extension ContactRelationshipApi on ContactRelationship {
  String get apiValue {
    switch (this) {
      case ContactRelationship.connected:
        return 'CONNECTED';
      case ContactRelationship.requestSent:
        return 'REQUEST_SENT';
      case ContactRelationship.requestReceived:
        return 'REQUEST_RECEIVED';
      case ContactRelationship.canRequest:
        return 'CAN_REQUEST';
      case ContactRelationship.notRegistered:
        return 'NOT_REGISTERED';
    }
  }
}

/// A device phonebook contact merged with its registration/relationship
/// status on the backend. One instance per (contact, phone number) pair —
/// a contact with two numbers yields two entries, matched independently.
class SyncedContact {
  /// The device's `Contact.id` (flutter_contacts) for this phonebook entry.
  /// For a contact that only ever came back from a sync `matches[]` entry
  /// (never read from the device directly) this falls back to the
  /// normalized phone so it still has a stable identity.
  final String deviceContactId;
  final String displayName;
  final String phone;
  final String normalizedPhone;
  final int? userId;
  final String? fullName;
  final String? profileImageUrl;
  final String? usertype;
  final String? role;
  final ContactRelationship relationship;
  final int? conversationId;
  final int? requestId;

  const SyncedContact({
    required this.deviceContactId,
    required this.displayName,
    required this.phone,
    required this.normalizedPhone,
    this.userId,
    this.fullName,
    this.profileImageUrl,
    this.usertype,
    this.role,
    this.relationship = ContactRelationship.notRegistered,
    this.conversationId,
    this.requestId,
  });

  /// The backend's matched name once registered, otherwise whatever the
  /// device's phonebook calls them.
  String get label =>
      (fullName != null && fullName!.isNotEmpty) ? fullName! : displayName;

  bool get isRegistered => userId != null;

  factory SyncedContact.fromDevice({
    required String deviceContactId,
    required String displayName,
    required String phone,
    required String normalizedPhone,
  }) => SyncedContact(
    deviceContactId: deviceContactId,
    displayName: displayName,
    phone: phone,
    normalizedPhone: normalizedPhone,
  );

  factory SyncedContact.fromMatchJson(
    Map<String, dynamic> json, {
    required String deviceContactId,
    required String displayName,
  }) {
    return SyncedContact(
      deviceContactId: deviceContactId,
      displayName: displayName,
      phone: json['phone']?.toString() ?? '',
      normalizedPhone: json['normalizedPhone']?.toString() ?? '',
      userId: _asInt(json['userId']),
      fullName: json['fullName']?.toString(),
      profileImageUrl: cleanNullableUrl(json['profileImageUrl']),
      usertype: json['usertype']?.toString(),
      role: json['role']?.toString(),
      relationship: ContactRelationship.fromApi(
        json['relationship']?.toString(),
      ),
      conversationId: _asInt(json['conversationId']),
      requestId: _asInt(json['requestId']),
    );
  }

  factory SyncedContact.fromCacheJson(Map<String, dynamic> json) {
    return SyncedContact(
      deviceContactId: json['deviceContactId']?.toString() ?? '',
      displayName: json['displayName']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      normalizedPhone: json['normalizedPhone']?.toString() ?? '',
      userId: _asInt(json['userId']),
      fullName: json['fullName']?.toString(),
      profileImageUrl: json['profileImageUrl']?.toString(),
      usertype: json['usertype']?.toString(),
      role: json['role']?.toString(),
      relationship: ContactRelationship.fromApi(
        json['relationship']?.toString(),
      ),
      conversationId: _asInt(json['conversationId']),
      requestId: _asInt(json['requestId']),
    );
  }

  Map<String, dynamic> toCacheJson() => {
    'deviceContactId': deviceContactId,
    'displayName': displayName,
    'phone': phone,
    'normalizedPhone': normalizedPhone,
    'userId': userId,
    'fullName': fullName,
    'profileImageUrl': profileImageUrl,
    'usertype': usertype,
    'role': role,
    'relationship': relationship.apiValue,
    'conversationId': conversationId,
    'requestId': requestId,
  };

  SyncedContact copyWith({
    String? displayName,
    String? fullName,
    String? profileImageUrl,
    String? usertype,
    String? role,
    ContactRelationship? relationship,
    int? conversationId,
    int? requestId,
    bool clearRequestId = false,
  }) {
    return SyncedContact(
      deviceContactId: deviceContactId,
      displayName: displayName ?? this.displayName,
      phone: phone,
      normalizedPhone: normalizedPhone,
      userId: userId,
      fullName: fullName ?? this.fullName,
      profileImageUrl: profileImageUrl ?? this.profileImageUrl,
      usertype: usertype ?? this.usertype,
      role: role ?? this.role,
      relationship: relationship ?? this.relationship,
      conversationId: conversationId ?? this.conversationId,
      requestId: clearRequestId ? null : (requestId ?? this.requestId),
    );
  }
}

int? _asInt(dynamic value) {
  if (value is int) return value;
  if (value == null) return null;
  return int.tryParse(value.toString());
}
