import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/update/app_release.dart';
import 'package:nasab_app/update/update_controller.dart';
import 'package:nasab_app/update/update_engine.dart';

class FakeEngine implements UpdateEngine {
  FakeEngine(this.manifest, this.apkBytes, this.dir, {this.allowed = true});
  String manifest;
  List<int> apkBytes;
  Directory dir;
  bool allowed;
  String? installed;
  int downloads = 0;

  @override
  Future<String> updatesDir() async => dir.path;
  @override
  Future<List<String>> abis() async => ['arm64-v8a', 'armeabi-v7a'];
  @override
  Future<bool> canInstall() async => allowed;
  @override
  Future<void> openInstallSettings() async {}
  @override
  Future<void> install(String path) async => installed = path;
  @override
  Future<String> fetchText(
    String url, {
    Map<String, String> headers = const {},
  }) async => manifest;
  @override
  Future<void> download(
    String url,
    String dest,
    void Function(int, int) onProgress,
  ) async {
    downloads++;
    await File(dest).writeAsBytes(apkBytes);
    onProgress(apkBytes.length, apkBytes.length);
  }

  @override
  Future<void> cleanup() async {}
}

String manifestFor(List<int> bytes, {int build = 5, bool mandatory = true}) =>
    jsonEncode({
      'build': build,
      'versionName': '1.0.$build',
      'notes': 'جديد',
      'mandatory': mandatory,
      'assets': {
        'arm64-v8a': {
          'url': 'https://x/a.apk',
          'sha256': sha256.convert(bytes).toString(),
          'size': bytes.length,
        },
      },
    });

void main() {
  late Directory dir;
  final bytes = utf8.encode('fake apk');
  setUp(() => dir = Directory.systemTemp.createTempSync('nasab_upd'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('parses release and picks the asset by abi', () {
    final r = AppRelease.fromJson(
      jsonDecode(manifestFor(bytes)) as Map<String, dynamic>,
    );
    expect(r.assetFor(['x86', 'arm64-v8a']), isNotNull);
    expect(r.assetFor(['armeabi-v7a']), isNull);
    expect(
      () => AppRelease.fromJson({'build': 1, 'assets': {}}),
      throwsFormatException,
    );
  });

  test('no update when build is current or debug (0)', () async {
    final e = FakeEngine(manifestFor(bytes), bytes, dir);
    final same = UpdateController(engine: e, currentBuild: 5);
    await same.check();
    expect(same.visible, isFalse);
    final debug = UpdateController(engine: e, currentBuild: 0);
    await debug.check();
    expect(debug.visible, isFalse);
  });

  test('newer build downloads, verifies and installs', () async {
    final e = FakeEngine(manifestFor(bytes), bytes, dir);
    final c = UpdateController(engine: e, currentBuild: 4);
    await c.check();
    expect(c.visible, isTrue);
    await c.start();
    expect(c.stage, UpdateStage.installing);
    expect(e.installed, endsWith('nasab-5.apk'));
  });

  test('wrong checksum is rejected and never installed', () async {
    final e = FakeEngine(manifestFor(bytes), utf8.encode('tampered'), dir);
    final c = UpdateController(engine: e, currentBuild: 4);
    await c.check();
    await c.start();
    expect(c.stage, UpdateStage.error);
    expect(e.installed, isNull);
  });

  test('missing install permission waits, then continues', () async {
    final e = FakeEngine(manifestFor(bytes), bytes, dir, allowed: false);
    final c = UpdateController(engine: e, currentBuild: 4);
    await c.check();
    await c.start();
    expect(c.stage, UpdateStage.needsPermission);
    e.allowed = true;
    await c.start();
    expect(e.installed, isNotNull);
  });

  test('optional update can be dismissed, mandatory cannot', () async {
    final opt = UpdateController(
      engine: FakeEngine(manifestFor(bytes, mandatory: false), bytes, dir),
      currentBuild: 4,
    );
    await opt.check();
    opt.dismiss();
    expect(opt.visible, isFalse);
    final man = UpdateController(
      engine: FakeEngine(manifestFor(bytes), bytes, dir),
      currentBuild: 4,
    );
    await man.check();
    man.dismiss();
    expect(man.visible, isTrue);
  });
}
