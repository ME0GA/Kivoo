// A small opponent for the Flame edition: pick a ball of its group that has a
// clear line to a pocket, aim at the ghost ball, and hit it hard enough to
// reach. When nothing is on, it rolls into the nearest of its own balls so
// the rack keeps moving.

import 'dart:math' as math;

import 'package:flame/components.dart' show Vector2;

import 'pool_flame_geometry.dart';
import 'pool_flame_world.dart';

class PoolFlameAiShot {
  const PoolFlameAiShot(this.angle, this.power);

  final double angle;
  final double power;
}

class PoolFlameAi {
  const PoolFlameAi._();

  /// [isMine] decides which balls the opponent is allowed to go for, and
  /// [tableOpen] lets it go for anything while the groups are undecided.
  static PoolFlameAiShot choose({
    required List<PoolFlameBall> balls,
    required PoolFlameBall cue,
    required bool Function(int number) isMine,
    required bool tableOpen,
  }) {
    final radius = PoolFlameGeometry.ballRadius;
    final clearance = PoolFlameGeometry.ballDiameter;

    PoolFlameAiShot? best;
    var bestScore = double.negativeInfinity;

    for (final ball in balls) {
      if (!ball.onTable || ball.number == 0 || ball.number == 8) continue;
      if (!tableOpen && !isMine(ball.number)) continue;
      for (var pocket = 0; pocket < PoolFlameGeometry.pockets.length; pocket++) {
        final pocketCenter = PoolFlameGeometry.worldOfPocket(pocket);
        final toPocket = Vector2(
          pocketCenter.x - ball.position.x,
          pocketCenter.y - ball.position.y,
        );
        final pocketDistance = toPocket.length;
        if (pocketDistance < radius) continue;
        final toPocketUnit = Vector2(
          toPocket.x / pocketDistance,
          toPocket.y / pocketDistance,
        );
        // Ghost ball: where the cue ball has to be to send the object ball
        // at the pocket.
        final ghost = Vector2(
          ball.position.x - toPocketUnit.x * clearance,
          ball.position.y - toPocketUnit.y * clearance,
        );
        final toGhost = Vector2(ghost.x - cue.position.x, ghost.y - cue.position.y);
        final cueDistance = toGhost.length;
        if (cueDistance < radius) continue;
        final cut = Vector2(
          ball.position.x - ghost.x,
          ball.position.y - ghost.y,
        ).normalized();
        final alignment = cut.x * toPocketUnit.x + cut.y * toPocketUnit.y;
        if (alignment < 0.2) continue;

        if (!_clearPath(
          from: cue.position,
          to: ghost,
          balls: balls,
          ignore: <int>{ball.number, 0},
        )) {
          continue;
        }
        if (!_clearPath(
          from: ball.position,
          to: pocketCenter,
          balls: balls,
          ignore: <int>{ball.number},
        )) {
          continue;
        }

        final score =
            alignment * 2.0 +
            1 / (1 + cueDistance / 20) +
            1 / (1 + pocketDistance / 30);
        if (score > bestScore) {
          bestScore = score;
          final angle = math.atan2(toGhost.y, toGhost.x);
          final power = (0.34 + (cueDistance + pocketDistance) / 190)
              .clamp(0.32, 0.88)
              .toDouble();
          best = PoolFlameAiShot(angle, power);
        }
      }
    }
    if (best != null) return best;

    // Nothing on: roll into the nearest ball of its own.
    PoolFlameBall? nearest;
    var nearestDistance = double.infinity;
    for (final ball in balls) {
      if (!ball.onTable || ball.number == 0) continue;
      if (!tableOpen && !isMine(ball.number) && ball.number != 8) continue;
      final distance = ball.position.distanceTo(cue.position);
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearest = ball;
      }
    }
    if (nearest == null) return const PoolFlameAiShot(0, 0);
    final direction = Vector2(
      nearest.position.x - cue.position.x,
      nearest.position.y - cue.position.y,
    );
    return PoolFlameAiShot(math.atan2(direction.y, direction.x), 0.55);
  }

  /// True when no ball outside [ignore] is within one ball diameter of the
  /// segment from [from] to [to].
  static bool _clearPath({
    required Vector2 from,
    required Vector2 to,
    required List<PoolFlameBall> balls,
    required Set<int> ignore,
  }) {
    for (final ball in balls) {
      if (!ball.onTable || ignore.contains(ball.number)) continue;
      if (_distanceToSegment(ball.position, from, to) <
          PoolFlameGeometry.ballDiameter) {
        return false;
      }
    }
    return true;
  }

  static double _distanceToSegment(Vector2 point, Vector2 from, Vector2 to) {
    final segment = Vector2(to.x - from.x, to.y - from.y);
    final length2 = segment.length2;
    if (length2 < 1e-9) return point.distanceTo(from);
    final toPoint = Vector2(point.x - from.x, point.y - from.y);
    final t = ((toPoint.x * segment.x + toPoint.y * segment.y) / length2)
        .clamp(0.0, 1.0)
        .toDouble();
    final closest = Vector2(from.x + segment.x * t, from.y + segment.y * t);
    return point.distanceTo(closest);
  }
}
