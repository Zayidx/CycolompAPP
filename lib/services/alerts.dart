import 'dart:math';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:vibration/vibration.dart';

class Alerts {
  final _audio = AudioPlayer();
  final _tts = FlutterTts();
  late final Uint8List _wave = _beep();
  Future<void> play({
    required bool beep,
    required bool haptic,
    String? speech,
  }) async {
    await Future.wait([
      if (beep)
        _safe(() => _audio.play(BytesSource(_wave, mimeType: 'audio/wav'))),
      if (haptic)
        _safe(() async {
          if (await Vibration.hasVibrator()) {
            await Vibration.vibrate(duration: speech == null ? 45 : 220);
          }
        }),
      if (speech != null)
        _safe(() async {
          await _tts.speak(speech);
        }),
    ]);
  }

  Future<void> _safe(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      debugPrint('Alert unavailable: $e');
    }
  }

  Uint8List _beep() {
    const count = 1600;
    final data = ByteData(44 + 2 * count);
    void tag(int offset, String text) {
      for (final (i, c) in text.codeUnits.indexed) {
        data.setUint8(offset + i, c);
      }
    }

    void i32(int i, int value) => data.setUint32(i, value, Endian.little);
    void i16(int i, int value) => data.setUint16(i, value, Endian.little);
    tag(0, 'RIFF');
    i32(4, 36 + count * 2);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    i32(16, 16);
    i16(20, 1);
    i16(22, 1);
    i32(24, 16000);
    i32(28, 32000);
    i16(32, 2);
    i16(34, 16);
    tag(36, 'data');
    i32(40, count * 2);
    for (var i = 0; i < count; i++) {
      final gain = min(1.0, min(i, count - i) / 100);
      data.setInt16(
        44 + i * 2,
        (sin(i * 2 * pi * 880 / 16000) * 12000 * gain).round(),
        Endian.little,
      );
    }
    return data.buffer.asUint8List();
  }

  Future<void> dispose() async {
    await _audio.dispose();
    await _tts.stop();
  }
}
