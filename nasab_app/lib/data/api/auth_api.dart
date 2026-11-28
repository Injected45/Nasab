import '../../core/api_client.dart';
import '../../models/me.dart';

class AuthApi {
  AuthApi(this.api);
  final ApiClient api;

  /// Returns the new token and the profile.
  Future<(String, Me)> login(String phone, String password, {String deviceName = 'nasab-app'}) async {
    final res = await api.post('/auth/login', data: {'phone': phone, 'password': password, 'device_name': deviceName});
    return (res.json['token'] as String, Me.fromJson((res.json['user'] as Map).cast<String, dynamic>()));
  }

  Future<Me> me() async => Me.fromJson((await api.get('/me')).json);

  Future<void> logout() async => api.post('/auth/logout');

  Future<void> changePassword(String current, String next) async => api.put('/me/password', data: {
        'current_password': current,
        'password': next,
        'password_confirmation': next,
      });
}
