import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'pool_shell.dart';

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

const Color kRewardsGold = Color(0xFFE8C87A);
const Color kRewardsGoldDim = Color(0x99E8C87A);
const Color kRewardsInk = Color(0xFFF1E3C4);
const Color kRewardsMuted = Color(0xFF9C917F);
const Color kRewardsGreen = Color(0xFF1D5130);
const Color kRewardsWell = Color(0xFF17130F);

/// The seven day chips under the header, with the week's name and where the
/// player is in it. Numbers in the kit's reference pixels, multiplied by [k].
class PoolGiftWeekStrip extends StatelessWidget {
  const PoolGiftWeekStrip({
    super.key,
    required this.k,
    required this.day,
    required this.claimedToday,
  });

  final double k;

  /// The day that can be claimed now, 1..7.
  final int day;
  final bool claimedToday;

  static const double chipWidth = 121;
  static const double chipHeight = 58;
  static const double chipGap = 11;
  static const double titleWidth = 250;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: chipHeight * k,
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
    );
  }

  Widget _title() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Text(
          'هدايا الأسبوع',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textDirection: TextDirection.rtl,
          style: TextStyle(
            color: kRewardsGold,
            fontSize: math.max(22 * k, 10),
            fontWeight: FontWeight.w800,
            height: 1.1,
          ),
        ),
        SizedBox(height: 2 * k),
        Text(
          'اليوم $day من 7 — كمّلها كلها',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textDirection: TextDirection.rtl,
          style: TextStyle(
            color: kRewardsMuted,
            fontSize: math.max(12 * k, 8),
            height: 1.1,
          ),
        ),
      ],
    );
  }

  Widget _chip(PoolGiftDay d) {
    final bool today = d.day == day;
    final bool claimed = d.day < day || (today && claimedToday);
    final bool lit = today || d.bigPrize;
    return SizedBox(
      width: chipWidth * k,
      height: chipHeight * k,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: today ? kRewardsGreen : kRewardsWell,
                borderRadius: BorderRadius.circular(7 * k),
                border: Border.all(
                  color: lit ? kRewardsGold : kRewardsGoldDim,
                  width: math.max(1.2 * k, 0.8),
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Text(
                    'اليوم ${d.day}',
                    maxLines: 1,
                    style: TextStyle(
                      color: kRewardsGold,
                      fontSize: math.max(13 * k, 8),
                      height: 1.05,
                    ),
                  ),
                  SizedBox(height: 3 * k),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Text(
                        '${d.coins}',
                        maxLines: 1,
                        style: TextStyle(
                          color: kRewardsInk,
                          fontSize: math.max(18 * k, 10),
                          fontWeight: FontWeight.w800,
                          height: 1.0,
                        ),
                      ),
                      SizedBox(width: 4 * k),
                      if (d.bigPrize)
                        Icon(
                          Icons.star_rounded,
                          size: math.max(15 * k, 9),
                          color: kRewardsGold,
                        )
                      else
                        Container(
                          width: math.max(11 * k, 7),
                          height: math.max(11 * k, 7),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const RadialGradient(
                              colors: <Color>[Color(0xFFFFE9A8), Color(0xFFBE9130)],
                            ),
                            border: Border.all(
                              color: const Color(0xFF7A5A16),
                              width: math.max(0.8 * k, 0.5),
                            ),
                          ),
                        ),
                    ],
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
                  color: kRewardsGold,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.check_rounded,
                  size: math.max(11 * k, 7),
                  color: kRewardsWell,
                ),
              ),
            ),
        ],
      ),
    );
  }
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
  });

  final double k;
  final int day;
  final bool claimedToday;
  final VoidCallback? onClaim;
  final bool busy;

  PoolGiftDay get _today =>
      kPoolGiftWeek[(day - 1).clamp(0, kPoolGiftWeek.length - 1)];
  PoolGiftDay get _prize => kPoolGiftWeek.last;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(flex: 309, child: _todayPanel()),
        SizedBox(width: 17 * k),
        Expanded(flex: 601, child: _claimPanel()),
        SizedBox(width: 17 * k),
        Expanded(flex: 386, child: _prizePanel()),
      ],
    );
  }

  Widget _panel(Widget child, {EdgeInsets? padding}) => PoolKitPanel(
    panel: PoolPanel.wide,
    k: k,
    // The nine-slice's rim is 62 reference pixels deep on every side, so the
    // content has to start past it or it lands on the carving.
    padding: padding ?? EdgeInsets.fromLTRB(46 * k, 26 * k, 46 * k, 30 * k),
    child: child,
  );

  Widget _label(String text, double size, Color color, {FontWeight w = FontWeight.w800}) {
    return Text(
      text,
      textAlign: TextAlign.center,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textDirection: TextDirection.rtl,
      style: TextStyle(
        color: color,
        fontSize: math.max(size * k, 8),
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
            color: kRewardsGold,
            fontSize: math.max(32 * k, 12),
            fontWeight: FontWeight.w800,
            height: 1.0,
          ),
        ),
        SizedBox(width: 5 * k),
        Text(
          'عملة',
          style: TextStyle(
            color: kRewardsGold,
            fontSize: math.max(16 * k, 9),
            fontWeight: FontWeight.w700,
            height: 1.0,
          ),
        ),
      ],
    );
  }

  Widget _todayPanel() {
    return _panel(
      Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          _label('هدية النهاردة', 24, kRewardsGold),
          SizedBox(height: 8 * k),
          Container(
            width: 92 * k,
            height: 92 * k,
            alignment: Alignment.center,
            child: Image.asset(
              'assets/hub/pill_coins.png',
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
            ),
          ),
          SizedBox(height: 8 * k),
          _amount(_today.coins),
          SizedBox(height: 8 * k),
          _label('بيتغيّر كل يوم', 13, kRewardsMuted, w: FontWeight.w400),
        ],
      ),
    );
  }

  Widget _claimPanel() {
    return _panel(
      padding: EdgeInsets.fromLTRB(54 * k, 24 * k, 54 * k, 28 * k),
      Column(
        children: <Widget>[
          Expanded(
            child: Center(
              child: FractionallySizedBox(
                widthFactor: 0.40,
                child: const AspectRatio(
                  aspectRatio: 1.75,
                  child: PoolGiftBox(),
                ),
              ),
            ),
          ),
          SizedBox(height: 8 * k),
          PoolKitButton(
            label: claimedToday ? 'استلمت هديتك' : 'استلم هديتك',
            kind: PoolKitButtonKind.gold,
            labelColor: const Color(0xFF3A2A10),
            k: k,
            width: 340 * k,
            height: 63 * k,
            selected: busy,
            onTap: (claimedToday || busy) ? null : onClaim,
          ),
        ],
      ),
    );
  }

  Widget _prizePanel() {
    return _panel(
      Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          _label('الجائزة الكبيرة', 24, kRewardsGold),
          SizedBox(height: 8 * k),
          Icon(
            Icons.star_rounded,
            size: math.max(50 * k, 14),
            color: kRewardsGold,
          ),
          SizedBox(height: 6 * k),
          _amount(_prize.coins),
          SizedBox(height: 8 * k),
          _label('كمل 7 أيام', 13, kRewardsInk, w: FontWeight.w400),
          SizedBox(height: 8 * k),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              for (int i = 1; i <= kPoolGiftWeek.length; i++)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 2.5 * k),
                  child: Container(
                    width: 9 * k,
                    height: 9 * k,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i <= day ? kRewardsGold : Colors.transparent,
                      border: Border.all(
                        color: i <= day ? kRewardsGold : kRewardsGoldDim,
                        width: math.max(1.0 * k, 0.7),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          SizedBox(height: 6 * k),
          _label('$day من 7', 13, kRewardsMuted, w: FontWeight.w400),
        ],
      ),
    );
  }
}

/// The week's present, drawn rather than cut from a picture: a red lid over a
/// red body, one gold ribbon down and across, and a bow on the lid. It scales
/// to whatever the panel gives it, so it never gets resampled.
class PoolGiftBox extends StatelessWidget {
  const PoolGiftBox({super.key});

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: const _GiftBoxPainter());
}

class _GiftBoxPainter extends CustomPainter {
  const _GiftBoxPainter();

  static const Color _redTop = Color(0xFFA82525);
  static const Color _redBottom = Color(0xFF651313);
  static const Color _goldLight = Color(0xFFF8E29B);
  static const Color _goldDark = Color(0xFFBE9130);

  void _loop(Canvas canvas, Offset centre, double w, double h, double angle, Paint p, Paint eye) {
    canvas.save();
    canvas.translate(centre.dx, centre.dy);
    canvas.rotate(angle);
    final Rect outer = Rect.fromCenter(center: Offset.zero, width: w, height: h);
    canvas.drawOval(outer, p);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(0, -h * 0.04),
        width: w * 0.52,
        height: h * 0.46,
      ),
      eye,
    );
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;

    final Paint gold = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const <Color>[Color(0xFFFFD98A), Color(0xFFB07F22)],
      ).createShader(Rect.fromLTRB(0, h * 0.26, w, h));
    final Paint lidPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const <Color>[Color(0xFFC33A3A), Color(0xFF9C1F1F)],
      ).createShader(Rect.fromLTRB(0, h * 0.26, w, h * 0.47));
    final Paint bodyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const <Color>[_redTop, _redBottom],
      ).createShader(Rect.fromLTRB(0, h * 0.44, w, h));
    final Paint edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(w * 0.006, 0.5)
      ..color = const Color(0x66000000);

    final Rect body = Rect.fromLTRB(w * 0.02, h * 0.44, w * 0.98, h);
    final Rect lid = Rect.fromLTRB(0, h * 0.26, w, h * 0.47);
    canvas.drawRRect(
      RRect.fromRectAndRadius(body, Radius.circular(w * 0.02)),
      bodyPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(lid, Radius.circular(w * 0.025)),
      lidPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(body, Radius.circular(w * 0.02)),
      edge,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(lid, Radius.circular(w * 0.025)),
      edge,
    );
    canvas.drawLine(
      Offset(0, h * 0.47),
      Offset(w, h * 0.47),
      Paint()
        ..color = const Color(0xFFFFE9A8).withValues(alpha: 0.8)
        ..strokeWidth = math.max(h * 0.016, 0.6),
    );

    canvas.drawRect(
      Rect.fromLTRB(w * 0.435, h * 0.26, w * 0.565, h),
      gold,
    );
    canvas.drawRect(
      Rect.fromLTRB(w * 0.02, h * 0.60, w * 0.98, h * 0.76),
      gold,
    );

    final Paint bow = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const <Color>[Color(0xFFFFE9A8), Color(0xFFC08F2E)],
      ).createShader(Rect.fromLTRB(0, 0, w, h * 0.45));
    final Paint eye = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const <Color>[Color(0xFF9C1F1F), Color(0xFF6B1212)],
      ).createShader(Rect.fromLTRB(0, 0, w, h * 0.45));
    _loop(canvas, Offset(w * 0.37, h * 0.225), w * 0.28, h * 0.18, -0.42, bow, eye);
    _loop(canvas, Offset(w * 0.63, h * 0.225), w * 0.28, h * 0.18, 0.42, bow, eye);
    canvas.drawCircle(Offset(w * 0.5, h * 0.255), w * 0.05, bow);
    canvas.drawCircle(Offset(w * 0.5, h * 0.255), w * 0.05, edge);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
