import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/pool/pool_engine.dart';

/// Forge2D-physics tests for the pool sim: these assert the behaviour
/// the Box2D migration must preserve (momentum, cushion bounce, pocket
/// capture, spin, break integrity). The rules tests live in
/// pool_engine_test.dart and are untouched.

/// A table with only the given balls (cue + the listed numbers at the
/// given spots), everything else pocketed. The cue ball starts at
/// ([cueX], [cueY]) — (20, 25) by default.
List<PoolBall> tableWith(
  Map<int, (double, double)> spots, {
  double cueX = 20,
  double cueY = 25,
}) {
  final balls = <PoolBall>[
    PoolBall(n: 0, x: cueX, y: cueY),
  ];
  for (var n = 1; n <= 15; n++) {
    final spot = spots[n];
    balls.add(
      spot == null
          ? PoolBall(n: n, x: 0, y: 0, pocketed: true)
          : PoolBall(n: n, x: spot.$1, y: spot.$2),
    );
  }
  return balls;
}

/// Velocity of ball [n] over the trajectory interval [from] -> [to]
/// (frames are 1/30 s apart).
(double, double) frameVelocity(
  PoolSimResult sim,
  int n,
  int from,
  int to,
) {
  final a = sim.trajectory[from][n];
  final b = sim.trajectory[to][n];
  return ((b[0] - a[0]) * poolTrajectoryFps, (b[1] - a[1]) * poolTrajectoryFps);
}

void main() {
  group('forge2d collision behaviour', () {
    test('ball-ball collision conserves momentum (equal masses)', () {
      // Cue ball dead-on into ball 1, 10 units ahead, at half power.
      final sim = poolSimulate(
        tableWith(<int, (double, double)>{1: (30, 25)}),
        angle: 0,
        power: 0.5,
      );
      expect(sim.firstContact, 1);
      // Find the first frame where ball 1 has moved: the collision
      // happened in the interval just before it.
      var k = -1;
      for (var i = 1; i < sim.trajectory.length; i++) {
        if (sim.trajectory[i][1][0] > 30.05) {
          k = i;
          break;
        }
      }
      expect(k, greaterThan(2));
      expect(k + 1, lessThan(sim.trajectory.length));
      // Momentum just before the hit (cue only) vs just after (both
      // balls, along +x). Friction over one 1/30 s frame costs well
      // under 1 unit/s, so the two must agree closely.
      final (bcx, bcy) = frameVelocity(sim, 0, k - 2, k - 1);
      final pBefore = math.sqrt(bcx * bcx + bcy * bcy);
      final (acx, acy) = frameVelocity(sim, 0, k, k + 1);
      final (a1x, a1y) = frameVelocity(sim, 1, k, k + 1);
      final pAfter =
          math.sqrt(acx * acx + acy * acy) +
          math.sqrt(a1x * a1x + a1y * a1y);
      expect(pBefore, greaterThan(20));
      // Tolerance is relative: at the stronger strike speed the
      // cloth drag over one sampled frame costs ~2.4 units/s.
      expect((pAfter - pBefore).abs(), lessThan(pBefore * 0.06));
      // Near head-on: the cue ball nearly stops, ball 1 carries the
      // momentum on.
      expect(
        math.sqrt(acx * acx + acy * acy),
        lessThan(pBefore * 0.2),
      );
      expect(math.sqrt(a1x * a1x + a1y * a1y), greaterThan(pBefore * 0.8));
    });

    test('cushion bounce mirrors the angle and keeps 0.84 of the normal speed', () {
      // Cue ball at 45 degrees up-right at the y = 0 cushion, no other
      // balls. Angle -pi/4 moves toward decreasing y: (20, 25) -> the
      // y = 0 wall at x ~= 44.
      final sim = poolSimulate(
        tableWith(<int, (double, double)>{}),
        angle: -math.pi / 4,
        power: 0.5,
      );
      expect(sim.balls.firstWhere((b) => b.n == 0).onTable, isTrue);
      // Frame where the cue ball is lowest (closest to the wall).
      var peak = 0;
      for (var i = 1; i < sim.trajectory.length; i++) {
        if (sim.trajectory[i][0][1] < sim.trajectory[peak][0][1]) {
          peak = i;
        }
      }
      expect(peak, greaterThan(2));
      expect(peak + 2, lessThan(sim.trajectory.length));
      // Incoming velocity (pure approach, iy < 0 toward the wall) vs
      // outgoing (pure rebound, oy > 0 away from it).
      final (ix, iy) = frameVelocity(sim, 0, peak - 2, peak - 1);
      final (ox, oy) = frameVelocity(sim, 0, peak + 1, peak + 2);
      expect(iy, lessThan(-10)); // moving into the cushion
      expect(oy, greaterThan(5)); // moving away from it
      expect(ox, greaterThan(10)); // still moving right
      // Normal speed kept ~= cushion restitution 0.84 (friction over
      // the two frames in between costs a little).
      final ratio = oy / -iy;
      expect(ratio, greaterThan(0.65));
      expect(ratio, lessThan(0.9));
      // Tangential speed is (nearly) untouched by the bounce.
      expect((ox - ix).abs(), lessThan(ix * 0.25 + 1));
      // Outgoing angle below the horizontal is atan(0.84) ~= 40 deg.
      final outAngle = math.atan2(oy, ox) * 180 / math.pi;
      expect(outAngle, greaterThan(32));
      expect(outAngle, lessThan(46));
    });

    test('pocket capture: dead-on drops, near-miss bounces off the rail', () {
      // Dead-on: ball 1 parked on the line to the side pocket mouth.
      final hit = poolSimulate(
        tableWith(<int, (double, double)>{1: (50, 4)}, cueX: 50, cueY: 25),
        angle: -math.pi / 2,
        power: 0.5,
      );
      expect(hit.pocketed, contains(1));
      // Near-miss: the same shot 3 units sideways — the ball's path
      // passes 3.0 from the side-pocket center, outside the 3.0
      // capture radius, so it must reach the y = 0 rail and bounce
      // back instead of dropping.
      final miss = poolSimulate(
        tableWith(<int, (double, double)>{1: (47, 6)}, cueX: 47, cueY: 25),
        angle: -math.pi / 2,
        power: 0.5,
      );
      final one = miss.balls.firstWhere((b) => b.n == 1);
      expect(miss.pocketed, isNot(contains(1)));
      expect(one.onTable, isTrue);
      var minY = double.infinity;
      for (final frame in miss.trajectory) {
        if (frame[1][1] < minY) minY = frame[1][1];
      }
      // It reached the pocket jaw / rail area (y ~= 2.2; the jaw
      // deflects it before the cushion face) and came back.
      expect(minY, lessThan(2.5));
      expect(one.y, greaterThan(minY + 0.5));
    });
  });

  group('forge2d spin behaviour', () {
    test('stun vs draw vs follow: cue-ball final positions order correctly', () {
      // Same dead-center hit on ball 1, only the top/back spin differs.
      // Measured (forge2d, stronger curve): stun ~30.0, draw
      // reaches the head cushion (min x ~1.5) and rebounds to
      // ~15.2, follow ~56.5.
      PoolSimResult shot(PoolSpin spin) => poolSimulate(
        tableWith(<int, (double, double)>{1: (30, 25)}),
        angle: 0,
        power: 0.5,
        spin: spin,
      );
      final stun = shot(const PoolSpin());
      final draw = shot(const PoolSpin(x: 0, y: -1));
      final follow = shot(const PoolSpin(x: 0, y: 1));
      final cueStun = stun.balls.firstWhere((b) => b.n == 0).x;
      final cueDraw = draw.balls.firstWhere((b) => b.n == 0).x;
      final cueFollow = follow.balls.firstWhere((b) => b.n == 0).x;
      // Draw pulls the cue ball back behind where it was struck
      // from — to the head cushion, so judge by trajectory minimum,
      // not the post-rebound final position.
      final cueDrawMin = draw.trajectory
          .map((f) => f[0][0])
          .reduce(math.min);
      expect(cueDrawMin, lessThan(10));
      // Stun stops near the contact point (~27.75).
      expect(cueStun, greaterThan(25));
      expect(cueStun, lessThan(35));
      // Follow runs on well past the contact point.
      expect(cueFollow, greaterThan(50));
      expect(cueDraw, lessThan(cueStun));
      expect(cueStun, lessThan(cueFollow));
    });
  });

  group('forge2d break integrity', () {
    test('a full break settles with no NaNs, no overlaps, all balls in or pocketed', () {
      for (final angle in <double>[-0.08, 0.0, 0.08]) {
        final sim = poolSimulate(
          poolRackedBalls(),
          angle: angle,
          power: 1,
        );
        expect(sim.simSeconds, lessThan(10));
        expect(sim.trajectory.length, lessThanOrEqualTo(poolMaxTrajectoryFrames));
        var onTable = 0;
        for (final b in sim.balls) {
          expect(b.x.isNaN, isFalse);
          expect(b.y.isNaN, isFalse);
          expect(b.vx.isNaN, isFalse);
          expect(b.vy.isNaN, isFalse);
          expect(b.speed.isNaN, isFalse);
          if (b.onTable) {
            onTable++;
            expect(b.x, greaterThanOrEqualTo(-0.05));
            expect(b.x, lessThanOrEqualTo(poolTableWidth + 0.05));
            expect(b.y, greaterThanOrEqualTo(-0.05));
            expect(b.y, lessThanOrEqualTo(poolTableHeight + 0.05));
            expect(b.speed, lessThan(poolStopSpeed + 0.01));
          }
        }
        // Nothing lost: every ball is on the table, pocketed, or jumped.
        expect(
          onTable + sim.pocketed.length + sim.jumped.length,
          16,
        );
        // No two balls on the table overlap (Box2D separation
        // tolerance 0.05).
        final on = sim.balls.where((b) => b.onTable).toList();
        for (var i = 0; i < on.length; i++) {
          for (var j = i + 1; j < on.length; j++) {
            final dx = on[i].x - on[j].x;
            final dy = on[i].y - on[j].y;
            expect(
              dx * dx + dy * dy,
              greaterThanOrEqualTo(
                (2 * poolBallRadius - 0.05) * (2 * poolBallRadius - 0.05),
              ),
            );
          }
        }
      }
    });

    test('the same shot simulates deterministically', () {
      final a = poolSimulate(poolRackedBalls(), angle: 0, power: 1);
      final b = poolSimulate(poolRackedBalls(), angle: 0, power: 1);
      expect(b.trajectory.length, a.trajectory.length);
      for (var i = 0; i < a.trajectory.length; i++) {
        for (var n = 0; n < 16; n++) {
          expect(b.trajectory[i][n][0], a.trajectory[i][n][0]);
          expect(b.trajectory[i][n][1], a.trajectory[i][n][1]);
        }
      }
      expect(b.pocketed, a.pocketed);
      expect(b.firstContact, a.firstContact);
    });
  });
}
