import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

/// What the update needs from the phone; an interface so the logic is testable.
abstract class UpdateEngine {
  Future<String> updatesDir();
  Future<List<String>> abis();
  Future<bool> canInstall();
  Future<void> openInstallSettings();
  Future<void> install(String path);
  Future<void> download(String url, String dest, void Function(int received, int total) onProgress);
  Future<String> fetchText(String url, {Map<String, String> headers = const {}});
  Future<void> cleanup();
}

/// The real thing, on Android (channel in MainActivity.kt).
class PlatformUpdateEngine implements UpdateEngine {
  static const _channel = MethodChannel('nasab/update');

  @override
  Future<String> updatesDir() async => (await _channel.invokeMethod<String>('updatesDir'))!;

  @override
  Future<List<String>> abis() async {
    final list = await _channel.invokeMethod<List<Object?>>('abis');
    return [for (final a in list ?? const []) a.toString()];
  }

  @override
  Future<bool> canInstall() async => (await _channel.invokeMethod<bool>('canInstall')) ?? false;

  @override
  Future<void> openInstallSettings() => _channel.invokeMethod<void>('openInstallSettings');

  @override
  Future<void> install(String path) => _channel.invokeMethod<void>('install', path);

  Uri _https(String url) {
    final uri = Uri.parse(url);
    if (uri.scheme != 'https') throw const FormatException('update url must be https');
    return uri;
  }

  @override
  Future<String> fetchText(String url, {Map<String, String> headers = const {}}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(_https(url));
      headers.forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) throw HttpException('status ${res.statusCode}');
      return await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 15));
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> download(String url, String dest, void Function(int received, int total) onProgress) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..idleTimeout = const Duration(seconds: 15);
    final part = File('$dest.part');
    try {
      final req = await client.getUrl(_https(url));
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw HttpException('download failed (${res.statusCode})');
      final total = res.contentLength > 0 ? res.contentLength : 0;
      var received = 0;
      final sink = part.openWrite();
      try {
        await for (final chunk in res.timeout(const Duration(seconds: 30))) {
          sink.add(chunk);
          received += chunk.length;
          onProgress(received, total);
        }
      } finally {
        await sink.close();
      }
      final target = File(dest);
      if (await target.exists()) await target.delete();
      await part.rename(dest);
    } catch (_) {
      if (await part.exists()) await part.delete();
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> cleanup() async {
    try {
      final dir = Directory(await updatesDir());
      if (!await dir.exists()) return;
      await for (final e in dir.list()) {
        if (e is File) await e.delete();
      }
    } catch (_) {}
  }
}

/// True when [path] is a file with this SHA-256 (and length, when [size] > 0).
/// Streams the file; it is never loaded whole.
Future<bool> fileHasSha256(String path, String sha256Hex, int size) async {
  final file = File(path);
  if (!await file.exists()) return false;
  if (size > 0 && await file.length() != size) return false;
  final digest = await sha256.bind(file.openRead()).first;
  return digest.toString() == sha256Hex.toLowerCase();
}
