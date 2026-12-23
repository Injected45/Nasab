import 'dart:async';

import 'package:nasab_app/screens/auth_gate.dart';

/// Run by flutter_test before every test file under test/.
///
/// The app opens on the welcome each time (owner, 2026-12-23). The tests of
/// anything else open it straight on the app, as before; the tests of the
/// welcome turn it back on.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  AuthGate.welcomeAtLaunch = false;
  await testMain();
}
