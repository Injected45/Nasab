/// Build number of this APK (set by build_apk_release.bat with
/// `--dart-define=APP_BUILD=<n>`). 0 (`flutter run`, tests, web) means "not a
/// distributed build": the updater stays out of the way.
const int kAppBuild = int.fromEnvironment('APP_BUILD');

/// Version name shown in the admin screen, for example 1.0.19 (set by the release
/// and web builds with `--dart-define=APP_VERSION=<name>`; empty in `flutter run`).
const String kAppVersion = String.fromEnvironment('APP_VERSION');

/// Where the published release description lives (branch `updates`, written by
/// publish_update.bat).
const String kUpdateManifestUrl = 'https://raw.githubusercontent.com/Injected45/Nasab/updates/version.json';

/// Same file through the GitHub API: not behind raw.githubusercontent.com's
/// ~5 minute cache, so a new release is seen at once. Raw is the fallback.
const String kUpdateApiUrl = 'https://api.github.com/repos/Injected45/Nasab/contents/version.json?ref=updates';
