# Nasab Baraas — App Release Guide

## Configuration

The app reads its API address at build time:

```bash
--dart-define=API_BASE_URL=https://api.<domain>/api/v1
```

- **Release builds** stop with an assertion if it is missing.
- **Debug builds** default to the local server: `http://10.0.2.2:8000/api/v1` on the Android emulator, `http://127.0.0.1:8000/api/v1` elsewhere.
- **Plain HTTP** is allowed only in the debug manifest (`android/app/src/debug/AndroidManifest.xml`). Release builds are HTTPS-only.

## Android (Play Store AAB)

1. **Create the upload key, once.** Keep it, and its passwords, somewhere safe and off this repo. Losing it means you can't publish updates.

   ```bash
   keytool -genkey -v -keystore ~/nasab-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias nasab
   ```

2. **Create `nasab_app/android/key.properties`.** It is git-ignored; never commit it.

   ```properties
   storePassword=...
   keyPassword=...
   keyAlias=nasab
   storeFile=C:/Users/<you>/nasab-upload.jks
   ```

3. **Bump `version:` in `pubspec.yaml`** (`1.0.0+1` → `1.0.1+2`; the `+N` build number must increase every upload), then build:

   ```bash
   cd nasab_app
   flutter build appbundle --release --dart-define=API_BASE_URL=https://api.<domain>/api/v1
   # → build/app/outputs/bundle/release/app-release.aab
   ```

4. **Smoke test before uploading.**

   ```bash
   flutter build apk --release --dart-define=API_BASE_URL=https://api.<domain>/api/v1
   adb install -r build/app/outputs/flutter-apk/app-release.apk
   ```

   Then log in, open الشجرة, open a person card, and play a narration.

App id: `ly.baraas.nasab_app`. Name on the phone: «نسب برعاص».

## iOS

Building for iOS needs a Mac with Xcode and an Apple Developer account:

```bash
flutter build ipa --release --dart-define=API_BASE_URL=https://api.<domain>/api/v1
```

Open `ios/Runner.xcworkspace` once to set the team and bundle id. The iOS build has not been tested yet.

## Web (optional)

```bash
flutter build web --release --dart-define=API_BASE_URL=https://api.<domain>/api/v1
```

Serve `build/web`, and add its origin to `CORS_ALLOWED_ORIGINS` in the API's `.env`.

## Checklist for every release

- [ ] `cd backend && ./vendor/bin/pest` is green.
- [ ] `cd nasab_app && flutter analyze && flutter test` is green.
- [ ] API deployed first, migrations run (`docs/operations.md` §2).
- [ ] Version bumped in `pubspec.yaml`.
- [ ] Release APK smoke-tested against production.
