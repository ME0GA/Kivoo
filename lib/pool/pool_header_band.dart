import 'package:flutter/material.dart';

/// One pill slot on the header band, positioned in the band's own reference
/// box so a screen can pass whatever pills it carries.
class PoolHeaderPill {
  const PoolHeaderPill({required this.rect, required this.child});

  final Rect rect;
  final Widget child;
}

/// Muse's header plate as one picture: the wood, her crest and the title are
/// all baked into it, cut from her own composite. Each screen
/// passes the band cut from its own composite plus the pills it carries, so
/// the plate is a picture per screen and the behaviour is shared.
class PoolHeaderBand extends StatelessWidget {
  const PoolHeaderBand({
    super.key,
    required this.band,
    this.pills = const <PoolHeaderPill>[],
  });

  /// The band's size in reference units, as cut from her composite
  /// ((180,30)-(1540,170) of the 1600x720 screen).
  static const double referenceWidth = 1360;
  static const double referenceHeight = 140;

  /// Where her coin pill sits inside the band, in reference units.
  static const Rect coinPillRect = Rect.fromLTWH(592, 58, 174, 54);

  /// The band image under assets/muse/rewards/, without the .png.
  final String band;
  final List<PoolHeaderPill> pills;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: referenceWidth,
      height: referenceHeight,
      // The crest overhangs the plate at both ends, exactly as it does on the
      // hub, so the band must not clip it at its own bounds.
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned.fill(
            child: Image.asset(
              'assets/muse/rewards/$band.png',
              fit: BoxFit.fill,
            ),
          ),
          // Her filigree is cut into this plate at the band's own height, and
          // the pack's crest is drawn on it at the hub's own numbers: 35 ref
          // px in from the plate's corner, 5 above it, 124x127. Same ornament
          // on both headers. The cut starts 20 ref px above her plate (the
          // band is (180,30)-(1540,170) of the 1600x720 composite), so the
          // crest's own top is 20 - 5 = 15 inside this box; drawn at -5 it sat
          // a plate above its place and the band's edge cut its ring.
          Positioned(
            left: 35,
            top: 15,
            width: 124,
            height: 127,
            child: Image.asset(
              'assets/muse/pack/logo_circle.png',
              fit: BoxFit.fill,
              filterQuality: FilterQuality.high,
            ),
          ),
          for (final PoolHeaderPill p in pills)
            Positioned(
              left: p.rect.left,
              top: p.rect.top,
              width: p.rect.width,
              height: p.rect.height,
              child: p.child,
            ),
        ],
      ),
    );
  }
}

/// Her coin pill with the baked number patched out of the plate, carrying the
/// live balance in the same slot.
class PoolCoinPill extends StatelessWidget {
  const PoolCoinPill({super.key, required this.coins, this.face});

  final int coins;

  /// The face the number is set in. Her digits are a serif; the app ships
  /// Cinzel and ClubhouseSerif, so the caller picks which one reads closest.
  final String? face;

  static String format(int value) {
    final String digits = value.abs().toString();
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
      out.write(digits[i]);
    }
    return value < 0 ? '-$out' : out.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        // Muse's empty coin pill from the real pack, with the coin glyph and
        // the live count drawn into it where her composite has them.
        Image.asset(
          'assets/muse/pack/tile_coins.png',
          fit: BoxFit.fill,
          filterQuality: FilterQuality.high,
        ),
        Positioned(
          left: 10,
          top: 15,
          width: 24,
          height: 24,
          child: Image.asset(
            'assets/hub/pill_coins.png',
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
          ),
        ),
        // Her digits sit in the right part of the pill, after the coin.
        Padding(
          padding: const EdgeInsets.only(left: 76, right: 16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                format(coins),
                maxLines: 1,
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  fontFamily: face ?? 'ClubhouseSerif',
                  fontSize: 26,
                  height: 1.0,
                  color: const Color(0xFFEFE3FF),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
