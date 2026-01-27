import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../core/localization/app_strings.dart';
import '../core/localization/language_controller.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_text_styles.dart';
import '../services/driver_service.dart';
import '../utils/native_notification_settings.dart';
import '../widgets/custom_button.dart';
import '../widgets/BottomSheetContent.dart';
import 'captain_earnings_screen.dart';
import 'captain_profile_screen.dart';
import 'captain_ride_map_screen.dart';
import 'captain_trips_screen.dart';
import '../services/backend_api.dart';
import '../services/captain_ride_api.dart';
import '../services/notification_service.dart';

class CaptainHomeScreen extends StatefulWidget {
  const CaptainHomeScreen({super.key});

  @override
  State<CaptainHomeScreen> createState() => _CaptainHomeScreenState();
}

class _CaptainHomeScreenState extends State<CaptainHomeScreen>
    with WidgetsBindingObserver {
  // ======================
  // SERVICES
  // ======================
  final DriverService _driverService = DriverService();
  final CaptainRideApi _captainRideApi = CaptainRideApi(BackendApi());

  Timer? _openTimer;
  List<Map<String, dynamic>> _openRides = [];
  bool _loadingOpen = false;

  // ======================
  // STATE
  // ======================
  bool isOnline = false;

  // Bottom sheet height (used to lift button above it)
  double _sheetHeight = 140.0;

  String? _driverPhotoUrl;

  // Per-ride 20s visibility timers
  final Map<String, DateTime> _firstSeenAt = {};
  final Map<String, Timer> _expireTimers = {};

  void _startOpenPolling() {
    _openPollingTimer?.cancel();
    _fetchOpenRides();                     // fetch immediately
    _openPollingTimer =
        Timer.periodic(const Duration(seconds: 4), (_) async {
          if (!_online) return;
          await _fetchOpenRides();
        });
  }

  void _stopOpenPolling() {
    _openTimer?.cancel();
    _openTimer = null;
    setState(() => _openRides = []);
  }

  Future<void> _ensureNotificationsEnabled(BuildContext context) async {
    final granted =
    await NotificationService().debugRequestAndroidPermission();

    if (!mounted) return;

    if (!granted) {
      // 🔁 Auto redirect to settings
      await NativeNotificationSettings.open();
    }
  }

  Future<void> _fetchOpenRides() async {
    try {
      // call backend to get all REQUESTED rides
      final rides = await _captainRideApi.getOpenRides();

      // read any hidden (refused/expired) ride IDs from Firestore
      final hiddenSnap = await FirebaseFirestore.instance
          .collection('drivers')
          .doc(_uid!)
          .collection('rideVisibility')
          .get();
      final hiddenIds = hiddenSnap.docs.map((doc) => doc.id).toSet();

      // filter out hidden rides only
      setState(() {
        _openRides =
            rides.where((r) => !hiddenIds.contains(r['id'])).toList();
      });
    } catch (e) {
      debugPrint('Failed to fetch open rides: $e');
    }
  }


  Future<void> _loadDriverPhoto() async {
    final uid = FirebaseAuth.instance.currentUser!.uid;

    final snap = await FirebaseFirestore.instance
        .collection('drivers') // ✅ FIX
        .doc(uid)
        .get();

    if (!snap.exists || !mounted) return;

    final data = snap.data();
    final photo = data?['documents']?['profileImage'];

    if (photo is String && photo.isNotEmpty) {
      setState(() => _driverPhotoUrl = photo);
    }
  }


  Future<void> _debugTokenClaims() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        print("❌ No Firebase user logged in");
        return;
      }

      final res = await user.getIdTokenResult(true); // force refresh
      print("✅ CAPTAIN UID = ${user.uid}");
      print("✅ TOKEN CLAIMS = ${res.claims}");
    } catch (e) {
      print("❌ Token claims debug failed: $e");
    }
  }


  // ======================
  // LIFECYCLE
  // ======================
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 🔔 auto-check notifications on app start
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ensureNotificationsEnabled(context);
    });

    _debugTokenClaims(); // ✅ ADD THIS FIRST
    _loadOnlineState();
    _checkReconnect();
    _loadDriverPhoto(); // ✅ ADD THIS
  }

  Future<void> sendRideNotification() async {
    final granted =
    await NotificationService().debugRequestAndroidPermission();

    if (!granted) {
      await NativeNotificationSettings.open();
      return;
    }

    await NotificationService().show(
      'New Ride 🚕',
      'You have a new ride request',
      {'rideId': '123'},
    );
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _ensureNotificationsEnabled(context);
      _loadOnlineState();
    }
  }

  @override
  void dispose() {
    for (final t in _expireTimers.values) {
      t.cancel();
    }
    _expireTimers.clear();
    _openTimer?.cancel();
    _openTimer = null;

    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }





  // ======================
  // ONLINE STATE
  // ======================
  Future<void> _loadOnlineState() async {
    final online = await _driverService.getOnlineState();
    if (!mounted) return;

    setState(() => isOnline = online);

    // ✅ make polling follow the online state
    if (online) {
      _startOpenPolling();
    } else {
      _stopOpenPolling();
    }
  }


  // ======================
  // RECONNECT ACTIVE RIDE
  // ======================
  Future<void> _checkReconnect() async {
    try {
      final ride = await _captainRideApi.getActiveRide();
      if (!mounted) return;

      if (ride != null) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => CaptainRideMapScreen(rideId: ride['id'].toString()),
          ),
        );
      }
    } catch (e) {
      // ✅ Don't crash app if endpoint missing or role rejected
      print("⚠️ getActiveRide skipped: $e");
    }
  }



  Future<void> _refuseRide(String id) async {
    _expireTimers[id]?.cancel();
    _expireTimers.remove(id);
    final rideId = int.tryParse(id);
    if (rideId == null) return;
    await _captainRideApi.refuseRide(rideId);
  }

  // ======================
  // PER-CAPTAIN OFFER WINDOW (20s)
  // ======================
  void _startExpireTimerIfNeeded(String rideId, String uid) {
    if (_firstSeenAt.containsKey(rideId)) return;

    _firstSeenAt[rideId] = DateTime.now();

    _expireTimers[rideId] = Timer(const Duration(seconds: 20), () async {
      if (!mounted) return;

      // ✅ Hide only for this captain (do NOT expire globally)
      await FirebaseFirestore.instance
          .collection('drivers')
          .doc(uid)
          .collection('rideVisibility')
          .doc(rideId)
          .set({
        'state': 'expired',
        'at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    });
  }




  // ======================
  // ACCEPT RIDE
  // ======================
  Future<void> _acceptRide(int rideId) async {
    try {
      await _captainRideApi.acceptRide(rideId);

      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => CaptainRideMapScreen(rideId: rideId.toString()),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Accept failed: $e')),
      );
    }
  }

  @override
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.lightGray,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: Stack(
                children: [
                  // Map placeholder
                  Container(
                    color: AppColors.lightGray,
                    child: const Center(
                      child: Icon(
                        Icons.map,
                        size: 200,
                        color: AppColors.divider,
                      ),
                    ),
                  ),


                  // Online/Offline button lifted above bottom sheet
                  Center(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: _sheetHeight + 16),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          GoOnlineButton(
                            isOnline: isOnline,
                            onPressed: () async {
                              final newState = !isOnline;
                              await _driverService.setOnline(newState);
                              if (!mounted) return;

                              setState(() => isOnline = newState);

                              if (newState) {
                                _startOpenPolling();
                              } else {
                                _stopOpenPolling();
                              }
                            },
                          ),
                          const SizedBox(height: 16),
                          Text(
                            isOnline
                                ? AppStrings.readyForRides(context)
                                : AppStrings.goOnlineToStart(context),
                            style: AppTextStyles.bodyLarge.copyWith(
                              color: isOnline
                                  ? AppColors.success
                                  : AppColors.mediumGray,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Dynamic bottom sheet
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Builder(
                      builder: (context) {
                        final uid = FirebaseAuth.instance.currentUser!.uid;

                        final hideStream = FirebaseFirestore.instance
                            .collection('drivers')
                            .doc(uid)
                            .collection('rideVisibility')
                            .snapshots();

                        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                          stream: isOnline ? hideStream : null,
                          builder: (context, hideSnap) {
                            final hiddenIds = <String>{};

                            if (hideSnap.hasData) {
                              for (final d in hideSnap.data!.docs) {
                                final state = (d.data()['state'] ?? '') as String;
                                if (state == 'expired' || state == 'refused') {
                                  hiddenIds.add(d.id);
                                }
                              }
                            }

                            final visibleRides = _openRides.where((r) {
                              final id = (r['id'] ?? '').toString();
                              return id.isNotEmpty && !hiddenIds.contains(id);
                            }).toList();

                            for (final r in visibleRides) {
                              final id = (r['id'] ?? '').toString();
                              if (id.isNotEmpty) _startExpireTimerIfNeeded(id, uid);
                            }

                            final hasRides = isOnline && visibleRides.isNotEmpty;
                            final screenH = MediaQuery.of(context).size.height;

                            final targetHeight = !isOnline
                                ? 140.0
                                : hasRides
                                ? screenH * 0.42
                                : 190.0;

                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (!mounted) return;
                              if (_sheetHeight != targetHeight) {
                                setState(() => _sheetHeight = targetHeight);
                              }
                            });

                            return AnimatedContainer(
                              duration: const Duration(milliseconds: 250),
                              curve: Curves.easeOut,
                              height: targetHeight,
                              decoration: const BoxDecoration(
                                color: AppColors.white,
                                borderRadius:
                                BorderRadius.vertical(top: Radius.circular(24)),
                              ),
                              child: BottomSheetContent(
                                isOnline: isOnline,
                                rides: visibleRides,
                                onOpenEarnings: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => const CaptainEarningsScreen(),
                                    ),
                                  );
                                },
                                onAcceptRide: (String id) {
                                  final rideId = int.tryParse(id);
                                  if (rideId == null) return;
                                  _acceptRide(rideId);
                                },
                                onRefuseRide: _refuseRide,
                              ),
                            );
                          },
                        );
                      },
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
  // ======================
  // UI
  // ======================
  @override


  // ======================
  // HEADER
  // ======================
  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      color: AppColors.white,
      child: Row(
        children: [
          GestureDetector(
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const CaptainProfileScreen(),
                ),
              );
            },
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isOnline ? AppColors.success : AppColors.divider,
                  width: 2,
                ),
              ),
              child: CircleAvatar(
                backgroundColor: AppColors.lightGray,
                backgroundImage: _driverPhotoUrl != null
                    ? NetworkImage(_driverPhotoUrl!)
                    : null,
                child: _driverPhotoUrl == null
                    ? const Icon(Icons.person, color: AppColors.mediumGray)
                    : null,
              ),

            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppStrings.welcomeCaptain(context),
                  style: AppTextStyles.headline3,
                ),
                Text(
                  isOnline
                      ? AppStrings.readyForRides(context)
                      : AppStrings.goOnlineToStart(context),
                  style: AppTextStyles.caption,
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'earnings') {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const CaptainEarningsScreen(),
                  ),
                );
              } else if (value == 'trips') {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const CaptainTripsScreen(),
                  ),
                );
              } else if (value == 'language') {
                LanguageController.instance.toggleLanguage();
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'earnings',
                child: Text(AppStrings.earnings(context)),
              ),
              PopupMenuItem(
                value: 'trips',
                child: Text(AppStrings.trips(context)),
              ),
              PopupMenuItem(
                value: 'language',
                child: Row(
                  children: [
                    const Icon(Icons.language, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      LanguageController.instance.isArabic
                          ? 'English'
                          : 'العربية',
                    ),
                  ],
                ),
              ),
            ],
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.lightGray,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(Icons.settings_outlined),
            ),
          ),
        ],
      ),
    );
  }
}

