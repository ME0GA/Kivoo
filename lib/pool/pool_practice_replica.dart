import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The practice screen drawn as a replica of the approved reference frame.
///
/// Everything here is authored in one design space: the mockup's own
/// 844 x 390 pixels. [PoolPracticeReplica] scales that whole space to
/// whatever box it is given, so a still taken at 844 x 390 is the
/// mockup pixel for pixel, and the same screen holds together on a
/// phone.
///
/// The static chrome (hall backdrop, menu button, chat bubble, star,
/// trophy plate, the opponent's card and rack, the notification bubble,
/// the like button, the cue-ball disc, the cue button, both side panels
/// and the small slider above the aim column) is the mockup's own art,
/// shipped as `assets/pool/replica_chrome.png` with the table area and
/// the live data slots blanked out of it. The slots that carry real
/// Kivoo data - the player's name, level, avatar and remaining balls,
/// the power level and the centre status line - are drawn here, on top,
/// at the mockup's own coordinates.
///
/// Colours: the table's own felt and rail colours do NOT live here. The
/// parent is choosing the table treatment, so this file never paints the
/// cloth; see `PoolTableArt` for those values.
const Size kReplicaSize = Size(844, 390);

/// Where the table sits in the mockup, and therefore where the live
/// table is placed. The table's outer frame, rails and pockets are
/// inside this box.
const Rect kReplicaTableRect = Rect.fromLTWH(140, 66, 565, 314);

/// The player's name plate, the number on the trophy plate, the avatar
/// well inside the green frame, and the row of remaining balls.
const Rect kReplicaNameRect = Rect.fromLTWH(247, 20, 94, 19);
const Rect kReplicaLevelRect = Rect.fromLTWH(405, 41, 38, 19);
const Rect kReplicaAvatarRect = Rect.fromLTWH(346, 11, 38, 42);
const double kReplicaBallRunY = 46;
const double kReplicaBallRunStartX = 168;
const double kReplicaBallStep = 22;
const double kReplicaBallRadius = 10;

/// The gold power column in the left panel and the centre status line.
const Rect kReplicaPowerRect = Rect.fromLTWH(70, 126, 11, 188);
const Offset kReplicaStatusCenter = Offset(423, 151);

/// The menu button's touch area, straight off the mockup.
const Rect kReplicaMenuRect = Rect.fromLTWH(54, 3, 38, 49);

/// Fits the painted table onto the mockup's cloth rect.
///
/// Solved from two measured pairs: the painter puts the cloth at
/// x163.3-681.6 y93.4-352.6 in this design space, the mockup has it at
/// x164-673 y98-363. Scale 0.982 x, 1.022 y, then translate; the
/// numbers below are the translate plus scale in the table box's own
/// coordinates.
final Matrix4 _kReplicaTableFit = Matrix4.identity()
  ..translate(1.12, 3.99)
  ..scale(0.98205, 1.02238);

/// Colours used by the live slots. The chrome art carries its own.
const Color kReplicaNameText = Color(0xFFFFFFFF);
const Color kReplicaLevelText = Color(0xFFF3D27A);
const Color kReplicaPowerGold = Color(0xFFE8A33D);

class PoolPracticeReplica extends StatelessWidget {
  const PoolPracticeReplica({
    super.key,
    required this.table,
    required this.playerName,
    required this.level,
    required this.remainingBalls,
    required this.statusText,
    required this.power,
    this.onMenu,
    this.onStatusTap,
  });

  /// The live table, sized by the caller to [kReplicaTableRect].
  final Widget table;
  final String playerName;
  final int level;

  /// The player's balls still on the table, in the order the mockup
  /// shows them (lowest number nearest the name plate).
  final List<int> remainingBalls;
  final String statusText;

  /// 0..1, drawn into the gold column on the left.
  final double power;
  final VoidCallback? onMenu;
  final VoidCallback? onStatusTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final scale = math.min(
          box.maxWidth / kReplicaSize.width,
          box.maxHeight / kReplicaSize.height,
        );
        return Center(
          child: Transform.scale(
            scale: scale,
            child: SizedBox(
              width: kReplicaSize.width,
              height: kReplicaSize.height,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: Image.asset(
                      'assets/pool/replica_chrome.png',
                      width: kReplicaSize.width,
                      height: kReplicaSize.height,
                      fit: BoxFit.fill,
                      filterQuality: FilterQuality.medium,
                    ),
                  ),
                  // The mockup's felt is not the painter's own aspect:
                  // the mockup puts the cloth at x164-673 y98-363 while
                  // the painter, drawing a 100 x 50 field in a 109 x 59
                  // box, lands it at x163-682 y93-353. The painter is
                  // shared with the match screens, so the difference is
                  // taken here as a 2% affine fit rather than a change
                  // to the table itself. Transform inverts hit tests, so
                  // the aim and pull-back gestures stay in table units.
                  Positioned.fromRect(
                    rect: kReplicaTableRect,
                    child: Transform(
                      transform: _kReplicaTableFit,
                      child: table,
                    ),
                  ),
                  _namePlate(),
                  _levelNumber(),
                  _avatar(),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _ReplicaBallRunPainter(remainingBalls),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _ReplicaPowerPainter(power),
                      ),
                    ),
                  ),
                  _statusLine(),
                  if (onMenu != null)
                    Positioned.fromRect(
                      rect: kReplicaMenuRect,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onMenu,
                        child: const SizedBox.expand(),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _namePlate() {
    return Positioned.fromRect(
      rect: kReplicaNameRect,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF0D1524).withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.10),
            width: 1,
          ),
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                playerName.toUpperCase(),
                maxLines: 1,
                style: const TextStyle(
                  color: kReplicaNameText,
                  fontWeight: FontWeight.w900,
                  fontSize: 15,
                  letterSpacing: 0.6,
                  height: 1.0,
                  shadows: [
                    Shadow(
                      color: Color(0xCC000000),
                      blurRadius: 2,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _levelNumber() {
    return Positioned.fromRect(
      rect: kReplicaLevelRect,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '$level',
            maxLines: 1,
            style: const TextStyle(
              color: kReplicaLevelText,
              fontWeight: FontWeight.w900,
              fontSize: 15,
              height: 1.0,
              shadows: [
                Shadow(color: Color(0xCC000000), blurRadius: 2, offset: Offset(0, 1)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The reference's avatar well holds a portrait. There is no portrait
  /// on a guest account, so the well shows the reference's own reading
  /// of "a person": a silhouette, not the account's initial on a
  /// coloured plate.
  Widget _avatar() {
    return Positioned.fromRect(
      rect: kReplicaAvatarRect,
      child: const CustomPaint(painter: _ReplicaAvatarPlaceholderPainter()),
    );
  }

  Widget _statusLine() {
    final style = TextStyle(
      fontWeight: FontWeight.w900,
      fontStyle: FontStyle.italic,
      fontSize: 27,
      height: 1.0,
      letterSpacing: 0.4,
      color: Colors.white,
      shadows: const [
        Shadow(color: Color(0xFF2A1B05), blurRadius: 6, offset: Offset(0, 2)),
      ],
    );
    final child = Stack(
      alignment: Alignment.center,
      children: [
        // The reference's status line is a heavy cream face with a dark
        // keyline; the stroke pass is what gives it that edge.
        Text(
          statusText,
          textAlign: TextAlign.center,
          style: style.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 5
              ..color = const Color(0xE60B0B12),
          ),
        ),
        Text(statusText, textAlign: TextAlign.center, style: style),
      ],
    );
    return Positioned(
      left: kReplicaStatusCenter.dx - 250,
      width: 500,
      top: kReplicaStatusCenter.dy - 30,
      height: 60,
      child: Center(
        child: onStatusTap == null
            ? child
            : GestureDetector(onTap: onStatusTap, child: child),
      ),
    );
  }
}

/// The avatar well: the reference's portrait slot, as a silhouette.
class _ReplicaAvatarPlaceholderPainter extends CustomPainter {
  const _ReplicaAvatarPlaceholderPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2A3442), Color(0xFF141B25)],
        ).createShader(Offset.zero & size),
    );
    const ink = Color(0x8C9AA6B4);
    // Head.
    canvas.drawCircle(
      Offset(w * 0.5, h * 0.38),
      w * 0.19,
      Paint()..color = ink,
    );
    // Shoulders: a wide rounded mass rising from the bottom edge.
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTWH(w * 0.14, h * 0.62, w * 0.72, h * 0.55),
        topLeft: Radius.circular(w * 0.36),
        topRight: Radius.circular(w * 0.36),
      ),
      Paint()..color = ink,
    );
  }

  @override
  bool shouldRepaint(_ReplicaAvatarPlaceholderPainter old) => false;
}

/// The player's remaining balls, in the mockup's row under the name.
class _ReplicaBallRunPainter extends CustomPainter {
  _ReplicaBallRunPainter(this.balls);

  final List<int> balls;

  static const Map<int, Color> _solid = {
    1: Color(0xFFF2C230),
    2: Color(0xFF2C5FD6),
    3: Color(0xFFD22B2B),
    4: Color(0xFF7B2FBE),
    5: Color(0xFFE07A28),
    6: Color(0xFF2FA24A),
    7: Color(0xFF8A2B2B),
    8: Color(0xFF15171C),
  };

  @override
  void paint(Canvas canvas, Size size) {
    // The row has seven slots: the player's lowest six balls and the 8.
    for (var i = 0; i < balls.length && i < 7; i++) {
      final n = balls[i];
      final c = Offset(
        kReplicaBallRunStartX + i * kReplicaBallStep,
        kReplicaBallRunY,
      );
      const r = kReplicaBallRadius;
      // Rim, then the ball, then the number patch: the mockup's row is
      // a set of small glossy balls with a dark ring around each.
      canvas.drawCircle(
        c,
        r,
        Paint()..color = const Color(0xFF0B0F18).withValues(alpha: 0.9),
      );
      canvas.drawCircle(
        c,
        r - 1.4,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.35, -0.45),
            radius: 0.95,
            colors: [
              Color.lerp(_solid[n] ?? const Color(0xFF6B7280), Colors.white, 0.55)!,
              _solid[n] ?? const Color(0xFF6B7280),
              Color.lerp(_solid[n] ?? const Color(0xFF6B7280), Colors.black, 0.45)!,
            ],
            stops: const [0.0, 0.55, 1.0],
          ).createShader(Rect.fromCircle(center: c, radius: r - 1.4)),
      );
      if (n == 8) {
        canvas.drawCircle(
          c,
          r - 1.4,
          Paint()..color = const Color(0xFF0E1014),
        );
      }
      // Number patch.
      canvas.drawCircle(c, r * 0.52, Paint()..color = const Color(0xFFF7F4EC));
      final tp = TextPainter(
        text: TextSpan(
          text: '$n',
          style: TextStyle(
            color: const Color(0xFF14161A),
            fontSize: r * 0.72,
            fontWeight: FontWeight.w900,
            height: 1.0,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_ReplicaBallRunPainter old) => old.balls != balls;
}

/// The gold column in the left panel, filling with power.
class _ReplicaPowerPainter extends CustomPainter {
  _ReplicaPowerPainter(this.power);

  final double power;

  @override
  void paint(Canvas canvas, Size size) {
    final p = power.clamp(0.0, 1.0);
    if (p <= 0.001) return;
    final track = kReplicaPowerRect;
    final h = track.height * p;
    final rect = Rect.fromLTWH(track.left, track.bottom - h, track.width, h);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(5)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFD98A), kReplicaPowerGold, Color(0xFF9A5A12)],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_ReplicaPowerPainter old) => old.power != power;
}
