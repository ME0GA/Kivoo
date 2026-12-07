import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import 'pool_cues.dart';

/// Art for the cue collection: the generated cue sprites, the rarity
/// frame around each card, and the illustrated collection card.
///
/// Nothing here owns state or touches the wallet, the ownership store
/// or the economy service: the screen passes in what it already knows
/// and gets widgets back.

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
          Color.alphaBlend(tint.withValues(alpha: owned ? 0.30 : 0.16), const Color(0xFF0C1024)),
          const Color(0xFF070A16),
        ],
      ).createShader(rect);
    canvas.drawRRect(rrect, floor);

    // rarity wash from the corner
    final wash = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.75, -0.85),
        radius: 1.15,
        colors: <Color>[style.glow, style.glow.withValues(alpha: 0)],
      ).createShader(rect);
    canvas.drawRRect(rrect, wash);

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
          equipped ? KivooTheme.goldCoin : style.rim,
          style.rimDark,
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
        final h = c.maxHeight;
        return CustomPaint(
          painter: PoolCueCardPainter(
            rarity: cue.rarity,
            tint: cue.accent,
            owned: owned,
            equipped: equipped,
            dark: dark,
          ),
          child: Stack(
            children: <Widget>[
              // The cue, drawn across the card and cropped by it.
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(h * 0.10),
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: u * 4,
                      right: u * 4,
                      top: h * 0.22,
                      bottom: h * 0.24,
                    ),
                    child: PoolCueSprite(
                      cue: cue,
                      scale: 1.75,
                      // Flat, butt at the left edge: the card crops the
                      // shaft off at its right side, which keeps the
                      // medallion and the cap at full size.
                      angle: 0.0,
                      alignment: Alignment.centerLeft,
                      opacity: owned ? 1.0 : 0.55,
                    ),
                  ),
                ),
              ),
              // Header: name, rarity, level.
              Positioned(
                left: u * 10,
                right: u * 34,
                top: u * 7,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ink,
                        fontSize: u * 12.5,
                        fontWeight: FontWeight.w900,
                        height: 1.05,
                        shadows: const <Shadow>[
                          Shadow(color: Color(0xAA000000), blurRadius: 6),
                        ],
                      ),
                    ),
                    SizedBox(height: u * 2),
                    Row(
                      children: <Widget>[
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: u * 4,
                            vertical: u * 1.2,
                          ),
                          decoration: BoxDecoration(
                            color: style.rim.withValues(alpha: 0.20),
                            borderRadius: BorderRadius.circular(u * 3),
                            border: Border.all(
                              color: style.rim.withValues(alpha: 0.75),
                            ),
                          ),
                          child: Text(
                            rarityLabel.isEmpty ? style.label : rarityLabel,
                            style: TextStyle(
                              color: style.rim,
                              fontSize: u * 7,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                        SizedBox(width: u * 4),
                        Text(
                          '$levelLabel $level',
                          style: TextStyle(
                            color: ink.withValues(alpha: 0.85),
                            fontSize: u * 8,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (owned && charges < maxCharges) ...<Widget>[
                          SizedBox(width: u * 4),
                          Text(
                            '⚡$charges/$maxCharges',
                            style: TextStyle(
                              color: KivooTheme.goldCoin,
                              fontSize: u * 8,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              // Stats down the right edge, out of the art's way.
              Positioned(
                right: u * 6,
                top: h * 0.40,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: u * 4,
                    vertical: u * 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF05070F).withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(u * 5),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: <Widget>[
                      _CueStatBar(label: 'F', value: force, unit: u),
                      _CueStatBar(label: 'A', value: aim, unit: u),
                      _CueStatBar(label: 'S', value: spin, unit: u),
                      _CueStatBar(label: 'T', value: time, unit: u),
                    ],
                  ),
                ),
              ),
              // Footer: price on the left, the action on the right.
              Positioned(
                left: u * 10,
                right: u * 10,
                bottom: u * 8,
                child: Row(
                  children: <Widget>[
                    if (!owned && priceLabel.isNotEmpty)
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: u * 6,
                          vertical: u * 2.4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A0E1C).withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(u * 6),
                          border: Border.all(
                            color: KivooTheme.goldCoin.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              priceIsCash ? '💎' : '🪙',
                              style: TextStyle(fontSize: u * 8),
                            ),
                            SizedBox(width: u * 2),
                            Text(
                              priceLabel,
                              style: TextStyle(
                                color: KivooTheme.goldCoin,
                                fontSize: u * 9,
                                fontWeight: FontWeight.w900,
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
                          fontSize: u * 8.5,
                          fontWeight: FontWeight.w800,
                        ),
                      )
                    else
                      SizedBox(width: u * 1),
                    const Spacer(),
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
                    SizedBox(
                      height: u * 20,
                      child: FilledButton(
                        onPressed: onTap,
                        style: FilledButton.styleFrom(
                          padding: EdgeInsets.symmetric(horizontal: u * 8),
                          backgroundColor: equipped
                              ? KivooTheme.goldCoin
                              : (owned
                                  ? const Color(0xFF1D6FE0)
                                  : style.rim.withValues(alpha: 0.92)),
                          foregroundColor: equipped
                              ? const Color(0xFF201600)
                              : Colors.white,
                          textStyle: TextStyle(
                            fontSize: u * 9,
                            fontWeight: FontWeight.w900,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(u * 6),
                          ),
                        ),
                        child: Text(
                          actionLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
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
      padding: EdgeInsets.only(right: unit * 4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(unit * 6),
        child: Container(
          width: unit * 20,
          height: unit * 20,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(unit * 6),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: Icon(icon, size: unit * 12, color: KivooTheme.goldCoin),
        ),
      ),
    );
  }
}

/// One stat as a letter and eight cells, the way the reference's rows
/// read, but stacked so four fit down a card edge.
class _CueStatBar extends StatelessWidget {
  const _CueStatBar({
    required this.label,
    required this.value,
    required this.unit,
  });

  final String label;
  final int value;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final filled = (value / 100 * 8).round().clamp(0, 8);
    return Padding(
      padding: EdgeInsets.only(bottom: unit * 1.6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.62),
              fontSize: unit * 6.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          SizedBox(width: unit * 2),
          for (int i = 0; i < 8; i++)
            Container(
              width: unit * 2.6,
              height: unit * 4.4,
              margin: EdgeInsets.only(right: unit * 0.8),
              decoration: BoxDecoration(
                color: i < filled
                    ? KivooTheme.success
                    : Colors.white.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(unit * 0.8),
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
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            (cues.isEmpty ? KivooTheme.violet : cues.first.accent)
                .withValues(alpha: 0.26),
            const Color(0xFF0A0E1C),
          ],
        ),
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        border: Border.all(
          color: complete
              ? KivooTheme.goldCoin
              : Colors.white.withValues(alpha: 0.12),
          width: complete ? 2 : 1,
        ),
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
                              maxLines: 1,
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
                      textStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    child: Text(claimLabel),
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
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.85,
              ),
              itemCount: cues.length,
              itemBuilder: (context, index) => cueBuilder(cues[index]),
            ),
          ],
        ],
      ),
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
            width: 132,
            height: 54,
            child: PoolCueSprite(cue: cue, scale: 1.35, angle: -0.12),
          ),
          const SizedBox(width: 4),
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
