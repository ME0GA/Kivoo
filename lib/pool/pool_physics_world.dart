// 8 Ball Pool physics on forge2d (Box2D) — pure Dart, no Flutter
// imports, so this file is unit-testable on its own. [poolSimulate] in
// pool_engine.dart delegates to [PoolPhysicsWorld.simulate]; the public
// API, the rules in [poolAnalyzeShot] and the aim guide are untouched.
//
// WHAT FORGE2D DOES NATIVELY
// - Ball-ball collisions: equal-mass circle bodies (radius
//   [poolBallRadius]) with restitution [poolBallRestitution] (0.96).
//   Box2D resolves the impulse and the positional separation, including
//   the multi-ball shock through the rack on the break.
// - Cushion bounces: static edge walls with a gap at every pocket
//   mouth (exactly the old near-pocket rule). Box2D reflects the ball.
// - Pocket capture: sensor bodies at the six pockets + a contact
//   listener (see [_PoolContactListener]).
// - Side spin (english, wz): a real body angular velocity. With zero
//   contact friction it does NOT deflect the ball by itself — exactly
//   like real top-down 2D physics.
// - Trajectory integration at the fixed 1/120 timestep.
//
// WHAT IS LAYERED ON TOP (same math as the old hand-rolled sim, so the
// feel is unchanged)
// - Cloth friction + rolling: Box2D has no rolling friction, so every
//   step applies the old slip/roll model to each ball's velocity
//   (deceleration [poolFriction] + [poolDrag], slip velocity
//   u = v + ω × (0, 0, -R), torque toward rolling, spin locked to the
//   roll once the slip is gone). A spinless shot behaves exactly as
//   before.
// - Top/back spin (follow/draw, wx/wy): a 2D top-down world has no
//   axis for it, so wx/wy live in [_SimBall] and act through the same
//   slip model — follow over-spins the cue ball forward after contact,
//   draw drags it back. This is the old engine's model, unchanged.
// - Cushion restitution: forge2d mixes restitution by MAX, so a ball
//   (0.96) on a wall (0.72) would bounce at 0.96. The listener records
//   the incoming normal speed at each wall hit and the step corrects
//   the outgoing normal speed to 0.72 × incoming after the step.
// - Spin throw at ball-ball contact ([poolSpinThrow]) and cushion spin
//   transfer ([poolCushionSpin]): Box2D has no spin coupling with
//   zero friction, so both are applied after the step from the contact
//   events, with the same formulas and signs as the old sim.
// - Side-spin decay ([poolSpinDecay]) and the 0.9 spin keep after a
//   ball-ball contact: applied in the same places as before.
//
// flame has NO runtime role here: the sim runs synchronously inside
// [poolSimulate] (no live game loop), so nothing in this file imports
// flame. flame is a dependency only because the pool brief requires
// it in pubspec.

import 'dart:math' as math;

import 'package:forge2d/forge2d.dart';

import 'pool_engine.dart';

/// Tag on a wall fixture: the wall's inward normal (pointing from the
/// wall into the table).
class _WallTag {
  const _WallTag(this.nx, this.ny);
  final double nx;
  final double ny;
}

/// Tag on a pocket sensor fixture: the index into [poolPockets].
class _PocketTag {
  const _PocketTag(this.index);
  final int index;
}

/// One ball inside the world: its [PoolBall] state, its Box2D body
/// (null when the ball starts pocketed / off the table), and its spin
/// state. [wx]/[wy] are top/back spin (about the horizontal axes) and
/// [wz] is side spin (about the vertical axis) — the same convention as
/// [PoolBall]. Only the cue ball ever carries spin.
class _SimBall {
  _SimBall(this.ball, this.body);

  final PoolBall ball;
  final Body? body;
  double wx = 0;
  double wy = 0;
  double wz = 0;
}

/// A ball-wall hit recorded during a step: the ball, the wall's inward
/// normal, the speed it was moving into the wall, and the step it
/// happened on.
class _WallHit {
  _WallHit(this.ball, this.nx, this.ny, this.incoming, this.step);

  final _SimBall ball;
  final double nx;
  final double ny;
  final double incoming;
  final int step;
}

/// A cue-ball / object-ball contact recorded during a step.
class _CueContact {
  _CueContact(this.cue, this.other);

  final _SimBall cue;
  final _SimBall other;
}

/// A ball entering a pocket sensor during a step.
class _PocketCapture {
  _PocketCapture(this.ball, this.pocket);

  final _SimBall ball;
  final int pocket;
}

/// Collects contact events during one [World.stepDt]. Nothing is
/// created or destroyed in here (Box2D forbids it mid-step); the world
/// applies the events after the step returns.
class _PoolContactListener extends ContactListener {
  /// Step index the world sets before each [World.stepDt].
  int step = 0;

  /// First ball the cue ball contacted (null until it happens), and
  /// the step it happened on.
  int? firstContact;
  int firstContactStep = -1;

  final List<_WallHit> wallHits = <_WallHit>[];
  final List<_CueContact> cueContacts = <_CueContact>[];
  final List<_PocketCapture> pocketCaptures = <_PocketCapture>[];

  void clear() {
    wallHits.clear();
    cueContacts.clear();
    pocketCaptures.clear();
  }

  @override
  void beginContact(Contact contact) {
    final fa = contact.fixtureA;
    final fb = contact.fixtureB;
    final tagA = fa.userData;
    final tagB = fb.userData;

    // Pocket sensor: capture when the ball center comes within the
    // pocket radius (sensor radius + ball radius == pocket radius).
    if (tagA is _PocketTag || tagB is _PocketTag) {
      final tag = tagA is _PocketTag ? tagA : tagB as _PocketTag;
      final otherFixture = tagA is _PocketTag ? fb : fa;
      final simBall = otherFixture.body.userData as _SimBall?;
      if (simBall != null && simBall.ball.onTable) {
        pocketCaptures.add(_PocketCapture(simBall, tag.index));
      }
      return;
    }

    // Cushion: record the hit with the speed into the wall.
    if (tagA is _WallTag || tagB is _WallTag) {
      final tag = tagA is _WallTag ? tagA : tagB as _WallTag;
      final otherFixture = tagA is _WallTag ? fb : fa;
      final simBall = otherFixture.body.userData as _SimBall?;
      if (simBall != null) {
        final v = simBall.body!.linearVelocity;
        final intoWall = -(v.x * tag.nx + v.y * tag.ny);
        if (intoWall > 0) {
          wallHits.add(
            _WallHit(simBall, tag.nx, tag.ny, intoWall, step),
          );
        }
      }
      return;
    }

    // Ball-ball: only an approaching contact counts, and only the cue
    // ball's contacts matter (first contact + spin throw).
    final ballA = fa.body.userData as _SimBall?;
    final ballB = fb.body.userData as _SimBall?;
    if (ballA == null || ballB == null) return;
    final pa = ballA.body!.position;
    final pb = ballB.body!.position;
    var nx = pb.x - pa.x;
    var ny = pb.y - pa.y;
    final d = math.sqrt(nx * nx + ny * ny);
    if (d == 0) return;
    nx /= d;
    ny /= d;
    final va = ballA.body!.linearVelocity;
    final vb = ballB.body!.linearVelocity;
    final rvn = (vb.x - va.x) * nx + (vb.y - va.y) * ny;
    if (rvn >= 0) return;
    if (ballA.ball.n == 0 || ballB.ball.n == 0) {
      final cue = ballA.ball.n == 0 ? ballA : ballB;
      final other = cue == ballA ? ballB : ballA;
      if (firstContact == null) {
        firstContact = other.ball.n;
        firstContactStep = step;
      }
      cueContacts.add(_CueContact(cue, other));
    }
  }
}

/// One shot's forge2d world: table, pockets, balls, and the layered
/// spin/cloth model. Built fresh per shot (cheap: 16 bodies + walls)
/// and thrown away when the shot settles.
class PoolPhysicsWorld {
  PoolPhysicsWorld._(
    this._world,
    this._balls,
    this._sims,
    this._listener, {
    required this.friction,
    required this.drag,
    required this.maxCueSpeed,
  });

  final World _world;
  final double friction;
  final double drag;
  final double maxCueSpeed;

  /// Final ball states, same order as the input (cue first, then 1-15).
  final List<PoolBall> _balls;

  /// Per-ball sim state, parallel to [_balls]; null for balls that
  /// start pocketed / off the table (they get no body).
  final List<_SimBall?> _sims;

  final _PoolContactListener _listener;

  _SimBall? get _cueSim {
    for (final s in _sims) {
      if (s != null && s.ball.n == 0) return s;
    }
    return null;
  }

  /// Builds the world from [start] (ball-number order, cue first),
  /// strikes the cue ball along [angle] at [power] 0..1 with [spin],
  /// steps it synchronously at [poolTimeStep] and returns the same
  /// [PoolSimResult] shape [poolSimulate] always returned.
  static PoolSimResult simulate(
    List<PoolBall> start, {
    required double angle,
    required double power,
    PoolSpin spin = const PoolSpin(),
    double friction = poolFriction,
    double drag = poolDrag,
    double maxCueSpeed = poolMaxCueSpeed,
  }) {
    final world = PoolPhysicsWorld._build(
      start,
      friction: friction,
      drag: drag,
      maxCueSpeed: maxCueSpeed,
    );
    world._strike(angle, power, spin);
    return world._run();
  }

  static PoolPhysicsWorld _build(
    List<PoolBall> start, {
    required double friction,
    required double drag,
    required double maxCueSpeed,
  }) {
    final world = World(Vector2.zero());
    final listener = _PoolContactListener();
    world.setContactListener(listener);

    // Cushions: each wall is two edge segments with a gap at every
    // pocket mouth — the gap is exactly the pocket radius on each side
    // of the pocket center, i.e. the old near-pocket rule. A ball can
    // only drop where a gap is.
    final wallBody = world.createBody(BodyDef(type: BodyType.static));
    void wall(
      double x1,
      double y1,
      double x2,
      double y2,
      double nx,
      double ny,
    ) {
      final edge = EdgeShape()..set(Vector2(x1, y1), Vector2(x2, y2));
      wallBody.createFixture(
        FixtureDef(
          edge,
          // Restitution is documented here, but forge2d mixes it by
          // MAX, so Box2D bounces the ball at 0.96 and the step
          // corrects the outgoing normal speed to 0.72 x incoming.
          restitution: poolCushionRestitution,
          userData: _WallTag(nx, ny),
        ),
      );
    }

    final w = poolTableWidth;
    final h = poolTableHeight;
    final rc = poolPocketRadiusCorner;
    final rs = poolPocketRadiusSide;
    // Bottom (y = 0) and top (y = h): pockets at the corners and the
    // side middle (x = w / 2).
    wall(rc, 0, w / 2 - rs, 0, 0, 1);
    wall(w / 2 + rs, 0, w - rc, 0, 0, 1);
    wall(rc, h, w / 2 - rs, h, 0, -1);
    wall(w / 2 + rs, h, w - rc, h, 0, -1);
    // Left (x = 0) and right (x = w): pockets ONLY at the corners —
    // there is no side pocket on these walls, so each is one segment.
    wall(0, rc, 0, h - rc, 1, 0);
    wall(w, rc, w, h - rc, -1, 0);

    // Pocket sensors: a sensor circle whose radius + the ball radius
    // equals the pocket capture radius, so contact fires exactly when
    // the ball center comes within the pocket radius — the old
    // capture condition.
    for (var i = 0; i < poolPockets.length; i++) {
      final p = poolPockets[i];
      final sensorBody = world.createBody(
        BodyDef(type: BodyType.static, position: Vector2(p.x, p.y)),
      );
      sensorBody.createFixture(
        FixtureDef(
          CircleShape(radius: p.radius - poolBallRadius),
          isSensor: true,
          userData: _PocketTag(i),
        ),
      );
    }

    // Balls: equal-mass circles (density 1). No Box2D friction —
    // tangential effects come only from the layered spin model — and
    // no sleep (the sim steps every ball explicitly).
    final balls = start.map((b) => b.clone()).toList();
    final sims = <_SimBall?>[];
    for (final b in balls) {
      if (!b.onTable) {
        sims.add(null);
        continue;
      }
      final body = world.createBody(
        BodyDef(
          type: BodyType.dynamic,
          position: Vector2(b.x, b.y),
          linearVelocity: Vector2(b.vx, b.vy),
          allowSleep: false,
        ),
      );
      body.createFixture(
        FixtureDef(
          CircleShape(radius: poolBallRadius),
          restitution: poolBallRestitution,
          friction: 0,
          density: 1,
        ),
      );
      final sim = _SimBall(b, body);
      sim.wx = b.wx;
      sim.wy = b.wy;
      sim.wz = b.wz;
      body.userData = sim;
      sims.add(sim);
    }
    return PoolPhysicsWorld._(
      world,
      balls,
      sims,
      listener,
      friction: friction,
      drag: drag,
      maxCueSpeed: maxCueSpeed,
    );
  }

  /// Strikes the cue ball: same velocity and strike-spin formulas as
  /// the old sim (solid-sphere inertia, tip offset
  /// [poolSpinMaxOffset] of the radius at full spin).
  void _strike(double angle, double power, PoolSpin spin) {
    final cue = _cueSim;
    if (cue == null || cue.body == null) return;
    final s = spin.clamped;
    final speed = power.clamp(0.0, 1.0) * maxCueSpeed;
    cue.body!.linearVelocity =
        Vector2(math.cos(angle) * speed, math.sin(angle) * speed);
    final spinTop =
        5 * s.y * poolSpinMaxOffset * speed / (2 * poolBallRadius);
    cue.wx = spinTop * -math.sin(angle);
    cue.wy = spinTop * math.cos(angle);
    cue.wz =
        -5 * s.x * poolSpinMaxOffset * speed / (2 * poolBallRadius);
    cue.body!.angularVelocity = cue.wz;
  }

  /// Cloth friction + spin for one step — the old sim's step 1,
  /// verbatim: the slip velocity at the cloth contact point decides
  /// sliding vs rolling; while sliding, friction opposes the slip and
  /// its torque spins the ball toward rolling; once the slip is gone
  /// the ball rolls and the spin locks to the roll. The resulting
  /// velocity is written onto the body for this step's [World.stepDt].
  void _stepFriction() {
    final dt = poolTimeStep;
    for (final s in _sims) {
      if (s == null || s.body == null || !s.ball.onTable) continue;
      final body = s.body!;
      s.wz *= 1 - poolSpinDecay * dt;
      var vx = body.linearVelocity.x;
      var vy = body.linearVelocity.y;
      var sp = math.sqrt(vx * vx + vy * vy);
      final ux = vx - s.wy * poolBallRadius;
      final uy = vy + s.wx * poolBallRadius;
      final slip = math.sqrt(ux * ux + uy * uy);
      if (sp <= 0 && slip <= 0) {
        body.angularVelocity = s.wz;
        continue;
      }
      final mag = friction + drag * sp;
      if (slip > 3.5 * mag * dt) {
        // Sliding.
        final ax = -mag * ux / slip;
        final ay = -mag * uy / slip;
        vx += ax * dt;
        vy += ay * dt;
        s.wx += 5 / (2 * poolBallRadius) * ay * dt;
        s.wy += -5 / (2 * poolBallRadius) * ax * dt;
      } else {
        // Rolling (or the last bit of slide, finished here).
        vx += 2 / 7 * ux;
        vy += 2 / 7 * uy;
        sp = math.sqrt(vx * vx + vy * vy);
        if (sp <= 0) {
          vx = 0;
          vy = 0;
        } else {
          var sp2 = math.max(0, sp - mag * dt);
          if (sp2 < poolStopSpeed) sp2 = 0;
          if (sp2 == 0) {
            vx = 0;
            vy = 0;
          } else {
            final k = sp2 / sp;
            vx *= k;
            vy *= k;
          }
        }
        s.wx = -vy / poolBallRadius;
        s.wy = vx / poolBallRadius;
      }
      body.linearVelocity = Vector2(vx, vy);
      body.angularVelocity = s.wz;
    }
  }

  /// Applies the contact events of one step, after [World.stepDt]:
  /// pocket captures, cushion restitution correction + spin transfer,
  /// and the cue ball's spin throw. Then syncs the [PoolBall] states
  /// from the bodies.
  void _applyStepEvents({
    required List<int> pocketed,
    required List<int> pocketedPockets,
  }) {
    // Pocket captures first: freeze the ball at its capture point.
    for (final c in _listener.pocketCaptures) {
      final b = c.ball.ball;
      if (!b.onTable) continue;
      b.pocketed = true;
      b.x = c.ball.body!.position.x;
      b.y = c.ball.body!.position.y;
      b.vx = 0;
      b.vy = 0;
      c.ball.body!.linearVelocity = Vector2.zero();
      c.ball.body!.setActive(false);
      pocketed.add(b.n);
      pocketedPockets.add(c.pocket);
    }
    // Cushion hits: Box2D bounced at 0.96 (max mixing) — correct the
    // outgoing normal speed to 0.72 x incoming, keep the tangential
    // part untouched. Then the side-spin transfer: the spin-induced
    // contact-point velocity turns into rebound tangential velocity
    // (Δv = (-k·wz·R·ny, k·wz·R·nx) for inward normal (nx, ny)) and
    // the spin drops by the same fraction.
    for (final hit in _listener.wallHits) {
      final body = hit.ball.body;
      if (body == null || !hit.ball.ball.onTable) continue;
      final v = body.linearVelocity;
      final vn = v.x * hit.nx + v.y * hit.ny;
      if (hit.incoming > poolStopSpeed && vn > 0) {
        final target = poolCushionRestitution * hit.incoming;
        body.linearVelocity = Vector2(
          v.x + (target - vn) * hit.nx,
          v.y + (target - vn) * hit.ny,
        );
      }
      if (hit.ball.wz != 0) {
        final w = hit.ball.wz;
        final vv = body.linearVelocity;
        body.linearVelocity = Vector2(
          vv.x - poolCushionSpin * w * poolBallRadius * hit.ny,
          vv.y + poolCushionSpin * w * poolBallRadius * hit.nx,
        );
        hit.ball.wz *= 1 - poolCushionSpin;
        body.angularVelocity = hit.ball.wz;
      }
    }
    // Spin throw at ball-ball contacts: the cue ball's surface
    // velocity at the contact point throws the other ball sideways
    // and kicks the cue ball the other way; the contact costs the cue
    // ball some spin.
    for (final c in _listener.cueContacts) {
      if (!c.cue.ball.onTable || !c.other.ball.onTable) continue;
      final cueBody = c.cue.body!;
      final otherBody = c.other.body!;
      // Line of centers from the live body positions (the PoolBall
      // x/y are synced only after this loop).
      var nx = otherBody.position.x - cueBody.position.x;
      var ny = otherBody.position.y - cueBody.position.y;
      final d = math.sqrt(nx * nx + ny * ny);
      if (d == 0) continue;
      nx /= d;
      ny /= d;
      final tsx = -c.cue.wz * poolBallRadius * ny;
      final tsy = c.cue.wz * poolBallRadius * nx;
      final ov = otherBody.linearVelocity;
      otherBody.linearVelocity = Vector2(
        ov.x + poolSpinThrow * tsx,
        ov.y + poolSpinThrow * tsy,
      );
      final cv = cueBody.linearVelocity;
      cueBody.linearVelocity = Vector2(
        cv.x - poolSpinThrow * tsx,
        cv.y - poolSpinThrow * tsy,
      );
      c.cue.wx *= poolSpinKeepAfterContact;
      c.cue.wy *= poolSpinKeepAfterContact;
      c.cue.wz *= poolSpinKeepAfterContact;
      cueBody.angularVelocity = c.cue.wz;
    }
    // Sync the PoolBall states from the bodies.
    for (final s in _sims) {
      if (s == null || s.body == null || !s.ball.onTable) continue;
      final b = s.ball;
      b.x = s.body!.position.x;
      b.y = s.body!.position.y;
      b.vx = s.body!.linearVelocity.x;
      b.vy = s.body!.linearVelocity.y;
      b.wx = s.wx;
      b.wy = s.wy;
      b.wz = s.wz;
    }
  }

  PoolSimResult _run() {
    int? firstContact;
    var firstContactStep = -1;
    var railAfterContact = false;
    final pocketed = <int>[];
    final pocketedPockets = <int>[];
    final jumped = <int>[];
    final trajectory = <List<List<double>>>[];

    List<List<double>> frame() =>
        _balls.map((b) => <double>[b.x, b.y]).toList();
    trajectory.add(frame());

    final maxSteps = (poolMaxSimSeconds / poolTimeStep).round();
    var step = 0;
    var settled = false;
    while (step < maxSteps && !settled) {
      _stepFriction();
      _listener.step = step;
      _listener.clear();
      _world.stepDt(poolTimeStep);
      if (firstContact == null && _listener.firstContact != null) {
        firstContact = _listener.firstContact;
        firstContactStep = _listener.firstContactStep;
      }
      for (final hit in _listener.wallHits) {
        if (firstContact != null && hit.step > firstContactStep) {
          railAfterContact = true;
        }
      }
      _applyStepEvents(
        pocketed: pocketed,
        pocketedPockets: pocketedPockets,
      );
      // Off the table (jumped through a pocket mouth or over a rail).
      for (final s in _sims) {
        if (s == null || s.body == null || !s.ball.onTable) continue;
        final b = s.ball;
        if (b.x < -poolBallRadius ||
            b.x > poolTableWidth + poolBallRadius ||
            b.y < -poolBallRadius ||
            b.y > poolTableHeight + poolBallRadius) {
          b.offTable = true;
          b.vx = 0;
          b.vy = 0;
          s.body!.linearVelocity = Vector2.zero();
          s.body!.setActive(false);
          jumped.add(b.n);
        }
      }
      step++;
      // Sample the trajectory at ~30 fps plus the final frame.
      if (step % 4 == 0 && trajectory.length < poolMaxTrajectoryFrames) {
        trajectory.add(frame());
      }
      settled = _balls.every(
        (b) => !b.onTable || b.speed < poolStopSpeed,
      );
    }
    if (trajectory.length < poolMaxTrajectoryFrames) {
      trajectory.add(frame());
    }
    return PoolSimResult(
      balls: _balls,
      firstContact: firstContact,
      pocketed: pocketed,
      pocketedPockets: pocketedPockets,
      jumped: jumped,
      railAfterContact: railAfterContact,
      simSeconds: step * poolTimeStep,
      trajectory: trajectory,
    );
  }
}
