import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'state/family_store.dart';
import 'state/ui_memory.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  UiMemory.init(prefs);
  runApp(NasabApp(store: FamilyStore.load(prefs)));
}
