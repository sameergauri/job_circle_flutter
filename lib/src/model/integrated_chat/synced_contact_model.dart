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

/// A contact's latest work experience, as returned inside a `matches[]`
/// entry's `latestExperience` object.
class LatestExperience {
  final String? role;
  final String? companyName;

  const LatestExperience({this.role, this.companyName});

  factory LatestExperience.fromJson(Map<String, dynamic> json) =>
      LatestExperience(
        role: json['role']?.toString(),
        companyName: json['companyName']?.toString(),
      );

  Map<String, dynamic> toJson() => {'role': role, 'companyName': companyName};
}

/// A contact's latest education, as returned inside a `matches[]` entry's
/// `latestEducation` object.
class LatestEducation {
  final String? degreeSpc;
  final String? university;

  const LatestEducation({this.degreeSpc, this.university});

  factory LatestEducation.fromJson(Map<String, dynamic> json) =>
      LatestEducation(
        degreeSpc: json['degreeSpc']?.toString(),
        university: json['university']?.toString(),
      );

  Map<String, dynamic> toJson() => {
    'degreeSpc': degreeSpc,
    'university': university,
  };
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
  final String? profileHeadline;
  final LatestExperience? latestExperience;
  final LatestEducation? latestEducation;
  final String? city;
  final String? state;
  final int connectionCount;
  final int mutualConnectionCount;
  final String? gender;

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
    this.profileHeadline,
    this.latestExperience,
    this.latestEducation,
    this.city,
    this.state,
    this.connectionCount = 0,
    this.mutualConnectionCount = 0,
    this.gender,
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
      profileHeadline: json['profileHeadline']?.toString(),
      latestExperience: json['latestExperience'] is Map
          ? LatestExperience.fromJson(
              json['latestExperience'] as Map<String, dynamic>,
            )
          : null,
      latestEducation: json['latestEducation'] is Map
          ? LatestEducation.fromJson(
              json['latestEducation'] as Map<String, dynamic>,
            )
          : null,
      city: json['city']?.toString(),
      state: json['state']?.toString(),
      connectionCount: _asInt(json['connectionCount']) ?? 0,
      mutualConnectionCount: _asInt(json['mutualConnectionCount']) ?? 0,
      gender: json['gender']?.toString(),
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
      profileHeadline: json['profileHeadline']?.toString(),
      latestExperience: json['latestExperience'] is Map
          ? LatestExperience.fromJson(
              json['latestExperience'] as Map<String, dynamic>,
            )
          : null,
      latestEducation: json['latestEducation'] is Map
          ? LatestEducation.fromJson(
              json['latestEducation'] as Map<String, dynamic>,
            )
          : null,
      city: json['city']?.toString(),
      state: json['state']?.toString(),
      connectionCount: _asInt(json['connectionCount']) ?? 0,
      mutualConnectionCount: _asInt(json['mutualConnectionCount']) ?? 0,
      gender: json['gender']?.toString(),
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
    'profileHeadline': profileHeadline,
    'latestExperience': latestExperience?.toJson(),
    'latestEducation': latestEducation?.toJson(),
    'city': city,
    'state': state,
    'connectionCount': connectionCount,
    'mutualConnectionCount': mutualConnectionCount,
    'gender': gender,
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
      profileHeadline: profileHeadline,
      latestExperience: latestExperience,
      latestEducation: latestEducation,
      city: city,
      state: state,
      connectionCount: connectionCount,
      mutualConnectionCount: mutualConnectionCount,
      gender: gender,
    );
  }
}

int? _asInt(dynamic value) {
  if (value is int) return value;
  if (value == null) return null;
  return int.tryParse(value.toString());
}
