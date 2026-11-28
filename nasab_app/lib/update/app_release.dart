/// One downloadable APK (per processor type).
class ReleaseAsset {
  const ReleaseAsset({required this.url, required this.sha256, required this.size});
  final String url;
  final String sha256;
  final int size;
}

/// The release described by version.json.
class AppRelease {
  const AppRelease({
    required this.build,
    required this.versionName,
    required this.notes,
    required this.mandatory,
    required this.assets,
  });

  final int build;
  final String versionName;
  final String notes;
  final bool mandatory;

  /// Keyed by Android ABI (`arm64-v8a`, `armeabi-v7a`).
  final Map<String, ReleaseAsset> assets;

  /// Throws [FormatException] when the document is malformed.
  factory AppRelease.fromJson(Map<String, dynamic> j) {
    final raw = j['assets'];
    if (raw is! Map) throw const FormatException('assets');
    final assets = <String, ReleaseAsset>{
      for (final e in raw.entries)
        e.key as String: ReleaseAsset(
          url: (e.value as Map)['url'] as String,
          sha256: ((e.value as Map)['sha256'] as String).toLowerCase(),
          size: ((e.value as Map)['size'] as num?)?.toInt() ?? 0,
        ),
    };
    final build = (j['build'] as num).toInt();
    if (assets.isEmpty || build <= 0) throw const FormatException('empty release');
    return AppRelease(
      build: build,
      versionName: (j['versionName'] as String?) ?? '',
      notes: (j['notes'] as String?) ?? '',
      mandatory: (j['mandatory'] as bool?) ?? true,
      assets: assets,
    );
  }

  /// The asset for the first of the phone's [abis] that has one (best first).
  ReleaseAsset? assetFor(List<String> abis) {
    for (final a in abis) {
      final x = assets[a];
      if (x != null) return x;
    }
    return null;
  }
}
