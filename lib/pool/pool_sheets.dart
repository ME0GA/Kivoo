import 'package:flutter/material.dart';
import '../services/connectivity_service.dart';
import '../widgets/offline_overlay.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_boxes.dart';
import 'pool_clubhouse_theme.dart';
import 'pool_collections.dart';
import 'pool_cues.dart';
import 'pool_hub_toasts.dart';
import 'pool_missions.dart';
import 'pool_missions_cubit.dart';
import 'pool_pass.dart';
import 'pool_pass_cubit.dart';
import 'pool_progress.dart';
import 'pool_social.dart';
import 'pool_store.dart';
import 'pool_wallet.dart';

/// Bottom sheets + dialogs for the stage 2 pool world:
/// Daily Missions, a box slot, Free Rewards, and the season-change
/// unclaimed-rewards popup.

String _trLang(String language, String eg, String sa, String en) =>
    language == 'English'
        ? en
        : language == 'العربية (السعودية)'
            ? sa
            : eg;

// ------------------------------------------------------------------
// Daily Missions
// ------------------------------------------------------------------

Future<void> showPoolMissionsSheet(
  BuildContext context, {
  required bool dark,
  required String language,
  required VoidCallback onChanged,
}) async {
  SoundManager.playClick();
  // Missions state lives in MissionsCubit (app root); refresh it, then
  // read the sheet's numbers from it. Claims go through the Cubit so
  // the hub counts/strip update live.
  final missionsCubit = context.read<MissionsCubit>();
  final passCubit = context.read<PassCubit>();
  final wallet = PoolWalletService();
  await missionsCubit.load();
  final missionsState = missionsCubit.state;
  final missions = missionsState.missions;
  final boxProgress = missionsState.boxProgress;
  final boxReady = missionsState.boxReady;
  final hasSlot4 = missionsState.hasSlot4;
  final cash = await wallet.cash();
  final nextReset = PoolMissionsService.nextResetAt();
  final remaining = nextReset.difference(DateTime.now());
  final bonusArrived = PoolMissionsService.bonusMissionArrived();
  final bonusIn = PoolMissionsService.untilBonusMission();

  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) {
      final ink = KivooTheme.ink(dark);
      final muted = KivooTheme.mutedFor(dark);
      return Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(sheetContext).size.height * 0.85,
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              Color(0xFF6B4423),
              Clubhouse.woodBase,
              Clubhouse.woodShadow,
            ],
          ),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
          border: const Border(
            top: BorderSide(color: Clubhouse.copper, width: 2),
          ),
          boxShadow: const <BoxShadow>[
            BoxShadow(color: Color(0xCC000000), blurRadius: 24),
          ],
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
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
              Row(
                children: [
                  const ClubhouseMark(size: 34),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _trLang(
                        language,
                        'المهام اليومية',
                        'المهام اليومية',
                        'Daily Missions',
                      ),
                      style: TextStyle(
                        color: ink,
                        fontSize: 19,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  Text(
                    _trLang(
                      language,
                      'مهام جديدة خلال ${poolCountdownText(remaining)}',
                      'مهام جديدة خلال ${poolCountdownText(remaining)}',
                      'New missions in ${poolCountdownText(remaining)}',
                    ),
                    style: TextStyle(color: muted, fontSize: 11),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _trLang(
                  language,
                  'خلّص المهام واجمع الكوينز و Pool Points!',
                  'أكمل المهام واجمع العملات ونقاط البول!',
                  'Complete missions to collect coins and Pool Points!',
                ),
                style: TextStyle(color: muted, fontSize: 13),
              ),
              // Mid-day bonus mission countdown ("New Mission in: Xh Ym").
              if (!bonusArrived) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: KivooTheme.violet.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: KivooTheme.violet.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Text('⏰', style: TextStyle(fontSize: 16)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _trLang(
                            language,
                            'مهمة جديدة هتوصل خلال: ${bonusIn.inHours}h ${bonusIn.inMinutes % 60}m',
                            'مهمة جديدة ستصل خلال: ${bonusIn.inHours}h ${bonusIn.inMinutes % 60}m',
                            'New Mission in: ${bonusIn.inHours}h ${bonusIn.inMinutes % 60}m',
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
              ],
              const SizedBox(height: 14),
              for (final m in missions) ...[
                _MissionRow(
                  dark: dark,
                  language: language,
                  mission: m,
                  onClaim: () async {
                    final def = await missionsCubit.claim(m.def.id);
                    if (def == null) return;
                    await wallet.addCoins(def.coins);
                    await passCubit.addPoints(def.points);
                    if (sheetContext.mounted) {
                      PoolHubToasts.showMissionComplete(
                        sheetContext,
                        language == 'English' ? def.titleEn : def.titleAr,
                      );
                      Navigator.of(sheetContext).pop();
                      onChanged();
                    }
                  },
                ),
                const SizedBox(height: 10),
              ],
              if (!hasSlot4) ...[
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      if (cash < PoolMissionsService.slot4PriceCash) {
                        AppBanner.show(
                          sheetContext,
                          _trLang(
                            language,
                            'معاكش كاش كفاية',
                            'ليس لديك كاش كافٍ',
                            'Not enough cash',
                          ),
                          type: AppBannerType.error,
                        );
                        return;
                      }
                      if (!await wallet.spendCash(
                        PoolMissionsService.slot4PriceCash,
                      )) {
                        return;
                      }
                      await missionsCubit.unlockSlot4();
                      if (sheetContext.mounted) {
                        Navigator.of(sheetContext).pop();
                        onChanged();
                      }
                    },
                    icon: const Icon(Icons.lock_open_rounded, size: 18),
                    label: Text(
                      _trLang(
                        language,
                        'افتح المهمة الرابعة بـ ${PoolMissionsService.slot4PriceCash} 💎 (معاك $cash)',
                        'افتح المهمة الرابعة بـ ${PoolMissionsService.slot4PriceCash} 💎 (لديك $cash)',
                        'Unlock the 4th mission for ${PoolMissionsService.slot4PriceCash} 💎 (you have $cash)',
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ink,
                      side: BorderSide(
                        color: KivooTheme.goldCoin.withValues(alpha: 0.5),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              // Mission box progress.
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: boxReady
                      ? KivooTheme.goldCoin.withValues(alpha: 0.14)
                      : (dark
                          ? Colors.white.withValues(alpha: 0.05)
                          : Colors.black.withValues(alpha: 0.04)),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: boxReady
                        ? KivooTheme.goldCoin
                        : (dark
                            ? Colors.white.withValues(alpha: 0.10)
                            : Colors.black.withValues(alpha: 0.08)),
                  ),
                ),
                child: Row(
                  children: [
                    const Text('📦', style: TextStyle(fontSize: 24)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _trLang(
                              language,
                              'صندوق المهام: $boxProgress / ${PoolMissionsService.boxProgressTarget}',
                              'صندوق المهام: $boxProgress / ${PoolMissionsService.boxProgressTarget}',
                              'Mission box: $boxProgress / ${PoolMissionsService.boxProgressTarget}',
                            ),
                            style: TextStyle(
                              color: ink,
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(5),
                            child: LinearProgressIndicator(
                              value: boxProgress /
                                  PoolMissionsService.boxProgressTarget,
                              minHeight: 6,
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.12),
                              valueColor: const AlwaysStoppedAnimation<Color>(
                                KivooTheme.goldCoin,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      height: 32,
                      child: FilledButton(
                        onPressed: boxReady
                            ? () async {
                                if (!await missionsCubit.takeBox()) return;
                                final slot =
                                    await PoolBoxesService().addBox('wooden');
                                if (sheetContext.mounted) {
                                  AppBanner.show(
                                    sheetContext,
                                    slot >= 0
                                        ? _trLang(
                                            language,
                                            'الصندوق الخشبي في المكان ${slot + 1} 📦',
                                            'الصندوق الخشبي في المكان ${slot + 1} 📦',
                                            'Wooden Box in slot ${slot + 1} 📦',
                                          )
                                        : _trLang(
                                            language,
                                            'أماكن الصناديق مليانة — افتح صندوق الأول',
                                            'أماكن الصناديق ممتلئة — افتح صندوقًا أولًا',
                                            'Box slots are full — open a box first',
                                          )
                                    ,
                                    type: slot >= 0
                                        ? AppBannerType.success
                                        : AppBannerType.error,
                                  );
                                  Navigator.of(sheetContext).pop();
                                  onChanged();
                                }
                              }
                            : null,
                        style: FilledButton.styleFrom(
                          backgroundColor: KivooTheme.goldCoin,
                          foregroundColor: const Color(0xFF201600),
                          padding:
                              const EdgeInsets.symmetric(horizontal: 12),
                          textStyle: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        child: Text(
                          _trLang(language, 'استلم', 'استلم', 'Claim'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _MissionRow extends StatelessWidget {
  const _MissionRow({
    required this.dark,
    required this.language,
    required this.mission,
    required this.onClaim,
  });

  final bool dark;
  final String language;
  final PoolMissionState mission;
  final VoidCallback onClaim;

  @override
  Widget build(BuildContext context) {
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final def = mission.def;
    final title = language == 'English' ? def.titleEn : def.titleAr;
    return Container(
      padding: const EdgeInsets.all(12),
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (mission.exclusive)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: KivooTheme.goldCoin.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: KivooTheme.goldCoin.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    _trLang(
                      language,
                      '👑 حصري للـ KIVOO PASS',
                      '👑 حصري للـ KIVOO PASS',
                      '👑 KIVOO PASS Exclusive',
                    ),
                    style: const TextStyle(
                      color: KivooTheme.goldCoin,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                )
              else if (mission.isBonus)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: KivooTheme.violet.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _trLang(language, '🎁 إضافية', '🎁 إضافية', '🎁 Bonus'),
                    style: TextStyle(
                      color: KivooTheme.violetLight,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                )
              else if (mission.locked)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _trLang(
                      language,
                      'المرحلة الجاية',
                      'المرحلة القادمة',
                      'Next stage',
                    ),
                    style: TextStyle(color: muted, fontSize: 10),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${mission.progress} / ${def.target}  •  +${def.coins} 🪙  •  +${def.points} ⭐',
            style: TextStyle(color: muted, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: LinearProgressIndicator(
                    value: (mission.progress / def.target).clamp(0.0, 1.0),
                    minHeight: 7,
                    backgroundColor: Colors.white.withValues(alpha: 0.12),
                    valueColor: AlwaysStoppedAnimation<Color>(
                      mission.done
                          ? KivooTheme.goldCoin
                          : KivooTheme.accent(dark),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                height: 30,
                child: FilledButton(
                  onPressed: mission.claimable ? onClaim : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: mission.claimable
                        ? KivooTheme.goldCoin
                        : Colors.white.withValues(alpha: 0.08),
                    foregroundColor: mission.claimable
                        ? const Color(0xFF201600)
                        : muted,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  child: Text(
                    mission.claimed
                        ? '✓'
                        : mission.locked
                            ? _trLang(language, 'مقفولة', 'مغلقة', 'Locked')
                            : mission.done
                                ? _trLang(language, 'استلم', 'استلم', 'Collect')
                                : '${mission.progress}/${def.target}',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------
// Box slot
// ------------------------------------------------------------------

Future<void> showPoolBoxSlotSheet(
  BuildContext context, {
  required bool dark,
  required String language,
  required int slotIndex,
  required PoolBoxSlot slot,
  required VoidCallback onChanged,
}) async {
  SoundManager.playClick();
  final wallet = PoolWalletService();
  final boxes = PoolBoxesService();
  final def = slot.boxId == null ? null : poolBoxDefById(slot.boxId!);
  final cash = await wallet.cash();
  final hasPremium = await PoolPassService().hasPremium();

  if (!context.mounted || def == null) return;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final ink = KivooTheme.ink(dark);
      final muted = KivooTheme.mutedFor(dark);
      final name = language == 'English' ? def.nameEn : def.nameAr;
      return Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF14102A) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: muted.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 16),
            const Text('📦', style: TextStyle(fontSize: 44)),
            const SizedBox(height: 8),
            Text(
              name,
              style: TextStyle(
                color: ink,
                fontSize: 19,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              slot.isReady
                  ? _trLang(language, 'جاهز يتفتح! 🎉', 'جاهز للفتح! 🎉', 'Ready to open! 🎉')
                  : _trLang(
                      language,
                      'يتفتح خلال ${poolCountdownText(slot.remaining)}',
                      'يُفتح خلال ${poolCountdownText(slot.remaining)}',
                      'Opens in ${poolCountdownText(slot.remaining)}',
                    ),
              style: TextStyle(color: muted, fontSize: 13),
            ),
            if (!slot.isReady && hasPremium) ...[
              const SizedBox(height: 4),
              Text(
                _trLang(
                  language,
                  '👑 معاك KIVOO PASS — الصناديق بتتفتح أسرع 2x',
                  '👑 لديك KIVOO PASS — الصناديق تُفتح أسرع 2x',
                  '👑 You have the KIVOO PASS — boxes unlock 2x faster',
                ),
                style: const TextStyle(
                  color: KivooTheme.goldCoin,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: FilledButton(
                      onPressed: slot.isReady
                          ? () async {
                              final reward =
                                  await boxes.openSlot(slotIndex);
                              if (reward == null) return;
                              await _grantBoxReward(reward);
                              if (sheetContext.mounted) {
                                Navigator.of(sheetContext).pop();
                                await showPoolBoxRevealDialog(
                                  sheetContext,
                                  dark: dark,
                                  language: language,
                                  reward: reward,
                                );
                                onChanged();
                              }
                            }
                          : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: KivooTheme.goldCoin,
                        foregroundColor: const Color(0xFF201600),
                      ),
                      child: Text(
                        _trLang(language, 'افتح الصندوق', 'افتح الصندوق', 'Open box'),
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: OutlinedButton(
                      onPressed: slot.isReady
                          ? null
                          : () async {
                              if (cash < def.instantCash) {
                                AppBanner.show(
                                  sheetContext,
                                  _trLang(
                                    language,
                                    'معاكش كاش كفاية',
                                    'ليس لديك كاش كافٍ',
                                    'Not enough cash',
                                  ),
                                  type: AppBannerType.error,
                                );
                                return;
                              }
                              if (!await wallet.spendCash(def.instantCash)) {
                                return;
                              }
                              final reward = await boxes.instantOpen(slotIndex);
                              if (reward == null) return;
                              await _grantBoxReward(reward);
                              if (sheetContext.mounted) {
                                Navigator.of(sheetContext).pop();
                                await showPoolBoxRevealDialog(
                                  sheetContext,
                                  dark: dark,
                                  language: language,
                                  reward: reward,
                                );
                                onChanged();
                              }
                            },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ink,
                        side: BorderSide(
                          color: KivooTheme.goldCoin.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        _trLang(
                          language,
                          'افتح فوراً بـ ${def.instantCash} 💎',
                          'افتح فورًا بـ ${def.instantCash} 💎',
                          'Open now for ${def.instantCash} 💎',
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

// ------------------------------------------------------------------
// Free Rewards (daily free coins)
// ------------------------------------------------------------------

/// Daily free reward: +1,000 coins, once a day. Returns true when it
/// granted (so the hub can refresh its button state).
Future<bool> claimPoolFreeReward() async {
  // Economy guard: never mark claimed or pay coins offline.
  if (!ConnectivityService.instance.isOnline) return false;
  const key = 'pool_free_reward_date';
  final prefs = await SharedPreferences.getInstance();
  final today = PoolMissionsService.dateKeyFor(DateTime.now());
  if (prefs.getString(key) == today) return false;
  await prefs.setString(key, today);
  await PoolWalletService().addCoins(1000, toPiggy: false);
  return true;
}

Future<bool> poolFreeRewardAvailable() async {
  const key = 'pool_free_reward_date';
  final prefs = await SharedPreferences.getInstance();
  final today = PoolMissionsService.dateKeyFor(DateTime.now());
  return prefs.getString(key) != today;
}

/// The daily gift, lifted out of the old hub body so the new hub can offer
/// the same thing instead of a placeholder. Claims through the one claim
/// function the app has, says what happened, then lets the caller reload.
Future<void> showPoolFreeRewardsFlow(
  BuildContext context, {
  required bool dark,
  required String language,
  Future<void> Function()? onChanged,
}) async {
  SoundManager.playClick();
  if (coinsNeedNet(context)) return;
  final granted = await claimPoolFreeReward();
  if (!context.mounted) return;
  AppBanner.show(
    context,
    granted
        ? _trLang(language, 'هدية اليوم: +1,000 🪙 🎁', 'هدية اليوم: +1,000 🪙 🎁',
            'Today\'s gift: +1,000 🪙 🎁')
        : _trLang(
            language,
            'استلمت هدية النهاردة خلاص — تعال بكرة 🎁',
            'استلمت هدية اليوم بالفعل — عُد غدًا 🎁',
            'Already claimed today\'s gift — come back tomorrow 🎁',
          ),
    type: granted ? AppBannerType.success : AppBannerType.info,
  );
  await onChanged?.call();
}

// ------------------------------------------------------------------
// Cushion Shot (trick-shot guide)
// ------------------------------------------------------------------

/// How cushion / trick shots work in Kivoo Pool: the guide for the
/// Settings "Cushion Shot" row. Everything here is real — the table
/// physics bounces the cue ball off the cushions, and spin (the
/// cue-ball diagram under the table) bends it after the bounce.
Future<void> showPoolCushionShotSheet(
  BuildContext context, {
  required bool dark,
  required String language,
}) async {
  SoundManager.playClick();
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) {
      final ink = KivooTheme.ink(dark);
      final muted = KivooTheme.mutedFor(dark);
      String tr(String eg, String sa, String en) =>
          _trLang(language, eg, sa, en);

      Widget row(IconData icon, String title, String body) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: KivooTheme.violet.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: KivooTheme.violetLight, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      body,
                      style: TextStyle(color: muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      }

      return Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(sheetContext).size.height * 0.85,
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF14102A) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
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
                tr('ضربة الباند', 'ضربة الحافة', 'Cushion Shot'),
                style: TextStyle(
                  color: ink,
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                tr(
                  'ضربة الباند هي ضربة الكورة البيضا بتلف في الباند قبل ما توصل لهدفها — للكور المستخبية ورا كور تانية.',
                  'ضربة الحافة هي أن ترتد الكرة البيضاء عن الحافة قبل أن تصل إلى هدفها — للكرات المختبئة خلف كرات أخرى.',
                  'A cushion shot bounces the cue ball off a rail before it reaches its target — for balls hidden behind other balls.',
                ),
                style: TextStyle(color: muted, fontSize: 13),
              ),
              const SizedBox(height: 16),
              row(
                Icons.undo_rounded,
                tr('صوّب على الباند الأول', 'صوّب على الحافة أولًا', 'Aim at the rail first'),
                tr(
                  'خط التصويب بيورّيك الكورة هتروح فين — صوّب على الباند بحيث الارتداد يودّي الكورة البيضا على هدفك.',
                  'خط التصويب يريك إلى أين ستذهب الكرة — صوّب على الحافة بحيث يوجّه الارتداد الكرة البيضاء نحو هدفك.',
                  'The aim guide shows where the ball goes — aim at the rail so the bounce sends the cue ball onto your target.',
                ),
              ),
              row(
                Icons.album_rounded,
                tr('اللفّة بتغيّر الارتداد', 'اللفّة تغيّر الارتداد', 'Spin changes the bounce'),
                tr(
                  'دوس على رسمة كورة الكيو وحط اللفّة على الجنب — اللفّة الجانبية بتوسّع أو تضيّق زاوية الارتداد بعد الباند.',
                  'اضغط على رسم كرة الكيو وضع اللفّة على الجانب — اللفّة الجانبية توسّع أو تضيّق زاوية الارتداد بعد الحافة.',
                  'Tap the cue-ball diagram and put side spin on it — side spin widens or tightens the bounce angle after the rail.',
                ),
              ),
              row(
                Icons.speed_rounded,
                tr('القوة المظبوطة', 'القوة المناسبة', 'The right power'),
                tr(
                  'ضربة قوية زيادة بتضيّع الدقة، وضربة ضعيفة مش هتوصل — جرّب قوة متوسطة (50–70%) لحد ما تحفظ الزوايا.',
                  'ضربة قوية جدًا تُضيّع الدقة، وضعيفة لن تصل — جرّب قوة متوسطة (50–70%) حتى تحفظ الزوايا.',
                  'Too hard loses accuracy, too soft never arrives — try medium power (50–70%) until you learn the angles.',
                ),
              ),
              row(
                Icons.emoji_events_rounded,
                tr('تدرّب في الـ Practice', 'تدرّب في التدريب', 'Practice it in Practice'),
                tr(
                  'وضع التدريب مفيهوش فاولات — جرّب ضربات الباند فيه براحتك قبل ما تلعبها في ماتش.',
                  'وضع التدريب بلا فاولات — جرّب ضربات الحافة فيه بحرية قبل أن تلعبها في مباراة.',
                  'Practice mode has no fouls — try cushion shots there freely before using them in a match.',
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

// ------------------------------------------------------------------
// Box rewards: grant + animated "You Got" reveal
// ------------------------------------------------------------------

/// Grants every part of a rolled box reward: coins/cash/cue through
/// [PoolProgress.grantReward], cue pieces through the cue collection,
/// holiday tokens into the wallet.
Future<void> _grantBoxReward(PoolBoxReward reward) async {
  await PoolProgress.grantReward(boxReward: reward);
  if (reward.cuePieces != null) {
    await PoolCueCollection.addPieces(
      reward.cuePieces!.cueId,
      reward.cuePieces!.count,
    );
  }
  if (reward.tokens > 0) {
    await PoolWalletService().addTokens(reward.tokens);
  }
}

/// One line of the "You Got" reveal.
class _RevealItem {
  const _RevealItem({required this.icon, required this.label});

  final String icon;
  final String label;
}

List<_RevealItem> _revealItemsForReward(PoolBoxReward reward) {
  final items = <_RevealItem>[
    _RevealItem(icon: '🪙', label: '+${reward.coins} coins'),
  ];
  if (reward.cash > 0) {
    items.add(_RevealItem(icon: '💎', label: '+${reward.cash} cash'));
  }
  if (reward.cueId != null) {
    items.add(
      _RevealItem(
        icon: '🎱',
        label: 'New cue: ${poolCueById(reward.cueId).name}',
      ),
    );
  }
  if (reward.cuePieces != null) {
    items.add(
      _RevealItem(
        icon: '🧩',
        label:
            '+${reward.cuePieces!.count} pieces: ${poolCueById(reward.cuePieces!.cueId).name}',
      ),
    );
  }
  if (reward.tokens > 0) {
    items.add(
      _RevealItem(icon: '🎟️', label: '+${reward.tokens} holiday tokens'),
    );
  }
  return items;
}

/// Animated multi-item "You Got" reveal dialog (video 1/2): the box
/// bursts open and the rewards appear one by one with a pop animation.
/// The player can tap Collect any time to skip the rest.
Future<void> showPoolBoxRevealDialog(
  BuildContext context, {
  required bool dark,
  required String language,
  required PoolBoxReward reward,
}) async {
  SoundManager.playClick();
  final items = _revealItemsForReward(reward);
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      final ink = KivooTheme.ink(dark);
      final muted = KivooTheme.mutedFor(dark);
      return _BoxRevealDialog(
        dark: dark,
        ink: ink,
        muted: muted,
        items: items,
        legendary: reward.legendary,
        title: _trLang(language, 'مبروك! 🎉', 'مبروك! 🎉', 'You Got! 🎉'),
        legendaryLabel: _trLang(
          language,
          '⭐ LEGENDARY! كوينز ×2 + عصاية كاملة!',
          '⭐ LEGENDARY! كوينز ×2 + عصا كاملة!',
          '⭐ LEGENDARY! Double coins + a full cue!',
        ),
        collectLabel: _trLang(language, 'اجمع', 'اجمع', 'Collect'),
      );
    },
  );
}

class _BoxRevealDialog extends StatefulWidget {
  const _BoxRevealDialog({
    required this.dark,
    required this.ink,
    required this.muted,
    required this.items,
    required this.legendary,
    required this.title,
    required this.legendaryLabel,
    required this.collectLabel,
  });

  final bool dark;
  final Color ink;
  final Color muted;
  final List<_RevealItem> items;
  final bool legendary;
  final String title;
  final String legendaryLabel;
  final String collectLabel;

  @override
  State<_BoxRevealDialog> createState() => _BoxRevealDialogState();
}

class _BoxRevealDialogState extends State<_BoxRevealDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  int _shown = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    _revealNext();
  }

  Future<void> _revealNext() async {
    // One item every ~450ms, like the video's staggered reveal.
    while (mounted && _shown < widget.items.length) {
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (!mounted) return;
      setState(() => _shown++);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final allShown = _shown >= widget.items.length;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 32),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: widget.dark ? const Color(0xFF14102A) : Colors.white,
          borderRadius: BorderRadius.circular(KivooTheme.rXl),
          border: Border.all(
            color: widget.legendary
                ? KivooTheme.goldCoin
                : KivooTheme.violet.withValues(alpha: 0.5),
            width: widget.legendary ? 2 : 1,
          ),
          boxShadow: KivooTheme.glow(
            widget.legendary ? KivooTheme.goldCoin : KivooTheme.violet,
            alpha: 0.4,
            blur: 28,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('📦', style: TextStyle(fontSize: 52)),
            const SizedBox(height: 8),
            Text(
              widget.title,
              style: TextStyle(
                color: widget.ink,
                fontSize: 22,
                fontWeight: FontWeight.w900,
              ),
            ),
            if (widget.legendary) ...[
              const SizedBox(height: 6),
              Text(
                widget.legendaryLabel,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: KivooTheme.goldCoin,
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
            const SizedBox(height: 14),
            for (var i = 0; i < widget.items.length; i++)
              AnimatedOpacity(
                opacity: i < _shown ? 1 : 0,
                duration: const Duration(milliseconds: 250),
                child: AnimatedScale(
                  scale: i < _shown ? 1 : 0.6,
                  duration: const Duration(milliseconds: 250),
                  child: Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: widget.dark
                          ? Colors.white.withValues(alpha: 0.06)
                          : Colors.black.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Text(
                          widget.items[i].icon,
                          style: const TextStyle(fontSize: 20),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            widget.items[i].label,
                            style: TextStyle(
                              color: widget.ink,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(
                  backgroundColor: KivooTheme.goldCoin,
                  foregroundColor: const Color(0xFF201600),
                  textStyle: const TextStyle(fontWeight: FontWeight.w900),
                ),
                child: Text(
                  allShown
                      ? widget.collectLabel
                      : '${widget.collectLabel} (${_shown}/${widget.items.length})',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------
// Reward cards + season-change / past-season popups
// ------------------------------------------------------------------

String _passRewardIcon(PoolPassReward r) {
  switch (r.kind) {
    case 'coins':
      return '🪙';
    case 'cash':
      return '💎';
    case 'box':
      return '📦';
    case 'cue':
      return '🎱';
    case 'avatar':
      return '😎';
    case 'chatPack':
      return '💬';
    case 'frame':
      return '🖼️';
    case 'tokens':
      return '🎟️';
    default:
      return '✨';
  }
}

String _passRewardText(PoolPassReward r) {
  switch (r.kind) {
    case 'coins':
      return '${r.coins} coins';
    case 'cash':
      return '${r.cash} cash';
    case 'box':
      return poolBoxDefById(r.boxId!).nameEn;
    case 'cue':
      return poolCueById(r.cueId).name;
    case 'avatar':
      return poolAvatarById(r.avatarId).nameEn;
    case 'chatPack':
      return poolChatPackNameEn(r.chatPackId);
    case 'frame':
      return poolFrameById(r.frameId).nameEn;
    case 'tokens':
      return '${r.tokens} holiday tokens';
    default:
      return 'Emote';
  }
}

String poolChatPackNameEn(String? id) {
  for (final pack in kPoolChatPacks) {
    if (pack.id == id) return pack.nameEn;
  }
  return 'Chat Pack';
}

/// One Pool Pass reward as a card (used by the season-change sheet and
/// the past-season popup — rewards are shown as CARDS, not a text
/// list, like the video).
class PoolRewardCard extends StatelessWidget {
  const PoolRewardCard({
    super.key,
    required this.dark,
    required this.reward,
  });

  final bool dark;
  final PoolPassReward reward;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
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
          Text(_passRewardIcon(reward), style: const TextStyle(fontSize: 26)),
          const SizedBox(height: 6),
          Text(
            _passRewardText(reward),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: KivooTheme.ink(dark),
              fontSize: 12,
              fontWeight: FontWeight.w800,
              height: 1.25,
            ),
          ),
        ],
      ),
    );
  }
}

/// Season-change popup: the finished season's unclaimed rewards, shown
/// as a grid of CARDS (not a text list). The hub calls this after
/// [PoolPassService.rolloverIfEnded]; the pass screen reuses it for
/// the past-season preview.
Future<void> showPoolSeasonChangeSheet(
  BuildContext context, {
  required bool dark,
  required String language,
  required String seasonName,
  required List<PoolPassReward> rewards,
}) async {
  SoundManager.playClick();
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) {
      final ink = KivooTheme.ink(dark);
      final muted = KivooTheme.mutedFor(dark);
      return Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(sheetContext).size.height * 0.85,
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF14102A) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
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
                _trLang(
                  language,
                  'الموسم خلص! 🎉',
                  'انتهى الموسم! 🎉',
                  'Season over! 🎉',
                ),
                style: TextStyle(
                  color: ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _trLang(
                  language,
                  'دي الجوايز اللي مستلمتهاش من موسم $seasonName:',
                  'هذه الجوائز التي لم تستلمها من موسم $seasonName:',
                  'Here are your unclaimed rewards from the $seasonName season:',
                ),
                style: TextStyle(color: muted, fontSize: 13),
              ),
              const SizedBox(height: 16),
              if (rewards.isEmpty)
                Text(
                  _trLang(
                    language,
                    'مفيش جوايز فاتتك — استلمت كل حاجة 👏',
                    'لا توجد جوائز فائتة — استلمت كل شيء 👏',
                    'No rewards missed — you claimed everything 👏',
                  ),
                  style: TextStyle(color: ink, fontSize: 14),
                )
              else
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: 0.95,
                  ),
                  itemCount: rewards.length,
                  itemBuilder: (context, index) => PoolRewardCard(
                    dark: dark,
                    reward: rewards[index],
                  ),
                ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: FilledButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  style: FilledButton.styleFrom(
                    backgroundColor: KivooTheme.goldCoin,
                    foregroundColor: const Color(0xFF201600),
                    textStyle: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                  child: Text(_trLang(language, 'تمام', 'تمام', 'Got it')),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Past-season standalone popup (video 3): the season name, a preview
/// of its premium rewards as cards, the real-money price, a Buy button
/// and a "No, thanks" button. Returns true when the purchase was
/// granted ([onBuy] does the store buy + the grant and reports back).
Future<bool> showPoolPastSeasonPopup(
  BuildContext context, {
  required bool dark,
  required String language,
  required String seasonName,
  required int reachedLevel,
  required List<PoolPassReward> rewards,
  required Future<bool> Function() onBuy,
}) async {
  SoundManager.playClick();
  final preview = rewards.take(6).toList();
  final extra = rewards.length - preview.length;
  var bought = false;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      final ink = KivooTheme.ink(dark);
      final muted = KivooTheme.mutedFor(dark);
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF14102A) : Colors.white,
            borderRadius: BorderRadius.circular(KivooTheme.rXl),
            border: Border.all(
              color: KivooTheme.goldCoin.withValues(alpha: 0.5),
            ),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text('👑', style: TextStyle(fontSize: 28)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _trLang(
                          language,
                          'جوايز موسم $seasonName',
                          'جوائز موسم $seasonName',
                          '$seasonName season rewards',
                        ),
                        style: TextStyle(
                          color: ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _trLang(
                    language,
                    'وصلت للمستوى $reachedLevel الموسم اللي فات — خد كل جوايز الـ KIVOO PASS بتاعته دلوقتي!',
                    'وصلت إلى المستوى $reachedLevel في الموسم الماضي — احصل على كل جوائز KIVOO PASS الخاصة به الآن!',
                    'You reached level $reachedLevel last season — get all its KIVOO PASS rewards now!',
                  ),
                  style: TextStyle(color: muted, fontSize: 13, height: 1.5),
                ),
                const SizedBox(height: 14),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: 0.95,
                  ),
                  itemCount: preview.length,
                  itemBuilder: (context, index) => PoolRewardCard(
                    dark: dark,
                    reward: preview[index],
                  ),
                ),
                if (extra > 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    _trLang(
                      language,
                      '+ $extra جايزة كمان',
                      '+ $extra جائزة أخرى',
                      '+ $extra more rewards',
                    ),
                    style: TextStyle(
                      color: KivooTheme.goldCoin,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    onPressed: () async {
                      bought = await onBuy();
                      if (dialogContext.mounted) {
                        Navigator.of(dialogContext).pop();
                      }
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: KivooTheme.goldCoin,
                      foregroundColor: const Color(0xFF201600),
                      textStyle: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                    child: Text(
                      _trLang(
                        language,
                        'اشتريها بـ ${PoolStoreService.instance.priceLabel(kPoolPastSeasonProduct)} (فلوس حقيقية)',
                        'اشترِها بـ ${PoolStoreService.instance.priceLabel(kPoolPastSeasonProduct)} (أموال حقيقية)',
                        'Buy for ${PoolStoreService.instance.priceLabel(kPoolPastSeasonProduct)} (real money)',
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: Text(
                      _trLang(language, 'لا، شكراً', 'لا، شكرًا', 'No, thanks'),
                      style: TextStyle(
                        color: muted,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  return bought;
}
