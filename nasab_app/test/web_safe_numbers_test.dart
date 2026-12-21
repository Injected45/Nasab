import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/chat/chat_store.dart';

void main() {
  // A browser shifts in 32 bits: `1 << 50` is 0 there. kPendingIdBase was
  // written so, every message looked unsent on the web link and no room was
  // ever marked read (owner, 2026-12-21: «لم يختفي بعد»). The tests run on the
  // VM, where the shift is right, so the source itself is read.
  test('no shift of 32 bits or more in the app, and the pending ids start at 2^50', () {
    final shift = RegExp(r'<<\s*(\d+)');
    final found = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].trimLeft().startsWith('//')) continue;
        for (final m in shift.allMatches(lines[i])) {
          if (int.parse(m.group(1)!) >= 32) found.add('${f.path}:${i + 1}: ${lines[i].trim()}');
        }
      }
    }
    expect(found, isEmpty);
    expect(kPendingIdBase, 1125899906842624);
    expect(kPendingIdBase < 9007199254740992, isTrue); // exact in a browser's numbers
  });
}
