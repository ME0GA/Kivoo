import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/pool/pool_engine.dart';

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

void main() {
  group('rack setup', () {
    test('16 balls, 8 in the center, corners one solid one stripe', () {
      final balls = poolRackedBalls();
      expect(balls.length, 16);
      expect(balls.map((b) => b.n).toSet(), {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15});
      // Apex ball 1 on the foot spot.
      final one = balls.firstWhere((b) => b.n == 1);
      expect(one.x, poolFootSpotX);
      expect(one.y, poolTableHeight / 2);
      // 8-ball in the center of the rack (row 2, middle).
      final eight = balls.firstWhere((b) => b.n == 8);
      expect(eight.x, moreOrLessEquals(poolFootSpotX + 2 * poolBallRadius * math.sqrt(3)));
      expect(eight.y, poolTableHeight / 2);
      // Corners: the two ends of the last row, one solid one stripe.
      final lastRow = balls
          .where((b) => b.x > poolFootSpotX + 3.5 * poolBallRadius * math.sqrt(3))
          .toList();
      expect(lastRow.length, 5);
      final cornerGroups = <String?>{
        poolGroupOfBall(lastRow.first.n),
        poolGroupOfBall(lastRow.last.n),
      };
      expect(cornerGroups, {'solids', 'stripes'});
      // Cue ball in the kitchen, behind the head string.
      final cue = balls.firstWhere((b) => b.n == 0);
      expect(cue.x, lessThan(poolHeadStringX));
      // No two balls overlap.
      for (var i = 0; i < balls.length; i++) {
        for (var j = i + 1; j < balls.length; j++) {
          final dx = balls[i].x - balls[j].x;
          final dy = balls[i].y - balls[j].y;
          expect(
            dx * dx + dy * dy,
            greaterThanOrEqualTo(4 * poolBallRadius * poolBallRadius - 0.001),
          );
        }
      }
    });
  });

  group('simulation', () {
    test('break sim sanity: balls scatter, settle, stay in bounds or pocketed', () {
      final sim = poolSimulate(
        poolRackedBalls(),
        angle: 0,
        power: 1,
      );
      // Something happened: the rack broke up.
      final moved = sim.balls.where((b) {
        final start = poolRackedBalls().firstWhere((s) => s.n == b.n);
        final dx = b.x - start.x;
        final dy = b.y - start.y;
        return dx * dx + dy * dy > 1;
      }).length;
      expect(moved, greaterThan(5));
      expect(sim.firstContact, isNotNull);
      expect(sim.simSeconds, lessThanOrEqualTo(poolMaxSimSeconds));
      // Tuning check: a hard break settles well inside the cap.
      expect(sim.simSeconds, lessThan(10));
      expect(sim.trajectory.length, lessThanOrEqualTo(poolMaxTrajectoryFrames));
      expect(sim.trajectory.length, greaterThan(10));
      for (final b in sim.balls) {
        if (b.onTable) {
          expect(b.x, greaterThanOrEqualTo(-poolBallRadius - 0.01));
          expect(b.x, lessThanOrEqualTo(poolTableWidth + poolBallRadius + 0.01));
          expect(b.y, greaterThanOrEqualTo(-poolBallRadius - 0.01));
          expect(b.y, lessThanOrEqualTo(poolTableHeight + poolBallRadius + 0.01));
          expect(b.speed, lessThan(poolStopSpeed + 0.01));
        }
      }
    });

    test('a soft shot with no contact stops where friction leaves it', () {
      // Empty table except the cue ball: shoot into open felt.
      final balls = tableWith(<int, (double, double)>{});
      final sim = poolSimulate(balls, angle: 0, power: 0.2);
      expect(sim.firstContact, isNull);
      final cue = sim.balls.firstWhere((b) => b.n == 0);
      expect(cue.x, greaterThan(20));
      expect(cue.x, lessThan(poolTableWidth - poolBallRadius + 0.01));
      expect(cue.speed, lessThan(poolStopSpeed + 0.01));
      // Stopping distance with base friction 1.6 + drag 0.30/s from
      // 14 units/s is ~24 units.
      expect(cue.x, moreOrLessEquals(20 + 24, epsilon: 4));
    });

    test('ball-ball collision transfers momentum (equal masses)', () {
      // Cue ball dead-on into ball 1, 10 units ahead.
      final balls = tableWith(<int, (double, double)>{1: (30, 25)});
      final sim = poolSimulate(balls, angle: 0, power: 0.5);
      expect(sim.firstContact, 1);
      final cue = sim.balls.firstWhere((b) => b.n == 0);
      final one = sim.balls.firstWhere((b) => b.n == 1);
      // Near head-on: the cue ball nearly stops, ball 1 carries on.
      expect(one.x, greaterThan(30));
      expect(cue.x, lessThan(one.x));
      expect(cue.speed, lessThan(one.speed + 1));
    });

    test('cushion bounce keeps the ball in and loses speed (restitution)', () {
      // Cue ball straight up at the top cushion, no other balls.
      final balls = tableWith(<int, (double, double)>{});
      final sim = poolSimulate(balls, angle: -math.pi / 2, power: 0.5);
      final cue = sim.balls.firstWhere((b) => b.n == 0);
      expect(cue.onTable, isTrue);
      expect(cue.y, greaterThanOrEqualTo(poolBallRadius - 0.01));
      expect(cue.y, lessThanOrEqualTo(poolTableHeight - poolBallRadius + 0.01));
      expect(cue.speed, lessThan(poolStopSpeed + 0.01));
    });

    test('pocket capture: corner and side pockets swallow a slow ball', () {
      // Cue ball straight into the top-left corner pocket.
      final balls = tableWith(<int, (double, double)>{});
      final sim = poolSimulate(
        balls,
        angle: math.atan2(-25, -20),
        power: 0.6,
      );
      expect(sim.balls.firstWhere((b) => b.n == 0).pocketed, isTrue);
      expect(sim.pocketed, contains(0));
      // Side pocket: ball 2 parked at the side pocket mouth, cue taps
      // it straight in from below.
      final balls2 = tableWith(
        <int, (double, double)>{2: (50, 4)},
        cueX: 50,
        cueY: 25,
      );
      final sim2 = poolSimulate(balls2, angle: -math.pi / 2, power: 0.35);
      expect(sim2.pocketed, contains(2));
    });

    test('friction stops every ball', () {
      final balls = tableWith(<int, (double, double)>{1: (30, 25), 9: (60, 30)});
      final sim = poolSimulate(balls, angle: 0, power: 0.8);
      for (final b in sim.balls) {
        if (b.onTable) expect(b.speed, lessThan(poolStopSpeed + 0.01));
      }
    });

    test('spin changes the cue ball path after contact', () {
      final balls = tableWith(<int, (double, double)>{1: (30, 25)});
      final plain = poolSimulate(balls, angle: 0, power: 0.5);
      final spun = poolSimulate(
        balls,
        angle: 0,
        power: 0.5,
        spin: const PoolSpin(x: 1, y: 0),
      );
      final cuePlain = plain.balls.firstWhere((b) => b.n == 0);
      final cueSpun = spun.balls.firstWhere((b) => b.n == 0);
      // Side spin deflects the cue ball sideways off the straight line.
      expect((cueSpun.y - 25).abs(), greaterThan((cuePlain.y - 25).abs() + 0.1));
    });
  });

  group('aim guide', () {
    test('finds the first ball, ghost circle and directions', () {
      final balls = tableWith(<int, (double, double)>{1: (30, 25), 2: (50, 25)});
      final guide = poolAimGuide(balls, 0);
      expect(guide.hitBall, 1);
      expect(guide.hitCushion, isFalse);
      expect(guide.ghostX, moreOrLessEquals(30 - 2 * poolBallRadius));
      expect(guide.ghostY, moreOrLessEquals(25));
      // Dead-on: the contacted ball goes straight, the cue stops.
      expect(guide.ballDirX, moreOrLessEquals(1.0));
      expect(guide.ballDirY, moreOrLessEquals(0.0));
      expect(guide.cueDirX, 0);
      expect(guide.cueDirY, 0);
    });

    test('reaches the cushion when no ball is in the way', () {
      final balls = tableWith(<int, (double, double)>{});
      final guide = poolAimGuide(balls, 0);
      expect(guide.hitBall, isNull);
      expect(guide.hitCushion, isTrue);
      expect(guide.wallX, moreOrLessEquals(poolTableWidth - poolBallRadius));
    });
  });

  group('foul detection', () {
    test('scratch: cue ball pocketed is a foul', () {
      // Cue ball straight into the corner pocket, touching nothing.
      final scratchBalls = tableWith(<int, (double, double)>{});
      final scratch = poolSimulate(
        scratchBalls,
        angle: math.atan2(-25, -20),
        power: 0.6,
      );
      expect(scratch.cuePocketed, isTrue);
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: 'solids',
        isBreak: false,
        shooterOnEight: false,
        sim: scratch,
      );
      expect(out.foul, isTrue);
      expect(out.foulReason, 'scratch');
    });

    test('wrong ball first is a foul', () {
      final balls = tableWith(<int, (double, double)>{9: (30, 25), 1: (60, 25)});
      final sim = poolSimulate(balls, angle: 0, power: 0.5);
      expect(sim.firstContact, 9);
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: 'solids',
        isBreak: false,
        shooterOnEight: false,
        sim: sim,
      );
      expect(out.foul, isTrue);
      expect(out.foulReason, 'wrong-ball-first');
    });

    test('no rail after contact is a foul', () {
      // Gentle tap: cue kisses ball 1, nothing reaches a rail or drops.
      final balls = tableWith(<int, (double, double)>{1: (23, 25)});
      final sim = poolSimulate(balls, angle: 0, power: 0.06);
      expect(sim.firstContact, 1);
      expect(sim.pocketed, isEmpty);
      expect(sim.railAfterContact, isFalse);
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: 'solids',
        isBreak: false,
        shooterOnEight: false,
        sim: sim,
      );
      expect(out.foul, isTrue);
      expect(out.foulReason, 'no-rail');
    });

    test('no contact at all is a foul', () {
      final balls = tableWith(<int, (double, double)>{});
      final sim = poolSimulate(balls, angle: 0, power: 0.2);
      expect(sim.firstContact, isNull);
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: 'solids',
        isBreak: false,
        shooterOnEight: false,
        sim: sim,
      );
      expect(out.foul, isTrue);
      expect(out.foulReason, 'no-contact');
    });

    test('a rail after contact clears the no-rail foul', () {
      final balls = tableWith(<int, (double, double)>{1: (30, 25)});
      final sim = poolSimulate(balls, angle: 0, power: 0.5);
      expect(sim.firstContact, 1);
      expect(sim.railAfterContact, isTrue);
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: 'solids',
        isBreak: false,
        shooterOnEight: false,
        sim: sim,
      );
      expect(out.foul, isFalse);
    });

    test('hitting the 8 first on an open table is a foul', () {
      final balls = tableWith(<int, (double, double)>{8: (30, 25)});
      final sim = poolSimulate(balls, angle: 0, power: 0.5);
      expect(sim.firstContact, 8);
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: null,
        isBreak: false,
        shooterOnEight: false,
        sim: sim,
      );
      expect(out.foul, isTrue);
      expect(out.foulReason, 'wrong-ball-first');
    });
  });

  group('group assignment', () {
    test('open table: legally pocketing a solid assigns solids', () {
      // Ball 1 parked at the side pocket mouth; cue taps it in from below.
      final balls = tableWith(
        <int, (double, double)>{1: (50, 4)},
        cueX: 50,
        cueY: 25,
      );
      final sim = poolSimulate(balls, angle: -math.pi / 2, power: 0.35);
      expect(sim.pocketed, contains(1));
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: null,
        isBreak: false,
        shooterOnEight: false,
        sim: sim,
      );
      expect(out.foul, isFalse);
      expect(out.assignedGroup, 'solids');
      expect(out.shooterContinues, isTrue);
    });

    test('break pockets do NOT assign groups', () {
      final sim = poolSimulate(
        poolRackedBalls(),
        angle: 0,
        power: 1,
      );
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: null,
        isBreak: true,
        shooterOnEight: false,
        sim: sim,
      );
      expect(out.assignedGroup, isNull);
    });

    test('pocketing nothing (no foul) does not continue the turn', () {
      final balls = tableWith(<int, (double, double)>{1: (30, 25)});
      final sim = poolSimulate(balls, angle: 0, power: 0.5);
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: 'solids',
        isBreak: false,
        shooterOnEight: false,
        sim: sim,
      );
      expect(out.foul, isFalse);
      expect(out.shooterContinues, isFalse);
    });
  });

  group('8-ball win/lose', () {
    test('legal 8 while on the 8 is a win', () {
      // Only the 8 and the cue ball left; 8 at the side pocket mouth.
      final balls = tableWith(
        <int, (double, double)>{8: (50, 4)},
        cueX: 50,
        cueY: 25,
      );
      final sim = poolSimulate(balls, angle: -math.pi / 2, power: 0.35);
      expect(sim.pocketed, contains(8));
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: 'solids',
        isBreak: false,
        shooterOnEight: true,
        sim: sim,
      );
      expect(out.shooterWins, isTrue);
      expect(out.endReason, 'eight');
    });

    test('early 8 is a loss', () {
      // Combination: the cue legally hits solid 1 first, ball 1 knocks
      // the 8 into the side pocket while solids are still on the table.
      final balls = tableWith(
        <int, (double, double)>{8: (50, 4), 1: (50, 15)},
        cueX: 50,
        cueY: 25,
      );
      final sim = poolSimulate(balls, angle: -math.pi / 2, power: 0.35);
      expect(sim.firstContact, 1);
      expect(sim.pocketed, contains(8));
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: 'solids',
        isBreak: false,
        shooterOnEight: false,
        sim: sim,
      );
      expect(out.shooterLoses, isTrue);
      expect(out.endReason, 'early-eight');
    });

    test('8 plus scratch is a loss', () {
      // Cue behind the 8 on the line to the corner pocket, with follow
      // spin so the cue ball runs on into the pocket after the 8 drops.
      final balls = tableWith(
        <int, (double, double)>{8: (5, 6.25)},
        cueX: 10,
        cueY: 12.5,
      );
      final sim = poolSimulate(
        balls,
        angle: math.atan2(-25, -20),
        power: 0.5,
        spin: const PoolSpin(x: 0, y: 1),
      );
      expect(sim.pocketed, contains(8));
      expect(sim.cuePocketed, isTrue);
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: 'solids',
        isBreak: false,
        shooterOnEight: true,
        sim: sim,
      );
      expect(out.shooterLoses, isTrue);
      expect(out.endReason, 'eight-foul');
      expect(out.foulReason, 'scratch');
    });

    test('8 on the break is a win', () {
      // A rack sim cannot be forced to drop the 8; build the sim
      // result by hand instead: cue contacts ball 1, 8 drops.
      final balls = tableWith(<int, (double, double)>{1: (30, 25)});
      final sim = poolSimulate(balls, angle: 0, power: 0.5);
      final rigged = PoolSimResult(
        balls: sim.balls,
        firstContact: 1,
        pocketed: const <int>[8],
        jumped: const <int>[],
        railAfterContact: true,
        simSeconds: sim.simSeconds,
        trajectory: sim.trajectory,
      );
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: null,
        isBreak: true,
        shooterOnEight: false,
        sim: rigged,
      );
      expect(out.shooterWins, isTrue);
      expect(out.endReason, 'break-eight');
    });
  });

  group('ball in hand', () {
    test('placement validation: overlap and pocket rejected, open felt ok', () {
      final balls = tableWith(<int, (double, double)>{1: (50, 25)});
      expect(poolPlacementValid(balls, 50, 25), isFalse); // on ball 1
      expect(poolPlacementValid(balls, 51, 25), isFalse); // overlapping
      expect(poolPlacementValid(balls, 50, 30), isTrue); // clear felt
      expect(poolPlacementValid(balls, 1, 1), isFalse); // in the corner pocket
      expect(poolPlacementValid(balls, 50, 1), isFalse); // in the side pocket
      expect(poolPlacementValid(balls, 0.5, 25), isFalse); // off the felt
      expect(poolPlacementValid(balls, 50, 4.5), isTrue); // near a pocket mouth is fine
    });

    test('on the 8 is true only when the whole group is down', () {
      final balls = tableWith(<int, (double, double)>{1: (50, 25)});
      expect(
        poolIsOnEight(group: 'solids', balls: balls),
        isFalse,
      );
      final cleared = tableWith(<int, (double, double)>{9: (50, 25)});
      expect(poolIsOnEight(group: 'solids', balls: cleared), isTrue);
      expect(poolIsOnEight(group: null, balls: cleared), isFalse);
    });
  });
}
