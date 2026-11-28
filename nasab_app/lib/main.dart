import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/api_client.dart';
import 'core/config.dart';
import 'core/token_store.dart';
import 'data/api/auth_api.dart';
import 'state/auth_store.dart';
import 'state/family_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();

  final tokens = SecureTokenStore();
  final api = ApiClient(
    dio: Dio(BaseOptions(
      baseUrl: AppConfig.apiBaseUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
    )),
    tokens: tokens,
  );
  final auth = AuthStore(AuthApi(api), tokens);
  api.onUnauthorized = auth.onUnauthorized;

  runApp(NasabApp(auth: auth, store: FamilyStore.load(prefs)));
  await auth.bootstrap();
}
