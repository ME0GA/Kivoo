import 'dart:math' as math;
import '../widgets/offline_overlay.dart';

import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import 'pool_clubhouse_theme.dart';
import 'pool_header_band.dart';
import 'pool_hub_stage.dart';
import 'pool_wallet.dart';
import 'pool_widgets.dart';

/// The height every pool screen is composed against when the phone is
/// held sideways (a 2400x1080 screen at DPR 2.625 is 914x411 logical).
///
/// Screens no longer draw on a fixed canvas and get scaled: they read
/// [PoolMetrics] and lay themselves out in the space they are given, so
/// a 411-tall phone and a 360-tall phone both get a composition built
/// for their own height rather than a photograph of a taller one.
const double kPoolLandscapeHeight = 360;

/// Everything a pool screen needs to size itself from the viewport it
/// really has: the real system insets (status bar, cutout, gesture bar),
/// the space left between them, and one scale factor for type and
/// spacing.
///
/// The scale is driven by the usable height, not the width: on a phone
/// held sideways the height is what runs out, and sizing from width is
/// what made the old screens read as a portrait layout stretched wide.
class PoolMetrics {
  PoolMetrics._({
    required this.size,
    required this.insets,
    required this.scale,
  });

  factory PoolMetrics.of(BuildContext context) {
    final mq = MediaQuery.of(context);
    final size = mq.size;
    // padding is what the system already keeps clear; viewPadding still
    // reports the gesture bar when a keyboard or a sheet has taken the
    // bottom inset away, so the larger of the two is what a screen must
    // stay out of.
    final insets = EdgeInsets.fromLTRB(
      math.max(mq.padding.left, mq.viewPadding.left),
      math.max(mq.padding.top, mq.viewPadding.top),
      math.max(mq.padding.right, mq.viewPadding.right),
      math.max(mq.padding.bottom, mq.viewPadding.bottom),
    );
    final usableHeight = size.height - insets.top - insets.bottom;
    final usableWidth = size.width - insets.left - insets.right;
    final byHeight = usableHeight / kPoolLandscapeHeight;
    final byWidth = usableWidth / 811;
    // Height leads; width only trims the scale when the window is much
    // narrower than a phone (a browser pane), so nothing is crushed.
    final scale = math.min(byHeight, byWidth * 1.08).clamp(0.74, 1.35);
    return PoolMetrics._(size: size, insets: insets, scale: scale);
  }

  /// The full viewport, insets included.
  final Size size;

  /// The real system insets to keep clear.
  final EdgeInsets insets;

  /// Type and spacing multiplier, 1.0 at 914x411.
  final double scale;

  /// A design measurement in points, scaled to this viewport.
  double px(double design) => design * scale;

  /// A type size, never smaller than [floor] so a short phone still
  /// reads.
  double text(double design, {double floor = 9}) =>
      math.max(design * scale, floor);

  /// Space left inside the system insets.
  Size get usable => Size(
    math.max(0, size.width - insets.left - insets.right),
    math.max(0, size.height - insets.top - insets.bottom),
  );

  /// The rail's width. Sized from the height so it never eats the body
  /// on a short screen.
  double get railWidth => px(56);

  /// The gap between the rail and the content, and the one the grid uses
  /// everywhere else.
  double get gap => px(16);

  /// The top strip's height: currency and the back action live here and
  /// nowhere else.
  double get topBarHeight => px(60);

  /// Standard screen padding.
  EdgeInsets get bodyPadding => EdgeInsets.zero;

  @override
  String toString() =>
      'PoolMetrics(${size.width.toInt()}x${size.height.toInt()}, '
      'insets: $insets, scale: ${scale.toStringAsFixed(3)})';
}

/// One entry in the left rail: an icon, a short label, and whether it is
/// the current place.
class PoolRailItem {
  const PoolRailItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.badge = 0,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;
  final int badge;
}

/// The landscape frame every pool screen is built in.
///
/// Left: a vertical rail, so navigation stops competing with content for
/// the little height a phone held sideways has. Right: a top strip that
/// carries only the back action, the screen's name and the currency, and
/// below it the body, which gets everything that is left.
///
/// Everything sits inside the real system insets, so nothing lands under
/// the gesture bar or the camera cutout.
class PoolScreenShell extends StatelessWidget {
  const PoolScreenShell({
    super.key,
    required this.metrics,
    required this.title,
    required this.child,
    required this.dark,
    this.rail = const <PoolRailItem>[],
    this.onBack,
    this.backLabel = 'Back',
    this.trailing = const <Widget>[],
    this.background,
    this.titleTrailing,
    this.panel,
    this.headerBottom,
    this.showBottomBar = false,
    this.hubChrome = false,
    this.headerBand,
    this.coinFace,
    this.hubCoins = 0,
    this.hubMissionsDone = 0,
    this.hubMissionsTotal = 3,
    this.hubPracticePct = 0,
    this.myUid = '',
    this.myName = '',
    this.language = 'English',
    this.currentDest,
    this.chromeStripBuilder,
    this.chromeBodyBuilder,
    this.barOpacity = 1.0,
  });

  final PoolMetrics metrics;
  final String title;
  final Widget child;
  final bool dark;
  final List<PoolRailItem> rail;
  final VoidCallback? onBack;
  final String backLabel;
  final List<Widget> trailing;
  final Widget? background;
  final Widget? titleTrailing;

  /// The carved panel the body sits in, or null to let the body draw its
  /// own ground (the clubhouse screens already compose their own).
  final PoolPanel? panel;

  /// A control that belongs under the header and above the panel: the
  /// screen's own tabs, now that an AppBar's bottom is gone.
  final Widget? headerBottom;

  /// The wood bar along the bottom. Off by default so the clubhouse
  /// screens keep the space they were composed for.
  final bool showBottomBar;

  /// Draw Muse's own header band and her full bottom bar instead of the kit
  /// header and bar. The band and the bar are the hub's widgets, not copies,
  /// so the chrome cannot drift between the hub and the screens that carry it.
  final bool hubChrome;

  /// The week strip and the body built against the one scale the shell
  /// computes from her 1600x695 canvas, so the band, the strip, the panels and
  /// the bar share it instead of each screen carrying its own. Fall back to
  /// [headerBottom] and [child] when a screen has not moved over.
  final Widget Function(double k)? chromeStripBuilder;
  final Widget Function(double k)? chromeBodyBuilder;

  /// How lit the bottom bar is. 1.0 everywhere by default; a screen that has
  /// locked itself (the 1v1 search) dims the bar with the rest of its chrome
  /// instead of leaving it brighter than the choices it locked.
  final double barOpacity;

  /// The header plate cut from her composite for this screen, without .png.
  final String? headerBand;

  /// The face the live coin number is set in.
  final String? coinFace;
  final int hubCoins;
  final int hubMissionsDone;
  final int hubMissionsTotal;
  final double hubPracticePct;

  final String myUid;
  final String myName;
  final String language;

  /// Which bar destination is the screen you are already on, so its
  /// button reads as the current place instead of re-opening itself.
  final String? currentDest;

  @override
  Widget build(BuildContext context) {
    final dark = this.dark;
    final m = metrics;
    // One navigation path for the rail and the bar, so a destination cannot
    // mean two things depending on which chrome you tapped.
    void goDest(String dest) {
      const serverDests = {'duel', 'club', 'ranks', 'shop'};
      if (serverDests.contains(dest) && needsNet(context)) return;
      final Widget? screen = poolHubDestination(
        dest,
        myUid: myUid,
        myName: myName,
        currentLanguage: language,
        isDarkMode: dark,
      );
      if (screen != null) {
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => screen),
        );
      }
    }

    return Scaffold(
      backgroundColor: KivooTheme.neonBg,
      body: DecoratedBox(
        decoration: background == null
            ? KivooTheme.background(dark)
            : const BoxDecoration(color: Colors.transparent),
        child: Stack(
          children: [
            if (background != null) Positioned.fill(child: background!),
            LayoutBuilder(
                builder: (BuildContext context, BoxConstraints cc) {
                  // One scale for every piece of her chrome: her canvas is
                  // 1600x695 and the band, the strip, the panels and the bar
                  // are all measured on it, so a screen that is not the hub's
                  // own size cannot pull them apart.
                  // The hub fits her 1600x695 canvas with BoxFit.cover, so a
                  // chrome screen fits it the same way: one scale for the
                  // whole canvas, centred, and whatever the aspect leaves
                  // outside is cropped equally at both ends. That is what puts
                  // the hub's bar and this screen's bar on one left edge.
                  // Her composition runs from the rail's left edge to the
                  // bar's right edge: canvas 128..1570 of her 1600x695 canvas.
                  // The 128 beside the rail is canvas padding, not a margin,
                  // so this frame is what gets fitted to the screen: the rail
                  // lands on one edge and the bar on the other, where before
                  // the rail sat 60px in with nothing beside it. The real safe
                  // inset stays clear outside it, and the hub fits this same
                  // frame with the same padding, which is what keeps the two
                  // on one x.
                  final EdgeInsets safe = MediaQuery.of(context).padding;
                  final double availW =
                      math.max(1.0, cc.maxWidth - safe.left - safe.right);
                  // Vertical framing is left exactly as it is without an
                  // inset: a landscape top inset would cost the bar 6px off
                  // the bottom of the screen for a case that cannot happen.
                  final double availH = cc.maxHeight;
                  final double ck = hubChrome
                      ? math.max(availW / 1442.0, availH / 695.0)
                      : 1.0;
                  final Widget row = Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (rail.isNotEmpty)
                    _Rail(metrics: m, items: rail, dark: dark),
                  Expanded(
                    child: Column(
                      // Her chrome is sized in reference px at the one scale,
                      // so it keeps those widths and sits on the visual left
                      // instead of being stretched to whatever the column is.
                      crossAxisAlignment: hubChrome
                          ? CrossAxisAlignment.end
                          : CrossAxisAlignment.stretch,
                      children: [
                        if (hubChrome)
                          Stack(
                            children: <Widget>[
                              SizedBox(
                                width: 1360 * ck,
                                height: 140 * ck,
                                child: FittedBox(
                                fit: BoxFit.fill,
                                alignment: Alignment.centerLeft,
                                child: PoolHeaderBand(
                                  band: headerBand ?? 'header_band_rewards',
                                  pills: <PoolHeaderPill>[
                                    PoolHeaderPill(
                                      rect: PoolHeaderBand.coinPillRect,
                                      child: PoolCoinPill(
                                        coins: hubCoins,
                                        face: coinFace,
                                      ),
                                    ),
                                  ],
                                ),
                                ),
                              ),
                              // Her rail carries home on these screens, so the
                              // back arrow goes with it: one chrome, one way
                              // out.
                              if (!hubChrome)
                              Positioned(
                                left: 0,
                                top: 0,
                                bottom: 0,
                                child: Center(
                                  child: IconButton(
                                    onPressed: onBack,
                                    icon: Icon(
                                      Icons.arrow_back_rounded,
                                      color: kChromeInk,
                                      size: 20,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          )
                        else
                          _KitHeader(
                            metrics: m,
                            title: title,
                            onBack: onBack,
                            backLabel: backLabel,
                            trailing: <Widget>[
                              // Coins are the app's main currency, so every
                              // screen's header carries them, ahead of whatever
                              // the screen adds of its own.
                              PoolHeaderCoins(k: kitScale(m), dark: dark),
                              ...trailing,
                            ],
                            titleTrailing: titleTrailing,
                            dark: dark,
                          ),
                        if (chromeStripBuilder != null ||
                            headerBottom != null) ...<Widget>[
                          SizedBox(height: m.px(4)),
                          chromeStripBuilder?.call(ck) ?? headerBottom!,
                        ],
                        SizedBox(height: m.px(4)),
                        Expanded(
                          child: panel == null
                              ? (chromeBodyBuilder?.call(ck) ?? child)
                              : PoolKitPanel(
                                  panel: panel!,
                                  k: kitScale(m),
                                  child: child,
                                ),
                        ),
                        if (showBottomBar) ...<Widget>[
                          SizedBox(height: m.px(4)),
                          if (hubChrome)
                            Opacity(
                              opacity: barOpacity,
                              child:
                            // Her bar is 1600 wide with its plates between
                            // 190 and 1570. Drawing it at her own size inside
                            // a box that shows exactly that band puts the
                            // plates across the content box with nothing
                            // squeezed and nothing clipped.
                            SizedBox(
                              width: 1380 * ck,
                              height: PoolHubBarBand.referenceHeight * ck,
                              child: ClipRect(
                                child: OverflowBox(
                                  alignment: Alignment.centerLeft,
                                  minWidth: 1600 * ck,
                                  maxWidth: 1600 * ck,
                                  child: Transform.translate(
                                    offset: Offset(-190 * ck, 0),
                                    // The bar lays itself out on her 1600x695
                                    // canvas, so it is drawn at s:1 and scaled
                                    // once; its own plates are sized in canvas
                                    // units and would outgrow their boxes at
                                    // any other s.
                                    child: SizedBox(
                                      width: 1600 * ck,
                                      height: PoolHubBarBand.referenceHeight *
                                          ck,
                                      child: FittedBox(
                                        fit: BoxFit.fill,
                                        alignment: Alignment.centerLeft,
                                        child: PoolHubBarBand(
                                      s: 1,
                                art: (String name, double x, double y,
                                        double w, double h) =>
                                    Image.asset(
                                  'assets/hub/$name.png',
                                  fit: BoxFit.fill,
                                ),
                                go: goDest,
                                dark: dark,
                                language: language,
                                pct: hubPracticePct,
                                onChanged: null,
                                missionsDone: hubMissionsDone,
                                      missionsTotal: hubMissionsTotal,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          )
                          else
                            Opacity(
                              opacity: barOpacity,
                              child: PoolKitBottomBar(
                                k: kitScale(m),
                                dark: dark,
                                myUid: myUid,
                                myName: myName,
                                language: language,
                                current: currentDest,
                              ),
                            ),
                          // Her canvas leaves 58 reference px under the bar, so
                          // its bottom rim stays on screen with air beneath it
                          // instead of being cut by the edge.
                          if (hubChrome) SizedBox(height: 58 * ck),
                        ],
                      ],
                    ),
                  ),
                  if (rail.isEmpty && hubChrome) ...<Widget>[
                    // Her frame starts at the rail's own left edge, so the
                    // rail is the first thing on the visual left and nothing
                    // goes before it: this tree is RTL, so it is the last
                    // child in the list, and the column starts where her own
                    // content box starts, 62 in.
                    _HerRail(k: ck, current: currentDest, go: goDest),
                  ],
                  ],
                );
                  if (!hubChrome) {
                    return Padding(padding: m.insets, child: row);
                  }
                  // Her frame is drawn at its own size and fitted the way the
                  // hub fits it: one scale, cover, and whatever the aspect
                  // leaves outside is cropped equally at both ends, never
                  // squeezed. The real safe inset is kept clear outside it.
                  return Padding(
                    padding: EdgeInsets.only(left: safe.left, right: safe.right),
                    child: ClipRect(
                      child: OverflowBox(
                        // Top-left, so the cover crop takes the difference
                        // off the bottom and never off the top, where the
                        // crest sits.
                        alignment: Alignment.topLeft,
                        minWidth: 1442 * ck,
                        maxWidth: 1442 * ck,
                        minHeight: 695 * ck,
                        maxHeight: 695 * ck,
                        child: row,
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _Rail extends StatelessWidget {
  const _Rail({required this.metrics, required this.items, required this.dark});

  final PoolMetrics metrics;
  final List<PoolRailItem> items;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    return Container(
      width: m.railWidth,
      margin: EdgeInsets.only(right: m.gap),
      padding: EdgeInsets.symmetric(vertical: m.px(4)),
      decoration: BoxDecoration(
        color: dark
            ? Colors.black.withValues(alpha: 0.34)
            : Colors.white.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(m.px(14)),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.07)
              : Colors.black.withValues(alpha: 0.06),
        ),
      ),
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          for (final item in items)
            _RailButton(metrics: m, item: item, dark: dark),
        ],
      ),
    );
  }
}

/// The shell's rail, rebuilt as a widget: a dark violet gradient plate
/// with a gold rim and a soft gold glow, at the shell's one chrome scale.
/// Her five 96x108 icons at 48x54, the same numbers the hub's own rail
/// uses, so the two cannot disagree.
class _HerRail extends StatelessWidget {
  const _HerRail({required this.k, required this.current, required this.go});

  final double k;
  final String? current;
  final void Function(String) go;

  static const List<String> _dests = <String>[
    'home',
    'cues',
    'ranks',
    'stats',
    'settings',
  ];
  static const List<String> _names = <String>[
    'Home',
    'Cues',
    'Ranks',
    'Stats',
    'Settings',
  ];
  static const List<String> _art = <String>[
    'assets/muse/pack/icon_home.png',
    'assets/muse/pack/icon_cues.png',
    'assets/muse/pack/icon_trophy.png',
    'assets/muse/pack/icon_list.png',
    'assets/muse/pack/icon_gear.png',
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 62 * k,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints c) {
          final double h = c.maxHeight;
          return Stack(
              children: <Widget>[
                // Rail plate, rebuilt as a widget: a dark violet gradient
                // with a gold rim and a soft gold glow, instead of the
                // rail_tile image.
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20 * k),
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
                        width: 1.1 * k,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0x55FFC64A),
                          blurRadius: 15 * k,
                          spreadRadius: 1 * k,
                        ),
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.65),
                          blurRadius: 12 * k,
                          offset: Offset(0, 5 * k),
                        ),
                      ],
                    ),
                  ),
                ),
                for (int i = 0; i < 5; i++)
                  Positioned(
                    left: 7 * k,
                    // Her icons start at 156 of the hub's 695-tall canvas and
                    // run on a 70 px pitch.
                    top: (156 + 70 * i) / 695 * h,
                    width: 48 * k,
                    height: 54 * k,
                    child: Semantics(
                      label: _names[i],
                      button: true,
                      child: InkWell(
                        onTap: () => go(_dests[i]),
                        child: Stack(
                          children: <Widget>[
                            // Gold glow behind the active icon.
                            if (_dests[i] == (current ?? 'home'))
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
          },
      ),
    );
  }
}

class _RailButton extends StatelessWidget {
  const _RailButton({
    required this.metrics,
    required this.item,
    required this.dark,
  });

  final PoolMetrics metrics;
  final PoolRailItem item;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final selected = item.selected;
    return PoolPressable(
      onTap: item.onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: m.px(8)),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: m.px(44),
              height: m.px(44),
              decoration: BoxDecoration(
                color: selected
                    ? kChromeViolet.withValues(alpha: 0.30)
                    : (dark
                          ? Colors.white.withValues(alpha: 0.05)
                          : Colors.black.withValues(alpha: 0.04)),
                borderRadius: BorderRadius.circular(m.px(12)),
                border: Border.all(
                  color: selected
                      ? kChromeViolet.withValues(alpha: 0.95)
                      : (dark
                            ? kChromeViolet.withValues(alpha: 0.22)
                            : Colors.black.withValues(alpha: 0.06)),
                ),
              ),
              alignment: Alignment.center,
              child: Icon(
                item.icon,
                size: m.px(22),
                color: selected ? ink : muted,
              ),
            ),
            if (item.badge > 0)
              Positioned(
                right: -2,
                top: -3,
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: m.px(4)),
                  constraints: BoxConstraints(minWidth: m.px(14)),
                  height: m.px(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE11D48),
                    borderRadius: BorderRadius.circular(m.px(7)),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '${item.badge}',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: m.text(9),
                      fontWeight: FontWeight.w900,
                      height: 1,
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

/// A press state for anything tappable in the pool: the surface dips a
/// hair and its glow tightens while a finger is on it, so a tap is felt
/// before the screen changes.
class PoolPressable extends StatefulWidget {
  const PoolPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onTapDown,
    this.scale = 0.965,
    this.duration = const Duration(milliseconds: 90),
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onTapDown;
  final double scale;
  final Duration duration;

  @override
  State<PoolPressable> createState() => _PoolPressableState();
}

class _PoolPressableState extends State<PoolPressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down == v) return;
    setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) {
        _set(true);
        widget.onTapDown?.call();
      },
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1.0,
        duration: widget.duration,
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          opacity: _down ? 0.92 : 1.0,
          duration: widget.duration,
          child: widget.child,
        ),
      ),
    );
  }
}

/// A pool page change: the new screen slides in from the side it comes
/// from and fades up, so moving between pool screens reads as movement
/// rather than a cut.
Route<T> poolPageRoute<T>(
  Widget page, {
  Duration duration = const Duration(milliseconds: 260),
}) {
  return PageRouteBuilder<T>(
    transitionDuration: duration,
    reverseTransitionDuration: duration,
    pageBuilder: (_, __, ___) => page,
    transitionsBuilder: (context, animation, secondary, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      final fromRight = Directionality.of(context) == TextDirection.rtl
          ? const Offset(-0.08, 0)
          : const Offset(0.08, 0);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: fromRight,
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

// ---------------------------------------------------------------------------
// The accepted part kit
// ---------------------------------------------------------------------------

/// The canvas the kit parts were cut from: the approved hub screenshot,
/// 1600x695. Every number in kit_manifest.json is in these pixels.
const Size kKitReference = Size(1600, 695);

/// One kit pixel as a logical pixel here. [PoolMetrics.scale] is 1.0 on the
/// 411-logical-tall phone the pool is composed for, and the kit is a
/// photograph of the reference at 695 tall, so the two meet on that height.
double kitScale(PoolMetrics m) => m.scale * (411 / kKitReference.height);

/// A kit part at the resolution the device can show: the 1x cuts are 1:1
/// with the reference, the @3x cuts stay sharp on a phone.
String kitAsset(String name, double dpr) =>
    dpr >= 2.5 ? 'assets/hub/kit/$name@3x.png' : 'assets/hub/kit/$name.png';

/// Cinzel is the kit's own lettering and has no Arabic, so an Arabic title
/// keeps the app's Cairo face and only the Latin ones get the carved serif.
String kitFace(String text) {
  for (final int unit in text.codeUnits) {
    if (unit >= 0x0600 && unit <= 0x06FF) {
      return 'Cairo';
    }
  }
  return 'Cinzel';
}

/// The kit's gold, sampled from the header's own lettering.
const Color kKitGold = Color(0xFFE3BE74);
const Color kKitInk = Color(0xFFF1E3C4);

/// The chrome's own register: the same violet-to-blue rim and near-black
/// plate the Rewards skin uses, so the header and the bar read as part of the
/// app rather than as wood under it.
const Color kChromeViolet = Color(0xFF9B4DFF);
const Color kChromeBlue = Color(0xFF3D6BFF);
const Color kChromeInk = Color(0xFFF3EFFF);
const Color kKitMuted = Color(0xFF9C8A6E);

/// One carved part, stretched as a nine-slice so the rim keeps the width it
/// was cut at and only the middle grows. [native] and [insets] are the
/// manifest's numbers, in reference pixels.
class PoolNineSlice extends StatelessWidget {
  const PoolNineSlice({
    super.key,
    required this.name,
    required this.native,
    this.insets = EdgeInsets.zero,
  });

  final String name;
  final Size native;
  final EdgeInsets insets;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.of(context).devicePixelRatio;
    final threeX = dpr >= 2.5;
    final i = insets;
    return Image.asset(
      kitAsset(name, dpr),
      // The cut is three times the reference when the @3x file is the one
      // loaded, and a centre slice is written in reference pixels: the
      // image's own scale is what turns one into the other.
      scale: threeX ? 3.0 : 1.0,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.high,
      centerSlice: i == EdgeInsets.zero
          ? null
          : Rect.fromLTRB(
              i.left,
              i.top,
              native.width - i.right,
              native.height - i.bottom,
            ),
    );
  }
}

/// The chrome's material, drawn rather than cut: a near-black plate with a
/// hairline rim that runs violet at the head into blue at the foot. It takes
/// the place of a kit part without moving it: same box, same radius family.
class PoolNeonPlate extends StatelessWidget {
  const PoolNeonPlate({
    super.key,
    required this.k,
    this.radius = 14,
    this.glow = true,
    this.showRim = true,
    this.lift = false,
  });

  final double k;

  /// Corner radius in reference pixels.
  final double radius;

  /// Whether the plate throws the violet halo. Off for plates that sit
  /// inside another lit plate.
  final bool glow;

  /// Whether the plate draws its own hairline rim. Off for the strip that a
  /// rimmed button sits on, so the bar keeps one rim and not two.
  final bool showRim;

  /// A slightly lighter fill, for a plate that sits on another plate.
  final bool lift;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(
        painter: _NeonPlatePainter(
          k: k,
          radius: radius,
          glow: glow,
          showRim: showRim,
          lift: lift,
        ),
      );
}

class _NeonPlatePainter extends CustomPainter {
  const _NeonPlatePainter({
    required this.k,
    required this.radius,
    required this.glow,
    required this.showRim,
    required this.lift,
  });

  final double k;
  final double radius;
  final bool glow;
  final bool showRim;
  final bool lift;

  @override
  void paint(Canvas canvas, Size size) {
    final double rim = math.max(1.6 * k, 1.2);
    final RRect rr = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(rim / 2),
      Radius.circular(math.min(radius * k, size.height / 2)),
    );
    canvas.drawRRect(
      rr,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: lift
              ? const <Color>[Color(0xFF1C1436), Color(0xFF0C0A1C)]
              : const <Color>[Color(0xFF120D26), Color(0xFF06050C)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawRRect(
      rr,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            kChromeViolet.withValues(alpha: 0.12),
            kChromeViolet.withValues(alpha: 0.0),
          ],
          stops: const <double>[0.0, 0.60],
        ).createShader(Offset.zero & size),
    );
    if (glow) {
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = rim * 2.4
          ..color = kChromeViolet.withValues(alpha: 0.28)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 9 * k),
      );
    }
    if (!showRim) return;
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = rim
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            kChromeViolet.withValues(alpha: 1.0),
            kChromeBlue.withValues(alpha: 0.85),
          ],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(covariant _NeonPlatePainter oldDelegate) =>
      oldDelegate.k != k ||
      oldDelegate.radius != radius ||
      oldDelegate.glow != glow ||
      oldDelegate.showRim != showRim ||
      oldDelegate.lift != lift;
}

/// Which of the kit's three panels a body sits in.
enum PoolPanel { wide, list, cell }

/// The body's frame: a gold-rimmed carved panel, with the body inset far
/// enough that nothing lands on the rim or in a corner flourish.
class PoolKitPanel extends StatelessWidget {
  const PoolKitPanel({
    super.key,
    required this.child,
    this.panel = PoolPanel.wide,
    this.k,
    this.padding,
  });

  final Widget child;
  final PoolPanel panel;
  final double? k;
  final EdgeInsets? padding;

  static const Map<PoolPanel, (String, Size)> _parts =
      <PoolPanel, (String, Size)>{
        PoolPanel.wide: ('panel_wide', Size(1290, 300)),
        PoolPanel.list: ('panel_list', Size(620, 420)),
        PoolPanel.cell: ('panel_cell', Size(315, 221)),
      };

  @override
  Widget build(BuildContext context) {
    final kk = k ?? kitScale(PoolMetrics.of(context));
    final (String name, Size native) = _parts[panel]!;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        PoolNineSlice(
          name: name,
          native: native,
          insets: const EdgeInsets.all(62),
        ),
        Padding(
          // The part's rim is 62 reference pixels deep, so content that
          // stops 12 above the edge sits on the carving. Keep it inside.
          padding:
              padding ??
              EdgeInsets.fromLTRB(30 * kk, 20 * kk, 30 * kk, 22 * kk),
          child: child,
        ),
      ],
    );
  }
}

/// The kit's three buttons. Each ships a derived pressed cut, so a tap is
/// felt in the art and not only in the layout.
enum PoolKitButtonKind { primary, secondary, accent, gold }

class PoolKitButton extends StatefulWidget {
  const PoolKitButton({
    super.key,
    required this.label,
    this.icon,
    this.kind = PoolKitButtonKind.secondary,
    this.onTap,
    this.width,
    this.height,
    this.k,
    this.selected = false,
    this.labelColor,
    this.neon = false,
  });

  final String label;
  final IconData? icon;
  final PoolKitButtonKind kind;
  final VoidCallback? onTap;
  final double? width;
  final double? height;
  final double? k;
  final bool selected;

  /// The label's colour when the plate needs one other than the kit's ink
  /// (the gold button carries a dark label).
  final Color? labelColor;

  /// Draws the plate in the chrome's neon material instead of the kit's
  /// carved art. Same box, same tap target.
  final bool neon;

  @override
  State<PoolKitButton> createState() => _PoolKitButtonState();
}

class _PoolKitButtonState extends State<PoolKitButton> {
  bool _down = false;

  static const Map<PoolKitButtonKind, (String, Size, EdgeInsets)> _parts =
      <PoolKitButtonKind, (String, Size, EdgeInsets)>{
        PoolKitButtonKind.primary: (
          'btn_primary',
          Size(360, 72),
          EdgeInsets.fromLTRB(22, 18, 22, 18),
        ),
        PoolKitButtonKind.secondary: (
          'btn_secondary',
          Size(360, 72),
          EdgeInsets.fromLTRB(18, 16, 18, 16),
        ),
        PoolKitButtonKind.accent: (
          'btn_accent',
          Size(360, 72),
          EdgeInsets.fromLTRB(28, 20, 28, 20),
        ),
        // The gold plate the claim button uses: the design's bright bar, so a
        // label on it has to be dark rather than the kit's cream ink.
        PoolKitButtonKind.gold: (
          'btn_gold',
          Size(222, 46),
          EdgeInsets.fromLTRB(20, 12, 20, 12),
        ),
      };

  @override
  Widget build(BuildContext context) {
    final kk = widget.k ?? kitScale(PoolMetrics.of(context));
    final (String name, Size native, EdgeInsets insets) = _parts[widget.kind]!;
    final double w = widget.width ?? native.width * kk;
    final double h = widget.height ?? native.height * kk;
    final bool active = _down || widget.selected;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: SizedBox(
        width: w,
        height: h,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            if (widget.neon)
              Positioned.fill(
                child: PoolNeonPlate(
                  k: kk,
                  // The strip's own rounding, and the bar's one rim: the
                  // button is the pressable thing, so the button is what is
                  // outlined, on a fill a shade above the strip.
                  radius: 14,
                  glow: active,
                  lift: true,
                ),
              )
            else
              Positioned.fill(
                child: PoolNineSlice(
                  name: active ? '${name}_pressed' : name,
                  native: native,
                  insets: insets,
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                if (widget.icon != null) ...<Widget>[
                  Icon(
                    widget.icon,
                    size: math.max(15 * kk, 11),
                    color:
                        widget.labelColor ??
                        (widget.neon ? kChromeInk : kKitInk),
                  ),
                  SizedBox(width: 6 * kk),
                ],
                Flexible(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Cinzel',
                      fontFamilyFallback: const <String>['Cairo'],
                      color:
                          widget.labelColor ??
                          (widget.neon ? kChromeInk : kKitInk),
                      fontSize: math.max(15 * kk, 9),
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                      height: 1.0,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The kit's segmented control: one track, one active tab cut, live labels.
/// This is what an appbar's TabBar, the Cues chips and the Cues sort become
/// once they are inside the shell.
class PoolKitSegmented<T> extends StatelessWidget {
  const PoolKitSegmented({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    this.k,
    this.height,
  });

  final List<(T, String)> items;
  final T selected;
  final ValueChanged<T> onSelected;
  final double? k;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final kk = k ?? kitScale(PoolMetrics.of(context));
    final double h = height ?? 52 * kk;
    // The control is drawn at kk of its cut, so its corner slices have to
    // scale with it. Left in reference pixels, a 20px slice on a 44px cut is
    // taller than the 44*kk box, and paintImage spills the slice outside the
    // box: that is the pill that poked out of the track on the Shop still.
    final EdgeInsets track = EdgeInsets.fromLTRB(18, 16, 18, 16) * kk;
    final EdgeInsets tab = EdgeInsets.fromLTRB(28, 20, 28, 20) * kk;
    // Her tabs are rounded rectangles with a gold border, the same radius and
    // the same border in both states: the notched cut is a plate shape (it is
    // the hub's missions and cue-masters plates) and reads as a banner here.
    // Measured off her strip at 2x: pill 172x44 image px, gap 30, radius 12,
    // border 2 - so 12/44 of the pill's height for the radius, and the gap at
    // 15 layout px, which is 26 reference px on our canvas.
    return SizedBox(
      height: h,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints c) {
          final double gap = 26 * kk;
          // Three slots' worth of width even when a screen shows one tab, so
          // the empty state's single pill is the same size as a tab here
          // instead of stretching across the whole strip.
          final int slots = math.max(items.length, 3);
          final double slot = (c.maxWidth - gap * (slots - 1)) / slots;
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (int i = 0; i < items.length; i++) ...<Widget>[
                if (i > 0) SizedBox(width: gap),
                SizedBox(
                  width: slot,
                  child: _tab(items[i].$1, items[i].$2, kk),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _tab(T value, String label, double kk) {
    final bool selectedHere = value == selected;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onSelected(value),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selectedHere
              ? const Color(0xFF0C341C)
              : const Color(0xFF120C07),
          borderRadius: BorderRadius.circular(12 * kk),
          border: Border.all(color: const Color(0xFF8A6D2B), width: 2 * kk),
        ),
        child: Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selectedHere ? kKitInk : kKitGold,
                  fontSize: math.max(15 * kk, 9),
                  fontWeight: FontWeight.w800,
                  height: 1.0,
                ),
              ),
              // The design's active tab carries a gold dot beside its label.
              if (selectedHere)
                Padding(
                  padding: EdgeInsets.only(left: 8 * kk),
                  child: Container(
                    width: 7 * kk,
                    height: 7 * kk,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: kKitGold,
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

/// One of a screen's tabs, built only when it is the selected one. An
/// IndexedStack lays every child out, and these screens were each written
/// one tab at a time: a tab that was never on screen has never had to lay
/// itself out, so it must not be asked to.
class PoolTabBody extends StatelessWidget {
  const PoolTabBody({super.key, required this.index, required this.pages});

  final int index;
  final List<Widget> pages;

  @override
  Widget build(BuildContext context) => pages[index.clamp(0, pages.length - 1)];
}

/// One setting, or one list row, on the kit's rimmed row plate.
class PoolKitRowPlate extends StatelessWidget {
  const PoolKitRowPlate({super.key, required this.child, this.k, this.padding});

  final Widget child;
  final double? k;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final kk = k ?? kitScale(PoolMetrics.of(context));
    return Stack(
      children: <Widget>[
        const Positioned.fill(
          child: PoolNineSlice(
            name: 'row_item_9slice',
            native: Size(153, 56),
            insets: EdgeInsets.fromLTRB(18, 16, 18, 16),
          ),
        ),
        Padding(
          padding:
              padding ??
              EdgeInsets.symmetric(horizontal: 16 * kk, vertical: 7 * kk),
          child: child,
        ),
      ],
    );
  }
}

/// The wood bar along the bottom of a pool screen, carrying the three places
/// the hub's own bar opens. The strip is the header bar stretched vertically:
/// the kit has no dedicated bottom-bar cut yet, and the parent's call is that
/// the same carved wood serves until one lands.
class PoolKitBottomBar extends StatelessWidget {
  const PoolKitBottomBar({
    super.key,
    required this.k,
    this.dark = true,
    this.myUid = '',
    this.myName = '',
    this.language = 'English',
    this.current,
    this.leading = const <Widget>[],
  });

  final double k;
  final bool dark;
  final String myUid;
  final String myName;
  final String language;
  final String? current;

  // The bar is chrome on every screen but the hub: the three buttons are
  // drawn, not wired, until a design says what the bar does on a sub-screen.
  // A dead button is honest; tapping SHOP while inside Shop is not.

  /// Plates that belong to one screen only (the hub's missions plate and
  /// practice label); empty on every other screen.
  final List<Widget> leading;

  /// The bar's own height, in reference pixels: bottom_bar_9slice is
  /// 1290x97 and stretches horizontally only, so the height stays its own.
  static const double stripHeight = 97;

  @override
  Widget build(BuildContext context) {
    final double h = stripHeight * k;
    final double btnW = 108 * k;
    final double btnH = 58 * k;
    return SizedBox(
      height: h,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // No rim on the strip: the rim belongs to the buttons that sit on
          // it, so the bar carries one rim and one rounding, not two.
          PoolNeonPlate(k: k, radius: 14, showRim: false),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 34 * k),
            // The three places read left to right as SHOP, CLUB, REWARDS on
            // the hub's bar and in the design. Inside the Arabic RTL tree a
            // plain Row lays the first child at the right, which read them
            // backwards here; the bar's own items are English, so the bar
            // itself is laid out left to right.
            child: Row(
              textDirection: TextDirection.ltr,
              children: <Widget>[
                ...leading,
                const Spacer(),
                PoolKitButton(
                  neon: true,
                  label: 'Shop',
                  icon: Icons.storefront_rounded,
                  k: k,
                  width: btnW,
                  height: btnH,
                  selected: current == 'shop',
                ),
                SizedBox(width: 16 * k),
                PoolKitButton(
                  neon: true,
                  label: 'Club',
                  icon: Icons.groups_rounded,
                  k: k,
                  width: btnW,
                  height: btnH,
                  selected: current == 'club',
                ),
                SizedBox(width: 16 * k),
                PoolKitButton(
                  neon: true,
                  label: 'Rewards',
                  icon: Icons.card_giftcard_rounded,
                  k: k,
                  width: btnW,
                  height: btnH,
                  selected: current == 'rewards',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The header: the kit's carved bar, the back plate cut into its left end,
/// the screen's own name, and the pills on the right.
class _KitHeader extends StatelessWidget {
  const _KitHeader({
    required this.metrics,
    required this.title,
    required this.onBack,
    required this.backLabel,
    required this.trailing,
    required this.titleTrailing,
    required this.dark,
  });

  final PoolMetrics metrics;
  final String title;
  final VoidCallback? onBack;
  final String backLabel;
  final List<Widget> trailing;
  final Widget? titleTrailing;
  final bool dark;

  static const double _nativeHeight = 94;
  static const double _plateW = 77;
  static const double _plateH = 65;

  /// The header part's own carving, in reference pixels (see its manifest
  /// insets: 90 / 20 / 90 / 20).
  /// Clear space the band keeps at each end, inside the part's own carving,
  /// so neither the back plate nor the trailing cluster sits on the corner
  /// ornament. Her design stops the last pill about 3.75% of the width short
  /// of the frame; this is that inset, used at both ends.
  static const double _carveInset = 167;

  /// The crest, in reference pixels, and the clear space the title keeps on
  /// each side of it.
  static const double _crest = 108;

  /// Title size in reference pixels, tied to the bar so it cannot grow past
  /// the wood again.
  static const double _titleSize = _nativeHeight * 0.68;

  /// How far to lift the title, as a fraction of its size, so the ink rather
  /// than the line box is centred on the bar. Arabic words carry their
  /// descenders below the box's centre; Cinzel sits close to it already.
  static double _titleLift(String face) => face == 'Cairo' ? 0.13 : 0.03;
  static const double _titleGap = 26;

  /// Where the title's first glyph may start: past the plate, a gap, the
  /// crest, then the title gap. Fixed, so the title never runs into the
  /// crest and never sits on the back plate.
  static double get _titleStart =>
      _carveInset + _plateW + 14 + _crest + _titleGap;

  @override
  Widget build(BuildContext context) {
    final k = kitScale(metrics);
    final double h = _nativeHeight * k;
    final double plateW = _plateW * k;
    final double plateH = _plateH * k;
    return SizedBox(
      height: h,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          PoolNeonPlate(k: k, radius: 14),
          if (onBack != null)
            Positioned(
              // The header's own carving is the first 90 reference pixels of
              // the part; the plate starts past it so it reads as inset in
              // the sign rather than stuck on the corner.
              left: _carveInset * k,
              top: (h - plateH) / 2,
              child: Tooltip(
                message: backLabel,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onBack,
                  child: SizedBox(
                    width: plateW,
                    height: plateH,
                    child: Stack(
                      alignment: Alignment.center,
                      children: <Widget>[
                        Positioned.fill(
                          child: PoolNeonPlate(k: k, radius: 12, glow: false),
                        ),
                        Icon(
                          Icons.arrow_back_rounded,
                          size: math.max(22 * k, 15),
                          color: kChromeInk,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (title.isNotEmpty)
            Positioned(
              left: _titleStart * k - (_crest + _titleGap) * k,
              top: -7 * k,
              child: SizedBox(
                width: 108 * k,
                height: 108 * k,
                child: Image.asset(
                  'assets/hub/kivoo_mark.png',
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.only(
              left: _titleStart * k,
              // Clear of the bar's own end carving, which is the last 90
              // reference pixels of the part.
              right: _carveInset * k,
            ),
            child: Row(
              // The band is composed from the physical left: the back plate,
              // the crest, the title, then the trailing cluster against the
              // right edge. Left to the ambient text direction the title is
              // pushed to the far end and the band's right half sits empty.
              textDirection: TextDirection.ltr,
              children: <Widget>[
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Transform.translate(
                      // The line box centres, but an Arabic word's ink sits
                      // low in it because of the descenders: without this
                      // the tail of a final letter runs at the bar's rim.
                      offset: Offset(
                        0,
                        -_titleLift(kitFace(title)) *
                            math.max(_titleSize * k, 14),
                      ),
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: kitFace(title),
                          color: kChromeInk,
                          // 0.68 of the bar: the ink of an Arabic word with
                          // its descenders runs about 1.05 em, so this keeps
                          // the whole word inside the wood with clear air
                          // above and below, cap height near 55% of the bar.
                          fontSize: math.max(_titleSize * k, 14),
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          height: 1.0,
                          shadows: const <Shadow>[
                            Shadow(
                              color: Color(0x99000000),
                              offset: Offset(0, 1),
                              blurRadius: 2,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (titleTrailing != null) ...<Widget>[
                  SizedBox(width: 12 * k),
                  titleTrailing!,
                ],
                for (final Widget w in trailing) ...<Widget>[
                  SizedBox(width: 16 * k),
                  w,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The coin pill every pool screen's header carries.
///
/// Coins are the app's main currency, so Muse's rule is that the header shows
/// them on every screen. The value comes from the same wallet the Shop reads,
/// and until the wallet answers it shows 0: a number from the design file
/// would be telling the player they hold coins they do not hold.
class PoolHeaderCoins extends StatefulWidget {
  const PoolHeaderCoins({super.key, required this.k, required this.dark});

  final double k;
  final bool dark;

  @override
  State<PoolHeaderCoins> createState() => _PoolHeaderCoinsState();
}

class _PoolHeaderCoinsState extends State<PoolHeaderCoins> {
  final PoolWalletService _wallet = PoolWalletService();
  int _coins = 0;

  @override
  void initState() {
    super.initState();
    // The wallet publishes every change it makes, so the pill follows a
    // claim or a purchase on this screen instead of waiting for a remount.
    PoolWalletService.ticker.addListener(_onWalletChanged);
    _load();
  }

  @override
  void dispose() {
    PoolWalletService.ticker.removeListener(_onWalletChanged);
    super.dispose();
  }

  void _onWalletChanged() {
    final int? coins = PoolWalletService.ticker.coins;
    if (!mounted || coins == null || coins == _coins) return;
    setState(() => _coins = coins);
  }

  Future<void> _load() async {
    final int coins = await _wallet.coins();
    if (mounted && coins != _coins) setState(() => _coins = coins);
  }

  @override
  Widget build(BuildContext context) => PoolPill(
    dark: widget.dark,
    icon: '🪙',
    text: groupThousands(_coins),
  );
}

/// 12450 -> 12,450, the way the design writes a count.
String groupThousands(int value) {
  final String digits = value.abs().toString();
  final StringBuffer out = StringBuffer(value < 0 ? '-' : '');
  for (int i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}
