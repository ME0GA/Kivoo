import 'dart:math' as math;

import 'kivoo_pool_physics.dart';
import 'pool_engine.dart';
import 'pool_match.dart';

class KivooAiDecision {
  const KivooAiDecision({
    required this.angle,
    required this.power,
    this.spin = const PoolSpin(),
    this.calledPocket,
    this.placeX,
    this.placeY,
  });

  final double angle;
  final double power;
  final PoolSpin spin;
  final int? calledPocket;
  final double? placeX;
  final double? placeY;
}

/// Trained 8-Ball & 9-Ball AI that uses ghost-ball geometry + 240Hz
/// [KivooPoolPhysics.simulate] verification so it plays smartly, avoids fouls,
/// places ball-in-hand behind easy pots, and calls pockets on the 8-ball.
class KivooPoolAi {
  static KivooAiDecision chooseShot({
    required List<PoolBall> balls,
    required String? group,
    required bool onEight,
    required bool isBreak,
    required bool isNineBall,
    required bool ballInHand,
    required PoolDifficulty difficulty,
    math.Random? random,
  }) {
    final math.Random rnd = random ?? math.Random();
    final PoolBall cue = balls.firstWhere(
      (b) => b.n == 0,
      orElse: () => PoolBall(n: 0, x: 25, y: 25),
    );

    // 1. Break shot: aim at apex ball 1 with high power
    if (isBreak) {
      final PoolBall apex = balls.firstWhere(
        (b) => b.n == 1 && b.onTable,
        orElse: () => cue,
      );
      final double angle = math.atan2(apex.y - cue.y, apex.x - cue.x);
      final double jitter = difficulty == PoolDifficulty.easy ? 0.04 : 0.012;
      return KivooAiDecision(
        angle: angle + (rnd.nextDouble() * 2 - 1) * jitter,
        power: 0.94,
      );
    }

    // 2. Collect legal target balls
    final List<PoolBall> targets = <PoolBall>[];
    if (isNineBall) {
      final int? low = poolNineBallLowest(balls);
      if (low != null) {
        targets.addAll(balls.where((b) => b.onTable && b.n == low));
      }
    } else {
      for (final PoolBall b in balls) {
        if (!b.onTable || b.n == 0) continue;
        if (onEight) {
          if (b.n == 8) targets.add(b);
        } else if (group == null) {
          if (b.n != 8) targets.add(b);
        } else if (poolGroupOfBall(b.n) == group) {
          targets.add(b);
        }
      }
    }

    if (targets.isEmpty) {
      return const KivooAiDecision(angle: 0, power: 0.5);
    }

    // 3. If ball-in-hand, find the cleanest spot behind a target aligned with a pocket
    double? bestPlaceX;
    double? bestPlaceY;
    List<PoolBall> workingBalls = balls;
    if (ballInHand) {
      final _Placement? p = _findBestBallInHand(balls, targets);
      if (p != null) {
        bestPlaceX = p.x;
        bestPlaceY = p.y;
        workingBalls = balls
            .map((b) => b.n == 0 ? PoolBall(n: 0, x: p.x, y: p.y) : b)
            .toList();
      }
    }

    final PoolBall activeCue = workingBalls.firstWhere((b) => b.n == 0);

    // 4. Generate candidate pocket shots ranked by cut angle & distance
    final List<_Candidate> candidates = <_Candidate>[];
    for (final PoolBall t in targets) {
      for (int pi = 0; pi < poolPockets.length; pi++) {
        final PoolPocket pk = poolPockets[pi];
        final double toPkX = pk.x - t.x;
        final double toPkY = pk.y - t.y;
        final double distToPk = math.sqrt(toPkX * toPkX + toPkY * toPkY);
        if (distToPk < 1e-3) continue;
        final double ux = toPkX / distToPk;
        final double uy = toPkY / distToPk;

        // Ghost cue ball position behind target ball
        final double gx = t.x - ux * (2 * poolBallRadius);
        final double gy = t.y - uy * (2 * poolBallRadius);
        if (gx < poolBallRadius ||
            gx > poolTableWidth - poolBallRadius ||
            gy < poolBallRadius ||
            gy > poolTableHeight - poolBallRadius) {
          continue;
        }

        final double toCueX = gx - activeCue.x;
        final double toCueY = gy - activeCue.y;
        final double distCue = math.sqrt(toCueX * toCueX + toCueY * toCueY);
        if (distCue < 1e-3) continue;

        final double cux = toCueX / distCue;
        final double cuy = toCueY / distCue;
        final double alignment = cux * ux + cuy * uy; // 1.0 = straight in
        if (alignment < 0.18) continue; // impossible extreme back-cut

        final double angle = math.atan2(toCueY, toCueX);
        final double power =
            (0.36 + (distCue + distToPk) / 170.0 + (1 - alignment) * 0.22)
                .clamp(0.35, 0.88);
        final double geomScore =
            alignment * 50.0 - distToPk * 0.25 - distCue * 0.15;
        candidates.add(
          _Candidate(
            angle: angle,
            power: power,
            pocketIndex: pi,
            geomScore: geomScore,
          ),
        );
      }
    }

    // Add direct safety/contact shots toward each target in case all pockets are blocked
    for (final PoolBall t in targets) {
      final double angle = math.atan2(t.y - activeCue.y, t.x - activeCue.x);
      candidates.add(
        _Candidate(
          angle: angle,
          power: 0.55,
          pocketIndex: 0,
          geomScore: -10.0,
        ),
      );
    }

    candidates.sort((a, b) => b.geomScore.compareTo(a.geomScore));

    // 5. Verify top candidates with real 240Hz physics simulation
    _Candidate best = candidates.first;
    double bestScore = -1e9;
    final int checks = math.min(candidates.length, 10);

    for (int i = 0; i < checks; i++) {
      final _Candidate c = candidates[i];
      final PoolSimResult sim = KivooPoolPhysics.simulate(
        workingBalls,
        angle: c.angle,
        power: c.power,
      ).sim;

      double score = c.geomScore * 0.2;
      if (sim.cuePocketed || sim.cueOffTable) score -= 500;
      if (sim.firstContact == null) {
        score -= 400;
      } else if (isNineBall) {
        final int? low = poolNineBallLowest(workingBalls);
        if (sim.firstContact != low) score -= 350;
        if (sim.pocketed.contains(9) && !sim.cuePocketed && sim.firstContact == low) {
          score += 500;
        }
        if (sim.pocketed.any((n) => n > 0) && !sim.cuePocketed && sim.firstContact == low) {
          score += 90;
        }
      } else {
        final PoolShotOutcome out = poolAnalyzeShot(
          shooterSeat: 1,
          shooterGroup: group,
          isBreak: false,
          shooterOnEight: onEight,
          sim: sim,
          calledPocket: onEight ? c.pocketIndex : null,
          callPocketRequired: onEight,
        );
        if (out.shooterWins) score += 500;
        if (out.shooterLoses) score -= 600;
        if (out.foul) score -= 300;
        if (out.shooterContinues) score += 120;
        if (!out.foul && sim.railAfterContact) score += 15;
      }

      if (score > bestScore) {
        bestScore = score;
        best = c;
      }
    }

    final double err = difficulty == PoolDifficulty.easy ? 0.038 : 0.007;
    final double finalAngle = best.angle + (rnd.nextDouble() * 2 - 1) * err;

    return KivooAiDecision(
      angle: finalAngle,
      power: best.power,
      calledPocket: (!isNineBall && onEight) ? best.pocketIndex : null,
      placeX: bestPlaceX,
      placeY: bestPlaceY,
    );
  }

  static _Placement? _findBestBallInHand(
    List<PoolBall> balls,
    List<PoolBall> targets,
  ) {
    bool isValid(double x, double y) {
      if (x < poolBallRadius ||
          x > poolTableWidth - poolBallRadius ||
          y < poolBallRadius ||
          y > poolTableHeight - poolBallRadius) {
        return false;
      }
      for (final PoolBall b in balls) {
        if (!b.onTable || b.n == 0) continue;
        final double dx = b.x - x;
        final double dy = b.y - y;
        if (dx * dx + dy * dy < (2.1 * poolBallRadius) * (2.1 * poolBallRadius)) {
          return false;
        }
      }
      return true;
    }

    for (final PoolBall t in targets) {
      for (final PoolPocket pk in poolPockets) {
        final double dx = pk.x - t.x;
        final double dy = pk.y - t.y;
        final double d = math.sqrt(dx * dx + dy * dy);
        if (d < 1e-3) continue;
        final double ux = dx / d;
        final double uy = dy / d;
        // Place cue ball 12 units straight behind the target ball
        final double px = t.x - ux * 12.0;
        final double py = t.y - uy * 12.0;
        if (isValid(px, py)) return _Placement(px, py);
      }
    }

    for (double x = 16; x <= 84; x += 8) {
      for (double y = 10; y <= 40; y += 8) {
        if (isValid(x, y)) return _Placement(x, y);
      }
    }
    return null;
  }
}

class _Candidate {
  const _Candidate({
    required this.angle,
    required this.power,
    required this.pocketIndex,
    required this.geomScore,
  });

  final double angle;
  final double power;
  final int pocketIndex;
  final double geomScore;
}

class _Placement {
  const _Placement(this.x, this.y);
  final double x;
  final double y;
}
