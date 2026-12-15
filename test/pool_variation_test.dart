import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/pool/pool_engine.dart';

void main() {
  group('seeded rack variation', () {
    test('same seed rebuilds the identical rack', () {
      final a = poolRackedBalls(seed: 12345);
      final b = poolRackedBalls(seed: 12345);
      for (var i = 0; i < a.length; i++) {
        expect(b[i].x, a[i].x);
        expect(b[i].y, a[i].y);
      }
      final n1 = poolRackedNineBall(seed: 777);
      final n2 = poolRackedNineBall(seed: 777);
      for (var i = 0; i < n1.length; i++) {
        expect(n2[i].x, n1[i].x);
        expect(n2[i].y, n1[i].y);
      }
    });

    test('different seeds rack differently, no seed is perfect', () {
      final perfect = poolRackedBalls();
      final a = poolRackedBalls(seed: 1);
      final b = poolRackedBalls(seed: 2);
      var aMoved = 0.0;
      var abDiff = 0.0;
      for (var i = 0; i < a.length; i++) {
        aMoved += (a[i].x - perfect[i].x).abs() +
            (a[i].y - perfect[i].y).abs();
        abDiff += (a[i].x - b[i].x).abs() + (a[i].y - b[i].y).abs();
      }
      expect(aMoved, greaterThan(0.1));
      expect(abDiff, greaterThan(0.1));
    });

    test('jitter never overlaps balls and stays near the spot', () {
      final perfect = poolRackedBalls();
      for (final seed in [1, 2, 3, 42, 99, 123456]) {
        final rack = poolRackedBalls(seed: seed);
        for (var i = 0; i < rack.length; i++) {
          final dx = rack[i].x - perfect[i].x;
          final dy = rack[i].y - perfect[i].y;
          expect(math.sqrt(dx * dx + dy * dy),
              lessThanOrEqualTo(poolRackJitter * 1.6 + 1e-9));
          for (var j = i + 1; j < rack.length; j++) {
            if (rack[i].n == 0 || rack[j].n == 0) continue;
            final ddx = rack[i].x - rack[j].x;
            final ddy = rack[i].y - rack[j].y;
            expect(math.sqrt(ddx * ddx + ddy * ddy),
                greaterThanOrEqualTo(2 * poolBallRadius));
          }
        }
      }
    });

    test('same seed break is identical, different seeds differ', () {
      final a = poolSimulate(poolRackedBalls(seed: 7),
          angle: 0, power: 1, variationSeed: 7);
      final b = poolSimulate(poolRackedBalls(seed: 7),
          angle: 0, power: 1, variationSeed: 7);
      final c = poolSimulate(poolRackedBalls(seed: 8),
          angle: 0, power: 1, variationSeed: 8);
      for (var i = 0; i < a.balls.length; i++) {
        expect(b.balls[i].x, a.balls[i].x);
        expect(b.balls[i].y, a.balls[i].y);
      }
      var diff = 0.0;
      for (var i = 0; i < a.balls.length; i++) {
        diff += (a.balls[i].x - c.balls[i].x).abs() +
            (a.balls[i].y - c.balls[i].y).abs();
      }
      expect(diff, greaterThan(5));
      expect(a.jumped, isEmpty);
      expect(c.jumped, isEmpty);
    });

    test('cloth factor is bounded and seed-stable', () {
      for (var n = 0; n <= 15; n++) {
        final f = poolClothFactor(999, n);
        expect(f, inInclusiveRange(1 - poolClothVariance, 1 + poolClothVariance));
        expect(poolClothFactor(999, n), f);
      }
      expect(poolClothFactor(null, 3), 1.0);
      expect(poolClothFactor(0, 3), 1.0);
    });

    test('seed from match id is stable and nonzero', () {
      expect(poolSeedFromString('match-abc'), poolSeedFromString('match-abc'));
      expect(poolSeedFromString('match-abc'),
          isNot(poolSeedFromString('match-abd')));
      expect(poolSeedFromString(''), isNot(0));
    });
  });

  group('contact friction throw', () {
    List<PoolBall> cutSetup() {
      const cut = 30 * math.pi / 180;
      return [
        PoolBall(n: 0, x: 20, y: 25 - 3 * math.sin(cut)),
        PoolBall(n: 1, x: 50, y: 25),
        for (var n = 2; n <= 15; n++)
          PoolBall(n: n, x: 5, y: 44, pocketed: true),
      ];
    }

    test('slow cut throws the object ball off the line of centres', () {
      final sim = poolSimulate(cutSetup(), angle: 0, power: 0.25);
      final obj = sim.balls[1];
      final dir = math.atan2(obj.y - 25, obj.x - 50) * 180 / math.pi;
      // Line of centres is 30 degrees; collision-induced throw pulls
      // the object ball toward the cue ball's travel direction.
      expect(dir, lessThan(29));
      expect(dir, greaterThan(24));
    });

    test('dead-centre hit still goes dead straight', () {
      final balls = [
        PoolBall(n: 0, x: 20, y: 25),
        PoolBall(n: 1, x: 50, y: 25),
        for (var n = 2; n <= 15; n++)
          PoolBall(n: n, x: 5, y: 44, pocketed: true),
      ];
      final sim = poolSimulate(balls, angle: 0, power: 0.5);
      expect(sim.balls[1].y, closeTo(25, 0.01));
      expect(sim.balls[0].y, closeTo(25, 0.01));
    });
  });
}
