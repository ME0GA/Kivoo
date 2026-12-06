import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_boxes.dart';
import 'pool_cues.dart';
import 'pool_cues_screen.dart';
import 'pool_leaderboard_screen.dart';
import 'pool_local_game_screen.dart';
import 'pool_match.dart';
import 'pool_missions.dart';
import 'pool_pass.dart';
import 'pool_piggy_screen.dart';
import 'pool_profile.dart';
import 'pool_profile_screen.dart';
import 'pool_pass_screen.dart';
import 'pool_settings.dart';
import 'pool_settings_screen.dart';
import 'pool_sheets.dart';
import 'pool_shop_screen.dart';
import 'pool_social.dart';
import 'pool_store.dart';
import 'pool_wallet.dart';
import 'pool_widgets.dart';

/// The pool world's home (stage 2): the full hub from the video, in
/// Kivoo's system and colours.
///
/// Top to bottom: top bar (Clubs, profile, Cues, Free Rewards,
/// Leaderboards, Shop, cash + coins, Pool Pass badge with the season
/// countdown), the Piggy Bank banner, the season event banner, five big
/// play buttons (1 on 1, Events, Special, Minigames, With Friends),
/// the Break Now banner, the 3 Victory Box slots, and a short "How to
/// play" section.
///
/// Playable in stage 2: Practice and Play vs AI (inside the 1 on 1
/// button). Online 1v1, Events, Special, Minigames and With-Friends
/// live play are STAGE 3 — their buttons are present but open a
/// clearly-marked coming-soon state, never a fake game.
class PoolHubScreen extends StatefulWidget {
  const PoolHubScreen({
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
  State<PoolHubScreen> createState() => _PoolHubScreenState();
}

class _PoolHubScreenState extends State<PoolHubScreen> {
  final _wallet = PoolWalletService();
  final _pass = PoolPassService();
  final _boxes = PoolBoxesService();
  final _missions = PoolMissionsService();
  final _social = PoolSocialService();
  final _profile = PoolProfileService();

  String _selectedCueId = 'maple';
  int _coins = 0;
  int _cash = 0;
  int _piggy = 0;
  int _xp = 0;
  int _passLevel = 1;
  int _passPointsInto = 0;
  DateTime? _seasonEnds;
  bool _premium = false;
  List<PoolBoxSlot> _slots = const <PoolBoxSlot>[];
  int _claimableMissions = 0;
  String _avatarId = 'mega';
  String _frameId = 'none';
  bool _freeRewardAvailable = false;
  bool _passNotifications = true;
  bool _passClaimable = false;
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
    // The real-money store must be ready before any buy button can be
    // tapped (prices come from the store when it is live).
    PoolStoreService.instance.init();
    _load();
  }

  @override
  void dispose() {
    // Leaving the pool world gives orientation control back to the
    // system (the auto-rotate lock only ever applied to pool screens).
    PoolSettingsService.restoreOrientation();
    super.dispose();
  }

  Future<void> _load() async {
    await _wallet.grantStarterIfNeeded();
    final coins = await _wallet.coins();
    final cash = await _wallet.cash();
    final piggy = await _wallet.piggy();
    final xp = await _profile.xp();
    final cueId = await PoolCueOwnership().equippedId();
    final ends = await _pass.ensureSeasonStarted();
    final points = await _pass.points();
    final premium = await _pass.hasPremium();
    // Pool Pass claimable banner (Settings toggle): a reward is
    // claimable when any reached level is still unclaimed (premium
    // track only counts for premium owners).
    final passNotifications =
        await PoolSettingsService().passNotifications();
    final freeUnclaimed = await _pass.unclaimedLevels(premium: false);
    final premUnclaimed = premium
        ? await _pass.unclaimedLevels(premium: true)
        : const <int>[];
    final passClaimable =
        freeUnclaimed.isNotEmpty || premUnclaimed.isNotEmpty;
    final autoRotate = await PoolSettingsService().autoRotate();
    final slots = await _boxes.slots();
    final missions = await _missions.todaysMissions();
    final avatarId = await _social.equippedAvatarId();
    final frameId = await _social.equippedFrameId();
    final freeAvailable = await poolFreeRewardAvailable();
    if (!mounted) return;
    setState(() {
      _coins = coins;
      _cash = cash;
      _piggy = piggy;
      _xp = xp;
      _selectedCueId = cueId;
      _seasonEnds = ends;
      _passLevel = PoolPassService.levelForPoints(points);
      _passPointsInto = PoolPassService.pointsIntoLevel(points);
      _premium = premium;
      _slots = slots;
      _claimableMissions =
          missions.where((m) => m.claimable).length;
      _avatarId = avatarId;
      _frameId = frameId;
      _freeRewardAvailable = freeAvailable;
      _passNotifications = passNotifications;
      _passClaimable = passClaimable;
      _loading = false;
    });
    // Auto-rotate (Settings): ON allows landscape on pool menus, OFF
    // locks the pool world to portrait. Restored on leaving the pool
    // world (dispose).
    await PoolSettingsService.applyOrientation(autoRotate: autoRotate);
    // Season rollover (once per season end): show the unclaimed
    // rewards popup + the past-season offer.
    await _maybeRollover(points);
  }

  Future<void> _maybeRollover(int pointsBefore) async {
    final levelBefore = PoolPassService.levelForPoints(pointsBefore);
    final unclaimed = await _pass.rolloverIfEnded();
    if (unclaimed == null || !mounted) return;
    final offer = await _pass.pastOfferAvailable();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final ink = KivooTheme.ink(widget.isDarkMode);
        final muted = KivooTheme.mutedFor(widget.isDarkMode);
        return AlertDialog(
          backgroundColor:
              widget.isDarkMode ? const Color(0xFF14102A) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            _tr('الموسم اتغيّر!', 'تغيّر الموسم!', 'The season has changed!'),
            style: TextStyle(color: ink, fontWeight: FontWeight.w900),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _tr(
                  'دي الجوايز اللي مستلمتهاش من الموسم اللي فات:',
                  'هذه الجوائز التي لم تستلمها من الموسم الماضي:',
                  'Here are your unclaimed rewards from last season:',
                ),
                style: TextStyle(color: muted, fontSize: 13),
              ),
              const SizedBox(height: 8),
              if (unclaimed.isEmpty)
                Text(
                  _tr(
                    'مفيش جوايز فاتتك — كنت مستلم كل حاجة 👏',
                    'لا توجد جوائز فاتتك — كنت قد استلمت كل شيء 👏',
                    'No rewards missed — you had claimed everything 👏',
                  ),
                  style: TextStyle(color: ink, fontWeight: FontWeight.w700),
                ),
              for (final r in unclaimed)
                Text('• ${r.label}', style: TextStyle(color: ink)),
              if (offer) ...[
                const SizedBox(height: 12),
                Text(
                  _tr(
                    'الموسم اللي فات خلص! لسه تقدر تاخد جوايز الـ Pool Pass بتاعته بـ ${PoolStoreService.instance.priceLabel(kPoolPastSeasonProduct)} (فلوس حقيقية)',
                    'انتهى الموسم الماضي! ما زلت تستطيع الحصول على جوائز Pool Pass الخاصة به بـ ${PoolStoreService.instance.priceLabel(kPoolPastSeasonProduct)} (أموال حقيقية)',
                    'Last season is over! You can still get its Pool Pass rewards for ${PoolStoreService.instance.priceLabel(kPoolPastSeasonProduct)} (real money)',
                  ),
                  style: TextStyle(color: muted, fontSize: 13),
                ),
              ],
            ],
          ),
          actions: [
            if (offer)
              TextButton(
                onPressed: () async {
                  // Past-season rewards are REAL MONEY only
                  // (EGP 249.99 via the store — same as the pass
                  // screen): the old 150-cash path was removed. The
                  // store marks the offer bought; the rewards granted
                  // are the premium rewards of the levels reached last
                  // season. Before publishing the store reports
                  // unavailable and nothing is granted.
                  final result = await PoolStoreService.instance.buy(
                    kPoolPastSeasonProduct,
                  );
                  if (!mounted) return;
                  switch (result.outcome) {
                    case PoolStoreOutcome.granted:
                      final rewards = await _pass.buyPastSeasonRewards(
                        levelBefore,
                      );
                      for (final r in rewards) {
                        await _grantPassReward(r);
                      }
                      if (!mounted) return;
                      Navigator.of(dialogContext).pop();
                      AppBanner.show(
                        context,
                        _tr(
                          'استلمت جوايز الموسم اللي فات 🎉',
                          'استلمت جوائز الموسم الماضي 🎉',
                          'Claimed last season\'s rewards 🎉',
                        ),
                        type: AppBannerType.success,
                      );
                      await _load();
                    case PoolStoreOutcome.storeUnavailable:
                      Navigator.of(dialogContext).pop();
                      AppBanner.show(
                        context,
                        result.message.isEmpty
                            ? 'Available after publishing — the store is not active yet'
                            : result.message,
                        type: AppBannerType.info,
                      );
                    case PoolStoreOutcome.cancelled:
                    case PoolStoreOutcome.error:
                      AppBanner.show(
                        dialogContext,
                        result.message.isEmpty
                            ? 'Purchase failed'
                            : result.message,
                        type: AppBannerType.error,
                      );
                  }
                },
                child: Text(
                  _tr(
                    'خد جوايز الموسم اللي فات (${PoolStoreService.instance.priceLabel(kPoolPastSeasonProduct)} — فلوس حقيقية)',
                    'احصل على جوائز الموسم الماضي (${PoolStoreService.instance.priceLabel(kPoolPastSeasonProduct)} — أموال حقيقية)',
                    'Get past rewards (${PoolStoreService.instance.priceLabel(kPoolPastSeasonProduct)} — real money)',
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            FilledButton(
              onPressed: () async {
                for (final r in unclaimed) {
                  await _grantPassReward(r);
                }
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
                await _load();
              },
              style: FilledButton.styleFrom(
                backgroundColor: KivooTheme.goldCoin,
                foregroundColor: const Color(0xFF201600),
              ),
              child: Text(
                _tr('كمّل', 'متابعة', 'Continue'),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _grantPassReward(PoolPassReward reward) async {
    // Local grant helper (same shape as PoolProgress.grantReward).
    if (reward.coins > 0) await _wallet.addCoins(reward.coins);
    if (reward.cash > 0) await _wallet.addCash(reward.cash);
    if (reward.cueId != null) {
      await PoolCueOwnership().grant(reward.cueId!);
    }
    if (reward.boxId != null) await _boxes.addBox(reward.boxId!);
  }

  void _startGame(PoolMatchConfig config) {
    SoundManager.playClick();
    Navigator.of(context)
        .push(
      MaterialPageRoute<void>(
        builder: (_) => PoolLocalGameScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
          config: config,
        ),
      ),
    )
        .then((_) => _load());
  }

  void _openScreen(Widget screen) {
    SoundManager.playClick();
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen))
        .then((_) => _load());
  }

  void _onPractice() {
    _startGame(
      PoolMatchConfig(mode: PoolMatchMode.practice, cueId: _selectedCueId),
    );
  }

  void _onPlay1v1() {
    SoundManager.playClick();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final dark = widget.isDarkMode;
        final ink = KivooTheme.ink(dark);
        final muted = KivooTheme.mutedFor(dark);
        var difficulty = PoolDifficulty.normal;
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              decoration: BoxDecoration(
                color: dark ? const Color(0xFF14102A) : Colors.white,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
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
                    _tr('العب 1 ضد 1', 'العب 1 ضد 1', 'Play 1 on 1'),
                    style: TextStyle(
                      color: ink,
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _DifficultyRow(
                    dark: dark,
                    selected: difficulty,
                    onSelect: (d) => setSheetState(() => difficulty = d),
                    easyLabel: _tr('سهل', 'سهل', 'Easy'),
                    normalLabel: _tr('عادي', 'عادي', 'Normal'),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 48,
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _startGame(
                          PoolMatchConfig(
                            mode: PoolMatchMode.vsAi,
                            difficulty: difficulty,
                            cueId: _selectedCueId,
                          ),
                        );
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF22C55E),
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.smart_toy_rounded),
                      label: Text(
                        _tr('العب ضد الكمبيوتر', 'العب ضد الكمبيوتر', 'Play vs AI'),
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        poolComingSoon(
                          context,
                          'اللعب أونلاين 1 ضد 1 جاي في المرحلة الجاية',
                          'اللعب أونلاين 1 ضد 1 قادم في المرحلة القادمة',
                          'Online 1v1 arrives in the next stage',
                          widget.currentLanguage,
                        );
                      },
                      icon: const Icon(Icons.people_rounded),
                      label: Text(
                        _tr(
                          'أونلاين 1 ضد 1 — جاي قريب',
                          'أونلاين 1 ضد 1 — قادم قريبًا',
                          'Online 1v1 — coming soon',
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ink,
                        side: BorderSide(
                          color: dark
                              ? Colors.white.withValues(alpha: 0.2)
                              : Colors.black.withValues(alpha: 0.15),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _onComingSoon(String kind) {
    final titles = <String, (String, String, String, IconData)>{
      'events': (
        _tr('فعاليات', 'فعاليات', 'Events'),
        _tr(
          'فعاليات الموسم (ليالي النيون) هتيجي مع الأونلاين في المرحلة الجاية',
          'فعاليات الموسم (ليالي النيون) تأتي مع الأونلاين في المرحلة القادمة',
          'Season events (Neon Nights) arrive with online play in the next stage',
        ),
        '',
        Icons.celebration_rounded,
      ),
      'special': (
        _tr('مميز', 'مميز', 'Special'),
        _tr(
          'الماتشات الخاصة هتيجي مع الأونلاين في المرحلة الجاية',
          'المباريات الخاصة تأتي مع الأونلاين في المرحلة القادمة',
          'Special matches arrive with online play in the next stage',
        ),
        '',
        Icons.star_rounded,
      ),
      'minigames': (
        _tr('ألعاب صغيرة', 'ألعاب صغيرة', 'Minigames'),
        _tr(
          'الألعاب الصغيرة هتيجي بعد الأونلاين',
          'الألعاب الصغيرة تأتي بعد الأونلاين',
          'Minigames arrive after online play',
        ),
        '',
        Icons.casino_rounded,
      ),
      'friends': (
        _tr('مع صحابك', 'مع أصدقائك', 'With Friends'),
        _tr(
          'تحدي صحابك في ماتشات بلياردو هيوصل مع الأونلاين في المرحلة الجاية',
          'تحدّي أصدقائك في مباريات بلياردو يصل مع الأونلاين في المرحلة القادمة',
          'Challenging friends to pool matches arrives with online play in the next stage',
        ),
        '',
        Icons.group_rounded,
      ),
      'clubs': (
        _tr('النوادي', 'النوادي', 'Clubs'),
        _tr(
          'النوادي هتيجي مع الأونلاين في المرحلة الجاية',
          'النوادي تأتي مع الأونلاين في المرحلة القادمة',
          'Clubs arrive with online play in the next stage',
        ),
        '',
        Icons.groups_rounded,
      ),
      'live': (
        _tr('شاهد مباشر', 'شاهد مباشر', 'Watch Live'),
        _tr(
          'مشاهدة الماتشات مباشرة هتيجي مع الأونلاين في المرحلة الجاية',
          'مشاهدة المباريات مباشرة تأتي مع الأونلاين في المرحلة القادمة',
          'Watching live matches arrives with online play in the next stage',
        ),
        '',
        Icons.live_tv_rounded,
      ),
    };
    final t = titles[kind]!;
    showPoolComingSoonSheet(
      context,
      dark: widget.isDarkMode,
      title: t.$1,
      body: t.$2,
      language: widget.currentLanguage,
      icon: t.$4,
    );
  }

  Future<void> _onFreeRewards() async {
    SoundManager.playClick();
    final granted = await claimPoolFreeReward();
    if (!mounted) return;
    AppBanner.show(
      context,
      granted
          ? _tr(
              'هدية اليوم: +1,000 🪙 🎁',
              'هدية اليوم: +1,000 🪙 🎁',
              'Today\'s gift: +1,000 🪙 🎁',
            )
          : _tr(
              'استلمت هدية النهاردة خلاص — تعال بكرة 🎁',
              'استلمت هدية اليوم بالفعل — عُد غدًا 🎁',
              'Already claimed today\'s gift — come back tomorrow 🎁',
            ),
      type: granted ? AppBannerType.success : AppBannerType.info,
    );
    await _load();
  }

  /// Piggy Bank banner tap: opens the real-money Piggy Bank screen
  /// (break costs EGP 99.99 via the store). The old free-claim path
  /// is gone — no free break anymore.
  void _onPiggyTap() {
    SoundManager.playClick();
    Navigator.of(context)
        .push(
      MaterialPageRoute<void>(
        builder: (_) => PoolPiggyScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      ),
    )
        .then((_) => _load());
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final level = PoolProfileService.levelForXp(_xp);
    final into = PoolProfileService.xpIntoLevel(_xp);
    final needed = PoolProfileService.xpNeededForLevel(level);
    final avatar = poolAvatarById(_avatarId);
    final frame = poolFrameById(_frameId);
    final seasonRemaining = _seasonEnds == null
        ? Duration.zero
        : _seasonEnds!.difference(DateTime.now());
    final piggyFull = _piggy >= PoolWalletService.piggyCap;

    return Scaffold(
      backgroundColor: KivooTheme.neonBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: ink),
          onPressed: () {
            SoundManager.playClick();
            Navigator.of(context).pop();
          },
          tooltip: _tr('رجوع', 'رجوع', 'Back'),
        ),
        title: Text(
          _tr('بلياردو كيفو', 'بلياردو كيفو', 'Kivoo Pool'),
          style: TextStyle(color: ink, fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: Icon(Icons.settings_rounded, color: ink),
            tooltip: _tr('الإعدادات', 'الإعدادات', 'Settings'),
            onPressed: () => _openScreen(
              PoolSettingsScreen(
                myUid: widget.myUid,
                myName: widget.myName,
                currentLanguage: widget.currentLanguage,
                isDarkMode: dark,
              ),
            ),
          ),
        ],
      ),
      body: Container(
        width: double.infinity,
        decoration: KivooTheme.background(dark),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ---- Top bar, row 1: actions ----
                    Row(
                      children: [
                        _TopBarButton(
                          dark: dark,
                          icon: Icons.groups_rounded,
                          label: _tr('نوادي', 'نوادي', 'Clubs'),
                          onTap: () => _onComingSoon('clubs'),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _ProfileChip(
                            dark: dark,
                            avatar: avatar,
                            frame: frame,
                            name: widget.myName,
                            level: level,
                            language: widget.currentLanguage,
                            onTap: () => _openScreen(
                              PoolProfileScreen(
                                myUid: widget.myUid,
                                myName: widget.myName,
                                currentLanguage: widget.currentLanguage,
                                isDarkMode: dark,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _TopBarButton(
                          dark: dark,
                          icon: Icons.sports_rounded,
                          label: _tr('عصيان', 'عصي', 'Cues'),
                          onTap: () => _openScreen(
                            PoolCuesScreen(
                              myUid: widget.myUid,
                              myName: widget.myName,
                              currentLanguage: widget.currentLanguage,
                              isDarkMode: dark,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _TopBarButton(
                          dark: dark,
                          icon: Icons.card_giftcard_rounded,
                          label: _tr('هدايا', 'هدايا', 'Free'),
                          badge: _freeRewardAvailable,
                          onTap: _onFreeRewards,
                        ),
                        const SizedBox(width: 8),
                        _TopBarButton(
                          dark: dark,
                          icon: Icons.leaderboard_rounded,
                          label: _tr('ترتيب', 'ترتيب', 'Ranks'),
                          onTap: () => _openScreen(
                            PoolLeaderboardScreen(
                              myUid: widget.myUid,
                              myName: widget.myName,
                              currentLanguage: widget.currentLanguage,
                              isDarkMode: dark,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _TopBarButton(
                          dark: dark,
                          icon: Icons.store_rounded,
                          label: _tr('متجر', 'متجر', 'Shop'),
                          onTap: () => _openScreen(
                            PoolShopScreen(
                              myUid: widget.myUid,
                              myName: widget.myName,
                              currentLanguage: widget.currentLanguage,
                              isDarkMode: dark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // ---- Top bar, row 2: wallet + pass ----
                    Row(
                      children: [
                        PoolPill(dark: dark, icon: '💎', text: '$_cash',
                            color: const Color(0xFF38BDF8)),
                        const SizedBox(width: 8),
                        PoolPill(dark: dark, icon: '🪙', text: '$_coins'),
                        const Spacer(),
                        _PassBadge(
                          dark: dark,
                          premium: _premium,
                          level: _passLevel,
                          into: _passPointsInto,
                          remaining: seasonRemaining,
                          onTap: () => _openScreen(
                            PoolPassScreen(
                              myUid: widget.myUid,
                              myName: widget.myName,
                              currentLanguage: widget.currentLanguage,
                              isDarkMode: dark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // ---- XP bar ----
                    Row(
                      children: [
                        Text(
                          'LV $level',
                          style: TextStyle(
                            color: KivooTheme.goldCoin,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(5),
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
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '$into / $needed XP',
                          style: TextStyle(color: muted, fontSize: 11),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // ---- Pool Pass reward ready (Settings toggle) ----
                    if (_passNotifications && _passClaimable)
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => _openScreen(
                            PoolPassScreen(
                              myUid: widget.myUid,
                              myName: widget.myName,
                              currentLanguage: widget.currentLanguage,
                              isDarkMode: dark,
                            ),
                          ),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: KivooTheme.goldCoin.withValues(
                                alpha: 0.14,
                              ),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: KivooTheme.goldCoin.withValues(
                                  alpha: 0.55,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Text(
                                  '🎫',
                                  style: TextStyle(fontSize: 20),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _tr(
                                      'في جايزة من الـ Pool Pass جاهزة للاستلام!',
                                      'توجد جائزة من Pool Pass جاهزة للاستلام!',
                                      'A Pool Pass reward is ready to claim!',
                                    ),
                                    style: TextStyle(
                                      color: ink,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  color: muted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (_passNotifications && _passClaimable)
                      const SizedBox(height: 10),

                    // ---- Piggy Bank ----
                    if (_piggy > 0)
                      _PiggyBanner(
                        dark: dark,
                        piggy: _piggy,
                        full: piggyFull,
                        onClaim: _onPiggyTap,
                        fullLabel: _tr(
                          'حصالتك مليانة! دوس عشان تكسرها 🐷',
                          'حصالتك ممتلئة! اضغط لكسرها 🐷',
                          'Your Piggy Bank is FULL! Tap to break it 🐷',
                        ),
                        label: _tr(
                          'الحصالة: $_piggy 🪙 — دوس عشان تكسرها',
                          'الحصالة: $_piggy 🪙 — اضغط لكسرها',
                          'Piggy Bank: $_piggy 🪙 — tap to break it',
                        ),
                      ),
                    if (_piggy > 0) const SizedBox(height: 10),

                    // ---- Season event banner ----
                    _EventBanner(
                      dark: dark,
                      title: _tr(
                        'ليالي النيون — الموسم شغال!',
                        'ليالي النيون — الموسم جارٍ!',
                        'Neon Nights — season live!',
                      ),
                      subtitle: _tr(
                        'المستوى $_passLevel • ينتهي خلال ${poolCountdownText(seasonRemaining)}',
                        'المستوى $_passLevel • ينتهي خلال ${poolCountdownText(seasonRemaining)}',
                        'Level $_passLevel • ends in ${poolCountdownText(seasonRemaining)}',
                      ),
                      onTap: () => _openScreen(
                        PoolPassScreen(
                          myUid: widget.myUid,
                          myName: widget.myName,
                          currentLanguage: widget.currentLanguage,
                          isDarkMode: dark,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // ---- Five big play buttons ----
                    _BigPlayButton(
                      dark: dark,
                      icon: Icons.sports_score_rounded,
                      title: _tr('العب 1 ضد 1', 'العب 1 ضد 1', 'Play 1 on 1'),
                      subtitle: _tr(
                        'ماتش 8-ball ضد الكمبيوتر (أونلاين قريباً)',
                        'مباراة 8-ball ضد الكمبيوتر (أونلاين قريبًا)',
                        '8-ball match vs AI (online soon)',
                      ),
                      gradient: const [Color(0xFF22C55E), Color(0xFF16A34A)],
                      onTap: _onPlay1v1,
                    ),
                    const SizedBox(height: 10),
                    _BigPlayButton(
                      dark: dark,
                      icon: Icons.celebration_rounded,
                      title: _tr('العب الفعاليات', 'العب الفعاليات', 'Play Events'),
                      subtitle: _tr(
                        'فعاليات الموسم — جاية مع الأونلاين',
                        'فعاليات الموسم — قادمة مع الأونلاين',
                        'Season events — arriving with online play',
                      ),
                      gradient: const [Color(0xFF8B5CF6), Color(0xFF6D28D9)],
                      onTap: () => _onComingSoon('events'),
                      soonLabel: _tr('قريباً', 'قريبًا', 'Soon'),
                    ),
                    const SizedBox(height: 10),
                    _BigPlayButton(
                      dark: dark,
                      icon: Icons.star_rounded,
                      title: _tr('العب المميز', 'العب المميز', 'Play Special'),
                      subtitle: _tr(
                        'ماتشات خاصة — جاية مع الأونلاين',
                        'مباريات خاصة — قادمة مع الأونلاين',
                        'Special matches — arriving with online play',
                      ),
                      gradient: const [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
                      onTap: () => _onComingSoon('special'),
                      soonLabel: _tr('قريباً', 'قريبًا', 'Soon'),
                    ),
                    const SizedBox(height: 10),
                    _BigPlayButton(
                      dark: dark,
                      icon: Icons.casino_rounded,
                      title: _tr('العب ألعاب صغيرة', 'العب ألعاب صغيرة', 'Play Minigames'),
                      subtitle: _tr(
                        'ألعاب صغيرة — جاية بعد الأونلاين',
                        'ألعاب صغيرة — قادمة بعد الأونلاين',
                        'Minigames — arriving after online play',
                      ),
                      gradient: const [Color(0xFF14B8A6), Color(0xFF0F766E)],
                      onTap: () => _onComingSoon('minigames'),
                      soonLabel: _tr('قريباً', 'قريبًا', 'Soon'),
                    ),
                    const SizedBox(height: 10),
                    _BigPlayButton(
                      dark: dark,
                      icon: Icons.group_rounded,
                      title: _tr('العب مع صحابك', 'العب مع أصدقائك', 'Play With Friends'),
                      subtitle: _tr(
                        'تحدي صحابك — جاي مع الأونلاين',
                        'تحدّي أصدقائك — قادم مع الأونلاين',
                        'Challenge friends — arriving with online play',
                      ),
                      gradient: const [Color(0xFFF97316), Color(0xFFEA580C)],
                      onTap: () => _onComingSoon('friends'),
                      soonLabel: _tr('قريباً', 'قريبًا', 'Soon'),
                    ),
                    const SizedBox(height: 14),

                    // ---- Break Now + Watch Live ----
                    Row(
                      children: [
                        Expanded(
                          child: _SmallBannerButton(
                            dark: dark,
                            icon: Icons.bolt_rounded,
                            label: _tr('اكسر دلوقتي!', 'اكسر الآن!', 'Break Now!'),
                            onTap: _onPractice,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _SmallBannerButton(
                            dark: dark,
                            icon: Icons.live_tv_rounded,
                            label: _tr('شاهد مباشر', 'شاهد مباشر', 'Watch Live!'),
                            onTap: () => _onComingSoon('live'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // ---- Victory Box slots ----
                    Row(
                      children: [
                        PoolSectionTitle(
                          dark: dark,
                          title: _tr('صناديق النصر', 'صناديق النصر', 'Victory Boxes'),
                        ),
                        const Spacer(),
                        GestureDetector(
                          onTap: () {
                            showPoolMissionsSheet(
                              context,
                              dark: dark,
                              language: widget.currentLanguage,
                              onChanged: _load,
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: KivooTheme.accent(dark)
                                  .withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '🎯 ${_tr('المهام', 'المهام', 'Missions')}',
                                  style: TextStyle(
                                    color: KivooTheme.accent(dark),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (_claimableMissions > 0) ...[
                                  const SizedBox(width: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1,
                                    ),
                                    decoration: const BoxDecoration(
                                      color: Colors.red,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Text(
                                      '$_claimableMissions',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        for (var i = 0; i < PoolBoxesService.slotCount; i++)
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                right: i < PoolBoxesService.slotCount - 1
                                    ? 10
                                    : 0,
                              ),
                              child: _BoxSlotCard(
                                dark: dark,
                                slot: _slots.length > i
                                    ? _slots[i]
                                    : const PoolBoxSlot(),
                                onTap: () {
                                  final slot = _slots.length > i
                                      ? _slots[i]
                                      : const PoolBoxSlot();
                                  if (slot.isEmpty) {
                                    AppBanner.show(
                                      context,
                                      _tr(
                                        'المكان ده فاضي — الصناديق بتيجي من المهام والـ Pool Pass والمتجر',
                                        'هذا المكان فارغ — الصناديق تأتي من المهام وPool Pass والمتجر',
                                        'This slot is empty — boxes come from missions, the Pool Pass and the Shop',
                                      ),
                                      type: AppBannerType.info,
                                    );
                                    return;
                                  }
                                  showPoolBoxSlotSheet(
                                    context,
                                    dark: dark,
                                    language: widget.currentLanguage,
                                    slotIndex: i,
                                    slot: slot,
                                    onChanged: _load,
                                  );
                                },
                                language: widget.currentLanguage,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // ---- How to play ----
                    PoolSectionTitle(
                      dark: dark,
                      title: _tr('إزاي تلعب؟', 'كيف تلعب؟', 'How to play'),
                    ),
                    const SizedBox(height: 10),
                    _HowToRow(
                      dark: dark,
                      icon: Icons.touch_app_rounded,
                      text: _tr(
                        'اسحب عشان توجّه التصويبة',
                        'اسحب للتوجيه',
                        'Drag to aim',
                      ),
                    ),
                    const SizedBox(height: 8),
                    _HowToRow(
                      dark: dark,
                      icon: Icons.swipe_down_alt_rounded,
                      text: _tr(
                        'شدّ العصاية لورا وسيبها عشان تضرب',
                        'اسحب العصا للخلف وأفلتها للتسديد',
                        'Pull the cue back and release to shoot',
                      ),
                    ),
                    const SizedBox(height: 8),
                    _HowToRow(
                      dark: dark,
                      iconWidget: const _CueBallDiagram(),
                      text: _tr(
                        'دوس على رسمة كورة الكيو عشان تظبط اللفّة',
                        'اضغط على رسم كرة الكيو لضبط اللفّة',
                        'Tap the cue-ball diagram for spin',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _tr(
                        'الاقتصاد هنا محلي لحد ما السيرفر يشتغل — الكوينز والكاش والجوايز بتتحفظ على جهازك.',
                        'الاقتصاد هنا محلي حتى يعمل الخادم — العملات والكاش والجوائز تُحفظ على جهازك.',
                        'The economy is local until the server lands — coins, cash and prizes are saved on your device.',
                      ),
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _TopBarButton extends StatelessWidget {
  const _TopBarButton({
    required this.dark,
    required this.icon,
    required this.label,
    required this.onTap,
    this.badge = false,
  });

  final bool dark;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool badge;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.black.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: dark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.black.withValues(alpha: 0.08),
            ),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: KivooTheme.ink(dark), size: 20),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    style: TextStyle(
                      color: KivooTheme.mutedFor(dark),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              if (badge)
                Positioned(
                  top: -4,
                  right: -6,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: Colors.red,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileChip extends StatelessWidget {
  const _ProfileChip({
    required this.dark,
    required this.avatar,
    required this.frame,
    required this.name,
    required this.level,
    required this.language,
    required this.onTap,
  });

  final bool dark;
  final PoolAvatar avatar;
  final PoolAvatarFrame frame;
  final String name;
  final int level;
  final String language;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.black.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: dark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.black.withValues(alpha: 0.08),
            ),
          ),
          child: Row(
            children: [
              PoolAvatarDisc(
                emoji: avatar.emoji,
                gradient: avatar.gradient,
                size: 30,
                ring: frame.ring == Colors.transparent ? null : frame.ring,
                inner: frame.inner == Colors.transparent ? null : frame.inner,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name.isEmpty
                          ? (language == 'English' ? 'Player' : 'لاعب')
                          : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: KivooTheme.ink(dark),
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'LV $level',
                      style: const TextStyle(
                        color: KivooTheme.goldCoin,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PassBadge extends StatelessWidget {
  const _PassBadge({
    required this.dark,
    required this.premium,
    required this.level,
    required this.into,
    required this.remaining,
    required this.onTap,
  });

  final bool dark;
  final bool premium;
  final int level;
  final int into;
  final Duration remaining;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF8B5CF6), Color(0xFFEC4899)],
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: KivooTheme.glow(
              const Color(0xFF8B5CF6),
              alpha: 0.35,
              blur: 12,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                premium ? '👑' : '🎫',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(width: 4),
              Text(
                'Pass LV $level • $into/${PoolPassService.pointsPerLevel} • ${poolCountdownText(remaining)}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PiggyBanner extends StatelessWidget {
  const _PiggyBanner({
    required this.dark,
    required this.piggy,
    required this.full,
    required this.onClaim,
    required this.fullLabel,
    required this.label,
  });

  final bool dark;
  final int piggy;
  final bool full;
  final VoidCallback onClaim;
  final String fullLabel;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onClaim,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: full
                ? KivooTheme.goldCoin.withValues(alpha: 0.18)
                : (dark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.black.withValues(alpha: 0.04)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: full
                  ? KivooTheme.goldCoin
                  : (dark
                      ? Colors.white.withValues(alpha: 0.10)
                      : Colors.black.withValues(alpha: 0.08)),
            ),
          ),
          child: Row(
            children: [
              const Text('🐷', style: TextStyle(fontSize: 22)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  full ? fullLabel : label,
                  style: TextStyle(
                    color: KivooTheme.ink(dark),
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EventBanner extends StatelessWidget {
  const _EventBanner({
    required this.dark,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final bool dark;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF1E1B4B), Color(0xFF6D28D9)],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
            borderRadius: BorderRadius.circular(KivooTheme.rLg),
            boxShadow: KivooTheme.glow(
              const Color(0xFF8B5CF6),
              alpha: 0.3,
              blur: 16,
            ),
          ),
          child: Row(
            children: [
              const Text('🌃', style: TextStyle(fontSize: 26)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.8),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: Colors.white,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BigPlayButton extends StatelessWidget {
  const _BigPlayButton({
    required this.dark,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.gradient,
    required this.onTap,
    this.soonLabel,
  });

  final bool dark;
  final IconData icon;
  final String title;
  final String subtitle;
  final List<Color> gradient;
  final VoidCallback onTap;
  final String? soonLabel;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KivooTheme.rXl),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: gradient,
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
            borderRadius: BorderRadius.circular(KivooTheme.rXl),
            boxShadow: KivooTheme.glow(gradient.first, alpha: 0.35, blur: 20),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.22),
                ),
                child: Icon(icon, color: Colors.white, size: 25),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (soonLabel != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    soonLabel!,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmallBannerButton extends StatelessWidget {
  const _SmallBannerButton({
    required this.dark,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final bool dark;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.black.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: dark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.black.withValues(alpha: 0.08),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: KivooTheme.accent(dark), size: 20),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: KivooTheme.ink(dark),
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DifficultyRow extends StatelessWidget {
  const _DifficultyRow({
    required this.dark,
    required this.selected,
    required this.onSelect,
    required this.easyLabel,
    required this.normalLabel,
  });

  final bool dark;
  final PoolDifficulty selected;
  final ValueChanged<PoolDifficulty> onSelect;
  final String easyLabel;
  final String normalLabel;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _DifficultyChip(
            dark: dark,
            label: easyLabel,
            icon: Icons.sentiment_satisfied_rounded,
            selected: selected == PoolDifficulty.easy,
            onTap: () => onSelect(PoolDifficulty.easy),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _DifficultyChip(
            dark: dark,
            label: normalLabel,
            icon: Icons.sentiment_neutral_rounded,
            selected: selected == PoolDifficulty.normal,
            onTap: () => onSelect(PoolDifficulty.normal),
          ),
        ),
      ],
    );
  }
}

class _DifficultyChip extends StatelessWidget {
  const _DifficultyChip({
    required this.dark,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final bool dark;
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = KivooTheme.accent(dark);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.18)
                : (dark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.black.withValues(alpha: 0.04)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? accent
                  : (dark
                      ? Colors.white.withValues(alpha: 0.14)
                      : Colors.black.withValues(alpha: 0.10)),
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                color: selected ? accent : KivooTheme.mutedFor(dark),
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: selected ? accent : KivooTheme.ink(dark),
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BoxSlotCard extends StatelessWidget {
  const _BoxSlotCard({
    required this.dark,
    required this.slot,
    required this.onTap,
    required this.language,
  });

  final bool dark;
  final PoolBoxSlot slot;
  final VoidCallback onTap;
  final String language;

  @override
  Widget build(BuildContext context) {
    final def = slot.boxId == null ? null : poolBoxDefById(slot.boxId!);
    final name = def == null
        ? ''
        : (language == 'English' ? def.nameEn : def.nameAr);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: slot.isReady
                ? KivooTheme.goldCoin.withValues(alpha: 0.14)
                : (dark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.black.withValues(alpha: 0.04)),
            borderRadius: BorderRadius.circular(KivooTheme.rLg),
            border: Border.all(
              color: slot.isReady
                  ? KivooTheme.goldCoin
                  : (dark
                      ? Colors.white.withValues(alpha: 0.10)
                      : Colors.black.withValues(alpha: 0.08)),
              width: slot.isReady ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              Text(
                slot.isEmpty ? '📭' : '📦',
                style: const TextStyle(fontSize: 30),
              ),
              const SizedBox(height: 6),
              Text(
                slot.isEmpty
                    ? (language == 'English' ? 'Empty' : 'فاضي')
                    : name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: KivooTheme.ink(dark),
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                slot.isEmpty
                    ? ''
                    : slot.isReady
                        ? (language == 'English' ? 'Ready! 🎉' : 'جاهز! 🎉')
                        : poolCountdownText(slot.remaining),
                style: TextStyle(
                  color: slot.isReady
                      ? KivooTheme.goldCoin
                      : KivooTheme.mutedFor(dark),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HowToRow extends StatelessWidget {
  const _HowToRow({required this.dark, this.icon, this.iconWidget, required this.text})
      : assert(icon != null || iconWidget != null);

  final bool dark;
  final IconData? icon;
  final Widget? iconWidget;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: KivooTheme.accent(dark).withValues(alpha: 0.15),
          ),
          alignment: Alignment.center,
          child: iconWidget ??
              Icon(icon, color: KivooTheme.accent(dark), size: 19),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text(
              text,
              style: TextStyle(
                color: KivooTheme.ink(dark),
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CueBallDiagram extends StatelessWidget {
  const _CueBallDiagram();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: Colors.black26, width: 1),
      ),
      alignment: const Alignment(0.45, -0.45),
      child: Container(
        width: 6,
        height: 6,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: Color(0xFFE53935),
        ),
      ),
    );
  }
}
