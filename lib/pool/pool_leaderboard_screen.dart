import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import 'pool_leaderboard.dart';

/// Leaderboards: tabs My League / Friends / Country / World.
///
/// STAGE 2 is a LOCAL PREVIEW: the ladder is generated deterministically
/// around the player's trophies, and the screen says so. The live ladder
/// (real players, friends, country/world rankings) arrives with the
/// server in stage 3.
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

enum _BoardTab { league, friends, country, world }

class _PoolLeaderboardScreenState extends State<PoolLeaderboardScreen> {
  final _board = PoolLeaderboardService();
  _BoardTab _tab = _BoardTab.league;
  int _trophies = 0;
  int _winnings = 0;
  bool _loading = true;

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
  }

  Future<void> _load() async {
    final trophies = await _board.trophies();
    final winnings = await _board.seasonWinnings();
    if (!mounted) return;
    setState(() {
      _trophies = trophies;
      _winnings = winnings;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final league = poolLeagueForTrophies(_trophies);
    final ladder = PoolLeaderboardService.localLadder(
      myName: widget.myName.isEmpty ? 'Player' : widget.myName,
      myTrophies: _trophies,
    );
    final myRank = ladder.firstWhere((e) => e.isYou).rank;

    return Scaffold(
      backgroundColor: KivooTheme.neonBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: ink),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          _tr('الترتيب', 'الترتيب', 'Leaderboards'),
          style: TextStyle(color: ink, fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
      ),
      body: Container(
        decoration: KivooTheme.background(dark),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Padding(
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
                                        'ترتيبك #$myRank • $_trophies 🏆',
                                        'ترتيبك #$myRank • $_trophies 🏆',
                                        'Your rank #$myRank • $_trophies 🏆',
                                      ),
                                      style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.85),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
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
                              'لما مكاسبك في الموسم توصل 3M هتترقّى للبلاتينيوم وتاخد الجايزة الكبرى! (مكاسبك: $_winnings)',
                              'عندما تصل أرباحك في الموسم إلى 3M تترقّى للبلاتينيوم وتحصل على الجائزة الكبرى! (أرباحك: $_winnings)',
                              'Promote to Platinum League & get the top prize when your winnings reach 3M! (Your winnings: $_winnings)',
                            ),
                            style: TextStyle(
                              color: ink,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              height: 1.45,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final tab in _BoardTab.values)
                                Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: _TabChip(
                                    dark: dark,
                                    label: _boardTabLabel(tab),
                                    selected: _tab == tab,
                                    onTap: () {
                                      SoundManager.playClick();
                                      setState(() => _tab = tab);
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _tr(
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
                  Expanded(
                    child: _tab == _BoardTab.friends
                        ? _FriendsEmpty(dark: dark, tr: _tr)
                        : ListView.builder(
                            padding:
                                const EdgeInsets.fromLTRB(16, 0, 16, 24),
                            itemCount: ladder.length,
                            itemBuilder: (context, index) {
                              final e = ladder[index];
                              return _LadderRow(
                                dark: dark,
                                entry: e,
                                highlight: e.isYou,
                              );
                            },
                          ),
                  ),
                ],
              ),
      ),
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
    }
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
  });

  final bool dark;
  final PoolLadderEntry entry;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final ink = KivooTheme.ink(dark);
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
              entry.name.isEmpty
                  ? '?'
                  : entry.name[0].toUpperCase(),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              entry.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: ink,
                fontSize: 14,
                fontWeight: highlight ? FontWeight.w900 : FontWeight.w700,
              ),
            ),
          ),
          Text(
            '${entry.trophies} 🏆',
            style: TextStyle(
              color: KivooTheme.mutedFor(dark),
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
  const _FriendsEmpty({required this.dark, required this.tr});

  final bool dark;
  final String Function(String eg, String sa, String en) tr;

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
                'ترتيب صحابك هيظهر لما اللعب مع الصحاب يوصل في المرحلة الجاية',
                'يظهر ترتيب أصدقائك عند وصول اللعب مع الأصدقاء في المرحلة القادمة',
                'Your friends ladder shows up when With-Friends play arrives in the next stage',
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
}
