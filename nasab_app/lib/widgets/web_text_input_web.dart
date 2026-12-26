import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

/// On an iPhone's browser, leaves the text to Flutter alone (owner,
/// 2026-12-26: a text could not be selected nor the cursor put on a letter).
///
/// Flutter keeps a clear field of the browser over the one it draws, to have
/// the keyboard. Safari answered the finger there too, by its own idea of where
/// each letter stands (it does not have the Amiri font), and the two moved the
/// cursor against each other. So the finger passes through it (`pointer-events`)
/// and Safari draws no handles of its own on it (`opacity`). Flutter also hides
/// its own menu («نسخ», «لصق») on the web, unless the browser's is turned off.
Future<void> prepareWebTextInput() async {
  if (defaultTargetPlatform != TargetPlatform.iOS) return;
  final style = web.document.createElement('style')
    ..textContent = '.flt-text-editing { pointer-events: none !important; opacity: 0 !important; }';
  web.document.head?.append(style);
  await BrowserContextMenu.disableContextMenu();
}

/// Brings the keyboard back for the field in use. Safari opens it only in
/// answer to a finger, so a field that a long press focused, or whose keyboard
/// was put away, has to be focused again when the finger lifts.
void refocusWebTextInput() {
  final field = web.document.activeElement;
  if (field == null || !field.classList.contains('flt-text-editing')) return;
  (field as web.HTMLElement).focus(web.FocusOptions(preventScroll: true));
}
