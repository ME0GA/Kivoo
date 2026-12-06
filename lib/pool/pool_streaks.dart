import 'package:shared_preferences/shared_preferences.dart';

/// Win streaks + the daily-play flame (audit items 17 + 33).
///
/// Two streaks, both local (SharedPreferences):
///
/// - **Win streak** (`currentStreak`): consecutive match wins. A win
///   increments it, a loss resets it to 0, `bestStreak` keeps the
///   all-time best. Fed from [PoolProgress.recordMatchEnd] — exactly
///   once per finished match, never from practice (practice quits
///   return early there).
/// - **Daily streak** (`dailyStreak`): consecutive DAYS with at least
///   one finished match — the flame badge ("🔥 3 days"). One match per
///   day keeps the flame alive; playing again the same day changes
///   nothing; skipping a day resets it to 1 on the next match. The
///   getter returns 0 when the flame has already gone out (last played
///   before yesterday), so the hub never shows a stale flame.
///
/// The profile screen reads these same getters for its streak stats —
/// no second source of truth. (The older `pool_win_streak` keys in
/// [PoolProfileService] are still maintained by `recordMatchStats` and
/// agree with these, because both are fed from the same funnel.)
class PoolStreaks {
  static const _currentKey = 'pool_streak_current';
  static const _bestKey = 'pool_streak_best';
  static const _dailyKey = 'pool_streak_daily';

  /// Last finished-match day, `yyyy-MM-dd`. Exposed (not private) so
  /// tests can simulate "yesterday" / "three days ago" through the
  /// mock SharedPreferences.
  static const String lastPlayedKey = 'pool_streak_last_played';
  static const String dailyStreakKey = 'pool_streak_daily';
  static const String lastPlayedMsKey = 'pool_streak_last_played_ms';

  static String dayKeyFor(DateTime day) =>
      '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  /// Records one finished match. Win: streak +1 (best updated).
  /// Loss: streak reset to 0. Either way the daily flame is updated.
  static Future<void> recordMatch({required bool won}) async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now();
    final today = dayKeyFor(now);
    final yesterday = dayKeyFor(now.subtract(const Duration(days: 1)));
    final lastDay = prefs.getString(lastPlayedKey);

    // Daily flame: same day = no change, yesterday = +1, older = reset.
    var daily = prefs.getInt(_dailyKey) ?? 0;
    if (lastDay == today) {
      // Already played today — the flame is kept, not grown.
    } else if (lastDay == yesterday) {
      daily += 1;
    } else {
      daily = 1;
    }
    await prefs.setInt(_dailyKey, daily);
    await prefs.setString(lastPlayedKey, today);
    await prefs.setInt(lastPlayedMsKey, now.millisecondsSinceEpoch);

    // Win streak: win grows it, loss resets it.
    if (won) {
      final current = (prefs.getInt(_currentKey) ?? 0) + 1;
      await prefs.setInt(_currentKey, current);
      final best = prefs.getInt(_bestKey) ?? 0;
      if (current > best) await prefs.setInt(_bestKey, current);
    } else {
      await prefs.setInt(_currentKey, 0);
    }
  }

  /// Current consecutive-wins streak (0 after a loss / before any win).
  static Future<int> get currentStreak async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_currentKey) ?? 0;
  }

  /// Best consecutive-wins streak ever.
  static Future<int> get bestStreak async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_bestKey) ?? 0;
  }

  /// When the last finished match was played, or null when no match
  /// has ever been recorded.
  static Future<DateTime?> get lastPlayed async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(lastPlayedMsKey);
    if (ms != null) return DateTime.fromMillisecondsSinceEpoch(ms);
    return null;
  }

  /// Consecutive days with at least one finished match — the flame.
  /// 0 when the player has never played, or the flame already went out
  /// (last played before yesterday and no match today).
  static Future<int> get dailyStreak async {
    final prefs = await SharedPreferences.getInstance();
    final lastDay = prefs.getString(lastPlayedKey);
    if (lastDay == null) return 0;
    final now = DateTime.now();
    if (lastDay != dayKeyFor(now) &&
        lastDay != dayKeyFor(now.subtract(const Duration(days: 1)))) {
      return 0; // Flame went out — the next match restarts it at 1.
    }
    return prefs.getInt(_dailyKey) ?? 0;
  }

  /// "🔥 1 day" / "🔥 3 days" — the flame badge text (video: "1 Day").
  static String flameLabel(int dailyStreak) =>
      dailyStreak <= 1 ? '🔥 1 day' : '🔥 $dailyStreak days';
}
