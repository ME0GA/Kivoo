import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'sound_manager.dart';

/// The app-wide sound preferences as Cubit state — step 2 of the
/// incremental Cubit adoption (2026-12-11).
///
/// Unlike the pool settings (one screen), sound is read and toggled from
/// everywhere — the main settings dialog, the pool options sheet, the
/// pool settings hub and screen — so this Cubit is provided at the app
/// root (MaterialApp's builder, above the Navigator) and every route
/// shares the one instance. That is the rule: state one screen owns is
/// provided at the screen; state the whole app shares is provided at
/// the root.
///
/// [SoundManager] stays the playback + persistence layer: it owns the
/// players and the saved keys, and its static fields remain the copy
/// playback decisions read (playBGM, playSfx, the splash intro volume).
/// This Cubit is the only mutation path the UI uses, and it emits from
/// the manager's fields after each change, so state and playback can
/// never drift apart. One-shot readers (the splash) keep reading the
/// manager directly.
class SoundState {
  const SoundState({
    this.musicEnabled = true,
    this.sfxEnabled = true,
    this.musicVolume = 0.5,
  });

  final bool musicEnabled;
  final bool sfxEnabled;

  /// 0..1. Music enabled is derived from it by the manager
  /// (volume 0 means music off), exactly as before.
  final double musicVolume;

  SoundState copyWith({
    bool? musicEnabled,
    bool? sfxEnabled,
    double? musicVolume,
  }) {
    return SoundState(
      musicEnabled: musicEnabled ?? this.musicEnabled,
      sfxEnabled: sfxEnabled ?? this.sfxEnabled,
      musicVolume: musicVolume ?? this.musicVolume,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SoundState &&
          musicEnabled == other.musicEnabled &&
          sfxEnabled == other.sfxEnabled &&
          musicVolume == other.musicVolume;

  @override
  int get hashCode => Object.hash(musicEnabled, sfxEnabled, musicVolume);
}

class SoundCubit extends Cubit<SoundState> {
  SoundCubit() : super(_fromManager());

  static SoundState _fromManager() => SoundState(
    musicEnabled: SoundManager.isMusicEnabled,
    sfxEnabled: SoundManager.isSfxEnabled,
    musicVolume: SoundManager.musicVolume,
  );

  void _emitFromManager() {
    if (!isClosed) emit(_fromManager());
  }

  /// Loads the saved preferences through the manager, then emits.
  /// Startup already calls [SoundManager.init] (deferred, for the first
  /// frame); calling it here too is idempotent and guarantees the state
  /// is the saved one even if a toggle is reached before startup's init
  /// settles. Guarded the same way startup guards it.
  Future<void> load() async {
    try {
      await SoundManager.init().timeout(const Duration(seconds: 5));
    } catch (e) {
      if (kDebugMode) debugPrint('SoundCubit load failed: $e');
    }
    _emitFromManager();
  }

  /// The settings slider drags through this continuously, so the new
  /// volume is emitted immediately (same clamp + enabled derivation the
  /// manager applies) and reconciled from the manager once persisted —
  /// the thumb never waits on a prefs write.
  Future<void> setMusicVolume(double value) async {
    final safeValue = value.isNaN ? 0.5 : value.clamp(0.0, 1.0);
    emit(state.copyWith(musicVolume: safeValue, musicEnabled: safeValue > 0));
    await SoundManager.setMusicVolume(value);
    _emitFromManager();
  }

  /// The mute button / music switch in the options sheets: the
  /// manager's own toggle (unmute lands on its low volume), preserved
  /// exactly.
  Future<void> toggleMute() async {
    await SoundManager.toggleMute();
    _emitFromManager();
  }

  /// The settings hub's music switch: turning music back on restores
  /// the user's level (or a mid volume if it was zeroed), turning it
  /// off zeroes the volume — the hub's existing behaviour, preserved.
  Future<void> setMusicEnabled(bool enabled) async {
    await SoundManager.setMusicVolume(
      enabled
          ? (SoundManager.musicVolume <= 0 ? 0.5 : SoundManager.musicVolume)
          : 0,
    );
    _emitFromManager();
  }

  Future<void> setSfxEnabled(bool value) async {
    await SoundManager.setSfxEnabled(value);
    _emitFromManager();
  }
}
