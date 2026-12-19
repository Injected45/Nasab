import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/data/shared_exports.dart';

void main() {
  test('shared exports go at the next start, and nothing else does', () async {
    final temp = await Directory.systemTemp.createTemp('nasab_exports');
    addTearDown(() => temp.delete(recursive: true));
    Future<File> make(String path) async => (await File('${temp.path}/$path').create(recursive: true))..writeAsStringSync('x');
    final made = await make('uuid/nasab-baraas-2026-12-19.json');
    final copy = await make('share_plus/nasab-baraas-2026-12-19.ged');
    final card = await make('share_plus/nasab-family-66.png');
    final update = await make('update.apk');

    await deleteSharedExports(temp);
    expect([made, copy, card, update].map((f) => f.existsSync()), [false, false, true, true]);
    await deleteSharedExports(Directory('${temp.path}/none'));
  });
}
