import 'dart:async';
import 'dart:convert';
import 'package:url_launcher/url_launcher.dart';
import '../core/ride/ride_status.dart';
import '../services/backend_api.dart';
import '../services/captain_ride_api.dart';
import '../core/localization/app_strings.dart';
import 'captain_end_trip_screen.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import '../utils/ride_state_guard.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_text_styles.dart';
import '../widgets/custom_button.dart';
import 'captain_home_screen.dart';

class CaptainRideMapScreen extends StatefulWidget {
  final String rideId;

  const CaptainRideMapScreen({super.key, required this.rideId} );

  @override
  State<CaptainRideMapScreen> createState() => _CaptainRideMapScreenState();
}

class _CaptainRideMapScreenState extends State<CaptainRideMapScreen> {
  GoogleMapController? _mapController;
  StreamSubscription<Position>? _locationSub;
  StreamSubscription<DocumentSnapshot>? _rideSub;
  Timer? _liveTimer;

  LatLng? _captainLatLng;
  LatLng? _pickupLatLng;
  LatLng? _dropoffLatLng;

  String? _pickupAddress;

  String? _distanceText;
  double? _distanceMeters;

  bool _isDrawingRoute = false;


  int? _etaMinutes;
  String? _etaText;

  final BackendApi _api = BackendApi();
  late final CaptainRideApi _rideApi = CaptainRideApi(_api);

  Set<Marker> _markers = {};
  Set<Polyline> _polylines = {};

  bool _routeDrawn = false;

  LatLng? _lastRouteOrigin;


  String _currentStatus = 'accepted';
  Map<String, dynamic>? _rideData;
  String? _currentRideId;

  static const String _googleApiKey = "AIzaSyC7NK0DvIa47HVqJdiy6sxymGeawr6it8Y";

  @override
  void initState() {
    super.initState();
    _resetState();
    _currentRideId = widget.rideId;
    _listenRide();
    _startLocationTracking();
    _startCaptainLive(); // ✅ write to captains_live/{uid}

  }

  void _resetState() {
    _markers = {};
    _polylines = {};
    _routeDrawn = false;
    _isDrawingRoute = false;
    _lastRouteOrigin = null;
    _pickupLatLng = null;
    _dropoffLatLng = null;
    _captainLatLng = null;
    _rideData = null;
    _currentStatus = '';
  }

  void _startCaptainLive() {
    _liveTimer?.cancel();
    _liveTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      try {
        // Get location using your existing location provider (Geolocator or Location plugin)
        final pos = await Geolocator.getCurrentPosition();

        final uid = FirebaseAuth.instance.currentUser?.uid;
        if (uid == null) return;

        await FirebaseFirestore.instance
            .collection('captains_live')
            .doc(uid)
            .set({
          'uid': uid,
          'rideId': widget.rideId,
          'lat': pos.latitude,
          'lng': pos.longitude,
          'heading': pos.heading,
          'speed': pos.speed,
          'online': true,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      } catch (_) {
        // ignore transient location/firestore errors
      }
    });
  }

  void _stopCaptainLive() {
    _liveTimer?.cancel();
    _liveTimer = null;
  }

  Future<bool> _onBackPressed() async {
    final confirm = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Cancel Ride'),
        content: const Text(
          'Leaving this screen will cancel the ride.\nAre you sure?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('No'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
            ),
            child: const Text('Yes, Cancel Ride'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _cancelRide();

      if (mounted) {
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const CaptainHomeScreen()),
              (route) => false,
        );
      }

      return true;
    }

    return false;
  }

  Future<void> _cancelRide() async {
    try {
      await _rideApi.cancelCaptain(widget.rideId);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ride canceled')),
      );

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const CaptainHomeScreen()),
            (route) => false,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cancel failed: $e')),
      );
    }
  }




  Future<void> _confirmCancelRide() async {
    final confirm = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(AppStrings.cancelRideTitle(context)),
        content: Text(
          AppStrings.cancelRideConfirmMessage(context),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(AppStrings.no(context)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.error,
            ),
            child: Text(AppStrings.yesCancel(context)),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _cancelRide();
    }
  }



  void _listenRide() {
    _rideSub = FirebaseFirestore.instance
        .collection('rides')
        .doc(widget.rideId)
        .snapshots()
        .listen((doc) {
      if (!doc.exists) return;

      // ✅ Read data first (fix your current code order)
      final data = doc.data()!;
      _rideData = data;

      // ✅ Normalize status using your helper
      final rawStatus = (data['status'] ?? '').toString();
      final st = rideStatusFromAny(rawStatus);

      // IMPORTANT: keep UI status always lowercase canonical
      // (RideStatus.name should be: requested/accepted/arrived/started/completed/canceled)
      _currentStatus = st.name;

      // ✅ Pickup address (support both pickupAddress and pickup.addr)
      _pickupAddress = (data['pickupAddress'] ??
          (data['pickup'] is Map ? (data['pickup']['addr'] ?? data['pickup']['address']) : null) ??
          '')
          .toString();

      // ✅ Client info (safe)
      final clientName = (data['clientName'] ?? 'Client').toString();
      final clientPhone = (data['clientPhone'] ?? '').toString();
      _rideData!['clientName'] = clientName;
      _rideData!['clientPhone'] = clientPhone;

      // -------------------------
      // 📍 Pickup (support BOTH shapes)
      // - pickupLat/pickupLng
      // - pickup: {lat,lng}
      // -------------------------
      final pickupMap = data['pickup'] is Map
          ? Map<String, dynamic>.from(data['pickup'] as Map)
          : null;

      final pickupLat = (data['pickupLat'] ??
          pickupMap?['lat'] ??
          0.0)
          .toDouble();

      final pickupLng = (data['pickupLng'] ??
          pickupMap?['lng'] ??
          0.0)
          .toDouble();

      if (pickupLat != 0.0 && pickupLng != 0.0) {
        final newPickup = LatLng(pickupLat, pickupLng);

        final changed = _pickupLatLng == null ||
            _pickupLatLng!.latitude != newPickup.latitude ||
            _pickupLatLng!.longitude != newPickup.longitude;

        if (changed) {
          _pickupLatLng = newPickup;

          // reset route when pickup changes
          _routeDrawn = false;
          _isDrawingRoute = false;
          _lastRouteOrigin = null;
          _polylines.clear();

          debugPrint('🔄 Pickup changed → route reset');
          debugPrint('📍 New pickup: $_pickupLatLng');

          _rebuildMarkers();

          if (_captainLatLng != null) {
            _drawRoute();
          }
        }
      }

      // -------------------------
      // 📍 Dropoff (support BOTH shapes)
      // - dropLat/dropLng or destinationLat/destinationLng
      // - drop: {lat,lng}
      // -------------------------
      final dropMap = data['drop'] is Map
          ? Map<String, dynamic>.from(data['drop'] as Map)
          : null;

      final dropLat = (data['dropLat'] ??
          data['destinationLat'] ??
          dropMap?['lat'] ??
          0.0)
          .toDouble();

      final dropLng = (data['dropLng'] ??
          data['destinationLng'] ??
          dropMap?['lng'] ??
          0.0)
          .toDouble();

      if (dropLat != 0.0 && dropLng != 0.0) {
        _dropoffLatLng = LatLng(dropLat, dropLng);
      }

      // 🛣 Draw route ONLY after needed points are ready
      if (!_routeDrawn && _captainLatLng != null) {
        // accepted/arrived => route to pickup
        if ((st == RideStatus.accepted || st == RideStatus.arrived) &&
            _pickupLatLng != null) {
          _drawRoute();
        }

        // started => route to dropoff
        if (st == RideStatus.started && _dropoffLatLng != null) {
          _drawRoute();
        }
      }

      debugPrint(
        '📍 PICKUP FROM FIRESTORE: lat=$pickupLat lng=$pickupLng address=$_pickupAddress',
      );

      // 🛑 Stop tracking & exit on end
      if (st == RideStatus.canceled || st == RideStatus.completed) {
        _locationSub?.cancel();
        _locationSub = null;

        if (mounted) {
          _showRideCompletedDialog();
        }
      }

      _rebuildMarkers();
      if (mounted) setState(() {});
    });
  }



  void _rebuildMarkers() {
    Set<Marker> newMarkers = {};
    final st = rideStatusFromAny(_currentStatus);

    if (_pickupLatLng != null && st != RideStatus.started) {
      newMarkers.add(
        Marker(
          markerId: const MarkerId('pickup'),
          position: _pickupLatLng!,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
          infoWindow: InfoWindow(
            title: AppStrings.pickup(context),
            snippet: _pickupAddress ?? '',
          ),

        ),
      );
    }

    if (_dropoffLatLng != null && st == RideStatus.started) {
      newMarkers.add(
        Marker(
          markerId: const MarkerId('dropoff'),
          position: _dropoffLatLng!,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
          infoWindow: InfoWindow(
            title: AppStrings.dropOff(context),
            snippet: '${_dropoffLatLng!.latitude.toStringAsFixed(4)}, ${_dropoffLatLng!.longitude.toStringAsFixed(4)}',
          ),
        ),
      );
    }

    if (_captainLatLng != null) {
      newMarkers.add(
        Marker(
          markerId: const MarkerId('captain'),
          position: _captainLatLng!,
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue),
          infoWindow: InfoWindow(title: AppStrings.you(context)),
        ),
      );
    }

    debugPrint('🟢 PICKUP MARKER SHOWN AT $_pickupLatLng');

    _markers = newMarkers;
  }

/*  Future<void> _loadClientInfo(String clientId) async {
    if (_clientLoaded) return;

    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(clientId)
        .get();

    if (!doc.exists) return;

    setState(() {
      _clientName = doc['name'];
      _clientPhone = doc['phone'];
      _clientLoaded = true;
    });
  }*/

  Future<void> _startLocationTracking() async {
    await Geolocator.requestPermission();

    _locationSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 20,
      ),
    ).listen((position) async {
      if (!mounted) return; // 🔥 MUST BE FIRST

      _captainLatLng = LatLng(position.latitude, position.longitude);

      final uid = FirebaseAuth.instance.currentUser!.uid;

      if (_mapController != null) {
        _mapController!.animateCamera(
          CameraUpdate.newLatLng(_captainLatLng!),
        );
      }

      if (_pickupLatLng != null && !_isDrawingRoute) {
        _routeDrawn = false;
        _drawRoute();
      }

      setState(() {});
    });


  }

  Future<void> _drawRoute() async {
    if (_isDrawingRoute) return;
    if (_captainLatLng == null) return;

    if (_currentStatus == 'accepted' && _pickupLatLng == null) return;
    if (_currentStatus == 'started' && _dropoffLatLng == null) return;


    if (_currentStatus == 'started') {
      if (_dropoffLatLng == null) return;
    } else {
      if (_pickupLatLng == null) return;
    }


    // Prevent redraw if origin didn't change meaningfully
    if (_lastRouteOrigin != null && _routeDrawn) {
      final distance = Geolocator.distanceBetween(
        _lastRouteOrigin!.latitude,
        _lastRouteOrigin!.longitude,
        _captainLatLng!.latitude,
        _captainLatLng!.longitude,
      );

      if (distance < 30) return;
    }



    debugPrint('🛣 ROUTE DESTINATION (PICKUP): $_pickupLatLng');



    _isDrawingRoute = true;
    _lastRouteOrigin = _captainLatLng;

    final LatLng destination =
    _currentStatus == 'started' ? _dropoffLatLng! : _pickupLatLng!;

    final uri = Uri.parse(
      "https://maps.googleapis.com/maps/api/directions/json"
          "?origin=${_captainLatLng!.latitude},${_captainLatLng!.longitude}"
          "&destination=${destination.latitude},${destination.longitude}"
          "&mode=driving"
          "&alternatives=false"
          "&key=$_googleApiKey",
    );

    debugPrint('ROUTE STATUS=$_currentStatus');
    debugPrint('FROM=$_captainLatLng');
    debugPrint('TO=$destination');


    try {
      final response = await http.get(uri);
      final Map<String, dynamic> data = json.decode(response.body);

      if (data['status'] != 'OK' ||
          data['routes'] == null ||
          data['routes'].isEmpty) {
        debugPrint('❌ Directions API error: ${data['status']}');
        return;
      }

      final String encoded =
      data['routes'][0]['overview_polyline']['points'];

      final List<LatLng> points = _decodePolyline(encoded);

      _polylines = {
        Polyline(
          polylineId: const PolylineId('route'),
          color: AppColors.mapRoute,
          width: 6,
          points: points,
        ),
      };

      _routeDrawn = true;
      setState(() {});
    } catch (e) {
      debugPrint('❌ Error drawing route: $e');
    } finally {
      _isDrawingRoute = false;
    }
  }

  Future<void> _openGoogleMapsNavigation(LatLng target) async {
    final lat = target.latitude;
    final lng = target.longitude;

    final uri = Uri.parse(
      'google.navigation:q=$lat,$lng&mode=d',
    );

    if (await canLaunchUrl(uri)) {
      await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
    } else {
      debugPrint('❌ Google Maps not available');
    }
  }


  Future<void> _navigateByStatus() async {
    if (_currentStatus == 'started') {
      if (_dropoffLatLng == null) return;
      await _openGoogleMapsNavigation(_dropoffLatLng!);
    } else {
      if (_pickupLatLng == null) return;
      await _openGoogleMapsNavigation(_pickupLatLng!);
    }
  }

  List<LatLng> _decodePolyline(String encoded) {
    List<LatLng> poly = [];
    int index = 0, lat = 0, lng = 0;

    while (index < encoded.length) {
      int b, shift = 0, result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lat += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      lng += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      poly.add(LatLng(lat / 1E5, lng / 1E5));
    }
    return poly;
  }

  Future<void> _updateStatus(String newStatus) async {
    // Map UI status (lowercase) to backend endpoints
    final rideId = int.tryParse(widget.rideId);
    if (rideId == null) return;

    final baseUrl = 'https://dosadriver-api-1056710019958.me-central1.run.app';

    final token = await FirebaseAuth.instance.currentUser!.getIdToken();

    String path;
    switch (newStatus) {
      case 'accepted':
        path = '/v1/rides/$rideId/accept';
        break;
      case 'arrived':
        path = '/v1/rides/$rideId/arrive';
        break;
      case 'started':
        path = '/v1/rides/$rideId/start';
        break;
      case 'completed':
        path = '/v1/rides/$rideId/complete';
        break;
      default:
        return;
    }


    final res = await http.post(
      Uri.parse('$baseUrl$path'),
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
      },
    );

    if (res.statusCode >= 400) {
      throw Exception('Status update failed: ${res.body}');
    }

    // Firestore mirror will update automatically from backend
    if (newStatus == 'started') {
      _routeDrawn = false;
      _polylines = {};
      _rebuildMarkers();
      _drawRoute();
    }
  }



  void _showRideCompletedDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            Icon(
              _currentStatus == 'completed' ? Icons.check_circle : Icons.cancel,
              color: _currentStatus == 'completed' ? AppColors.success : AppColors.error,
              size: 28,
            ),
            const SizedBox(width: 12),
            Text(
              _currentStatus == 'completed'
                  ? AppStrings.rideCompleted(context)
                  : AppStrings.rideCancelled(context),
            )
          ],
        ),
        content: Text(
          _currentStatus == 'completed'
              ? 'Great job! The ride has been completed successfully.'
              : 'This ride has been cancelled.',
        ),
        actions: [
          ElevatedButton(
            onPressed: () {
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const CaptainHomeScreen()),
                    (route) => false,
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child:  Text(AppStrings.backToHome(context)),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _locationSub?.cancel();
    _rideSub?.cancel();
    _mapController?.dispose();
    _stopCaptainLive();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_captainLatLng == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(color: AppColors.primary),
              const SizedBox(height: 16),
              Text(AppStrings.gettingLocation(context))
            ],
          ),
        ),
      );
    }

    return WillPopScope(
        onWillPop: _onBackPressed,
        child: Scaffold(
          body: Stack(
            children: [


              // ================= MAP =================
          GoogleMap(
            initialCameraPosition: CameraPosition(
              target: _captainLatLng!,
              zoom: 15,
            ),
            markers: _markers,
            polylines: _polylines,
            myLocationEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            onMapCreated: (c) {
              _mapController = c;
              _rebuildMarkers();
              setState(() {});
            },
          ),

          // ================= TOP STATUS BAR =================
          SafeArea(
            child: Container(
              margin: const EdgeInsets.all(16),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: _getStatusColor(),
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.black.withOpacity(0.2),
                    blurRadius: 10,
                  ),
                ],
              ),
              child: Row(
                children: [
                  Icon(_getStatusIcon(), color: AppColors.white, size: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _getStatusTitle(),
                          style: const TextStyle(
                            color: AppColors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          _etaText != null && _distanceText != null
                              ? 'ETA $_etaText • $_distanceText'
                              : _getStatusSubtitle(),
                          style: TextStyle(
                            color: AppColors.white.withOpacity(0.85),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SmallIconButton(
                    icon: Icons.navigation,
                    onTap: _navigateByStatus,
                    backgroundColor: AppColors.white.withOpacity(0.2),
                    iconColor: AppColors.white,
                  ),


                ],
              ),
            ),
          ),

          // ================= BOTTOM SHEET =================
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.black.withOpacity(0.1),
                    blurRadius: 20,
                    offset: const Offset(0, -5),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.divider,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 28,
                              backgroundColor: AppColors.lightGray,
                              child: const Icon(
                                Icons.person,
                                color: AppColors.mediumGray,
                                size: 32,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _rideData?['clientName']?.toString() ?? 'Client',
                                    style: AppTextStyles.headline3,
                                  ),
                                  Row(
                                    children: const [
                                      Icon(Icons.star, size: 16, color: AppColors.warning),
                                      SizedBox(width: 4),
                                      Text('4.8'),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            SmallIconButton(
                              icon: Icons.phone,
                              onTap: () {
                                final phone = _rideData?['clientPhone'];
                                if (phone != null && phone.toString().isNotEmpty) {
                                  launchUrl(Uri.parse('tel:$phone'));
                                }
                              },
                              backgroundColor: AppColors.successLight,
                              iconColor: AppColors.success,
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: AppColors.lightGray,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            children: [
                              _TripDetailRow(
                                icon: Icons.circle,
                                iconColor: AppColors.success,
                                label: 'Pickup',
                                value: _pickupAddress ?? 'Loading pickup address...',
                              ),
                              if (_dropoffLatLng != null) ...[
                                const Padding(
                                  padding: EdgeInsets.only(left: 6),
                                  child: Divider(height: 16),
                                ),
                                _TripDetailRow(
                                  icon: Icons.circle,
                                  iconColor: AppColors.primary,
                                  label: 'Drop-off',
                                  value:
                                  '${_dropoffLatLng!.latitude.toStringAsFixed(4)}, '
                                      '${_dropoffLatLng!.longitude.toStringAsFixed(4)}',
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        _buildActionButton(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ================= 🔥 MY LOCATION BUTTON (LAST) =================
          Positioned(
            right: 16,
            bottom: 350, // ABOVE bottom sheet
            child: FloatingActionButton(
              heroTag: 'my_location_btn',
              backgroundColor: Colors.white,
              elevation: 6,
              onPressed: () {
                if (_mapController != null && _captainLatLng != null) {
                  _mapController!.animateCamera(
                    CameraUpdate.newLatLngZoom(_captainLatLng!, 16),
                  );
                }
              },
              child: const Icon(
                Icons.my_location,
                color: AppColors.primary,
              ),
            ),
          ),
        ],
      ),
    ));

  }


  Widget _buildActionButton() {
    // ================= COMPLETE TRIP =================
    if (_currentStatus == 'started') {
      return ActionButton(
        text: AppStrings.completeTrip(context),
        icon: Icons.check_circle,
        backgroundColor: AppColors.primary,
        onPressed: () async {
          if (_rideData == null ||
              _pickupLatLng == null ||
              _dropoffLatLng == null ||
              _captainLatLng == null) {
            return;
          }

          final double fare =
          (_rideData!['price'] ?? 0.0).toDouble();

          await _updateStatus('completed');
          if (!mounted) return;

          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => CaptainEndTripScreen(rideId: widget.rideId),
            ),
          );


          if (!mounted) return;

          // 🔥 GO TO END TRIP SCREEN (NO rideData PARAM ANYMORE)
          Navigator.pushReplacement(
            context,
            MaterialPageRoute(
              builder: (_) => CaptainEndTripScreen(
                rideId: widget.rideId,
              ),
            ),
          );
        },
      );
    }

    if (_currentStatus == 'requested')
      return Column(
        children: [
          ActionButton(
            text: 'Accept Ride',
            icon: Icons.check,
            backgroundColor: AppColors.primary,
            onPressed: () async {
              await _updateStatus('accepted');
            },
          ),
          const SizedBox(height: 12),
          ActionButton(
            text: AppStrings.cancelRide(context),
            icon: Icons.close,
            backgroundColor: AppColors.error,
            onPressed: _confirmCancelRide,
          ),
        ],
      );

    // ================= ACCEPTED / ARRIVED =================
    return Column(
      children: [
        if (_currentStatus == 'accepted')
          ActionButton(
            text: AppStrings.arrived(context),
            icon: Icons.location_on,
            backgroundColor: AppColors.secondary,
            onPressed: () async {
              await _updateStatus('arrived');
            },
          ),

        if (_currentStatus == 'arrived')
          ActionButton(
            text: AppStrings.startTrip(context),
            icon: Icons.play_arrow,
            backgroundColor: AppColors.success,
            onPressed: () async {
              await _updateStatus('started');
            },
          ),

        const SizedBox(height: 12),

        // 🔴 CANCEL
        ActionButton(
          text: AppStrings.cancelRide(context),
          icon: Icons.close,
          backgroundColor: AppColors.error,
          onPressed: _confirmCancelRide,
        ),
      ],
    );
  }




  Color _getStatusColor() {
    switch (_currentStatus) {
      case 'accepted': return AppColors.secondary;
      case 'arrived': return AppColors.warning;
      case 'started': return AppColors.success;
      default: return AppColors.mediumGray;
    }
  }

  IconData _getStatusIcon() {
    switch (_currentStatus) {
      case 'accepted': return Icons.directions_car;
      case 'arrived': return Icons.location_on;
      case 'started': return Icons.navigation;
      default: return Icons.info;
    }
  }

  String _getStatusTitle() {
    switch (_currentStatus) {
      case 'accepted':
        return AppStrings.headingToPickup(context);
      case 'arrived':
        return AppStrings.waitingForClient(context);
      case 'started':
        return AppStrings.tripInProgress(context);
      default:
        return AppStrings.rideStatus(context);
    }
  }


  String _getStatusSubtitle() {
    switch (_currentStatus) {
      case 'accepted':
        return AppStrings.navigateToPickup(context);
      case 'arrived':
        return AppStrings.clientNotified(context);
      case 'started':
        return AppStrings.headingToDestination(context);
      default:
        return '';
    }
  }

}

class _TripDetailRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;

  const _TripDetailRow({required this.icon, required this.iconColor, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 12, color: iconColor),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppTextStyles.caption),
              Text(value, style: AppTextStyles.bodyMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ],
    );
  }
}
