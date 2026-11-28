import 'package:flutter/foundation.dart';

/// Build-time configuration. Release builds must pass
/// `--dart-define=API_BASE_URL=https://api.example.com/api/v1`.
abstract final class AppConfig {
  static const _fromEnv = String.fromEnvironment('API_BASE_URL');

  static String get apiBaseUrl {
    if (_fromEnv.isNotEmpty) return _fromEnv;
    assert(!kReleaseMode, 'API_BASE_URL must be provided for release builds');
    // Local development: the Android emulator reaches the host via 10.0.2.2.
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000/api/v1';
    }
    return 'http://127.0.0.1:8000/api/v1';
  }
}
