import 'package:audioplayers/audioplayers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SoundManager {
  static final AudioPlayer _bgmPlayer = AudioPlayer();
  static bool isMusicEnabled = true;
  static bool isSfxEnabled = true;
  static double musicVolume =
      0.5; // 🔊 مستوى الصوت من 0.0 إلى 1.0 (الافتراضي 50%)

  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    isMusicEnabled = prefs.getBool('isMusicEnabled') ?? true;
    isSfxEnabled = prefs.getBool('isSfxEnabled') ?? true;
    musicVolume =
        prefs.getDouble('musicVolume') ?? 0.5; // استرجاع الصوت المحفوظ

    try {
      await AudioPlayer.global.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            stayAwake: true,
            contentType: AndroidContentType.music,
            usageType: AndroidUsageType.media,
            audioFocus: AndroidAudioFocus.gain,
          ),
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.playback,
            options: const {AVAudioSessionOptions.mixWithOthers},
          ),
        ),
      );
    } catch (e) {
      // ignore: avoid_print
      print("AudioContext initialization error: $e");
    }

    await _bgmPlayer.setReleaseMode(ReleaseMode.loop);
    await _bgmPlayer.setVolume(isMusicEnabled ? musicVolume : 0.0);
  }

  // 🔊 دالة تغيير مستوى صوت الموسيقى (من 0.0 إلى 1.0)
  static Future<void> setMusicVolume(double value) async {
    musicVolume = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('musicVolume', value);

    if (value == 0) {
      isMusicEnabled = false;
      await prefs.setBool('isMusicEnabled', false);
    } else {
      isMusicEnabled = true;
      await prefs.setBool('isMusicEnabled', true);
    }

    await _bgmPlayer.setVolume(isMusicEnabled ? musicVolume : 0.0);
  }

  // 🔇/🔊 دالة تبديل الكتم: عند فك الكتم يرجع الصوت 10% (0.10) لو كان 0
  static Future<void> toggleMute() async {
    if (musicVolume > 0 && isMusicEnabled) {
      // كتم الصوت
      await setMusicVolume(0.0);
    } else {
      // فك الكتم وضبطه على 10%
      await setMusicVolume(0.10);
    }
  }

  // ربط الميثود القديمة بالدالة الأساسية عشان الأخطاء تروح
  static void setBGMVolume(double d) {
    setMusicVolume(d);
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
    try {
      final finalPath = _cleanPath(soundFileName);
      await _bgmPlayer.stop();
      await _bgmPlayer.setReleaseMode(ReleaseMode.loop);
      await _bgmPlayer.setVolume(musicVolume); // تطبيق درجة الصوت عند التشغيل
      await _bgmPlayer.play(AssetSource(finalPath));
    } catch (e) {
      // ignore: avoid_print
      print("Error playing BGM: $e");
    }
  }

  static Future<void> stopMusic() async {
    try {
      await _bgmPlayer.stop();
    } catch (e) {
      // ignore: avoid_print
      print("Error stopping BGM: $e");
    }
  }

  static Future<void> playSfx(String sfxFileName) async {
    if (!isSfxEnabled) return;
    try {
      final sfxPlayer = AudioPlayer();
      final finalPath = _cleanPath(sfxFileName);
      await sfxPlayer.play(AssetSource(finalPath));
      sfxPlayer.onPlayerComplete.listen((_) {
        sfxPlayer.dispose();
      });
    } catch (e) {
      // ignore: avoid_print
      print("Error playing SFX: $e");
    }
  }

  static Future<void> toggleSfx(bool value) async {
    isSfxEnabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isSfxEnabled', value);
  }

  static void playSound(String s) {
    playSfx(s);
  }
}
