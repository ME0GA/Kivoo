import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import 'pool_cues.dart';
import 'pool_clubhouse_theme.dart';

/// Art for the cue collection: the generated cue sprites, the rarity
/// frame around each card, and the illustrated collection card.
///
/// Nothing here owns state or touches the wallet, the ownership store
/// or the economy service: the screen passes in what it already knows
/// and gets widgets back.

/// Width of [text] laid out on one line in [style]. Used to decide how
/// much of the card's footer the stat readings may take.
double _textWidth(String text, TextStyle style) {
  final TextPainter painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final double width = painter.width;
  painter.dispose();
  return width;
}

/// Rarity look: rim colour, glow, label and the tint used on the card
/// floor.
class PoolRarityStyle {
  const PoolRarityStyle({
    required this.rim,
    required this.rimDark,
    required this.glow,
    required this.label,
    required this.tint,
  });

  final Color rim;
  final Color rimDark;
  final Color glow;
  final String label;
  final Color tint;

  static PoolRarityStyle of(PoolCueRarity rarity) {
    switch (rarity) {
      case PoolCueRarity.rare:
        return const PoolRarityStyle(
          rim: Color(0xFF63B8E8),
          rimDark: Color(0xFF1B4A66),
          glow: Color(0x3363B8E8),
          label: 'RARE',
          tint: Color(0xFF2E7EA8),
        );
      case PoolCueRarity.epic:
        return const PoolRarityStyle(
          rim: Color(0xFFA175FF),
          rimDark: Color(0xFF3A2470),
          glow: Color(0x44A175FF),
          label: 'EPIC',
          tint: Color(0xFF6B45C8),
        );
      case PoolCueRarity.legendary:
        return const PoolRarityStyle(
          rim: Color(0xFFFACC15),
          rimDark: Color(0xFF6B4E05),
          glow: Color(0x55FACC15),
          label: 'LEGENDARY',
          tint: Color(0xFFC89A12),
        );
    }
  }
}

/// The generated sprite for [cue], drawn diagonally and cropped by its
/// parent so the butt end reads at card size.
class PoolCueSprite extends StatelessWidget {
  const PoolCueSprite({
    super.key,
    required this.cue,
    this.angle = -0.20,
    this.scale = 1.55,
    this.opacity = 1.0,
    this.alignment = Alignment.center,
  });

  final PoolCue cue;
  final double angle;
  final double scale;
  final double opacity;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth * scale;
        final h = w * 120 / 640;
        return ClipRect(
          child: OverflowBox(
            alignment: alignment,
            minWidth: w,
            maxWidth: w,
            minHeight: h,
            maxHeight: h,
            child: Transform.rotate(
              angle: angle,
              child: Opacity(
                opacity: opacity,
                child: Image.asset(
                  'assets/pool/cue_${cue.id}.png',
                  width: w,
                  height: h,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (context, error, stack) => Container(
                    width: w,
                    height: h * 0.35,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: <Color>[cue.shaftBottom, cue.shaftTop],
                      ),
                      borderRadius: BorderRadius.circular(h * 0.2),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Card chrome: a rarity floor, a lit rim, a corner gem and, when the
/// cue is equipped, a gold halo. Drawn rather than shipped as art so it
/// stays crisp at any card size.
class PoolCueCardPainter extends CustomPainter {
  PoolCueCardPainter({
    required this.rarity,
    required this.tint,
    required this.owned,
    required this.equipped,
    required this.dark,
  });

  final PoolCueRarity rarity;
  final Color tint;
  final bool owned;
  final bool equipped;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final style = PoolRarityStyle.of(rarity);
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(size.height * 0.10));

    // floor
    final floor = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          Color.alphaBlend(
            tint.withValues(alpha: owned ? 0.10 : 0.05),
            Clubhouse.felt,
          ),
          Clubhouse.feltDeep,
        ],
      ).createShader(rect);
    canvas.drawRRect(rrect, floor);


    if (equipped) {
      final halo = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.height * 0.055
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, size.height * 0.035)
        ..color = KivooTheme.goldCoin.withValues(alpha: 0.55);
      canvas.drawRRect(rrect.deflate(size.height * 0.02), halo);
    }

    // rim
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.2, size.height * 0.016)
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          equipped
              ? KivooTheme.goldCoin
              : rarity == PoolCueRarity.legendary
                  ? Clubhouse.gold
                  : rarity == PoolCueRarity.epic
                      ? Clubhouse.copper
                      : const Color(0xFF6B4A2A),
          rarity == PoolCueRarity.legendary
              ? const Color(0xFF8A6A18)
              : const Color(0xFF4A2F16),
        ],
      ).createShader(rect);
    canvas.drawRRect(rrect, rim);

    // inner hairline
    final inner = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white.withValues(alpha: owned ? 0.14 : 0.06);
    canvas.drawRRect(rrect.deflate(size.height * 0.045), inner);

    // corner gem
    final gem = Path()
      ..moveTo(size.width - size.height * 0.20, size.height * 0.045)
      ..lineTo(size.width - size.height * 0.075, size.height * 0.135)
      ..lineTo(size.width - size.height * 0.20, size.height * 0.225)
      ..lineTo(size.width - size.height * 0.325, size.height * 0.135)
      ..close();
    canvas.drawPath(gem, Paint()..color = (equipped ? KivooTheme.goldCoin : style.rim).withValues(alpha: 0.92));
    canvas.drawPath(
      gem,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(covariant PoolCueCardPainter old) =>
      old.rarity != rarity ||
      old.tint != tint ||
      old.owned != owned ||
      old.equipped != equipped ||
      old.dark != dark;
}

/// One cue, as a card: art, rarity, level, the four stats, the price in
/// coins and the action the player can take.
class PoolCueCard extends StatelessWidget {
  const PoolCueCard({
    super.key,
    required this.cue,
    required this.name,
    required this.dark,
    required this.owned,
    required this.equipped,
    required this.level,
    required this.maxed,
    required this.force,
    required this.aim,
    required this.spin,
    required this.time,
    required this.pieces,
    required this.needPieces,
    required this.charges,
    required this.maxCharges,
    required this.actionLabel,
    required this.priceLabel,
    required this.priceIsCash,
    required this.onTap,
    this.onUpgrade,
    this.onRefill,
    this.rarityLabel = '',
    this.levelLabel = 'Lv',
  });

  final PoolCue cue;
  final String name;
  final bool dark;
  final bool owned;
  final bool equipped;
  final int level;
  final bool maxed;
  final int force;
  final int aim;
  final int spin;
  final int time;
  final int pieces;
  final int needPieces;
  final int charges;
  final int maxCharges;
  final String actionLabel;
  final String priceLabel;
  final bool priceIsCash;
  final VoidCallback onTap;
  final VoidCallback? onUpgrade;
  final VoidCallback? onRefill;
  final String rarityLabel;
  final String levelLabel;

  @override
  Widget build(BuildContext context) {
    final style = PoolRarityStyle.of(cue.rarity);
    final ink = KivooTheme.ink(dark);
    return LayoutBuilder(
      builder: (context, c) {
        // Everything inside the card is sized off the card's own width,
        // so the same widget holds at 390 and at 800 high.
        final u = c.maxWidth / 200.0;
        // Which stat readings fit is measured, not taken from a
        // breakpoint: the readings scale with the card, but the price
        // and the action label do not, so it is a long price or a long
        // label that squeezes them. Readings are only ever dropped for
        // want of room, never unlabelled - a number with no letter
        // beside it says nothing - and they are dropped one at a time
        // from the least telling end so neighbouring cards still agree.
        // Measured in the app's own font: a measurement taken in the
        // platform default is wider than Cairo and dropped readings
        // that fit perfectly well on screen.
        final TextStyle statValueStyle = TextStyle(
          fontFamily: KivooTheme.fontFamily,
          fontSize: u * 8.2,
          fontWeight: FontWeight.w900,
          height: 1.0,
        );
        final TextStyle statLabelStyle = TextStyle(
          fontFamily: KivooTheme.fontFamily,
          fontSize: u * 6.6,
          fontWeight: FontWeight.w900,
          height: 1.0,
        );
        final TextStyle buttonTextStyle = TextStyle(
          fontFamily: KivooTheme.fontFamily,
          fontSize: u * 8.4,
          fontWeight: FontWeight.w900,
          height: 1.0,
        );
        double statWidth(String label, int value) =>
            _textWidth(label, statLabelStyle) +
            u * 1.2 +
            _textWidth('$value', statValueStyle) +
            u * 4.2;
        final double twoStats =
            statWidth('F', force) + statWidth('A', aim);
        final double threeStats = twoStats + statWidth('S', spin);
        final double fourStats = threeStats + statWidth('T', time);
        double trailing = u * 4;
        if (!owned && priceLabel.isNotEmpty) {
          trailing += u * 6.8 +
              u * 2 +
              _textWidth(priceLabel, buttonTextStyle) +
              _textWidth('\u{1F4B0}',
                  TextStyle(fontFamily: KivooTheme.fontFamily, fontSize: u * 7.5));
        } else if (!owned && pieces > 0) {
          trailing += _textWidth(
            '$pieces/$needPieces \u{1F9E9}',
            TextStyle(
              fontFamily: KivooTheme.fontFamily,
              fontSize: u * 8,
              fontWeight: FontWeight.w800,
            ),
          );
        }
        if (owned && onUpgrade != null) {
          trailing += u * 16;
        }
        if (owned && onRefill != null) {
          trailing += u * 16;
        }
        trailing += u * 4.2 * 2 + _textWidth(actionLabel, buttonTextStyle);
        final double statRoom = c.maxWidth - u * 18 - trailing - u * 4;
        // Every card shows the same readings at the same width. Time is
        // the one dropped first when a card is genuinely narrow, so the
        // cards still agree with each other rather than one showing
        // four and the next two.
        final bool showFourStats = fourStats <= statRoom;
        final bool showThreeStats = threeStats <= statRoom;
        return CustomPaint(
          painter: PoolCueCardPainter(
            rarity: cue.rarity,
            tint: cue.accent,
            owned: owned,
            equipped: equipped,
            dark: dark,
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(u * 9, u * 6, u * 9, u * 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // Header: name on top, rarity and level under it,
                // inset from the right so the corner gem never lands on
                // a glyph.
                Padding(
                  padding: EdgeInsets.only(right: u * 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ink,
                          fontSize: u * 11.5,
                          fontWeight: FontWeight.w900,
                          height: 1.05,
                          shadows: const <Shadow>[
                            Shadow(color: Color(0xAA000000), blurRadius: 6),
                          ],
                        ),
                      ),
                      SizedBox(height: u * 1.6),
                      Row(
                        children: <Widget>[
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: u * 3.4,
                              vertical: u * 1.0,
                            ),
                            decoration: BoxDecoration(
                              color: Clubhouse.feltLight,
                              borderRadius: BorderRadius.circular(u * 3),
                              border: Border.all(
                                color: Clubhouse.copper.withValues(alpha: 0.6),
                              ),
                            ),
                            child: Text(
                              rarityLabel.isEmpty ? style.label : rarityLabel,
                              style: TextStyle(
                                color: Clubhouse.copperLight,
                                fontSize: u * 6.4,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.3,
                                height: 1.0,
                              ),
                            ),
                          ),
                          SizedBox(width: u * 3),
                          Text(
                            '$levelLabel $level',
                            style: TextStyle(
                              color: ink.withValues(alpha: 0.85),
                              fontSize: u * 7.6,
                              fontWeight: FontWeight.w800,
                              height: 1.0,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                // The cue itself: the full length, centred in the band
                // the header and footer leave. The footer's button is
                // taller than the readings beside it, so that row starts
                // a few px above the text the eye sees; the cue is
                // nudged down by that much so the air above it matches
                // the air below it.
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(top: u * 6),
                    child: Center(
                      child: PoolCueSprite(
                        cue: cue,
                        scale: 1.0,
                        angle: 0.0,
                        alignment: Alignment.center,
                        opacity: owned ? 1.0 : 0.55,
                      ),
                    ),
                  ),
                ),
                // Footer: stats, price, action.
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              _CueStatPip(label: 'F', value: force, unit: u),
                              _CueStatPip(label: 'A', value: aim, unit: u),
                              if (showThreeStats)
                                _CueStatPip(label: 'S', value: spin, unit: u),
                              if (showFourStats)
                                _CueStatPip(label: 'T', value: time, unit: u),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (!owned && priceLabel.isNotEmpty)
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: u * 3.4,
                          vertical: u * 1.6,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A0E1C).withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(u * 5),
                          border: Border.all(
                            color: KivooTheme.goldCoin.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              priceIsCash ? '💎' : '🪙',
                              style: TextStyle(fontSize: u * 7.5),
                            ),
                            SizedBox(width: u * 2),
                            Text(
                              priceLabel,
                              style: TextStyle(
                                color: KivooTheme.goldCoin,
                                fontSize: u * 8.4,
                                fontWeight: FontWeight.w900,
                                height: 1.0,
                              ),
                            ),
                          ],
                        ),
                      )
                    else if (!owned && pieces > 0)
                      Text(
                        '$pieces/$needPieces 🧩',
                        style: TextStyle(
                          color: ink.withValues(alpha: 0.8),
                          fontSize: u * 8,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    if (owned && onUpgrade != null)
                      _CueMiniButton(
                        icon: Icons.arrow_upward_rounded,
                        unit: u,
                        onTap: onUpgrade!,
                      ),
                    if (owned && onRefill != null)
                      _CueMiniButton(
                        icon: Icons.bolt_rounded,
                        unit: u,
                        onTap: onRefill!,
                      ),
                    SizedBox(width: u * 4),
                    FilledButton(
                      onPressed: onTap,
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.symmetric(
                          horizontal: u * 4.2,
                          vertical: u * 1.8,
                        ),
                        minimumSize: Size(0, u * 17),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor: equipped
                            ? KivooTheme.goldCoin
                            : (owned
                                ? const Color(0xFF1D6FE0)
                                : style.rim.withValues(alpha: 0.92)),
                        foregroundColor: equipped
                            ? const Color(0xFF201600)
                            : Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(u * 5),
                        ),
                      ),
                      // The label carries no fontFamily of its own: it
                      // inherits the app font from the button's default
                      // text style, which is what a plain FilledButton
                      // does. Passing textStyle through styleFrom loses
                      // the family and the label falls back.
                      child: Text(
                        actionLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: u * 8.4,
                          fontWeight: FontWeight.w900,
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
      },
    );
  }
}

class _CueMiniButton extends StatelessWidget {
  const _CueMiniButton({
    required this.icon,
    required this.unit,
    required this.onTap,
  });

  final IconData icon;
  final double unit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(right: unit * 2),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(unit * 6),
        child: Container(
          width: unit * 14,
          height: unit * 14,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(unit * 6),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: Icon(icon, size: unit * 9, color: KivooTheme.goldCoin),
        ),
      ),
    );
  }
}

/// One stat: its letter and its value, coloured by how strong it is.
/// A bar was tried first and at card width it collapsed into a single
/// dot, so the number carries the magnitude instead.
class _CueStatPip extends StatelessWidget {
  const _CueStatPip({
    required this.label,
    required this.value,
    required this.unit,
  });

  final String label;
  final int value;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final tone = value >= 80
        ? KivooTheme.success
        : (value >= 65
            ? KivooTheme.goldCoin
            : Colors.white.withValues(alpha: 0.78));
    return Padding(
      padding: EdgeInsets.only(right: unit * 4.2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.55),
              fontSize: unit * 6.6,
              fontWeight: FontWeight.w900,
              height: 1.0,
            ),
          ),
          SizedBox(width: unit * 1.2),
          Text(
            '$value',
            style: TextStyle(
              color: tone,
              fontSize: unit * 8.2,
              fontWeight: FontWeight.w900,
              height: 1.0,
            ),
          ),
        ],
      ),
    );
  }
}

/// A collection as a card: the family's cues fanned on the left, its
/// name, power, progress and mission on the right, and the cue cards
/// themselves when it is opened.
class PoolCollectionCard extends StatelessWidget {
  const PoolCollectionCard({
    super.key,
    required this.dark,
    required this.name,
    required this.cues,
    required this.ownedCount,
    required this.power,
    required this.missionLabel,
    required this.claimLabel,
    required this.missionDone,
    required this.missionClaimed,
    required this.expanded,
    required this.onToggle,
    required this.onClaimMission,
    required this.cueBuilder,
  });

  final bool dark;
  final String name;
  final List<PoolCue> cues;
  final int ownedCount;
  final int power;
  final String missionLabel;
  final String claimLabel;
  final bool missionDone;
  final bool missionClaimed;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onClaimMission;
  final Widget Function(PoolCue cue) cueBuilder;

  @override
  Widget build(BuildContext context) {
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final complete = cues.isNotEmpty && ownedCount >= cues.length;
    // The collection's own colour lives on its cue art and on one thin bar,
    // never on the tile's field.
    final Color accent = cues.isEmpty ? Clubhouse.goldDim : cues.first.accent;
    return Stack(
      children: <Widget>[
        Positioned(
          left: 0,
          top: 14,
          bottom: 14,
          child: Container(
            width: 2,
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(1),
            ),
          ),
        ),
        Container(
      decoration: BoxDecoration(
        // Design D: a felt field that takes a hint of the collection's own
        // colour, framed in copper, gold when the collection is complete.
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Clubhouse.feltLight,
            Clubhouse.felt,
            Clubhouse.feltDeep,
          ],
          stops: const <double>[0.0, 0.55, 1.0],
        ),
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        border: Border.all(
          color: complete
              ? Clubhouse.gold
              : Clubhouse.copper.withValues(alpha: 0.85),
          width: complete ? 2 : 1,
        ),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x99000000),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          InkWell(
            onTap: onToggle,
            borderRadius: BorderRadius.circular(12),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 132,
                  height: 62,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      for (int i = 0; i < cues.length && i < 3; i++)
                        Positioned(
                          left: i * 10,
                          top: i * 12,
                          right: 0,
                          bottom: 0,
                          child: PoolCueSprite(
                            cue: cues[i],
                            scale: 1.25,
                            angle: -0.10,
                            opacity: i == 0 ? 1.0 : 0.85,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          const Text('⚡', style: TextStyle(fontSize: 12)),
                          const SizedBox(width: 3),
                          Text(
                            '$power',
                            style: const TextStyle(
                              color: KivooTheme.goldCoin,
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: LinearProgressIndicator(
                                value: cues.isEmpty
                                    ? 0
                                    : ownedCount / cues.length,
                                minHeight: 7,
                                backgroundColor:
                                    Colors.white.withValues(alpha: 0.12),
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  KivooTheme.goldCoin,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '$ownedCount/${cues.length}',
                            style: TextStyle(
                              color: ink,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Icon(
                  expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: muted,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  missionLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: missionDone ? KivooTheme.goldCoin : muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (missionDone && !missionClaimed)
                SizedBox(
                  height: 30,
                  child: FilledButton(
                    onPressed: onClaimMission,
                    style: FilledButton.styleFrom(
                      backgroundColor: KivooTheme.goldCoin,
                      foregroundColor: const Color(0xFF201600),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(
                      claimLabel,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              if (missionDone && missionClaimed)
                const Text('✓', style: TextStyle(fontSize: 16)),
            ],
          ),
          if (expanded) ...<Widget>[
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 2.6,
              ),
              itemCount: cues.length,
              itemBuilder: (context, index) => cueBuilder(cues[index]),
            ),
          ],
        ],
      ),
        ),
      ],
    );
  }
}

/// The cue in the bag, shown at the top of the screen with its art so
/// the player never has to hunt for what is equipped.
class PoolEquippedStrip extends StatelessWidget {
  const PoolEquippedStrip({
    super.key,
    required this.cue,
    required this.name,
    required this.level,
    required this.label,
    required this.levelLabel,
  });

  final PoolCue cue;
  final String name;
  final int level;
  final String label;
  final String levelLabel;

  @override
  Widget build(BuildContext context) {
    final style = PoolRarityStyle.of(cue.rarity);
    return Container(
      height: 54,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: <Color>[
            cue.accent.withValues(alpha: 0.30),
            const Color(0xFF0A0E1C),
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: KivooTheme.goldCoin.withValues(alpha: 0.55),
        ),
      ),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 118,
            height: 54,
            child: PoolCueSprite(cue: cue, scale: 1.12, angle: -0.10),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: KivooTheme.goldCoin,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        label.toUpperCase(),
                        style: const TextStyle(
                          color: Color(0xFF201600),
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '$levelLabel $level · ${style.label}',
                      style: TextStyle(
                        color: style.rim,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
        ],
      ),
    );
  }
}
