import 'dart:async';

import 'package:ezer_fresh/src/core/services/location_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:uuid/uuid.dart';

const _green = Color(0xFF2E7D32);
const _kampala = LatLng(0.3476, 32.5825);

/// A delivery spot, stored under the same keys in profiles and orders.
class DeliveryPlace {
  final String address;

  /// Directions such as a gate colour or a flat number.
  final String details;
  final double latitude;
  final double longitude;

  const DeliveryPlace({
    required this.address,
    required this.details,
    required this.latitude,
    required this.longitude,
  });

  /// Null unless [data] holds an address with a position on the map.
  static DeliveryPlace? fromMap(Map<String, dynamic>? data) {
    final address = LocationService.tidyAddress(
      (data?['address'] as String?) ?? '',
    );
    final latitude = data?['latitude'] as num?;
    final longitude = data?['longitude'] as num?;
    if (address.isEmpty || latitude == null || longitude == null) return null;
    return DeliveryPlace(
      address: address,
      details: (data?['apartmentSuite'] as String?)?.trim() ?? '',
      latitude: latitude.toDouble(),
      longitude: longitude.toDouble(),
    );
  }

  Map<String, dynamic> toMap() => {
    'address': address,
    'apartmentSuite': details,
    'latitude': latitude,
    'longitude': longitude,
  };
}

/// Opens the place chooser. Returns null when closed without choosing.
Future<DeliveryPlace?> pickDeliveryPlace(
  BuildContext context, {
  DeliveryPlace? current,
}) => showModalBottomSheet<DeliveryPlace>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  // Dragging has to move the map, not close the sheet.
  enableDrag: false,
  clipBehavior: Clip.antiAlias,
  backgroundColor: Colors.white,
  constraints: const BoxConstraints(maxWidth: 640),
  builder: (_) => LocationPicker(current: current),
);

/// Two small steps: find the place (current location, search or the map), then
/// check the pin and add directions for the rider.
class LocationPicker extends StatefulWidget {
  final DeliveryPlace? current;
  final LocationService? service;

  /// Off in widget tests, which have no Google map.
  final bool showMap;

  const LocationPicker({
    super.key,
    this.current,
    @visibleForTesting this.service,
    @visibleForTesting this.showMap = true,
  });

  @override
  State<LocationPicker> createState() => _LocationPickerState();
}

class _LocationPickerState extends State<LocationPicker> {
  late final _service = widget.service ?? LocationService();
  final _search = TextEditingController();
  late final _details = TextEditingController(text: widget.current?.details);

  // Google bills a search and the pick that ends it as one session.
  String _session = const Uuid().v4();
  Timer? _debounce;
  int _searchId = 0;
  List<PlaceSuggestion> _suggestions = const [];
  bool _searching = false;
  bool _locating = false;
  bool _opening = false;
  String? _message;

  // Set once a place is found, which shows the second step.
  LatLng? _point;
  String? _address;
  int _addressId = 0;
  LatLng? _mapCentre;

  bool get _busy => _locating || _opening;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _details.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _searchId++;
    final query = value.trim();
    setState(() {
      _message = null;
      _searching = query.length >= 2;
      if (query.length < 2) _suggestions = const [];
    });
    if (query.length >= 2) {
      _debounce = Timer(
        const Duration(milliseconds: 300),
        () => _runSearch(query),
      );
    }
  }

  Future<void> _runSearch(String query) async {
    final id = ++_searchId;
    List<PlaceSuggestion> found = const [];
    String? message;
    try {
      found = await _service.searchPlaces(
        query,
        sessionToken: _session,
        latitude: widget.current?.latitude ?? _kampala.latitude,
        longitude: widget.current?.longitude ?? _kampala.longitude,
      );
      if (found.isEmpty) {
        message = 'No place found. Try a nearby road, shop or school.';
      }
    } catch (error) {
      debugPrint('Place search failed: $error');
      message = 'Search is not working right now. Choose on the map instead.';
    }
    if (!mounted || id != _searchId) return;
    setState(() {
      _suggestions = found;
      _message = message;
      _searching = false;
    });
  }

  Future<void> _pickSuggestion(PlaceSuggestion suggestion) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _opening = true;
      _message = null;
    });
    PlaceDetails? place;
    try {
      place = await _service.getPlaceDetails(
        suggestion.placeId,
        sessionToken: _session,
      );
    } catch (error) {
      debugPrint('Place lookup failed: $error');
    }
    _session = const Uuid().v4();
    if (!mounted) return;
    setState(() {
      _opening = false;
      if (place == null) {
        _message = 'That place did not open. Try again or pick another one.';
      } else {
        // The name people searched for says more than Google's street address.
        _show(
          LatLng(place.latitude, place.longitude),
          LocationService.shortAddress(suggestion.description),
        );
      }
    });
  }

  Future<void> _useCurrentLocation() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _locating = true;
      _message = null;
    });
    try {
      final position = await _service.getCurrentLocation();
      if (!mounted) return;
      final point = LatLng(position.latitude, position.longitude);
      setState(() => _show(point, null));
      unawaited(_lookUpAddress(point));
    } catch (error) {
      debugPrint('Current location failed: $error');
      if (!mounted) return;
      setState(
        () => _message =
            'We could not find you. Allow location for this app, or search for a place.',
      );
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _chooseOnMap() {
    FocusScope.of(context).unfocus();
    final current = widget.current;
    if (current != null) {
      setState(
        () =>
            _show(LatLng(current.latitude, current.longitude), current.address),
      );
      return;
    }
    setState(() => _show(_kampala, null));
    unawaited(_lookUpAddress(_kampala));
  }

  void _show(LatLng point, String? address) {
    _addressId++;
    _point = point;
    _mapCentre = point;
    _address = address;
  }

  void _onMapSettled() {
    final centre = _mapCentre;
    final point = _point;
    if (centre == null || point == null) return;
    // About 10 metres. Keeps the chosen name when the map only adjusts itself.
    const tiny = 0.0001;
    if ((centre.latitude - point.latitude).abs() < tiny &&
        (centre.longitude - point.longitude).abs() < tiny) {
      return;
    }
    setState(() {
      _point = centre;
      _address = null;
    });
    unawaited(_lookUpAddress(centre));
  }

  Future<void> _lookUpAddress(LatLng point) async {
    final id = ++_addressId;
    final address = await _service.getAddressFromLatLng(
      point.latitude,
      point.longitude,
    );
    if (!mounted || id != _addressId) return;
    setState(() => _address = address);
  }

  void _confirm() {
    Navigator.of(context).pop(
      DeliveryPlace(
        address: _address!,
        details: _details.text.trim(),
        latitude: _point!.latitude,
        longitude: _point!.longitude,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final checking = _point != null;
    return PopScope(
      canPop: !checking,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _point = null);
      },
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.92,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: checking ? 'Back' : 'Close',
                      onPressed: checking
                          ? () => setState(() => _point = null)
                          : () => Navigator.of(context).pop(),
                      icon: Icon(checking ? Icons.arrow_back : Icons.close),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        checking ? 'Is this the right place?' : 'Deliver to',
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(child: checking ? _buildCheck() : _buildFind()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFind() {
    final typing = _search.text.trim().length >= 2;
    final current = widget.current;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            controller: _search,
            onChanged: _onSearchChanged,
            textInputAction: TextInputAction.search,
            style: const TextStyle(fontSize: 16),
            decoration: InputDecoration(
              hintText: 'Search a place, road or building',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _search.clear();
                        _onSearchChanged('');
                      },
                    ),
              filled: true,
              fillColor: const Color(0xFFF1F4F1),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        SizedBox(
          height: 3,
          child: _searching || _opening
              ? const LinearProgressIndicator(color: _green)
              : null,
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              if (_message case final message?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                  child: Text(message, style: const TextStyle(fontSize: 15)),
                ),
              if (typing) ...[
                for (final suggestion in _suggestions)
                  _PlaceRow(
                    icon: Icons.location_on_outlined,
                    title: suggestion.mainText,
                    subtitle: LocationService.shortAddress(
                      suggestion.secondaryText,
                    ),
                    onTap: _busy ? null : () => _pickSuggestion(suggestion),
                  ),
                if (_suggestions.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 8, 20, 8),
                    child: Text(
                      'Powered by Google',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                  ),
              ] else ...[
                _PlaceRow(
                  icon: Icons.my_location,
                  title: _locating
                      ? 'Finding you...'
                      : 'Use my current location',
                  loading: _locating,
                  highlight: true,
                  onTap: _busy ? null : _useCurrentLocation,
                ),
                if (current != null)
                  _PlaceRow(
                    icon: Icons.history,
                    title: current.address,
                    subtitle: current.details.isEmpty
                        ? 'Your saved address'
                        : current.details,
                    onTap: _busy
                        ? null
                        : () => Navigator.of(context).pop(current),
                  ),
              ],
              _PlaceRow(
                icon: Icons.map_outlined,
                title: 'Choose on the map',
                onTap: _busy ? null : _chooseOnMap,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCheck() {
    final address = _address;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Expanded(
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (widget.showMap)
                GoogleMap(
                  initialCameraPosition: CameraPosition(
                    target: _point!,
                    zoom: 17,
                  ),
                  onCameraMove: (position) => _mapCentre = position.target,
                  onCameraIdle: _onMapSettled,
                  mapToolbarEnabled: false,
                  myLocationButtonEnabled: false,
                  gestureRecognizers: {
                    Factory<OneSequenceGestureRecognizer>(
                      EagerGestureRecognizer.new,
                    ),
                  },
                ),
              // The pin stays put and the map moves under its tip.
              const IgnorePointer(
                child: Padding(
                  padding: EdgeInsets.only(bottom: 44),
                  child: Icon(Icons.location_on, size: 48, color: _green),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                address ?? 'Finding the address...',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              const Text(
                'Move the map if the pin is not on your gate.',
                style: TextStyle(color: Colors.black54),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _details,
                maxLength: 150,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  counterText: '',
                  labelText: 'Directions for the rider (optional)',
                  hintText: 'Blue gate, next to the pharmacy',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: address == null ? null : _confirm,
                style: FilledButton.styleFrom(
                  backgroundColor: _green,
                  minimumSize: const Size(0, 52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text(
                  'Deliver here',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PlaceRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool loading;
  final bool highlight;
  final VoidCallback? onTap;

  const _PlaceRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.loading = false,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      leading: CircleAvatar(
        backgroundColor: highlight ? _green : const Color(0xFFF1F4F1),
        child: loading
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Icon(
                icon,
                size: 20,
                color: highlight ? Colors.white : Colors.black87,
              ),
      ),
      title: Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: highlight ? _green : Colors.black87,
        ),
      ),
      subtitle: subtitle == null || subtitle!.isEmpty
          ? null
          : Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: onTap,
    );
  }
}
