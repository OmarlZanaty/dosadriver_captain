import 'package:DosaDriver_captain/widgets/ride_request_card.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../core/localization/app_strings.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_text_styles.dart';

class BottomSheetContent extends StatelessWidget {
  final bool isOnline;

  /// filtered visible rides (already excluding hidden/refused/expired)
  /// Each item is backend ride map, must contain at least: { id, pickupAddr?, dropAddr?, pickup?, drop? }
  final List<Map<String, dynamic>> rides;

  final VoidCallback onOpenEarnings;
  final void Function(String rideId) onAcceptRide;
  final void Function(String rideId) onRefuseRide;

  const BottomSheetContent({
    super.key,
    required this.isOnline,
    required this.rides,
    required this.onOpenEarnings,
    required this.onAcceptRide,
    required this.onRefuseRide,
  });

  int _asInt(dynamic v, {int fallback = 0}) {
    if (v == null) return fallback;
    if (v is int) return v;
    if (v is double) return v.round();
    if (v is String) return int.tryParse(v) ?? fallback;
    return fallback;
  }

  double _asDouble(dynamic v, {double fallback = 0}) {
    if (v == null) return fallback;
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v) ?? fallback;
    return fallback;
  }

  String _pickupText(Map<String, dynamic> r) {
    // backend prisma: pickupAddr
    final a = r['pickupAddr'];
    if (a is String && a.trim().isNotEmpty) return a;

    // firestore mirror shape: pickup.addr
    final p = r['pickup'];
    if (p is Map && p['addr'] is String && (p['addr'] as String).trim().isNotEmpty) {
      return (p['addr'] as String);
    }

    // legacy alias
    final legacy = r['pickupAddress'];
    if (legacy is String && legacy.trim().isNotEmpty) return legacy;

    return 'Pickup';
  }

  String _dropText(Map<String, dynamic> r) {
    final a = r['dropAddr'];
    if (a is String && a.trim().isNotEmpty) return a;

    final d = r['drop'];
    if (d is Map && d['addr'] is String && (d['addr'] as String).trim().isNotEmpty) {
      return (d['addr'] as String);
    }

    final legacy = r['destinationAddress'];
    if (legacy is String && legacy.trim().isNotEmpty) return legacy;

    return 'Destination';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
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
          padding: const EdgeInsets.all(16),
          child: GestureDetector(
            onTap: onOpenEarnings,
            child: Container(
              height: 64,
              decoration: BoxDecoration(
                color: AppColors.lightGray,
                borderRadius: BorderRadius.circular(12),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.centerLeft,
              child: Text(
                AppStrings.earnings(context),
                style: AppTextStyles.bodyMedium,
              ),
            ),
          ),
        ),

        if (!isOnline)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              AppStrings.goOnlineToStart(context),
              style: AppTextStyles.bodyMedium,
            ),
          )
        else if (rides.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    "Searching for rides…",
                    style: AppTextStyles.bodyMedium,
                  ),
                ),
              ],
            ),
          )
        else
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: rides.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final ride = rides[index];
                final rideId = (ride['id'] ?? '').toString();

                return SizedBox(
                  width: 320,
                  child: RideRequestCard(
                    rideId: rideId,
                    // backend doesn't store these yet → default 0 (we fix later in Priority 3.1)
                    fare: _asDouble(ride['price']),
                    distance: _asDouble(ride['distanceKm']),
                    duration: _asInt(ride['duration'] ?? ride['durationMin']),
                    pickupAddress: _pickupText(ride),
                    destinationAddress: _dropText(ride),
                    onAccept: () => onAcceptRide(rideId),
                    onRefuse: () => onRefuseRide(rideId),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
