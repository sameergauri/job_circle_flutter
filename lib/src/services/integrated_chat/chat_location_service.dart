import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

/// One result row from [ChatLocationService.searchPlaces].
class LocationSearchResult {
  final double latitude;
  final double longitude;
  final String displayName;

  const LocationSearchResult({
    required this.latitude,
    required this.longitude,
    required this.displayName,
  });
}

/// What [ChatLocationService.reverseGeocode] resolves a coordinate pair to.
class ResolvedPlace {
  final String? placeName;
  final String? address;

  const ResolvedPlace({this.placeName, this.address});
}

/// Free, no-API-key place search/reverse-geocoding (OpenStreetMap's Nominatim)
/// plus device GPS access (`geolocator`) for the chat location picker. Pure
/// network/device I/O — no `ChangeNotifier`/UI/BuildContext;
/// [IntegratedChatProvider] is the only caller.
class ChatLocationService {
  /// Nominatim's usage policy requires a descriptive User-Agent identifying
  /// the application — not a browser-style UA, and never anything personal
  /// (e.g. a user's own email).
  static const _userAgent =
      'JobCircleFlutterApp/1.0 (com.job_circle_flutter)';

  static Future<List<LocationSearchResult>> searchPlaces(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];

    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'q': trimmed,
      'format': 'jsonv2',
      'limit': '15',
      // Restrict results to India only, so a local place/locality name
      // isn't buried under an identically-named result from elsewhere.
      'countrycodes': 'in',
    });

    try {
      final response = await http
          .get(uri, headers: {'User-Agent': _userAgent})
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return const [];
      final decoded = jsonDecode(response.body);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map(
            (e) => LocationSearchResult(
              latitude: double.tryParse(e['lat']?.toString() ?? '') ?? 0,
              longitude: double.tryParse(e['lon']?.toString() ?? '') ?? 0,
              displayName: e['display_name']?.toString() ?? '',
            ),
          )
          .where((r) => r.displayName.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<ResolvedPlace> reverseGeocode(
    double latitude,
    double longitude,
  ) async {
    final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
      'lat': '$latitude',
      'lon': '$longitude',
      'format': 'jsonv2',
      'addressdetails': '1',
    });

    try {
      final response = await http
          .get(uri, headers: {'User-Agent': _userAgent})
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return const ResolvedPlace();
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return const ResolvedPlace();
      final address = decoded['address'] is Map
          ? decoded['address'] as Map
          : const {};

      final placeName = (address['amenity'] ??
              address['building'] ??
              address['shop'] ??
              address['tourism'] ??
              address['leisure'] ??
              address['office'])
          ?.toString();

      final addressParts = <String?>[
            address['road'],
            address['neighbourhood'] ?? address['suburb'],
            address['city'] ?? address['town'] ?? address['village'],
            address['state'],
            address['postcode'],
          ]
          .whereType<String>()
          .where((s) => s.trim().isNotEmpty)
          .toList();
      final resolvedAddress = addressParts.isNotEmpty
          ? addressParts.join(', ')
          : decoded['display_name']?.toString();

      return ResolvedPlace(placeName: placeName, address: resolvedAddress);
    } catch (_) {
      return const ResolvedPlace();
    }
  }

  /// Device GPS. Requests permission itself; returns null (rather than
  /// throwing) if location services are off or permission is denied — the
  /// caller just shows a plain "couldn't get your location" message either
  /// way, there's nothing to distinguish on screen.
  static Future<Position?> getCurrentDeviceLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }
      return await Geolocator.getCurrentPosition();
    } catch (_) {
      return null;
    }
  }
}
