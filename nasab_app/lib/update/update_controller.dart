import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'app_release.dart';
import 'build_info.dart';
import 'update_engine.dart';

enum UpdateStage { idle, available, downloading, verifying, needsPermission, installing, error }

/// Checks version.json, downloads the APK, verifies SHA-256 and starts
/// Android's installer. Android's own signature check refuses any file signed
/// with a different key, so a tampered file can never replace the app.
class UpdateController extends ChangeNotifier {
  UpdateController({UpdateEngine? engine, this.currentBuild = kAppBuild, this.manifestUrl = kUpdateManifestUrl, this.apiUrl = kUpdateApiUrl})
      : _engine = engine ?? PlatformUpdateEngine();

  final UpdateEngine _engine;
  final int currentBuild;
  final String manifestUrl;
  final String apiUrl;

  UpdateStage stage = UpdateStage.idle;
  AppRelease? release;
  double progress = 0;
  bool dismissed = false;
  DateTime? _lastCheck;
  bool _busy = false;

  /// A pending update that should be shown (mandatory ones cannot be dismissed).
  bool get visible => release != null && stage != UpdateStage.idle && (release!.mandatory || !dismissed);

  void _set(UpdateStage s) {
    stage = s;
    notifyListeners();
  }

  /// Looks for a newer release (at most every 3 minutes unless [force]).
  Future<void> check({bool force = false}) async {
    if (currentBuild <= 0 || _busy) return;
    if (stage != UpdateStage.idle && stage != UpdateStage.error) return;
    final now = DateTime.now();
    if (!force && _lastCheck != null && now.difference(_lastCheck!) < const Duration(minutes: 3)) return;
    _lastCheck = now;
    _busy = true;
    try {
      final stamp = now.millisecondsSinceEpoch; // bypass the CDN cache
      String text;
      try {
        text = await _engine.fetchText(apiUrl, headers: const {'Accept': 'application/vnd.github.raw+json'});
        AppRelease.fromJson(jsonDecode(text) as Map<String, dynamic>);
      } catch (_) {
        text = await _engine.fetchText('$manifestUrl?t=$stamp');
      }
      final r = AppRelease.fromJson(jsonDecode(text) as Map<String, dynamic>);
      if (r.build > currentBuild) {
        release = r;
        dismissed = false;
        _set(UpdateStage.available);
      } else {
        await _engine.cleanup();
      }
    } catch (_) {
      // offline or a malformed manifest: stay quiet and try again later
    } finally {
      _busy = false;
    }
  }

  void dismiss() {
    if (release?.mandatory ?? true) return;
    dismissed = true;
    notifyListeners();
  }

  /// Download, verify, install. Safe to call again after an error or a
  /// permission prompt.
  Future<void> start() async {
    final r = release;
    if (r == null || _busy) return;
    _busy = true;
    try {
      final asset = r.assetFor(await _engine.abis());
      if (asset == null) throw StateError('no APK for this phone');
      if (!await _engine.canInstall()) {
        _set(UpdateStage.needsPermission);
        await _engine.openInstallSettings();
        return;
      }
      final dir = await _engine.updatesDir();
      final dest = '$dir/nasab-${r.build}.apk';
      if (!await fileHasSha256(dest, asset.sha256, asset.size)) {
        progress = 0;
        _set(UpdateStage.downloading);
        await _engine.download(asset.url, dest, (got, total) {
          final t = total > 0 ? total : asset.size;
          progress = t > 0 ? (got / t).clamp(0, 1).toDouble() : 0;
          notifyListeners();
        });
        _set(UpdateStage.verifying);
        if (!await fileHasSha256(dest, asset.sha256, asset.size)) {
          await _engine.cleanup();
          throw StateError('checksum mismatch');
        }
      }
      _set(UpdateStage.installing);
      await _engine.install(dest);
    } catch (_) {
      _set(UpdateStage.error);
    } finally {
      _busy = false;
    }
  }
}
