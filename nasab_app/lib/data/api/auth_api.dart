import '../../core/api_client.dart';
import '../../models/me.dart';

/// Where a sign-in code went: the registered phone, partly hidden.
typedef CodeSent = ({String maskedPhone, int expiresIn, int digits});

class AuthApi {
  AuthApi(this.api);
  final ApiClient api;

  /// Sends a code by WhatsApp to [phone], when an account is registered on it
  /// (owner, 2026-12-21).
  Future<CodeSent> requestCode(String phone) async {
    final j = (await api.post('/auth/code', data: {'phone': phone})).json;
    return (
      maskedPhone: j['masked_phone'] as String,
      expiresIn: j['expires_in'] as int,
      digits: j['digits'] as int? ?? 6,
    );
  }

  /// The code opens a session on this device: the new token and the profile.
  Future<(String, Me)> verify(String phone, String code, {String deviceName = 'nasab-app'}) async =>
      _session((await api.post('/auth/verify', data: {'phone': phone, 'code': code, 'device_name': deviceName})).json);

  /// By password: debug runs only, where the server still allows it.
  Future<(String, Me)> login(String phone, String password, {String deviceName = 'nasab-app'}) async =>
      _session((await api.post('/auth/login', data: {'phone': phone, 'password': password, 'device_name': deviceName})).json);

  static (String, Me) _session(Map<String, dynamic> j) =>
      (j['token'] as String, Me.fromJson((j['user'] as Map).cast<String, dynamic>()));

  Future<Me> me() async => Me.fromJson((await api.get('/me')).json);

  Future<void> logout() async => api.post('/auth/logout');
}
