import 'backend_api.dart';

class CaptainRideApi {
  final BackendApi _api;
  CaptainRideApi(this._api);

  Future<List<Map<String, dynamic>>> getOpenRides() async {
    final res = await _api.get('/v1/captain/rides/open');
    final list = (res['rides'] as List?) ?? [];
    return list.cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> acceptRide(int rideId) async {
    final res = await _api.post('/v1/rides/$rideId/accept');
    return (res['ride'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>?> getActiveRide() async {
    final res = await _api.get('/v1/captain/rides/active');
    final ride = res['ride'];
    return ride is Map<String, dynamic> ? ride : null;
  }

  Future<void> refuseRide(int rideId) async {
    await _api.post('/v1/rides/$rideId/refuse');
  }
  Future<void> expireRide(int rideId) async {
    await _api.post('/v1/rides/$rideId/expire');
  }

  Future<Map<String, dynamic>> arrive(int rideId) async {
    final res = await _api.post('/v1/rides/$rideId/arrive');
    return (res['ride'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> start(int rideId) async {
    final res = await _api.post('/v1/rides/$rideId/start');
    return (res['ride'] as Map<String, dynamic>?) ?? {};
  }

  Future<Map<String, dynamic>> complete(int rideId) async {
    final res = await _api.post('/v1/rides/$rideId/complete');
    return (res['ride'] as Map<String, dynamic>?) ?? {};
  }

  Future<void> cancelCaptain(String rideId) async {
    await _api.post('/v1/rides/$rideId/cancel/captain');
  }

}
