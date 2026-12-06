// Pure 8 Ball Pool rules + physics — no Flutter imports, so this file is
// unit-testable on its own. The server (Mega_Server/poolPhysics.js)
// implements the SAME constants and the SAME simulation + legality rules
// authoritatively; the client only renders state, predicts the aim guide,
// and uses these helpers for local display math — never to decide an
// outcome. The two sims are NOT bit-identical (Dart vs JS float math), so
// the server sends a sampled trajectory and the client plays it back.
//
// SHARED CONSTANTS: the table below is copy-pasted into poolPhysics.js.
// Keep the numbers identical in both files when tuning.
//
// Variant implemented (Miniclip 8 Ball Pool style): 2 players, 15 object
// balls (solids 1-7, 8-ball, stripes 9-15) + cue ball. Standard triangle
// rack, apex on the foot spot, 8-ball in the center, one corner solid +
// one corner stripe. Break: balls pocketed on the break do NOT assign
// groups; 8-ball on the break = the breaker wins immediately; scratch on
// the break = foul, ball in hand for the opponent anywhere on the table.
// Open table until a player legally pockets a ball of one group (not on
// the break). Legal shot: cue ball must FIRST contact a ball of your
// group (any ball except the 8 on an open table; the 8 when on the 8),
// and AFTER contact at least one ball must hit a rail or be pocketed.
// Fouls (opponent gets ball in hand): scratch, wrong ball first, no rail
// after contact, no ball contacted, cue ball off the table. A jumped
// object ball stays down (counts as pocketed) AND is a foul. Pocketing
// the 8 early, pocketing the 8 on a foul shot, pocketing the 8 + scratch,
// or the 8 off the table = LOSS. Pocketing the 8 legally while on the 8
// = WIN. Single game per room in v1 (no rematch).

import 'dart:math' as math;

/// Playfield size in table units (2:1). The rail/cushion border is drawn
/// around this rectangle by the screen; physics runs inside it.
const double poolTableWidth = 100.0;
const double poolTableHeight = 50.0;

/// Ball radius in table units.
const double poolBallRadius = 1.125;

/// Pocket capture radius: a ball is pocketed when its center comes within
/// this distance of a pocket center.
const double poolPocketRadiusCorner = 2.2;
const double poolPocketRadiusSide = 2.0;

/// Cushion restitution (velocity kept after a cushion bounce).
const double poolCushionRestitution = 0.72;

/// Ball-ball restitution (equal masses, elastic-ish).
const double poolBallRestitution = 0.96;

/// Rolling friction: linear deceleration in units/s^2 at low speed.
/// [poolDrag] adds a speed-proportional drag (cloth + air resistance),
/// so a hard shot still settles in roughly 4-6s instead of rolling for
/// half a minute: a lone ball at full power stops in ~10s, and a break
/// — where the energy spreads over 15 balls plus cushion losses —
/// settles in ~5s, inside the 15s sim cap.
const double poolFriction = 1.6;

/// Speed-proportional drag coefficient (per second).
const double poolDrag = 0.30;

/// Cue-tip offset at full spin, as a fraction of the ball radius. The
/// strike spin below is derived from this offset with the solid-sphere
/// inertia (I = 2/5 m R^2): a tip offset (a, b) at cue speed V gives
/// angular velocity (5 b V) / (2 R^2) about the lateral axis and
/// (5 a V) / (2 R^2) about the vertical axis. At the maximum offset
/// (0.5 R) the strike spin is 1.25x the rolling spin for that speed, so
/// full follow over-spins (runs on) and full draw under-spins hard
/// (pulls back) — the real mechanism, not a fudge factor.
const double poolSpinMaxOffset = 0.5;

/// Spin kept by the cue ball through one ball-ball collision (the
/// brief contact transfers only a little spin away).
const double poolSpinKeepAfterContact = 0.9;

/// Throw: fraction of the cue ball's spin surface velocity at a
/// ball-ball contact that is thrown onto the other ball (equal and
/// opposite on the cue ball). This is how side spin deflects both balls
/// at contact.
const double poolSpinThrow = 0.12;

/// Cushion spin transfer: fraction of the spin-induced contact-point
/// velocity at a cushion that is turned into rebound tangential
/// velocity. The cue ball's side spin is reduced by the same fraction
/// at the bounce.
const double poolCushionSpin = 0.25;

/// Sidespin decay (per second) from spinning friction against the
/// cloth. Side spin survives a long roll but is gone after a few
/// seconds, so a cushion reached late feels less english.
const double poolSpinDecay = 0.15;

/// Below this speed (units/s) a ball is treated as stopped.
const double poolStopSpeed = 0.05;

/// Fixed simulation timestep.
const double poolTimeStep = 1 / 120;

/// Longest a shot may simulate (seconds). A shot that has not settled by
/// then is frozen where it is.
const double poolMaxSimSeconds = 15.0;

/// Cue-ball speed (units/s) at full power (power = 1).
const double poolMaxCueSpeed = 70.0;

/// Trajectory sampling rate (frames per sim second) and cap. The server
/// sends at most this many frames per shot.
const int poolTrajectoryFps = 30;
const int poolMaxTrajectoryFrames = 450;

/// Head string x (the kitchen is x < this) and foot spot x (rack apex).
const double poolHeadStringX = 25.0;
const double poolFootSpotX = 75.0;

/// One pocket: center + capture radius.
class PoolPocket {
  const PoolPocket(this.x, this.y, this.radius);
  final double x;
  final double y;
  final double radius;
}

/// The six standard pockets: corners + side middles.
const List<PoolPocket> poolPockets = <PoolPocket>[
  PoolPocket(0, 0, poolPocketRadiusCorner),
  PoolPocket(poolTableWidth / 2, 0, poolPocketRadiusSide),
  PoolPocket(poolTableWidth, 0, poolPocketRadiusCorner),
  PoolPocket(0, poolTableHeight, poolPocketRadiusCorner),
  PoolPocket(poolTableWidth / 2, poolTableHeight, poolPocketRadiusSide),
  PoolPocket(poolTableWidth, poolTableHeight, poolPocketRadiusCorner),
];

/// Group of ball [n]: 'solids' (1-7), 'stripes' (9-15), 'eight' (8),
/// 'cue' (0). Null for anything else.
String? poolGroupOfBall(int n) {
  if (n == 0) return 'cue';
  if (n >= 1 && n <= 7) return 'solids';
  if (n == 8) return 'eight';
  if (n >= 9 && n <= 15) return 'stripes';
  return null;
}

/// One ball on the table. [n] is 0 for the cue ball, 1-15 for object
/// balls. [pocketed] balls stay down; [offTable] balls jumped off the
/// table (also stay down, and count as pocketed for group purposes).
/// [wx], [wy], [wz] are the ball's angular velocity (rad/s) about the
/// world axes: [wx]/[wy] are top/back spin (about the horizontal axes),
/// [wz] is side spin (about the vertical axis). Only the cue ball ever
/// carries spin — it is set by the strike and evolves through sliding
/// friction, collisions and cushions.
class PoolBall {
  PoolBall({
    required this.n,
    required this.x,
    required this.y,
    this.vx = 0,
    this.vy = 0,
    this.wx = 0,
    this.wy = 0,
    this.wz = 0,
    this.pocketed = false,
    this.offTable = false,
  });

  final int n;
  double x;
  double y;
  double vx;
  double vy;
  double wx;
  double wy;
  double wz;
  bool pocketed;
  bool offTable;

  bool get onTable => !pocketed && !offTable;
  double get speed => math.sqrt(vx * vx + vy * vy);

  PoolBall clone() => PoolBall(
    n: n,
    x: x,
    y: y,
    vx: vx,
    vy: vy,
    wx: wx,
    wy: wy,
    wz: wz,
    pocketed: pocketed,
    offTable: offTable,
  );

  /// Wire form: [n, x, y, pocketed].
  List<dynamic> toWire() => <dynamic>[n, x, y, pocketed];
}

/// The standard rack. Row k (0-based) has k+1 balls, apex ball 1 on the
/// foot spot, 8-ball in the center (row 2, middle), corners one solid
/// (5) and one stripe (15). The cue ball starts in the kitchen.
List<PoolBall> poolRackedBalls() {
  const rows = <List<int>>[
    <int>[1],
    <int>[9, 2],
    <int>[10, 8, 3],
    <int>[4, 7, 14, 11],
    <int>[5, 6, 13, 12, 15],
  ];
  final balls = <PoolBall>[
    PoolBall(n: 0, x: 20, y: poolTableHeight / 2),
  ];
  final rowDx = poolBallRadius * math.sqrt(3);
  for (var k = 0; k < rows.length; k++) {
    for (var j = 0; j < rows[k].length; j++) {
      balls.add(
        PoolBall(
          n: rows[k][j],
          x: poolFootSpotX + k * rowDx,
          y: poolTableHeight / 2 + (j - k / 2) * 2 * poolBallRadius,
        ),
      );
    }
  }
  balls.sort((a, b) => a.n.compareTo(b.n));
  return balls;
}

/// A Creator Mode challenge layout (audit item 4): the chosen balls in
/// a compact rack-like cluster around the foot spot, in the order
/// given — the first number sits at the apex, so the target ball is
/// usually listed first. The cue ball starts in the kitchen, exactly
/// like the standard rack. Returns balls in ball-number order (cue
/// first), as the simulator expects.
List<PoolBall> poolChallengeBalls(List<int> numbers) {
  final balls = <PoolBall>[
    PoolBall(n: 0, x: 20, y: poolTableHeight / 2),
  ];
  final rowDx = poolBallRadius * math.sqrt(3);
  var placed = 0;
  var row = 0;
  while (placed < numbers.length) {
    final inRow = math.min(row + 1, numbers.length - placed);
    for (var j = 0; j < inRow; j++) {
      balls.add(
        PoolBall(
          n: numbers[placed + j],
          x: poolFootSpotX + row * rowDx,
          y: poolTableHeight / 2 + (j - (inRow - 1) / 2) * 2 * poolBallRadius,
        ),
      );
    }
    placed += inRow;
    row++;
  }
  balls.sort((a, b) => a.n.compareTo(b.n));
  return balls;
}

/// Spin (english) on a shot, each component -1..1. [x] is side spin,
/// [y] is top/back spin (positive = follow, negative = draw).
class PoolSpin {
  const PoolSpin({this.x = 0, this.y = 0});
  final double x;
  final double y;

  PoolSpin get clamped => PoolSpin(
    x: x.clamp(-1.0, 1.0),
    y: y.clamp(-1.0, 1.0),
  );
}

/// The result of simulating one shot.
class PoolSimResult {
  PoolSimResult({
    required this.balls,
    required this.firstContact,
    required this.pocketed,
    required this.jumped,
    required this.railAfterContact,
    required this.simSeconds,
    required this.trajectory,
    this.pocketedPockets = const <int>[],
  });

  /// Final ball states (same order as the input: cue first, then 1-15).
  final List<PoolBall> balls;

  /// Number of the first ball the cue ball contacted, or null when the
  /// cue ball touched nothing.
  final int? firstContact;

  /// Balls pocketed, in the order they dropped.
  final List<int> pocketed;

  /// Pocket index (into [poolPockets]) for each ball in [pocketed],
  /// same order — so call-pocket can check WHERE the 8 (or any ball)
  /// actually dropped.
  final List<int> pocketedPockets;

  /// Object balls that jumped off the table (stay down, count as
  /// pocketed for group purposes).
  final List<int> jumped;

  /// True when any ball hit a rail after the first contact.
  final bool railAfterContact;

  /// Simulated seconds until everything stopped (or the cap).
  final double simSeconds;

  /// Sampled trajectory: one frame per 1/30 sim second (plus the final
  /// frame), each frame a list of [x, y] per ball in ball-number order
  /// (cue first). A pocketed ball freezes at its capture point, which is
  /// inside a pocket radius, so the client hides it there; a jumped ball
  /// freezes at its exit point, outside the playfield.
  final List<List<List<double>>> trajectory;

  bool get cuePocketed =>
      balls.firstWhere((b) => b.n == 0).pocketed;
  bool get cueOffTable =>
      balls.firstWhere((b) => b.n == 0).offTable;
  bool get eightPocketed => pocketed.contains(8);
  bool get eightOffTable => jumped.contains(8);
}

/// Simulates one shot from [start] (ball-number order, cue first).
/// The cue ball is struck along [angle] (radians) with [power] 0..1 and
/// [spin]. Only the cue ball gets an initial velocity; everything else
/// moves through collisions.
///
/// SPIN MODEL (real angular momentum, shared with poolPhysics.js):
/// the strike puts angular velocity on the cue ball from the cue-tip
/// offset ([poolSpinMaxOffset] of the radius at full spin, solid-sphere
/// inertia): top/back spin about the lateral axis, side spin about the
/// vertical axis. Each step the ball's slip velocity at the cloth —
/// u = v + ω × (0, 0, -R) — decides what happens: while slipping,
/// friction opposes u (not v) and its torque spins the ball toward
/// rolling (du/dt = 7/2 a for I = 2/5 m R^2), so follow over-spins the
/// ball forward after contact and draw drags it back; once the slip is
/// gone the ball rolls and the spin locks to the roll. Side spin does
/// not bend the ball on the cloth (it cannot — it adds no slip there),
/// but at a ball-ball contact it throws both balls sideways
/// ([poolSpinThrow]) and at a cushion it turns part of the spin into
/// rebound tangential velocity ([poolCushionSpin]). Side spin decays
/// slowly ([poolSpinDecay]/s) from spinning friction. With no spin the
/// slip equals the velocity, so a spinless shot behaves exactly as
/// before.
PoolSimResult poolSimulate(
  List<PoolBall> start, {
  required double angle,
  required double power,
  PoolSpin spin = const PoolSpin(),
}) {
  final balls = start.map((b) => b.clone()).toList();
  final s = spin.clamped;
  final cue = balls.firstWhere((b) => b.n == 0);
  final speed = power.clamp(0.0, 1.0) * poolMaxCueSpeed;
  cue.vx = math.cos(angle) * speed;
  cue.vy = math.sin(angle) * speed;
  // Strike spin from the cue-tip offset: top/back spin about the
  // lateral axis (-sin, cos), side spin about the vertical axis.
  // (5·offset·V)/(2·R²) per axis for a solid sphere, with the offset
  // capped at poolSpinMaxOffset of the radius.
  final spinTop =
      5 * s.y * poolSpinMaxOffset * speed / (2 * poolBallRadius);
  cue.wx = spinTop * -math.sin(angle);
  cue.wy = spinTop * math.cos(angle);
  cue.wz =
      -5 * s.x * poolSpinMaxOffset * speed / (2 * poolBallRadius);

  int? firstContact;
  var firstContactStep = -1;
  var railAfterContact = false;
  final pocketed = <int>[];
  final pocketedPockets = <int>[];
  final jumped = <int>[];
  final trajectory = <List<List<double>>>[];

  List<List<double>> frame() => balls
      .map((b) => <double>[b.x, b.y])
      .toList();
  trajectory.add(frame());

  final maxSteps = (poolMaxSimSeconds / poolTimeStep).round();
  var step = 0;
  var settled = false;
  while (step < maxSteps && !settled) {
    // 1. Cloth friction + spin, then integrate. For each ball the slip
    // velocity at the cloth contact point is u = v + ω × (0, 0, -R) =
    // (vx - wy·R, vy + wx·R). While slipping, friction opposes u with
    // magnitude poolFriction + poolDrag·|v| (the same magnitude as
    // before, so a spinless shot is unchanged) and its torque
    // (αx = 5·ay/2R, αy = -5·ax/2R for I = 2/5 m R²) spins the ball
    // toward rolling; the slip then shrinks at 7/2 the friction rate,
    // so when |u| would vanish inside this step the ball snaps to its
    // rolling speed (Δv = 2/7 u) and the spin locks to the roll
    // (wx = -vy/R, wy = vx/R). Side spin decays slowly on its own.
    // Never zero the speed mid-slide: a drawing ball reverses through
    // zero instead of stopping.
    for (final b in balls) {
      if (!b.onTable) continue;
      b.wz *= 1 - poolSpinDecay * poolTimeStep;
      var sp = b.speed;
      final ux = b.vx - b.wy * poolBallRadius;
      final uy = b.vy + b.wx * poolBallRadius;
      final slip = math.sqrt(ux * ux + uy * uy);
      if (sp <= 0 && slip <= 0) continue;
      final mag = poolFriction + poolDrag * sp;
      if (slip > 3.5 * mag * poolTimeStep) {
        // Sliding.
        final ax = -mag * ux / slip;
        final ay = -mag * uy / slip;
        b.vx += ax * poolTimeStep;
        b.vy += ay * poolTimeStep;
        b.wx += 5 / (2 * poolBallRadius) * ay * poolTimeStep;
        b.wy += -5 / (2 * poolBallRadius) * ax * poolTimeStep;
      } else {
        // Rolling (or the last bit of slide, finished here).
        b.vx += 2 / 7 * ux;
        b.vy += 2 / 7 * uy;
        sp = b.speed;
        if (sp <= 0) {
          b.vx = 0;
          b.vy = 0;
        } else {
          var sp2 = math.max(0, sp - mag * poolTimeStep);
          if (sp2 < poolStopSpeed) sp2 = 0;
          if (sp2 == 0) {
            b.vx = 0;
            b.vy = 0;
          } else {
            final k = sp2 / b.speed;
            b.vx *= k;
            b.vy *= k;
          }
        }
        b.wx = -b.vy / poolBallRadius;
        b.wy = b.vx / poolBallRadius;
      }
      b.x += b.vx * poolTimeStep;
      b.y += b.vy * poolTimeStep;
    }
    // 2. Pocket capture.
    for (final b in balls) {
      if (!b.onTable) continue;
      for (var pi = 0; pi < poolPockets.length; pi++) {
        final p = poolPockets[pi];
        final dx = b.x - p.x;
        final dy = b.y - p.y;
        if (dx * dx + dy * dy < p.radius * p.radius) {
          b.pocketed = true;
          b.vx = 0;
          b.vy = 0;
          pocketed.add(b.n);
          pocketedPockets.add(pi);
          break;
        }
      }
    }
    // 3. Cushion bounces. Near a pocket mouth the cushion is open (the
    // ball can drop in); otherwise the ball bounces with restitution.
    // A ball that slips out through a mouth without being captured is
    // caught by the off-table check below.
    for (final b in balls) {
      if (!b.onTable) continue;
      var bounced = false;
      bool nearPocketOnVerticalWall(double x) {
        for (final p in poolPockets) {
          if ((p.x - x).abs() < 0.01 && (b.y - p.y).abs() < p.radius) {
            return true;
          }
        }
        return false;
      }

      bool nearPocketOnHorizontalWall(double y) {
        for (final p in poolPockets) {
          if ((p.y - y).abs() < 0.01 && (b.x - p.x).abs() < p.radius) {
            return true;
          }
        }
        return false;
      }

      if (b.x < poolBallRadius) {
        if (!nearPocketOnVerticalWall(0)) {
          b.x = poolBallRadius;
          b.vx = -b.vx * poolCushionRestitution;
          // Side spin turns into rebound tangential velocity: the
          // contact-point slip at the left wall is -wz·R in y.
          if (b.wz != 0) {
            b.vy += poolCushionSpin * b.wz * poolBallRadius;
            b.wz *= 1 - poolCushionSpin;
          }
          bounced = true;
        }
      } else if (b.x > poolTableWidth - poolBallRadius) {
        if (!nearPocketOnVerticalWall(poolTableWidth)) {
          b.x = poolTableWidth - poolBallRadius;
          b.vx = -b.vx * poolCushionRestitution;
          // Right wall: contact-point slip is +wz·R in y.
          if (b.wz != 0) {
            b.vy -= poolCushionSpin * b.wz * poolBallRadius;
            b.wz *= 1 - poolCushionSpin;
          }
          bounced = true;
        }
      }
      if (b.y < poolBallRadius) {
        if (!nearPocketOnHorizontalWall(0)) {
          b.y = poolBallRadius;
          b.vy = -b.vy * poolCushionRestitution;
          // Bottom wall: contact-point slip is +wz·R in x.
          if (b.wz != 0) {
            b.vx -= poolCushionSpin * b.wz * poolBallRadius;
            b.wz *= 1 - poolCushionSpin;
          }
          bounced = true;
        }
      } else if (b.y > poolTableHeight - poolBallRadius) {
        if (!nearPocketOnHorizontalWall(poolTableHeight)) {
          b.y = poolTableHeight - poolBallRadius;
          b.vy = -b.vy * poolCushionRestitution;
          // Top wall: contact-point slip is -wz·R in x.
          if (b.wz != 0) {
            b.vx += poolCushionSpin * b.wz * poolBallRadius;
            b.wz *= 1 - poolCushionSpin;
          }
          bounced = true;
        }
      }
      if (bounced) {
        if (firstContact != null && step > firstContactStep) {
          railAfterContact = true;
        }
      }
    }
    // 4. Off the table (jumped through a pocket mouth or over a rail).
    for (final b in balls) {
      if (!b.onTable) continue;
      if (b.x < -poolBallRadius ||
          b.x > poolTableWidth + poolBallRadius ||
          b.y < -poolBallRadius ||
          b.y > poolTableHeight + poolBallRadius) {
        b.offTable = true;
        b.vx = 0;
        b.vy = 0;
        jumped.add(b.n);
      }
    }
    // 5. Ball-ball collisions (equal masses, restitution).
    for (var i = 0; i < balls.length; i++) {
      final a = balls[i];
      if (!a.onTable) continue;
      for (var j = i + 1; j < balls.length; j++) {
        final c = balls[j];
        if (!c.onTable) continue;
        final dx = c.x - a.x;
        final dy = c.y - a.y;
        final minDist = 2 * poolBallRadius;
        final dist2 = dx * dx + dy * dy;
        if (dist2 >= minDist * minDist || dist2 == 0) continue;
        final dist = math.sqrt(dist2);
        final nx = dx / dist;
        final ny = dy / dist;
        // Separate the overlap so resting balls do not stick.
        final overlap = (minDist - dist) / 2;
        a.x -= nx * overlap;
        a.y -= ny * overlap;
        c.x += nx * overlap;
        c.y += ny * overlap;
        // Impulse along the line of centers when approaching.
        final rvn = (c.vx - a.vx) * nx + (c.vy - a.vy) * ny;
        if (rvn >= 0) continue;
        final impulse = -(1 + poolBallRestitution) * rvn / 2;
        a.vx -= impulse * nx;
        a.vy -= impulse * ny;
        c.vx += impulse * nx;
        c.vy += impulse * ny;
        // The cue ball's spin acts at every ball-ball contact: its
        // surface velocity at the contact point, ω × (R·n) (horizontal
        // part (-wz·R·ny, wz·R·nx), already tangential since
        // (ω × n) · n = 0), throws the other ball sideways and kicks
        // the cue ball the other way, and the contact costs the cue
        // ball some spin.
        final cueBall = a.n == 0 ? a : (c.n == 0 ? c : null);
        if (cueBall != null) {
          final other = cueBall == a ? c : a;
          final cnx = cueBall == a ? nx : -nx;
          final cny = cueBall == a ? ny : -ny;
          final tsx = -cueBall.wz * poolBallRadius * cny;
          final tsy = cueBall.wz * poolBallRadius * cnx;
          other.vx += poolSpinThrow * tsx;
          other.vy += poolSpinThrow * tsy;
          cueBall.vx -= poolSpinThrow * tsx;
          cueBall.vy -= poolSpinThrow * tsy;
          cueBall.wx *= poolSpinKeepAfterContact;
          cueBall.wy *= poolSpinKeepAfterContact;
          cueBall.wz *= poolSpinKeepAfterContact;
        }
        // First contact of the cue ball: record it.
        if (cueBall != null && firstContact == null) {
          firstContact = a.n == 0 ? c.n : a.n;
          firstContactStep = step;
        }
      }
    }
    step++;
    // Sample the trajectory at ~30 fps plus the final frame.
    if (step % 4 == 0 && trajectory.length < poolMaxTrajectoryFrames) {
      trajectory.add(frame());
    }
    settled = balls.every((b) => !b.onTable || b.speed < poolStopSpeed);
  }
  if (trajectory.length < poolMaxTrajectoryFrames) {
    trajectory.add(frame());
  }
  return PoolSimResult(
    balls: balls,
    firstContact: firstContact,
    pocketed: pocketed,
    pocketedPockets: pocketedPockets,
    jumped: jumped,
    railAfterContact: railAfterContact,
    simSeconds: step * poolTimeStep,
    trajectory: trajectory,
  );
}

/// The outcome of one shot, decided from its simulation.
class PoolShotOutcome {
  PoolShotOutcome({
    required this.foul,
    required this.foulReason,
    required this.eightPocketed,
    required this.shooterWins,
    required this.shooterLoses,
    required this.endReason,
    required this.assignedGroup,
    required this.shooterContinues,
    required this.pocketed,
    required this.jumped,
    required this.firstContact,
    this.eightPocketIndex,
  });

  /// A foul happened: the opponent gets ball in hand.
  final bool foul;

  /// Foul code: 'no-contact' | 'wrong-ball-first' | 'scratch' |
  /// 'cue-off-table' | 'jumped' | 'no-rail' | 'wrong-pocket'. Null
  /// when no foul.
  final String? foulReason;

  final bool eightPocketed;

  /// Pocket index (into [poolPockets]) the 8-ball dropped into, or
  /// null when it did not drop. Call-pocket checks this against the
  /// called pocket.
  final int? eightPocketIndex;

  /// The shooter won the game with this shot.
  final bool shooterWins;

  /// The shooter lost the game with this shot.
  final bool shooterLoses;

  /// End reason when the game ends: 'break-eight' | 'eight' |
  /// 'early-eight' | 'eight-foul' | 'eight-off-table' | 'wrong-pocket'.
  /// Null otherwise.
  final String? endReason;

  /// Group assigned to the shooter by this shot ('solids'/'stripes'),
  /// or null when no group was assigned (table stays open).
  final String? assignedGroup;

  /// The shooter pocketed one of their own and shoots again.
  final bool shooterContinues;

  /// Balls pocketed this shot, in order (excludes jumped balls).
  final List<int> pocketed;

  /// Balls that jumped off the table this shot.
  final List<int> jumped;

  /// First ball the cue ball contacted (null = no contact).
  final int? firstContact;

  bool get gameOver => shooterWins || shooterLoses;
}

/// Call-pocket check for the 8-ball: when a call is required, the 8
/// must drop in the called pocket. No 8 dropped → nothing to check
/// (returns true); no call made → wrong pocket.
bool poolCallPocketIsCorrect({
  required bool callRequired,
  required int? calledPocket,
  required int? eightPocketIndex,
}) {
  if (!callRequired) return true;
  if (eightPocketIndex == null) return true;
  return calledPocket != null && calledPocket == eightPocketIndex;
}

/// Decides a shot from its simulation. [shooterGroup] is the shooter's
/// assigned group or null for an open table; [isBreak] marks the break
/// shot (pocketed balls do not assign groups); [shooterOnEight] is true
/// when the shooter had already cleared their whole group before this
/// shot. Pocketed + jumped balls are the balls that are down after the
/// shot; the caller applies them to the table.
///
/// Call-pocket: when [callPocketRequired] is true (the shooter is on
/// the 8, or the "Call Pocket on All Shots" event variant), the shot
/// must name a pocket ([calledPocket], an index into [poolPockets]).
/// Potting the 8 in any other pocket (or with no call) is a LOSS with
/// end reason 'wrong-pocket'; potting any other ball in a different
/// pocket than the called one is a foul ('wrong-pocket'). The break is
/// exempt — no call is made before it.
PoolShotOutcome poolAnalyzeShot({
  required int shooterSeat,
  required String? shooterGroup,
  required bool isBreak,
  required bool shooterOnEight,
  required PoolSimResult sim,
  int? calledPocket,
  bool callPocketRequired = false,
}) {
  String? foulReason;
  final pocketed = sim.pocketed;
  final jumped = sim.jumped;
  final eightPocketed = sim.eightPocketed;
  final eightOffTable = sim.eightOffTable;

  /// Where the 8 dropped (null when it did not drop).
  int? eightPocketIndex;
  if (eightPocketed) {
    final i = pocketed.indexOf(8);
    if (i >= 0 && i < sim.pocketedPockets.length) {
      eightPocketIndex = sim.pocketedPockets[i];
    }
  }

  // Fouls, in the order they are reported: wrong ball first (it happens
  // before anything else on the shot), then the cue ball dropping or
  // jumping off, then no contact at all, then a jumped object ball, and
  // finally no rail after contact.
  if (sim.firstContact != null) {
    if (shooterOnEight) {
      if (sim.firstContact != 8) foulReason = 'wrong-ball-first';
    } else if (shooterGroup != null) {
      if (poolGroupOfBall(sim.firstContact!) != shooterGroup) {
        foulReason = 'wrong-ball-first';
      }
    } else if (sim.firstContact == 8) {
      // Open table (including the break): the 8 may not be hit first.
      foulReason = 'wrong-ball-first';
    }
  }
  if (foulReason == null && sim.cuePocketed) foulReason = 'scratch';
  if (foulReason == null && sim.cueOffTable) foulReason = 'cue-off-table';
  if (foulReason == null && sim.firstContact == null) {
    foulReason = 'no-contact';
  }
  if (foulReason == null && jumped.isNotEmpty) foulReason = 'jumped';
  if (foulReason == null &&
      sim.firstContact != null &&
      !sim.railAfterContact &&
      pocketed.isEmpty) {
    foulReason = 'no-rail';
  }
  // (fixed at integration — W6b's flag): `foul` is recomputed after
  // the call-pocket block below, because a wrong-pocket foul on a
  // non-8 shot is only known there. Capturing it once up here left
  // `foul: false` with `foulReason: 'wrong-pocket'`, so the shooter
  // wrongly continued instead of handing ball-in-hand to the
  // opponent. The 8-ball branch above still reads the pre-call-pocket
  // value, which is correct there (the 8's own wrong-pocket case is
  // handled by its own branch).
  var foul = foulReason != null;

  // The 8-ball decides the game.
  var shooterWins = false;
  var shooterLoses = false;
  String? endReason;
  if (eightOffTable) {
    shooterLoses = true;
    endReason = 'eight-off-table';
  } else if (eightPocketed) {
    if (isBreak) {
      shooterWins = true;
      endReason = 'break-eight';
    } else if (!poolCallPocketIsCorrect(
      callRequired: callPocketRequired,
      calledPocket: calledPocket,
      eightPocketIndex: eightPocketIndex,
    )) {
      // Called a pocket and the 8 went elsewhere (or no call at all).
      shooterLoses = true;
      endReason = 'wrong-pocket';
    } else if (foul || !shooterOnEight) {
      shooterLoses = true;
      endReason = foul ? 'eight-foul' : 'early-eight';
    } else {
      shooterWins = true;
      endReason = 'eight';
    }
  }

  // Call-pocket on a non-8 shot: potting any ball in a pocket other
  // than the called one is a foul (the game is not over, so the turn
  // passes with ball in hand). No pot → no violation.
  if (!shooterWins &&
      !shooterLoses &&
      callPocketRequired &&
      pocketed.isNotEmpty &&
      foulReason == null) {
    final inCalledPocket =
        calledPocket != null &&
        sim.pocketedPockets.contains(calledPocket);
    if (!inCalledPocket) foulReason = 'wrong-pocket';
  }
  // Recompute after the call-pocket block (see the note at `foul`).
  foul = foulReason != null;

  // Group assignment: only on a legal (non-foul) non-break shot, from
  // the first non-8 ball pocketed, and only while the table is open.
  String? assignedGroup;
  if (!isBreak && shooterGroup == null && !foul && !eightPocketed) {
    for (final n in pocketed) {
      final g = poolGroupOfBall(n);
      if (g == 'solids' || g == 'stripes') {
        assignedGroup = g;
        break;
      }
    }
  }

  // The shooter continues only on a legal shot that pocketed one of
  // their own (or, on an open table, any non-8 ball, which also assigns
  // the group). A foul or a finished game ends the turn.
  var shooterContinues = false;
  if (!foul && !shooterWins && !shooterLoses) {
    final effectiveGroup = assignedGroup ?? shooterGroup;
    if (effectiveGroup != null) {
      shooterContinues = pocketed.any(
        (n) => poolGroupOfBall(n) == effectiveGroup,
      );
    }
  }

  return PoolShotOutcome(
    foul: foul,
    foulReason: foulReason,
    eightPocketed: eightPocketed,
    eightPocketIndex: eightPocketIndex,
    shooterWins: shooterWins,
    shooterLoses: shooterLoses,
    endReason: endReason,
    assignedGroup: assignedGroup,
    shooterContinues: shooterContinues,
    pocketed: pocketed,
    jumped: jumped,
    firstContact: sim.firstContact,
  );
}

/// Is the shooter on the 8? True when their group is assigned and every
/// ball of that group is down (pocketed or jumped).
bool poolIsOnEight({
  required String? group,
  required List<PoolBall> balls,
}) {
  if (group != 'solids' && group != 'stripes') return false;
  for (final b in balls) {
    if (poolGroupOfBall(b.n) == group && b.onTable) return false;
  }
  return true;
}

/// Balls of [group] still on the table (for the player chips).
int poolBallsRemaining(String? group, List<PoolBall> balls) {
  if (group != 'solids' && group != 'stripes') {
    return balls.where((b) => b.n >= 1 && b.n <= 15 && b.onTable).length;
  }
  var n = 0;
  for (final b in balls) {
    if (poolGroupOfBall(b.n) == group && b.onTable) n++;
  }
  return n;
}

/// Ball-in-hand placement check: inside the playfield, not overlapping
/// another ball, not inside a pocket. (Near a pocket mouth is fine —
/// only overlap / pocket checks apply.)
bool poolPlacementValid(List<PoolBall> balls, double x, double y) {
  if (x < poolBallRadius ||
      x > poolTableWidth - poolBallRadius ||
      y < poolBallRadius ||
      y > poolTableHeight - poolBallRadius) {
    return false;
  }
  for (final p in poolPockets) {
    final dx = x - p.x;
    final dy = y - p.y;
    if (dx * dx + dy * dy < p.radius * p.radius) return false;
  }
  for (final b in balls) {
    if (!b.onTable || b.n == 0) continue;
    final dx = x - b.x;
    final dy = y - b.y;
    if (dx * dx + dy * dy < 4 * poolBallRadius * poolBallRadius) {
      return false;
    }
  }
  return true;
}

/// The aim guide: from the cue ball along [angle], the first ball or
/// cushion hit. The client draws the cue path line, and at a ball
/// contact the ghost-ball circle + the contacted ball's direction (line
/// of centers) + the cue ball's tangent deflection.
class PoolAimGuide {
  PoolAimGuide({
    required this.hitBall,
    required this.ghostX,
    required this.ghostY,
    required this.ballDirX,
    required this.ballDirY,
    required this.cueDirX,
    required this.cueDirY,
    required this.wallX,
    required this.wallY,
    required this.hitCushion,
  });

  /// Number of the ball hit first, or null when the cue path reaches a
  /// cushion without touching a ball.
  final int? hitBall;

  /// Ghost-ball center: where the cue-ball center is at contact.
  final double ghostX;
  final double ghostY;

  /// Predicted direction of the contacted ball (unit vector).
  final double ballDirX;
  final double ballDirY;

  /// Predicted deflection direction of the cue ball (unit vector;
  /// 0,0 on a dead-center hit).
  final double cueDirX;
  final double cueDirY;

  /// Point where the cue path reaches a cushion (or the ghost point
  /// when a ball is hit first — the line stops there).
  final double wallX;
  final double wallY;

  final bool hitCushion;
}

PoolAimGuide poolAimGuide(List<PoolBall> balls, double angle) {
  final cue = balls.firstWhere((b) => b.n == 0);
  final dx = math.cos(angle);
  final dy = math.sin(angle);
  var bestT = double.infinity;
  PoolBall? hit;
  for (final b in balls) {
    if (!b.onTable || b.n == 0) continue;
    final ox = b.x - cue.x;
    final oy = b.y - cue.y;
    final tca = ox * dx + oy * dy;
    if (tca < 0) continue;
    final d2 = ox * ox + oy * oy - tca * tca;
    final rr = 2 * poolBallRadius;
    if (d2 > rr * rr) continue;
    final t = tca - math.sqrt(rr * rr - d2);
    if (t < 0 || t >= bestT) continue;
    bestT = t;
    hit = b;
  }
  // Cushion hit (ignoring pocket mouths — the guide is predictive).
  var wallT = double.infinity;
  if (dx > 1e-9) {
    wallT = math.min(
      wallT,
      (poolTableWidth - poolBallRadius - cue.x) / dx,
    );
  } else if (dx < -1e-9) {
    wallT = math.min(wallT, (poolBallRadius - cue.x) / dx);
  }
  if (dy > 1e-9) {
    wallT = math.min(
      wallT,
      (poolTableHeight - poolBallRadius - cue.y) / dy,
    );
  } else if (dy < -1e-9) {
    wallT = math.min(wallT, (poolBallRadius - cue.y) / dy);
  }
  if (hit != null && bestT <= wallT) {
    final gx = cue.x + dx * bestT;
    final gy = cue.y + dy * bestT;
    var nx = hit.x - gx;
    var ny = hit.y - gy;
    final nl = math.sqrt(nx * nx + ny * ny);
    if (nl > 0) {
      nx /= nl;
      ny /= nl;
    }
    // Cue deflection: the tangent component of the shot direction.
    var tx = dx - (dx * nx + dy * ny) * nx;
    var ty = dy - (dx * nx + dy * ny) * ny;
    final tl = math.sqrt(tx * tx + ty * ty);
    if (tl > 0.05) {
      tx /= tl;
      ty /= tl;
    } else {
      tx = 0;
      ty = 0;
    }
    return PoolAimGuide(
      hitBall: hit.n,
      ghostX: gx,
      ghostY: gy,
      ballDirX: nx,
      ballDirY: ny,
      cueDirX: tx,
      cueDirY: ty,
      wallX: gx,
      wallY: gy,
      hitCushion: false,
    );
  }
  final wx = cue.x + dx * wallT;
  final wy = cue.y + dy * wallT;
  return PoolAimGuide(
    hitBall: null,
    ghostX: wx,
    ghostY: wy,
    ballDirX: 0,
    ballDirY: 0,
    cueDirX: 0,
    cueDirY: 0,
    wallX: wx,
    wallY: wy,
    hitCushion: true,
  );
}
