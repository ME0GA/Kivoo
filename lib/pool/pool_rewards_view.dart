import 'dart:math' as math;

import 'package:flutter/material.dart';

/// One day of the week's gifts: the coins it pays and whether it is the
/// week's big prize. The list order is the design's own (day 1 first).
class PoolGiftDay {
  const PoolGiftDay({
    required this.day,
    required this.coins,
    this.bigPrize = false,
  });

  final int day;
  final int coins;
  final bool bigPrize;
}

/// The week Muse drew, in one table. The strip, the big-prize panel and the
/// claim button all read this list, so the amount a chip shows and the amount
/// a claim pays cannot disagree.
const List<PoolGiftDay> kPoolGiftWeek = <PoolGiftDay>[
  PoolGiftDay(day: 1, coins: 100),
  PoolGiftDay(day: 2, coins: 150),
  PoolGiftDay(day: 3, coins: 500),
  PoolGiftDay(day: 4, coins: 200),
  PoolGiftDay(day: 5, coins: 250),
  PoolGiftDay(day: 6, coins: 300),
  PoolGiftDay(day: 7, coins: 1000, bigPrize: true),
];

/// Every word on this screen that came from Muse's mockup, in one place.
///
/// UNCONFIRMED: Mega has not said these stand. The day amounts in
/// [kPoolGiftWeek] above are Muse's numbers too, not his, and the panel
/// amounts read straight off that table, so a change to either is one edit
/// here and nothing else moves.
///
/// Her drawing labels today's chip "النهاردة" and the prize note "كل 7 أيام";
/// ours still say "اليوم N" and "كمل 7 أيام" because those are the words Mega
/// has already seen. Both live here, so switching them is one line each.
class PoolRewardsCopy {
  const PoolRewardsCopy._();

  static const String weekTitle = 'هدايا الأسبوع';
  static String weekSubtitle(int day) => 'اليوم $day من 7 — كمّلها كلها';

  static const String dayLabel = 'اليوم';
  static const String todayLabel = 'النهاردة';

  static const String prizeTitle = 'الجائزة الكبيرة';
  static const String prizeNote = 'كل 7 أيام';

  static const String todayTitle = 'هدية النهاردة';
  static const String todayNote = 'بتتغير كل يوم';

  static const String claimIdle = 'استلم هديتك';
  static const String claimDone = 'استلمت هديتك';
}

/// How hard the screen's neon pushes. The layout is identical in both takes;
/// only the edge weight, the glow and whether a lit surface is filled or
/// outlined change.
enum PoolRewardsGlow { restrained, loud }

/// The K logo's own rim, measured off the asset: violet at the head of the
/// mark, blue at its foot. Every outline on this screen runs the same pair.
const Color kNeonViolet = Color(0xFF9B4DFF);
const Color kNeonBlue = Color(0xFF3D6BFF);
const Color kNeonInk = Color(0xFFF3EFFF);
const Color kNeonMuted = Color(0xFF9188B4);
const Color kNeonVioletSoft = Color(0xFFC9AEFF);
const Color kCoinGold = Color(0xFFF5C95C);

LinearGradient _neonEdge(double topAlpha, double bottomAlpha) =>
    LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[
        kNeonViolet.withValues(alpha: topAlpha),
        kNeonBlue.withValues(alpha: bottomAlpha),
      ],
    );

/// The few numbers the two takes disagree about, in one place.
class _Skin {
  const _Skin(this.glow, this.k);

  final PoolRewardsGlow glow;
  final double k;

  bool get loud => glow == PoolRewardsGlow.loud;

  /// The thin outline on a panel, in logical pixels.
  double get edge => loud ? math.max(1.8 * k, 1.3) : math.max(1.5 * k, 1.2);

  double get radius => 16 * k;
}

/// One of the three Rewards panels, drawn as Muse's frame art.
///
/// Her frames carry their own interior and their own rim, so nothing is
/// painted underneath them: a drawn fill or edge there would give the same
/// double edge the bottom bar had. The frame is drawn at the panel's rect and
/// the panel's content sits on top of it.
class _NeonPanel extends StatelessWidget {
  const _NeonPanel({
    required this.frame,
    required this.padding,
    required this.child,
  });

  final String frame;
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Image.asset(frame, fit: BoxFit.fill),
        Padding(padding: padding, child: child),
      ],
    );
  }
}

/// A five-point star drawn as a shape, so the screen carries no cartoon icon:
/// violet-to-blue fill, a hairline edge, and a blur behind it when the take
/// asks for one.
class _NeonStar extends StatelessWidget {
  const _NeonStar({required this.size, required this.skin, this.gold = false});

  final double size;
  final _Skin skin;

  /// Her prize star is gold, not the neon violet the kit used.
  final bool gold;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: CustomPaint(painter: _StarPainter(loud: skin.loud, gold: gold)),
  );
}

class _StarPainter extends CustomPainter {
  const _StarPainter({required this.loud, this.gold = false});

  final bool loud;
  final bool gold;

  static Path _path(Size size) {
    final Offset c = Offset(size.width / 2, size.height / 2);
    final double outer = math.min(size.width, size.height) / 2;
    final double inner = outer * 0.44;
    final Path p = Path();
    for (int i = 0; i < 10; i++) {
      final double r = i.isEven ? outer : inner;
      final double a = -math.pi / 2 + i * math.pi / 5;
      final Offset pt = Offset(c.dx + r * math.cos(a), c.dy + r * math.sin(a));
      if (i == 0) {
        p.moveTo(pt.dx, pt.dy);
      } else {
        p.lineTo(pt.dx, pt.dy);
      }
    }
    return p..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final Path path = _path(size);
    if (loud) {
      canvas.drawPath(
        path,
        Paint()
          ..color = (gold ? kCoinGold : kNeonViolet).withValues(alpha: 0.55)
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            math.max(size.width * 0.10, 1.5),
          ),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: gold
              ? <Color>[const Color(0xFFFFE9A8), kCoinGold]
              : <Color>[kNeonVioletSoft, kNeonBlue],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(size.width * 0.035, 0.7)
        ..color = kNeonInk.withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(covariant _StarPainter oldDelegate) =>
      oldDelegate.loud != loud || oldDelegate.gold != gold;
}

/// The seven day chips under the header, with the week's name and where the
/// player is in it. Numbers in the kit's reference pixels, multiplied by [k].
class PoolGiftWeekStrip extends StatelessWidget {
  const PoolGiftWeekStrip({
    super.key,
    required this.k,
    required this.day,
    required this.claimedToday,
    this.glow = PoolRewardsGlow.restrained,
  });

  final double k;

  /// The day that can be claimed now, 1..7.
  final int day;
  final bool claimedToday;
  final PoolRewardsGlow glow;

  static const double chipWidth = 106;
  static const double chipHeight = 58;
  static const double chipGap = 16;
  static const double titleWidth = 220;

  @override
  Widget build(BuildContext context) {
    // Her strip is 1346x72 at 182 from the plate's left edge, so it is laid
    // out at that size and offset rather than stretched to the full width:
    // the band, the panels and the bar then share one geometry.
    return SizedBox(
      width: 1346 * k,
      height: 72 * k,
      child: Stack(
        children: <Widget>[
          // Muse's wood band, from the clean stretch of her header groove,
          // stretched sideways to her strip's width: 1346x72 at 1:1.
          Positioned.fill(
            child: Image.asset(
              'assets/muse/rewards/band_wood_1346x72.png',
              fit: BoxFit.fill,
              filterQuality: FilterQuality.high,
            ),
          ),
          Positioned.fill(
            child: Padding(
        // Her strip starts inside the frame, not flush against the edge.
        padding: EdgeInsetsDirectional.only(start: 14 * k),
        child: Row(
        children: <Widget>[
          SizedBox(width: titleWidth * k, child: _title()),
          SizedBox(width: 12 * k),
          for (final PoolGiftDay d in kPoolGiftWeek) ...<Widget>[
            _chip(d),
            SizedBox(width: chipGap * k),
          ],
          // The design leaves the rest of the strip empty at its far end,
          // which is the left end in Arabic.
          const Spacer(),
        ],
      ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _title() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Text(
          PoolRewardsCopy.weekTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textDirection: TextDirection.rtl,
          style: TextStyle(
            color: kNeonInk,
            fontSize: math.max(22 * k, 10),
            fontWeight: FontWeight.w800,
            height: 1.1,
          ),
        ),
        SizedBox(height: 2 * k),
        Text(
          PoolRewardsCopy.weekSubtitle(day),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textDirection: TextDirection.rtl,
          style: TextStyle(
            color: kNeonVioletSoft,
            fontSize: math.max(16 * k, 11),
            fontWeight: FontWeight.w600,
            height: 1.1,
          ),
        ),
      ],
    );
  }

  Widget _chip(PoolGiftDay d) {
    final _Skin skin = _Skin(glow, k);
    final bool today = d.day == day;
    final bool claimed = d.day < day || (today && claimedToday);
    final bool lit = today && !claimed;

    final Color fillTop;
    final Color fillBottom;
    final Gradient? fillGradient;
    final List<BoxShadow> halo;
    final Color edgeTop;
    final Color edgeBottom;
    final Color labelInk;
    final Color amountInk;

    if (lit && skin.loud) {
      fillTop = const Color(0xFF7C3AED);
      fillBottom = const Color(0xFF3B4FE0);
      fillGradient = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[fillTop, fillBottom],
      );
      halo = <BoxShadow>[
        BoxShadow(
          color: kNeonViolet.withValues(alpha: 0.70),
          blurRadius: 16 * k,
          spreadRadius: 1.5 * k,
        ),
      ];
      edgeTop = kNeonInk.withValues(alpha: 0.65);
      edgeBottom = kNeonInk.withValues(alpha: 0.35);
      labelInk = kNeonInk.withValues(alpha: 0.92);
      amountInk = const Color(0xFFFFFFFF);
    } else if (lit) {
      fillTop = const Color(0xFF271858);
      fillBottom = const Color(0xFF170F36);
      fillGradient = null;
      halo = <BoxShadow>[
        BoxShadow(
          color: kNeonViolet.withValues(alpha: 0.34),
          blurRadius: 10 * k,
          spreadRadius: 0.5 * k,
        ),
      ];
      edgeTop = kNeonViolet.withValues(alpha: 0.95);
      edgeBottom = kNeonBlue.withValues(alpha: 0.70);
      labelInk = kNeonVioletSoft;
      amountInk = const Color(0xFFFFFFFF);
    } else if (claimed) {
      fillTop = const Color(0xFF07060D);
      fillBottom = const Color(0xFF05040A);
      fillGradient = null;
      halo = const <BoxShadow>[];
      edgeTop = kNeonViolet.withValues(alpha: 0.20);
      edgeBottom = kNeonBlue.withValues(alpha: 0.14);
      labelInk = kNeonMuted.withValues(alpha: 0.60);
      amountInk = kNeonMuted.withValues(alpha: 0.55);
    } else {
      fillTop = const Color(0xFF0B0916);
      fillBottom = const Color(0xFF07060E);
      fillGradient = null;
      halo = const <BoxShadow>[];
      edgeTop = d.bigPrize
          ? kNeonBlue.withValues(alpha: 0.62)
          : kNeonViolet.withValues(alpha: 0.34);
      edgeBottom = d.bigPrize
          ? kNeonBlue.withValues(alpha: 0.50)
          : kNeonBlue.withValues(alpha: 0.24);
      labelInk = kNeonMuted;
      amountInk = kNeonInk.withValues(alpha: 0.88);
    }

    return SizedBox(
      width: chipWidth * k,
      height: chipHeight * k,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: fillGradient == null ? fillTop : null,
                gradient: fillGradient,
                borderRadius: BorderRadius.circular(chipHeight * k / 2),
                border: Border.all(
                  color: Colors.transparent,
                  width: math.max(1.1 * k, 0.9),
                ),
                boxShadow: halo,
              ),
              child: Stack(
                children: <Widget>[
                  // The rim is its own hairline so it can run the two-colour
                  // gradient that a solid border colour cannot.
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _ChipRimPainter(
                        radius: chipHeight * k / 2,
                        width: math.max(1.1 * k, 0.9),
                        top: edgeTop,
                        bottom: edgeBottom,
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10 * k),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          today
                              ? PoolRewardsCopy.todayLabel
                              : '${PoolRewardsCopy.dayLabel} ${d.day}',
                          maxLines: 1,
                          style: TextStyle(
                            color: labelInk,
                            fontSize: math.max(13 * k, 9),
                            height: 1.05,
                          ),
                        ),
                        SizedBox(height: 3 * k),
                        // The pill is her width, so the amount row shrinks to
                        // fit rather than pushing the pill's edge out.
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Text(
                              '${d.coins}',
                              maxLines: 1,
                              style: TextStyle(
                                color: amountInk,
                                fontSize: math.max(18 * k, 10),
                                fontWeight: FontWeight.w800,
                                height: 1.0,
                              ),
                            ),
                            SizedBox(width: 4 * k),
                            if (claimed && !d.bigPrize)
                              Icon(
                                Icons.check_rounded,
                                size: math.max(15 * k, 9),
                                color: kCoinGold,
                              )
                            else if (d.bigPrize)
                              _NeonStar(
                                size: math.max(15 * k, 9),
                                skin: skin,
                              )
                            else
                              Container(
                                width: math.max(11 * k, 7),
                                height: math.max(11 * k, 7),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: RadialGradient(
                                    colors: claimed
                                        ? const <Color>[
                                            Color(0x665B4A1E),
                                            Color(0x335B4A1E),
                                          ]
                                        : const <Color>[
                                            Color(0xFFFFE9A8),
                                            Color(0xFFBE9130),
                                          ],
                                  ),
                                  boxShadow: claimed
                                      ? null
                                      : <BoxShadow>[
                                          BoxShadow(
                                            color: kCoinGold.withValues(
                                              alpha: skin.loud ? 0.55 : 0.35,
                                            ),
                                            blurRadius: 6 * k,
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
                ],
              ),
            ),
          ),
          if (claimed)
            Positioned(
              right: 4 * k,
              top: -2 * k,
              child: Container(
                width: 17 * k,
                height: 17 * k,
                decoration: BoxDecoration(
                  color: kNeonViolet.withValues(alpha: 0.92),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: kNeonInk.withValues(alpha: 0.35),
                    width: math.max(0.7 * k, 0.5),
                  ),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.check_rounded,
                  size: math.max(11 * k, 7),
                  color: kNeonInk,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The pill's hairline rim, drawn so it can carry the violet-to-blue gradient
/// a BoxDecoration border cannot.
class _ChipRimPainter extends CustomPainter {
  const _ChipRimPainter({
    required this.radius,
    required this.width,
    required this.top,
    required this.bottom,
  });

  final double radius;
  final double width;
  final Color top;
  final Color bottom;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect rect = (Offset.zero & size).deflate(width / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[top, bottom],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(covariant _ChipRimPainter oldDelegate) =>
      oldDelegate.top != top ||
      oldDelegate.bottom != bottom ||
      oldDelegate.width != width;
}

/// The Rewards body: today's gift, the gift to claim, and the week's big
/// prize. Read right to left it is the design's order, so the children are
/// listed in that order and the tree's own direction lays them out.
class PoolRewardsView extends StatelessWidget {
  const PoolRewardsView({
    super.key,
    required this.k,
    required this.day,
    required this.claimedToday,
    required this.onClaim,
    this.busy = false,
    this.glow = PoolRewardsGlow.restrained,
  });

  final double k;
  final int day;
  final bool claimedToday;
  final VoidCallback? onClaim;
  final bool busy;
  final PoolRewardsGlow glow;

  PoolGiftDay get _today =>
      kPoolGiftWeek[(day - 1).clamp(0, kPoolGiftWeek.length - 1)];
  PoolGiftDay get _prize => kPoolGiftWeek.last;

  _Skin get _skin => _Skin(glow, k);

  /// Her three frames at their own half-size, in logical px: 309, 600 and 386
  /// wide and 345 tall, with her 17 gaps. The row is laid out at exactly that
  /// size and then scaled by one factor to fit the space, so every frame keeps
  /// its own aspect and its ornaments stay whole on all four sides instead of
  /// being cropped by a flex fit.
  static const double _frameH = 345;
  static const double _frameWToday = 309;
  static const double _frameWClaim = 600;
  static const double _frameWPrize = 386;
  static const double _frameGap = 17;

  @override
  Widget build(BuildContext context) {
    const double rowW = _frameWToday + _frameWClaim + _frameWPrize +
        2 * _frameGap;
    // Laid out at her own numbers times the shell's one chrome scale, and only
    // ever shrunk if the space is smaller than that. A fit that grows would
    // scale the frames without scaling what sits in them, which is exactly how
    // the panel contents came loose from their frames.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: SizedBox(
        width: rowW * k,
        height: _frameH * k,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SizedBox(width: _frameWToday * k, child: _todayPanel()),
            SizedBox(width: _frameGap * k),
            SizedBox(width: _frameWClaim * k, child: _claimPanel()),
            SizedBox(width: _frameGap * k),
            SizedBox(width: _frameWPrize * k, child: _prizePanel()),
          ],
        ),
      ),
    );
  }

  Widget _panel(String frame, Widget child, {EdgeInsets? padding}) =>
      _NeonPanel(
        frame: frame,
        // Her blocks hang from the top of the frame 45 ref px down, with the
        // space left under them; centring them floated the whole block low and
        // is what pushed the dots and the day line at the frame's bottom.
        padding: padding ?? EdgeInsets.fromLTRB(46 * k, 36 * k, 46 * k, 24 * k),
        child: child,
      );

  Widget _label(
    String text,
    double size,
    Color color, {
    FontWeight w = FontWeight.w800,
  }) {
    return Text(
      text,
      textAlign: TextAlign.center,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textDirection: TextDirection.rtl,
      style: TextStyle(
        color: color,
        fontSize: math.max(size * k, 9),
        fontWeight: w,
        height: 1.1,
      ),
    );
  }

  /// "500 عملة": the amount leads and the unit follows it, as the design
  /// sets them, with the amount carrying the size.
  Widget _amount(int coins) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: <Widget>[
        Text(
          '$coins',
          style: TextStyle(
            color: const Color(0xFFFFFFFF),
            fontSize: math.max(32 * k, 12),
            fontWeight: FontWeight.w800,
            height: 1.0,
          ),
        ),
        SizedBox(width: 5 * k),
        Text(
          'عملة',
          style: TextStyle(
            color: kNeonVioletSoft,
            fontSize: math.max(16 * k, 9),
            fontWeight: FontWeight.w700,
            height: 1.0,
          ),
        ),
      ],
    );
  }

  Widget _todayPanel() {
    final _Skin skin = _skin;
    return _panel(
      'assets/muse/rewards/frame_side_309.png',
      Column(
        mainAxisAlignment: MainAxisAlignment.start,
        children: <Widget>[
          _label(PoolRewardsCopy.todayTitle, 24, kNeonVioletSoft),
          SizedBox(height: 8 * k),
          // The coin keeps its gold and its art; it is just smaller now, and
          // it sits in its own light instead of lying flat on the panel.
          Container(
            width: 66 * k,
            height: 66 * k,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: <Color>[
                  kCoinGold.withValues(alpha: skin.loud ? 0.34 : 0.22),
                  kCoinGold.withValues(alpha: 0.0),
                ],
              ),
            ),
            padding: EdgeInsets.all(3 * k),
            child: Image.asset(
              'assets/hub/pill_coins.png',
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
            ),
          ),
          SizedBox(height: 8 * k),
          _amount(_today.coins),
          SizedBox(height: 8 * k),
          _label(PoolRewardsCopy.todayNote, 13, kNeonMuted,
              w: FontWeight.w400),
        ],
      ),
    );
  }

  Widget _claimPanel() {
    final _Skin skin = _skin;
    final EdgeInsets pad = EdgeInsets.fromLTRB(54 * k, 24 * k, 54 * k, 28 * k);
    return _panel(
      'assets/muse/rewards/frame_mid.png',
      padding: pad,
      LayoutBuilder(
        builder: (BuildContext context, BoxConstraints c) {
          // Sizes as shares of the panel itself, so the gift and the button
          // keep the same relation to the frame at any scale.
          final double panelW = c.maxWidth + pad.horizontal;
          // Her revised drawing: on a 640 px middle panel the gift is 150 px
          // and the button 260 px, so 0.234 and 0.406 of the panel width.
          // Muse's note on the card: the gift was small in a lot of open
          // frame. It is bigger now, with her own gift art and a soft violet
          // light under it so the card has a centre.
          final double giftW = panelW * 0.31;
          final double buttonW = panelW * 0.406;
          return Column(
            children: <Widget>[
              Expanded(
                child: Center(
                  child: SizedBox(
                    width: giftW,
                    height: giftW / 1.75,
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: <Widget>[
                        Positioned.fill(
                          child: Transform.scale(
                            scale: 2.4,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  colors: <Color>[
                                    kNeonViolet.withValues(
                                      alpha: skin.loud ? 0.46 : 0.36,
                                    ),
                                    kNeonViolet.withValues(alpha: 0.0),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(child: PoolGiftBox(glow: glow)),
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(height: 18 * k),
              _NeonClaimButton(
                skin: skin,
                label: claimedToday
                    ? PoolRewardsCopy.claimDone
                    : PoolRewardsCopy.claimIdle,
                width: buttonW,
                height: buttonW * 63 / 340,
                enabled: !claimedToday && !busy,
                busy: busy,
                onTap: onClaim,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _prizePanel() {
    final _Skin skin = _skin;
    return _panel(
      'assets/muse/rewards/frame_side_386.png',
      // Her today block hangs lower than the prize block: 51 ref px down,
      // not 36.
      padding: EdgeInsets.fromLTRB(46 * k, 51 * k, 46 * k, 24 * k),
      Column(
        mainAxisAlignment: MainAxisAlignment.start,
        children: <Widget>[
          _label(PoolRewardsCopy.prizeTitle, 22, kNeonVioletSoft),
          SizedBox(height: 14 * k),
          _NeonStar(size: math.max(40 * k, 14), skin: skin, gold: true),
          SizedBox(height: 6 * k),
          _amount(_prize.coins),
          SizedBox(height: 8 * k),
          _label(PoolRewardsCopy.prizeNote, 13,
              kNeonInk.withValues(alpha: 0.85), w: FontWeight.w400),
          SizedBox(height: 15 * k),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              for (int i = 1; i <= kPoolGiftWeek.length; i++)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 2.5 * k),
                  child: Container(
                    width: 11 * k,
                    height: 11 * k,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i <= day ? kNeonViolet : Colors.transparent,
                      boxShadow: i <= day
                          ? <BoxShadow>[
                              BoxShadow(
                                color: kNeonViolet.withValues(
                                  alpha: skin.loud ? 0.75 : 0.40,
                                ),
                                blurRadius: 7 * k,
                              ),
                            ]
                          : null,
                      border: Border.all(
                        color: i <= day
                            ? kNeonViolet
                            : kNeonBlue.withValues(alpha: 0.35),
                        width: math.max(1.0 * k, 0.7),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: 6 * k),
          _label('$day من 7', 13, kNeonMuted, w: FontWeight.w400),
        ],
      ),
    );
  }
}

/// The one button that pays: a dark plate with a neon rim when the take is
/// restrained, a lit violet-to-blue plate when it is loud. Same rect as the
/// kit button it replaces.
class _NeonClaimButton extends StatelessWidget {
  const _NeonClaimButton({
    required this.skin,
    required this.label,
    required this.width,
    required this.height,
    required this.enabled,
    required this.busy,
    required this.onTap,
  });

  final _Skin skin;
  final String label;
  final double width;
  final double height;
  final bool enabled;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final double radius = height / 2;
    final bool lit = enabled && skin.loud;
    // Deep enough that white on it clears 5:1 at both ends of the sweep.
    final Gradient? fill = lit
        ? const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0xFF6D28D9), Color(0xFF2E5BE0)],
          )
        : null;
    final Color ink = !enabled
        ? kNeonMuted.withValues(alpha: 0.75)
        : (lit ? const Color(0xFFFFFFFF) : kNeonInk);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: busy ? 0.65 : 1,
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            color: fill == null
                ? (enabled ? const Color(0xFF140F28) : const Color(0xFF0A0814))
                : null,
            gradient: fill,
            boxShadow: <BoxShadow>[
              if (enabled)
                BoxShadow(
                  color: kNeonViolet.withValues(alpha: lit ? 0.55 : 0.22),
                  blurRadius: (lit ? 22 : 12) * skin.k,
                  spreadRadius: (lit ? 1.5 : 0) * skin.k,
                ),
            ],
          ),
          // Muse's claim plate: 680x126 authored, drawn at 340x63, an exact
          // 2x, so her rim is the rim and the text sits on it.
          child: ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                Image.asset('assets/muse/claim_button.png', fit: BoxFit.fill),
                Center(
                  child: Text(
                    label,
                    maxLines: 1,
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      color: ink,
                      fontSize: math.max(20 * skin.k, 11),
                      fontWeight: FontWeight.w800,
                      height: 1.0,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The week's present, drawn rather than cut from a picture: a dark box, a
/// lit lid, and one violet-to-blue ribbon with a clean bow. It scales to
/// whatever the panel gives it, so it never gets resampled.
class PoolGiftBox extends StatelessWidget {
  const PoolGiftBox({super.key, this.glow = PoolRewardsGlow.restrained});

  final PoolRewardsGlow glow;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _GiftBoxPainter(loud: glow == PoolRewardsGlow.loud),
  );
}

class _GiftBoxPainter extends CustomPainter {
  const _GiftBoxPainter({required this.loud});

  final bool loud;

  static const Color _lidTop = Color(0xFF3B2B7E);
  static const Color _lidBottom = Color(0xFF231B55);
  static const Color _bodyTop = Color(0xFF1D1648);
  static const Color _bodyBottom = Color(0xFF0A0819);
  static const Color _hairline = Color(0xB3D9C6FF);

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    // The box sits in its own light, so it reads as an object on the panel
    // rather than a sticker on it.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, 0.2),
          radius: 0.60,
          colors: <Color>[
            kNeonViolet.withValues(alpha: loud ? 0.30 : 0.15),
            kNeonViolet.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );

    final double bodyW = w * 0.76;
    final Rect body = Rect.fromLTRB(
      (w - bodyW) / 2,
      h * 0.45,
      (w + bodyW) / 2,
      h * 0.93,
    );
    final double lidW = w * 0.86;
    final Rect lid = Rect.fromLTRB(
      (w - lidW) / 2,
      h * 0.30,
      (w + lidW) / 2,
      h * 0.475,
    );
    final double bodyR = w * 0.026;
    final double lidR = w * 0.028;
    final double hair = math.max(w * 0.0035, 0.6);

    // A soft shadow under the box grounds it.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.5, body.bottom - h * 0.005),
        width: bodyW * 1.02,
        height: h * 0.12,
      ),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.55)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, h * 0.045),
    );

    final RRect bodyRR = RRect.fromRectAndRadius(body, Radius.circular(bodyR));
    final RRect lidRR = RRect.fromRectAndRadius(lid, Radius.circular(lidR));

    // Body: dark, with its two flanks shaded so it reads as a volume.
    canvas.drawRRect(
      bodyRR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[_bodyTop, _bodyBottom],
        ).createShader(body),
    );
    canvas.drawRRect(
      bodyRR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: <Color>[
            Color(0x8C000000),
            Color(0x00000000),
            Color(0x00000000),
            Color(0x8C000000),
          ],
          stops: <double>[0.0, 0.20, 0.80, 1.0],
        ).createShader(body),
    );

    // Lid: the lit face, wider than the body, with a highlight along its top.
    canvas.drawRRect(
      lidRR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[_lidTop, _lidBottom],
        ).createShader(lid),
    );
    canvas.drawLine(
      Offset(lid.left + lidR * 0.7, lid.top + hair * 2),
      Offset(lid.right - lidR * 0.7, lid.top + hair * 2),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.30)
        ..strokeWidth = math.max(h * 0.010, 0.6),
    );
    // The lid sits on the body, so it throws a little shadow down onto it.
    canvas.save();
    canvas.clipRRect(bodyRR);
    canvas.drawRect(
      Rect.fromLTRB(body.left, lid.bottom, body.right, lid.bottom + h * 0.09),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Colors.black.withValues(alpha: 0.55),
            Colors.black.withValues(alpha: 0.0),
          ],
        ).createShader(
          Rect.fromLTRB(
            body.left,
            lid.bottom,
            body.right,
            lid.bottom + h * 0.09,
          ),
        ),
    );
    canvas.restore();

    // The ribbon: one band down the middle, one across the body, both
    // clipped to the box so no end pokes out.
    final Path boxPath = Path.combine(
      PathOperation.union,
      Path()..addRRect(bodyRR),
      Path()..addRRect(lidRR),
    );
    final Paint ribbon = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[Color(0xFFA45CFF), kNeonBlue],
      ).createShader(Offset.zero & size);
    final Rect vertical = Rect.fromLTRB(
      w * 0.4475,
      lid.top,
      w * 0.5525,
      body.bottom,
    );
    final Rect horizontal = Rect.fromLTRB(
      body.left,
      h * 0.625,
      body.right,
      h * 0.705,
    );
    canvas.save();
    canvas.clipPath(boxPath);
    if (loud) {
      for (final Rect band in <Rect>[vertical, horizontal]) {
        canvas.drawRect(
          band,
          Paint()
            ..color = kNeonViolet.withValues(alpha: 0.55)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.035),
        );
      }
    }
    canvas.drawRect(vertical, ribbon);
    canvas.drawRect(horizontal, ribbon);
    // A lit edge down the ribbon, so it reads as a ribbon and not a stripe.
    canvas.drawRect(
      Rect.fromLTRB(
        vertical.left,
        lid.top,
        vertical.left + hair * 2,
        body.bottom,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.22),
    );
    canvas.restore();

    // The lid's front edge, so the two halves read as a lid on a box.
    canvas.drawLine(
      Offset(lid.left + lidR * 0.6, lid.bottom),
      Offset(lid.right - lidR * 0.6, lid.bottom),
      Paint()
        ..color = kNeonInk.withValues(alpha: 0.18)
        ..strokeWidth = math.max(h * 0.010, 0.6),
    );

    for (final RRect rr in <RRect>[bodyRR, lidRR]) {
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = hair
          ..color = _hairline,
      );
    }

    // The bow: two rounded loops drawn as strokes, and a knot on top.
    final double kx = w * 0.5;
    final double ky = lid.top - h * 0.020;
    final Path bow = _bowPath(kx, ky, w, h);
    final Shader bowShader = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[Color(0xFFB98CFF), kNeonBlue],
    ).createShader(Rect.fromLTRB(w * 0.25, h * 0.12, w * 0.75, h * 0.36));
    if (loud) {
      canvas.drawPath(
        bow,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(w * 0.048, 1.4)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = kNeonViolet.withValues(alpha: 0.50)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.030),
      );
    }
    canvas.drawPath(
      bow,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(w * 0.026, 1.0)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..shader = bowShader,
    );
    final Offset knot = Offset(kx, ky + h * 0.010);
    final double knotR = math.max(w * 0.030, 1.2);
    canvas.drawCircle(
      knot,
      knotR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xFFC9A6FF), Color(0xFF6A7BFF)],
        ).createShader(Rect.fromCircle(center: knot, radius: knotR)),
    );
    canvas.drawCircle(
      knot,
      knotR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = hair
        ..color = kNeonInk.withValues(alpha: 0.55),
    );
  }

  /// Both loops in one path: out from the knot, around, and back.
  Path _bowPath(double kx, double ky, double w, double h) {
    final Path p = Path();
    p.moveTo(kx - w * 0.012, ky + h * 0.010);
    p.cubicTo(
      kx - w * 0.070,
      ky - h * 0.105,
      kx - w * 0.190,
      ky - h * 0.100,
      kx - w * 0.182,
      ky - h * 0.008,
    );
    p.cubicTo(
      kx - w * 0.176,
      ky + h * 0.062,
      kx - w * 0.052,
      ky + h * 0.048,
      kx - w * 0.012,
      ky + h * 0.010,
    );
    p.moveTo(kx + w * 0.012, ky + h * 0.010);
    p.cubicTo(
      kx + w * 0.070,
      ky - h * 0.105,
      kx + w * 0.190,
      ky - h * 0.100,
      kx + w * 0.182,
      ky - h * 0.008,
    );
    p.cubicTo(
      kx + w * 0.176,
      ky + h * 0.062,
      kx + w * 0.052,
      ky + h * 0.048,
      kx + w * 0.012,
      ky + h * 0.010,
    );
    return p;
  }

  @override
  bool shouldRepaint(covariant _GiftBoxPainter oldDelegate) =>
      oldDelegate.loud != loud;
}
