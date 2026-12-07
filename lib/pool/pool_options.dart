import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import 'pool_engine.dart';

/// The in-game OPTIONS menu (the ⋮ button in the match top bar) and the
/// persisted settings behind it. Shared by the online hall screen
/// ([pool_game_screen.dart]) and the local vs-AI / practice screen
/// ([pool_local_game_screen.dart]).
///
/// - Music / Sound effects: the app's own [SoundManager] switches, the
///   same ones the Settings panel uses (persisted under
///   `isMusicEnabled` / `isSfxEnabled`). Music stays off during a match
///   — Kivoo's rule is music on Home, off in games — so the music
///   switch sets the preference that takes effect when you leave the
///   match; the SFX switch silences pool sounds immediately (clicks and
///   the win/lose jingles both go through [SoundManager.playSfx]).
/// - Vibration: a pool-only flag (`pool_options_vibration`). The app
///   has no haptics anywhere else, so [PoolHaptics] is the only place a
///   buzz can come from — turning this off silences every vibration in
///   the pool world.
/// - Aim guide: a pool-only flag (`pool_options_aim_guide`) for the aim
///   line + ghost-ball preview.
class PoolOptionsService {
  static const _vibrationKey = 'pool_options_vibration';
  static const _aimGuideKey = 'pool_options_aim_guide';

  Future<bool> vibrationEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_vibrationKey) ?? true;
  }

  Future<void> setVibrationEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_vibrationKey, value);
  }

  Future<bool> aimGuideEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_aimGuideKey) ?? true;
  }

  Future<void> setAimGuideEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_aimGuideKey, value);
  }
}

/// Haptics for the pool table, gated by the persisted vibration option.
/// Every call reads the flag first, so the option switch takes effect
/// immediately — no restart, no stale cache.
class PoolHaptics {
  static Future<void> light() async {
    if (!await PoolOptionsService().vibrationEnabled()) return;
    try {
      await HapticFeedback.lightImpact();
    } catch (_) {
      // Web / devices without a vibrator: silently skip.
    }
  }

  static Future<void> medium() async {
    if (!await PoolOptionsService().vibrationEnabled()) return;
    try {
      await HapticFeedback.mediumImpact();
    } catch (_) {
      // Web / devices without a vibrator: silently skip.
    }
  }
}

/// The outcome of forfeiting a match: the forfeiter loses, the other
/// seat wins, reason 'forfeit'. The local screen feeds it into its
/// normal `_endGame` path (with `_pendingSeat` = the forfeiter), so a
/// forfeit banks exactly like any other loss (15 XP, loss payout,
/// −15 trophies) — no free win, no free coins.
PoolShotOutcome poolForfeitOutcome() => PoolShotOutcome(
      foul: false,
      foulReason: null,
      eightPocketed: false,
      shooterWins: false,
      shooterLoses: true,
      endReason: 'forfeit',
      assignedGroup: null,
      opponentGroup: null,
      shooterContinues: false,
      pocketed: const <int>[],
      jumped: const <int>[],
      firstContact: null,
    );

String _trLang(String language, String eg, String sa, String en) =>
    language == 'English'
        ? en
        : language == 'العربية (السعودية)'
            ? sa
            : eg;

/// The in-game options bottom sheet (Kivoo neon dark glass, same shape
/// as the other pool sheets).
///
/// [onAimGuideChanged] fires after the aim-guide switch moves, so the
/// screen can re-read the flag and rebuild the table. [onForfeit] fires
/// after the sheet closes; the caller shows its own confirmation and
/// ends the match (the hall reuses `_leave`, the local screen forfeits
/// to the AI / pops in practice). Hidden while [matchFinished] is true.
///
/// The sheet follows the reference's in-match menu: Leave first with the
/// consequence in the row, then Cues, then the options themselves. Leave
/// being the last row of a settings list was the reason a match had no
/// visible way out.
Future<void> showPoolOptionsSheet(
  BuildContext context, {
  required bool dark,
  required String language,
  required VoidCallback onAimGuideChanged,
  required VoidCallback onForfeit,
  VoidCallback? onChangeCue,
  required bool matchFinished,
}) async {
  SoundManager.playClick();
  final options = PoolOptionsService();
  var musicOn = SoundManager.isMusicEnabled;
  var sfxOn = SoundManager.isSfxEnabled;
  var vibrationOn = await options.vibrationEnabled();
  var aimGuideOn = await options.aimGuideEnabled();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) {
      final ink = KivooTheme.ink(dark);
      final muted = KivooTheme.mutedFor(dark);
      String tr(String eg, String sa, String en) =>
          _trLang(language, eg, sa, en);

      Widget switchRow({
        required IconData icon,
        required String title,
        String? subtitle,
        required bool value,
        required ValueChanged<bool> onChanged,
      }) {
        return Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: KivooTheme.violet.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: KivooTheme.violetLight, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: ink,
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle,
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                ],
              ),
            ),
            Switch(
              value: value,
              activeThumbColor: KivooTheme.violet,
              onChanged: onChanged,
            ),
          ],
        );
      }

      return StatefulBuilder(
        builder: (context, setSheetState) {
          return Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheetContext).size.height * 0.85,
            ),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            decoration: BoxDecoration(
              color: dark ? const Color(0xFF14102A) : Colors.white,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 5,
                      decoration: BoxDecoration(
                        color: muted.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Icon(
                        Icons.settings_rounded,
                        color: KivooTheme.violetLight,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        tr('خيارات', 'خيارات', 'Options'),
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w900,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // The reference's in-match menu, in its order: Leave
                  // first, with the consequence stated before the tap,
                  // then the cue collection, then the options. Leave used
                  // to be the last row of a settings sheet, which is not
                  // a way out of a match - it is a trap.
                  if (!matchFinished) ...[
                    Material(
                      color: Colors.transparent,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: Colors.red.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.logout_rounded,
                            color: Colors.redAccent,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          tr('خروج من الماتش', 'خروج من الماتش', 'Leave'),
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontWeight: FontWeight.w900,
                            fontSize: 16,
                          ),
                        ),
                        subtitle: Text(
                          tr(
                            'لو خرجت، الخصم هيكسب الماتش',
                            'لو خرجت، سيفوز الخصم بالمباراة',
                            'Your opponent will win if you leave',
                          ),
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          onForfeit();
                        },
                      ),
                    ),
                    if (onChangeCue != null)
                    Material(
                      color: Colors.transparent,
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: KivooTheme.violet.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.sports_bar_rounded,
                            color: KivooTheme.violetLight,
                            size: 20,
                          ),
                        ),
                        title: Text(
                          tr('العصيان', 'العصي', 'Cues'),
                          style: TextStyle(
                            color: ink,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                        subtitle: Text(
                          tr('غيّر العصاية', 'غيّر العصا', 'Change your cue'),
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                        trailing: Icon(
                          Icons.chevron_right_rounded,
                          color: muted,
                        ),
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          onChangeCue();
                        },
                      ),
                    ),
                    const Divider(height: 20),
                  ],
                  switchRow(
                    icon: Icons.music_note_rounded,
                    title: tr('الموسيقى', 'الموسيقى', 'Music'),
                    subtitle: tr(
                      'بتشتغل في الصفحة الرئيسية — وبتقف جوه الجيم',
                      'تعمل في الصفحة الرئيسية — وتتوقف داخل الجيم',
                      'Plays on Home — off during matches',
                    ),
                    value: musicOn,
                    onChanged: (_) async {
                      // Same as the Settings panel's mute button.
                      await SoundManager.toggleMute();
                      setSheetState(
                        () => musicOn = SoundManager.isMusicEnabled,
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  switchRow(
                    icon: Icons.volume_up_rounded,
                    title: tr('المؤثرات الصوتية', 'المؤثرات الصوتية', 'Sound effects'),
                    subtitle: tr(
                      'صوت الضربات والفوز والخسارة',
                      'صوت الضربات والفوز والخسارة',
                      'Shot, win and lose sounds',
                    ),
                    value: sfxOn,
                    onChanged: (v) async {
                      await SoundManager.setSfxEnabled(v);
                      setSheetState(() => sfxOn = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  switchRow(
                    icon: Icons.vibration_rounded,
                    title: tr('الاهتزاز', 'الاهتزاز', 'Vibration'),
                    subtitle: tr(
                      'اهتزاز خفيف مع كل ضربة وكورة بتدخل',
                      'اهتزاز خفيف مع كل ضربة وكرة تدخل',
                      'A light buzz on every shot and pot',
                    ),
                    value: vibrationOn,
                    onChanged: (v) async {
                      await options.setVibrationEnabled(v);
                      setSheetState(() => vibrationOn = v);
                      if (v) PoolHaptics.light();
                    },
                  ),
                  const SizedBox(height: 10),
                  switchRow(
                    icon: Icons.straight_rounded,
                    title: tr('خط التصويب', 'خط التصويب', 'Aim guide'),
                    subtitle: tr(
                      'خط الأيم والكورة الشبح',
                      'خط التصويب والكرة الشبح',
                      'Aim line + ghost ball',
                    ),
                    value: aimGuideOn,
                    onChanged: (v) async {
                      await options.setAimGuideEnabled(v);
                      setSheetState(() => aimGuideOn = v);
                      onAimGuideChanged();
                    },
                  ),
                  const SizedBox(height: 6),
                  // ListTile paints its ink on the nearest Material
                  // ancestor: without this wrap the sheet's DecoratedBox
                  // hides the splash and the framework asserts (debug).
                  Material(
                    color: Colors.transparent,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: KivooTheme.violet.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.help_outline_rounded,
                          color: KivooTheme.violetLight,
                          size: 20,
                        ),
                      ),
                      title: Text(
                        tr('إزاي تلعب؟', 'كيف تلعب؟', 'How to play'),
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        color: muted,
                      ),
                      onTap: () => showPoolHowToPlaySheet(
                        sheetContext,
                        dark: dark,
                        language: language,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

/// Quick rules sheet (same content as the hub's "How to play" section).
Future<void> showPoolHowToPlaySheet(
  BuildContext context, {
  required bool dark,
  required String language,
}) async {
  SoundManager.playClick();
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) {
      final ink = KivooTheme.ink(dark);
      final muted = KivooTheme.mutedFor(dark);
      String tr(String eg, String sa, String en) =>
          _trLang(language, eg, sa, en);

      Widget row(IconData icon, String text) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: KivooTheme.violet.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: KivooTheme.violetLight, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    text,
                    style: TextStyle(color: ink, fontSize: 14),
                  ),
                ),
              ),
            ],
          ),
        );
      }

      return Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(sheetContext).size.height * 0.85,
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF14102A) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                tr('إزاي تلعب؟', 'كيف تلعب؟', 'How to play'),
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                ),
              ),
              const SizedBox(height: 16),
              row(
                Icons.touch_app_rounded,
                tr(
                  'اسحب عشان توجّه التصويبة',
                  'اسحب للتوجيه',
                  'Drag to aim',
                ),
              ),
              row(
                Icons.swipe_down_alt_rounded,
                tr(
                  'شدّ العصاية لورا وسيبها عشان تضرب',
                  'اسحب العصا للخلف وأفلتها للتسديد',
                  'Pull the cue back and release to shoot',
                ),
              ),
              row(
                Icons.album_rounded,
                tr(
                  'دوس على رسمة كورة الكيو عشان تظبط اللفّة',
                  'اضغط على رسم كرة الكيو لضبط اللفّة',
                  'Tap the cue-ball diagram for spin',
                ),
              ),
              row(
                Icons.groups_rounded,
                tr(
                  'خلّص مجموعتك (سادة أو مخططة) وبعدين الثمانية',
                  'أنهِ مجموعتك (سادة أو مخططة) ثم الثمانية',
                  'Clear your group (solids or stripes), then the 8-ball',
                ),
              ),
              row(
                Icons.warning_amber_rounded,
                tr(
                  'الثمانية بدري = خسارة — والفاول بيدّي الخصم الكورة في إيده',
                  'الثمانية مبكرًا = خسارة — والخطأ يمنح الخصم الكرة في يده',
                  'Early 8-ball = loss — a foul gives the opponent ball in hand',
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

