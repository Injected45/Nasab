import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Asks the browser for the microphone, which is what shows its prompt. Null
/// once it is allowed; else the browser's reason (NotAllowedError when it was
/// refused, NotFoundError when there is none, ...).
///
/// The recorder's own check asks `navigator.permissions` first, which Safari
/// may refuse to answer for the microphone: the page then said permission was
/// missing without the browser ever asking (2026-12-21, on an iPhone).
Future<String?> askMicrophone() async {
  try {
    final stream = await web.window.navigator.mediaDevices
        .getUserMedia(web.MediaStreamConstraints(audio: true.toJS))
        .toDart;
    for (final track in stream.getTracks().toDart) {
      track.stop();
    }
    return null;
  } catch (e) {
    final text = '$e';
    for (final name in const ['NotAllowedError', 'SecurityError', 'NotFoundError', 'NotReadableError', 'AbortError']) {
      if (text.contains(name)) return name;
    }
    return text.isEmpty ? 'Error' : text;
  }
}
