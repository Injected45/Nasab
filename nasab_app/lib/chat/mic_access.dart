// Asking a browser for the microphone; nothing to ask on a phone, where the
// recorder asks itself.
export 'mic_access_stub.dart' if (dart.library.js_interop) 'mic_access_web.dart';
