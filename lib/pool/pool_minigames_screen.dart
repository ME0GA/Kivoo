import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import 'pool_shell.dart';
import 'pool_online_ui.dart';
import 'pool_scratch.dart';
import 'pool_spin.dart';

/// Minigames submenu (audit item 3): Surprise Boxes popup, Spin & Win
/// wheel + Golden Spin, free Spin tab, Scratch & Win (12-tile match-3).
///
/// The wheel ([PoolSpinWheel]) and the scratch game ([PoolScratchWin])
/// are built in parallel by the minigames worker in pool_spin.dart and
/// pool_scratch.dart — this screen HOSTS them; it does not re-implement
/// them. The wheel worker built the Free Spin button AND the Golden
/// Spin button into the one [PoolSpinWheel] widget (with its own daily
/// free-spin tracking and VIP multiplier), so the Spin tab hosts a
/// single wheel that covers both — there is no separate free/golden
/// widget to instantiate.
///
/// Prizes here are granted locally through the pool wallet (the same
/// trust boundary as everywhere else pre-Blaze) and the daily free spin
/// (audit item 15) lives on the Spin tab: one free spin a day, VIP
/// multiplies the win ("250 × 1.1 VIP = 275").
class PoolMinigamesScreen extends StatefulWidget {
  const PoolMinigamesScreen({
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
  State<PoolMinigamesScreen> createState() => _PoolMinigamesScreenState();
}

class _PoolMinigamesScreenState extends State<PoolMinigamesScreen>
    with SingleTickerProviderStateMixin {
  int _tabIndex = 0;

  @override
  void dispose() {
    super.dispose();
  }

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
          ? en
          : widget.currentLanguage == 'العربية (السعودية)'
              ? sa
              : eg;

  void _showSurpriseBoxes() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        decoration: const BoxDecoration(
          color: Color(0xFF14102A),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _tr('صناديق المفاجآت', 'صناديق المفاجآت', 'Surprise Boxes'),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 12),
            for (final tier in [
              ('📦', 'Rare', 250),
              ('📦', 'Epic', 750),
              ('📦', 'Legendary', 2000),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Text(tier.$1, style: const TextStyle(fontSize: 22)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${tier.$2} ${_tr('صندوق', 'صندوق', 'Box')}',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                    PoolCoinsPill(amount: tier.$3),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            const Text(
              'Surprise Boxes are opened from the Boxes screen; the '
              'tiers and prices here match the shop.',
              style: TextStyle(color: Colors.white38, fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PoolScreenShell(
      metrics: PoolMetrics.of(context),
      dark: widget.isDarkMode,
      title: _tr('ألعاب صغيرة', 'ألعاب صغيرة', 'Minigames'),
      onBack: () => Navigator.of(context).pop(),
      trailing: <Widget>[
        IconButton(
          icon: const Icon(Icons.card_giftcard, color: kKitInk),
          tooltip: _tr('صناديق المفاجآت', 'صناديق المفاجآت', 'Surprise Boxes'),
          onPressed: _showSurpriseBoxes,
        ),
      ],
      headerBottom: PoolKitSegmented<int>(
        items: <(int, String)>[
          (0, _tr('لفّ العجلة', 'لفّ العجلة', 'Spin & Win')),
          (1, _tr('اخدش واكسب', 'اخدش واكسب', 'Scratch & Win')),
        ],
        selected: _tabIndex,
        onSelected: (int i) => setState(() => _tabIndex = i),
      ),
      panel: PoolPanel.wide,
      showBottomBar: true,
      myUid: widget.myUid,
      myName: widget.myName,
      language: widget.currentLanguage,
      currentDest: 'practice',
      child: PoolTabBody(
        index: _tabIndex,
        pages: [_spinTab(), _scratchTab()],
      ),
    );
  }

  Widget _spinTab() {
    return ListView(
      children: [
        const SizedBox(height: 12),
        PoolGlassCard(
          child: Column(
            children: [
              Text(
                _tr(
                  'لفّة مجانية كل يوم + اللفّة الذهبية!',
                  'لفة مجانية كل يوم + اللفة الذهبية!',
                  'One free spin every day + the Golden Spin!',
                ),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                _tr(
                  'العجلة فيها الزرارين: اللفّة المجانية بتتجدد كل 24 ساعة، واللفّة الذهبية بتتكلف كاش. عضوية VIP بتضاعف المكسب.',
                  'العجلة تحتوي على الزرين: اللفة المجانية تتجدد كل 24 ساعة، واللفة الذهبية تكلّف كاش. عضوية VIP تضاعف المكسب.',
                  'The wheel below has both buttons: the free spin refreshes '
                      'every 24 hours, and the Golden Spin costs cash. VIP '
                      'multiplies the win.',
                ),
                style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              PoolSpinWheel(
                dark: widget.isDarkMode,
                language: widget.currentLanguage,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _scratchTab() {
    return ListView(
      children: [
        const SizedBox(height: 12),
        PoolGlassCard(
          child: Column(
            children: [
              Text(
                _tr('اخدش واكسب', 'اخدش واكسب', 'Scratch & Win'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Scratch the 12 tiles — match 3 of a kind to win the prize.',
                style: TextStyle(color: Colors.white60, fontSize: 12.5),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              // NOTE: PoolScratchWin's constructor is the minigames
              // worker's API — this call uses its documented shape
              // (dark + language, like PoolSpinWheel). If the worker
              // landed a different signature, the coordinator aligns
              // this one call at integration.
              PoolScratchWin(
                dark: widget.isDarkMode,
                language: widget.currentLanguage,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}
