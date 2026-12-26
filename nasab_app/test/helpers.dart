import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/app.dart';
import 'package:nasab_app/chat/chat_store.dart';
import 'package:nasab_app/data/repositories/snapshot_cache.dart';
import 'package:nasab_app/models/family_event.dart';
import 'package:nasab_app/models/marriage.dart';
import 'package:nasab_app/models/person.dart';
import 'package:nasab_app/screens/tree_screen.dart';
import 'package:nasab_app/state/family_store.dart';

import 'fakes/fake_auth_api.dart';
import 'fakes/fake_family_repository.dart';

/// Pumps the whole app signed in as [role] on top of [repo].
Future<FamilyStore> pumpApp(
  WidgetTester tester, {
  String role = 'super_admin',
  FakeFamilyRepository? repo,
  Size size = const Size(430, 900),
  ChatStore? chat,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = FamilyStore(repo: (repo ?? FakeFamilyRepository())..role = role, cache: MemorySnapshotCache());
  final auth = await signedInAuth(me: {...meFor(role), 'linked_person_id': 7});
  TreeScreen.defaultAnchor = 'baras';
  await tester.pumpWidget(NasabApp(auth: auth, store: store, chat: chat));
  await tester.pumpAndSettle();
  return store;
}

final _intendedSelection = Expando<int>();

/// A store over an in-memory fake API holding exactly these records: the
/// test-side replacement for the old local `FamilyStore.memory(...)`.
FamilyStore memoryStore({
  List<Person> persons = const [],
  List<Marriage> marriages = const [],
  List<FamilyEvent> events = const [],
  int? selectedId,
}) {
  final repo = FakeFamilyRepository(persons: persons, marriages: marriages)..eventList = List.of(events);
  final store = FamilyStore(repo: repo, cache: MemorySnapshotCache());
  if (selectedId != null) _intendedSelection[store] = selectedId;
  return store;
}

/// The app signed in as [role] (default super admin) over [store]; the
/// store's intended selection becomes the account's linked person.
Future<Widget> testApp(FamilyStore store, {String role = 'super_admin', String? name}) async {
  fakeOf(store).role = role;
  final auth = await signedInAuth(
    me: {...meFor(role), 'name': ?name, 'linked_person_id': _intendedSelection[store]},
  );
  // Most tests walk the chain from برعاص; anchor_buttons_test covers the real default.
  TreeScreen.defaultAnchor = 'baras';
  return NasabApp(auth: auth, store: store);
}

/// The fake API behind a [memoryStore].
FakeFamilyRepository fakeOf(FamilyStore store) => store.repo as FakeFamilyRepository;

/// In «إدارة المستخدمين» an account shows its name only until it is tapped
/// (owner, 2026-12-24): opens the account named [name], if it is folded.
Future<void> unfoldAccount(WidgetTester tester, String name) async {
  final tile = find.ancestor(of: find.text(name), matching: find.byType(ExpansionTile));
  final open = find.descendant(of: tile, matching: find.text('تعديل الحساب'));
  if (open.evaluate().isNotEmpty) return;
  await tester.ensureVisible(find.text(name));
  await tester.tap(find.text(name));
  await tester.pumpAndSettle();
}

/// The form of the account named [name], from its tile.
Future<void> openAccountForm(WidgetTester tester, String name) async {
  await unfoldAccount(tester, name);
  final tile = find.ancestor(of: find.text(name), matching: find.byType(ExpansionTile));
  final edit = find.descendant(of: tile, matching: find.text('تعديل الحساب'));
  await tester.ensureVisible(edit);
  await tester.tap(edit);
  await tester.pumpAndSettle();
}
