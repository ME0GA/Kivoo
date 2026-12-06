import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../services/username_change.dart';
import '../widgets/app_banner.dart';
import 'pool_leaderboard.dart';
import 'pool_pass.dart';
import 'pool_profile.dart';
import 'pool_progress.dart';
import 'pool_social.dart';
import 'pool_social_screen.dart';
import 'pool_widgets.dart';

/// The pool profile screen: profile card (avatar + frame, name, country
/// flag, unique ID, membership badge), stats, and the Trophy Road —
/// the horizontal progress bar with milestone prizes.
///
/// Tapping the name opens the shared Kivoo "change username" dialog
/// (first change free, later changes cost Kivoo coins — existing
/// behaviour, unchanged).
class PoolProfileScreen extends StatefulWidget {
  const PoolProfileScreen({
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
  State<PoolProfileScreen> createState() => _PoolProfileScreenState();
}

class _PoolProfileScreenState extends State<PoolProfileScreen> {
  final _board = PoolLeaderboardService();
  final _social = PoolSocialService();
  final _pass = PoolPassService();
  int _xp = 0;
  int _games = 0;
  int _wins = 0;
  int _trophies = 0;
  int _winnings = 0;
  Set<int> _claimedMilestones = <int>{};
  bool _platinumClaimed = false;
  String _avatarId = 'mega';
  String _frameId = 'none';
  bool _premium = false;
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
    final profile = PoolProfileService();
    final xp = await profile.xp();
    final games = await profile.gamesPlayed();
    final wins = await profile.gamesWon();
    final trophies = await _board.trophies();
    final winnings = await _board.seasonWinnings();
    final claimed = await _board.claimedMilestones();
    final platinum = await _board.platinumPrizeClaimed();
    final avatarId = await _social.equippedAvatarId();
    final frameId = await _social.equippedFrameId();
    final premium = await _pass.hasPremium();
    if (!mounted) return;
    setState(() {
      _xp = xp;
      _games = games;
      _wins = wins;
      _trophies = trophies;
      _winnings = winnings;
      _claimedMilestones = claimed;
      _platinumClaimed = platinum;
      _avatarId = avatarId;
      _frameId = frameId;
      _premium = premium;
      _loading = false;
    });
  }

  Future<void> _onChangeName() async {
    SoundManager.playClick();
    final newName = await showUsernameChangeDialog(
      context,
      uid: widget.myUid,
      currentName: widget.myName,
    );
    if (newName == null || !mounted) return;
    AppBanner.show(
      context,
      _tr('اسمك الجديد: $newName', 'اسمك الجديد: $newName', 'Your new name: $newName'),
      type: AppBannerType.success,
    );
    // The hub reloads the name from the user doc on its next build.
    Navigator.of(context).pop();
  }

  Future<void> _onClaimMilestone(int trophies) async {
    SoundManager.playClick();
    final reward = await _board.claimMilestone(trophies);
    if (reward == null) return;
    final summary = await PoolProgress.grantReward(trophyReward: reward);
    if (!mounted) return;
    AppBanner.show(
      context,
      _tr('استلمت: $summary', 'استلمت: $summary', 'Claimed: $summary'),
      type: AppBannerType.success,
    );
    await _load();
  }

  Future<void> _onClaimPlatinum() async {
    SoundManager.playClick();
    final ok = await _board.claimPlatinumPrize();
    if (!ok) return;
    final summary = await PoolProgress.grantReward(
      trophyReward: const PoolTrophyReward.cue('kivoo_gold'),
    );
    if (!mounted) return;
    AppBanner.show(
      context,
      _tr(
        'جايزة البلاتينيوم: $summary',
        'جائزة البلاتينيوم: $summary',
        'Platinum top prize: $summary',
      ),
      type: AppBannerType.success,
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final level = PoolProfileService.levelForXp(_xp);
    final league = poolLeagueForTrophies(_trophies);
    final avatar = poolAvatarById(_avatarId);
    final frame = poolFrameById(_frameId);
    final shortId = widget.myUid.length > 8
        ? widget.myUid.substring(0, 8).toUpperCase()
        : widget.myUid.toUpperCase();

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
          _tr('بروفايلي', 'ملفي', 'My Profile'),
          style: TextStyle(color: ink, fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
      ),
      body: Container(
        decoration: KivooTheme.background(dark),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  // ---- Profile card ----
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: dark
                          ? Colors.white.withValues(alpha: 0.05)
                          : Colors.black.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(KivooTheme.rXl),
                      border: Border.all(
                        color: dark
                            ? Colors.white.withValues(alpha: 0.10)
                            : Colors.black.withValues(alpha: 0.08),
                      ),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            PoolAvatarDisc(
                              emoji: avatar.emoji,
                              gradient: avatar.gradient,
                              size: 68,
                              ring: frame.ring == Colors.transparent
                                  ? null
                                  : frame.ring,
                              inner: frame.inner == Colors.transparent
                                  ? null
                                  : frame.inner,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: GestureDetector(
                                          onTap: _onChangeName,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  widget.myName.isEmpty
                                                      ? _tr('لاعب', 'لاعب', 'Player')
                                                      : widget.myName,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: ink,
                                                    fontSize: 18,
                                                    fontWeight:
                                                        FontWeight.w900,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              Icon(
                                                Icons.edit_rounded,
                                                size: 15,
                                                color: muted,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '🇪🇬  •  ID: $shortId',
                                    style: TextStyle(
                                      color: muted,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Row(
                                    children: [
                                      _Badge(
                                        text: 'LV $level',
                                        color: KivooTheme.goldCoin,
                                      ),
                                      const SizedBox(width: 6),
                                      _Badge(
                                        text: league.nameEn,
                                        color: const Color(0xFF38BDF8),
                                      ),
                                      if (_premium) ...[
                                        const SizedBox(width: 6),
                                        const _Badge(
                                          text: '👑 Pool Pass',
                                          color: Color(0xFFE879F9),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            _StatCell(
                              dark: dark,
                              label: _tr('ماتشات', 'مباريات', 'Matches'),
                              value: '$_games',
                            ),
                            _StatCell(
                              dark: dark,
                              label: _tr('فوز', 'فوز', 'Wins'),
                              value: '$_wins',
                            ),
                            _StatCell(
                              dark: dark,
                              label: _tr('كؤوس', 'كؤوس', 'Trophies'),
                              value: '$_trophies',
                            ),
                            _StatCell(
                              dark: dark,
                              label: _tr('مكاسب الموسم', 'أرباح الموسم', 'Season wins'),
                              value: _winnings >= 1000000
                                  ? '${(_winnings / 1000000).toStringAsFixed(1)}M'
                                  : _winnings >= 1000
                                      ? '${(_winnings / 1000).toStringAsFixed(1)}K'
                                      : '$_winnings',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // ---- Social collection ----
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        SoundManager.playClick();
                        Navigator.of(context)
                            .push(
                          MaterialPageRoute<void>(
                            builder: (_) => PoolSocialScreen(
                              myUid: widget.myUid,
                              myName: widget.myName,
                              currentLanguage: widget.currentLanguage,
                              isDarkMode: dark,
                            ),
                          ),
                        )
                            .then((_) => _load());
                      },
                      icon: const Icon(Icons.emoji_emotions_rounded),
                      label: Text(
                        _tr(
                          'المجموعة الاجتماعية — أفاتار، إطارات، شات، ستيكرز',
                          'المجموعة الاجتماعية — أفاتار، إطارات، شات، ستيكرز',
                          'Social collection — avatars, frames, chat, stickers',
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ink,
                        side: BorderSide(
                          color: KivooTheme.accent(dark)
                              .withValues(alpha: 0.5),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // ---- Trophy Road ----
                  PoolSectionTitle(
                    dark: dark,
                    title: _tr('طريق الكؤوس', 'طريق الكؤوس', 'Trophy Road'),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _tr(
                      'اكسب ماتشات 1 ضد 1 عشان تجمع كؤوس وتفتح الجوايز!',
                      'اربح مباريات 1 ضد 1 لجمع الكؤوس وفتح الجوائز!',
                      'Win 1 on 1 matches to earn trophies and unlock prizes!',
                    ),
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 132,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: kPoolTrophyRoad.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (context, index) {
                        final m = kPoolTrophyRoad[index];
                        final reached = _trophies >= m.trophies;
                        final claimed = _claimedMilestones.contains(m.trophies);
                        return _MilestoneCard(
                          dark: dark,
                          milestone: m,
                          reached: reached,
                          claimed: claimed,
                          onClaim: () => _onClaimMilestone(m.trophies),
                          claimLabel: _tr('استلم', 'استلم', 'Collect'),
                          claimedLabel: _tr('✓', '✓', '✓'),
                          lockedLabel: '${m.trophies} 🏆',
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 20),

                  // ---- Platinum top prize ----
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF64748B), Color(0xFF38BDF8)],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      ),
                      borderRadius: BorderRadius.circular(KivooTheme.rLg),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _tr(
                            'جايزة البلاتينيوم الكبرى',
                            'جائزة البلاتينيوم الكبرى',
                            'Platinum top prize',
                          ),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _tr(
                            'لما مكاسبك في الموسم توصل 3M هتترقّى للبلاتينيوم وتاخد عصاية Kivoo Gold + 100 💎',
                            'عندما تصل أرباحك في الموسم إلى 3M تترقّى للبلاتينيوم وتحصل على عصا Kivoo Gold + 100 💎',
                            'When your season winnings reach 3M you promote to Platinum and get the Kivoo Gold cue + 100 💎',
                          ),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 12,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: (_winnings /
                                    PoolLeaderboardService
                                        .platinumWinningsTarget)
                                .clamp(0.0, 1.0),
                            minHeight: 8,
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.25),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              Color(0xFFFACC15),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Text(
                              _tr(
                                'مكاسبك: $_winnings / 3,000,000',
                                'أرباحك: $_winnings / 3,000,000',
                                'Your winnings: $_winnings / 3,000,000',
                              ),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Spacer(),
                            SizedBox(
                              height: 30,
                              child: FilledButton(
                                onPressed: _winnings >=
                                            PoolLeaderboardService
                                                .platinumWinningsTarget &&
                                        !_platinumClaimed
                                    ? _onClaimPlatinum
                                    : null,
                                style: FilledButton.styleFrom(
                                  backgroundColor: KivooTheme.goldCoin,
                                  foregroundColor: const Color(0xFF201600),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                  textStyle: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                child: Text(
                                  _platinumClaimed
                                      ? _tr('✓ استلمتها', '✓ استلمتها', '✓ Claimed')
                                      : _tr('استلم', 'استلم', 'Collect'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.dark,
    required this.label,
    required this.value,
  });

  final bool dark;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              color: KivooTheme.ink(dark),
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: KivooTheme.mutedFor(dark),
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

class _MilestoneCard extends StatelessWidget {
  const _MilestoneCard({
    required this.dark,
    required this.milestone,
    required this.reached,
    required this.claimed,
    required this.onClaim,
    required this.claimLabel,
    required this.claimedLabel,
    required this.lockedLabel,
  });

  final bool dark;
  final PoolTrophyMilestone milestone;
  final bool reached;
  final bool claimed;
  final VoidCallback onClaim;
  final String claimLabel;
  final String claimedLabel;
  final String lockedLabel;

  @override
  Widget build(BuildContext context) {
    final claimable = reached && !claimed;
    return Container(
      width: 112,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: claimable
            ? KivooTheme.goldCoin.withValues(alpha: 0.14)
            : (dark
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.black.withValues(alpha: 0.04)),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: claimable
              ? KivooTheme.goldCoin
              : (dark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.black.withValues(alpha: 0.08)),
          width: claimable ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${milestone.trophies} 🏆',
            style: TextStyle(
              color: KivooTheme.ink(dark),
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Text(
              milestone.reward.label,
              style: TextStyle(
                color: KivooTheme.mutedFor(dark),
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 30,
            child: FilledButton(
              onPressed: claimable ? onClaim : null,
              style: FilledButton.styleFrom(
                backgroundColor: claimable
                    ? KivooTheme.goldCoin
                    : Colors.white.withValues(alpha: 0.08),
                foregroundColor: claimable
                    ? const Color(0xFF201600)
                    : KivooTheme.mutedFor(dark),
                padding: EdgeInsets.zero,
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
              child: Text(
                claimed
                    ? claimedLabel
                    : !reached
                        ? lockedLabel
                        : claimLabel,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
