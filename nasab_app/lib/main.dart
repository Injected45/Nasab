import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import 'app.dart';
import 'core/api_client.dart';
import 'core/config.dart';
import 'core/token_store.dart';
import 'data/api/auth_api.dart';
import 'data/repositories/api_family_repository.dart';
import 'data/repositories/snapshot_cache.dart';
import 'state/auth_store.dart';
import 'state/family_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final tokens = SecureTokenStore();
  final api = ApiClient(
    dio: Dio(BaseOptions(
      baseUrl: AppConfig.apiBaseUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 60),
    )),
    tokens: tokens,
  );
  final auth = AuthStore(AuthApi(api), tokens);
  api.onUnauthorized = auth.onUnauthorized;
  final store = FamilyStore(repo: ApiFamilyRepository(api), cache: await SnapshotCache.platformDefault());

  runApp(NasabApp(auth: auth, store: store));
  await auth.bootstrap();
}
