import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../widgets/app_banner.dart';
import 'pool_landscape.dart';import '../services/sound_manager.dart';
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
    this.debugSeeded = false,
    this.debugTab = 0,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// Render/test seams.
  final bool debugSeeded;
  final int debugTab;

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
  Set<int> _claimedMilestones = const <int>{};
  bool _platinumClaimed = false;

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
    if (widget.debugSeeded) {
      _loading = false;
      _tab = _BoardTab.values[widget.debugTab.clamp(0, 4)];
      _claimedMilestones = const <int>{100, 200};
      _friendsFuture = Future<List<PoolLadderEntry>>.value(const []);
      _clubsFuture = Future<List<PoolClubStanding>>.value(const []);
      return;
    }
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
    final claimed = await _board.claimedMilestones();
    final platinum = await _board.platinumPrizeClaimed();
    if (!mounted) return;
    setState(() {
      _claimedMilestones = claimed;
      _platinumClaimed = platinum;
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
        backgroundColor: const Color(0xFF1A1028),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0xFF9B4DFF), width: 1.5),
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
              backgroundColor: const Color(0xFFFFD477),
              foregroundColor: const Color(0xFF201600),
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
        backgroundColor: const Color(0xFF1A1028),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0xFF9B4DFF), width: 1.5),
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
              backgroundColor: const Color(0xFFFFD477),
              foregroundColor: const Color(0xFF201600),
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


  Future<void> _claimMilestone(PoolTrophyMilestone m) async {
    SoundManager.playClick();
    final reward = await _board.claimMilestone(m.trophies);
    if (!mounted) return;
    if (reward == null) return;
    final claimed = await _board.claimedMilestones();
    if (!mounted) return;
    setState(() => _claimedMilestones = claimed);
    AppBanner.show(
      context,
      _tr('خدت جايزة طريق الكؤوس: ${reward.label}',
          'أخذت جائزة طريق الكؤوس: ${reward.label}',
          'Trophy Road reward claimed: ${reward.label}'),
      type: AppBannerType.success,
    );
  }

  Future<void> _claimPlatinum() async {
    SoundManager.playClick();
    final ok = await _board.claimPlatinumPrize();
    if (!mounted || !ok) return;
    setState(() => _platinumClaimed = true);
    AppBanner.show(
      context,
      _tr('خدت جايزة البلاتيني الكبيرة! 🎉',
          'أخذت جائزة البلاتيني الكبيرة! 🎉',
          'Platinum top prize claimed! 🎉'),
      type: AppBannerType.success,
    );
  }

  static const _gold = Color(0xFFFFD477);
  static const _violet = Color(0xFF9B4DFF);
  static const _softWhite = Color(0xFFF3EFFF);

  Widget _panel({required Widget child, EdgeInsets? padding}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: padding ?? const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: child,
        ),
      ),
    );
  }

  String _fmt(int v) => poolFormatCoins(v);

  Color _leagueColor(String id) {
    switch (id) {
      case 'silver':
        return const Color(0xFFC0C8D8);
      case 'gold':
        return _gold;
      case 'platinum':
        return const Color(0xFFB8F1FF);
      default:
        return const Color(0xFFD08A4E);
    }
  }

  @override
  Widget build(BuildContext context) {
    final board = context.watch<LeaderboardCubit>().state;
    final profile = context.watch<ProfileCubit>().state;
    final trophies = widget.debugSeeded ? 640 : board.trophies;
    final winnings = widget.debugSeeded ? 1250000 : board.seasonWinnings;
    final level = widget.debugSeeded ? 12 : profile.level;
    final league = poolLeagueForTrophies(trophies);
    final ladder = PoolLeaderboardService.localLadder(
      myName: widget.myName.isEmpty ? 'Player' : widget.myName,
      myTrophies: trophies,
      myWeeklyWinnings: winnings,
      myLevel: level,
    );
    final myRank = ladder.firstWhere((e) => e.isYou).rank;

    return PoolLandscape(
      isDark: true,
      language: widget.currentLanguage,
      fitToDesignCanvas: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0805),
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Image.asset('assets/hub/bg_plate.png', fit: BoxFit.cover),
            ColoredBox(
              color: const Color(0xFF0B0805).withValues(alpha: 0.34),
            ),
            FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: 1600,
                height: 900,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(36, 26, 36, 26),
                  child: Column(
                    children: <Widget>[
                      _topBar(),
                      const SizedBox(height: 18),
                      Expanded(
                        child: _loading
                            ? _skeleton()
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  SizedBox(
                                    width: 400,
                                    child: _leagueSummary(
                                      league,
                                      trophies,
                                      winnings,
                                      level,
                                      myRank,
                                    ),
                                  ),
                                  const SizedBox(width: 22),
                                  Expanded(child: _boardArea(ladder)),
                                ],
                              ),
                      ),
                      const SizedBox(height: 18),
                      _trophyRoad(trophies),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _topBar() {
    return Row(
      children: <Widget>[
        Material(
          color: const Color(0xFF1A1028).withValues(alpha: 0.86),
          shape: CircleBorder(
            side: BorderSide(color: _violet.withValues(alpha: 0.5)),
          ),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => Navigator.of(context).maybePop(),
            child: const SizedBox(
              width: 54,
              height: 54,
              child: Icon(Icons.arrow_back_rounded, color: _gold, size: 27),
            ),
          ),
        ),
        const SizedBox(width: 18),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'LEADERBOARD',
              style: TextStyle(
                fontFamily: 'Cinzel',
                color: _softWhite,
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: 4,
                height: 1,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _tr('الترتيب والدوريات', 'الترتيب والدوريات',
                  'Rankings & leagues'),
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.6),
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const Spacer(),
        _countdownPill(),
        const SizedBox(width: 14),
        _headerAction(
          Icons.history_rounded,
          _tr('الأسبوع اللي فات', 'الأسبوع الماضي', 'Last week'),
          _showLastWeek,
        ),
        const SizedBox(width: 12),
        _headerAction(
          Icons.info_outline_rounded,
          _tr('معلومات', 'معلومات', 'Info'),
          _showInfo,
        ),
      ],
    );
  }

  Widget _countdownPill() {
    final reset = PoolWeeklyReset.nextReset(_now);
    final left = reset.difference(_now);
    final d = left.inDays;
    final h = left.inHours % 24;
    final m = left.inMinutes % 60;
    final s = left.inSeconds % 60;
    String two(int v) => v.toString().padLeft(2, '0');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xFF140D22).withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _gold.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(Icons.timer_rounded, color: _gold, size: 20),
          const SizedBox(width: 9),
          Text(
            _tr('التصفير بعد', 'إعادة التعيين بعد', 'Reset in'),
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.75),
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 9),
          Text(
            '${d}d ${two(h)}:${two(m)}:${two(s)}',
            style: const TextStyle(
              color: _gold,
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _headerAction(IconData icon, String label, VoidCallback onTap) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, color: _softWhite.withValues(alpha: 0.9), size: 20),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.9),
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---- league summary ----

  Widget _leagueSummary(
    PoolLeague league,
    int trophies,
    int winnings,
    int level,
    int myRank,
  ) {
    final color = _leagueColor(league.id);
    final idx = kPoolLeagues.indexWhere((l) => l.id == league.id);
    final next = idx + 1 < kPoolLeagues.length ? kPoolLeagues[idx + 1] : null;
    final progress = next == null
        ? 1.0
        : ((trophies - league.minTrophies) /
                (next.minTrophies - league.minTrophies))
            .clamp(0.0, 1.0);
    return _panel(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: SingleChildScrollView(
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(alpha: 0.12),
                border: Border.all(color: color, width: 2),
              ),
              child: Icon(Icons.emoji_events_rounded, color: color, size: 34),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _tr(league.nameAr, league.nameAr, league.nameEn),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: color,
              fontSize: 24,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            _tr('دوريك الحالي', 'دوريك الحالي', 'Your league'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.6),
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 13),
          Row(
            children: <Widget>[
              Expanded(
                child: _statBox('#$myRank', _tr('ترتيبك', 'ترتيبك', 'Rank')),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: _statBox(
                    '$trophies', _tr('كأس', 'كأس', 'Trophies')),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: _statBox('$level', _tr('مستوى', 'مستوى', 'Level')),
              ),
            ],
          ),
          const SizedBox(height: 13),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 9,
              backgroundColor: Colors.white.withValues(alpha: 0.10),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            next == null
                ? _tr('وصلت لأعلى دوري!', 'وصلت لأعلى دوري!',
                    'Top league reached!')
                : _tr(
                    'فاضل ${next.minTrophies - trophies} كأس على ${_tr(next.nameAr, next.nameAr, next.nameEn)}',
                    'تبقى ${next.minTrophies - trophies} كأس على ${next.nameAr}',
                    '${next.minTrophies - trophies} trophies to ${next.nameEn}',
                  ),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.7),
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 13),
          Container(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _tr('مميزات دوريك', 'مزايا دوريك', 'League perks'),
                  style: const TextStyle(
                    color: _softWhite,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 9),
                _perkRow(
                  Icons.monetization_on_rounded,
                  _tr(
                      'مضاعف عملات ×${PoolLeagueBonus.coinMultiplierFor(league.id)}',
                      'مضاعف عملات ×${PoolLeagueBonus.coinMultiplierFor(league.id)}',
                      'Coin multiplier ×${PoolLeagueBonus.coinMultiplierFor(league.id)}'),
                ),
                const SizedBox(height: 7),
                _perkRow(
                  Icons.inventory_2_rounded,
                  _tr(
                      'لفّات صناديق إضافية +${PoolLeagueBonus.extraBoxRewardFor(league.id)}',
                      'لفات صناديق إضافية +${PoolLeagueBonus.extraBoxRewardFor(league.id)}',
                      'Extra box rolls +${PoolLeagueBonus.extraBoxRewardFor(league.id)}'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _platinumPrize(winnings),
        ],
        ),
      ),
    );
  }

  Widget _perkRow(IconData icon, String text) {
    return Row(
      children: <Widget>[
        Icon(icon, color: _gold, size: 19),
        const SizedBox(width: 10),
        Text(
          text,
          style: TextStyle(
            color: _softWhite.withValues(alpha: 0.88),
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Widget _statBox(String value, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Column(
        children: <Widget>[
          Text(
            value,
            style: const TextStyle(
              color: _gold,
              fontSize: 22,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.65),
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _platinumPrize(int winnings) {
    const target = PoolLeaderboardService.platinumWinningsTarget;
    final claimable = winnings >= target && !_platinumClaimed;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 15, 18, 15),
      decoration: BoxDecoration(
        color: const Color(0xFFB8F1FF).withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFB8F1FF).withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.diamond_rounded,
                  color: Color(0xFFB8F1FF), size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _tr('جايزة البلاتيني الكبيرة', 'جائزة البلاتيني الكبيرة',
                      'Platinum top prize'),
                  style: const TextStyle(
                    color: _softWhite,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _tr('عصا Kivoo الذهبية + 100 كاش',
                'عصا Kivoo الذهبية + 100 كاش',
                'Kivoo Gold cue + 100 cash'),
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.7),
              fontSize: 13.5,
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: (winnings / target).clamp(0.0, 1.0),
              minHeight: 9,
              backgroundColor: Colors.white.withValues(alpha: 0.10),
              valueColor: const AlwaysStoppedAnimation<Color>(
                  Color(0xFFB8F1FF)),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _platinumClaimed
                ? _tr('استلمتها ✓', 'استلمتها ✓', 'Claimed ✓')
                : '${_fmt(winnings)} / ${_fmt(target)} ${_tr('مكاسب موسم', 'أرباح موسم', 'season winnings')}',
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.75),
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (claimable) ...<Widget>[
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _claimPlatinum,
              style: FilledButton.styleFrom(
                backgroundColor: _gold,
                foregroundColor: const Color(0xFF201600),
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(11),
                ),
              ),
              child: Text(
                _tr('استلم الجايزة', 'استلم الجائزة', 'Claim prize'),
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---- board ----

  Widget _boardArea(List<PoolLadderEntry> ladder) {
    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            _tabChip(_BoardTab.league, _tr('دوريي', 'دوريي', 'My League')),
            const SizedBox(width: 10),
            _tabChip(_BoardTab.friends, _tr('صحابي', 'أصدقائي', 'Friends')),
            const SizedBox(width: 10),
            _tabChip(_BoardTab.country, _tr('بلدي', 'بلدي', 'Country')),
            const SizedBox(width: 10),
            _tabChip(_BoardTab.world, _tr('العالم', 'العالم', 'World')),
            const SizedBox(width: 10),
            _tabChip(_BoardTab.clubs, _tr('النوادي', 'النوادي', 'Clubs')),
            const Spacer(),
            if (_tab == _BoardTab.world && _liveWorld != null)
              _liveBadge(true)
            else if (_tab != _BoardTab.friends && _tab != _BoardTab.clubs)
              _liveBadge(false),
          ],
        ),
        const SizedBox(height: 16),
        Expanded(child: _tabBody(ladder)),
      ],
    );
  }

  Widget _liveBadge(bool live) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: (live ? const Color(0xFF4ADE80) : _violet)
            .withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: (live ? const Color(0xFF4ADE80) : _violet)
              .withValues(alpha: 0.6),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: live ? const Color(0xFF4ADE80) : _violet,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            live
                ? _tr('ترتيب حقيقي', 'ترتيب حقيقي', 'Live')
                : _tr('معاينة محلية', 'معاينة محلية', 'Local preview'),
            style: TextStyle(
              color: live ? const Color(0xFF4ADE80) : _violet,
              fontSize: 13.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabChip(_BoardTab tab, String label) {
    final active = _tab == tab;
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
      decoration: BoxDecoration(
        color: active
            ? Colors.white.withValues(alpha: 0.10)
            : const Color(0xFF140D22).withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: active ? _gold : Colors.white.withValues(alpha: 0.16),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: active ? _gold : _softWhite.withValues(alpha: 0.85),
          fontSize: 15.5,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () {
          SoundManager.playClick();
          setState(() => _tab = tab);
          if (tab == _BoardTab.world) unawaited(_fetchLiveWorld());
        },
        child: active
            ? ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                  child: content,
                ),
              )
            : content,
      ),
    );
  }

  Widget _tabBody(List<PoolLadderEntry> ladder) {
    switch (_tab) {
      case _BoardTab.league:
      case _BoardTab.country:
        return _ladderList(ladder);
      case _BoardTab.world:
        if (_liveWorldLoading && _liveWorld == null) {
          return const Center(
            child: CircularProgressIndicator(color: _gold),
          );
        }
        return _ladderList(_liveWorld ?? ladder);
      case _BoardTab.friends:
        return FutureBuilder<List<PoolLadderEntry>>(
          future: _friendsFuture,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(
                child: CircularProgressIndicator(color: _gold),
              );
            }
            final rows = snap.data ?? const <PoolLadderEntry>[];
            if (rows.isEmpty) {
              return _emptyState(
                Icons.group_off_rounded,
                _tr('ترتيب الصحاب لسه جاي', 'ترتيب الأصدقاء قادم',
                    'Friends ranking coming soon'),
                _tr(
                  'مصدر بيانات ترتيب الصحاب لسه مش جاهز — ضيف صحاب من شاشة الصحاب على ما يوصل.',
                  'مصدر بيانات ترتيب الأصدقاء غير جاهز بعد — أضف أصدقاء من شاشة الأصدقاء حتى يصل.',
                  'The friends ranking data source is not ready yet — add friends from the Friends screen meanwhile.',
                ),
                actionLabel: _tr('افتح الصحاب', 'افتح الأصدقاء', 'Open Friends'),
                onAction: _openFriends,
              );
            }
            return _ladderList(rows);
          },
        );
      case _BoardTab.clubs:
        return FutureBuilder<List<PoolClubStanding>>(
          future: _clubsFuture,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(
                child: CircularProgressIndicator(color: _gold),
              );
            }
            final rows = snap.data ?? const <PoolClubStanding>[];
            if (rows.isEmpty) {
              return _emptyState(
                Icons.shield_rounded,
                _tr('دوريات النوادي جاية', 'دوريات النوادي قادمة',
                    'Club Leagues coming'),
                _tr(
                  'ترتيب النوادي هيوصل مع نظام النوادي — لسه مفيش ترتيب حقيقي يتعرض.',
                  'سيصل ترتيب النوادي مع نظام النوادي — لا يوجد ترتيب حقيقي بعد.',
                  'Club standings will arrive with the Clubs system — no real standings yet.',
                ),
              );
            }
            return ListView.separated(
              itemCount: rows.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, i) => _clubRow(rows[i]),
            );
          },
        );
    }
  }

  Widget _emptyState(
    IconData icon,
    String title,
    String body, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Center(
      child: SizedBox(
        width: 560,
        child: _panel(
          padding: const EdgeInsets.fromLTRB(42, 36, 42, 36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, color: _violet, size: 66),
              const SizedBox(height: 20),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: _softWhite,
                  fontSize: 25,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 9),
              Text(
                body,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.7),
                  fontSize: 15.5,
                  height: 1.5,
                ),
              ),
              if (actionLabel != null && onAction != null) ...<Widget>[
                const SizedBox(height: 22),
                FilledButton(
                  onPressed: onAction,
                  style: FilledButton.styleFrom(
                    backgroundColor: _gold,
                    foregroundColor: const Color(0xFF201600),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 30, vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    actionLabel,
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 15.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _ladderList(List<PoolLadderEntry> rows) {
    return ListView.separated(
      itemCount: rows.length,
      separatorBuilder: (_, __) => const SizedBox(height: 9),
      itemBuilder: (context, i) => _ladderRow(rows[i]),
    );
  }

  Widget _ladderRow(PoolLadderEntry e) {
    final top3 = e.rank <= 3;
    final medal = switch (e.rank) {
      1 => _gold,
      2 => const Color(0xFFC0C8D8),
      3 => const Color(0xFFD08A4E),
      _ => null,
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 13, 20, 13),
      decoration: BoxDecoration(
        color: e.isYou
            ? _gold.withValues(alpha: 0.10)
            : const Color(0xFF140D22).withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: e.isYou
              ? _gold
              : top3
                  ? medal!.withValues(alpha: 0.55)
                  : Colors.white.withValues(alpha: 0.12),
          width: e.isYou ? 1.8 : 1,
        ),
      ),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 52,
            child: top3
                ? Icon(Icons.emoji_events_rounded, color: medal, size: 30)
                : Text(
                    '#${e.rank}',
                    style: TextStyle(
                      color: _softWhite.withValues(alpha: 0.65),
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
          ),
          CircleAvatar(
            radius: 24,
            backgroundColor: _violet.withValues(alpha: 0.35),
            child: Text(
              e.name.isEmpty ? '?' : e.name[0].toUpperCase(),
              style: const TextStyle(
                color: _softWhite,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        e.isYou
                            ? '${e.name} (${_tr('إنت', 'أنت', 'You')})'
                            : e.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: e.isYou ? _gold : _softWhite,
                          fontSize: 17.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Text(e.flag, style: const TextStyle(fontSize: 16)),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${_tr('مستوى', 'مستوى', 'Level')} ${e.level}'
                  '${e.club.isEmpty ? '' : ' • ${e.club}'}'
                  ' • ${_fmt(e.weeklyWinnings)} ${_tr('مكاسب الأسبوع', 'أرباح الأسبوع', 'weekly winnings')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _softWhite.withValues(alpha: 0.58),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
          if (e.prizeLabel.isNotEmpty) ...<Widget>[
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: _gold.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: _gold.withValues(alpha: 0.55)),
              ),
              child: Text(
                e.prizeLabel,
                style: const TextStyle(
                  color: _gold,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 18),
          ],
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.emoji_events_rounded, color: _gold, size: 20),
              const SizedBox(width: 6),
              Text(
                '${e.trophies}',
                style: const TextStyle(
                  color: _softWhite,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _clubRow(PoolClubStanding c) {
    return _panel(
      padding: const EdgeInsets.fromLTRB(20, 15, 20, 15),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 52,
            child: Text(
              '#${c.rank}',
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.65),
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const Icon(Icons.shield_rounded, color: _violet, size: 30),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              c.name,
              style: const TextStyle(
                color: _softWhite,
                fontSize: 17.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          Text(
            '${c.members} ${_tr('عضو', 'عضو', 'members')}',
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.6),
              fontSize: 14,
            ),
          ),
          const SizedBox(width: 20),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.emoji_events_rounded, color: _gold, size: 20),
              const SizedBox(width: 6),
              Text(
                '${c.trophies}',
                style: const TextStyle(
                  color: _softWhite,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---- trophy road ----

  (IconData, Color) _rewardArt(PoolTrophyReward r) {
    if (r.coins > 0) return (Icons.monetization_on_rounded, _gold);
    if (r.cash > 0) return (Icons.diamond_rounded, const Color(0xFF7DD3FC));
    if (r.boxId != null) return (Icons.inventory_2_rounded, _violet);
    if (r.cueId != null) return (Icons.sports_baseball_rounded, _gold);
    if (r.tableId != null) return (Icons.table_bar_rounded, _violet);
    if (r.spins > 0) return (Icons.casino_rounded, _violet);
    return (Icons.extension_rounded, _violet);
  }

  Widget _trophyRoad(int trophies) {
    return _panel(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.route_rounded, color: _gold, size: 23),
              const SizedBox(width: 11),
              Text(
                _tr('طريق الكؤوس', 'طريق الكؤوس', 'Trophy Road'),
                style: const TextStyle(
                  color: _softWhite,
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Container(
                    height: 1, color: _gold.withValues(alpha: 0.35)),
              ),
              const SizedBox(width: 16),
              Text(
                '$trophies 🏆',
                style: const TextStyle(
                  color: _gold,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 148,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: kPoolTrophyRoad.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, i) =>
                  _milestone(kPoolTrophyRoad[i], trophies),
            ),
          ),
        ],
      ),
    );
  }

  Widget _milestone(PoolTrophyMilestone m, int trophies) {
    final claimed = _claimedMilestones.contains(m.trophies);
    final reached = trophies >= m.trophies;
    final claimable = reached && !claimed;
    final (icon, color) = _rewardArt(m.reward);
    return SizedBox(
      width: 150,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
        decoration: BoxDecoration(
          color: claimable
              ? _gold.withValues(alpha: 0.12)
              : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: claimable
                ? _gold
                : claimed
                    ? _gold.withValues(alpha: 0.45)
                    : Colors.white.withValues(alpha: 0.12),
            width: claimable ? 1.8 : 1,
          ),
        ),
        child: Column(
          children: <Widget>[
            Icon(
              claimed ? Icons.check_circle_rounded : icon,
              color: reached ? color : _softWhite.withValues(alpha: 0.35),
              size: 26,
            ),
            const SizedBox(height: 5),
            Text(
              m.reward.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: reached
                    ? _softWhite
                    : _softWhite.withValues(alpha: 0.5),
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              '${m.trophies} 🏆',
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.55),
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const Spacer(),
            if (claimable)
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => _claimMilestone(m),
                  style: FilledButton.styleFrom(
                    backgroundColor: _gold,
                    foregroundColor: const Color(0xFF201600),
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                  child: Text(
                    _tr('استلم', 'استلم', 'Claim'),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              )
            else
              Text(
                claimed
                    ? _tr('استلمتها ✓', 'استلمتها ✓', 'Claimed ✓')
                    : _tr('مقفولة', 'مغلقة', 'Locked'),
                style: TextStyle(
                  color: claimed
                      ? _gold
                      : _softWhite.withValues(alpha: 0.45),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _skeleton() {
    Widget bar(double w, double h) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
          ),
        );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          width: 400,
          child: _panel(
            child: Column(
              children: <Widget>[
                bar(104, 104),
                const SizedBox(height: 18),
                bar(180, 26),
                const SizedBox(height: 24),
                bar(340, 60),
                const SizedBox(height: 24),
                bar(340, 90),
              ],
            ),
          ),
        ),
        const SizedBox(width: 22),
        Expanded(
          child: Column(
            children: <Widget>[
              Row(children: <Widget>[
                for (var i = 0; i < 5; i++) ...<Widget>[
                  if (i > 0) const SizedBox(width: 10),
                  bar(130, 46),
                ],
              ]),
              const SizedBox(height: 16),
              for (var i = 0; i < 5; i++) ...<Widget>[
                if (i > 0) const SizedBox(height: 9),
                _panel(
                  padding: const EdgeInsets.all(16),
                  child: Row(children: <Widget>[
                    bar(48, 48),
                    const SizedBox(width: 18),
                    bar(240, 20),
                    const Spacer(),
                    bar(90, 20),
                  ]),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(
              color: Color(0xFFFFD477),
              fontSize: 15,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            body,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 13.5,
              height: 1.5,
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
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.7),
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}
