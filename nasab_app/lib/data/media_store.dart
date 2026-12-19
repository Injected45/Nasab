import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Files on this device: the copies of the server's pictures and recordings,
/// and the ones picked offline that wait to be sent.
abstract class MediaStore {
  /// False on the web, which has no files of its own: pictures and recordings
  /// need the connection there.
  bool get available;

  /// Finds out what is there. [pathOf] knows nothing before it.
  Future<void> open();

  String? pathOf(String name);
  Future<String> save(String name, List<int> bytes);
  Future<Uint8List?> read(String name);
  Future<void> remove(String name);

  /// Deletes every file but [names].
  Future<void> keepOnly(Set<String> names);

  /// A separate folder beside this one.
  MediaStore named(String name);

  static Future<MediaStore> platformDefault() async {
    if (kIsWeb) return const NoMediaStore();
    final dir = await getApplicationSupportDirectory();
    return FileMediaStore(Directory('${dir.path}${Platform.pathSeparator}media'));
  }
}

class FileMediaStore implements MediaStore {
  FileMediaStore(this.dir);
  final Directory dir;
  final Set<String> _names = {};

  String _path(String name) => '${dir.path}${Platform.pathSeparator}$name';

  @override
  bool get available => true;

  @override
  Future<void> open() async {
    _names.clear();
    if (!await dir.exists()) return;
    await for (final f in dir.list()) {
      if (f is! File) continue;
      final name = f.uri.pathSegments.last;
      // Left by a download that was cut off.
      name.endsWith('.part') ? await f.delete() : _names.add(name);
    }
  }

  @override
  String? pathOf(String name) => _names.contains(name) ? _path(name) : null;

  @override
  Future<String> save(String name, List<int> bytes) async {
    await dir.create(recursive: true);
    final part = File(_path('$name.part'));
    await part.writeAsBytes(bytes, flush: true);
    await part.rename(_path(name));
    _names.add(name);
    return _path(name);
  }

  @override
  Future<Uint8List?> read(String name) async {
    final f = File(_path(name));
    return await f.exists() ? await f.readAsBytes() : null;
  }

  @override
  Future<void> remove(String name) async {
    _names.remove(name);
    final f = File(_path(name));
    if (await f.exists()) await f.delete();
  }

  @override
  Future<void> keepOnly(Set<String> names) async {
    for (final name in _names.difference(names)) {
      await remove(name);
    }
  }

  @override
  MediaStore named(String name) => FileMediaStore(Directory('${dir.parent.path}${Platform.pathSeparator}$name'));
}

class NoMediaStore implements MediaStore {
  const NoMediaStore();

  @override
  bool get available => false;
  @override
  Future<void> open() async {}
  @override
  String? pathOf(String name) => null;
  @override
  Future<String> save(String name, List<int> bytes) => throw UnsupportedError('no files here');
  @override
  Future<Uint8List?> read(String name) async => null;
  @override
  Future<void> remove(String name) async {}
  @override
  Future<void> keepOnly(Set<String> names) async {}
  @override
  MediaStore named(String name) => this;
}

/// For tests: files by name, no disk.
class MemoryMediaStore implements MediaStore {
  final Map<String, Uint8List> files = {};
  final Map<String, MemoryMediaStore> _named = {};

  @override
  bool get available => true;
  @override
  Future<void> open() async {}
  @override
  String? pathOf(String name) => files.containsKey(name) ? 'memory/$name' : null;
  @override
  Future<String> save(String name, List<int> bytes) async {
    files[name] = Uint8List.fromList(bytes);
    return 'memory/$name';
  }

  @override
  Future<Uint8List?> read(String name) async => files[name];
  @override
  Future<void> remove(String name) async => files.remove(name);
  @override
  Future<void> keepOnly(Set<String> names) async => files.removeWhere((n, _) => !names.contains(n));
  @override
  MemoryMediaStore named(String name) => _named.putIfAbsent(name, MemoryMediaStore.new);
}
