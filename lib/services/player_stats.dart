import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../config/app_theme.dart';

import 'economy_service.dart';
import '../../widgets/profile_photo.dart';
import '../../widgets/skeleton.dart';

/// Player stats and the leaderboard.
///
/// Stats live on the player's own profile doc (users/{uid}) under a `stats`
/// map, and the server mirrors them into `public_profiles/{uid}` (see
/// functions/index.js `mirrorPublicProfile`), so the leaderboard below
/// reads the public copy — `users/{uid}` is owner-only now (S2).
///   stats.games  - games finished
///   stats.wins   - games won
///   stats.points - 10 points per win, 1 point per finished game
class PlayerStats {
  PlayerStats._();

  static const int winPoints = 10;
  static const int playPoints = 1;

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  /// Records the result of the game that just ended for the signed-in player.
  /// KIVOO_SECFIX (S1): `won` is client-declared and untrusted — the caller
  /// decides the outcome, and the points/wins written below (and read back
  /// by the leaderboard in [topPlayers]) are only as honest as the client.
  /// The `recordGameResult` function now validates the payload strictly
  /// (boolean `won`, sane `tileMatchSeconds`, clean game id), rejects
  /// contradictory fields, dedupes by [gameId] where one is sent, and
  /// rate-limits the caller — but it still cannot prove the game happened.
  /// The real fix is server-verified outcomes; that is out of scope here.
  ///
  /// KIVOO_ECONOMY: the write itself moved to the `recordGameResult`
  /// Cloud Function — the rules deny client writes to `stats`, `daily`
  /// and `season`. The function applies the same points (10 per win, 1
  /// per finished game), feeds the daily tasks and the season pass, and
  /// dedupes by [gameId] where the game has one. `game` must be one of
  /// chess / ludo / racing / uno / tilematch / quiz.
  static Future<void> recordCurrentGame({
    required bool won,
    String game = 'quiz',
    String gameId = '',
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return;
    await EconomyService.recordGameResult(
      game: game,
      gameId: gameId,
      won: won,
    );
    // The daily tasks and the season pass are fed by the same server call
    // (recordGameResult), so one finished game counts once.
  }

  /// Saves the player's fastest cleared Tile Match round. Only a board that was
  /// actually cleared counts, so the number is a completion time and never a
  /// time-out. A slower run never overwrites a faster one.
  ///
  /// KIVOO_ECONOMY: runs in the `recordTileMatchTime` Cloud Function —
  /// the rules deny client writes to `stats`.
  ///
  /// KIVOO_FASTEST_DIRECT: two paths, one attempt each. The Cloud Function is
  /// tried first (the trusted path once the project is on Blaze). If it is
  /// missing, fails or times out (6 s), the time is written straight to
  /// Firestore: users/{uid}.stats.tile_match_best and the
  /// public_profiles/{uid} copy the leaderboard reads, same field and shape,
  /// only when faster than what is stored. firestore.rules lets the client
  /// touch that one field only. [tileMatchWritePath] says which path ran:
  /// 'function', 'direct', 'direct-not-faster' or 'direct-failed'.
  static String tileMatchWritePath = 'none';

  static Future<void> recordTileMatchTime(int seconds) async {
    if (seconds <= 0 || seconds > 3600) return;
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return;
    var viaFunction = false;
    try {
      viaFunction = await EconomyService.recordTileMatchTime(seconds)
          .timeout(const Duration(seconds: 6), onTimeout: () => false);
    } catch (_) {
      viaFunction = false;
    }
    if (viaFunction) {
      tileMatchWritePath = 'function';
      debugPrint('KIVOO_FASTEST path=function seconds=$seconds');
      return;
    }
    try {
      final wrote = await _recordTileMatchDirect(uid, seconds);
      tileMatchWritePath = wrote ? 'direct' : 'direct-not-faster';
    } catch (_) {
      tileMatchWritePath = 'direct-failed';
    }
    debugPrint('KIVOO_FASTEST path=$tileMatchWritePath seconds=$seconds');
  }

  static Future<bool> _recordTileMatchDirect(String uid, int seconds) async {
    final userRef = _db.collection('users').doc(uid);
    final pubRef = _db.collection('public_profiles').doc(uid);
    final userSnap = await userRef.get();
    final pubSnap = await pubRef.get();
    int bestOf(Map<String, dynamic>? d) {
      final s = d?['stats'];
      final b = s is Map ? s['tile_match_best'] : null;
      return b is num ? b.toInt() : 0;
    }

    var wrote = false;
    final pubBest = bestOf(pubSnap.data());
    if (pubBest <= 0 || seconds < pubBest) {
      final data = <String, dynamic>{
        'stats': <String, dynamic>{'tile_match_best': seconds},
      };
      if (!pubSnap.exists) {
        // A brand-new public doc still needs a name for the board row.
        final u = userSnap.data();
        final name = u?['username'];
        final pid = u?['player_id'];
        if (name is String && name.isNotEmpty) data['username'] = name;
        if (pid is String && pid.isNotEmpty) data['player_id'] = pid;
      }
      await pubRef.set(data, SetOptions(merge: true));
      wrote = true;
    }
    final userBest = bestOf(userSnap.data());
    if (userSnap.exists && (userBest <= 0 || seconds < userBest)) {
      await userRef.set(<String, dynamic>{
        'stats': <String, dynamic>{'tile_match_best': seconds},
      }, SetOptions(merge: true));
      wrote = true;
    }
    return wrote;
  }

  /// Fastest players first: the leaderboard ranks by the fastest cleared Tile
  /// Match round, least time on top. Players who never cleared a board have no
  /// stats.tile_match_best field, so Firestore leaves them out of this query.
  ///
  /// KIVOO_ECONOMY (S2): reads `public_profiles`, where the server mirrors
  /// the public stats — the `users` collection is owner-only now.
  static Future<List<Map<String, dynamic>>> topFastest({int limit = 20}) async {
    final snapshot = await _db
        .collection('public_profiles')
        .orderBy('stats.tile_match_best')
        .limit(limit)
        .get();
    return snapshot.docs.map((doc) {
      final data = doc.data();
      final stats = data['stats'];
      final map = stats is Map ? stats : const <String, dynamic>{};
      int asInt(dynamic value) => value is num ? value.toInt() : 0;
      final name = (data['username'] ?? '').toString().trim();
      return <String, dynamic>{
        'uid': doc.id,
        'name': name.isEmpty ? 'Player' : name,
        'points': asInt(map['points']),
        'best': asInt(map['tile_match_best']),
        'wins': asInt(map['wins']),
        'games': asInt(map['games']),
      };
    }).toList();
  }

  /// The points board the other games keep: UNO, chess and ludo rank by points
  /// exactly as before. Players who never finished a game have no stats.points
  /// field yet, so Firestore leaves them out of this query.
  ///
  /// KIVOO_ECONOMY (S2): reads `public_profiles`, where the server mirrors
  /// the public stats — the `users` collection is owner-only now.
  static Future<List<Map<String, dynamic>>> topPlayers({int limit = 20}) async {
    final snapshot = await _db
        .collection('public_profiles')
        .orderBy('stats.points', descending: true)
        .limit(limit)
        .get();
    return snapshot.docs.map((doc) {
      final data = doc.data();
      final stats = data['stats'];
      final map = stats is Map ? stats : const <String, dynamic>{};
      int asInt(dynamic value) => value is num ? value.toInt() : 0;
      final name = (data['username'] ?? '').toString().trim();
      return <String, dynamic>{
        'uid': doc.id,
        'name': name.isEmpty ? 'Player' : name,
        'points': asInt(map['points']),
        'best': asInt(map['tile_match_best']),
        'wins': asInt(map['wins']),
        'games': asInt(map['games']),
      };
    }).toList();
  }
}

/// The leaderboard page: fastest Tile Match board first, points board for the
/// other games.
class LeaderboardScreen extends StatefulWidget {
  final String currentLanguage;
  final bool isDarkMode;

  const LeaderboardScreen({
    super.key,
    this.currentLanguage = 'العربية',
    this.isDarkMode = true,
  });

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  bool _loading = true;
  String _error = '';
  List<Map<String, dynamic>> _fastRows = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _rows = <Map<String, dynamic>>[];
  String _myUid = '';

  /// Tile Match opens on the fastest board; the toggle shows the points board
  /// the other three games rank by.
  // BUG 6 FIX (2026-12-05): the leaderboard defaults to ALL games ranked
  // by points. The fastest-time view stays as a secondary toggle.
  bool _fastMode = false;

  List<Map<String, dynamic>> get _shown => _fastMode ? _fastRows : _rows;

  bool get _isArabic => widget.currentLanguage == 'العربية';
  String _t(String ar, String en) => _isArabic ? ar : en;

  /// Fastest time as m:ss, or a dash for a row that has none yet.
  String _bestTime(dynamic value) {
    final int seconds = value is num ? value.toInt() : 0;
    if (seconds <= 0) return '-';
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();
    _myUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    try {
      final fastest = await PlayerStats.topFastest();
      final rows = await PlayerStats.topPlayers();
      if (!mounted) return;
      setState(() {
        _fastRows = fastest;
        _rows = rows;
        _error = '';
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = _t(
          'مش قادرين نجيب الترتيب دلوقتي. حاول تاني.',
          'Could not load the leaderboard right now. Try again.',
        );
        _loading = false;
      });
    }
  }

  Color get _bg => widget.isDarkMode
      ? KivooTheme.bgDark
      : KivooTheme.bgLight;
  Color get _card => widget.isDarkMode
      ? UnoPalette.tableStart
      : Colors.white;
  Color get _text => widget.isDarkMode ? Colors.white : KivooTheme.surfaceDark;
  Color get _muted =>
      widget.isDarkMode ? Colors.white60 : Colors.black54;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: _bg,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          iconTheme: IconThemeData(color: _text),
          title: Text(
            _t(
              _fastMode ? 'الأسرع 🏆' : 'النقاط 🏆',
              _fastMode ? 'Fastest 🏆' : 'Points 🏆',
            ),
            style: TextStyle(color: _text, fontWeight: FontWeight.bold),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => setState(() => _fastMode = !_fastMode),
              child: Text(
                _t(
                  _fastMode ? 'النقاط' : 'الأسرع',
                  _fastMode ? 'Points' : 'Fastest',
                ),
                style: TextStyle(color: _text, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _load,
          child: _loading
              ? const SkeletonList()
              : _error.isNotEmpty
              ? ListView(
                  children: [
                    const SizedBox(height: 120),
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _error,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _muted),
                        ),
                      ),
                    ),
                  ],
                )
              : _shown.isEmpty
              ? ListView(
                  children: [
                    const SizedBox(height: 120),
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _t(
                            'لسه محدش لعب. العب لعبة وكملها وتبقى أول واحد في الترتيب.',
                            'Nobody has finished a game yet. Play one and be first.',
                          ),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _muted),
                        ),
                      ),
                    ),
                  ],
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _shown.length,
                  separatorBuilder: (_, index) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final row = _shown[index];
                    final rank = index + 1;
                    final isMe = row['uid'] == _myUid;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: _card,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isMe
                              ? KivooTheme.glassViolet
                              : Colors.white.withValues(alpha: 0.08),
                          width: isMe ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 34,
                            child: Text(
                              rank == 1
                                  ? '🥇'
                                  : rank == 2
                                  ? '🥈'
                                  : rank == 3
                                  ? '🥉'
                                  : '$rank',
                              style: TextStyle(
                                color: _text,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          UserAvatar(
                            uid: (row['uid'] ?? '').toString(),
                            name: (row['name'] ?? '').toString(),
                            size: 34,
                            background: KivooTheme.panelPurple,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (row['name'] ?? '').toString(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: _text,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _t(
                                    '${row['wins']} فوز من ${row['games']} لعبة',
                                    '${row['wins']} ${row['wins'] == 1 ? 'win' : 'wins'} in ${row['games']} ${row['games'] == 1 ? 'game' : 'games'}',
                                  ),
                                  style: TextStyle(color: _muted, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                _fastMode
                                    ? _bestTime(row['best'])
                                    : '${row['points']}',
                                style: const TextStyle(
                                  color: KivooTheme.violetLight,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                _t(
                                  _fastMode ? 'أسرع وقت' : 'نقطة',
                                  _fastMode ? 'best time' : 'pts',
                                ),
                                style: TextStyle(color: _muted, fontSize: 11),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

