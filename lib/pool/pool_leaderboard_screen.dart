import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../config/app_theme.dart';
import 'pool_shell.dart';
import '../services/sound_manager.dart';
import 'pool_friends_screen.dart';
import 'pool_leaderboard.dart';
import 'pool_leaderboard_cubit.dart';
import 'pool_profile_cubit.dart';
import 'pool_leaderboard_online.dart';

/// Leaderboards: tabs My League / Friends / Country / World / Clubs.
///
/// STAGE 2 is a LOCAL PREVIEW: the ladder is generated deterministically
/// around the player's trophies, and the screen says so. The live ladder
/// (real players, friends, country/world rankings, club leagues)
/// arrives with the server in stage 3.
///
/// Audit item 26 pieces built here: league perks (see
/// [PoolLeagueBonus]), the weekly reset countdown, the info + last-week
/// results buttons, Friends-tab rows with Challenge buttons (opening
/// [PoolFriendsScreen]), the Club Leagues tab, and rich rank rows
/// (photo/initial avatar, level, flag, club, weekly winnings, prizes).
class PoolLeaderboardScreen extends StatefulWidget {
  const PoolLeaderboardScreen({
    super.key,
    required this.myUid,
    required this.myName,
    required this.currentLanguage,
    required this.isDarkMode,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  @override
  State<PoolLeaderboardScreen> createState() => _PoolLeaderboardScreenState();
}

enum _BoardTab { league, friends, country, world, clubs }

class _PoolLeaderboardScreenState extends State<PoolLeaderboardScreen> {
  final _board = PoolLeaderboardService();
  // Trophies/winnings live in LeaderboardCubit and the level in
  // ProfileCubit (app root); build watches both.
  _BoardTab _tab = _BoardTab.league;
  bool _loading = true;
  DateTime _now = DateTime.now();
  Timer? _ticker;
  Future<List<PoolLadderEntry>>? _friendsFuture;
  Future<List<PoolClubStanding>>? _clubsFuture;

  /// Live World rows from the server (null = offline/failed → keep
  /// the labelled local preview). INTEGRATION (§5): the server returns
  /// ONE global ladder for every scope, so only the World tab goes
  /// live — Country stays on the local preview until the server
  /// filters by country.
  List<PoolLadderEntry>? _liveWorld;
  bool _liveWorldLoading = false;

  /// Fetches the live World ladder once (no-op offline — the adapter
  /// returns null and the preview stays). Safe to call again on tab
  /// switch; the guard prevents parallel fetches.
  Future<void> _fetchLiveWorld() async {
    if (_liveWorldLoading) return;
    _liveWorldLoading = true;
    final rows = await PoolLiveLeaderboard.fetchLiveRows('world');
    if (!mounted) return;
    setState(() {
      _liveWorld = rows;
      _liveWorldLoading = false;
    });
  }

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
          ? en
          : widget.currentLanguage == 'العربية (السعودية)'
              ? sa
              : eg;

  @override
  void initState() {
    super.initState();
    _load();
    // Ticks the weekly-reset countdown once a second.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final board = context.read<LeaderboardCubit>();
    final profile = context.read<ProfileCubit>();
    await board.load();
    await profile.load();
    final trophies = board.state.trophies;
    final winnings = board.state.seasonWinnings;
    final level = profile.state.level;
    await PoolLeagueBonus.refresh();
    _friendsFuture = PoolLeaderboardService.friendsLadder();
    _clubsFuture = PoolLeaderboardService.clubStandings();
    final ladder = PoolLeaderboardService.localLadder(
      myName: widget.myName.isEmpty ? 'Player' : widget.myName,
      myTrophies: trophies,
      myWeeklyWinnings: winnings,
      myLevel: level,
    );
    final myRank = ladder.firstWhere((e) => e.isYou).rank;
    // Archives the finished week the first time the Monday rolls over.
    await _board.archiveWeekIfNeeded(
      rank: myRank,
      trophies: trophies,
      seasonWinnings: winnings,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
    });
    // Live World ladder (integration §5): fetched after the local
    // ladder renders, so an offline server never delays the screen.
    unawaited(_fetchLiveWorld());
  }

  void _openFriends() {
    SoundManager.playClick();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PoolFriendsScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      ),
    );
  }

  Future<void> _showInfo() async {
    SoundManager.playClick();
    final league =
        poolLeagueForTrophies(context.read<LeaderboardCubit>().state.trophies);
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1E1B2E),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KivooTheme.rLg),
          side: const BorderSide(color: Color(0xFF8B5CF6), width: 2),
        ),
        title: Text(
          _tr('إزاي الترتيب بيشتغل؟', 'كيف يعمل الترتيب؟', 'How do leaderboards work?'),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 18,
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _InfoLine(
                title: _tr('الدوريات', 'الدوريات', 'Leagues'),
                body: _tr(
                  'برونزي 0+ • فضي 200+ • ذهبي 500+ • بلاتيني 1000+ كأس. اكسب ماتشات عشان تطلع.',
                  'برونزي 0+ • فضي 200+ • ذهبي 500+ • بلاتيني 1000+ كأس. اربح المباريات لتصعد.',
                  'Bronze 0+ • Silver 200+ • Gold 500+ • Platinum 1000+ trophies. Win matches to climb.',
                ),
              ),
              _InfoLine(
                title: _tr('مميزات الدوري بتاعك', 'مزايا دوريك', 'Your league perks'),
                body:
                    '${league.nameEn}: ${PoolLeagueBonus.perksLabelFor(league.id)}',
              ),
              _InfoLine(
                title: _tr('التصفير الأسبوعي', 'إعادة التعيين الأسبوعية', 'Weekly reset'),
                body: _tr(
                  'الترتيب بيتصفّر كل يوم اتنين الساعة 12 بالليل، وجوايز المراكز الأولى بتتوزع على الفايزين.',
                  'يُعاد تعيين الترتيب كل يوم اثنين الساعة 12 ليلًا، وتُوزَّع جوائز المراكز الأولى على الفائزين.',
                  'The ladder resets every Monday at midnight, and the top-rank prizes go to the winners.',
                ),
              ),
              _InfoLine(
                title: _tr('الترتيب الحقيقي', 'الترتيب الحقيقي', 'The live ladder'),
                body: _tr(
                  'ده ترتيب تجريبي محلي — الترتيب الحقيقي مع لاعبين بجد هيوصل مع الأونلاين.',
                  'هذا ترتيب تجريبي محلي — الترتيب الحقيقي مع لاعبين حقيقيين يصل مع الأونلاين.',
                  'This is a local preview ladder — the live ladder with real players arrives with online play.',
                ),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF8B5CF6),
              foregroundColor: Colors.white,
            ),
            child: Text(
              _tr('تمام', 'حسنًا', 'Got it'),
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showLastWeek() async {
    SoundManager.playClick();
    final last = await _board.lastWeekResult();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1E1B2E),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KivooTheme.rLg),
          side: const BorderSide(color: Color(0xFF8B5CF6), width: 2),
        ),
        title: Text(
          _tr('نتايج الأسبوع اللي فات', 'نتائج الأسبوع الماضي', 'Last week\'s results'),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 18,
          ),
        ),
        content: last == null
            ? Text(
                _tr(
                  'لسه مفيش أسبوع خلص من ساعة ما الميزة دي اتضافت — نتايج أول أسبوع هتظهر هنا بعد أول تصفير يوم اتنين.',
                  'لا يوجد أسبوع مكتمل بعد منذ إضافة هذه الميزة — ستظهر نتائج أول أسبوع هنا بعد أول إعادة تعيين يوم الاثنين.',
                  'No week has finished yet since this was added — the first week\'s results will show here after the first Monday reset.',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 13,
                  height: 1.5,
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _LastWeekLine(
                    label: _tr('الأسبوع', 'الأسبوع', 'Week'),
                    value: last.weekMonday,
                  ),
                  _LastWeekLine(
                    label: _tr('ترتيبك', 'ترتيبك', 'Your rank'),
                    value: '#${last.rank}',
                  ),
                  _LastWeekLine(
                    label: _tr('الكؤوس', 'الكؤوس', 'Trophies'),
                    value: '${last.trophies} 🏆',
                  ),
                  _LastWeekLine(
                    label: _tr('مكاسب الموسم', 'أرباح الموسم', 'Season winnings'),
                    value: '${last.seasonWinnings} 🪙',
                  ),
                  _LastWeekLine(
                    label: _tr('جايزة المركز', 'جائزة المركز', 'Rank prize'),
                    value: last.rank > 0
                        ? poolPrizeLabelForRank(last.rank)
                        : '—',
                  ),
                ],
              ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF8B5CF6),
              foregroundColor: Colors.white,
            ),
            child: Text(
              _tr('تمام', 'حسنًا', 'Got it'),
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final boardState = context.watch<LeaderboardCubit>().state;
    final myLevel = context.watch<ProfileCubit>().state.level;
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final league = poolLeagueForTrophies(boardState.trophies);
    final ladder = PoolLeaderboardService.localLadder(
      myName: widget.myName.isEmpty ? 'Player' : widget.myName,
      myTrophies: boardState.trophies,
      myWeeklyWinnings: boardState.seasonWinnings,
      myLevel: myLevel,
    );
    final myRank = ladder.firstWhere((e) => e.isYou).rank;
    final resetIn = PoolWeeklyReset.nextReset(_now).difference(_now);

    return PoolScreenShell(
      metrics: PoolMetrics.of(context),
      dark: widget.isDarkMode,
      title: _tr('الترتيب', 'الترتيب', 'Leaderboards'),
      onBack: () => Navigator.of(context).pop(),
      trailing: <Widget>[
        IconButton(
          tooltip: _tr('نتايج الأسبوع اللي فات', 'نتائج الأسبوع الماضي', 'Last week results'),
          icon: const Icon(Icons.history_rounded, color: kKitInk),
          onPressed: _showLastWeek,
        ),
        IconButton(
          tooltip: _tr('معلومات', 'معلومات', 'Info'),
          icon: const Icon(Icons.info_outline_rounded, color: kKitInk),
          onPressed: _showInfo,
        ),
      ],
      headerBottom: PoolKitSegmented<int>(
        items: <(int, String)>[
          (0, _boardTabLabel(_BoardTab.league)),
          (1, _boardTabLabel(_BoardTab.friends)),
          (2, _boardTabLabel(_BoardTab.country)),
          (3, _boardTabLabel(_BoardTab.world)),
          (4, _boardTabLabel(_BoardTab.clubs)),
        ],
        selected: _tab.index,
        onSelected: (int i) {
          SoundManager.playClick();
          final _BoardTab tab = _BoardTab.values[i];
          setState(() => _tab = tab);
          if (tab == _BoardTab.world && _liveWorld == null) {
            unawaited(_fetchLiveWorld());
          }
        },
      ),
      panel: PoolPanel.wide,
      showBottomBar: true,
      myUid: widget.myUid,
      myName: widget.myName,
      language: widget.currentLanguage,
      currentDest: 'ranks',
      child: Container(
        color: Colors.transparent,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  // The panel is shorter than this block was composed for,
                  // so the block scrolls instead of overflowing. No
                  // rearrangement: same widgets, same order.
                  Flexible(
                    fit: FlexFit.loose,
                    child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      children: [
                        // ---- League card ----
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF64748B), Color(0xFF38BDF8)],
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                            ),
                            borderRadius:
                                BorderRadius.circular(KivooTheme.rLg),
                          ),
                          child: Row(
                            children: [
                              const Text('🏆', style: TextStyle(fontSize: 30)),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${league.nameEn} League',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 17,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    Text(
                                      _tr(
                                        'ترتيبك #$myRank • ${boardState.trophies} 🏆 • Lv ${myLevel}',
                                        'ترتيبك #$myRank • ${boardState.trophies} 🏆 • Lv ${myLevel}',
                                        'Your rank #$myRank • ${boardState.trophies} 🏆 • Lv ${myLevel}',
                                      ),
                                      style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.85),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _tr(
                                        'مميزات الدوري: ${PoolLeagueBonus.perksLabelFor(league.id)}',
                                        'مزايا الدوري: ${PoolLeagueBonus.perksLabelFor(league.id)}',
                                        'League perks: ${PoolLeagueBonus.perksLabelFor(league.id)}',
                                      ),
                                      style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.9),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        // ---- Reset countdown ----
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: KivooTheme.goldCoin.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: KivooTheme.goldCoin.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Text('⏰', style: TextStyle(fontSize: 16)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _tr(
                                    'الترتيب بيتصفّر بعد: ${PoolWeeklyReset.formatCountdown(resetIn)}',
                                    'إعادة التعيين بعد: ${PoolWeeklyReset.formatCountdown(resetIn)}',
                                    'Leaderboard resets in: ${PoolWeeklyReset.formatCountdown(resetIn)}',
                                  ),
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: KivooTheme.goldCoin.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: KivooTheme.goldCoin.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Text(
                            _tr(
                              'لما مكاسبك في الموسم توصل 3M هتترقّى للبلاتينيوم وتاخد الجايزة الكبرى! (مكاسبك: ${boardState.seasonWinnings})',
                              'عندما تصل أرباحك في الموسم إلى 3M تترقّى للبلاتينيوم وتحصل على الجائزة الكبرى! (أرباحك: ${boardState.seasonWinnings})',
                              'Promote to Platinum League & get the top prize when your winnings reach 3M! (Your winnings: ${boardState.seasonWinnings})',
                            ),
                            style: TextStyle(
                              color: ink,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              height: 1.45,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _tab == _BoardTab.world && _liveWorld != null
                              ? _tr(
                                  'ترتيب حي — لاعبين حقيقيين من السيرفر',
                                  'ترتيب حي — لاعبون حقيقيون من الخادم',
                                  'Live ladder — real players from the server',
                                )
                              : _tr(
                                  'ترتيب تجريبي محلي — الترتيب الحقيقي مع اللاعبين هيوصل مع الأونلاين في المرحلة الجاية',
                                  'ترتيب تجريبي محلي — الترتيب الحقيقي مع اللاعبين يصل مع الأونلاين في المرحلة القادمة',
                                  'Local preview ladder — the live ladder with real players arrives with online play in the next stage',
                                ),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: muted, fontSize: 11),
                        ),
                        const SizedBox(height: 10),
                      ],
                    ),
                  ),
                    ),
                  ),
                  Expanded(child: _buildTabBody(dark, ladder)),
                ],
              ),
      ),
    );
  }

  Widget _buildTabBody(bool dark, List<PoolLadderEntry> ladder) {
    switch (_tab) {
      case _BoardTab.friends:
        return _buildFriendsTab(dark);
      case _BoardTab.clubs:
        return _buildClubsTab(dark);
      case _BoardTab.world:
        // INTEGRATION (§5): live World rows with a Live chip when the
        // server answered; otherwise the labelled local preview.
        final live = _liveWorld;
        if (live == null) return _buildLadderList(dark, ladder);
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Color(0xFF22C55E),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _tr('مباشر', 'مباشر', 'LIVE'),
                    style: const TextStyle(
                      color: Color(0xFF22C55E),
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: _buildLadderList(dark, live)),
          ],
        );
      case _BoardTab.league:
      case _BoardTab.country:
        return _buildLadderList(dark, ladder);
    }
  }

  Widget _buildLadderList(bool dark, List<PoolLadderEntry> rows) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final e = rows[index];
        return _LadderRow(
          dark: dark,
          entry: e,
          highlight: e.isYou,
          weeklyLabel: _tr('هذا الأسبوع', 'هذا الأسبوع', 'this week'),
        );
      },
    );
  }

  Widget _buildFriendsTab(bool dark) {
    return FutureBuilder<List<PoolLadderEntry>>(
      future: _friendsFuture,
      builder: (context, snapshot) {
        final friends = snapshot.data ?? const <PoolLadderEntry>[];
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (friends.isEmpty) {
          return _FriendsEmpty(
            dark: dark,
            tr: _tr,
            onOpenFriends: _openFriends,
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          itemCount: friends.length,
          itemBuilder: (context, index) {
            final e = friends[index];
            return _FriendRow(
              dark: dark,
              entry: e,
              onChallenge: _openFriends,
            );
          },
        );
      },
    );
  }

  Widget _buildClubsTab(bool dark) {
    return FutureBuilder<List<PoolClubStanding>>(
      future: _clubsFuture,
      builder: (context, snapshot) {
        final clubs = snapshot.data ?? const <PoolClubStanding>[];
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (clubs.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('🛡️', style: TextStyle(fontSize: 44)),
                  const SizedBox(height: 12),
                  Text(
                    _tr('لسه مفيش دوري أندية', 'لا يوجد دوري أندية بعد', 'No Club Leagues yet'),
                    style: TextStyle(
                      color: KivooTheme.ink(dark),
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _tr(
                      'دوري الأندية هييجي مع نظام الأندية في المرحلة الجاية — انضم لنادي ونافس مع صحابك!',
                      'يأتي دوري الأندية مع نظام الأندية في المرحلة القادمة — انضم إلى نادٍ ونافس مع أصدقائك!',
                      'Club Leagues arrive with the Clubs system in the next stage — join a club and compete with your friends!',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: KivooTheme.mutedFor(dark),
                      fontSize: 13,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          itemCount: clubs.length,
          itemBuilder: (context, index) {
            final c = clubs[index];
            return _ClubRow(dark: dark, standing: c);
          },
        );
      },
    );
  }

  String _boardTabLabel(_BoardTab tab) {
    switch (tab) {
      case _BoardTab.league:
        return _tr('دوريّ', 'دوريّ', 'My League');
      case _BoardTab.friends:
        return _tr('صحابي', 'أصدقائي', 'Friends');
      case _BoardTab.country:
        return _tr('بلدي', 'بلدي', 'Country');
      case _BoardTab.world:
        return _tr('العالم', 'العالم', 'World');
      case _BoardTab.clubs:
        return _tr('الأندية', 'الأندية', 'Clubs');
    }
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Color(0xFFFACC15),
              fontWeight: FontWeight.w900,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            body,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 13,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _LastWeekLine extends StatelessWidget {
  const _LastWeekLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.7),
                fontSize: 13,
              ),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({
    required this.dark,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final bool dark;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = KivooTheme.accent(dark);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.2)
                : (dark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.black.withValues(alpha: 0.04)),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? accent
                  : (dark
                      ? Colors.white.withValues(alpha: 0.12)
                      : Colors.black.withValues(alpha: 0.08)),
              width: selected ? 2 : 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? accent : KivooTheme.ink(dark),
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

class _LadderRow extends StatelessWidget {
  const _LadderRow({
    required this.dark,
    required this.entry,
    required this.highlight,
    required this.weeklyLabel,
  });

  final bool dark;
  final PoolLadderEntry entry;
  final bool highlight;

  /// "this week" in the screen's language.
  final String weeklyLabel;

  @override
  Widget build(BuildContext context) {
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: highlight
            ? KivooTheme.goldCoin.withValues(alpha: 0.14)
            : (dark
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.black.withValues(alpha: 0.04)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: highlight
              ? KivooTheme.goldCoin
              : (dark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.06)),
          width: highlight ? 2 : 1,
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: Text(
              '#${entry.rank}',
              style: TextStyle(
                color: entry.rank <= 3 ? KivooTheme.goldCoin : ink,
                fontSize: 14,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: highlight
                    ? const [Color(0xFFFACC15), Color(0xFFCA8A04)]
                    : const [Color(0xFF8B5CF6), Color(0xFF5B21B6)],
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              entry.name.isEmpty ? '?' : entry.name[0].toUpperCase(),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ink,
                          fontSize: 14,
                          fontWeight:
                              highlight ? FontWeight.w900 : FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      entry.flag,
                      style: const TextStyle(fontSize: 14),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF8B5CF6).withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Lv ${entry.level}',
                        style: const TextStyle(
                          color: Color(0xFFA78BFA),
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (entry.club.isNotEmpty) '🛡️ ${entry.club}',
                    '${entry.weeklyWinnings} 🪙 $weeklyLabel',
                  ].join('  •  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: muted, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${entry.trophies} 🏆',
                style: TextStyle(
                  color: ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (entry.prizeLabel.isNotEmpty)
                Text(
                  entry.prizeLabel,
                  style: const TextStyle(
                    color: KivooTheme.goldCoin,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A Friends-tab row with a Challenge button (opens the Friends
/// screen, where the challenge flow lives).
class _FriendRow extends StatelessWidget {
  const _FriendRow({
    required this.dark,
    required this.entry,
    required this.onChallenge,
  });

  final bool dark;
  final PoolLadderEntry entry;
  final VoidCallback onChallenge;

  @override
  Widget build(BuildContext context) {
    final ink = KivooTheme.ink(dark);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.06),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: Text(
              '#${entry.rank}',
              style: TextStyle(
                color: ink,
                fontSize: 14,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          Container(
            width: 34,
            height: 34,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [Color(0xFF8B5CF6), Color(0xFF5B21B6)],
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              entry.name.isEmpty ? '?' : entry.name[0].toUpperCase(),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${entry.flag} • Lv ${entry.level} • ${entry.trophies} 🏆',
                  style: TextStyle(
                    color: KivooTheme.mutedFor(dark),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          FilledButton(
            onPressed: onChallenge,
            style: FilledButton.styleFrom(
              backgroundColor: KivooTheme.goldCoin,
              foregroundColor: const Color(0xFF201600),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w900,
              ),
            ),
            child: const Text('⚔️ Challenge'),
          ),
        ],
      ),
    );
  }
}

/// One Club Leagues row.
class _ClubRow extends StatelessWidget {
  const _ClubRow({required this.dark, required this.standing});

  final bool dark;
  final PoolClubStanding standing;

  @override
  Widget build(BuildContext context) {
    final ink = KivooTheme.ink(dark);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.06),
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: Text(
              '#${standing.rank}',
              style: TextStyle(
                color: standing.rank <= 3 ? KivooTheme.goldCoin : ink,
                fontSize: 14,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const Text('🛡️', style: TextStyle(fontSize: 22)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  standing.name,
                  style: TextStyle(
                    color: ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${standing.members} members',
                  style: TextStyle(
                    color: KivooTheme.mutedFor(dark),
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          Text(
            '${standing.trophies} 🏆',
            style: TextStyle(
              color: ink,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _FriendsEmpty extends StatelessWidget {
  const _FriendsEmpty({
    required this.dark,
    required this.tr,
    required this.onOpenFriends,
  });

  final bool dark;
  final String Function(String eg, String sa, String en) tr;
  final VoidCallback onOpenFriends;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('👥', style: TextStyle(fontSize: 44)),
            const SizedBox(height: 12),
            Text(
              tr('لسه مفيش صحاب هنا', 'لا يوجد أصدقاء هنا بعد', 'No friends here yet'),
              style: TextStyle(
                color: KivooTheme.ink(dark),
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              tr(
                'ترتيب صحابك هيظهر لما اللعب مع الصحاب يوصل في المرحلة الجاية — ضيف صحابك من شاشة الصحاب واتحداهم!',
                'يظهر ترتيب أصدقائك عند وصول اللعب مع الأصدقاء في المرحلة القادمة — أضف أصدقاءك من شاشة الأصدقاء وتحدَّهم!',
                'Your friends ladder shows up when With-Friends play arrives in the next stage — add friends from the Friends screen and challenge them!',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: KivooTheme.mutedFor(dark),
                fontSize: 13,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onOpenFriends,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF8B5CF6),
                foregroundColor: Colors.white,
              ),
              child: Text(
                tr('افتح الصحاب 👥', 'افتح الأصدقاء 👥', 'Open Friends 👥'),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
