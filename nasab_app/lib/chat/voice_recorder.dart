import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// A recording ready to send.
class VoiceClip {
  const VoiceClip({required this.bytes, required this.name, required this.ms});
  final List<int> bytes;
  final String name;
  final int ms;
}

/// تسجيل صوتي: tap to start, tap to send, at most a minute; under a second
/// is dropped. AAC in an m4a file on the phones (64 kb/s, mono), Opus in
/// WebM in a browser, which records no AAC.
class VoiceRecorder {
  VoiceRecorder();

  static const maxLength = Duration(seconds: 60);

  final AudioRecorder _rec = AudioRecorder();
  DateTime? _startedAt;
  String _ext = 'm4a';

  bool get isRecording => _startedAt != null;

  Duration get elapsed => _startedAt == null ? Duration.zero : DateTime.now().difference(_startedAt!);

  /// False when the microphone may not be used.
  Future<bool> start() async {
    if (_startedAt != null) return true;
    try {
      if (!await _rec.hasPermission()) return false;
      RecordConfig config;
      String path;
      if (kIsWeb) {
        final opus = await _rec.isEncoderSupported(AudioEncoder.opus);
        _ext = opus ? 'webm' : 'wav';
        config = RecordConfig(encoder: opus ? AudioEncoder.opus : AudioEncoder.wav, numChannels: 1, sampleRate: 16000);
        path = '';
      } else {
        final dir = await getTemporaryDirectory();
        _ext = 'm4a';
        path = '${dir.path}${Platform.pathSeparator}voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
        config = const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 44100, numChannels: 1);
      }
      await _rec.start(config, path: path);
      _startedAt = DateTime.now();
      return true;
    } catch (e) {
      debugPrint('voice start: $e');
      _startedAt = null;
      return false;
    }
  }

  /// The clip, or null when it was too short (or could not be read).
  Future<VoiceClip?> stop() async {
    if (_startedAt == null) return null;
    final ms = elapsed.inMilliseconds;
    _startedAt = null;
    try {
      final out = await _rec.stop();
      if (out == null) return null;
      final bytes = await _read(out);
      if (ms < 1000 || bytes == null || bytes.isEmpty) return null;
      return VoiceClip(
        bytes: bytes,
        name: 'voice.$_ext',
        ms: ms.clamp(1000, maxLength.inMilliseconds),
      );
    } catch (e) {
      debugPrint('voice stop: $e');
      return null;
    }
  }

  Future<void> cancel() async {
    if (_startedAt == null) return;
    _startedAt = null;
    try {
      final out = await _rec.stop();
      if (out != null && !kIsWeb) await _delete(out);
    } catch (e) {
      debugPrint('voice cancel: $e');
    }
  }

  Future<void> dispose() async {
    await cancel();
    await _rec.dispose();
  }

  /// A file on the device (deleted once read), or a blob of the browser.
  static Future<List<int>?> _read(String out) async {
    if (kIsWeb) {
      final r = await Dio().get<List<int>>(out, options: Options(responseType: ResponseType.bytes));
      return r.data;
    }
    final f = File(out);
    if (!await f.exists()) return null;
    final bytes = await f.readAsBytes();
    await _delete(out);
    return bytes;
  }

  static Future<void> _delete(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}
