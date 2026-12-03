import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'app_theme.dart';

import 'weplay.dart';
import 'profile_photo.dart';

/// Player stats and the leaderboard.
///
/// Stats live on the player's own profile doc (users/{uid}) under a `stats`
/// map, so nothing new has to be secured: the existing rules already let a
/// player write their own doc and let any signed-in user read profiles.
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
  /// The real fix is server-verified outcomes; that is out of scope here.
  /// This write is intentionally left as a bare direct write: there is no
  /// existing shared transaction-based stats helper to route it through,
  /// and the callers (UNO, Tile Match, the generic game screen) pass no
  /// game id to dedupe on — the per-game transaction + recent_*_results
  /// dedupe in chess/ludo/racing is the stronger path where a game id
  /// exists. Game flow is unchanged.
  static Future<void> recordCurrentGame({required bool won}) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return;
    try {
      // Nested map on purpose: a dotted key in set() is stored as a literal
      // field name ("stats.points"), which the leaderboard query never sees.
      await _db.collection('users').doc(uid).set(<String, dynamic>{
        'stats': <String, dynamic>{
          'games': FieldValue.increment(1),
          'points': FieldValue.increment(won ? winPoints : playPoints),
          if (won) 'wins': FieldValue.increment(1),
          'updated_at': FieldValue.serverTimestamp(),
        },
      }, SetOptions(merge: true));
    } catch (_) {
      // Stats are a nice extra: a failed write must never break a game.
    }
    // Feed the daily tasks and the season pass from the same event.
    await WePlayService.record(won ? 'win' : 'play');
  }

  /// Saves the player's fastest cleared Tile Match round. Only a board that was
  /// actually cleared counts, so the number is a completion time and never a
  /// time-out. A slower run never overwrites a faster one.
  static Future<void> recordTileMatchTime(int seconds) async {
    if (seconds <= 0) return;
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return;
    try {
      final doc = _db.collection('users').doc(uid);
      await _db.runTransaction((tx) async {
        final snap = await tx.get(doc);
        final data = snap.data();
        final stats = data == null ? null : data['stats'];
        final map = stats is Map ? stats : const <String, dynamic>{};
        final current = map['tile_match_best'];
        final best = current is num ? current.toInt() : 0;
        if (best > 0 && best <= seconds) return;
        tx.set(doc, <String, dynamic>{
          'stats': <String, dynamic>{
            'tile_match_best': seconds,
            'updated_at': FieldValue.serverTimestamp(),
          },
        }, SetOptions(merge: true));
      });
    } catch (_) {
      // A leaderboard time is a nice extra: never break a game over it.
    }
  }

  /// Fastest players first: the leaderboard ranks by the fastest cleared Tile
  /// Match round, least time on top. Players who never cleared a board have no
  /// stats.tile_match_best field, so Firestore leaves them out of this query.
  static Future<List<Map<String, dynamic>>> topFastest({int limit = 20}) async {
    final snapshot = await _db
        .collection('users')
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
  static Future<List<Map<String, dynamic>>> topPlayers({int limit = 20}) async {
    final snapshot = await _db
        .collection('users')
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
  bool _fastMode = true;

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
              ? const Center(
                  child: CircularProgressIndicator(color: KivooTheme.glassViolet),
                )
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
                            name: row['name'].toString(),
                            size: 34,
                            background: KivooTheme.panelPurple,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  row['name'].toString(),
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

