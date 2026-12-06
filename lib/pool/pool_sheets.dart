import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_boxes.dart';
import 'pool_missions.dart';
import 'pool_pass.dart';
import 'pool_progress.dart';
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
  final missionsService = PoolMissionsService();
  final wallet = PoolWalletService();
  final pass = PoolPassService();
  final missions = await missionsService.todaysMissions();
  final boxProgress = await missionsService.boxProgress();
  final boxReady = await missionsService.isBoxReady();
  final hasSlot4 = await missionsService.hasSlot4();
  final cash = await wallet.cash();
  final nextReset = PoolMissionsService.nextResetAt();
  final remaining = nextReset.difference(DateTime.now());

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
              Row(
                children: [
                  const Text('🎯', style: TextStyle(fontSize: 26)),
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
              const SizedBox(height: 14),
              for (final m in missions) ...[
                _MissionRow(
                  dark: dark,
                  language: language,
                  mission: m,
                  onClaim: () async {
                    final def = await missionsService.claim(m.def.id);
                    if (def == null) return;
                    await wallet.addCoins(def.coins);
                    await pass.addPoints(def.points);
                    if (sheetContext.mounted) {
                      AppBanner.show(
                        sheetContext,
                        _trLang(
                          language,
                          'استلمت +${def.coins} 🪙 و +${def.points} ⭐',
                          'استلمت +${def.coins} 🪙 و +${def.points} ⭐',
                          'Claimed +${def.coins} 🪙 and +${def.points} ⭐',
                        ),
                        type: AppBannerType.success,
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
                      await missionsService.unlockSlot4();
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
                                if (!await missionsService.takeBox()) return;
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
              if (mission.locked)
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
                              final summary = await PoolProgress.grantReward(
                                boxReward: reward,
                              );
                              if (sheetContext.mounted) {
                                AppBanner.show(
                                  sheetContext,
                                  _trLang(
                                    language,
                                    'فتحت الصندوق: $summary',
                                    'فتحت الصندوق: $summary',
                                    'Opened the box: $summary',
                                  ),
                                  type: AppBannerType.success,
                                );
                                Navigator.of(sheetContext).pop();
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
                              final summary = await PoolProgress.grantReward(
                                boxReward: reward,
                              );
                              if (sheetContext.mounted) {
                                AppBanner.show(
                                  sheetContext,
                                  _trLang(
                                    language,
                                    'فتحت الصندوق: $summary',
                                    'فتحت الصندوق: $summary',
                                    'Opened the box: $summary',
                                  ),
                                  type: AppBannerType.success,
                                );
                                Navigator.of(sheetContext).pop();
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
