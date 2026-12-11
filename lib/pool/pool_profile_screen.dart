import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../config/app_theme.dart';
import 'pool_shell.dart';
import '../services/firebase_database_service.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_cues.dart';
import 'pool_leaderboard.dart';
import 'pool_pass.dart';
import 'pool_profile.dart';
import 'pool_profile_cubit.dart';
import 'pool_progress.dart';
import 'pool_rings.dart';
import 'pool_social.dart';
import 'pool_social_screen.dart';
import 'pool_streaks.dart';
import 'pool_store.dart';
import 'pool_tables.dart';
import 'pool_wallet.dart';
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
  // XP/games/wins and the player-stats counters live in ProfileCubit
  // (app root); this screen reads them through BlocBuilder. What stays
  // here is the other systems' data (leaderboard, social, wallet...).
  int _trophies = 0;
  int _winnings = 0;
  Set<int> _claimedMilestones = <int>{};
  bool _platinumClaimed = false;
  String _avatarId = 'mega';
  String _frameId = 'none';
  bool _premium = false;
  bool _loading = true;

  // --- Player Stats (real local pool progress) ---
  // The profile counters are ProfileCubit state; win streak (PoolStreaks)
  // and the wallet/VIP/rings numbers stay local reads.
  int _winStreak = 0;
  int _walletCoins = 0;
  int _walletCash = 0;
  int _vipPoints = 0;
  int _ringsCount = 0;
  Set<String> _ownedTables = <String>{'classic'};
  String _equippedTableId = 'classic';
  Set<String> _ownedCues = <String>{'maple', 'neon_shadow'};
  Set<String> _ownedAvatars = <String>{'mega'};
  Set<String> _ownedFrames = <String>{'none'};
  Set<String> _ownedChats = <String>{'classic'};
  Set<String> _ownedStickers = <String>{'faces'};
  String _equippedCueId = 'neon_shadow';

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
    // Profile stats refresh through the Cubit (app root); the rest of
    // this load is the other systems' data.
    unawaited(context.read<ProfileCubit>().load());
    final trophies = await _board.trophies();
    final winnings = await _board.seasonWinnings();
    final claimed = await _board.claimedMilestones();
    final platinum = await _board.platinumPrizeClaimed();
    final avatarId = await _social.equippedAvatarId();
    final frameId = await _social.equippedFrameId();
    final premium = await _pass.hasPremium();
    // Player Stats — real local progress. The profile counters are
    // ProfileCubit state; wallet/VIP/rings read here.
    final walletCoins = await PoolWalletService().coins();
    final walletCash = await PoolWalletService().cash();
    final vipPoints = await PoolVipService().vipPoints();
    // Win streak + rings come from their own systems (gap-close round):
    // PoolStreaks tracks the daily win streak, PoolRings the venue
    // rings. Cheers have no system yet (stage 3) — the profile counters
    // stay 0 honestly until cheering lands.
    final streak = await PoolStreaks.currentStreak;
    final rings = await PoolRings.ownedRings;
    await PoolTables.init();
    final ownedTables = await PoolTables.ownedIds();
    final equippedTableId = PoolTables.equipped.id;
    final cues = PoolCueOwnership();
    final ownedCues = await cues.ownedIds();
    final ownedAvatars = await _social.ownedAvatars();
    final ownedFrames = await _social.ownedFrames();
    final ownedChats = await _social.ownedChats();
    final ownedStickers = await _social.ownedStickers();
    final equippedCueId = await cues.equippedId();
    if (!mounted) return;
    setState(() {
      _trophies = trophies;
      _winnings = winnings;
      _claimedMilestones = claimed;
      _platinumClaimed = platinum;
      _avatarId = avatarId;
      _frameId = frameId;
      _premium = premium;
      _winStreak = streak;
      _walletCoins = walletCoins;
      _walletCash = walletCash;
      _vipPoints = vipPoints;
      _ringsCount = rings.length;
      _ownedTables = ownedTables;
      _equippedTableId = equippedTableId;
      _ownedCues = ownedCues;
      _ownedAvatars = ownedAvatars;
      _ownedFrames = ownedFrames;
      _ownedChats = ownedChats;
      _ownedStickers = ownedStickers;
      _equippedCueId = equippedCueId;
      _loading = false;
    });
  }

  Future<void> _onChangeName() async {
    SoundManager.playClick();
    final newName = await _showPoolRenameDialog();
    if (newName == null || !mounted) return;
    AppBanner.show(
      context,
      _tr('اسمك الجديد: $newName', 'اسمك الجديد: $newName', 'Your new name: $newName'),
      type: AppBannerType.success,
    );
    // The hub reloads the name from the user doc on its next build.
    Navigator.of(context).pop();
  }

  /// Pool change-name dialog (audit item: dice button, 50-cash
  /// confirm). The dice re-rolls a random Kivoo-original pool name
  /// until it passes username validation. Confirming charges
  /// 50 💎 pool cash AND the Kivoo username-ladder price (free on the
  /// first change — the ladder's own rule); when the Kivoo rename
  /// fails, the 50 💎 is refunded, so there is never a half-paid
  /// rename. Returns the new name on success, null when cancelled.
  Future<String?> _showPoolRenameDialog() async {
    if (widget.myUid.isEmpty) return null;
    // Kivoo ladder price up front, so the dialog shows the real total
    // before the user types anything (same read as the shared dialog).
    var kivooBalance = 0;
    var changeCount = 0;
    try {
      final data =
          await FirebaseDatabaseService.getUserProfileData(widget.myUid);
      final coins = data?['coins'];
      final changes = data?['username_changes'];
      if (coins is num) kivooBalance = coins.toInt();
      if (changes is num) changeCount = changes.toInt();
    } catch (_) {}
    final kivooPrice =
        FirebaseDatabaseService.priceForUsernameChange(changeCount + 1);
    if (!mounted) return null;

    final controller = TextEditingController(text: widget.myName);
    const cashCost = PoolProfileService.renameCashCost;
    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        var saving = false;
        String? errorText;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(
                _tr('تغيير الاسم', 'تغيير الاسم', 'Change name'),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    kivooPrice == 0
                        ? _tr(
                            'التغيير ده هيكلف $cashCost 💎 كاش بلياردو — تغيير كيفو ببلاش المرة دي 🎉 (معاك $_walletCash 💎)',
                            'هذا التغيير سيكلف $cashCost 💎 كاش بلياردو — تغيير كيفو مجاني هذه المرة 🎉 (لديك $_walletCash 💎)',
                            'This change costs $cashCost 💎 pool cash — the Kivoo rename is free this time 🎉 (you have $_walletCash 💎)',
                          )
                        : _tr(
                            'التغيير ده هيكلف $cashCost 💎 كاش بلياردو + $kivooPrice 🪙 كيفو (رصيدك $kivooBalance 🪙)',
                            'هذا التغيير سيكلف $cashCost 💎 كاش بلياردو + $kivooPrice 🪙 كيفو (رصيدك $kivooBalance 🪙)',
                            'This change costs $cashCost 💎 pool cash + $kivooPrice 🪙 Kivoo coins (your balance $kivooBalance 🪙)',
                          ),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.deepOrange,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: controller,
                          maxLength: 20,
                          autofocus: true,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              FirebaseDatabaseService.usernameCharPattern,
                            ),
                          ],
                          textCapitalization: TextCapitalization.none,
                          autocorrect: false,
                          decoration: InputDecoration(
                            hintText: _tr(
                              'حروف إنجليزية وأرقام و _ بس',
                              'حروف إنجليزية وأرقام و _ بس',
                              'English letters, numbers and _ only',
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton.filledTonal(
                        tooltip: _tr('اسم عشوائي 🎲', 'اسم عشوائي 🎲',
                            'Random name 🎲'),
                        onPressed: saving
                            ? null
                            : () {
                                // Re-roll until the name is valid and
                                // different from the current one.
                                for (var i = 0; i < 20; i++) {
                                  final rolled =
                                      PoolProfileService.randomPoolName();
                                  final normalized =
                                      FirebaseDatabaseService
                                          .normalizeUsername(rolled);
                                  if (normalized.isEmpty ||
                                      !FirebaseDatabaseService
                                          .isValidUsername(normalized)) {
                                    continue;
                                  }
                                  if (normalized ==
                                      FirebaseDatabaseService
                                          .normalizeUsername(
                                        widget.myName,
                                      )) {
                                    continue;
                                  }
                                  controller.text = normalized;
                                  controller.selection =
                                      TextSelection.fromPosition(
                                    TextPosition(
                                      offset: controller.text.length,
                                    ),
                                  );
                                  break;
                                }
                              },
                        icon: const Icon(Icons.casino_rounded),
                      ),
                    ],
                  ),
                  if (errorText != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      errorText!,
                      style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
              actions: <Widget>[
                TextButton(
                  onPressed:
                      saving ? null : () => Navigator.pop(dialogContext),
                  child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
                ),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          final cleaned =
                              FirebaseDatabaseService.normalizeUsername(
                            controller.text,
                          );
                          if (cleaned.isEmpty ||
                              !FirebaseDatabaseService.isValidUsername(
                                cleaned,
                              )) {
                            setDialogState(
                              () => errorText = _tr(
                                'اسم المستخدم لازم يكون حروف إنجليزي وأرقام و _ بس، بدون مسافات أو رموز',
                                'اسم المستخدم لازم يكون حروف إنجليزية وأرقام و _ بس، بدون مسافات أو رموز',
                                'Username may only contain English letters, numbers and _, with no spaces or symbols',
                              ),
                            );
                            return;
                          }
                          if (cleaned ==
                              FirebaseDatabaseService.normalizeUsername(
                                widget.myName,
                              )) {
                            // No change: just close, no charge.
                            Navigator.pop(dialogContext);
                            return;
                          }
                          setDialogState(() {
                            saving = true;
                            errorText = null;
                          });
                          // 1) Charge the 50 💎 pool cash first.
                          if (!await PoolWalletService()
                              .spendCash(cashCost)) {
                            if (!dialogContext.mounted) return;
                            final cashNow =
                                await PoolWalletService().cash();
                            setDialogState(() {
                              saving = false;
                              errorText = _tr(
                                'مش معاك كاش بلياردو كفاية: محتاج $cashCost 💎 ومعاك $cashNow 💎',
                                'لا يوجد كاش بلياردو كافٍ: تحتاج $cashCost 💎 ولديك $cashNow 💎',
                                'Not enough pool cash: this change costs $cashCost 💎 and you have $cashNow 💎',
                              );
                            });
                            return;
                          }
                          // 2) The Kivoo rename (ladder price, one
                          // transaction). Any failure refunds the cash.
                          try {
                            await FirebaseDatabaseService
                                .changeUsernameWithCoins(
                              uid: widget.myUid,
                              newName: cleaned,
                            );
                            await FirebaseDatabaseService
                                .releaseUsernameReservation(
                              widget.myName,
                              widget.myUid,
                            );
                            if (!dialogContext.mounted) return;
                            Navigator.pop(dialogContext, cleaned);
                          } on InsufficientCoinsException catch (e) {
                            await PoolWalletService().addCash(cashCost);
                            if (!dialogContext.mounted) return;
                            setDialogState(() {
                              saving = false;
                              errorText = _tr(
                                'مش معاك كوينز كيفو كفاية: محتاج ${e.price} ومعاك ${e.balance} — رجّعنا الـ $cashCost 💎',
                                'لا يوجد كوينز كيفو كافٍ: تحتاج ${e.price} ولديك ${e.balance} — أعدنا الـ $cashCost 💎',
                                'Not enough Kivoo coins: this change costs ${e.price} and you have ${e.balance} — refunded the $cashCost 💎',
                              );
                            });
                          } on StateError catch (e) {
                            await PoolWalletService().addCash(cashCost);
                            if (!dialogContext.mounted) return;
                            setDialogState(() {
                              saving = false;
                              errorText = e.message.contains('taken')
                                  ? _tr(
                                      'الاسم ده متاخد، اختار اسم تاني — رجّعنا الـ $cashCost 💎',
                                      'الاسم هذا محجوز، اختر اسمًا ثانيًا — أعدنا الـ $cashCost 💎',
                                      'This username is already taken, choose another one — refunded the $cashCost 💎',
                                    )
                                  : e.message;
                            });
                          } catch (_) {
                            await PoolWalletService().addCash(cashCost);
                            if (!dialogContext.mounted) return;
                            setDialogState(() {
                              saving = false;
                              errorText = _tr(
                                'تعذر تغيير الاسم، جرب تاني — رجّعنا الـ $cashCost 💎',
                                'ما تم تغيير الاسم، جرّب مرة ثانية — أعدنا الـ $cashCost 💎',
                                'Could not change the username, try again — refunded the $cashCost 💎',
                              );
                            });
                          }
                        },
                  child: saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          _tr(
                            'ادفع $cashCost 💎 واحفظ',
                            'ادفع $cashCost 💎 واحفظ',
                            'Pay $cashCost 💎 & save',
                          ),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// Country picker (audit item 24): the flag on the profile card
  /// opens the pickable country list; the pick is stored locally and
  /// shown on the card + leaderboard rows.
  Future<void> _showCountryPicker() async {
    SoundManager.playClick();
    final profile = context.read<ProfileCubit>();
    final currentCountry = profile.state.countryCode;
    final picked = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(_tr('اختار بلدك', 'اختر بلدك', 'Pick your country')),
        children: [
          for (final entry in PoolProfileService.poolCountries.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, entry.key),
              child: Row(
                children: [
                  Text(entry.value.$1, style: const TextStyle(fontSize: 20)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      entry.value.$2,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  if (entry.key == currentCountry)
                    const Icon(Icons.check_rounded, color: Colors.green),
                ],
              ),
            ),
        ],
      ),
    );
    if (picked == null || picked == currentCountry || !mounted) return;
    // The Cubit persists and emits; the flag on the card updates live.
    await profile.setCountryCode(picked);
  }

  /// Table designs: equip an owned design, or buy + equip it
  /// (coins / cash from the pool wallet — never free).
  Future<void> _onTableTap(PoolTableDesign design) async {
    SoundManager.playClick();
    if (_ownedTables.contains(design.id)) {
      if (design.id == _equippedTableId) return;
      await PoolTables.equip(design.id);
    } else {
      final ok = await PoolTables.buy(design.id);
      if (!ok) {
        if (!mounted) return;
        AppBanner.show(
          context,
          _tr(
            'رصيدك مش كفاية لطاولة ${design.nameAr}',
            'رصيدك لا يكفي لطاولة ${design.nameAr}',
            'Not enough balance for the ${design.nameEn} table',
          ),
          type: AppBannerType.error,
        );
        return;
      }
      if (mounted) {
        AppBanner.show(
          context,
          _tr(
            'اشتريت طاولة ${design.nameAr} وجهّزتها 🎱',
            'اشتريت طاولة ${design.nameAr} وجهّزتها 🎱',
            'Bought and equipped the ${design.nameEn} table 🎱',
          ),
          type: AppBannerType.success,
        );
      }
    }
    await _load();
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

  String _cueCategoryLabel(PoolCueCategory category) {
    switch (category) {
      case PoolCueCategory.standard:
        return _tr('عادي', 'عادي', 'Standard');
      case PoolCueCategory.victory:
        return _tr('النصر', 'النصر', 'Victory');
      case PoolCueCategory.surprise:
        return _tr('مفاجأة', 'مفاجأة', 'Surprise');
      case PoolCueCategory.country:
        return _tr('بلاد', 'بلاد', 'Country');
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ProfileCubit, ProfileState>(
      builder: (context, profileState) =>
          _buildShell(context, profileState),
    );
  }

  Widget _buildShell(BuildContext context, ProfileState profileState) {
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final level = PoolProfileService.levelForXp(profileState.xp);
    final league = poolLeagueForTrophies(_trophies);
    final avatar = poolAvatarById(_avatarId);
    final frame = poolFrameById(_frameId);
    final shortId = widget.myUid.length > 8
        ? widget.myUid.substring(0, 8).toUpperCase()
        : widget.myUid.toUpperCase();
    final country =
        PoolProfileService.poolCountries[profileState.countryCode] ??
            PoolProfileService.poolCountries['EG']!;
    // Next unclaimed Trophy Road milestone (the track's "Next Prize").
    PoolTrophyMilestone? nextMilestone;
    for (final m in kPoolTrophyRoad) {
      if (!_claimedMilestones.contains(m.trophies)) {
        nextMilestone = m;
        break;
      }
    }

    // --- Player Stats derivations (pure helpers, tested) ---
    final winPct = PoolProfileService.winPercent(profileState.gamesWon, profileState.gamesPlayed);
    final rankTitle = PoolProfileService.rankTitleForTrophies(_trophies);
    final vipLevel = PoolProfileService.vipLevelForPoints(_vipPoints);
    final vipInto = PoolProfileService.vipPointsIntoLevel(_vipPoints);
    final rings = PoolCollectionCompletion.completedRings(
      ownedCues: _ownedCues,
      ownedAvatars: _ownedAvatars,
      ownedFrames: _ownedFrames,
      ownedChats: _ownedChats,
      ownedStickers: _ownedStickers,
    );
    final collectionPower = PoolCollectionCompletion.collectionPower(
      ownedCues: _ownedCues,
      ownedAvatars: _ownedAvatars,
      ownedFrames: _ownedFrames,
      ownedChats: _ownedChats,
      ownedStickers: _ownedStickers,
    );
    final equippedCue = poolCueById(_equippedCueId);
    final xpInto = PoolProfileService.xpIntoLevel(profileState.xp);
    final xpNeeded = PoolProfileService.xpNeededForLevel(level);

    return PoolScreenShell(
      metrics: PoolMetrics.of(context),
      dark: widget.isDarkMode,
      title: _tr('بروفايلي', 'ملفي', 'My Profile'),
      onBack: () => Navigator.of(context).pop(),
      panel: PoolPanel.wide,
      showBottomBar: true,
      myUid: widget.myUid,
      myName: widget.myName,
      language: widget.currentLanguage,
      currentDest: 'stats',
      child: Container(
        color: Colors.transparent,
        child: (_loading || profileState.loading)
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
                                  Row(
                                    children: [
                                      GestureDetector(
                                        onTap: _showCountryPicker,
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              country.$1,
                                              style: const TextStyle(
                                                fontSize: 14,
                                              ),
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              country.$2,
                                              style: TextStyle(
                                                color: muted,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            Icon(
                                              Icons
                                                  .arrow_drop_down_rounded,
                                              size: 16,
                                              color: muted,
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          'ID: $shortId',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: muted,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      GestureDetector(
                                        onTap: () {
                                          Clipboard.setData(
                                            ClipboardData(
                                              text: widget.myUid,
                                            ),
                                          );
                                          AppBanner.show(
                                            context,
                                            _tr(
                                              'اتنسخ الـ UID بتاعك 📋',
                                              'تم نسخ الـ UID الخاص بك 📋',
                                              'Your UID was copied 📋',
                                            ),
                                            type: AppBannerType.success,
                                          );
                                        },
                                        child: Icon(
                                          Icons.copy_rounded,
                                          size: 14,
                                          color: muted,
                                        ),
                                      ),
                                    ],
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
                                          text: '👑 KIVOO PASS',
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
                              value: '${profileState.gamesPlayed}',
                            ),
                            _StatCell(
                              dark: dark,
                              label: _tr('فوز', 'فوز', 'Wins'),
                              value: '${profileState.gamesWon}',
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

                  // ---- Level progress ----
                  _SectionCard(
                    dark: dark,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              _tr('المستوى $level', 'المستوى $level', 'Level $level'),
                              style: TextStyle(
                                color: ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              '$xpInto / $xpNeeded XP',
                              style: TextStyle(
                                color: muted,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value:
                                xpNeeded == 0 ? 0 : xpInto / xpNeeded,
                            minHeight: 8,
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.12),
                            valueColor: AlwaysStoppedAnimation<Color>(
                              KivooTheme.violet,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _tr(
                            '${xpNeeded - xpInto} XP للمستوى ${level + 1}',
                            '${xpNeeded - xpInto} XP للمستوى ${level + 1}',
                            '${xpNeeded - xpInto} XP to level ${level + 1}',
                          ),
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // ---- Player Stats grid (real local progress) ----
                  PoolSectionTitle(
                    dark: dark,
                    title: _tr('إحصائيات اللاعب', 'إحصائيات اللاعب', 'Player Stats'),
                  ),
                  const SizedBox(height: 10),
                  GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.25,
                    children: [
                      _StatsTile(
                        dark: dark,
                        icon: '🪙',
                        label: _tr('إجمالي المكاسب', 'إجمالي الأرباح', 'Total Winnings'),
                        value: '${profileState.lifetimeWinnings}',
                      ),
                      _StatsTile(
                        dark: dark,
                        icon: '👛',
                        label: _tr('محفظة الكوينز', 'محفظة الكوينز', 'Coins Wallet'),
                        value: '$_walletCoins',
                      ),
                      _StatsTile(
                        dark: dark,
                        icon: '🏆',
                        label: _tr('بطولات فاز بها', 'بطولات فاز بها', 'Tournaments Won'),
                        value: '${profileState.tournamentsWon}',
                        note: _tr('قريبًا', 'قريبًا', 'coming soon'),
                      ),
                      _StatsTile(
                        dark: dark,
                        icon: '🎱',
                        label: _tr('كور دخلت', 'كرات أُدخلت', 'Balls Potted'),
                        value: '${profileState.ballsPotted}',
                      ),
                      _StatsTile(
                        dark: dark,
                        icon: '✅',
                        label: _tr('فوز', 'فوز', 'Games Won'),
                        value: '${profileState.gamesWon}',
                      ),
                      _StatsTile(
                        dark: dark,
                        icon: '📊',
                        label: _tr('نسبة الفوز', 'نسبة الفوز', 'Win %'),
                        value: profileState.gamesPlayed == 0
                            ? '—'
                            : '${winPct.toStringAsFixed(0)}%',
                      ),
                      _StatsTile(
                        dark: dark,
                        icon: '🔥',
                        label: _tr('سلسلة الفوز', 'سلسلة الفوز', 'Win Streak'),
                        value: '$_winStreak',
                        note: _tr(
                          'الأفضل: ${profileState.bestWinStreak}',
                          'الأفضل: ${profileState.bestWinStreak}',
                          'Best: ${profileState.bestWinStreak}',
                        ),
                      ),
                      _StatsTile(
                        dark: dark,
                        icon: '🎖️',
                        label: _tr('الرتبة', 'الرتبة', 'Rank'),
                        value: rankTitle,
                        note: league.nameEn,
                      ),
                      _StatsTile(
                        dark: dark,
                        icon: '👑',
                        label: _tr('مستوى VIP', 'مستوى VIP', 'VIP Level'),
                        value: 'VIP $vipLevel',
                        note: '$vipInto / 1000',
                      ),
                      _StatsTile(
                        dark: dark,
                        icon: '👏',
                        label: _tr('تشجيع وصلني', 'تشجيع وصلني', 'Cheers Received'),
                        value: '${profileState.cheersReceived}',
                        note: _tr('قريبًا', 'قريبًا', 'coming soon'),
                      ),
                      _StatsTile(
                        dark: dark,
                        icon: '🙌',
                        label: _tr('تشجيع بعتّه', 'تشجيع أرسلته', 'Cheers Sent'),
                        value: '${profileState.cheersSent}',
                        note: _tr('قريبًا', 'قريبًا', 'coming soon'),
                      ),
                      _StatsTile(
                        dark: dark,
                        icon: '💍',
                        label: _tr('الخواتم', 'الخواتم', 'Rings'),
                        value: '$_ringsCount/6',
                        note: _tr(
                          'خواتم الأماكن',
                          'خواتم الأماكن',
                          'venue rings',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // ---- Equipped cue card ----
                  PoolSectionTitle(
                    dark: dark,
                    title: _tr('العصاية المجهّزة', 'العصا المجهّزة', 'Equipped Cue'),
                  ),
                  const SizedBox(height: 10),
                  _SectionCard(
                    dark: dark,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            SizedBox(
                              width: 90,
                              child: PoolMiniCue(
                                shaftTop: equippedCue.shaftTop,
                                shaftBottom: equippedCue.shaftBottom,
                                butt: equippedCue.butt,
                                height: 11,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                widget.currentLanguage == 'English'
                                    ? equippedCue.name
                                    : equippedCue.nameAr,
                                style: TextStyle(
                                  color: equippedCue.accent,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        PoolStatBar(
                          dark: dark,
                          label: 'Force',
                          value: equippedCue.force,
                        ),
                        const SizedBox(height: 4),
                        PoolStatBar(
                          dark: dark,
                          label: 'Aim',
                          value: equippedCue.aim,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // ---- Table designs (owned / equipped) ----
                  PoolSectionTitle(
                    dark: dark,
                    title: _tr('تصاميم الطاولة', 'تصاميم الطاولة', 'Table Designs'),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 150,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: kPoolTables.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (context, index) {
                        final design = kPoolTables[index];
                        final owned = _ownedTables.contains(design.id);
                        final equipped = design.id == _equippedTableId;
                        return _TableCard(
                          dark: dark,
                          design: design,
                          owned: owned,
                          equipped: equipped,
                          name: widget.currentLanguage == 'English'
                              ? design.nameEn
                              : design.nameAr,
                          actionLabel: equipped
                              ? _tr('مجهّزة ✓', 'مجهّزة ✓', 'Equipped ✓')
                              : owned
                                  ? _tr('جهّز', 'جهّز', 'Equip')
                                  : design.priceCash > 0
                                      ? '${design.priceCash} 💎'
                                      : design.priceCoins > 0
                                          ? '${design.priceCoins} 🪙'
                                          : _tr('مجانية', 'مجانية', 'Free'),
                          onTap: () => _onTableTap(design),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 20),

                  // ---- Cue collections (owned per category) ----
                  PoolSectionTitle(
                    dark: dark,
                    title: _tr(
                      'مجموعات العصيان',
                      'مجموعات العصي',
                      'Cue Collections',
                    ),
                  ),
                  const SizedBox(height: 10),
                  _SectionCard(
                    dark: dark,
                    child: Column(
                      children: [
                        for (final category in PoolCueCategory.values)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _CollectionRow(
                              dark: dark,
                              label: _cueCategoryLabel(category),
                              owned: PoolCueOwnership.byCategory(category)
                                  .where((c) => _ownedCues.contains(c.id))
                                  .length,
                              total: PoolCueOwnership.byCategory(category)
                                  .length,
                            ),
                          ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            const Text('⚡', style: TextStyle(fontSize: 16)),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _tr(
                                  'قوة المجموعة العالمية: $collectionPower',
                                  'قوة المجموعة العالمية: $collectionPower',
                                  'Global Collection Power: $collectionPower',
                                ),
                                style: TextStyle(
                                  color: ink,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _tr(
                            'مجموع (قوة + تصويب + دوران + وقت) العصيان اللي عندك + 10 لكل حاجة سوشيال عندك.',
                            'مجموع (قوة + تصويب + دوران + وقت) العصي التي تملكها + 10 لكل عنصر سوشيال تملكه.',
                            'Sum of (Force + Aim + Spin + Time) of your cues + 10 per social item you own.',
                          ),
                          style: TextStyle(
                            color: muted,
                            fontSize: 11,
                            height: 1.45,
                          ),
                        ),
                        if (rings.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final ring in rings)
                                _Badge(
                                  text:
                                      '💍 ${widget.currentLanguage == 'English' ? ring.labelEn : ring.labelAr}',
                                  color: KivooTheme.goldCoin,
                                ),
                            ],
                          ),
                        ],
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
                  // Continuous track: one line through every milestone
                  // with a YOU pointer at the current trophy count.
                  _TrophyTrack(
                    dark: dark,
                    trophies: _trophies,
                    milestones: kPoolTrophyRoad,
                    claimed: _claimedMilestones,
                    nextTrophies: nextMilestone?.trophies,
                  ),
                  const SizedBox(height: 10),
                  // Next Prize marker: the next unclaimed milestone,
                  // with its Collect button when reached.
                  _SectionCard(
                    dark: dark,
                    child: nextMilestone == null
                        ? Row(
                            children: [
                              const Text(
                                '🎉',
                                style: TextStyle(fontSize: 20),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _tr(
                                    'استلمت كل جوايز طريق الكؤوس!',
                                    'استلمت كل جوائز طريق الكؤوس!',
                                    'You claimed every Trophy Road prize!',
                                  ),
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: KivooTheme.goldCoin
                                      .withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: KivooTheme.goldCoin
                                        .withValues(alpha: 0.5),
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: const Text(
                                  '🎁',
                                  style: TextStyle(fontSize: 22),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _tr(
                                        'الجايزة الجاية',
                                        'الجائزة التالية',
                                        'Next Prize',
                                      ),
                                      style: TextStyle(
                                        color: muted,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${nextMilestone.reward.label} • ${nextMilestone.trophies} 🏆',
                                      style: TextStyle(
                                        color: ink,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox(
                                height: 34,
                                child: FilledButton(
                                  onPressed: _trophies >=
                                          nextMilestone.trophies
                                      ? () => _onClaimMilestone(
                                            nextMilestone!.trophies,
                                          )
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
                                    _tr('استلم', 'استلم', 'Collect'),
                                  ),
                                ),
                              ),
                            ],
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

/// Glass card used by the profile stats sections.
class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.dark, required this.child});

  final bool dark;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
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
      child: child,
    );
  }
}

/// One cell of the Player Stats grid.
class _StatsTile extends StatelessWidget {
  const _StatsTile({
    required this.dark,
    required this.icon,
    required this.label,
    required this.value,
    this.note,
  });

  final bool dark;
  final String icon;
  final String label;
  final String value;
  final String? note;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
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
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(icon, style: const TextStyle(fontSize: 17)),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: KivooTheme.ink(dark),
              fontSize: 15,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: KivooTheme.mutedFor(dark),
              fontSize: 10,
            ),
          ),
          if (note != null)
            Text(
              note!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: KivooTheme.mutedFor(dark),
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }
}

/// One cue-category progress row (owned / total + bar).
class _CollectionRow extends StatelessWidget {
  const _CollectionRow({
    required this.dark,
    required this.label,
    required this.owned,
    required this.total,
  });

  final bool dark;
  final String label;
  final int owned;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 76,
          child: Text(
            label,
            style: TextStyle(
              color: KivooTheme.ink(dark),
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : owned / total,
              minHeight: 8,
              backgroundColor: Colors.white.withValues(alpha: 0.12),
              valueColor: AlwaysStoppedAnimation<Color>(
                KivooTheme.goldCoin,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '$owned/$total',
          style: TextStyle(
            color: KivooTheme.ink(dark),
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

/// Continuous Trophy Road track: one line through every milestone
/// node (trophy count + reward label under it), a gold fill up to the
/// player's current trophies, and a YOU pointer at that position. The
/// next unclaimed milestone gets a NEXT tag.
class _TrophyTrack extends StatelessWidget {
  const _TrophyTrack({
    required this.dark,
    required this.trophies,
    required this.milestones,
    required this.claimed,
    required this.nextTrophies,
  });

  final bool dark;
  final int trophies;
  final List<PoolTrophyMilestone> milestones;
  final Set<int> claimed;
  final int? nextTrophies;

  static const double _gap = 92;
  static const double _node = 46;

  double _pointerX(double width) {
    if (milestones.isEmpty) return 8;
    // Anchor points: 0 trophies at x=8, then each node centre.
    double xFor(int t) {
      if (t <= 0) return 8;
      for (var i = 0; i < milestones.length; i++) {
        final m = milestones[i];
        if (t <= m.trophies) {
          final prevT = i == 0 ? 0 : milestones[i - 1].trophies;
          final prevX = i == 0 ? 8.0 : _gap / 2 + (i - 1) * _gap;
          final nodeX = _gap / 2 + i * _gap;
          final span = m.trophies - prevT;
          if (span <= 0) return nodeX;
          return prevX + (t - prevT) / span * (nodeX - prevX);
        }
      }
      return _gap / 2 + (milestones.length - 1) * _gap;
    }

    return xFor(trophies).clamp(8.0, width - 8);
  }

  @override
  Widget build(BuildContext context) {
    if (milestones.isEmpty) return const SizedBox.shrink();
    final width = _gap * milestones.length + _gap;
    final pointerX = _pointerX(width);
    const trackY = 34.0;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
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
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: width,
          height: 118,
          child: Stack(
            children: [
              // Track line (full) + gold fill up to the pointer.
              Positioned(
                left: 8,
                right: 8,
                top: trackY + _node / 2 - 3,
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              Positioned(
                left: 8,
                top: trackY + _node / 2 - 3,
                child: Container(
                  width: (pointerX - 8).clamp(0.0, width - 16),
                  height: 6,
                  decoration: BoxDecoration(
                    color: KivooTheme.goldCoin,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              // Milestone nodes + reward labels.
              for (var i = 0; i < milestones.length; i++) ...[
                Positioned(
                  left: _gap / 2 + i * _gap - _node / 2,
                  top: trackY,
                  child: Container(
                    width: _node,
                    height: _node,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: claimed.contains(milestones[i].trophies)
                          ? KivooTheme.goldCoin
                          : (trophies >= milestones[i].trophies
                              ? KivooTheme.goldCoin.withValues(alpha: 0.35)
                              : (dark
                                  ? const Color(0xFF2A2438)
                                  : const Color(0xFFE8E4F0))),
                      border: Border.all(
                        color: milestones[i].trophies == nextTrophies
                            ? KivooTheme.goldCoin
                            : Colors.white.withValues(alpha: 0.25),
                        width: milestones[i].trophies == nextTrophies
                            ? 2.5
                            : 1,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      claimed.contains(milestones[i].trophies)
                          ? '✓'
                          : '🏆',
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
                ),
                Positioned(
                  left: _gap / 2 + i * _gap - _gap / 2,
                  top: trackY + _node + 4,
                  width: _gap,
                  child: Column(
                    children: [
                      Text(
                        '${milestones[i].trophies}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: KivooTheme.ink(dark),
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        milestones[i].reward.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: KivooTheme.mutedFor(dark),
                          fontSize: 10,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
                ),
                if (milestones[i].trophies == nextTrophies)
                  Positioned(
                    left: _gap / 2 + i * _gap - 20,
                    top: trackY - 20,
                    width: 40,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 1),
                      decoration: BoxDecoration(
                        color: KivooTheme.goldCoin,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      alignment: Alignment.center,
                      child: const Text(
                        'NEXT',
                        style: TextStyle(
                          color: Color(0xFF201600),
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
              ],
              // YOU pointer at the current trophy count.
              Positioned(
                left: (pointerX - 18).clamp(0.0, width - 36),
                top: 0,
                width: 36,
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: KivooTheme.violet,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'YOU',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.arrow_drop_down_rounded,
                      size: 16,
                      color: Colors.white,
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

/// One table-design card: felt preview, name, price / Equip /
/// Equipped state.
class _TableCard extends StatelessWidget {
  const _TableCard({
    required this.dark,
    required this.design,
    required this.owned,
    required this.equipped,
    required this.name,
    required this.actionLabel,
    required this.onTap,
  });

  final bool dark;
  final PoolTableDesign design;
  final bool owned;
  final bool equipped;
  final String name;
  final String actionLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 148,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: equipped
            ? KivooTheme.goldCoin.withValues(alpha: 0.14)
            : (dark
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.black.withValues(alpha: 0.04)),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: equipped
              ? KivooTheme.goldCoin
              : (dark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.black.withValues(alpha: 0.08)),
          width: equipped ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 44,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [design.feltCenter, design.feltEdge],
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: design.rail, width: 3),
            ),
            alignment: Alignment.center,
            child: const Text('🎱', style: TextStyle(fontSize: 18)),
          ),
          const SizedBox(height: 8),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: KivooTheme.ink(dark),
              fontSize: 13,
              fontWeight: FontWeight.w900,
            ),
          ),
          const Spacer(),
          SizedBox(
            height: 30,
            child: FilledButton(
              onPressed: equipped ? null : onTap,
              style: FilledButton.styleFrom(
                backgroundColor: owned
                    ? KivooTheme.violet
                    : KivooTheme.goldCoin,
                foregroundColor: owned
                    ? Colors.white
                    : const Color(0xFF201600),
                padding: EdgeInsets.zero,
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
              child: Text(actionLabel),
            ),
          ),
        ],
      ),
    );
  }
}
