/// Build number of this APK (set by build_apk_release.bat with
/// `--dart-define=APP_BUILD=<n>`). 0 (`flutter run`, tests, web) means "not a
/// distributed build": the updater stays out of the way.
const int kAppBuild = int.fromEnvironment('APP_BUILD');

/// Where the published release description lives (branch `updates`, written by
/// publish_update.bat).
const String kUpdateManifestUrl = 'https://raw.githubusercontent.com/Injected45/Nasab/updates/version.json';
