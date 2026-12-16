import 'dart:math' as math;

import 'pool_engine.dart';

enum KivooPoolSoundType { hit, clack, cushion, pocket }

class KivooPoolSoundEvent {
  const KivooPoolSoundEvent({
    required this.timeSeconds,
    required this.type,
    required this.volume,
  });

  final double timeSeconds;
  final KivooPoolSoundType type;
  final double volume;
}

class KivooPoolSimResult {
  const KivooPoolSimResult({
    required this.sim,
    required this.sounds,
  });

  final PoolSimResult sim;
  final List<KivooPoolSoundEvent> sounds;
}

class _DynBall {
  _DynBall(this.b);
  final PoolBall b;
  double wx = 0;
  double wy = 0;
  double wz = 0;
}

/// True 240Hz sub-stepped 2D billiards physics engine with zero velocity
/// threshold, multi-pass rack impulse propagation, cloth slip/roll friction,
/// cushion spin transfer, and exact timestamped sound events.
class KivooPoolPhysics {
  static const double _dt = 1.0 / 240.0;
  static const double _maxSpeed = 98.0;
  static const double _ballRestitution = 0.96;
  static const double _cushionRestitution = 0.80;
  static const double _clothFriction = 4.2;
  static const double _clothDrag = 0.58;
  static const double _stopSpeed = 0.16;

  static KivooPoolSimResult simulate(
    List<PoolBall> start, {
    required double angle,
    required double power,
    PoolSpin spin = const PoolSpin(),
  }) {
    final List<PoolBall> balls = start.map((b) => b.clone()).toList();
    final List<_DynBall> dyn = balls.map((b) => _DynBall(b)).toList();
    final List<KivooPoolSoundEvent> sounds = <KivooPoolSoundEvent>[];

    final _DynBall cue = dyn.firstWhere((d) => d.b.n == 0);
    final double p = power.clamp(0.05, 1.0);
    final double speed = p * _maxSpeed;
    final PoolSpin s = spin.clamped;

    cue.b.vx = math.cos(angle) * speed;
    cue.b.vy = math.sin(angle) * speed;
    final double spinTop =
        5 * s.y * poolSpinMaxOffset * speed / (2 * poolBallRadius);
    cue.wx = spinTop * -math.sin(angle);
    cue.wy = spinTop * math.cos(angle);
    cue.wz = -5 * s.x * poolSpinMaxOffset * speed / (2 * poolBallRadius);

    sounds.add(
      KivooPoolSoundEvent(
        timeSeconds: 0.0,
        type: KivooPoolSoundType.hit,
        volume: (0.35 + p * 0.65).clamp(0.2, 1.0),
      ),
    );

    final List<int> pocketed = <int>[];
    final List<int> pocketedPockets = <int>[];
    final List<int> jumped = <int>[];
    int? firstContact;
    bool railAfterContact = false;

    final List<List<List<double>>> trajectory = <List<List<double>>>[];
    void recordFrame() {
      trajectory.add(
        balls.map((b) => <double>[b.x, b.y]).toList(growable: false),
      );
    }

    recordFrame();

    const int maxSteps = 240 * 10; // 10s cap
    const int stepsPerSample = 4; // 240 / 4 = 60fps trajectory!
    double lastClackSound = -1.0;
    double lastCushionSound = -1.0;

    for (int step = 1; step <= maxSteps; step++) {
      final double t = step * _dt;

      // 1. Cloth friction & spin slip/roll integration
      bool anyMoving = false;
      for (final _DynBall d in dyn) {
        final PoolBall b = d.b;
        if (!b.onTable) continue;

        d.wz *= 1.0 - poolSpinDecay * _dt;
        double vx = b.vx;
        double vy = b.vy;
        double sp = math.sqrt(vx * vx + vy * vy);
        final double ux = vx - d.wy * poolBallRadius;
        final double uy = vy + d.wx * poolBallRadius;
        final double slip = math.sqrt(ux * ux + uy * uy);

        if (sp <= 0 && slip <= 0) continue;

        final double mag = _clothFriction + _clothDrag * sp;
        if (slip > 3.5 * mag * _dt) {
          final double ax = -mag * ux / slip;
          final double ay = -mag * uy / slip;
          vx += ax * _dt;
          vy += ay * _dt;
          d.wx += 5 / (2 * poolBallRadius) * ay * _dt;
          d.wy += -5 / (2 * poolBallRadius) * ax * _dt;
        } else {
          vx += (2.0 / 7.0) * ux;
          vy += (2.0 / 7.0) * uy;
          sp = math.sqrt(vx * vx + vy * vy);
          if (sp > 0) {
            final double sp2 = math.max(0.0, sp - mag * _dt);
            if (sp2 < _stopSpeed) {
              vx = 0;
              vy = 0;
            } else {
              final double k = sp2 / sp;
              vx *= k;
              vy *= k;
            }
          }
          d.wx = -vy / poolBallRadius;
          d.wy = vx / poolBallRadius;
        }

        b.vx = vx;
        b.vy = vy;
        b.x += vx * _dt;
        b.y += vy * _dt;

        if (b.vx != 0 || b.vy != 0) anyMoving = true;
      }

      // 2. Pocket capture checks
      for (final _DynBall d in dyn) {
        final PoolBall b = d.b;
        if (!b.onTable) continue;
        for (int pi = 0; pi < poolPockets.length; pi++) {
          final PoolPocket pk = poolPockets[pi];
          final double dx = b.x - pk.x;
          final double dy = b.y - pk.y;
          if (dx * dx + dy * dy <= pk.radius * pk.radius) {
            b.pocketed = true;
            b.vx = 0;
            b.vy = 0;
            b.x = pk.x;
            b.y = pk.y;
            pocketed.add(b.n);
            pocketedPockets.add(pi);
            sounds.add(
              KivooPoolSoundEvent(
                timeSeconds: t,
                type: KivooPoolSoundType.pocket,
                volume: 0.9,
              ),
            );
            break;
          }
        }
      }

      // 3. Cushion bounces (with pocket mouth openings)
      for (final _DynBall d in dyn) {
        final PoolBall b = d.b;
        if (!b.onTable) continue;
        bool nearSidePocket(double val, double target, double r) =>
            (val - target).abs() < r;

        // Left / Right cushions
        if (b.x < poolBallRadius) {
          if (!nearSidePocket(b.y, 0, poolPocketRadiusCorner) &&
              !nearSidePocket(b.y, poolTableHeight, poolPocketRadiusCorner)) {
            b.x = poolBallRadius;
            if (b.vx < 0) {
              final double impact = -b.vx;
              b.vx = impact * _cushionRestitution;
              b.vy += poolCushionSpin * d.wz * poolBallRadius;
              d.wz *= 1.0 - poolCushionSpin;
              if (firstContact != null) railAfterContact = true;
              if (impact > 2.5 && t - lastCushionSound > 0.04) {
                lastCushionSound = t;
                sounds.add(
                  KivooPoolSoundEvent(
                    timeSeconds: t,
                    type: KivooPoolSoundType.cushion,
                    volume: (impact / 40.0).clamp(0.15, 0.85),
                  ),
                );
              }
            }
          }
        } else if (b.x > poolTableWidth - poolBallRadius) {
          if (!nearSidePocket(b.y, 0, poolPocketRadiusCorner) &&
              !nearSidePocket(b.y, poolTableHeight, poolPocketRadiusCorner)) {
            b.x = poolTableWidth - poolBallRadius;
            if (b.vx > 0) {
              final double impact = b.vx;
              b.vx = -impact * _cushionRestitution;
              b.vy -= poolCushionSpin * d.wz * poolBallRadius;
              d.wz *= 1.0 - poolCushionSpin;
              if (firstContact != null) railAfterContact = true;
              if (impact > 2.5 && t - lastCushionSound > 0.04) {
                lastCushionSound = t;
                sounds.add(
                  KivooPoolSoundEvent(
                    timeSeconds: t,
                    type: KivooPoolSoundType.cushion,
                    volume: (impact / 40.0).clamp(0.15, 0.85),
                  ),
                );
              }
            }
          }
        }

        // Top / Bottom cushions
        if (b.y < poolBallRadius) {
          if (!nearSidePocket(b.x, 0, poolPocketRadiusCorner) &&
              !nearSidePocket(b.x, poolTableWidth / 2, poolPocketRadiusSide) &&
              !nearSidePocket(b.x, poolTableWidth, poolPocketRadiusCorner)) {
            b.y = poolBallRadius;
            if (b.vy < 0) {
              final double impact = -b.vy;
              b.vy = impact * _cushionRestitution;
              b.vx -= poolCushionSpin * d.wz * poolBallRadius;
              d.wz *= 1.0 - poolCushionSpin;
              if (firstContact != null) railAfterContact = true;
              if (impact > 2.5 && t - lastCushionSound > 0.04) {
                lastCushionSound = t;
                sounds.add(
                  KivooPoolSoundEvent(
                    timeSeconds: t,
                    type: KivooPoolSoundType.cushion,
                    volume: (impact / 40.0).clamp(0.15, 0.85),
                  ),
                );
              }
            }
          }
        } else if (b.y > poolTableHeight - poolBallRadius) {
          if (!nearSidePocket(b.x, 0, poolPocketRadiusCorner) &&
              !nearSidePocket(b.x, poolTableWidth / 2, poolPocketRadiusSide) &&
              !nearSidePocket(b.x, poolTableWidth, poolPocketRadiusCorner)) {
            b.y = poolTableHeight - poolBallRadius;
            if (b.vy > 0) {
              final double impact = b.vy;
              b.vy = -impact * _cushionRestitution;
              b.vx += poolCushionSpin * d.wz * poolBallRadius;
              d.wz *= 1.0 - poolCushionSpin;
              if (firstContact != null) railAfterContact = true;
              if (impact > 2.5 && t - lastCushionSound > 0.04) {
                lastCushionSound = t;
                sounds.add(
                  KivooPoolSoundEvent(
                    timeSeconds: t,
                    type: KivooPoolSoundType.cushion,
                    volume: (impact / 40.0).clamp(0.15, 0.85),
                  ),
                );
              }
            }
          }
        }
      }

      // 4. Multi-pass elastic ball-ball collisions (4 passes for crisp rack break!)
      const double minD = 2.0 * poolBallRadius;
      const double minD2 = minD * minD;
      for (int pass = 0; pass < 4; pass++) {
        for (int i = 0; i < dyn.length; i++) {
          final PoolBall a = dyn[i].b;
          if (!a.onTable) continue;
          for (int j = i + 1; j < dyn.length; j++) {
            final PoolBall b = dyn[j].b;
            if (!b.onTable) continue;
            final double dx = b.x - a.x;
            final double dy = b.y - a.y;
            final double d2 = dx * dx + dy * dy;
            if (d2 >= minD2 || d2 < 1e-12) continue;

            final double dist = math.sqrt(d2);
            final double nx = dx / dist;
            final double ny = dy / dist;

            // Positional separation
            final double overlap = (minD - dist) * 0.5;
            a.x -= nx * overlap;
            a.y -= ny * overlap;
            b.x += nx * overlap;
            b.y += ny * overlap;

            // Relative velocity along normal
            final double rvx = b.vx - a.vx;
            final double rvy = b.vy - a.vy;
            final double vn = rvx * nx + rvy * ny;
            if (vn < 0) {
              final double imp = -(1.0 + _ballRestitution) * vn * 0.5;
              a.vx -= imp * nx;
              a.vy -= imp * ny;
              b.vx += imp * nx;
              b.vy += imp * ny;

              // First contact tracking for foul rules
              if (firstContact == null && (a.n == 0 || b.n == 0)) {
                firstContact = a.n == 0 ? b.n : a.n;
              }

              // Spin throw on cue ball contact
              if (a.n == 0 || b.n == 0) {
                final _DynBall c = a.n == 0 ? dyn[i] : dyn[j];
                final _DynBall o = a.n == 0 ? dyn[j] : dyn[i];
                final double tx = -ny;
                final double ty = nx;
                final double throwV =
                    poolSpinThrow * c.wz * poolBallRadius;
                o.b.vx += tx * throwV;
                o.b.vy += ty * throwV;
                c.b.vx -= tx * throwV;
                c.b.vy -= ty * throwV;
                c.wx *= poolSpinKeepAfterContact;
                c.wy *= poolSpinKeepAfterContact;
                c.wz *= poolSpinKeepAfterContact;
              }

              final double impactSpeed = -vn;
              if (impactSpeed > 1.8 && t - lastClackSound > 0.025) {
                lastClackSound = t;
                sounds.add(
                  KivooPoolSoundEvent(
                    timeSeconds: t,
                    type: KivooPoolSoundType.clack,
                    volume: (impactSpeed / 55.0).clamp(0.15, 1.0),
                  ),
                );
              }
            }
          }
        }
      }

      if (step % stepsPerSample == 0) {
        recordFrame();
      }
      if (!anyMoving && step > 10) {
        break;
      }
    }

    if (trajectory.length < 2) {
      recordFrame();
    }

    return KivooPoolSimResult(
      sim: PoolSimResult(
        balls: balls,
        firstContact: firstContact,
        pocketed: pocketed,
        pocketedPockets: pocketedPockets,
        jumped: jumped,
        railAfterContact: railAfterContact,
        simSeconds: trajectory.length / 60.0,
        trajectory: trajectory,
      ),
      sounds: sounds,
    );
  }
}
