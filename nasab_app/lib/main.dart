import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/api_client.dart';
import 'core/config.dart';
import 'core/token_store.dart';
import 'data/api/auth_api.dart';
import 'data/media_store.dart';
import 'data/repositories/api_family_repository.dart';
import 'data/repositories/secure_snapshot_cache.dart';
import 'data/repositories/snapshot_cache.dart';
import 'data/shared_exports.dart';
import 'state/auth_store.dart';
import 'state/family_store.dart';
import 'state/ui_memory.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  UiMemory.init(await SharedPreferences.getInstance());

  // The tree comes from the Laravel API (cached on the device for offline
  // use); see CLAUDE.md. Release builds need --dart-define=API_BASE_URL=...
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
  final store = FamilyStore(
    repo: ApiFamilyRepository(api),
    cache: await SnapshotCache.platformDefault(),
    vault: SecureSnapshotCache(),
    media: await MediaStore.platformDefault(),
  );

  runApp(NasabApp(auth: auth, store: store));
  unawaited(deleteSharedExports());
  await auth.bootstrap();
}
