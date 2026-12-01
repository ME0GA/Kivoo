import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

/// Sound for Tile Match, generated in memory so the game needs no audio files.
/// Each effect is a short 16-bit WAV built from a couple of tones.
class TileMatchSfx {
  TileMatchSfx._();

  static final List<AudioPlayer> _pool = <AudioPlayer>[
    AudioPlayer(),
    AudioPlayer(),
    AudioPlayer(),
  ];
  static int _next = 0;

  /// The game's sound switch (the speaker item in the game menu).
  static bool enabled = true;

  static Future<void> tap() =>
      _play(<_Tone>[const _Tone(660, 0.05, 0.30)]);

  static Future<void> match() => _play(<_Tone>[
        const _Tone(880, 0.07, 0.30),
        const _Tone(1320, 0.10, 0.28, start: 0.07),
      ]);

  static Future<void> win() => _play(<_Tone>[
        const _Tone(660, 0.10, 0.28),
        const _Tone(880, 0.10, 0.28, start: 0.10),
        const _Tone(1320, 0.18, 0.30, start: 0.20),
      ]);

  static Future<void> fail() => _play(<_Tone>[
        const _Tone(320, 0.14, 0.28),
        const _Tone(220, 0.22, 0.26, start: 0.13),
      ]);

  static Future<void> _play(List<_Tone> tones) async {
    if (!enabled) return;
    final player = _pool[_next++ % _pool.length];
    try {
      await player.stop();
      await player.play(BytesSource(_wav(tones)));
    } catch (_) {
      // Sound is a nicety: a browser blocking audio must never break a move.
    }
  }

  static Uint8List _wav(List<_Tone> tones) {
    const int rate = 22050;
    var total = 0.0;
    for (final tone in tones) {
      total = math.max(total, tone.start + tone.seconds);
    }
    final int count = (total * rate).ceil();
    final samples = Int16List(count);
    for (final tone in tones) {
      final int start = (tone.start * rate).round();
      final int length = (tone.seconds * rate).round();
      for (var i = 0; i < length && start + i < count; i++) {
        final double t = i / rate;
        final double fadeIn = math.min(1.0, i / (rate * 0.008));
        final double fadeOut = math.min(1.0, (length - i) / (rate * 0.02));
        final double env = math.min(fadeIn, fadeOut);
        final double v =
            math.sin(2 * math.pi * tone.freq * t) * tone.volume * env;
        samples[start + i] = (v * 32767).round().clamp(-32768, 32767);
      }
    }

    final out = BytesBuilder();
    void ascii(String value) => out.add(value.codeUnits);
    void le32(int value) => out.add(<int>[
          value & 0xFF,
          (value >> 8) & 0xFF,
          (value >> 16) & 0xFF,
          (value >> 24) & 0xFF,
        ]);
    void le16(int value) => out.add(<int>[value & 0xFF, (value >> 8) & 0xFF]);

    ascii('RIFF');
    le32(36 + count * 2);
    ascii('WAVEfmt ');
    le32(16);
    le16(1); // PCM
    le16(1); // mono
    le32(rate);
    le32(rate * 2);
    le16(2);
    le16(16);
    ascii('data');
    le32(count * 2);
    out.add(samples.buffer.asUint8List());
    return out.toBytes();
  }
}

class _Tone {
  const _Tone(this.freq, this.seconds, this.volume, {this.start = 0});
  final double freq;
  final double seconds;
  final double volume;
  final double start;
}
