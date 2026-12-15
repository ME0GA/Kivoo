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

import 'pool_physics_world.dart';

/// Playfield size in table units (2:1). The rail/cushion border is drawn
/// around this rectangle by the screen; physics runs inside it.
const double poolTableWidth = 100.0;
const double poolTableHeight = 50.0;

/// Ball radius in table units. 1.5 across a 100 unit cloth puts the ball
/// at 1/33 of the playfield, which is the reference's ratio (30 px on a
/// 1000 px cloth). The pockets below are scaled by the same 4/3 so the
/// pocket stays 1.95 ball widths and the game plays exactly as it did.
const double poolBallRadius = 1.5;

/// Pocket capture radius: a ball is pocketed when its center comes within
/// this distance of a pocket center. Tuned 2026-12-15 toward the
/// reference game's forgiving pockets: the mouth now captures across
/// ~2.2 ball widths (corner) / 2.0 (side) instead of 1.95, so a ball
/// that clips the jaw drops instead of rattling out. The drawn pocket
/// is unchanged — capture sits just inside the leather rim.
const double poolPocketRadiusCorner = 3.3;
const double poolPocketRadiusSide = 3.0;

/// Cushion restitution (velocity kept after a cushion bounce).
/// 0.72 -> 0.84 (2026-12-15): livelier rebound off the rail, matching
/// the reference feel where balls come off the cushion with pace.
const double poolCushionRestitution = 0.84;

/// Ball-ball restitution (equal masses, elastic-ish).
/// 0.96 -> 0.99 (2026-12-15) for break scatter, to 0.97 in the
/// realism round the same day: phenolic balls measure ~0.92-0.98, and
/// at 0.99 collisions felt lossless/robotic. The stronger strike
/// (160) and rack jitter keep the break lively without it.
const double poolBallRestitution = 0.97;

/// Rolling friction: linear deceleration in units/s^2 at low speed.
/// [poolDrag] adds a speed-proportional drag (cloth + air resistance).
/// Retuned 2026-12-15 toward the reference feel (balls settle within a
/// few seconds, no prolonged slow creep): friction 1.6 -> 3.0 and drag
/// 0.30 -> 0.52, with [poolMaxCueSpeed] raised to keep break spread and
/// soft-shot travel. Measured: a medium pot settles ~3.2s (was ~4.3s),
/// a lone medium diagonal ~4.5s (was ~7.1s).
const double poolFriction = 3.4;

/// Speed-proportional drag coefficient (per second). Rolling
/// resistance is mostly the constant [poolFriction] term (real cloth
/// rolling resistance is a near-constant deceleration, ~0.01 g);
/// the drag term is the arcade compression that lets a break settle
/// in seconds instead of rolling for half a minute. Realism round
/// 2026-12-15: friction 3.0 -> 3.4 and drag 0.52 -> 0.42, so the
/// decay shape is more constant-deceleration and less exponential
/// "moving through honey" at high speed, at the same settle times.
const double poolDrag = 0.42;

/// Sliding friction deceleration (units/s^2) while a ball slips on
/// the cloth, plus [poolSlideDrag] per unit of speed. Real sliding
/// friction (mu ~0.15-0.25) is an order of magnitude stronger than
/// rolling resistance (mu ~0.01): a struck cue ball slides first,
/// friction spins it up to rolling over a real transition distance,
/// and draw/follow act through that same strong grip. The old model
/// used the rolling magnitude for both phases, so at medium speed
/// the slide lasted far too long and spin felt weak until contact.
/// The magnitude is scaled to this game's compressed speeds (full
/// power 160 units/s vs a real break's ~390): literal mu_s*g
/// (~58 units/s^2) was measured to strangle the break — rack balls
/// re-slide after every collision and died in the cluster (spread
/// 21.7 -> 12.2). 10 + 0.40*speed keeps the slide phase short and
/// grippy relative to rolling at every speed (soft shot locks to
/// roll in ~2 units, medium in ~10, the break cue is still sliding
/// at the rack like a real break) while the break still scatters
/// (spread ~19-21, settle ~5.2 s).
const double poolSlideFriction = 10.0;
const double poolSlideDrag = 0.40;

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

/// Ball-ball contact friction coefficient (phenolic measures
/// ~0.03-0.08). Realism round 2026-12-15: replaces the old spin-only
/// throw fraction. Friction at the contact point acts on the whole
/// relative surface velocity — cut angle AND side spin — so a cut
/// shot throws the object ball a few degrees off the line of centres
/// (collision-induced throw, strongest at slow speed) and side spin
/// throws both balls, exactly the real mechanism. The tangential
/// impulse is capped at mu x the normal impulse, as Coulomb friction
/// requires, so a dead-centre hit still goes dead straight.
const double poolBallFriction = 0.055;

/// Cushion spin transfer: fraction of the spin-induced contact-point
/// velocity at a cushion that is turned into rebound tangential
/// velocity. The cue ball's side spin is reduced by the same fraction
/// at the bounce.
const double poolCushionSpin = 0.25;

/// Tangential speed kept through a cushion bounce. Real cushion
/// rubber grips: a ball rebounding at an angle loses a real slice of
/// its along-rail speed (and its rebound angle widens). The old model
/// kept 100%, so angled rebounds ran on too true and too far.
/// 0.90 is the measured compromise: 0.84 visibly strangled
/// break scatter (balls reach the head half via cushion rebounds).
const double poolCushionTangential = 0.90;

/// Sidespin decay (per second) from spinning friction against the
/// cloth. Side spin survives a long roll but is gone after a few
/// seconds, so a cushion reached late feels less english.
const double poolSpinDecay = 0.15;

/// Below this speed (units/s) a ball is treated as stopped.
/// 0.05 -> 0.5 (2026-12-15) cut the slow-creep tail; realism round
/// the same day lowered it to 0.3 because freezing a ball still
/// visibly moving at 0.5 read as a robot stop. At the rolling
/// deceleration (~3.5 units/s^2 down there) the last 0.3 units/s
/// dies in ~0.09 s over ~0.01 units — no creep returns.
const double poolStopSpeed = 0.3;

/// Fixed simulation timestep.
const double poolTimeStep = 1 / 120;

/// Longest a shot may simulate (seconds). A shot that has not settled by
/// then is frozen where it is.
const double poolMaxSimSeconds = 15.0;

/// Cue-ball speed (units/s) at full power (power = 1).
/// 70 -> 112 (2026-12-15) to offset the stronger cloth above, so the
/// break still scatters, soft shots still travel, and a medium shot
/// still reaches a rail — the extra pace is spent by the drag.
/// 112 -> 160 (2026-12-15, stronger-impact round): Youssef asked for a
/// harder-hitting shot behind the SAME power bar. The bar, its scale
/// and its percentages are untouched; only the speed the bar maps to
/// rose, shaped by [poolPowerCurveExponent] so gentle shots stay
/// gentle (power 0.10 strikes at ~the old speed) while the top end
/// hits ~43% harder and mid power ~29% harder.
const double poolMaxCueSpeed = 160.0;

/// Power-curve exponent: strike speed = [poolMaxCueSpeed] *
/// power^[poolPowerCurveExponent]. 1.15 keeps soft-touch speed almost
/// identical to the old linear 112 mapping (0.10 -> 11.3 vs 11.2,
/// 0.15 -> 18.1 vs 16.8) while 0.50 -> 72.1 (was 56) and full power
/// -> 160 (was 112). Shared with poolPhysics.js like every constant
/// here — the server must adopt both numbers for online parity.
const double poolPowerCurveExponent = 1.15;

/// Strike speed (units/s) for bar [power] 0..1. The single mapping
/// every shot path (sim strike, spin playback) must use, so spin
/// stays proportional to the real strike speed.
double poolCueSpeedForPower(double power) =>
    poolMaxCueSpeed *
    math.pow(power.clamp(0.0, 1.0), poolPowerCurveExponent).toDouble();

/// Trajectory sampling rate (frames per sim second) and cap. The server
/// sends at most this many frames per shot.
const int poolTrajectoryFps = 30;
const int poolMaxTrajectoryFrames = 450;

/// Head string x (the kitchen is x < this) and foot spot x (rack apex).
const double poolHeadStringX = 25.0;
const double poolFootSpotX = 75.0;

/// Rack spacing factor: racked balls sit this many diameters apart
/// instead of exactly touching. 1.03 (2026-12-15) is a hairline gap
/// (~1 px on screen) that stops the rack behaving as one solid mass
/// in the contact solver — the break scatters across the table like
/// the reference game instead of the cue ball bouncing off a wall.
const double poolRackGapFactor = 1.03;

/// Seeded micro-variation (2026-12-15): a perfectly uniform rack
/// breaks identically forever for the same angle + power, which reads
/// robotic. Real racks vary because each ball sits with a tiny random
/// gap/offset and the cloth contact differs microscopically per ball.
/// [poolRackJitter] is the max radial offset (table units) a racked
/// ball may sit from its perfect spot — 0.09 units is ~1 px on a
/// phone-width table, invisible as looseness, but the break's chain
/// of collisions amplifies it into a visibly different scatter every
/// match. Offsets are relaxed so no two balls ever overlap.
/// [poolClothVariance] is the ± fraction each ball's cloth friction
/// varies by for the match (0.03 = ±3%): enough that identical shots
/// in different matches settle a touch differently, far too small to
/// bend a first contact or make the aim guide lie — the guide stays
/// honest because neither variation touches the strike itself.
/// Both derive from one match seed ([PoolRng]): same seed = same
/// rack + same cloth (both online players, replays, tests), a fresh
/// seed per match = a fresh break. Seed 0 / null = the perfect rack
/// and uniform cloth (goldens, legacy behaviour).
const double poolRackJitter = 0.09;
const double poolClothVariance = 0.03;

/// Deterministic 32-bit PRNG (xorshift32) for match variation.
/// Dart's [math.Random] seed sequence is NOT guaranteed identical
/// across VM and web, which would give two online players different
/// racks; this generator uses only masked 32-bit xor/shift/add, so
/// every platform produces the identical stream for a given seed.
class PoolRng {
  PoolRng(int seed) : _state = seed & 0xffffffff {
    // xorshift sticks at 0; fold a zero seed to a fixed nonzero state.
    if (_state == 0) _state = 0x9e3779b9;
    // Warm up so nearby seeds (match 1, 2, 3...) diverge immediately.
    for (var i = 0; i < 8; i++) {
      nextUint32();
    }
  }

  int _state;

  int nextUint32() {
    var x = _state;
    x ^= (x << 13) & 0xffffffff;
    x &= 0xffffffff;
    x ^= x >> 17;
    x ^= (x << 5) & 0xffffffff;
    _state = x & 0xffffffff;
    return _state;
  }

  /// Uniform double in [0, 1).
  double nextDouble() => nextUint32() / 4294967296.0;

  /// Uniform double in [-1, 1).
  double nextSigned() => nextDouble() * 2 - 1;
}

/// 32-bit multiply exact on both VM and web (JS doubles lose integer
/// precision past 2^53, so multiply in 16-bit halves).
int _mul32(int a, int b) {
  final aLo = a & 0xffff;
  final aHi = (a >> 16) & 0xffff;
  final bLo = b & 0xffff;
  final bHi = (b >> 16) & 0xffff;
  final mid = (aHi * bLo + aLo * bHi) & 0xffff;
  return (aLo * bLo + (mid << 16)) & 0xffffffff;
}

/// Stable seed from a shared string (the online matchId both players
/// already hold), so both clients rack the identical table with no
/// server change. FNV-1a over UTF-16 code units.
int poolSeedFromString(String s) {
  var h = 0x811c9dc5;
  for (var i = 0; i < s.length; i++) {
    h ^= s.codeUnitAt(i) & 0xff;
    h = _mul32(h, 0x01000193);
    h ^= (s.codeUnitAt(i) >> 8) & 0xff;
    h = _mul32(h, 0x01000193);
  }
  return h == 0 ? 0x9e3779b9 : h;
}

/// Per-ball cloth friction factor for [seed]: 1 ± [poolClothVariance],
/// derived from the seed + ball number so every sim in the match
/// (player, AI candidate checks, opponent re-sim) agrees. Seed 0 or
/// null = uniform cloth.
double poolClothFactor(int? seed, int ballNumber) {
  if (seed == null || seed == 0) return 1.0;
  final rng = PoolRng(seed ^ _mul32(ballNumber + 1, 0x85ebca6b));
  return 1.0 + rng.nextSigned() * poolClothVariance;
}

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
    this.roll = 0,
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

  /// How far the ball has turned, in radians, since it started moving.
  /// Presentation only: the sim never reads it and no rule depends on
  /// it. The painter turns the stripe and the number patch by this angle
  /// so a ball that travels looks like it is rolling rather than sliding
  /// a picture of a ball across the cloth. The specular highlight and
  /// the contact shadow are drawn outside that rotation, because they
  /// belong to the light and the cloth, not to the ball.
  double roll;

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
    roll: roll,
  );

  /// Wire form: [n, x, y, pocketed].
  List<dynamic> toWire() => <dynamic>[n, x, y, pocketed];
}

/// Applies the seeded rack jitter in place: each object ball moves a
/// random radial offset up to [poolRackJitter] from its perfect spot
/// (the apex ball only a third of that, so it stays on the foot spot
/// the break aims at), then offsets are relaxed until no two balls
/// overlap — a real rack is tight, never interpenetrating, and an
/// overlap would make Box2D pop balls apart before the break.
void _applyRackJitter(List<PoolBall> balls, int seed) {
  final rng = PoolRng(seed);
  final home = <int, (double, double)>{};
  for (final b in balls) {
    if (b.n == 0) continue;
    home[b.n] = (b.x, b.y);
    final scale = b.n == 1 ? poolRackJitter / 3 : poolRackJitter;
    final angle = rng.nextDouble() * 2 * math.pi;
    // sqrt keeps offsets uniform over the disc, not clustered centre.
    final dist = scale * math.sqrt(rng.nextDouble());
    b.x += math.cos(angle) * dist;
    b.y += math.sin(angle) * dist;
  }
  // Relaxation: push overlapping pairs apart along their line of
  // centres, a few passes; the uniform 1.03 gap means this converges
  // immediately and final offsets stay within ~the jitter radius.
  const minDist = 2 * poolBallRadius + 0.002;
  for (var pass = 0; pass < 24; pass++) {
    var moved = false;
    for (var i = 0; i < balls.length; i++) {
      for (var j = i + 1; j < balls.length; j++) {
        final a = balls[i];
        final b = balls[j];
        if (a.n == 0 || b.n == 0) continue;
        var dx = b.x - a.x;
        var dy = b.y - a.y;
        var d = math.sqrt(dx * dx + dy * dy);
        if (d >= minDist) continue;
        if (d < 1e-9) {
          dx = 1;
          dy = 0;
          d = 1;
        }
        final push = (minDist - d) / 2;
        final ux = dx / d;
        final uy = dy / d;
        a.x -= ux * push;
        a.y -= uy * push;
        b.x += ux * push;
        b.y += uy * push;
        moved = true;
      }
    }
    if (!moved) break;
  }
  // Safety clamp: relaxation must never walk a ball visibly off its
  // spot; cap the final offset at 1.6x the jitter radius.
  for (final b in balls) {
    final h = home[b.n];
    if (h == null) continue;
    final dx = b.x - h.$1;
    final dy = b.y - h.$2;
    final d = math.sqrt(dx * dx + dy * dy);
    const cap = poolRackJitter * 1.6;
    if (d > cap) {
      b.x = h.$1 + dx / d * cap;
      b.y = h.$2 + dy / d * cap;
    }
  }
}

/// The standard rack. Row k (0-based) has k+1 balls, apex ball 1 on the
/// foot spot, 8-ball in the center (row 2, middle), corners one solid
/// (5) and one stripe (15). The cue ball starts in the kitchen.
/// With a nonzero [seed] the rack carries that match's micro-jitter
/// (see [poolRackJitter]); no seed = the perfect rack.
List<PoolBall> poolRackedBalls({int? seed}) {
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
  final rowDx = poolBallRadius * math.sqrt(3) * poolRackGapFactor;
  for (var k = 0; k < rows.length; k++) {
    for (var j = 0; j < rows[k].length; j++) {
      balls.add(
        PoolBall(
          n: rows[k][j],
          x: poolFootSpotX + k * rowDx,
          y: poolTableHeight / 2 +
              (j - k / 2) * 2 * poolBallRadius * poolRackGapFactor,
        ),
      );
    }
  }
  if (seed != null && seed != 0) _applyRackJitter(balls, seed);
  balls.sort((a, b) => a.n.compareTo(b.n));
  return balls;
}

/// The nine-ball rack: a diamond of 1 to 9, the 1 on the foot spot at
/// the apex and the 9 in the middle of the diamond. Rows advance along
/// the table's long axis exactly like the 8-ball rack, so a shot down
/// the middle hits the 1 square on. Only the layout is nine-ball here;
/// the rules live with the shot resolver.
List<PoolBall> poolRackedNineBall({int? seed}) {
  const rows = <List<int>>[
    <int>[1],
    <int>[2, 3],
    <int>[4, 9, 5],
    <int>[6, 7],
    <int>[8],
  ];
  final balls = <PoolBall>[
    PoolBall(n: 0, x: 20, y: poolTableHeight / 2),
  ];
  final rowDx = poolBallRadius * math.sqrt(3) * poolRackGapFactor;
  for (var k = 0; k < rows.length; k++) {
    final row = rows[k];
    for (var j = 0; j < row.length; j++) {
      balls.add(
        PoolBall(
          n: row[j],
          x: poolFootSpotX + k * rowDx,
          y: poolTableHeight / 2 +
              (j - (row.length - 1) / 2) *
                  2 *
                  poolBallRadius *
                  poolRackGapFactor,
        ),
      );
    }
  }
  if (seed != null && seed != 0) _applyRackJitter(balls, seed);
  balls.sort((a, b) => a.n.compareTo(b.n));
  return balls;
}

/// The lowest-numbered ball still on the table, or null when the
/// table is clear. Nine ball's legality is defined against it.
int? poolNineBallLowest(List<PoolBall> balls) {
  int? low;
  for (final b in balls) {
    if (b.n == 0 || !b.onTable || b.pocketed) continue;
    if (low == null || b.n < low) low = b.n;
  }
  return low;
}

/// Nine ball legality: the first ball the cue ball touched must be the
/// lowest one left on the table. Returns a foul code, or null when the
/// shot was legal.
///
/// [lowestBefore] is the lowest ball BEFORE the shot: a player who pots
/// the lowest ball legally must not be judged against the next one.
/// Pure, and separate from the 8-ball resolver on purpose - nothing in
/// [poolAnalyzeShot] changes for this.
String? poolNineBallFoul({
  required int? lowestBefore,
  required int? firstContact,
}) {
  if (lowestBefore == null) return null;
  if (firstContact == null) return null; // no contact is already a foul
  if (firstContact != lowestBefore) return 'wrong-ball';
  return null;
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
/// PHYSICS BACKEND (forge2d / Box2D — see pool_physics_world.dart): a
/// fresh Box2D world is built per shot — equal-mass circle bodies,
/// static edge cushions with pocket gaps, pocket sensors — and stepped
/// synchronously at 1/120, sampling the trajectory at 30 fps (max 450
/// frames, 15 s cap). Ball-ball impulses, cushion bounces and pocket
/// capture come from Box2D; the cloth friction / rolling / spin model
/// below is layered on top, with the same constants and formulas as the
/// old hand-rolled sim, so the feel is unchanged.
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
///
/// What Box2D does natively vs what is layered: Box2D natively
/// resolves ball-ball impulses, cushion reflection geometry and pocket
/// sensor contacts, and carries side spin as body angular velocity.
/// Layered on top are the cloth friction/rolling model, top/back spin
/// (no axis for it in a 2D top-down world), the cushion restitution
/// correction (forge2d mixes restitution by MAX, so a 0.96 ball on a
/// 0.72 wall would bounce at 0.96 without the correction), the spin
/// throw and the cushion spin transfer.
PoolSimResult poolSimulate(
  List<PoolBall> start, {
  required double angle,
  required double power,
  PoolSpin spin = const PoolSpin(),
  int? variationSeed,
}) {
  return PoolPhysicsWorld.simulate(
    start,
    angle: angle,
    power: power,
    spin: spin,
    variationSeed: variationSeed,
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
    required this.opponentGroup,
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

  /// The OTHER seat's group after this shot: the complement of
  /// [assignedGroup] ('solids' when the shooter took stripes and vice
  /// versa), null when the table is still open.
  ///
  /// Callers must apply BOTH fields. A caller that only stores
  /// [assignedGroup] for the shooter leaves the opponent on an open
  /// table: they may legally hit any ball, they can be assigned the
  /// same group as the shooter, and neither seat ever gets on the 8.
  final String? opponentGroup;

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
    if (isBreak && !foul) {
      // A LEGAL break that drops the 8 wins (Miniclip variant, kept on
      // purpose). A break that drops the 8 AND fouls is not a win:
      // potting the 8 on a foul shot is a loss, break included — the
      // scratch (or cue off the table, or a jumped ball) decides it.
      shooterWins = true;
      endReason = 'break-eight';
    } else if (isBreak) {
      shooterLoses = true;
      endReason = 'eight-foul';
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

  // Call-pocket on a non-8 shot: potting a ball in a pocket other
  // than the called one is a foul (the game is not over, so the turn
  // passes with ball in hand). No pot → no violation.
  //
  // The call is ball-and-pocket, not pocket-only: when the shooter has
  // a group, a ball of THEIR group has to drop in the called pocket.
  // The opponent's ball in the called pocket does not satisfy the call
  // (and must not keep the shooter at the table). On an open table any
  // non-8 ball in the called pocket counts — the call carries only a
  // pocket index, so there is no ball to match against yet.
  if (!shooterWins &&
      !shooterLoses &&
      callPocketRequired &&
      pocketed.isNotEmpty &&
      foulReason == null) {
    var callMet = false;
    if (calledPocket != null) {
      for (var i = 0; i < pocketed.length; i++) {
        final n = pocketed[i];
        if (n == 8) continue;
        final pocket = i < sim.pocketedPockets.length
            ? sim.pocketedPockets[i]
            : -1;
        if (pocket != calledPocket) continue;
        if (shooterGroup == null || poolGroupOfBall(n) == shooterGroup) {
          callMet = true;
          break;
        }
      }
    } else {
      // No call sent: not adjudicated (old clients never send one).
      callMet = true;
    }
    if (!callMet) foulReason = 'wrong-pocket';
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
    } else {
      // Still an open table after a legal pot: that is the break (pots
      // on the break never assign groups), and a legal break pot keeps
      // the breaker at the table. Every other open-table pot assigns a
      // group above, so it does not reach this branch.
      shooterContinues = pocketed.any((n) => n != 8);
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
    opponentGroup: assignedGroup == 'solids'
        ? 'stripes'
        : (assignedGroup == 'stripes' ? 'solids' : null),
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



