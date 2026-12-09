import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:job_circle/src/constants/colors.dart';
import 'package:job_circle/src/model/integrated_chat/chat_message_metadata.dart';
import 'package:job_circle/src/provider/integrated_chat/integrated_chat_provider.dart';
import 'package:job_circle/src/services/integrated_chat/chat_location_service.dart';
import 'package:job_circle/src/widgets/text/custom_text.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

/// WhatsApp-style map location picker: the map pans under a fixed center
/// pin (simpler and more robust than a true draggable marker, and the
/// actual WhatsApp behavior), with a place search bar and a "use my
/// current location" button. Pops with a [LocationMetadata] on Share, or
/// null if the user backs out.
class LocationPickerScreen extends StatefulWidget {
  const LocationPickerScreen({super.key});

  @override
  State<LocationPickerScreen> createState() => _LocationPickerScreenState();
}

class _LocationPickerScreenState extends State<LocationPickerScreen> {
  static const _defaultCenter = LatLng(20.5937, 78.9629); // India, fallback
  static const _defaultZoom = 5.0;
  static const _pinZoom = 16.0;

  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();

  LatLng _center = _defaultCenter;
  String? _placeName;
  String? _address;
  bool _resolving = false;
  bool _locating = false;
  bool _searching = false;
  List<LocationSearchResult> _searchResults = [];
  Timer? _positionDebounce;
  Timer? _searchDebounce;

  @override
  void initState() {
    super.initState();
    _tryCenterOnCurrentLocation(silent: true);
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _positionDebounce?.cancel();
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _tryCenterOnCurrentLocation({bool silent = false}) async {
    if (!silent) setState(() => _locating = true);
    final position = await context
        .read<IntegratedChatProvider>()
        .getCurrentDeviceLocation();
    if (!mounted) return;
    if (position == null) {
      if (!silent) {
        setState(() => _locating = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't get your location")),
        );
      }
      return;
    }
    final point = LatLng(position.latitude, position.longitude);
    _mapController.move(point, _pinZoom);
    setState(() {
      _center = point;
      _locating = false;
    });
    _resolvePlace(point);
  }

  void _onPositionChanged(MapCamera camera, bool hasGesture) {
    _center = camera.center;
    if (!hasGesture) return;
    _positionDebounce?.cancel();
    _positionDebounce = Timer(const Duration(milliseconds: 700), () {
      _resolvePlace(_center);
    });
  }

  void _onSearchChanged() {
    final query = _searchController.text;
    _searchDebounce?.cancel();
    if (query.trim().isEmpty) {
      setState(() => _searchResults = []);
      return;
    }
    _searchDebounce = Timer(
      const Duration(milliseconds: 450),
      () => _runSearch(query),
    );
  }

  Future<void> _resolvePlace(LatLng point) async {
    setState(() => _resolving = true);
    final resolved = await context
        .read<IntegratedChatProvider>()
        .reverseGeocodeLocation(point.latitude, point.longitude);
    if (!mounted) return;
    setState(() {
      _placeName = resolved.placeName;
      _address = resolved.address;
      _resolving = false;
    });
  }

  Future<void> _runSearch(String query) async {
    if (query.trim().isEmpty) {
      setState(() => _searchResults = []);
      return;
    }
    setState(() => _searching = true);
    final results = await context.read<IntegratedChatProvider>().searchPlaces(
      query,
    );
    if (!mounted) return;
    setState(() {
      _searchResults = results;
      _searching = false;
    });
  }

  void _pickSearchResult(LocationSearchResult result) {
    final point = LatLng(result.latitude, result.longitude);
    _mapController.move(point, _pinZoom);
    final parts = result.displayName.split(',');
    setState(() {
      _center = point;
      _placeName = parts.first.trim();
      _address = result.displayName;
      _searchResults = [];
    });
    _searchController.clear();
    FocusScope.of(context).unfocus();
  }

  void _shareLocation() {
    Navigator.pop(
      context,
      LocationMetadata(
        latitude: _center.latitude,
        longitude: _center.longitude,
        placeName: _placeName,
        address: _address,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Scaffold(
      backgroundColor: colors.bgColor,
      appBar: AppBar(
        backgroundColor: colors.appbarColor,
        iconTheme: IconThemeData(color: colors.headingColor),
        titleSpacing: 0,
        title: TextField(
          controller: _searchController,
          style: TextStyle(color: colors.headingColor),
          decoration: InputDecoration(
            hintText: 'Search a place or address',
            hintStyle: TextStyle(color: colors.subTitleColor),
            border: InputBorder.none,
          ),
        ),
        actions: [
          if (_searching)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colors.headingColor,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: _center,
                      initialZoom: _defaultZoom,
                      onPositionChanged: _onPositionChanged,
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.job_circle_flutter',
                      ),
                    ],
                  ),
                  IgnorePointer(
                    child: Center(
                      child: Transform.translate(
                        offset: const Offset(0, -20),
                        child: const Icon(
                          Icons.location_pin,
                          size: 44,
                          color: Colors.redAccent,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: FloatingActionButton(
                      heroTag: 'chat-location-current',
                      mini: true,
                      backgroundColor: colors.bottomsheetbgColor,
                      onPressed: _locating
                          ? null
                          : () => _tryCenterOnCurrentLocation(),
                      child: _locating
                          ? SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colors.chatIconColor,
                              ),
                            )
                          : Icon(
                              Icons.my_location,
                              color: colors.chatIconColor,
                            ),
                    ),
                  ),
                  if (_searchResults.isNotEmpty)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      child: Container(
                        margin: const EdgeInsets.all(8),
                        constraints: const BoxConstraints(maxHeight: 260),
                        decoration: BoxDecoration(
                          color: colors.bottomsheetbgColor,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: _searchResults.length,
                          itemBuilder: (context, index) {
                            final result = _searchResults[index];
                            return ListTile(
                              leading: Icon(
                                Icons.place_outlined,
                                color: colors.chatIconColor,
                              ),
                              title: customText(
                                title: result.displayName,
                                color: colors.headingColor,
                                maxlines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => _pickSearchResult(result),
                            );
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.bottomsheetbgColor,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(18),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Icon(Icons.location_on, color: colors.chatIconColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _resolving
                            ? customText(
                                title: 'Finding address...',
                                color: colors.subTitleColor,
                              )
                            : customText(
                                title: _placeName ?? 'Pinned location',
                                color: colors.headingColor,
                                fontWeight: FontWeight.w600,
                                maxlines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                      ),
                    ],
                  ),
                  if (!_resolving && _address != null) ...[
                    const SizedBox(height: 4),
                    customText(
                      title: _address!,
                      color: colors.subTitleColor,
                      fontSize: 12,
                      maxlines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _shareLocation,
                      icon: const Icon(Icons.send, size: 18),
                      label: const Text('Share Location'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.selectedNavTabColor,
                        foregroundColor: colors.buttonTextColor,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        elevation: 0,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
