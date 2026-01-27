enum RideStatus {
  requested,
  accepted,
  arrived,
  started,
  completed,
  canceled,
  unknown,
}

RideStatus rideStatusFromAny(String? raw) {
  if (raw == null) return RideStatus.unknown;
  final v = raw.trim().toUpperCase();

  switch (v) {
    case 'REQUESTED':
    case 'requested':
      return RideStatus.requested;

    case 'ACCEPTED':
    case 'accepted':
      return RideStatus.accepted;

    case 'ARRIVED':
    case 'arrived':
      return RideStatus.arrived;

    case 'STARTED':
    case 'started':
      return RideStatus.started;

    case 'COMPLETED':
    case 'completed':
      return RideStatus.completed;

  // backend currently uses CANCELED (one L)
    case 'CANCELED':
    case 'canceled':
    // if old firestore used CANCELLED
    case 'CANCELLED':
    case 'cancelled':
      return RideStatus.canceled;

    default:
      return RideStatus.unknown;
  }
}

String rideStatusToApi(RideStatus s) {
  switch (s) {
    case RideStatus.requested:
      return 'REQUESTED';
    case RideStatus.accepted:
      return 'ACCEPTED';
    case RideStatus.arrived:
      return 'ARRIVED';
    case RideStatus.started:
      return 'STARTED';
    case RideStatus.completed:
      return 'COMPLETED';
    case RideStatus.canceled:
      return 'CANCELED'; // must match backend today
    case RideStatus.unknown:
      return 'UNKNOWN';
  }
}
