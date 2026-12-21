import 'package:flutter_test/flutter_test.dart';
import 'package:nasab_app/chat/voice_recorder.dart';

void main() {
  // Owner, 2026-12-21, on the web link: «لايمكن الارسال بدون اذن الميكرفون»,
  // whatever had really failed. A browser's reason now decides the words.
  test('a browser that would not record says why', () {
    for (final refused in ['NotAllowedError', 'SecurityError']) {
      expect(
        VoiceRecorder.browserRefusal(refused),
        '${VoiceRecorder.noPermission}. اسمح لهذا الموقع باستخدام الميكروفون من إعدادات المتصفح، ثم حاول مرة أخرى.',
      );
    }
    expect(VoiceRecorder.browserRefusal('NotFoundError'), 'لا يوجد ميكروفون في هذا الجهاز.');
    expect(VoiceRecorder.browserRefusal('NotRecording'), 'تعذّر تشغيل الميكروفون في هذا المتصفح (NotRecording).');
    final long = VoiceRecorder.browserRefusal('x' * 200);
    expect(long.length, lessThan(120));
  });
}
