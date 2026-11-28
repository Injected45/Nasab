import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'data/bundled_data.dart';
import 'state/family_store.dart';
import 'state/ui_memory.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  UiMemory.init(prefs);
  // The tree that ships with the app is the first data (see BundledData).
  final bundled = await BundledData.load();
  if (bundled != null) await bundled.adopt(prefs);
  runApp(
    NasabApp(
      store: bundled == null
          ? FamilyStore.load(prefs)
          : FamilyStore.load(
              prefs,
              persons: bundled.persons,
              marriages: bundled.marriages,
              events: bundled.events,
              selectedId: bundled.selectedId,
            ),
    ),
  );
}
