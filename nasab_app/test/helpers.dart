import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/app.dart';
import 'package:nasab_app/data/repositories/snapshot_cache.dart';
import 'package:nasab_app/state/family_store.dart';
import 'package:nasab_app/theme/app_theme.dart';

import 'fakes/fake_auth_api.dart';
import 'fakes/fake_family_repository.dart';

/// Pumps the whole app signed in as [role] on top of [repo].
Future<FamilyStore> pumpApp(
  WidgetTester tester, {
  String role = 'super_admin',
  FakeFamilyRepository? repo,
  Size size = const Size(430, 900),
}) async {
  AppTheme.useGoogleFonts = false;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = FamilyStore(repo: repo ?? FakeFamilyRepository(), cache: MemorySnapshotCache());
  final auth = await signedInAuth(me: {...meFor(role), 'linked_person_id': 7});
  await tester.pumpWidget(NasabApp(auth: auth, store: store));
  await tester.pumpAndSettle();
  return store;
}
