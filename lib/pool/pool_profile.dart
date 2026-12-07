import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_theme.dart';
import 'pool_match.dart';

/// Pool level + XP (stage 1: local only, stored in SharedPreferences).
/// Stage 2/3 sync this to the player profile on Firestore; the local
/// value is the source of truth until then.
///
/// XP awards (stage 1): win vs AI +50, loss vs AI +15, practice 0.
class PoolProfileService {
  static const _xpKey = 'pool_xp';
  static const _gamesKey = 'pool_games_played';
  static const _winsKey = 'pool_games_won';
  static const _cueKey = 'pool_cue_id';

  // --- Player Stats counters (stage 2, LOCAL ONLY) --------------------
  // Lifetime coins earned from finished vs-AI matches (win 200/300,
  // loss 25 consolation — the same winCoins PoolProgress pays out).
  static const _lifetimeWinningsKey = 'pool_lifetime_winnings';

  /// Balls potted by you across finished vs-AI matches.
  static const _ballsPottedKey = 'pool_balls_potted';

  /// Current consecutive-wins streak (resets to 0 on a loss).
  static const _winStreakKey = 'pool_win_streak';

  /// Best consecutive-wins streak ever.
  static const _bestWinStreakKey = 'pool_best_win_streak';

  /// Cheers are a stage 3 (online) feature — the counters exist now so
  /// the profile can show them honestly at 0 until cheering lands.
  static const _cheersReceivedKey = 'pool_cheers_received';
  static const _cheersSentKey = 'pool_cheers_sent';

  /// No tournaments exist yet (stage 3) — always 0, shown with a
  /// "coming soon" note on the profile screen.
  static const _tournamentsWonKey = 'pool_tournaments_won';

  /// Pool country shown on the profile card (flag + code).
  static const _countryKey = 'pool_country_code';
  static const String defaultCountryCode = 'EG';

  /// Pool rename fee in pool cash (💎). The profile change-name dialog
  /// charges this from the pool wallet; the rename itself still goes
  /// through the Kivoo coin ladder (Cloud Function) — see the profile
  /// screen, which checks both balances before charging either.
  static const int renameCashCost = 50;

  /// Countries pickable on the profile (code -> flag + English name).
  static const Map<String, (String, String)> poolCountries =
      <String, (String, String)>{
    'EG': ('🇪🇬', 'Egypt'),
    'SA': ('🇸🇦', 'Saudi Arabia'),
    'AE': ('🇦🇪', 'UAE'),
    'MA': ('🇲🇦', 'Morocco'),
    'US': ('🇺🇸', 'United States'),
    'GB': ('🇬🇧', 'United Kingdom'),
    'FR': ('🇫🇷', 'France'),
    'DE': ('🇩🇪', 'Germany'),
    'BR': ('🇧🇷', 'Brazil'),
    'JP': ('🇯🇵', 'Japan'),
    'IN': ('🇮🇳', 'India'),
    'TR': ('🇹🇷', 'Türkiye'),
  };

  /// Random Kivoo-original pool names for the change-name dice.
  /// Parts are username-safe (English letters only); a 2-digit number
  /// is appended half the time. The profile screen re-rolls until the
  /// name passes [FirebaseDatabaseService] validation.
  static String randomPoolName([math.Random? random]) {
    final r = random ?? math.Random();
    const prefixes = <String>[
      'Neon',
      'Mega',
      'Turbo',
      'Shadow',
      'Golden',
      'Cosmic',
      'Frost',
      'Lucky',
      'Rapid',
      'Silent',
    ];
    const nouns = <String>[
      'Shark',
      'Cue',
      'King',
      'Ace',
      'Star',
      'Panther',
      'Falcon',
      'Wizard',
      'Comet',
      'Rider',
    ];
    final name = prefixes[r.nextInt(prefixes.length)] +
        nouns[r.nextInt(nouns.length)];
    if (r.nextBool()) return '$name${10 + r.nextInt(90)}';
    return name;
  }

  /// Rank title by trophies (Kivoo's mapping — the video shows
  /// "Virtuoso" at the top; the lower titles are Kivoo originals):
  /// <200 Rookie, <500 Skilled, <1000 Expert, else Virtuoso.
  static String rankTitleForTrophies(int trophies) {
    if (trophies < 200) return 'Rookie';
    if (trophies < 500) return 'Skilled';
    if (trophies < 1000) return 'Expert';
    return 'Virtuoso';
  }

  /// Win percentage (0 when no games played yet).
  static double winPercent(int wins, int games) {
    if (games <= 0) return 0;
    return wins / games * 100;
  }

  /// VIP level from VIP Points (PoolVipService): VIP 1 at 0 points,
  /// then +1 level per 1000 points (VIP 2 at 1000, VIP 3 at 2000, …).
  static int vipLevelForPoints(int vipPoints) => 1 + vipPoints ~/ 1000;

  /// VIP Points already banked inside the current VIP level.
  static int vipPointsIntoLevel(int vipPoints) => vipPoints % 1000;

  /// VIP Points needed to reach the next VIP level from [vipPoints].
  static int vipPointsToNextLevel(int vipPoints) =>
      1000 - vipPointsIntoLevel(vipPoints);

  /// XP needed to go from [level] to [level + 1].
  static int xpNeededForLevel(int level) => 100 * level;

  /// Level for a total XP amount. Level 1 starts at 0 XP.
  static int levelForXp(int xp) {
    var level = 1;
    var remaining = xp;
    while (remaining >= xpNeededForLevel(level)) {
      remaining -= xpNeededForLevel(level);
      level++;
    }
    return level;
  }

  /// XP already banked inside the current level.
  static int xpIntoLevel(int xp) {
    var level = 1;
    var remaining = xp;
    while (remaining >= xpNeededForLevel(level)) {
      remaining -= xpNeededForLevel(level);
      level++;
    }
    return remaining;
  }

  /// XP a match result is worth.
  static int xpForResult(PoolMatchResult result) {
    if (result.winnerSeat == -1) return 0;
    return result.youWon ? 50 : 15;
  }

  Future<String> hubThemeId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_hubThemeKey) ?? '';
  }

  Future<void> setHubThemeId(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_hubThemeKey, id);
  }

  Future<int> xp() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_xpKey) ?? 0;
  }

  Future<int> level() async => levelForXp(await xp());

  Future<int> gamesPlayed() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_gamesKey) ?? 0;
  }

  Future<int> gamesWon() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_winsKey) ?? 0;
  }

  Future<int> lifetimeWinnings() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_lifetimeWinningsKey) ?? 0;
  }

  Future<int> ballsPotted() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_ballsPottedKey) ?? 0;
  }

  Future<int> winStreak() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_winStreakKey) ?? 0;
  }

  Future<int> bestWinStreak() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_bestWinStreakKey) ?? 0;
  }

  Future<int> cheersReceived() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_cheersReceivedKey) ?? 0;
  }

  Future<int> cheersSent() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_cheersSentKey) ?? 0;
  }

  Future<int> tournamentsWon() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_tournamentsWonKey) ?? 0;
  }

  Future<String> countryCode() async {
    final prefs = await SharedPreferences.getInstance();
    final code = prefs.getString(_countryKey) ?? defaultCountryCode;
    return poolCountries.containsKey(code) ? code : defaultCountryCode;
  }

  Future<void> setCountryCode(String code) async {
    if (!poolCountries.containsKey(code)) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_countryKey, code);
  }

  /// Banks one finished vs-AI match's Player Stats. Called ONLY from
  /// [PoolProgress.recordMatchEnd] (never from [recordMatch], so the
  /// stats are recorded exactly once per match).
  Future<void> recordMatchStats({
    required bool won,
    required int coinsEarned,
    required int ballsPotted,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      _lifetimeWinningsKey,
      (prefs.getInt(_lifetimeWinningsKey) ?? 0) + coinsEarned,
    );
    await prefs.setInt(
      _ballsPottedKey,
      (prefs.getInt(_ballsPottedKey) ?? 0) + ballsPotted,
    );
    if (won) {
      final streak = (prefs.getInt(_winStreakKey) ?? 0) + 1;
      await prefs.setInt(_winStreakKey, streak);
      final best = prefs.getInt(_bestWinStreakKey) ?? 0;
      if (streak > best) await prefs.setInt(_bestWinStreakKey, streak);
    } else {
      await prefs.setInt(_winStreakKey, 0);
    }
  }

  /// Banks a finished match: records the game and the XP. Returns what
  /// changed so the result screen can celebrate a level-up.
  Future<PoolXpGain> recordMatch(PoolMatchResult result) async {
    final prefs = await SharedPreferences.getInstance();
    final before = prefs.getInt(_xpKey) ?? 0;
    final gain = xpForResult(result);
    final after = before + gain;
    await prefs.setInt(_xpKey, after);
    if (result.winnerSeat != -1) {
      await prefs.setInt(_gamesKey, (prefs.getInt(_gamesKey) ?? 0) + 1);
      if (result.youWon) {
        await prefs.setInt(_winsKey, (prefs.getInt(_winsKey) ?? 0) + 1);
      }
    }
    return PoolXpGain(
      xp: after,
      gained: gain,
      level: levelForXp(after),
      leveledUp: levelForXp(after) > levelForXp(before),
    );
  }

  Future<String> selectedCueId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_cueKey) ?? 'neon_shadow';
  }

  Future<void> setSelectedCueId(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cueKey, id);
  }

  // --- Cue charge ---------------------------------------------------
  //
  // The recording has every cue carrying a charge that drains with each
  // shot and has to be recharged. The economy behind it is not built
  // yet, so this is only the store and the drain: full by default, a
  // step off per shot, never below zero. Nothing here blocks a shot.

  static const String _cueChargePrefix = 'pool_cue_charge_';

  /// The hub's chosen world. Empty means "not chosen yet", and the hub
  /// then falls back to Neon Arena.
  static const String _hubThemeKey = 'pool_hub_theme';

  /// A full charge, in points.
  static const int cueChargeFull = 100;

  /// Charge taken off per shot.
  static const int cueChargePerShot = 2;

  Future<int> cueCharge(String cueId) async {
    final prefs = await SharedPreferences.getInstance();
    final v = prefs.getInt('$_cueChargePrefix$cueId') ?? cueChargeFull;
    return v.clamp(0, cueChargeFull);
  }

  Future<int> drainCueCharge(String cueId, {int by = cueChargePerShot}) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '$_cueChargePrefix$cueId';
    final next =
        ((prefs.getInt(key) ?? cueChargeFull) - by).clamp(0, cueChargeFull);
    await prefs.setInt(key, next);
    return next;
  }

  Future<void> setCueCharge(String cueId, int value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      '$_cueChargePrefix$cueId',
      value.clamp(0, cueChargeFull),
    );
  }
}

/// What [PoolProfileService.recordMatch] returned.
class PoolXpGain {
  const PoolXpGain({
    required this.xp,
    required this.gained,
    required this.level,
    required this.leveledUp,
  });

  final int xp;
  final int gained;
  final int level;
  final bool leveledUp;
}

/// The profile header at the top of the pool world: avatar + name,
/// Kivoo coins (live from the user doc, same pattern as the coin shop)
/// and the pool level with its XP progress bar.
class PoolProfileHeader extends StatelessWidget {
  const PoolProfileHeader({
    super.key,
    required this.myUid,
    required this.myName,
    required this.isDarkMode,
    required this.currentLanguage,
  });

  final String myUid;
  final String myName;
  final bool isDarkMode;
  final String currentLanguage;

  String _tr(String eg, String sa, String en) => currentLanguage == 'English'
      ? en
      : currentLanguage == 'العربية (السعودية)'
          ? sa
          : eg;

  @override
  Widget build(BuildContext context) {
    final dark = isDarkMode;
    final textColor = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final initial = myName.isEmpty
        ? '?'
        : String.fromCharCode(myName.runes.first).toUpperCase();
    return FutureBuilder<int>(
      future: PoolProfileService().xp(),
      builder: (context, xpSnap) {
        final xp = xpSnap.data ?? 0;
        final level = PoolProfileService.levelForXp(xp);
        final into = PoolProfileService.xpIntoLevel(xp);
        final needed = PoolProfileService.xpNeededForLevel(level);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.black.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.08),
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF8B5CF6), Color(0xFF5B21B6)],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.4),
                    width: 1.5,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  initial,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            myName.isEmpty ? _tr('لاعب', 'لاعب', 'Player') : myName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: textColor,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: KivooTheme.goldCoin,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            'LV $level',
                            style: const TextStyle(
                              color: Color(0xFF201600),
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: needed == 0 ? 0 : into / needed,
                        minHeight: 6,
                        backgroundColor:
                            Colors.white.withValues(alpha: 0.12),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          KivooTheme.violet,
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _tr(
                        'بلياردو • $into / $needed XP للمستوى ${level + 1}',
                        'بلياردو • $into / $needed XP للمستوى ${level + 1}',
                        'Pool • $into / $needed XP to level ${level + 1}',
                      ),
                      style: TextStyle(color: muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              _CoinsPill(uid: myUid, dark: dark),
            ],
          ),
        );
      },
    );
  }
}

/// Live coins pill: same read pattern as the coin shop (users/{uid}).
class _CoinsPill extends StatelessWidget {
  const _CoinsPill({required this.uid, required this.dark});

  final String uid;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    if (uid.isEmpty) {
      return _pill(0);
    }
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .snapshots(),
      builder: (context, snap) {
        var coins = 0;
        final data = snap.data?.data();
        if (data != null && data['coins'] is num) {
          coins = (data['coins'] as num).toInt();
        }
        return _pill(coins);
      },
    );
  }

  Widget _pill(int coins) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: KivooTheme.goldCoin.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: KivooTheme.goldCoin.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Text('🪙', style: TextStyle(fontSize: 14)),
          const SizedBox(width: 4),
          Text(
            '$coins',
            style: TextStyle(
              color: dark ? Colors.white : Colors.black87,
              fontSize: 14,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

