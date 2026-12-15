import 'dart:math' as math;

import 'pool_engine.dart';
import 'pool_match.dart';

/// One AI shot: where to aim, how hard, and with how much spin.
class PoolAiShot {
  const PoolAiShot({
    required this.angle,
    required this.power,
    this.spin = const PoolSpin(),
  });

  /// Aim angle (radians, table coordinates: +x right, +y down).
  final double angle;

  /// Shot power 0..1.
  final double power;

  /// English on the cue ball.
  final PoolSpin spin;
}

/// The local AI: geometry first, then a real simulation check.
///
/// For every makeable ball and every pocket it builds the ghost-ball
/// aim, scores the cut + distances + path clearance, simulates the
/// best few candidates with [poolSimulate], and takes the first one
/// that actually pockets the target without scratching or dropping the
/// 8 early. The chosen aim then gets a difficulty-scaled error, so
/// Easy misses more than Normal. Pure Dart — fully unit-testable.
PoolAiShot poolChooseAiShot({
  required List<PoolBall> balls,
  required String? group,
  required bool onEight,
  required bool isBreak,
  required PoolDifficulty difficulty,
  math.Random? random,
  int? variationSeed,
}) {
  final rnd = random ?? math.Random();
  final cue = balls.firstWhere((b) => b.n == 0);
  if (!cue.onTable) {
    return const PoolAiShot(angle: 0, power: 0.2);
  }

  // Break: straight at the apex ball, full power, tiny error.
  if (isBreak) {
    final apex = balls.firstWhere((b) => b.n == 1, orElse: () => cue);
    final angle = math.atan2(apex.y - cue.y, apex.x - cue.x);
    final err = difficulty == PoolDifficulty.easy ? 0.05 : 0.015;
    return PoolAiShot(
      angle: angle + (rnd.nextDouble() * 2 - 1) * err,
      power: 0.95,
    );
  }

  final targets = <PoolBall>[];
  for (final b in balls) {
    if (!b.onTable || b.n == 0) continue;
    if (onEight) {
      if (b.n == 8) targets.add(b);
    } else if (group == 'solids' || group == 'stripes') {
      if (poolGroupOfBall(b.n) == group) targets.add(b);
    } else if (b.n != 8) {
      targets.add(b); // Open table: any ball except the 8.
    }
  }
  if (targets.isEmpty) {
    return const PoolAiShot(angle: 0, power: 0.2);
  }

  final candidates = <_AiCandidate>[];
  for (final target in targets) {
    for (final pocket in poolPockets) {
      final c = _scoreCandidate(balls, cue, target, pocket);
      if (c != null) candidates.add(c);
    }
  }
  if (candidates.isEmpty) {
    // No clean pot: play safe — soft touch on the nearest ball so at
    // least the cue ball makes contact.
    var nearest = targets.first;
    var best = double.infinity;
    for (final t in targets) {
      final d = _dist(cue.x, cue.y, t.x, t.y);
      if (d < best) {
        best = d;
        nearest = t;
      }
    }
    return PoolAiShot(
      angle: math.atan2(nearest.y - cue.y, nearest.x - cue.x),
      power: 0.25,
    );
  }
  candidates.sort((a, b) => a.score.compareTo(b.score));

  // Verify the best few with a real simulation: the target must drop,
  // the cue ball must stay up, and the 8 must stay up (unless it IS
  // the target on the 8).
  for (final c in candidates.take(5)) {
    final sim = poolSimulate(
      balls,
      angle: c.angle,
      power: c.power,
      variationSeed: variationSeed,
    );
    final targetDown = sim.pocketed.contains(c.target.n);
    final cueSafe = !sim.cuePocketed && !sim.cueOffTable;
    final eightSafe =
        !sim.eightPocketed && !sim.eightOffTable || c.target.n == 8;
    if (targetDown && cueSafe && eightSafe && sim.firstContact == c.target.n) {
      return _withError(c, difficulty, rnd);
    }
  }
  // None of the top candidates verified: take the best geometry anyway.
  return _withError(candidates.first, difficulty, rnd);
}

/// Ball-in-hand placement for the AI: kitchen centre first, then a
/// small search grid for the first legal spot.
({double x, double y}) poolAiPlaceCue(List<PoolBall> balls) {
  if (poolPlacementValid(balls, poolHeadStringX, poolTableHeight / 2)) {
    return (x: poolHeadStringX, y: poolTableHeight / 2);
  }
  for (var x = 6.0; x < poolHeadStringX; x += 4) {
    for (var y = 6.0; y < poolTableHeight - 4; y += 5) {
      if (poolPlacementValid(balls, x, y)) return (x: x, y: y);
    }
  }
  return (x: poolHeadStringX, y: poolTableHeight / 2);
}

class _AiCandidate {
  _AiCandidate({
    required this.target,
    required this.angle,
    required this.power,
    required this.score,
  });

  final PoolBall target;
  final double angle;
  final double power;
  final double score;
}

double _dist(double x1, double y1, double x2, double y2) =>
    math.sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1));

/// True when the segment (ax,ay)->(bx,by) stays [clearance] away from
/// every on-table ball except [exclude].
bool _segmentClear(
  List<PoolBall> balls,
  double ax,
  double ay,
  double bx,
  double by,
  int exclude,
  double clearance,
) {
  final dx = bx - ax;
  final dy = by - ay;
  final len2 = dx * dx + dy * dy;
  for (final b in balls) {
    if (!b.onTable || b.n == exclude || b.n == 0) continue;
    var t = len2 == 0 ? 0.0 : ((b.x - ax) * dx + (b.y - ay) * dy) / len2;
    t = t.clamp(0.0, 1.0);
    final px = ax + dx * t;
    final py = ay + dy * t;
    if (_dist(b.x, b.y, px, py) < clearance) return false;
  }
  return true;
}

_AiCandidate? _scoreCandidate(
  List<PoolBall> balls,
  PoolBall cue,
  PoolBall target,
  PoolPocket pocket,
) {
  final r = poolBallRadius;
  // Direction target -> pocket; ghost ball sits 2R back along it.
  var dirX = pocket.x - target.x;
  var dirY = pocket.y - target.y;
  final pocketDist = math.sqrt(dirX * dirX + dirY * dirY);
  if (pocketDist < 1e-6) return null;
  dirX /= pocketDist;
  dirY /= pocketDist;
  final ghostX = target.x - dirX * 2 * r;
  final ghostY = target.y - dirY * 2 * r;
  // Aim: cue -> ghost.
  var aimX = ghostX - cue.x;
  var aimY = ghostY - cue.y;
  final cueDist = math.sqrt(aimX * aimX + aimY * aimY);
  if (cueDist < 1e-6) return null;
  aimX /= cueDist;
  aimY /= cueDist;
  // Cut angle: 0 = dead straight, ~90 deg = razor thin.
  final cosCut = (aimX * dirX + aimY * dirY).clamp(-1.0, 1.0);
  final cut = math.acos(cosCut);
  if (cut > 1.3) return null; // Thinner than ~75 deg: not makeable.
  // Both paths must be clear.
  final cuePathClear = _segmentClear(
    balls,
    cue.x,
    cue.y,
    ghostX,
    ghostY,
    target.n,
    2 * r,
  );
  final pocketPathClear = _segmentClear(
    balls,
    target.x,
    target.y,
    pocket.x,
    pocket.y,
    target.n,
    r,
  );
  if (!cuePathClear || !pocketPathClear) return null;
  final score = cut * 2.0 + cueDist * 0.02 + pocketDist * 0.03;
  final power =
      (0.32 + (cueDist + pocketDist) * 0.0035).clamp(0.32, 0.8);
  return _AiCandidate(
    target: target,
    angle: math.atan2(aimY, aimX),
    power: power,
    score: score,
  );
}

PoolAiShot _withError(
  _AiCandidate c,
  PoolDifficulty difficulty,
  math.Random rnd,
) {
  final angleErr = difficulty == PoolDifficulty.easy ? 0.05 : 0.012;
  final powerErr = difficulty == PoolDifficulty.easy ? 0.15 : 0.06;
  final angle = c.angle + (rnd.nextDouble() * 2 - 1) * angleErr;
  final power = (c.power + (rnd.nextDouble() * 2 - 1) * powerErr)
      .clamp(0.15, 1.0);
  // Normal sometimes adds a touch of follow for position; Easy plays
  // plain ball.
  final spin = difficulty == PoolDifficulty.normal && rnd.nextDouble() < 0.25
      ? const PoolSpin(y: 0.3)
      : const PoolSpin();
  return PoolAiShot(angle: angle, power: power, spin: spin);
}
