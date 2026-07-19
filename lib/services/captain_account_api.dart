import 'backend_api.dart';

/// Earning model (subscription vs commission), packages and debt.
class CaptainAccountApi {
  final BackendApi _api;
  CaptainAccountApi(this._api);

  /// Model, debt, active/pending package, and whether work is allowed.
  Future<Map<String, dynamic>> getAccount() async {
    return _api.get('/v1/captain/account');
  }

  /// Available packages and the debt ceiling, priced from the dashboard.
  Future<Map<String, dynamic>> getPlans() async {
    return _api.get('/v1/captain/plans');
  }

  Future<void> chooseModel(String earningModel) async {
    await _api.post('/v1/captain/earning-model', body: {'earningModel': earningModel});
  }

  /// Submits a transfer receipt for a package; an admin reviews it.
  Future<Map<String, dynamic>> requestSubscription({
    required String plan,
    required String proofUrl,
    required String paymentMethod,
  }) async {
    return _api.post('/v1/captain/subscription', body: {
      'plan': plan,
      'proofUrl': proofUrl,
      'paymentMethod': paymentMethod,
    });
  }
}
