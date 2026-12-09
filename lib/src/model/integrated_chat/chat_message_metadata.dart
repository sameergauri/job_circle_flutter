/// `metadata` payload carried by a `LOCATION` message — parsed from /
/// serialized to exactly the shape `FLUTTER_LOCATION_CONTACT_CONTRACT`
/// declares. Never set on any other [MessageType].
class LocationMetadata {
  final double latitude;
  final double longitude;
  final String? placeName;
  final String? address;

  const LocationMetadata({
    required this.latitude,
    required this.longitude,
    this.placeName,
    this.address,
  });

  factory LocationMetadata.fromJson(Map<String, dynamic> json) {
    return LocationMetadata(
      latitude: (json['latitude'] as num?)?.toDouble() ?? 0,
      longitude: (json['longitude'] as num?)?.toDouble() ?? 0,
      placeName: json['placeName'],
      address: json['address'],
    );
  }

  Map<String, dynamic> toJson() => {
    'latitude': latitude,
    'longitude': longitude,
    if (placeName != null) 'placeName': placeName,
    if (address != null) 'address': address,
  };
}

/// `metadata` payload carried by a `CONTACT` message. [userId] is only ever
/// set when the shared person is also a known JobCircle user (resolved
/// client-side from the already-synced contacts list — the backend doesn't
/// require it).
class ContactMetadata {
  final String fullName;
  final String phone;
  final List<String> phones;
  final String? email;
  final String? organization;
  final int? userId;

  const ContactMetadata({
    required this.fullName,
    required this.phone,
    this.phones = const [],
    this.email,
    this.organization,
    this.userId,
  });

  factory ContactMetadata.fromJson(Map<String, dynamic> json) {
    final rawPhones = json['phones'];
    return ContactMetadata(
      fullName: json['fullName'] ?? '',
      phone: json['phone'] ?? '',
      phones: rawPhones is List
          ? rawPhones.map((p) => p.toString()).toList()
          : const [],
      email: json['email'],
      organization: json['organization'],
      userId: json['userId'],
    );
  }

  Map<String, dynamic> toJson() => {
    'fullName': fullName,
    'phone': phone,
    if (phones.isNotEmpty) 'phones': phones,
    if (email != null && email!.isNotEmpty) 'email': email,
    if (organization != null && organization!.isNotEmpty)
      'organization': organization,
    if (userId != null) 'userId': userId,
  };
}
