import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:audioplayers/audioplayers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SoundManager {
  static final AudioPlayer _bgmPlayer = AudioPlayer();

  /// Small round-robin pool for sound effects. A new AudioPlayer per sound
  /// leaked whenever a clip failed or was interrupted (dispose only ran in
  /// onPlayerComplete), and rapid taps stacked players. Three pooled players
  /// bound the cost for the life of the app; a play that is still running on
  /// a slot is simply replaced by the next sound on that slot. The pool is
  /// filled lazily on first use: constructing an AudioPlayer activates its
  /// platform event channel, so building the pool at class-load time would
  /// create players (and channel errors) on screens that never play a sound.
  static final List<AudioPlayer> _sfxPool = <AudioPlayer>[];
  static int _sfxNext = 0;

  /// One context per SFX player, applied when the player is created.
  /// BUG 15 (2026-12-05, follow-up): the first fix put
  /// `gainTransientMayDuck` on the GLOBAL context, which also made the BGM
  /// player request may-duck focus — so a phone call would only duck the
  /// music instead of pausing it. The global context stays `gain` (BGM
  /// keeps exclusive focus; calls and other music apps still pause it)
  /// and each SFX player gets its own may-duck context here, so a click
  /// ducks the music briefly instead of killing it.
  static final Map<AudioPlayer, Future<void>> _sfxContextReady =
      <AudioPlayer, Future<void>>{};

  static AudioContext _sfxAudioContext() => AudioContext(
        android: const AudioContextAndroid(
          audioFocus: AndroidAudioFocus.gainTransientMayDuck,
          contentType: AndroidContentType.sonification,
          usageType: AndroidUsageType.game,
        ),
        iOS: AudioContextIOS(
          category: AVAudioSessionCategory.playback,
          options: const {AVAudioSessionOptions.mixWithOthers},
        ),
      );

  static AudioPlayer _nextSfxPlayer() {
    if (_sfxPool.length < 3) {
      final player = AudioPlayer();
      _sfxContextReady[player] =
          player.setAudioContext(_sfxAudioContext()).catchError((_) {});
      _sfxPool.add(player);
      return player;
    }
    final player = _sfxPool[_sfxNext];
    _sfxNext = (_sfxNext + 1) % _sfxPool.length;
    return player;
  }
  static bool isMusicEnabled = true;
  static bool isSfxEnabled = true;
  static double musicVolume =
      0.5;

  static String? _currentTrack;
  static bool _bgmStarted = false;
  static bool _bgmStarting = false;

  /// How many voice rooms are open. The room owns the audio, so the background
  /// music stays off until the last one closes.
  static int _voiceRoomDepth = 0;

  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    isMusicEnabled = prefs.getBool('isMusicEnabled') ?? true;
    isSfxEnabled = prefs.getBool('isSfxEnabled') ?? true;
    // BUG 8 FIX (2026-12-05): a stored volume outside [0, 1] (or NaN)
    // makes the Settings Slider throw its range assertion on every build
    // — the dialog never opens and the terminal fills with repeated
    // assertion failures. Sanitize once at load; setMusicVolume clamps
    // every later write the same way.
    final storedVolume = prefs.getDouble('musicVolume') ?? 0.5;
    musicVolume = storedVolume.isNaN
        ? 0.5
        : storedVolume.clamp(0.0, 1.0);

    try {
      await AudioPlayer.global.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            stayAwake: true,
            contentType: AndroidContentType.music,
            usageType: AndroidUsageType.media,
            // BUG 15 (2026-12-05): this is the GLOBAL context, so it is
            // the BGM player's context: `gain` (AUDIOFOCUS_GAIN) keeps
            // exclusive focus for the music — a phone call or another
            // music app still pauses it. The SFX pool players do NOT
            // inherit this: each gets its own `gainTransientMayDuck`
            // context in _nextSfxPlayer, so a click ducks the music
            // briefly instead of killing it. (An earlier version put
            // may-duck on the global context, which would also have made
            // the BGM duck during calls instead of pausing.)
            audioFocus: AndroidAudioFocus.gain,
          ),
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.playback,
            options: const {AVAudioSessionOptions.mixWithOthers},
          ),
        ),
      );
    } catch (e) {
      if (kDebugMode) print("AudioContext initialization error: $e");
    }

    await _bgmPlayer.setReleaseMode(ReleaseMode.loop);
    await _bgmPlayer.setVolume(isMusicEnabled ? musicVolume : 0.0);
  }
  static Future<void> setMusicVolume(double value) async {
    // BUG 8 FIX: never persist an out-of-range volume — see init().
    final safeValue = value.isNaN ? 0.5 : value.clamp(0.0, 1.0);
    musicVolume = safeValue;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('musicVolume', safeValue);

    if (safeValue == 0) {
      isMusicEnabled = false;
      await prefs.setBool('isMusicEnabled', false);
    } else {
      isMusicEnabled = true;
      await prefs.setBool('isMusicEnabled', true);
    }

    await _bgmPlayer.setVolume(isMusicEnabled ? musicVolume : 0.0);
  }
  static Future<void> toggleMute() async {
    if (musicVolume > 0 && isMusicEnabled) {
      await setMusicVolume(0.0);
    } else {
      await setMusicVolume(0.10);
    }
  }
  static String _cleanPath(String fileName) {
    String path = fileName;
    if (path.startsWith('assets/')) {
      path = path.replaceFirst('assets/', '');
    }
    if (!path.startsWith('audio/')) {
      path = 'audio/$path';
    }
    return path;
  }

  static Future<void> playBGM(String soundFileName) async {
    if (!isMusicEnabled) return;
    final finalPath = _cleanPath(soundFileName);
    final alreadyPlaying = _bgmStarted &&
        _currentTrack == finalPath &&
        _bgmPlayer.state == PlayerState.playing;
    if (_bgmStarting && _currentTrack == finalPath) {
      // A start for this track is already in flight (the home screen and a
      // closing voice room both ask for it); a second one would cut it.
      return;
    }
    _currentTrack = finalPath;
    try {
      if (alreadyPlaying) {
        // Never restart a track that is already running: the old stop + play
        // pair cut the music every time a screen asked for the same BGM.
        await _bgmPlayer.setVolume(musicVolume);
        return;
      }
      _bgmStarting = true;
      await _bgmPlayer.setReleaseMode(ReleaseMode.loop);
      await _bgmPlayer.setVolume(musicVolume);
      await _bgmPlayer.play(AssetSource(finalPath));
      _bgmStarted = true;
    } catch (e) {
      _bgmStarted = false;
      if (kDebugMode) print("Error playing BGM: $e");
    } finally {
      _bgmStarting = false;
    }
  }

  /// Browsers block audio that starts without a user gesture, so the BGM can be
  /// requested while it is still not allowed to play. The app calls this on the
  /// first tap so the music starts as soon as the platform lets it.
  static Future<void> retryBgmAfterGesture() async {
    final track = _currentTrack;
    if (track == null || !isMusicEnabled) return;
    if (_bgmPlayer.state == PlayerState.playing) {
      _bgmStarted = true;
      return;
    }
    await playBGM(track);
  }

  /// Brings the background music back. Only the home screen calls this: the
  /// lobby, games and voice rooms keep the music off, and leaving them does
  /// not restart it. Nothing starts while the user is inside a voice room.
  static Future<void> resumeMusic() async {
    if (_voiceRoomDepth > 0) return;
    await playBGM('bg_music.mp3');
  }

  /// A voice room owns the audio, so the background music goes off for as long
  /// as it is open, games started inside it included.
  static Future<void> enterVoiceRoom() async {
    _voiceRoomDepth++;
    await stopMusic();
  }

  static Future<void> exitVoiceRoom() async {
    // Only the home screen brings the music back (it resumes when the screen
    // above it closes); leaving a room never restarts the music by itself.
    if (_voiceRoomDepth > 0) _voiceRoomDepth--;
  }

  static Future<void> stopMusic() async {
    // Clearing the track keeps the gesture retry from starting music again in
    // screens that deliberately stopped it (lobby, game).
    _currentTrack = null;
    _bgmStarted = false;
    try {
      await _bgmPlayer.stop();
    } catch (e) {
      if (kDebugMode) print("Error stopping BGM: $e");
    }
  }

  static Future<void> playSfx(String sfxFileName) async {
    if (!isSfxEnabled) return;
    final sfxPlayer = _nextSfxPlayer();
    // BUG 15: a freshly created pool player must have its own may-duck
    // context applied before it plays, or the first click on that slot
    // would still request the global `gain` focus and kill the BGM.
    final contextReady = _sfxContextReady[sfxPlayer];
    if (contextReady != null) {
      try {
        await contextReady.timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    try {
      // A stuck or failed play must not wedge the slot: bound the wait and
      // reset the player so the next sound on it still works.
      await sfxPlayer
          .play(AssetSource(_cleanPath(sfxFileName)))
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      if (kDebugMode) print("Error playing SFX: $e");
      unawaited(
        sfxPlayer.stop().timeout(
          const Duration(seconds: 2),
          onTimeout: () {},
        ),
      );
    }
  }

  static Future<void> setSfxEnabled(bool value) async {
    isSfxEnabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isSfxEnabled', value);
  }

  static void playSound(String s) {
    playSfx(s);
  }

  /// UI tap click. Same gate and silent-fail behaviour as the other SFX:
  /// respects the SFX toggle ([isSfxEnabled]) and never throws if the
  /// asset is missing — [playSfx] catches and drops the error.
  static void playClick() {
    playSfx('click.mp3');
  }

  /// Plays a pool sound effect at [volume] (0.0..1.0) using the pooled SFX
  /// players so rapid break collisions layer cleanly.
  static Future<void> playPoolSfx(
    String sfxFileName, {
    double volume = 1.0,
  }) async {
    if (!isSfxEnabled) return;
    final sfxPlayer = _nextSfxPlayer();
    final contextReady = _sfxContextReady[sfxPlayer];
    if (contextReady != null) {
      try {
        await contextReady.timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    try {
      await sfxPlayer.setVolume(volume.clamp(0.05, 1.0));
      await sfxPlayer
          .play(AssetSource(_cleanPath(sfxFileName)))
          .timeout(const Duration(seconds: 10));
    } catch (_) {}
  }
}
