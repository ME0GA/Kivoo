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
    return prefs.getString(_cueKey) ?? 'maple';
  }

  Future<void> setSelectedCueId(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cueKey, id);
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
