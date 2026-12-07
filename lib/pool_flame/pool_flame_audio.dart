// Sound for the Flame edition.
//
// The three clips are generated noise-and-sine bursts (no licence, a few KB
// each) that live in assets/audio/, which the app already declares as an
// asset folder, so this needs no pubspec change. Every call is guarded: a
// browser that refuses to play audio must never take the game down with it.

import 'dart:async';

import 'package:flame_audio/flame_audio.dart';

import 'pool_flame_world.dart';

class PoolFlameAudio {
  const PoolFlameAudio._();

  static const String _hitClip = 'pool_hit.wav';
  static const String _cushionClip = 'pool_cushion.wav';
  static const String _pocketClip = 'pool_pocket.wav';

  static bool enabled = true;

  static void playImpacts(List<PoolFlameImpact> impacts) {
    if (!enabled || impacts.isEmpty) return;
    var ballSounds = 0;
    var cushionSounds = 0;
    for (final impact in impacts) {
      switch (impact.kind) {
        case PoolFlameImpactKind.ball:
          // A break fires dozens of contacts in one step; two clicks is
          // plenty and the rest would only smear into noise.
          if (ballSounds >= 2) continue;
          ballSounds++;
          _play(_hitClip, _volume(impact.speed, 26));
        case PoolFlameImpactKind.cushion:
          if (cushionSounds >= 2) continue;
          cushionSounds++;
          _play(_cushionClip, _volume(impact.speed, 34));
        case PoolFlameImpactKind.pocket:
          _play(_pocketClip, 0.7);
      }
    }
  }

  static double _volume(double speed, double loudAt) {
    final value = (speed / loudAt).clamp(0.08, 1.0).toDouble();
    return value;
  }

  static void _play(String clip, double volume) {
    unawaited(_playGuarded(clip, volume));
  }

  static Future<void> _playGuarded(String clip, double volume) async {
    try {
      await FlameAudio.play(clip, volume: volume);
    } catch (_) {
      // No audio in this browser session; the game carries on silently.
    }
  }
}
