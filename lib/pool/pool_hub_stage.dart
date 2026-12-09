import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontVariation;

import 'package:flutter/material.dart';

import 'pool_clubs_screen.dart';
import 'pool_cues_hub_screen.dart';
import 'pool_leaderboard_screen.dart';
import 'pool_minigames_hub_screen.dart';
import 'pool_tournament_screen.dart';
import 'pool_minigames_screen.dart';
import 'pool_mode_card.dart';
import 'pool_profile_screen.dart';
import 'pool_stats_hub_screen.dart';
import 'pool_missions_hub_screen.dart';
import 'pool_settings_hub_screen.dart';
import 'pool_rewards_screen.dart';
import 'pool_shell.dart';
import 'pool_sheets.dart';
import 'pool_settings_screen.dart';
import 'pool_shop_screen.dart';
import 'pool_duel_screen.dart';
import 'pool_venues_screen.dart';

/// The waiting state's gold: the frame, the shimmer and the glow use it.
/// Saturated rather than pale on purpose: Muse judged the first cut at 1x on
/// the full hub and read the frame as too light, which the 6x crop hid.
const Color _bonusGold = Color(0xFFEFB53C);

/// A live pill on a drawn plate: the coin count, the two countdowns, and the
/// bonus pill, which becomes a button while the free reward is waiting.
Widget _hubPill(
  double s,
  double x,
  double y,
  double w,
  double h,
  Widget child, {
  // Muse's real pill art, when she has delivered it for this pill. Drawn at
  // her 2x cut in the same reference box, so nothing is rescaled.
  String? plate,
  // Set on the bonus pill so a test can find it in either state.
  Key? key,
  // Non-null makes the whole pill the tap target, not just its lettering.
  VoidCallback? onTap,
  // Non-null draws the waiting state: a light gold frame, a faint gold
  // shimmer and a small pulse, all driven by this animation's 0..1 phase.
  Animation<double>? glow,
}) {
  Widget body(double? phase) => Stack(
    children: <Widget>[
      if (plate == null)
        const Positioned.fill(
          child: PoolNeonPlate(k: 1.25, radius: 13, lift: true),
        )
      else
        Positioned.fill(
          child: Image.asset(
            plate,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.high,
          ),
        ),
      if (phase != null) ...<Widget>[
        // The shimmer first and narrow, so it reads as a highlight crossing
        // the plate rather than a wash over it; the frame sits on top of it.
        Positioned.fill(
          child: IgnorePointer(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment(-1.7 + 3.4 * phase, -0.6),
                    end: Alignment(-1.1 + 3.4 * phase, 0.6),
                    colors: <Color>[
                      _bonusGold.withValues(alpha: 0),
                      _bonusGold.withValues(alpha: 0.14),
                      _bonusGold.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            // A border only, on purpose: a BoxShadow behind a shape with no
            // fill shows through the pill's own transparent interior and
            // washes the plate out beige.
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: _bonusGold.withValues(alpha: 0.92 + 0.08 * phase),
                  width: 2.2,
                ),
              ),
            ),
          ),
        ),
      ],
      Center(child: child),
    ],
  );

  final Widget pill = glow == null
      ? body(null)
      : AnimatedBuilder(
          animation: glow,
          builder: (BuildContext context, Widget? _) {
            final double phase = glow.value;
            return Transform.scale(
              scale: 1 + 0.03 * Curves.easeInOut.transform(phase),
              child: body(phase),
            );
          },
        );
  return Positioned(
    key: key,
    left: x * s,
    top: y * s,
    width: w * s,
    height: h * s,
    child: onTap == null
        ? pill
        : GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: pill,
          ),
  );
}

Widget _hubPillLabel(String text) => Text(
  text,
  maxLines: 1,
  softWrap: false,
  style: const TextStyle(
    fontFamily: 'Cinzel',
    fontSize: 10.5,
    height: 1.0,
    letterSpacing: 0.4,
    color: kChromeInk,
    fontVariations: <FontVariation>[FontVariation('wght', 700)],
  ),
);

Widget _hubPillValue(String text, double size) => Text(
  text,
  maxLines: 1,
  softWrap: false,
  style: TextStyle(
    fontFamily: 'Cinzel',
    fontSize: size,
    height: 1.0,
    color: const Color(0xFFFFFFFF),
    fontVariations: const <FontVariation>[FontVariation('wght', 700)],
  ),
);

/// The hub built as real widgets. Static words are the reference's own art,
/// kept whole; the values that change are live text in Cinzel Bold sitting
/// in the gap the reference's own digits left.
class PoolHubStage extends StatefulWidget {
  const PoolHubStage({
    super.key,
    this.stage = 2,
    this.myUid = 'local',
    this.myName = 'Player',
    this.currentLanguage = 'en',
    this.isDarkMode = true,
    this.coins,
    this.eventRemaining,
    this.bonusRemaining,
    this.bonusClaimable = false,
    this.onClaimBonus,
    this.bonusPulse,
    this.missionsDone,
    this.missionsTotal,
    this.practicePct,
    this.onChanged,
    this.onPlayVsAi,
  });

  final int stage;
  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// Live values handed in by the hub screen. Left null they fall back to the
  /// design's own sample values, which is what the stills and the wiring
  /// tests render, so nothing about those changes.
  final int? coins;
  final Duration? eventRemaining;
  final Duration? bonusRemaining;

  /// True while today's free reward is still there to take. The header's
  /// bonus pill reads as claimable and becomes a button; once it is taken
  /// the pill goes back to counting down to the next one.
  final bool bonusClaimable;

  /// Claims that reward. The hub screen passes its own handler, which calls
  /// the same claim the settings row calls.
  final Future<void> Function()? onClaimBonus;

  /// Test seam for the waiting pill's glow; see [PoolHubHeaderBand.bonusPulse].
  final double? bonusPulse;
  final int? missionsDone;
  final int? missionsTotal;
  final double? practicePct;

  /// Called after something on the hub changed the player's state, so the
  /// screen that owns the wallet can reload it.
  final Future<void> Function()? onChanged;

  /// Starts a labelled vs-AI game. The venues screen pops 'play_vs_ai' when
  /// the queue times out and the player takes the AI over waiting, and the
  /// hub screen owns the game start, so the stage hands it that result
  /// instead of swallowing it.
  final VoidCallback? onPlayVsAi;

  @override
  State<PoolHubStage> createState() => _PoolHubStageState();
}

class _PoolHubStageState extends State<PoolHubStage> {
  static const double _refW = 1600;
  static const double _refH = 695;
  /// Her composition runs from the rail's left edge to the bar's right edge:
  /// canvas 128..1570. The 128 left of the rail and the 30 right of the bar
  /// are canvas padding, not design margins, so this is the box that gets
  /// fitted to the screen. Fitting her whole 1600 canvas instead is what left
  /// a strip of nothing between the rail and the screen edge.
  static const double _frameLeft = 128;
  static const double _frameW = 1442;

  Duration _event = const Duration(hours: 3, minutes: 12, seconds: 44);
  Duration _bonus = const Duration(hours: 1, minutes: 22);
  late final Timer _tick;
  /// The hub screen hands in the wallet's real balance. Left null there is
  /// nothing to show, and nothing is what it shows: the design's 12,450 was
  /// a number in a picture, and a player reading it would think it was theirs.
  int get _coins => widget.coins ?? 0;

  @override
  void initState() {
    super.initState();
    _event = widget.eventRemaining ?? _event;
    _bonus = widget.bonusRemaining ?? _bonus;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_event.inSeconds > 0) _event -= const Duration(seconds: 1);
        if (_bonus.inSeconds > 0) _bonus -= const Duration(seconds: 1);
      });
    });
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  /// Every control on the hub goes somewhere real. Anything without a
  /// destination yet says so out loud instead of pretending to work.
  Future<void> _go(BuildContext context, String dest) async {
    if (dest == 'home') {
      // Home leaves the pool hub for whatever opened it, which is the app's
      // games list. Nothing new is invented here.
      Navigator.of(context).maybePop();
      return;
    }
    final Widget? screen = poolHubDestination(
      dest,
      myUid: widget.myUid,
      myName: widget.myName,
      currentLanguage: widget.currentLanguage,
      isDarkMode: widget.isDarkMode,
      onPlayVsAi: widget.onPlayVsAi,
    );
    if (screen == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text('$dest is not built yet'),
        ),
      );
      return;
    }
    if (dest == 'duel') {
      // The 1v1 card's screen reports back when the queue times out: the
      // venues screen pops 'play_vs_ai' if the player takes the AI over
      // waiting. That result starts the vs-AI game, exactly as the hub did
      // it before this hub was rebuilt. Every other destination keeps the
      // plain push it had.
      final String? result = await Navigator.of(context).push<String>(
        MaterialPageRoute<String>(builder: (_) => screen),
      );
      if (!mounted) return;
      if (result == 'play_vs_ai') widget.onPlayVsAi?.call();
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  String _comma(int v) => _hubComma(v);

  String _clock(Duration d) => _hubClock(d);

  static const bottomActions = <(String, IconData, String)>[
    ('PRACTICE', Icons.sports_esports_rounded, 'practice'),
    ('PLAY VS KIVOO AI', Icons.smart_toy_rounded, 'duel'),
    ('POOL PASS', Icons.workspace_premium_rounded, 'rewards'),
  ];

  @override
  Widget build(BuildContext context) {
    // One fixed 1600x695 box holds the whole hub, every child positioned in
    // the reference's own coordinates, and a single FittedBox scales that box
    // to the screen. Two canvases can no longer disagree about the scale.
    const double s = 1;
    final EdgeInsets safe = MediaQuery.of(context).padding;
    return ColoredBox(
      // Anything the cover scale leaves outside the box is dark, never white.
      color: const Color(0xFF0B0805),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints cc) {
      // The scale the frame is drawn at, so the room behind it can be drawn
      // at that same scale and origin and run under the safe inset.
      final double ck = math.max(
        math.max(1.0, cc.maxWidth - safe.left - safe.right) / _frameW,
        cc.maxHeight / _refH,
      );
      return Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // The room, full bleed. Her bg plate is 1600 reference px wide
          // against a 1442 frame, so at the frame's own scale it reaches 128
          // reference px past the rail and 30 past the bar: that is what
          // fills the strip the safe inset would otherwise leave dark, and
          // it is the same art at the same scale as the frame's own plate,
          // so the two meet without a seam.
          Positioned(
            left: safe.left - _frameLeft * ck,
            top: 0,
            width: _refW * ck,
            height: _refH * ck,
            child: Image.asset('assets/hub/bg_plate.png', fit: BoxFit.fill),
          ),
          Padding(
        // The real safe inset stays clear sideways, so a landscape notch
        // cannot sit over the rail, and only sideways: the vertical framing
        // stays exactly what it is without an inset, because a top inset in
        // landscape would cost the bar 6px off the bottom for a case that
        // does not happen. The sub-screens use this same frame and this same
        // padding, which is what keeps the hub and the chrome on one x.
        padding: EdgeInsets.only(left: safe.left, right: safe.right),
        child: FittedBox(
        // Top-left, not centred: her frame is taller than a phone's aspect,
        // so the cover fit takes the difference off the bottom, where she
        // left 58 reference px of air under the bar, and never off the top,
        // where the crest is.
        alignment: Alignment.topLeft,
        fit: BoxFit.cover,
      child: SizedBox(
        width: _frameW,
        height: _refH,
        child: ClipRect(
          child: Stack(
            children: <Widget>[
              Positioned(
                left: -_frameLeft,
                top: 0,
                width: _refW,
                height: _refH,
                child: Builder(
          builder: (BuildContext context) {
        Widget art(String name, double x, double y, double w, double h) =>
            Positioned(
              left: x * s,
              top: y * s,
              width: w * s,
              height: h * s,
              child: Image.asset('assets/hub/$name.png', fit: BoxFit.fill),
            );
        Widget live(
          String name,
          double x,
          double y,
          double w,
          double h,
          String text,
          double size, {
          double rightInset = 12,
          bool underLabel = false,
          Color color = const Color(0xFFE9D3A2),
        }) {
          return Positioned(
            left: x * s,
            top: y * s,
            width: w * s,
            height: h * s,
            child: Stack(
              children: <Widget>[
                // The cleaned plate already carries the icon, the ring and
                // the engraved label, with the digits removed and the gap
                // filled. Nothing is drawn over it but the value.
                Image.asset('assets/hub/$name.png', fit: BoxFit.fill),
                if (underLabel)
                  Positioned(
                    left: w * 0.315 * s,
                    right: w * 0.05 * s,
                    bottom: h * 0.085 * s,
                    child: Text(
                      text,
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontFamily: 'Cinzel',
                        fontSize: size * s,
                        height: 1.0,
                        color: color,
                        fontVariations: const <FontVariation>[
                          FontVariation('wght', 700),
                        ],
                      ),
                    ),
                  )
                else
                Positioned.fill(
                  child: Padding(
                    padding: EdgeInsets.only(right: rightInset * s),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        text,
                        style: TextStyle(
                          fontFamily: 'Cinzel',
                          fontSize: size * s,
                          height: 1.0,
                          color: color,
                          fontVariations: const <FontVariation>[
                            FontVariation('wght', 700),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        return Material(
          color: Colors.transparent,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              // Top HUD background.
              Positioned(
                left: 0,
                top: 0,
                width: 1600,
                height: 105,
                child: Container(
                  color: Colors.transparent,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: Color(0x668E43C7),
                          width: 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Player identity.
              Positioned(
                left: 18,
                top: 12,
                width: 390,
                height: 78,
                child: Row(
                  children: [
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFFE7B84B),
                            Color(0xFF812BE0),
                            Color(0xFF220B42),
                          ],
                        ),
                        border: Border.all(
                          color: const Color(0xFFFFD76A),
                          width: 2,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x887B20E8),
                            blurRadius: 14,
                          ),
                        ],
                      ),
                      child: Center(
                        child: Text(
                          widget.myName.isEmpty
                              ? 'P'
                              : widget.myName[0].toUpperCase(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 34,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.myName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 9),
                          Container(
                            height: 13,
                            decoration: BoxDecoration(
                              color: const Color(0xFF170A29),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: const Color(0xFF9D54E8),
                              ),
                            ),
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: 0.42,
                              child: Container(
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [
                                      Color(0xFFFFD86A),
                                      Color(0xFFB64DFF),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Clubs.
              Positioned(
                left: 430,
                top: 8,
                width: 130,
                height: 88,
                child: _HubTopButton(
                  icon: Icons.workspace_premium,
                  label: 'Clubs',
                  onTap: () => _go(context, 'club'),
                ),
              ),

              // Real coin balance.
              Positioned(
                left: 590,
                top: 27,
                width: 185,
                height: 48,
                child: Image.asset(
                  'assets/hub/pill_coins.png',
                  fit: BoxFit.contain,
                ),
              ),
              Positioned(
                left: 672,
                top: 36,
                width: 78,
                height: 28,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _comma(_coins),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),

              // Shop.
              Positioned(
                left: 1120,
                top: 8,
                width: 120,
                height: 88,
                child: _HubTopButton(
                  icon: Icons.shopping_cart,
                  label: 'Shop',
                  onTap: () => _go(context, 'shop'),
                ),
              ),

              // Gifts.
              Positioned(
                left: 1280,
                top: 8,
                width: 120,
                height: 88,
                child: _HubTopButton(
                  icon: Icons.card_giftcard,
                  label: 'Gifts',
                  onTap: () => _go(context, 'rewards'),
                ),
              ),

              // Settings.
              Positioned(
                left: 1450,
                top: 8,
                width: 110,
                height: 88,
                child: _HubTopButton(
                  icon: Icons.settings,
                  label: 'Settings',
                  onTap: () => _go(context, 'settings'),
                ),
              ),

              // Seven illustrated game mode cards.
              for (final (int index, String label, String dest, String artwork, String? ball)
                  in <(int, String, String, String, String?)>[
                (0, '1 VS 1', 'duel', 'assets/muse/cards/card_1v1.png', 'assets/muse/cards/ball_1.png'),
                (1, 'EVENTS', 'tournament', 'assets/muse/cards/card_tournament.png', 'assets/muse/cards/ball_8.png'),
                (2, 'SPECIAL', 'special', 'assets/hub/hub_blitz.png', null),
                (3, '9 BALL', 'nine_ball', 'assets/hub/hub_cuprun.png', null),
                (4, 'NO GUIDE', 'no_guide', 'assets/hub/hub_trials.png', null),
                (5, 'ARCADE', 'practice', 'assets/hub/hub_arcade.png', null),
                (6, 'FRIENDS', 'club', 'assets/hub/hub_squad.png', null),
              ])
                Positioned(
                  left: 195 + (index * 192),
                  top: 225,
                  width: 176,
                  height: 132,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(13),
                      onTap: () {
                        if (dest == 'special' ||
                            dest == 'nine_ball' ||
                            dest == 'no_guide') {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('$label is coming soon')),
                          );
                        } else {
                          _go(context, dest);
                        }
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(
                            color: const Color(0xFFFFD477),
                            width: 1.5,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x887B35C8),
                              blurRadius: 15,
                              spreadRadius: 1,
                              offset: Offset(0, 4),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(11),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              if (ball != null)
                                PoolModeCardSlot(
                                  card: PoolModeCard(
                                    label: label,
                                    dest: dest,
                                    plate: artwork,
                                    ball: ball,
                                    width: 176,
                                    gap: 0,
                                  ),
                                  s: 1,
                                )
                              else
                                Image.asset(
                                  artwork,
                                  fit: BoxFit.cover,
                                  filterQuality: FilterQuality.high,
                                ),

                              // Dark cinematic title gradient.
                              const DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.transparent,
                                      Color(0x22070012),
                                      Color(0xEE090313),
                                    ],
                                    stops: [0.25, 0.55, 1],
                                  ),
                                ),
                              ),

                              // Gold title plate.
                              Positioned(
                                left: 7,
                                right: 7,
                                bottom: 7,
                                height: 29,
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [
                                        Color(0xFFE7BD68),
                                        Color(0xFF8F5A22),
                                        Color(0xFFEAC878),
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: const Color(0xFFFFE7A0),
                                      width: 0.8,
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    label,
                                    maxLines: 1,
                                    style: const TextStyle(
                                      color: Color(0xFF21102D),
                                      fontFamily: 'Cinzel',
                                      fontSize: 12,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 1.1,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // Bottom action buttons.
              for (var i = 0; i < bottomActions.length; i++)
                Positioned(
                  left: 250 + (i * 375),
                  top: 405,
                  width: 330,
                  height: 76,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => _go(context, bottomActions[i].$3),
                      child: Ink(
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [
                              Color(0xFF39204F),
                              Color(0xFF170D26),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: const Color(0xFFFFD477),
                            width: 1.2,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x557B35C8),
                              blurRadius: 12,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              bottomActions[i].$2,
                              color: const Color(0xFFFFD477),
                              size: 27,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              bottomActions[i].$1,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.1,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              // Notifications button.
              Positioned(
                left: 55,
                top: 570,
                width: 58,
                height: 58,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Notifications are coming soon'),
                        ),
                      );
                    },
                    child: Ink(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFF4A2866),
                            Color(0xFF160D24),
                          ],
                        ),
                        border: Border.all(
                          color: const Color(0xFFFFD477),
                          width: 1.5,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x557B35C8),
                            blurRadius: 12,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.notifications_rounded,
                        color: Color(0xFFFFD477),
                        size: 27,
                      ),
                    ),
                  ),
                ),
              ),

              // Bottom-right rewards panel.
              Positioned(
                right: 48,
                top: 555,
                width: 245,
                height: 76,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _go(context, 'rewards'),
                    child: Ink(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFF42245B),
                            Color(0xFF1A1028),
                            Color(0xFF0B0713),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: const Color(0xFFFFD477),
                          width: 1.2,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x557B35C8),
                            blurRadius: 13,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.card_giftcard_rounded,
                            color: Color(0xFFFFD477),
                            size: 29,
                          ),
                          SizedBox(width: 12),
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'DAILY REWARDS',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.8,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'Claim your rewards',
                                style: TextStyle(
                                  color: Color(0xFFD1B9E8),
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
            },
          ),
        ),
            ],
          ),
        ),
      ),
      ),
          ),
        ],
      );
        },
      ),
    );
  }
}

class _HubTopButton extends StatelessWidget {
  const _HubTopButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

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
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: const Color(0xFF9B4FEA).withValues(alpha: 0.45),
              ),
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                color: const Color(0xFFFFD66B),
                size: 39,
              ),
              const SizedBox(height: 5),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The screen a hub destination opens, or null when there is none yet.
///
/// One definition, used by the hub's own controls and by the bar wherever it
/// appears, so a destination cannot mean two things on two screens.
Widget? poolHubDestination(
  String dest, {
  required String myUid,
  required String myName,
  required String currentLanguage,
  required bool isDarkMode,
  VoidCallback? onPlayVsAi,
}) {
  switch (dest) {
    case 'duel':
      // Muse's 1v1 screen: pick a venue and fee, then the existing queue,
      // and the match it starts. The old venues list is still in the tree
      // and is the one line to put back if this has to be reverted.
      return PoolDuelScreen(
        myUid: myUid,
        myName: myName,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
        onPlayVsAi: onPlayVsAi,
      );
    case 'cues':
      return PoolCuesHubScreen(
        myUid: myUid,
        myName: myName,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      );
    case 'settings':
      // Muse's settings screen (screen 11 of the eleven that were ten). The
      // switches write to the keys the app already uses, and «حذف الحساب»
      // stops at the warning: nothing in this repo deletes an account. The old
      // settings screen stays in the tree, unused, until this one is signed
      // off; putting it back is the one block this case replaced.
      return PoolSettingsHubScreen(
        myUid: myUid,
        myName: myName,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      );
    case 'missions':
      // Muse's daily missions (the last of the eleven): the server owns the
      // counters, the rewards and the reset, and the claim button cannot add a
      // coin on the device. The old missions sheet stays in the tree, unused.
      return PoolMissionsHubScreen(
        myUid: myUid,
        myName: myName,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      );
    case 'ranks':
      return PoolLeaderboardScreen(
        myUid: myUid,
        myName: myName,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      );
    case 'stats':
      return PoolStatsHubScreen(
        myUid: myUid,
        myName: myName,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      );
    case 'tournament':
      // Muse's Tournament screen: the season banner, the three tabs and
      // the join flow, on the offline preview until the server owns
      // tournaments. The Events screen stays in the tree, unused, until
      // this one is signed off; putting it back is the one block this
      // case replaced.
      return PoolTournamentScreen(
        myUid: myUid,
        myName: myName,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      );
    case 'practice':
      // Muse's minigames tab (screen 9 of 11): the wheel and the scratch card
      // with the server owning the outcome and the counts. The old minigames
      // screen stays in the tree, unused, until this one is signed off.
      return PoolMinigamesHubScreen(
        myUid: myUid,
        myName: myName,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      );
    case 'challenge':
    case 'club':
      return PoolClubsScreen(
        myUid: myUid,
        myName: myName,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      );
    case 'shop':
      return PoolShopScreen(
        myUid: myUid,
        myName: myName,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      );
    case 'rewards':
      // Muse's Rewards screen: the week's gifts, and the claim pays the real
      // wallet. The old free-rewards sheet is untouched in the codebase; this
      // case is the only line that has to change to go back to it.
      return PoolRewardsScreen(
        myUid: myUid,
        myName: myName,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      );
  }
  return null;
}

/// The coin count with its thousands separators, and a countdown as
/// hh:mm:ss. Top level so the header band can use them from any screen.
String _hubComma(int v) {
  final String d = v.toString();
  final StringBuffer b = StringBuffer();
  for (int i = 0; i < d.length; i++) {
    if (i > 0 && (d.length - i) % 3 == 0) b.write(',');
    b.write(d[i]);
  }
  return b.toString();
}

String _hubClock(Duration d) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
}

/// Her bottom bar as a band: the same [PoolHubBottomBar], given a box of its
/// own so a screen that is not the hub can lay it out under its content.
///
/// The bar is composed in the hub's 1600x695 reference box with its strip at
/// y 552; this shifts it up by that 552 so the band's own top is the bar's top.
class PoolHubBarBand extends StatelessWidget {
  const PoolHubBarBand({
    super.key,
    required this.s,
    required this.art,
    required this.go,
    required this.dark,
    required this.language,
    required this.pct,
    this.onChanged,
    required this.missionsDone,
    required this.missionsTotal,
  });

  static const double referenceWidth = 1600;
  // The band carries the hub canvas from the bar's top down to the screen's
  // bottom edge, so the bar keeps the same air under it as on the hub (the
  // hub leaves 59 ref px below the bar, not zero).
  // The bar's own artwork spans 552..637 of the hub canvas, so 85 reference
  // pixels is its whole height. The band is exactly that tall: the bar lands
  // whole on the screen's bottom edge and the panels take every other pixel.
  static const double referenceHeight = 85;
  static const double _barTop = 552;

  final double s;
  final Widget Function(String, double, double, double, double) art;
  final void Function(String) go;
  final bool dark;
  final String language;
  final double pct;
  final Future<void> Function()? onChanged;
  final int missionsDone;
  final int missionsTotal;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: referenceWidth * s,
      height: referenceHeight * s,
      child: ClipRect(
        child: Stack(
          children: <Widget>[
            Positioned(
              left: 0,
              // Her art's visible bottom sits 4 reference px above the
              // canvas line, so the bar is nudged down by that much: its
              // lowest edge then lands exactly on the band's bottom, which
              // is the screen's bottom, and nothing is clipped.
              top: -(_barTop - 4) * s,
              width: referenceWidth * s,
              height: 695 * s,
              child: PoolHubBottomBar(
                s: s,
                art: art,
                go: go,
                dark: dark,
                language: language,
                pct: pct,
                onChanged: onChanged,
                missionsDone: missionsDone,
                missionsTotal: missionsTotal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Her header band: the wood plate, the crest, the lettering and the live
/// pills, laid out in the hub's reference pixels and scaled by [s].
///
/// One widget, used by the hub and by the sub-screens that carry her chrome,
/// so there is a single definition and nothing can drift. The countdown pills
/// drop out when they are zero rather than drawing a broken countdown.
class PoolHubHeaderBand extends StatelessWidget {
  const PoolHubHeaderBand({
    super.key,
    required this.s,
    required this.coins,
    this.event = Duration.zero,
    this.bonus = Duration.zero,
    this.bonusClaimable = false,
    this.onClaimBonus,
    this.bonusPulse,
  });

  static const double referenceWidth = 1600;
  static const double referenceHeight = 172;

  final double s;
  final int coins;
  final Duration event;
  final Duration bonus;

  /// See [PoolHubStage.bonusClaimable]. Left false the band draws exactly
  /// what it drew before, which is what every sub-screen carrying this
  /// chrome keeps doing.
  final bool bonusClaimable;
  final Future<void> Function()? onClaimBonus;

  /// Test seam: a fixed 0..1 phase for the waiting pill's glow, so a still
  /// cannot catch the pulse mid-beat. Left null the pill runs its own pulse.
  final double? bonusPulse;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: referenceWidth * s,
      height: referenceHeight * s,
      child: Stack(
        children: <Widget>[
          Positioned(
            left: 193 * s,
            top: 50 * s,
            width: 1325 * s,
            height: 107 * s,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18 * s),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF302044),
                    Color(0xFF1B1029),
                    Color(0xFF0D0915),
                  ],
                ),
                border: Border.all(
                  color: const Color(0x66563A7A),
                  width: 1.2 * s,
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0x669B5CFF),
                    blurRadius: 18 * s,
                    spreadRadius: 1 * s,
                  ),
                  BoxShadow(
                    color: const Color(0x99000000),
                    blurRadius: 14 * s,
                    offset: Offset(0, 5 * s),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 228 * s,
            top: 45 * s,
            width: 124 * s,
            height: 127 * s,
            // Muse's crest from the real pack: 248x254 at 2x, transparent
            // margins top and bottom kept as drawn, wired at 124x127.
            child: Image.asset(
              'assets/muse/pack/logo_circle.png',
              fit: BoxFit.fill,
              filterQuality: FilterQuality.high,
            ),
          ),
          Positioned(
            // Her title at its own size on the plate: 270x43 reference px,
            // centred a touch below the plate's middle, as she drew it.
            left: 412 * s,
            top: 94 * s,
            width: 270 * s,
            height: 43 * s,
            child: Align(
              alignment: Alignment.centerLeft,
              // Her title, her pixels: static text, so it comes from her
              // band as a picture rather than set live in a face that only
              // approximates hers.
              child: Image.asset(
                'assets/muse/rewards/title_kivoo_pool.png',
                fit: BoxFit.fill,
                filterQuality: FilterQuality.high,
              ),
            ),
          ),
          _hubPill(
            s,
            772,
            84,
            154,
            54,
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Image.asset(
                  'assets/hub/pill_coins.png',
                  width: 26 * s,
                  height: 26 * s,
                  filterQuality: FilterQuality.high,
                ),
                SizedBox(width: 6 * s),
                _hubPillValue(_hubComma(coins), 19),
              ],
            ),
            plate: 'assets/muse/pack/tile_coins.png',
          ),
          if (event.inSeconds > 0)
            _hubPill(
              s,
              1180,
              76,
              115,
              51,
              Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  _hubPillLabel('EVENT ENDS'),
                  SizedBox(height: 3 * s),
                  _hubPillValue(_hubClock(event), 12.5),
                ],
              ),
              plate: 'assets/muse/pack/tile_event_timer.png',
            ),
          if (bonusClaimable || bonus.inSeconds > 0)
            _BonusPill(
              s: s,
              bonus: bonus,
              claimable: bonusClaimable,
              onClaim: onClaimBonus,
              pulse: bonusPulse,
            ),
        ],
      ),
    );
  }
}

/// The CLAIM BONUS pill.
///
/// Calm while the gift is taken: the countdown it has always shown. While the
/// gift is waiting it carries a light gold frame, a faint gold shimmer and a
/// small pulse, so it reads as something to press. The pulse is the only
/// animation on this header and it exists only while there is something to
/// claim: the controller repeats while [claimable], stops the moment it goes
/// false, and follows TickerMode, so a route that is not on top cannot keep it
/// ticking. The OS "remove animations" setting drops the pulse and keeps the
/// frame, and [pulse] pins the phase for the stills.
class _BonusPill extends StatefulWidget {
  const _BonusPill({
    required this.s,
    required this.bonus,
    required this.claimable,
    required this.onClaim,
    this.pulse,
  });

  final double s;
  final Duration bonus;
  final bool claimable;
  final Future<void> Function()? onClaim;
  final double? pulse;

  @override
  State<_BonusPill> createState() => _BonusPillState();
}

class _BonusPillState extends State<_BonusPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );
  bool _motionOff = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motionOff = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    _sync();
  }

  @override
  void didUpdateWidget(_BonusPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final bool run = widget.claimable && !_motionOff && widget.pulse == null;
    if (run) {
      if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
    } else if (_pulse.isAnimating || _pulse.value != 0) {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool live = widget.claimable;
    final double? pinned = widget.pulse;
    final Animation<double>? glow = !live
        ? null
        : pinned != null
        ? AlwaysStoppedAnimation<double>(pinned)
        : _pulse;
    return _hubPill(
      widget.s,
      1305,
      76,
      115,
      51,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _hubPillLabel('CLAIM BONUS'),
          SizedBox(height: 3 * widget.s),
          _hubPillValue(live ? '+1,000' : _hubClock(widget.bonus), 12.5),
        ],
      ),
      plate: 'assets/muse/pack/tile_event_timer.png',
      key: const Key('hub_claim_bonus'),
      onTap: live ? widget.onClaim : null,
      glow: glow,
    );
  }
}

class _Rail extends StatelessWidget {
  const _Rail({required this.s, required this.art, required this.go});

  final double s;
  final Widget Function(String, double, double, double, double) art;
  final void Function(String) go;

  static const List<String> _names = <String>[
    'Home',
    'Cues',
    'Ranks',
    'Stats',
    'Settings',
  ];
  static const List<String> _dests = <String>[
    'home',
    'cues',
    'ranks',
    'stats',
    'settings',
  ];
  /// Muse's real rail icons, 96x108 at 2x for our 48x54 slots.
  static const List<String> _art = <String>[
    'assets/muse/pack/icon_home.png',
    'assets/muse/pack/icon_cues.png',
    'assets/muse/pack/icon_trophy.png',
    'assets/muse/pack/icon_list.png',
    'assets/muse/pack/icon_gear.png',
  ];

  /// The hub is the screen the rail sits on, so home carries the glow.
  static const int _current = 0;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        // Rail plate, rebuilt as a widget: a dark violet gradient with a
        // gold rim and a soft gold glow, instead of the rail_tile image.
        Positioned(
          left: 128 * s,
          top: 60 * s,
          width: 62 * s,
          height: 540 * s,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20 * s),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFF38204F),
                  Color(0xFF1C102B),
                  Color(0xFF0B0712),
                ],
              ),
              border: Border.all(
                color: const Color(0x99FFC64A),
                width: 1.1 * s,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0x55FFC64A),
                  blurRadius: 15 * s,
                  spreadRadius: 1 * s,
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.65),
                  blurRadius: 12 * s,
                  offset: Offset(0, 5 * s),
                ),
              ],
            ),
          ),
        ),
        for (int i = 0; i < 5; i++)
          Positioned(
            left: 136 * s,
            top: (183 + 70 * i - 27) * s,
            width: 48 * s,
            height: 54 * s,
            child: Semantics(
              label: _names[i],
              button: true,
              child: InkWell(
                onTap: () => go(_dests[i]),
                child: Stack(
                  children: <Widget>[
                    // Gold glow behind the active icon.
                    if (i == _current)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                colors: <Color>[
                                  const Color(0x99FFC64A),
                                  const Color(0x00FFC64A),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),

                    // Keep the original icon artwork crisp and visible.
                    Positioned.fill(
                      child: Image.asset(
                        _art[i],
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.high,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The card row. Four cards at the reference's native size and pitch, inside a
/// viewport clipped at the panel's inner border, so the fourth card runs off the
/// edge exactly as it does in the reference and the row scrolls under it.
class _Carousel extends StatefulWidget {
  const _Carousel({required this.s, required this.go});

  final double s;
  final void Function(String) go;

  @override
  State<_Carousel> createState() => _CarouselState();
}

class _CarouselState extends State<_Carousel> {
  static const double _cardH = kPoolModeCardHeight;
  static const double _inset = 0;
  static const double _rowLeft = 197;
  // Muse's row is 1347.6 reference px wide (her four card widths and her three
  // gaps), so from 197 it ends at 1544.6 and the clip at 1559 holds all four
  // whole with 14 px to spare.
  static const double _clipRight = 1559;
  static const double _top = 240;

  final ScrollController _c = ScrollController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double s = widget.s;
    return Positioned(
      left: _rowLeft * s,
      top: _top * s,
      width: (_clipRight - _rowLeft) * s,
      height: _cardH * s,
      child: ClipRect(
        // The hub is composed in reference pixels against Muse's canvas,
        // which reads left to right; an RTL ambient direction would mirror
        // the row and put 1v1 at the right end. The row follows the canvas.
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: ListView.builder(
          controller: _c,
          scrollDirection: Axis.horizontal,
          physics: const ClampingScrollPhysics(),
          padding: EdgeInsets.only(left: _inset * s),
          itemCount: kPoolModeCards.length,
          itemBuilder: (BuildContext context, int i) {
            final PoolModeCard card = kPoolModeCards[i];
            return Padding(
              // Her own gap after each card; the last one carries none.
              padding: EdgeInsets.only(right: card.gap * s),
              child: SizedBox(
                width: card.width * s,
                height: _cardH * s,
                child: Semantics(
                  button: true,
                  label: card.label,
                  child: GestureDetector(
                    onTap: () => widget.go(card.dest),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16 * s),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: const Color(0x99000000),
                            blurRadius: 16 * s,
                            spreadRadius: 1 * s,
                            offset: Offset(0, 5 * s),
                          ),
                          BoxShadow(
                            color: const Color(0x559B5CFF),
                            blurRadius: 12 * s,
                            spreadRadius: 0.5 * s,
                          ),
                        ],
                      ),
                      foregroundDecoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16 * s),
                        border: Border.all(
                          color: const Color(0x99B88AFF),
                          width: 1.2 * s,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16 * s),
                        child: PoolModeCardSlot(card: card, s: s),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
          ),
        ),
      ),
    );
  }
}

/// Practice progress, the one number on the bar that is live.
double _practicePct = 68;
int _missionsDone = 2;
const int _missionsTotal = 3;

/// The bottom bar: missions plate with its live count, the practice plate, a
/// real progress bar at the live percentage, and the three shop buttons.
class PoolHubBottomBar extends StatelessWidget {
  const PoolHubBottomBar({
    required this.s,
    required this.art,
    required this.go,
    required this.dark,
    required this.language,
    required this.pct,
    required this.onChanged,
    required this.missionsDone,
    required this.missionsTotal,
  });

  final double s;
  final Widget Function(String, double, double, double, double) art;
  final void Function(String) go;
  final bool dark;
  final String language;
  final double pct;
  final Future<void> Function()? onChanged;
  final int missionsDone;
  final int missionsTotal;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        // Muse's bottom bar: one authored strip under the whole bar, so the
        // wood and its violet rim are hers rather than drawn.
        Positioned(
          left: 190 * s,
          top: 552 * s,
          width: 1380 * s,
          height: 84 * s,
          child: Image.asset('assets/muse/bottom_bar.png', fit: BoxFit.fill),
        ),
        // Daily missions: the plate, its mark, its name and the live count.
        Positioned(
          left: 250 * s,
          top: 565 * s,
          width: 255 * s,
          height: 72 * s,
          child: Semantics(
            button: true,
            label: 'Daily missions',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // Muse's missions screen, not the old local sheet: the sheet
              // credited coins on the device, and that is the part of the
              // economy that is broken.
              onTap: () => go('missions'),
              child: Stack(
                children: <Widget>[
                  const Positioned.fill(
                    child: PoolNeonPlate(k: 1.25, radius: 14, lift: true),
                  ),
                  Padding(
                    padding: EdgeInsets.only(left: 16 * s, right: 12 * s),
                    // The bar's own items read left to right even in the RTL
                    // tree, or the mark lands on the end of the count.
                    child: Row(
                      textDirection: TextDirection.ltr,
                      children: <Widget>[
                        Icon(
                          Icons.playlist_add_check_rounded,
                          size: 22 * s,
                          color: kChromeInk,
                        ),
                        SizedBox(width: 10 * s),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              _hubPillLabel('DAILY MISSIONS'),
                              SizedBox(height: 5 * s),
                              _hubPillValue(
                                '$missionsDone/$missionsTotal COMPLETE',
                                13,
                              ),
                            ],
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
        // Practice: the plate and its own two words.
        Positioned(
          left: 523 * s,
          top: 566 * s,
          width: 152 * s,
          height: 70 * s,
          child: Stack(
            children: <Widget>[
              const Positioned.fill(
                child: PoolNeonPlate(k: 1.25, radius: 14, lift: true),
              ),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _hubPillLabel('PRACTICE'),
                    SizedBox(height: 5 * s),
                    _hubPillValue('BREAK SHOT', 14),
                  ],
                ),
              ),
            ],
          ),
        ),
        // The progress track: one plate, the groove cut into it, the live fill
        // in it and the live percentage at its end.
        Positioned(
          left: 676 * s,
          top: 584 * s,
          width: 464 * s,
          height: 32 * s,
          child: Stack(
            children: <Widget>[
              const Positioned.fill(
                child: PoolNeonPlate(
                  k: 1.25,
                  radius: 16,
                  lift: true,
                  glow: false,
                ),
              ),
              Positioned(
                left: 14 * s,
                top: 10 * s,
                width: 330 * s,
                height: 13 * s,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8 * s),
                  child: CustomPaint(
                    painter: _SegFill(pct: pct / 100, s: s),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
              Positioned(
                left: 352 * s,
                top: 9 * s,
                width: 96 * s,
                height: 15 * s,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _hubPillValue('${pct.round()}%', 13.5),
                ),
              ),
            ],
          ),
        ),
        // The three places. Each is its own rimmed plate on the bar.
        for (final (IconData icon, double x, double w, String label, String dest)
            in <(IconData, double, double, String, String)>[
          (Icons.storefront_rounded, 1158, 79, 'Shop', 'shop'),
          (Icons.groups_rounded, 1253, 79, 'Club', 'club'),
          (Icons.card_giftcard_rounded, 1350, 79, 'Rewards', 'rewards'),
        ])
          Positioned(
            left: x * s,
            top: 573 * s,
            width: w * s,
            height: 54 * s,
            child: Semantics(
              button: true,
              label: label,
              child: InkWell(
                onTap: () => go(dest),
                child: Stack(
                  children: <Widget>[
                    // Her button plate, one file used for all three.
                    Positioned.fill(
                      child: Image.asset(
                        'assets/muse/bar_button.png',
                        fit: BoxFit.fill,
                      ),
                    ),
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(icon, size: 16 * s, color: kChromeInk),
                          SizedBox(height: 4 * s),
                          _hubPillValue(label, 13),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The practice fill: one gold bar clipped to the live percentage, with the
/// reference's own segment separators cut into it, so the bar and the number
/// are the same fact rather than two copies of it.
class _SegFill extends CustomPainter {
  _SegFill({required this.pct, required this.s});

  final double pct;
  final double s;

  static const double _pitch = 19;
  static const double _sep = 2;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint base = Paint()..color = const Color(0xFF0A0816);
    canvas.drawRect(Offset.zero & size, base);

    final double w = size.width * pct.clamp(0.0, 1.0);
    if (w <= 0.5) {
      return;
    }
    final RRect fill = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, w, size.height),
      Radius.circular(size.height / 2),
    );
    canvas.save();
    canvas.clipRRect(fill);
    final Rect fillRect = Rect.fromLTWH(0, 0, w, size.height);
    canvas.drawRect(
      fillRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: <Color>[
            Color(0xFF5B2FD6),
            Color(0xFF8B5CF6),
            Color(0xFF9BC0FF),
          ],
          stops: <double>[0.0, 0.55, 1.0],
        ).createShader(fillRect),
    );
    // The metal: a bright lip along the top and a shadow along the bottom.
    canvas.drawRect(
      fillRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color(0x4DFFFFFF),
            Color(0x00FFFFFF),
            Color(0x73000000),
          ],
          stops: <double>[0.0, 0.42, 1.0],
        ).createShader(fillRect),
    );
    final Paint sep = Paint()..color = const Color(0xFF0B0818);
    for (double x = _pitch - _sep; x < w; x += _pitch) {
      canvas.drawRect(Rect.fromLTWH(x * s, 0, _sep * s, size.height), sep);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SegFill old) => old.pct != pct || old.s != s;
}


class _PoolHubBackdropPainter extends CustomPainter {
  const _PoolHubBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Rect bounds = Offset.zero & size;

    // Deep black and royal-purple atmosphere.
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF08050F),
            Color(0xFF180D28),
            Color(0xFF090611),
          ],
        ).createShader(bounds),
    );

    // Soft purple lighting.
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.65, -0.75),
          radius: 1.15,
          colors: [
            Color(0x553F1678),
            Color(0x00100818),
          ],
        ).createShader(bounds),
    );

    canvas.drawRect(
      bounds,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0.8, 0.8),
          radius: 0.9,
          colors: [
            Color(0x332D1450),
            Color(0x00090510),
          ],
        ).createShader(bounds),
    );

    // Subtle architectural lines.
    final Paint lines = Paint()
      ..color = const Color(0x12B78AFF)
      ..strokeWidth = 1;

    for (double x = 0; x < size.width; x += 48) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        lines,
      );
    }

    // Main pool-table inspired stage.
    final RRect outerFrame = RRect.fromRectAndRadius(
      Rect.fromLTWH(205, 155, 1335, 395),
      const Radius.circular(28),
    );

    canvas.drawRRect(
      outerFrame,
      Paint()
        ..color = const Color(0x66D6A84B)
        ..maskFilter = const MaskFilter.blur(
          BlurStyle.normal,
          18,
        ),
    );

    canvas.drawRRect(
      outerFrame,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF39204E),
            Color(0xFF170E23),
            Color(0xFF090610),
          ],
        ).createShader(outerFrame.outerRect),
    );

    canvas.drawRRect(
      outerFrame,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0x99D7AC55),
    );

    // Inner playing surface.
    final RRect felt = RRect.fromRectAndRadius(
      Rect.fromLTWH(218, 168, 1309, 369),
      const Radius.circular(20),
    );

    canvas.drawRRect(
      felt,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF241331),
            Color(0xFF120B1E),
            Color(0xFF1D102B),
          ],
        ).createShader(felt.outerRect),
    );

    canvas.drawRRect(
      felt,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x447D55A9),
    );

    // Fine gold details around the table.
    final Paint gold = Paint()
      ..color = const Color(0x337FC7A2)
      ..strokeWidth = 1.2;

    canvas.drawLine(
      const Offset(245, 183),
      const Offset(1500, 183),
      gold,
    );

    canvas.drawLine(
      const Offset(245, 522),
      const Offset(1500, 522),
      gold,
    );

    // Corner pocket details.
    final Paint pockets = Paint()
      ..color = const Color(0xFF08050D);

    for (final Offset p in const [
      Offset(230, 180),
      Offset(1515, 180),
      Offset(230, 525),
      Offset(1515, 525),
    ]) {
      canvas.drawCircle(p, 13, pockets);
      canvas.drawCircle(
        p,
        13,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = const Color(0x88D6A84B),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PoolHubBackdropPainter oldDelegate) {
    return false;
  }
}
