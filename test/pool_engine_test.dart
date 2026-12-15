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
      expect(
        eight.x,
        moreOrLessEquals(
          poolFootSpotX + 2 * poolBallRadius * math.sqrt(3) * poolRackGapFactor,
        ),
      );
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

    test('power curve: soft stays soft, top end hits harder', () {
      // Same bar, stronger effect (2026-12-15): gentle power strikes
      // at ~the old linear-112 speed, mid/top much harder.
      expect(poolCueSpeedForPower(0.1), moreOrLessEquals(11.3, epsilon: 0.3));
      expect(poolCueSpeedForPower(0.5), greaterThan(70));
      expect(poolCueSpeedForPower(1), poolMaxCueSpeed);
      expect(poolMaxCueSpeed, 160);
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
      // Stopping distance on the tuned cloth (friction 3.0 + drag
      // 0.52/s) from the stronger power curve's ~25 units/s at
      // power 0.2 is ~30 units.
      expect(cue.x, moreOrLessEquals(20 + 30, epsilon: 4));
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

  group('spin physics (real angular momentum)', () {
    test('follow runs the cue ball on past the contact point', () {
      // Dead-center hit, short approach (cue still sliding at contact,
      // so without spin it stops dead at the ghost-ball spot).
      final balls = tableWith(<int, (double, double)>{1: (30, 25)});
      final plain = poolSimulate(balls, angle: 0, power: 0.5);
      final follow = poolSimulate(
        balls,
        angle: 0,
        power: 0.5,
        spin: const PoolSpin(x: 0, y: 1),
      );
      final cuePlain = plain.balls.firstWhere((b) => b.n == 0);
      final cueFollow = follow.balls.firstWhere((b) => b.n == 0);
      // No spin: the cue stops just past the contact point (~27.75).
      expect(cuePlain.x, lessThan(33));
      // Full follow: the over-spinning cue ball runs on ~30 units
      // past the contact point.
      expect(cueFollow.x, greaterThan(45));
      expect(cueFollow.x, greaterThan(cuePlain.x + 10));
    });

    test('draw pulls the cue ball back behind the contact point', () {
      final balls = tableWith(<int, (double, double)>{1: (30, 25)});
      final plain = poolSimulate(balls, angle: 0, power: 0.5);
      final draw = poolSimulate(
        balls,
        angle: 0,
        power: 0.5,
        spin: const PoolSpin(x: 0, y: -1),
      );
      final cuePlain = plain.balls.firstWhere((b) => b.n == 0);
      final cueDraw = draw.balls.firstWhere((b) => b.n == 0);
      // No spin: the cue stops near the contact point.
      expect(cuePlain.x, greaterThan(25));
      // Full draw: the back-spinning cue ball comes back to the
      // head cushion (trajectory minimum x ~1.5, well behind where
      // it was struck from) and rebounds off it, so the FINAL x is
      // no longer the draw distance at this strike strength.
      final drawMinX = draw.trajectory
          .map((f) => f[0][0])
          .reduce(math.min);
      expect(drawMinX, lessThan(10));
      expect(cueDraw.x, lessThan(cuePlain.x - 10));
    });

    test('follow lengthens the roll on open felt', () {
      // No contact at all, low power so no cushion is involved.
      final balls = tableWith(<int, (double, double)>{});
      final plain = poolSimulate(balls, angle: 0, power: 0.3);
      final follow = poolSimulate(
        balls,
        angle: 0,
        power: 0.3,
        spin: const PoolSpin(x: 0, y: 1),
      );
      final cuePlain = plain.balls.firstWhere((b) => b.n == 0);
      final cueFollow = follow.balls.firstWhere((b) => b.n == 0);
      expect(cueFollow.x, greaterThan(cuePlain.x + 3));
    });

    test('a rolling cue ball follows through with no spin at all', () {
      // Long approach: the cue is rolling by the time it reaches ball
      // 1, so its roll spin carries it on past the contact point even
      // with zero english — the stun setups elsewhere exist for
      // exactly this reason.
      final balls = tableWith(<int, (double, double)>{1: (60, 25)});
      final sim = poolSimulate(balls, angle: 0, power: 0.5);
      final cue = sim.balls.firstWhere((b) => b.n == 0);
      expect(cue.x, greaterThan(65));
    });

    test('side spin changes the cushion rebound angle', () {
      // Straight at the right cushion, no other balls. Without spin
      // the cue comes straight back along y = 25.
      final shortTrip = tableWith(
        <int, (double, double)>{},
        cueX: 85,
        cueY: 25,
      );
      final plain = poolSimulate(shortTrip, angle: 0, power: 0.5);
      final spun = poolSimulate(
        shortTrip,
        angle: 0,
        power: 0.5,
        spin: const PoolSpin(x: 1, y: 0),
      );
      final cuePlain = plain.balls.firstWhere((b) => b.n == 0);
      final cueSpun = spun.balls.firstWhere((b) => b.n == 0);
      expect(cuePlain.y, moreOrLessEquals(25));
      // Right english kicks the rebound strongly sideways.
      expect((cueSpun.y - 25).abs(), greaterThan(10));
    });

    test('side spin decays over a long roll, so a late cushion feels less english', () {
      // Same right-cushion shot with right english, from a short
      // approach (85) and a long one (20). Both rebounds bend, but
      // the long roll has lost much of its spin by the time it gets
      // there.
      final shortTrip = tableWith(
        <int, (double, double)>{},
        cueX: 85,
        cueY: 25,
      );
      final longTrip = tableWith(
        <int, (double, double)>{},
        cueX: 20,
        cueY: 25,
      );
      // Power 0.4 on the stronger curve (~56 units/s, the old half
      // power): at 0.5 both rebounds now travel so far after the
      // cushion that final y no longer isolates spin decay.
      final shortSpun = poolSimulate(
        shortTrip,
        angle: 0,
        power: 0.4,
        spin: const PoolSpin(x: 1, y: 0),
      );
      final longSpun = poolSimulate(
        longTrip,
        angle: 0,
        power: 0.4,
        spin: const PoolSpin(x: 1, y: 0),
      );
      final shortY =
          shortSpun.balls.firstWhere((b) => b.n == 0).y;
      final longY = longSpun.balls.firstWhere((b) => b.n == 0).y;
      expect((shortY - 25).abs(), greaterThan(10));
      expect((longY - 25).abs(), greaterThan(1));
      expect((longY - 25).abs(), lessThan((shortY - 25).abs()));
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
      // Ball 1 parked at the side pocket mouth; cue taps it in from
      // below. The cue starts close (a stun shot): it is still sliding
      // at contact, so it stops dead instead of following through
      // into the pocket the way a rolling cue ball would.
      final balls = tableWith(
        <int, (double, double)>{1: (50, 4)},
        cueX: 50,
        cueY: 12,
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

    test('a legal pot on the break keeps the breaker at the table', () {
      // Rule: pot on a legal break and you shoot again, table still
      // open. The rack sim cannot be forced to drop a ball, so the sim
      // result is built by hand: cue hits ball 1, ball 3 drops, a rail
      // was hit after contact, no foul.
      final sim = poolSimulate(
        tableWith(<int, (double, double)>{1: (30, 25)}),
        angle: 0,
        power: 0.5,
      );
      final rigged = PoolSimResult(
        balls: sim.balls,
        firstContact: 1,
        pocketed: const <int>[3],
        jumped: const <int>[],
        railAfterContact: true,
        simSeconds: sim.simSeconds,
        trajectory: sim.trajectory,
        pocketedPockets: const <int>[1],
      );
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: null,
        isBreak: true,
        shooterOnEight: false,
        sim: rigged,
      );
      expect(out.foul, isFalse);
      expect(out.assignedGroup, isNull, reason: 'table stays open');
      expect(out.shooterContinues, isTrue, reason: 'shoot again on a break pot');
    });

    test('a dry break hands the table over', () {
      final sim = poolSimulate(
        tableWith(<int, (double, double)>{1: (30, 25)}),
        angle: 0,
        power: 0.5,
      );
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: null,
        isBreak: true,
        shooterOnEight: false,
        sim: sim,
      );
      expect(out.foul, isFalse);
      expect(out.shooterContinues, isFalse);
    });

    test('the opponent gets the other group', () {
      // Both seats, or the opponent stays on an open table: they could
      // legally hit any ball and be assigned the shooter's own group.
      final balls = tableWith(
        <int, (double, double)>{1: (50, 4)},
        cueX: 50,
        cueY: 12,
      );
      final sim = poolSimulate(balls, angle: -math.pi / 2, power: 0.35);
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: null,
        isBreak: false,
        shooterOnEight: false,
        sim: sim,
      );
      expect(out.assignedGroup, 'solids');
      expect(out.opponentGroup, 'stripes');
    });

    test('no group is handed to the opponent while the table is open', () {
      final balls = tableWith(<int, (double, double)>{1: (30, 25)});
      final sim = poolSimulate(balls, angle: 0, power: 0.5);
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: null,
        isBreak: false,
        shooterOnEight: false,
        sim: sim,
      );
      expect(out.assignedGroup, isNull);
      expect(out.opponentGroup, isNull);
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
      // Short stun approach, as above: the cue stops dead at contact
      // instead of following the 8 into the pocket.
      final balls = tableWith(
        <int, (double, double)>{8: (50, 4)},
        cueX: 50,
        cueY: 12,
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

    test('8 on the break WITH a scratch is a loss', () {
      // The break-eight win is a legal-break rule only. Potting the 8
      // on a foul shot is a loss, break included.
      final balls = tableWith(<int, (double, double)>{1: (30, 25)});
      final sim = poolSimulate(balls, angle: 0, power: 0.5);
      final rigged = PoolSimResult(
        balls: sim.balls.map(
          (b) => b.n == 0 ? (b..pocketed = true) : b,
        ).toList(),
        firstContact: 1,
        pocketed: const <int>[8],
        jumped: const <int>[],
        railAfterContact: true,
        simSeconds: sim.simSeconds,
        trajectory: sim.trajectory,
      );
      expect(rigged.cuePocketed, isTrue);
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: null,
        isBreak: true,
        shooterOnEight: false,
        sim: rigged,
      );
      expect(out.foul, isTrue);
      expect(out.foulReason, 'scratch');
      expect(out.shooterWins, isFalse);
      expect(out.shooterLoses, isTrue);
      expect(out.endReason, 'eight-foul');
    });

    test('8 on the break with a jumped object ball is a loss', () {
      final balls = tableWith(<int, (double, double)>{1: (30, 25)});
      final sim = poolSimulate(balls, angle: 0, power: 0.5);
      final rigged = PoolSimResult(
        balls: sim.balls,
        firstContact: 1,
        pocketed: const <int>[8],
        jumped: const <int>[4],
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
      expect(out.shooterWins, isFalse);
      expect(out.endReason, 'eight-foul');
    });
  });

  group('call pocket', () {
    /// A rigged sim: cue hits [first] first, [pocketed] drop into
    /// [pockets] in the same order, one rail after contact.
    PoolSimResult rigged({
      int first = 1,
      List<int> pocketed = const <int>[],
      List<int> pockets = const <int>[],
      List<int> jumped = const <int>[],
    }) {
      final sim = poolSimulate(
        tableWith(<int, (double, double)>{1: (30, 25)}),
        angle: 0,
        power: 0.5,
      );
      return PoolSimResult(
        balls: sim.balls,
        firstContact: first,
        pocketed: pocketed,
        jumped: jumped,
        railAfterContact: true,
        simSeconds: sim.simSeconds,
        trajectory: sim.trajectory,
        pocketedPockets: pockets,
      );
    }

    test('own ball in the called pocket passes the call', () {
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: 'solids',
        isBreak: false,
        shooterOnEight: false,
        sim: rigged(first: 3, pocketed: <int>[3], pockets: <int>[5]),
        calledPocket: 5,
        callPocketRequired: true,
      );
      expect(out.foul, isFalse);
      expect(out.shooterContinues, isTrue);
    });

    test('the opponent\'s ball in the called pocket is a wrong-pocket foul', () {
      // The call is ball and pocket. Ball 9 (a stripe) in the called
      // pocket does not satisfy a solids shooter's call, and must not
      // keep them at the table.
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: 'solids',
        isBreak: false,
        shooterOnEight: false,
        sim: rigged(first: 3, pocketed: <int>[3, 9], pockets: <int>[1, 5]),
        calledPocket: 5,
        callPocketRequired: true,
      );
      expect(out.foul, isTrue);
      expect(out.foulReason, 'wrong-pocket');
      expect(out.shooterContinues, isFalse);
    });

    test('nothing in the called pocket is a wrong-pocket foul', () {
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: 'solids',
        isBreak: false,
        shooterOnEight: false,
        sim: rigged(first: 3, pocketed: <int>[3], pockets: <int>[2]),
        calledPocket: 5,
        callPocketRequired: true,
      );
      expect(out.foul, isTrue);
      expect(out.foulReason, 'wrong-pocket');
    });

    test('no call sent is not adjudicated', () {
      final out = poolAnalyzeShot(
        shooterSeat: 0,
        shooterGroup: 'solids',
        isBreak: false,
        shooterOnEight: false,
        sim: rigged(first: 3, pocketed: <int>[3], pockets: <int>[2]),
        calledPocket: null,
        callPocketRequired: false,
      );
      expect(out.foul, isFalse);
      expect(out.shooterContinues, isTrue);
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
  group('nine ball', () {
    test('the rack is a diamond, 1 at the apex, 9 in the middle', () {
      final balls = poolRackedNineBall();
      expect(balls.first.n, 0, reason: 'the cue ball comes first');
      final objects = balls.where((b) => b.n != 0).toList();
      expect(objects.length, 9);
      expect(
        objects.map((b) => b.n).toList()..sort(),
        <int>[1, 2, 3, 4, 5, 6, 7, 8, 9],
      );
      final apex = objects.reduce((a, b) => a.x <= b.x ? a : b);
      expect(apex.n, 1);
      final nine = objects.firstWhere((b) => b.n == 9);
      expect(nine.y, closeTo(poolTableHeight / 2, 0.001));
      expect(
        nine.x,
        closeTo(apex.x + 2 * poolBallRadius * math.sqrt(3) * poolRackGapFactor, 0.001),
        reason: 'the 9 is the middle of the third row',
      );
      for (var i = 0; i < objects.length; i++) {
        for (var j = i + 1; j < objects.length; j++) {
          final dx = objects[i].x - objects[j].x;
          final dy = objects[i].y - objects[j].y;
          expect(
            math.sqrt(dx * dx + dy * dy),
            greaterThanOrEqualTo(2 * poolBallRadius - 0.001),
            reason: 'balls ${objects[i].n} and ${objects[j].n} overlap',
          );
        }
      }
    });

    test('the lowest ball left on the table is the one that counts', () {
      final racked = poolRackedNineBall();
      expect(poolNineBallLowest(racked), 1);
      final after = racked
          .where((b) => b.n == 0 || (b.n != 1 && b.n != 2))
          .toList();
      expect(poolNineBallLowest(after), 3);
      after.firstWhere((b) => b.n == 3).offTable = true;
      expect(poolNineBallLowest(after), 4, reason: 'off table is gone too');
      expect(
        poolNineBallLowest(<PoolBall>[PoolBall(n: 0, x: 20, y: 25)]),
        isNull,
        reason: 'the cue ball never counts, and a clear table is null',
      );
    });

    test('foul only when the first contact is not the lowest ball', () {
      expect(poolNineBallFoul(lowestBefore: 3, firstContact: 3), isNull);
      expect(poolNineBallFoul(lowestBefore: 1, firstContact: 1), isNull);
      expect(
        poolNineBallFoul(lowestBefore: 3, firstContact: 7),
        'wrong-ball',
      );
      expect(
        poolNineBallFoul(lowestBefore: 1, firstContact: 9),
        'wrong-ball',
      );
      expect(
        poolNineBallFoul(lowestBefore: 3, firstContact: null),
        isNull,
        reason: 'no contact is already a foul elsewhere',
      );
      expect(
        poolNineBallFoul(lowestBefore: null, firstContact: 5),
        isNull,
        reason: 'nothing left to judge against',
      );
    });
  });
}
