import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

/// The sound of a new message. It rides the count of what waits: it rings
/// when the count rises, never for the first count after opening, and not
/// while the chat screen is open (the bubble itself is the news there).
class ChatChime {
  const ChatChime();

  /// Decides whether to ring; [count] is the newest count of what waits.
  bool shouldRing(int? before, int count, {required bool suppressed}) =>
      before != null && count > before && !suppressed;

  Future<void> play() async {}

  void dispose() {}
}

/// The real sound (assets/sounds/message_pop.wav), for the app.
class SoundChime extends ChatChime {
  SoundChime();

  AudioPlayer? _player;

  @override
  Future<void> play() async {
    try {
      final p = _player ??= AudioPlayer();
      await p.setAsset('assets/sounds/message_pop.wav');
      await p.setVolume(0.9);
      await p.play();
    } catch (e) {
      debugPrint('chat chime: $e');
    }
  }

  @override
  void dispose() {
    _player?.dispose();
    _player = null;
  }
}
