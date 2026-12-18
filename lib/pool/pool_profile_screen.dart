import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../config/app_theme.dart';
import 'pool_shell.dart';
import '../services/firebase_database_service.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_cues.dart';
import 'pool_landscape.dart';
import 'pool_leaderboard.dart';
import 'pool_leaderboard_cubit.dart';
import 'pool_pass_cubit.dart';
import 'pool_profile.dart';
import 'pool_profile_cubit.dart';
import 'pool_progress.dart';
import 'pool_rings.dart';
import 'pool_social.dart';
import 'pool_social_cubit.dart';
import 'pool_social_screen.dart';
import 'pool_streaks.dart';
import 'pool_store.dart';
import 'pool_tables.dart';
import 'pool_wallet_cubit.dart';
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
  // XP/games/wins and the player-stats counters live in ProfileCubit
  // (app root); this screen reads them through BlocBuilder. What stays
  // here is the other systems' data (leaderboard, social, wallet...).
  bool _loading = true;

  // --- Player Stats (real local pool progress) ---
  // The profile counters are ProfileCubit state; win streak (PoolStreaks)
  // and the wallet/VIP/rings numbers stay local reads.
  int _winStreak = 0;
  int _vipPoints = 0;
  int _ringsCount = 0;
  Set<String> _ownedTables = <String>{'classic'};
  String _equippedTableId = 'classic';
  Set<String> _ownedCues = <String>{'maple', 'neon_shadow'};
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
    unawaited(context.read<PassCubit>().load());
    unawaited(context.read<LeaderboardCubit>().load());
    unawaited(context.read<SocialCubit>().load());
    unawaited(context.read<WalletCubit>().load());
    // Player Stats — real local progress. The profile counters are
    // ProfileCubit state and the wallet is WalletCubit state;
    // VIP/rings read here.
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
    final equippedCueId = await cues.equippedId();
    if (!mounted) return;
    setState(() {
      _winStreak = streak;
      _vipPoints = vipPoints;
      _ringsCount = rings.length;
      _ownedTables = ownedTables;
      _equippedTableId = equippedTableId;
      _ownedCues = ownedCues;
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
    final walletCash = context.read<WalletCubit>().state.cash;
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
                            'التغيير ده هيكلف $cashCost 💎 كاش بلياردو — تغيير كيفو ببلاش المرة دي 🎉 (معاك $walletCash 💎)',
                            'هذا التغيير سيكلف $cashCost 💎 كاش بلياردو — تغيير كيفو مجاني هذه المرة 🎉 (لديك $walletCash 💎)',
                            'This change costs $cashCost 💎 pool cash — the Kivoo rename is free this time 🎉 (you have $walletCash 💎)',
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
                          if (!await context
                              .read<WalletCubit>()
                              .spendCash(cashCost)) {
                            if (!dialogContext.mounted) return;
                            final cashNow =
                                context.read<WalletCubit>().state.cash;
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
                            await context.read<WalletCubit>().addCash(cashCost);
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
                            await context.read<WalletCubit>().addCash(cashCost);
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
                            await context.read<WalletCubit>().addCash(cashCost);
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
    final reward =
        await context.read<LeaderboardCubit>().claimMilestone(trophies);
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
    final ok = await context.read<LeaderboardCubit>().claimPlatinumPrize();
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
    final boardState = context.watch<LeaderboardCubit>().state;
    final socialState = context.watch<SocialCubit>().state;
    final walletState = context.watch<WalletCubit>().state;
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final level = PoolProfileService.levelForXp(profileState.xp);
    final league = poolLeagueForTrophies(boardState.trophies);
    final avatar = poolAvatarById(socialState.equippedAvatarId);
    final frame = poolFrameById(socialState.equippedFrameId);
    final shortId = widget.myUid.length > 8
        ? widget.myUid.substring(0, 8).toUpperCase()
        : widget.myUid.toUpperCase();
    final country =
        PoolProfileService.poolCountries[profileState.countryCode] ??
            PoolProfileService.poolCountries['EG']!;
    // Next unclaimed Trophy Road milestone (the track's "Next Prize").
    PoolTrophyMilestone? nextMilestone;
    for (final m in kPoolTrophyRoad) {
      if (!boardState.claimedMilestones.contains(m.trophies)) {
        nextMilestone = m;
        break;
      }
    }

    // --- Player Stats derivations (pure helpers, tested) ---
    final winPct = PoolProfileService.winPercent(profileState.gamesWon, profileState.gamesPlayed);
    final rankTitle = PoolProfileService.rankTitleForTrophies(boardState.trophies);
    final vipLevel = PoolProfileService.vipLevelForPoints(_vipPoints);
    final vipInto = PoolProfileService.vipPointsIntoLevel(_vipPoints);
    final rings = PoolCollectionCompletion.completedRings(
      ownedCues: _ownedCues,
      ownedAvatars: socialState.ownedAvatars,
      ownedFrames: socialState.ownedFrames,
      ownedChats: socialState.ownedChats,
      ownedStickers: socialState.ownedStickers,
    );
    final collectionPower = PoolCollectionCompletion.collectionPower(
      ownedCues: _ownedCues,
      ownedAvatars: socialState.ownedAvatars,
      ownedFrames: socialState.ownedFrames,
      ownedChats: socialState.ownedChats,
      ownedStickers: socialState.ownedStickers,
    );
    final equippedCue = poolCueById(_equippedCueId);
    final xpInto = PoolProfileService.xpIntoLevel(profileState.xp);
    final xpNeeded = PoolProfileService.xpNeededForLevel(level);

    // ---- Landscape composition (brief 2026-12-11) ----
    // 1600x900 reference canvas, three zones: identity / performance /
    // equipment+progress, in the hub's identity (deep black, dark
    // purple glass, neon violet, premium gold). Fitted whole to the
    // viewport like the hub frame; PoolLandscape gates portrait.
    const gold = Color(0xFFFFD477);
    const violet = Color(0xFF9B4DFF);
    const softWhite = Color(0xFFF3EFFF);
    final mutedGold = gold.withValues(alpha: 0.75);

    String fmt(int v) {
      final s = v.abs().toString();
      final b = StringBuffer(v < 0 ? '-' : '');
      for (var i = 0; i < s.length; i++) {
        if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
        b.write(s[i]);
      }
      return b.toString();
    }

    Widget panel({required Widget child, EdgeInsets? padding}) {
      // Frosted glass: the hub room shows through, blurred — no flat
      // purple slabs (Youssef, 2026-12-11).
      return ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
          child: Container(
            padding: padding ?? const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: const Color(0xFF140D22).withValues(alpha: 0.42),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.14),
              ),
            ),
            child: child,
          ),
        ),
      );
    }

    Widget sectionTitle(String en, String ar) {
      return Row(
        children: <Widget>[
          Container(width: 26, height: 2, color: gold),
          const SizedBox(width: 10),
          Text(
            widget.currentLanguage == 'English' ? en : ar,
            style: TextStyle(
              fontFamily:
                  widget.currentLanguage == 'English' ? 'Cinzel' : 'Cairo',
              color: softWhite,
              fontSize: 19,
              fontWeight: FontWeight.w800,
              letterSpacing: widget.currentLanguage == 'English' ? 2.2 : 0,
            ),
          ),
        ],
      );
    }

    Widget statCell({
      required IconData icon,
      required String label,
      required String value,
      String? note,
    }) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(icon, size: 17, color: mutedGold),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: softWhite.withValues(alpha: 0.62),
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: softWhite,
                  fontSize: 25,
                  fontWeight: FontWeight.w900,
                  height: 1.05,
                ),
              ),
            ),
            if (note != null)
              Text(
                note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: softWhite.withValues(alpha: 0.5),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
      );
    }

    Widget badge(String text, Color color) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.65)),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: color,
            fontSize: 14,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
    }

    final hasPremium = context.watch<PassCubit>().state.hasPremium;

    return PoolLandscape(
      isDark: true,
      language: widget.currentLanguage,
      fitToDesignCanvas: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0805),
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            // Hub club backdrop, darkened for readability.
            Image.asset('assets/hub/bg_plate.webp', fit: BoxFit.cover),
            ColoredBox(color: const Color(0xFF0B0805).withValues(alpha: 0.34)),
            FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: 1600,
                height: 900,
                child: (_loading || profileState.loading)
                    ? const Center(
                        child: CircularProgressIndicator(color: gold),
                      )
                    : Padding(
                        padding: const EdgeInsets.fromLTRB(36, 26, 36, 30),
                        child: Column(
                          children: <Widget>[
                            // ---- Top bar ----
                            Row(
                              children: <Widget>[
                                _ProfileIconButton(
                                  icon: Icons.arrow_back_rounded,
                                  onTap: () => Navigator.of(context).pop(),
                                ),
                                const SizedBox(width: 18),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    const Text(
                                      'PLAYER PROFILE',
                                      style: TextStyle(
                                        fontFamily: 'Cinzel',
                                        color: softWhite,
                                        fontSize: 30,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 4,
                                        height: 1,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _tr('بروفايل اللاعب', 'ملف اللاعب',
                                          'Kivoo Pool'),
                                      style: TextStyle(
                                        color:
                                            softWhite.withValues(alpha: 0.6),
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                                const Spacer(),
                                _CurrencyPill(
                                  icon: Icons.circle,
                                  color: gold,
                                  value: fmt(walletState.coins),
                                ),
                                const SizedBox(width: 12),
                                _CurrencyPill(
                                  icon: Icons.diamond_rounded,
                                  color: const Color(0xFF7DD3FC),
                                  value: fmt(walletState.cash),
                                ),
                              ],
                            ),
                            const SizedBox(height: 22),
                            // ---- Three zones ----
                            Expanded(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  // LEFT — identity
                                  SizedBox(
                                    width: 360,
                                    child: panel(
                                      child: Column(
                                        children: <Widget>[
                                          const SizedBox(height: 6),
                                          Container(
                                            padding: const EdgeInsets.all(5),
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: gold,
                                                width: 2.5,
                                              ),
                                              boxShadow: <BoxShadow>[
                                                BoxShadow(
                                                  color: violet.withValues(
                                                      alpha: 0.45),
                                                  blurRadius: 24,
                                                ),
                                              ],
                                            ),
                                            child: PoolAvatarDisc(
                                              emoji: avatar.emoji,
                                              gradient: avatar.gradient,
                                              size: 132,
                                              ring:
                                                  frame.ring == Colors.transparent
                                                      ? null
                                                      : frame.ring,
                                              inner:
                                                  frame.inner ==
                                                          Colors.transparent
                                                      ? null
                                                      : frame.inner,
                                            ),
                                          ),
                                          const SizedBox(height: 18),
                                          GestureDetector(
                                            onTap: _onChangeName,
                                            child: Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              mainAxisSize: MainAxisSize.min,
                                              children: <Widget>[
                                                Flexible(
                                                  child: Text(
                                                    widget.myName.isEmpty
                                                        ? _tr('لاعب', 'لاعب',
                                                            'Player')
                                                        : widget.myName,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: softWhite,
                                                      fontSize: 30,
                                                      fontWeight:
                                                          FontWeight.w900,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Icon(
                                                  Icons.edit_rounded,
                                                  size: 19,
                                                  color: mutedGold,
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          GestureDetector(
                                            onTap: _showCountryPicker,
                                            child: Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              mainAxisSize: MainAxisSize.min,
                                              children: <Widget>[
                                                Text(country.$1,
                                                    style: const TextStyle(
                                                        fontSize: 20)),
                                                const SizedBox(width: 8),
                                                Text(
                                                  country.$2,
                                                  style: TextStyle(
                                                    color: softWhite
                                                        .withValues(alpha: 0.8),
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                Icon(
                                                  Icons
                                                      .arrow_drop_down_rounded,
                                                  size: 20,
                                                  color: mutedGold,
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            mainAxisSize: MainAxisSize.min,
                                            children: <Widget>[
                                              Directionality(
                                                textDirection:
                                                    TextDirection.ltr,
                                                child: Text(
                                                  'UID  $shortId',
                                                  style: TextStyle(
                                                    color: softWhite
                                                        .withValues(alpha: 0.55),
                                                    fontSize: 14,
                                                    fontWeight: FontWeight.w700,
                                                    letterSpacing: 1.2,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 7),
                                              GestureDetector(
                                                onTap: () {
                                                  Clipboard.setData(
                                                    ClipboardData(
                                                        text: widget.myUid),
                                                  );
                                                  AppBanner.show(
                                                    context,
                                                    _tr(
                                                      'اتنسخ الـ UID بتاعك 📋',
                                                      'تم نسخ الـ UID الخاص بك 📋',
                                                      'Your UID was copied 📋',
                                                    ),
                                                    type:
                                                        AppBannerType.success,
                                                  );
                                                },
                                                child: Icon(
                                                  Icons.copy_rounded,
                                                  size: 16,
                                                  color: mutedGold,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 18),
                                          Wrap(
                                            alignment: WrapAlignment.center,
                                            spacing: 9,
                                            runSpacing: 9,
                                            children: <Widget>[
                                              badge('LV $level', gold),
                                              badge(league.nameEn,
                                                  const Color(0xFF38BDF8)),
                                              if (hasPremium)
                                                badge('👑 KIVOO PASS',
                                                    const Color(0xFFE879F9)),
                                            ],
                                          ),
                                          const SizedBox(height: 24),
                                          Row(
                                            children: <Widget>[
                                              Text(
                                                _tr('المستوى $level',
                                                    'المستوى $level',
                                                    'Level $level'),
                                                style: const TextStyle(
                                                  color: softWhite,
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              const Spacer(),
                                              Directionality(
                                                textDirection:
                                                    TextDirection.ltr,
                                                child: Text(
                                                  '$xpInto / $xpNeeded XP',
                                                  style: TextStyle(
                                                    color: softWhite
                                                        .withValues(alpha: 0.6),
                                                    fontSize: 13.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 8),
                                          ClipRRect(
                                            borderRadius:
                                                BorderRadius.circular(7),
                                            child: LinearProgressIndicator(
                                              value: xpNeeded == 0
                                                  ? 0
                                                  : xpInto / xpNeeded,
                                              minHeight: 11,
                                              backgroundColor: Colors.white
                                                  .withValues(alpha: 0.12),
                                              valueColor:
                                                  const AlwaysStoppedAnimation<
                                                      Color>(violet),
                                            ),
                                          ),
                                          const SizedBox(height: 7),
                                          Align(
                                            alignment:
                                                AlignmentDirectional.centerStart,
                                            child: Text(
                                              _tr(
                                                '${xpNeeded - xpInto} XP للمستوى ${level + 1}',
                                                '${xpNeeded - xpInto} XP للمستوى ${level + 1}',
                                                '${xpNeeded - xpInto} XP to level ${level + 1}',
                                              ),
                                              style: TextStyle(
                                                color: softWhite
                                                    .withValues(alpha: 0.55),
                                                fontSize: 13,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 18),
                                          Align(
                                            alignment:
                                                AlignmentDirectional.centerStart,
                                            child: sectionTitle(
                                                'CUE COLLECTIONS',
                                                'مجموعات العصيان'),
                                          ),
                                          const SizedBox(height: 12),
                                          for (final category
                                              in PoolCueCategory.values)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                  bottom: 7),
                                              child: _CollectionRow(
                                                dark: true,
                                                label: _cueCategoryLabel(
                                                    category),
                                                owned: PoolCueOwnership
                                                        .byCategory(category)
                                                    .where((c) => _ownedCues
                                                        .contains(c.id))
                                                    .length,
                                                total: PoolCueOwnership
                                                        .byCategory(category)
                                                    .length,
                                              ),
                                            ),
                                          const Spacer(),
                                          Row(
                                            children: <Widget>[
                                              Expanded(
                                                child: _MiniStat(
                                                  label: _tr('تشجيع وصلني',
                                                      'تشجيع وصلني',
                                                      'Cheers in'),
                                                  value:
                                                      '${profileState.cheersReceived}',
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: _MiniStat(
                                                  label: _tr('تشجيع بعتّه',
                                                      'تشجيع أرسلته',
                                                      'Cheers out'),
                                                  value:
                                                      '${profileState.cheersSent}',
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: _MiniStat(
                                                  label: _tr('الخواتم',
                                                      'الخواتم', 'Rings'),
                                                  value: '$_ringsCount/6',
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 14),
                                          SizedBox(
                                            width: double.infinity,
                                            child: OutlinedButton.icon(
                                              onPressed: () {
                                                SoundManager.playClick();
                                                Navigator.of(context)
                                                    .push(
                                                      MaterialPageRoute<void>(
                                                        builder: (_) =>
                                                            PoolSocialScreen(
                                                          myUid: widget.myUid,
                                                          myName: widget.myName,
                                                          currentLanguage: widget
                                                              .currentLanguage,
                                                          isDarkMode: dark,
                                                        ),
                                                      ),
                                                    )
                                                    .then((_) => _load());
                                              },
                                              icon: const Icon(
                                                  Icons.emoji_emotions_rounded,
                                                  size: 20),
                                              label: Text(
                                                _tr(
                                                  'المجموعة الاجتماعية',
                                                  'المجموعة الاجتماعية',
                                                  'Social collection',
                                                ),
                                                style: const TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              style: OutlinedButton.styleFrom(
                                                foregroundColor: softWhite,
                                                side: BorderSide(
                                                  color: violet.withValues(
                                                      alpha: 0.6),
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        vertical: 14),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(13),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 24),
                                  // EQUIPMENT & PROGRESS (centre after Youssef's swap)
                                  SizedBox(
                                    width: 500,
                                    child: Column(
                                      children: <Widget>[
                                        panel(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: <Widget>[
                                              sectionTitle('EQUIPPED CUE',
                                                  'العصاية المجهّزة'),
                                              const SizedBox(height: 10),
                                              Row(
                                                children: <Widget>[
                                                  Expanded(
                                                    child: PoolMiniCue(
                                                      shaftTop:
                                                          equippedCue.shaftTop,
                                                      shaftBottom: equippedCue
                                                          .shaftBottom,
                                                      butt: equippedCue.butt,
                                                      height: 15,
                                                      flat: true,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 16),
                                                  Text(
                                                    widget.currentLanguage ==
                                                            'English'
                                                        ? equippedCue.name
                                                        : equippedCue.nameAr,
                                                    style: TextStyle(
                                                      color:
                                                          equippedCue.accent,
                                                      fontSize: 21,
                                                      fontWeight:
                                                          FontWeight.w900,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 10),
                                              _CueStatBar(
                                                label: 'Force',
                                                value: equippedCue.force,
                                              ),
                                              const SizedBox(height: 9),
                                              _CueStatBar(
                                                label: 'Aim',
                                                value: equippedCue.aim,
                                              ),
                                              const SizedBox(height: 9),
                                              Text(
                                                _tr(
                                                  '⚡ قوة المجموعة: $collectionPower',
                                                  '⚡ قوة المجموعة: $collectionPower',
                                                  '⚡ Collection power: $collectionPower',
                                                ),
                                                style: TextStyle(
                                                  color: softWhite
                                                      .withValues(alpha: 0.75),
                                                  fontSize: 14.5,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 16),
                                        panel(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: <Widget>[
                                              sectionTitle('TABLE COLLECTION',
                                                  'تصاميم الطاولة'),
                                              const SizedBox(height: 14),
                                              SizedBox(
                                                height: 126,
                                                child: ListView.separated(
                                                  scrollDirection:
                                                      Axis.horizontal,
                                                  itemCount: kPoolTables.length,
                                                  separatorBuilder: (_, __) =>
                                                      const SizedBox(width: 12),
                                                  itemBuilder:
                                                      (context, index) {
                                                    final design =
                                                        kPoolTables[index];
                                                    final owned = _ownedTables
                                                        .contains(design.id);
                                                    final equipped =
                                                        design.id ==
                                                            _equippedTableId;
                                                    return _TableCard(
                                                      dark: true,
                                                      design: design,
                                                      owned: owned,
                                                      equipped: equipped,
                                                      name: widget
                                                                  .currentLanguage ==
                                                              'English'
                                                          ? design.nameEn
                                                          : design.nameAr,
                                                      actionLabel: equipped
                                                          ? _tr('مجهّزة ✓',
                                                              'مجهّزة ✓',
                                                              'Equipped ✓')
                                                          : owned
                                                              ? _tr('جهّز',
                                                                  'جهّز',
                                                                  'Equip')
                                                              : design.priceCash >
                                                                      0
                                                                  ? '${design.priceCash} 💎'
                                                                  : design.priceCoins >
                                                                          0
                                                                      ? '${design.priceCoins} 🪙'
                                                                      : _tr(
                                                                          'مجانية',
                                                                          'مجانية',
                                                                          'Free'),
                                                      onTap: () =>
                                                          _onTableTap(design),
                                                    );
                                                  },
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 20),
                                        Expanded(
                                          child: panel(
                                            padding: const EdgeInsets.fromLTRB(
                                                22, 16, 22, 16),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: <Widget>[
                                                Row(
                                                  children: <Widget>[
                                                    Expanded(
                                                      child: sectionTitle(
                                                          'TROPHY ROAD',
                                                          'طريق الكؤوس'),
                                                    ),
                                                    Text(
                                                      '🏆 ${fmt(boardState.trophies)}',
                                                      style: const TextStyle(
                                                        color: gold,
                                                        fontSize: 17,
                                                        fontWeight:
                                                            FontWeight.w900,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 12),
                                                SizedBox(
                                                  height: 104,
                                                  child: FittedBox(
                                                    fit: BoxFit.contain,
                                                    child: SizedBox(
                                                      width: 454,
                                                      child: _TrophyTrack(
                                                        dark: true,
                                                        trophies: boardState
                                                            .trophies,
                                                        milestones:
                                                            kPoolTrophyRoad,
                                                        claimed: boardState
                                                            .claimedMilestones,
                                                        nextTrophies:
                                                            nextMilestone
                                                                ?.trophies,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                const Spacer(),
                                                if (nextMilestone == null)
                                                  Text(
                                                    _tr(
                                                      '🎉 استلمت كل جوايز طريق الكؤوس!',
                                                      '🎉 استلمت كل جوائز طريق الكؤوس!',
                                                      '🎉 You claimed every Trophy Road prize!',
                                                    ),
                                                    style: const TextStyle(
                                                      color: softWhite,
                                                      fontSize: 16,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                                  )
                                                else
                                                  Row(
                                                    children: <Widget>[
                                                      Expanded(
                                                        child: Column(
                                                          crossAxisAlignment:
                                                              CrossAxisAlignment
                                                                  .start,
                                                          children: <Widget>[
                                                            Text(
                                                              _tr(
                                                                  'الجايزة الجاية',
                                                                  'الجائزة التالية',
                                                                  'Next prize'),
                                                              style: TextStyle(
                                                                color: softWhite
                                                                    .withValues(
                                                                        alpha:
                                                                            0.55),
                                                                fontSize: 13,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                              ),
                                                            ),
                                                            const SizedBox(
                                                                height: 3),
                                                            Text(
                                                              '${nextMilestone.reward.label} • ${nextMilestone.trophies} 🏆',
                                                              style:
                                                                  const TextStyle(
                                                                color:
                                                                    softWhite,
                                                                fontSize: 17,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w900,
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                      _GoldButton(
                                                        label: _tr('استلم',
                                                            'استلم', 'Collect'),
                                                        enabled:
                                                            boardState.trophies >=
                                                                nextMilestone
                                                                    .trophies,
                                                        onTap: () =>
                                                            _onClaimMilestone(
                                                                nextMilestone!
                                                                    .trophies),
                                                      ),
                                                    ],
                                                  ),
                                                const SizedBox(height: 10),
                                                // Platinum strip
                                                Container(
                                                  padding:
                                                      const EdgeInsets.all(13),
                                                  decoration: BoxDecoration(
                                                    gradient:
                                                        const LinearGradient(
                                                      colors: <Color>[
                                                        Color(0xFF3B2A5E),
                                                        Color(0xFF1E3A5F),
                                                      ],
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            13),
                                                    border: Border.all(
                                                      color: gold.withValues(
                                                          alpha: 0.4),
                                                    ),
                                                  ),
                                                  child: Row(
                                                    children: <Widget>[
                                                      Expanded(
                                                        child: Column(
                                                          crossAxisAlignment:
                                                              CrossAxisAlignment
                                                                  .start,
                                                          children: <Widget>[
                                                            Text(
                                                              _tr(
                                                                'جايزة البلاتينيوم الكبرى',
                                                                'جائزة البلاتينيوم الكبرى',
                                                                'Platinum top prize',
                                                              ),
                                                              style:
                                                                  const TextStyle(
                                                                color:
                                                                    softWhite,
                                                                fontSize: 15.5,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w900,
                                                              ),
                                                            ),
                                                            const SizedBox(
                                                                height: 6),
                                                            ClipRRect(
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                          5),
                                                              child:
                                                                  LinearProgressIndicator(
                                                                value: (boardState
                                                                            .seasonWinnings /
                                                                        PoolLeaderboardService
                                                                            .platinumWinningsTarget)
                                                                    .clamp(
                                                                        0.0,
                                                                        1.0),
                                                                minHeight: 7,
                                                                backgroundColor:
                                                                    Colors.white
                                                                        .withValues(
                                                                            alpha:
                                                                                0.18),
                                                                valueColor:
                                                                    const AlwaysStoppedAnimation<
                                                                        Color>(
                                                                        gold),
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                      const SizedBox(width: 14),
                                                      _GoldButton(
                                                        label: boardState
                                                                .platinumClaimed
                                                            ? _tr('✓ استلمتها',
                                                                '✓ استلمتها',
                                                                '✓ Claimed')
                                                            : _tr('استلم',
                                                                'استلم',
                                                                'Collect'),
                                                        enabled: boardState
                                                                    .seasonWinnings >=
                                                                PoolLeaderboardService
                                                                    .platinumWinningsTarget &&
                                                            !boardState
                                                                .platinumClaimed,
                                                        onTap:
                                                            _onClaimPlatinum,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 24),
                                  // PERFORMANCE (left after Youssef's swap)
                                  Expanded(
                                    child: panel(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: <Widget>[
                                          sectionTitle('PERFORMANCE',
                                              'إحصائيات اللاعب'),
                                          const SizedBox(height: 18),
                                          Expanded(
                                            child: GridView.count(
                                              crossAxisCount: 3,
                                              physics:
                                                  const NeverScrollableScrollPhysics(),
                                              mainAxisSpacing: 14,
                                              crossAxisSpacing: 14,
                                              childAspectRatio: 1.15,
                                              children: <Widget>[
                                                statCell(
                                                  icon: Icons
                                                      .sports_esports_rounded,
                                                  label: _tr('ماتشات',
                                                      'مباريات', 'Matches'),
                                                  value: fmt(profileState
                                                      .gamesPlayed),
                                                ),
                                                statCell(
                                                  icon: Icons
                                                      .emoji_events_rounded,
                                                  label: _tr(
                                                      'فوز', 'فوز', 'Won'),
                                                  value: fmt(
                                                      profileState.gamesWon),
                                                ),
                                                statCell(
                                                  icon: Icons
                                                      .military_tech_rounded,
                                                  label: _tr('كؤوس', 'كؤوس',
                                                      'Trophies'),
                                                  value:
                                                      fmt(boardState.trophies),
                                                ),
                                                statCell(
                                                  icon: Icons
                                                      .calendar_month_rounded,
                                                  label: _tr('مكاسب الموسم',
                                                      'أرباح الموسم',
                                                      'Season winnings'),
                                                  value: fmt(boardState
                                                      .seasonWinnings),
                                                ),
                                                statCell(
                                                  icon: Icons
                                                      .savings_rounded,
                                                  label: _tr('إجمالي المكاسب',
                                                      'إجمالي الأرباح',
                                                      'Total winnings'),
                                                  value: fmt(profileState
                                                      .lifetimeWinnings),
                                                ),
                                                statCell(
                                                  icon: Icons
                                                      .account_balance_wallet_rounded,
                                                  label: _tr('محفظة الكوينز',
                                                      'محفظة الكوينز',
                                                      'Coins wallet'),
                                                  value: fmt(walletState.coins),
                                                ),
                                                statCell(
                                                  icon: Icons
                                                      .sports_baseball_rounded,
                                                  label: _tr('كور دخلت',
                                                      'كرات أُدخلت',
                                                      'Balls potted'),
                                                  value: fmt(
                                                      profileState.ballsPotted),
                                                ),
                                                statCell(
                                                  icon: Icons.percent_rounded,
                                                  label: _tr('نسبة الفوز',
                                                      'نسبة الفوز', 'Win %'),
                                                  value:
                                                      profileState.gamesPlayed ==
                                                              0
                                                          ? '—'
                                                          : '${winPct.toStringAsFixed(0)}%',
                                                ),
                                                statCell(
                                                  icon: Icons
                                                      .local_fire_department_rounded,
                                                  label: _tr('سلسلة الفوز',
                                                      'سلسلة الفوز',
                                                      'Win streak'),
                                                  value: '$_winStreak',
                                                  note: _tr(
                                                    'الأفضل: ${profileState.bestWinStreak}',
                                                    'الأفضل: ${profileState.bestWinStreak}',
                                                    'Best: ${profileState.bestWinStreak}',
                                                  ),
                                                ),
                                                statCell(
                                                  icon: Icons
                                                      .workspace_premium_rounded,
                                                  label: _tr('الرتبة',
                                                      'الرتبة', 'Rank'),
                                                  value: rankTitle,
                                                  note: league.nameEn,
                                                ),
                                                statCell(
                                                  icon: Icons
                                                      .diamond_rounded,
                                                  label: _tr('مستوى VIP',
                                                      'مستوى VIP', 'VIP level'),
                                                  value: 'VIP $vipLevel',
                                                  note: '$vipInto / 1000',
                                                ),
                                                statCell(
                                                  icon: Icons
                                                      .leaderboard_rounded,
                                                  label: _tr('بطولات فاز بها',
                                                      'بطولات فاز بها',
                                                      'Tournaments won'),
                                                  value: fmt(profileState
                                                      .tournamentsWon),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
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
}

class _ProfileIconButton extends StatelessWidget {
  const _ProfileIconButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF1A1028).withValues(alpha: 0.86),
      shape: CircleBorder(
        side: BorderSide(
          color: const Color(0xFF9B4DFF).withValues(alpha: 0.5),
        ),
      ),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () {
          SoundManager.playClick();
          onTap();
        },
        child: SizedBox(
          width: 54,
          height: 54,
          child: Icon(icon, color: const Color(0xFFFFD477), size: 27),
        ),
      ),
    );
  }
}

class _CurrencyPill extends StatelessWidget {
  const _CurrencyPill({
    required this.icon,
    required this.color,
    required this.value,
  });

  final IconData icon;
  final Color color;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1028).withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: const Color(0xFF9B4DFF).withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.ltr,
        children: <Widget>[
          Icon(icon, color: color, size: 23),
          const SizedBox(width: 9),
          Text(
            value,
            style: const TextStyle(
              color: Color(0xFFF3EFFF),
              fontSize: 19,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.10),
        ),
      ),
      child: Column(
        children: <Widget>[
          Text(
            value,
            style: const TextStyle(
              color: Color(0xFFF3EFFF),
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: const Color(0xFFF3EFFF).withValues(alpha: 0.6),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _CueStatBar extends StatelessWidget {
  const _CueStatBar({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        SizedBox(
          width: 62,
          child: Text(
            label,
            style: TextStyle(
              color: const Color(0xFFF3EFFF).withValues(alpha: 0.75),
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (value / 100).clamp(0.0, 1.0),
              minHeight: 10,
              backgroundColor: Colors.white.withValues(alpha: 0.12),
              valueColor: const AlwaysStoppedAnimation<Color>(
                Color(0xFF9B4DFF),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 38,
          child: Text(
            '$value',
            textAlign: TextAlign.end,
            style: const TextStyle(
              color: Color(0xFFFFD477),
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ],
    );
  }
}

class _GoldButton extends StatelessWidget {
  const _GoldButton({
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 42,
      child: FilledButton(
        onPressed: enabled ? onTap : null,
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFFFFD477),
          foregroundColor: const Color(0xFF201600),
          disabledBackgroundColor: Colors.white.withValues(alpha: 0.12),
          disabledForegroundColor: Colors.white.withValues(alpha: 0.4),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 15,
            fontWeight: FontWeight.w900,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
        ),
        child: Text(label),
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
