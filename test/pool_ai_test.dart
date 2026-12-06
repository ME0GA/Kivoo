import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/pool/pool_ai.dart';
import 'package:kivoo/pool/pool_engine.dart';
import 'package:kivoo/pool/pool_match.dart';

/// Short straight-shot table: cue (75,8.33) -> ball 1 (85,5) ->
/// corner pocket (100,0). All three are collinear, so the ideal aim
/// is atan2(-3.33, 10) and the cut angle is zero. The shot is short
/// enough that the Normal AI's aim error still drops the ball.
List<PoolBall> straightTable() {
  final balls = <PoolBall>[
    PoolBall(n: 0, x: 75, y: 8.33),
    PoolBall(n: 1, x: 85, y: 5),
    PoolBall(n: 9, x: 80, y: 40),
  ];
  return balls;
}

void main() {
  group('poolChooseAiShot', () {
    test('break shot aims at the apex ball, full power', () {
      final balls = poolRackedBalls();
      final shot = poolChooseAiShot(
        balls: balls,
        group: null,
        onEight: false,
        isBreak: true,
        difficulty: PoolDifficulty.normal,
        random: math.Random(1),
      );
      // Apex ball 1 sits at the foot spot, straight ahead of the cue.
      expect(shot.angle, closeTo(0.0, 0.05));
      expect(shot.power, 0.95);
    });

    test('pockets the straight shot (solids)', () {
      final balls = straightTable();
      final shot = poolChooseAiShot(
        balls: balls,
        group: 'solids',
        onEight: false,
        isBreak: false,
        difficulty: PoolDifficulty.normal,
        random: math.Random(7),
      );
      final sim = poolSimulate(
        balls,
        angle: shot.angle,
        power: shot.power,
        spin: shot.spin,
      );
      expect(sim.pocketed, contains(1));
      expect(sim.firstContact, 1);
      expect(sim.cuePocketed, isFalse);
      expect(sim.eightPocketed, isFalse);
    });

    test('aim error is small for Normal, larger for Easy', () {
      final ideal = math.atan2(5 - 8.33, 85 - 75);
      final normal = poolChooseAiShot(
        balls: straightTable(),
        group: 'solids',
        onEight: false,
        isBreak: false,
        difficulty: PoolDifficulty.normal,
        random: math.Random(42),
      );
      final easy = poolChooseAiShot(
        balls: straightTable(),
        group: 'solids',
        onEight: false,
        isBreak: false,
        difficulty: PoolDifficulty.easy,
        random: math.Random(42),
      );
      expect((normal.angle - ideal).abs(), lessThanOrEqualTo(0.02));
      expect((easy.angle - ideal).abs(), lessThanOrEqualTo(0.06));
      expect(normal.power, inInclusiveRange(0.15, 1.0));
      expect(easy.power, inInclusiveRange(0.15, 1.0));
    });

    test('on the 8 it targets the 8-ball only', () {
      final balls = <PoolBall>[
        PoolBall(n: 0, x: 75, y: 8.33),
        PoolBall(n: 8, x: 85, y: 5),
        PoolBall(n: 2, x: 80, y: 40),
      ];
      final shot = poolChooseAiShot(
        balls: balls,
        group: 'stripes',
        onEight: true,
        isBreak: false,
        difficulty: PoolDifficulty.normal,
        random: math.Random(3),
      );
      final sim = poolSimulate(
        balls,
        angle: shot.angle,
        power: shot.power,
        spin: shot.spin,
      );
      expect(sim.pocketed, contains(8));
      expect(sim.firstContact, 8);
      expect(sim.cuePocketed, isFalse);
    });

    test('no target balls returns a soft safety shot', () {
      final balls = <PoolBall>[
        PoolBall(n: 0, x: 75, y: 8.33),
        PoolBall(n: 1, x: 85, y: 5),
      ];
      // Group stripes, but only a solid is on the table.
      final shot = poolChooseAiShot(
        balls: balls,
        group: 'stripes',
        onEight: false,
        isBreak: false,
        difficulty: PoolDifficulty.normal,
        random: math.Random(5),
      );
      expect(shot.angle, 0);
      expect(shot.power, 0.2);
    });
  });

  group('poolAiPlaceCue', () {
    test('uses the kitchen centre on a fresh rack', () {
      final balls = poolRackedBalls();
      final spot = poolAiPlaceCue(balls);
      expect(spot.x, poolHeadStringX);
      expect(spot.y, poolTableHeight / 2);
      expect(poolPlacementValid(balls, spot.x, spot.y), isTrue);
    });

    test('finds a legal spot when the kitchen centre is blocked', () {
      final balls = poolRackedBalls();
      balls.add(PoolBall(n: 0, x: poolHeadStringX, y: poolTableHeight / 2));
      final spot = poolAiPlaceCue(balls);
      expect(poolPlacementValid(balls, spot.x, spot.y), isTrue);
    });
  });
}
