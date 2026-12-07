import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import 'pool_clubhouse_theme.dart';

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

  @override
  Widget build(BuildContext context) {
    final dark = this.dark;
    final m = metrics;
    return Scaffold(
      backgroundColor: KivooTheme.neonBg,
      body: DecoratedBox(
        decoration: background == null
            ? KivooTheme.background(dark)
            : const BoxDecoration(color: Colors.transparent),
        child: Stack(
          children: [
            if (background != null) Positioned.fill(child: background!),
            Padding(
              padding: m.insets,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (rail.isNotEmpty) _Rail(metrics: m, items: rail, dark: dark),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _TopStrip(
                          metrics: m,
                          title: title,
                          onBack: onBack,
                          backLabel: backLabel,
                          trailing: trailing,
                          titleTrailing: titleTrailing,
                          dark: dark,
                        ),
                        Expanded(child: child),
                      ],
                    ),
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
                    ? Clubhouse.copper.withValues(alpha: 0.42)
                    : (dark
                        ? Colors.white.withValues(alpha: 0.05)
                        : Colors.black.withValues(alpha: 0.04)),
                borderRadius: BorderRadius.circular(m.px(12)),
                border: Border.all(
                  color: selected
                      ? Clubhouse.gold.withValues(alpha: 0.85)
                      : (dark
                          ? Colors.white.withValues(alpha: 0.07)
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

class _TopStrip extends StatelessWidget {
  const _TopStrip({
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

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    final ink = KivooTheme.ink(dark);
    return SizedBox(
      height: m.topBarHeight,
      child: Row(
        children: [
          if (onBack != null) ...[
            PoolPressable(
              onTap: onBack!,
              child: Tooltip(
                message: backLabel,
                child: Container(
                  width: m.px(44),
                  height: m.px(44),
                  decoration: BoxDecoration(
                    color: dark
                        ? Colors.white.withValues(alpha: 0.07)
                        : Colors.black.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(m.px(12)),
                  ),
                  child: Icon(
                    Icons.arrow_back_rounded,
                    size: m.px(18),
                    color: ink,
                  ),
                ),
              ),
            ),
            SizedBox(width: m.gap),
          ],
          // The club mark sits in every pool header, so the room is the same
          // room on every screen. Screens that carry the big crest in their
          // own header (the hub) leave it off.
          if (title.isNotEmpty) ...[
            SizedBox(
              width: m.px(38),
              height: m.px(38),
              child: Image.asset(
                'assets/hub/kivoo_mark.png',
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
              ),
            ),
            SizedBox(width: m.px(10)),
          ],
          // An empty title must not claim flex, or the right aligned group
          // lands mid strip instead of on the right inset.
          if (title.isNotEmpty)
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: ink,
                  fontSize: m.text(18, floor: 15),
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.4,
                  height: 1.0,
                ),
              ),
            ),
          if (titleTrailing != null) ...[
            SizedBox(width: m.px(8)),
            titleTrailing!,
          ],
          // Right aligned and ending on the right inset: the group takes the
          // rest of the strip and packs itself against the end.
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                for (final w in trailing) ...[
                  SizedBox(width: m.gap),
                  SizedBox(width: m.px(96), height: m.px(32), child: w),
                ],
              ],
            ),
          ),
        ],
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
Route<T> poolPageRoute<T>(Widget page, {Duration duration = const Duration(milliseconds: 260)}) {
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
          position: Tween<Offset>(begin: fromRight, end: Offset.zero)
              .animate(curved),
          child: child,
        ),
      );
    },
  );
}
