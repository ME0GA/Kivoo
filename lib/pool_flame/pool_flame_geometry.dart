// Pool (Flame edition) - table geometry and physics numbers.
//
// This is a SEPARATE game from lib/pool/. Nothing here imports or changes
// the working Kivoo pool game; it is the Flame + flame_forge2d version Mega
// asked for, on its own branch.
//
// The proportions are the tested Kivoo table's (lib/pool/pool_engine.dart):
// a 100 x 50 playing area, ball radius 1.125, corner pockets 2.2, side
// pockets 2.0, a 1/120 s physics step and the same cloth friction. Keeping
// the same numbers means the Flame table plays with the feel Mega already
// knows instead of a new one.
//
// Coordinates: world (0,0) is the top-left of the 128 x 72 canvas. The
// playing area starts at [feltLeft], [feltTop]; everything that draws or
// simulates goes through [world] so the two can never drift apart.

import 'dart:math' as math;

import 'package:flame/components.dart' show Vector2;

/// One pocket: centre and capture radius, in felt coordinates.
class PoolFlamePocket {
  const PoolFlamePocket(this.x, this.y, this.radius);

  final double x;
  final double y;
  final double radius;
}

/// The fixed world the Flame game is drawn and simulated in.
class PoolFlameGeometry {
  const PoolFlameGeometry._();

  // ---- canvas -------------------------------------------------------------
  static const double canvasWidth = 136;
  static const double canvasHeight = 72;

  // ---- playing area -------------------------------------------------------
  static const double feltLeft = 18;
  static const double feltTop = 5;
  static const double feltWidth = 100;
  static const double feltHeight = 50;
  static const double feltRight = feltLeft + feltWidth;
  static const double feltBottom = feltTop + feltHeight;

  // ---- wooden frame around the felt --------------------------------------
  static const double railWidth = 4;
  static const double tableLeft = feltLeft - railWidth;
  static const double tableTop = feltTop - railWidth;
  static const double tableWidth = feltWidth + railWidth * 2;
  static const double tableHeight = feltHeight + railWidth * 2;

  // ---- balls --------------------------------------------------------------
  static const double ballRadius = 1.125;
  static const double ballDiameter = ballRadius * 2;
  static const double pocketRadiusCorner = 2.2;
  static const double pocketRadiusSide = 2.0;

  // ---- physics ------------------------------------------------------------
  /// Fixed simulation step. The world always steps in this size, so a shot
  /// is identical on a 60 Hz laptop and a 120 Hz phone.
  static const double timeStep = 1 / 120;

  /// Cue ball speed at full power, in world units per second.
  static const double maxCueSpeed = 70;

  /// Below this speed a ball is treated as stopped.
  static const double stopSpeed = 0.05;

  /// Cloth: a constant deceleration plus a little drag, so a hard shot rolls
  /// longer than a soft one instead of stopping in a fixed distance.
  static const double clothFriction = 1.6;
  static const double clothDrag = 0.3;

  /// Cushions are deader than the balls: Box2D mixes restitution by max, so
  /// the contact handler rewrites the outgoing normal speed to this value.
  static const double cushionRestitution = 0.72;
  static const double ballRestitution = 0.96;

  /// A shot that has not settled after this long is called settled.
  static const double maxShotSeconds = 15;

  // ---- spots --------------------------------------------------------------
  static const double headStringX = 25;
  static const double footSpotX = 75;

  // ---- HUD ----------------------------------------------------------------
  /// The bottom strip of the canvas, under the table, holds the score strip.
  static const double hudTop = 59.5;

  /// The vertical power meter, in the column right of the table.
  static const double powerMeterLeft = 123.0;
  static const double powerMeterTop = 6.0;
  static const double powerMeterWidth = 4.4;
  static const double powerMeterHeight = 48.0;

  /// The six pockets, in felt coordinates.
  static const List<PoolFlamePocket> pockets = <PoolFlamePocket>[
    PoolFlamePocket(0, 0, pocketRadiusCorner),
    PoolFlamePocket(feltWidth / 2, 0, pocketRadiusSide),
    PoolFlamePocket(feltWidth, 0, pocketRadiusCorner),
    PoolFlamePocket(0, feltHeight, pocketRadiusCorner),
    PoolFlamePocket(feltWidth / 2, feltHeight, pocketRadiusSide),
    PoolFlamePocket(feltWidth, feltHeight, pocketRadiusCorner),
  ];

  /// Felt coordinates to world coordinates.
  static Vector2 world(double x, double y) =>
      Vector2(feltLeft + x, feltTop + y);

  /// Centre of pocket [index] in world coordinates.
  static Vector2 worldOfPocket(int index) {
    final pocket = pockets[index];
    return world(pocket.x, pocket.y);
  }
}

/// One ball of the opening rack, in felt coordinates.
class PoolFlameRackedBall {
  const PoolFlameRackedBall(this.number, this.x, this.y);

  final int number;
  final double x;
  final double y;
}

/// The rack, apex first. The 8 is in the middle of the third row and the
/// back-row corners are one solid and one stripe, as the rules require.
const List<List<int>> poolFlameRackRows = <List<int>>[
  <int>[1],
  <int>[9, 2],
  <int>[3, 8, 10],
  <int>[11, 4, 12, 5],
  <int>[6, 13, 7, 14, 15],
];

/// The opening rack, in felt coordinates.
List<PoolFlameRackedBall> poolFlameRackedBalls() {
  final balls = <PoolFlameRackedBall>[];
  final rowGap = math.sqrt(3) * PoolFlameGeometry.ballRadius;
  final columnGap = PoolFlameGeometry.ballDiameter;
  for (var row = 0; row < poolFlameRackRows.length; row++) {
    final numbers = poolFlameRackRows[row];
    final x = PoolFlameGeometry.footSpotX + rowGap * row;
    for (var i = 0; i < numbers.length; i++) {
      final y =
          PoolFlameGeometry.feltHeight / 2 +
          (i - (numbers.length - 1) / 2) * columnGap;
      balls.add(PoolFlameRackedBall(numbers[i], x, y));
    }
  }
  return balls;
}

/// 'solids' for 1-7, 'stripes' for 9-15, 'eight' for the 8, 'cue' for the
/// cue ball, null for anything else.
String? poolFlameGroupOf(int number) {
  if (number == 0) return 'cue';
  if (number == 8) return 'eight';
  if (number >= 1 && number <= 7) return 'solids';
  if (number >= 9 && number <= 15) return 'stripes';
  return null;
}
