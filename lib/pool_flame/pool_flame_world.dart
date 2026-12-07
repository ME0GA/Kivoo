// The Forge2D world for the Flame edition of pool.
//
// Physics is forge2d (the pure-Dart Box2D port) driven by flame_forge2d's
// [Forge2DWorld]. The shape of the table is the tested Kivoo table's:
// edge-segment cushions with a gap at every pocket mouth, one sensor circle
// per pocket, equal-mass circle bodies for the balls.
//
// Two things are deliberately not the default:
//
// 1. The world is stepped at a fixed 1/120 s with an accumulator instead of
//    at the frame rate, so the same shot behaves the same on every device.
//    Forge2DWorld's own variable-step update is not called.
// 2. Before each step the fastest ball is measured. If it would travel more
//    than half a ball radius in one step, the step is split into equal
//    sub-steps. At today's numbers (70 units/s max, 1/120 s step, 1.125
//    radius) that is 0.58 units against a 0.56 limit, so a break can just
//    cross it - the guard turns itself on for exactly those shots and never
//    changes a normal one.

import 'dart:math' as math;

import 'package:flame_forge2d/flame_forge2d.dart';

import 'pool_flame_geometry.dart';

/// A ball on the Flame table.
class PoolFlameBall {
  PoolFlameBall({required this.number, required this.position});

  /// 0 for the cue ball, 1-15 for the object balls.
  final int number;

  Vector2 position;
  Vector2 velocity = Vector2.zero();

  bool pocketed = false;
  bool offTable = false;

  /// How far the ball has rolled, in radians, and which way it last rolled.
  /// The painter turns the number patch with these, so a moving ball reads
  /// as rolling rather than sliding.
  double roll = 0;
  Vector2 rollDirection = Vector2(1, 0);

  bool get onTable => !pocketed && !offTable;

  double get speed => velocity.length;

  bool get moving => onTable && speed > PoolFlameGeometry.stopSpeed;
}

/// A ball went down: its number and the pocket index it went into.
class PoolFlamePocketEvent {
  const PoolFlamePocketEvent(this.number, this.pocket);

  final int number;
  final int pocket;
}

enum PoolFlameImpactKind { ball, cushion, pocket }

/// Something worth hearing: a ball on a ball, a ball on a cushion, a ball in
/// a pocket. [speed] is the approach speed, so the sound can scale with it.
class PoolFlameImpact {
  const PoolFlameImpact({required this.kind, required this.speed});

  final PoolFlameImpactKind kind;
  final double speed;
}

/// Where the cue ball would go if the shot were taken now.
class PoolFlameAim {
  const PoolFlameAim({
    required this.origin,
    required this.direction,
    required this.length,
    required this.contact,
    this.ballNumber,
    this.objectDirection,
  });

  final Vector2 origin;
  final Vector2 direction;

  /// Distance from the cue ball's centre to the contact point.
  final double length;

  /// Where the cue ball's centre is at first contact (the ghost ball).
  final Vector2 contact;

  /// The ball that would be hit first, or null when the first thing the cue
  /// ball reaches is a cushion.
  final int? ballNumber;

  /// The direction the object ball would leave in, when one is hit.
  final Vector2? objectDirection;
}

class _WallTag {
  const _WallTag(this.nx, this.ny);

  /// The cushion's inward normal.
  final double nx;
  final double ny;
}

class _PocketTag {
  const _PocketTag(this.index);

  final int index;
}

class _WallHit {
  const _WallHit(this.ball, this.nx, this.ny, this.incoming);

  final PoolFlameBall ball;
  final double nx;
  final double ny;
  final double incoming;
}

class _PocketCapture {
  const _PocketCapture(this.ball, this.pocket);

  final PoolFlameBall ball;
  final int pocket;
}

class _BallContact {
  const _BallContact(this.a, this.b, this.speed);

  final PoolFlameBall a;
  final PoolFlameBall b;
  final double speed;
}

/// Collects contact events during one physics step. Nothing is created or
/// destroyed in here - Box2D forbids it mid-step - the world applies what
/// this records after the step returns.
class _PoolFlameContacts extends ContactListener {
  final List<_WallHit> wallHits = <_WallHit>[];
  final List<_PocketCapture> pocketCaptures = <_PocketCapture>[];
  final List<_BallContact> ballContacts = <_BallContact>[];

  void clear() {
    wallHits.clear();
    pocketCaptures.clear();
    ballContacts.clear();
  }

  @override
  void beginContact(Contact contact) {
    final fixtureA = contact.fixtureA;
    final fixtureB = contact.fixtureB;
    final dataA = fixtureA.userData;
    final dataB = fixtureB.userData;

    if (dataA is _PocketTag || dataB is _PocketTag) {
      final tag = dataA is _PocketTag ? dataA : dataB as _PocketTag;
      final other = dataA is _PocketTag ? fixtureB : fixtureA;
      final ball = other.body.userData;
      if (ball is PoolFlameBall && ball.onTable) {
        pocketCaptures.add(_PocketCapture(ball, tag.index));
      }
      return;
    }

    if (dataA is _WallTag || dataB is _WallTag) {
      final tag = dataA is _WallTag ? dataA : dataB as _WallTag;
      final other = dataA is _WallTag ? fixtureB : fixtureA;
      final ball = other.body.userData;
      if (ball is PoolFlameBall && ball.onTable) {
        final velocity = other.body.linearVelocity;
        final intoWall = -(velocity.x * tag.nx + velocity.y * tag.ny);
        if (intoWall > 0) {
          wallHits.add(_WallHit(ball, tag.nx, tag.ny, intoWall));
        }
      }
      return;
    }

    final ballA = fixtureA.body.userData;
    final ballB = fixtureB.body.userData;
    if (ballA is! PoolFlameBall || ballB is! PoolFlameBall) return;
    final velocityA = fixtureA.body.linearVelocity;
    final velocityB = fixtureB.body.linearVelocity;
    final positionA = fixtureA.body.position;
    final positionB = fixtureB.body.position;
    var nx = positionB.x - positionA.x;
    var ny = positionB.y - positionA.y;
    final distance = math.sqrt(nx * nx + ny * ny);
    if (distance == 0) return;
    nx /= distance;
    ny /= distance;
    final approach =
        (velocityB.x - velocityA.x) * nx + (velocityB.y - velocityA.y) * ny;
    if (approach < 0) {
      ballContacts.add(_BallContact(ballA, ballB, -approach));
    }
  }
}

/// The table, the balls and the shot state.
class PoolFlameWorld extends Forge2DWorld {
  PoolFlameWorld() : super(gravity: Vector2.zero()) {
    _contacts = _PoolFlameContacts();
    physicsWorld.setContactListener(_contacts);
    _buildTable();
    rack();
  }

  late final _PoolFlameContacts _contacts;

  final List<PoolFlameBall> balls = <PoolFlameBall>[];
  final List<Body> _bodies = <Body>[];

  final List<PoolFlamePocketEvent> _pocketEvents = <PoolFlamePocketEvent>[];
  final List<PoolFlameImpact> _impacts = <PoolFlameImpact>[];

  /// Fired once after a shot has come to rest, from [update], so the rules
  /// never run in the middle of a physics step.
  void Function()? onShotFinished;

  bool _shooting = false;
  bool _shotJustFinished = false;
  double _accumulator = 0;
  double _shotSeconds = 0;

  /// What the rules need to judge the shot that is in flight.
  int? firstHitNumber;
  bool railAfterContact = false;
  final List<int> pottedThisShot = <int>[];

  bool get isShooting => _shooting;

  PoolFlameBall? get cueBall {
    final index = _cueIndex;
    return index < 0 ? null : balls[index];
  }

  int get _cueIndex {
    for (var i = 0; i < balls.length; i++) {
      if (balls[i].number == 0) return i;
    }
    return -1;
  }

  /// True when every ball on the table has stopped.
  bool get allSettled {
    for (final ball in balls) {
      if (ball.onTable && ball.speed > PoolFlameGeometry.stopSpeed) {
        return false;
      }
    }
    return true;
  }

  // ---------------------------------------------------------------------
  // Table
  // ---------------------------------------------------------------------

  void _buildTable() {
    final wall = physicsWorld.createBody(BodyDef(type: BodyType.static));
    final left = PoolFlameGeometry.feltLeft;
    final top = PoolFlameGeometry.feltTop;
    final right = PoolFlameGeometry.feltRight;
    final bottom = PoolFlameGeometry.feltBottom;
    final middleX = left + PoolFlameGeometry.feltWidth / 2;
    final corner = PoolFlameGeometry.pocketRadiusCorner;
    final side = PoolFlameGeometry.pocketRadiusSide;

    void edge(
      double x1,
      double y1,
      double x2,
      double y2,
      double nx,
      double ny,
    ) {
      final shape = EdgeShape()..set(Vector2(x1, y1), Vector2(x2, y2));
      wall.createFixture(
        FixtureDef(
          shape,
          // Box2D mixes restitution by max, so this alone would bounce the
          // ball at the ball's 0.96. The contact handler rewrites the
          // outgoing normal speed to this value after each step.
          restitution: PoolFlameGeometry.cushionRestitution,
          userData: _WallTag(nx, ny),
        ),
      );
    }

    // Each cushion is split at its pocket mouths: the gap either side of a
    // pocket centre is the pocket radius, so a ball can only drop where a
    // gap is.
    edge(left + corner, top, middleX - side, top, 0, 1);
    edge(middleX + side, top, right - corner, top, 0, 1);
    edge(left + corner, bottom, middleX - side, bottom, 0, -1);
    edge(middleX + side, bottom, right - corner, bottom, 0, -1);
    edge(left, top + corner, left, bottom - corner, 1, 0);
    edge(right, top + corner, right, bottom - corner, -1, 0);

    for (var i = 0; i < PoolFlameGeometry.pockets.length; i++) {
      final sensor = physicsWorld.createBody(
        BodyDef(
          type: BodyType.static,
          position: PoolFlameGeometry.worldOfPocket(i),
        ),
      );
      sensor.createFixture(
        FixtureDef(
          CircleShape(
            radius:
                PoolFlameGeometry.pockets[i].radius -
                PoolFlameGeometry.ballRadius,
          ),
          isSensor: true,
          userData: _PocketTag(i),
        ),
      );
    }
  }

  // ---------------------------------------------------------------------
  // Balls
  // ---------------------------------------------------------------------

  /// Clears the table and builds a fresh rack with the cue ball in the
  /// kitchen.
  void rack() {
    for (final body in _bodies) {
      physicsWorld.destroyBody(body);
    }
    _bodies.clear();
    balls.clear();
    _pocketEvents.clear();
    _impacts.clear();
    pottedThisShot.clear();
    firstHitNumber = null;
    railAfterContact = false;
    _shooting = false;
    _shotJustFinished = false;
    _accumulator = 0;
    _shotSeconds = 0;

    for (final racked in poolFlameRackedBalls()) {
      _addBall(
        racked.number,
        PoolFlameGeometry.world(racked.x, racked.y),
      );
    }
    _addBall(
      0,
      PoolFlameGeometry.world(
        PoolFlameGeometry.headStringX,
        PoolFlameGeometry.feltHeight / 2,
      ),
    );
  }

  void _addBall(int number, Vector2 position) {
    final ball = PoolFlameBall(number: number, position: position.clone());
    final body = physicsWorld.createBody(
      BodyDef(
        type: BodyType.dynamic,
        position: position.clone(),
        linearVelocity: Vector2.zero(),
        angularVelocity: 0,
        allowSleep: false,
      ),
    );
    body.createFixture(
      FixtureDef(
        CircleShape(radius: PoolFlameGeometry.ballRadius),
        restitution: PoolFlameGeometry.ballRestitution,
        friction: 0,
        density: 1,
      ),
    );
    body.userData = ball;
    balls.add(ball);
    _bodies.add(body);
  }

  /// Puts the cue ball back on the head spot after a scratch, on the first
  /// free line it can find along the head string.
  void respawnCueBall() {
    final index = _cueIndex;
    if (index < 0) return;
    final ball = balls[index];
    final body = _bodies[index];

    final candidates = <Vector2>[
      PoolFlameGeometry.world(
        PoolFlameGeometry.headStringX,
        PoolFlameGeometry.feltHeight / 2,
      ),
    ];
    for (var step = 1; step <= 6; step++) {
      final offset = step * PoolFlameGeometry.ballDiameter;
      candidates.add(
        PoolFlameGeometry.world(
          PoolFlameGeometry.headStringX,
          PoolFlameGeometry.feltHeight / 2 + offset,
        ),
      );
      candidates.add(
        PoolFlameGeometry.world(
          PoolFlameGeometry.headStringX,
          PoolFlameGeometry.feltHeight / 2 - offset,
        ),
      );
    }
    var spot = candidates.first;
    for (final candidate in candidates) {
      if (_isFree(candidate, ignore: ball)) {
        spot = candidate;
        break;
      }
    }

    ball.pocketed = false;
    ball.offTable = false;
    ball.velocity = Vector2.zero();
    body.setActive(true);
    body.setTransform(spot, 0);
    body.linearVelocity = Vector2.zero();
    body.setAwake(true);
  }

  bool _isFree(Vector2 point, {PoolFlameBall? ignore}) {
    final clearance =
        PoolFlameGeometry.ballDiameter + PoolFlameGeometry.ballRadius;
    for (final ball in balls) {
      if (identical(ball, ignore) || !ball.onTable) continue;
      if (ball.position.distanceTo(point) < clearance) return false;
    }
    return true;
  }

  // ---------------------------------------------------------------------
  // Shooting
  // ---------------------------------------------------------------------

  /// Strikes the cue ball along [angle] (radians) at [power] (0-1).
  void shoot({required double angle, required double power}) {
    final index = _cueIndex;
    if (index < 0 || _shooting) return;
    final cue = balls[index];
    if (!cue.onTable) return;
    final clamped = power.clamp(0.0, 1.0).toDouble();
    if (clamped <= 0) return;
    final speed = clamped * PoolFlameGeometry.maxCueSpeed;
    final body = _bodies[index];
    body.linearVelocity = Vector2(
      math.cos(angle) * speed,
      math.sin(angle) * speed,
    );
    body.setAwake(true);

    _shooting = true;
    _shotJustFinished = false;
    _accumulator = 0;
    _shotSeconds = 0;
    firstHitNumber = null;
    railAfterContact = false;
    pottedThisShot.clear();
    _pocketEvents.clear();
    _impacts.clear();
  }

  /// Where the cue ball would go if it were struck along [direction].
  PoolFlameAim aim(Vector2 direction) {
    final cue = cueBall;
    final origin = cue?.position ?? Vector2.zero();
    final length = direction.length;
    if (cue == null || length < 1e-6) {
      return PoolFlameAim(
        origin: origin,
        direction: Vector2(1, 0),
        length: 0,
        contact: origin,
      );
    }
    final dir = Vector2(direction.x / length, direction.y / length);
    final radius = PoolFlameGeometry.ballRadius;

    var bestDistance = double.infinity;
    PoolFlameBall? hitBall;
    for (final ball in balls) {
      if (identical(ball, cue) || !ball.onTable) continue;
      final toBall = Vector2(
        ball.position.x - origin.x,
        ball.position.y - origin.y,
      );
      final projection = toBall.x * dir.x + toBall.y * dir.y;
      if (projection <= 0) continue;
      final target = PoolFlameGeometry.ballDiameter;
      final perpendicular2 = toBall.length2 - projection * projection;
      final target2 = target * target;
      if (perpendicular2 > target2) continue;
      final offset = math.sqrt(target2 - perpendicular2);
      final distance = projection - offset;
      if (distance < bestDistance) {
        bestDistance = distance;
        hitBall = ball;
      }
    }

    // First cushion along the line, for the felt inset by one radius.
    final minX = PoolFlameGeometry.feltLeft + radius;
    final maxX = PoolFlameGeometry.feltRight - radius;
    final minY = PoolFlameGeometry.feltTop + radius;
    final maxY = PoolFlameGeometry.feltBottom - radius;
    var cushion = double.infinity;
    if (dir.x > 1e-6) cushion = math.min(cushion, (maxX - origin.x) / dir.x);
    if (dir.x < -1e-6) cushion = math.min(cushion, (minX - origin.x) / dir.x);
    if (dir.y > 1e-6) cushion = math.min(cushion, (maxY - origin.y) / dir.y);
    if (dir.y < -1e-6) cushion = math.min(cushion, (minY - origin.y) / dir.y);
    if (!cushion.isFinite || cushion < 0) cushion = 0;

    if (hitBall != null && bestDistance < cushion) {
      final contact = Vector2(
        origin.x + dir.x * bestDistance,
        origin.y + dir.y * bestDistance,
      );
      final toObject = Vector2(
        hitBall.position.x - contact.x,
        hitBall.position.y - contact.y,
      );
      final objectLength = toObject.length;
      return PoolFlameAim(
        origin: origin,
        direction: dir,
        length: bestDistance,
        contact: contact,
        ballNumber: hitBall.number,
        objectDirection: objectLength < 1e-6
            ? null
            : Vector2(toObject.x / objectLength, toObject.y / objectLength),
      );
    }

    return PoolFlameAim(
      origin: origin,
      direction: dir,
      length: cushion,
      contact: Vector2(origin.x + dir.x * cushion, origin.y + dir.y * cushion),
    );
  }

  // ---------------------------------------------------------------------
  // Stepping
  // ---------------------------------------------------------------------

  @override
  void update(double dt) {
    if (!_shooting) {
      _accumulator = 0;
      return;
    }
    _accumulator += dt.clamp(0.0, 0.05).toDouble();
    var guard = 0;
    while (_accumulator >= PoolFlameGeometry.timeStep && guard < 16) {
      _stepOnce();
      _accumulator -= PoolFlameGeometry.timeStep;
      guard++;
      if (!_shooting) break;
    }
    if (_shotJustFinished) {
      _shotJustFinished = false;
      onShotFinished?.call();
    }
  }

  void _stepOnce() {
    final dt = PoolFlameGeometry.timeStep;
    _applyCloth(dt);
    _contacts.clear();
    final subSteps = _subStepCount();
    if (subSteps <= 1) {
      physicsWorld.stepDt(dt);
    } else {
      final slice = dt / subSteps;
      for (var i = 0; i < subSteps; i++) {
        physicsWorld.stepDt(slice);
      }
    }
    _applyContacts();
    _syncFromBodies(dt);

    _shotSeconds += dt;
    if (allSettled || _shotSeconds >= PoolFlameGeometry.maxShotSeconds) {
      _shooting = false;
      _accumulator = 0;
      _shotJustFinished = true;
    }
  }

  /// How many equal sub-steps this step needs so no ball moves more than
  /// half a radius between collision checks.
  int _subStepCount() {
    var fastest = 0.0;
    for (final body in _bodies) {
      final speed = body.linearVelocity.length;
      if (speed > fastest) fastest = speed;
    }
    final travel = fastest * PoolFlameGeometry.timeStep;
    final limit = PoolFlameGeometry.ballRadius * 0.5;
    if (travel <= limit) return 1;
    final steps = (travel / limit).ceil();
    return steps > 8 ? 8 : steps;
  }

  /// Cloth friction for one step. Box2D has no rolling friction, so the
  /// speed decays by a constant deceleration plus a little drag; once it is
  /// under the stop speed the ball is parked.
  void _applyCloth(double dt) {
    for (var i = 0; i < balls.length; i++) {
      final ball = balls[i];
      if (!ball.onTable) continue;
      final body = _bodies[i];
      final velocity = body.linearVelocity;
      final speed = velocity.length;
      if (speed <= 0) continue;
      final deceleration =
          PoolFlameGeometry.clothFriction + PoolFlameGeometry.clothDrag * speed;
      var next = speed - deceleration * dt;
      if (next < PoolFlameGeometry.stopSpeed) next = 0;
      if (next == 0) {
        body.linearVelocity = Vector2.zero();
      } else {
        final scale = next / speed;
        body.linearVelocity = Vector2(
          velocity.x * scale,
          velocity.y * scale,
        );
      }
    }
  }

  void _applyContacts() {
    for (final capture in _contacts.pocketCaptures) {
      final ball = capture.ball;
      if (!ball.onTable) continue;
      final index = balls.indexOf(ball);
      if (index < 0) continue;
      ball.pocketed = true;
      ball.velocity = Vector2.zero();
      final body = _bodies[index];
      body.linearVelocity = Vector2.zero();
      body.setActive(false);
      pottedThisShot.add(ball.number);
      _pocketEvents.add(PoolFlamePocketEvent(ball.number, capture.pocket));
      _impacts.add(
        const PoolFlameImpact(kind: PoolFlameImpactKind.pocket, speed: 1),
      );
    }

    for (final hit in _contacts.wallHits) {
      final index = balls.indexOf(hit.ball);
      if (index < 0) continue;
      final body = _bodies[index];
      final velocity = body.linearVelocity;
      final normalSpeed = velocity.x * hit.nx + velocity.y * hit.ny;
      if (hit.incoming > PoolFlameGeometry.stopSpeed && normalSpeed > 0) {
        final target = PoolFlameGeometry.cushionRestitution * hit.incoming;
        body.linearVelocity = Vector2(
          velocity.x + (target - normalSpeed) * hit.nx,
          velocity.y + (target - normalSpeed) * hit.ny,
        );
      }
      if (firstHitNumber != null) railAfterContact = true;
      _impacts.add(
        PoolFlameImpact(kind: PoolFlameImpactKind.cushion, speed: hit.incoming),
      );
    }

    for (final contact in _contacts.ballContacts) {
      if (firstHitNumber == null &&
          (contact.a.number == 0 || contact.b.number == 0)) {
        firstHitNumber = contact.a.number == 0
            ? contact.b.number
            : contact.a.number;
      }
      _impacts.add(
        PoolFlameImpact(kind: PoolFlameImpactKind.ball, speed: contact.speed),
      );
    }

    // A ball that squeezed through a pocket mouth can leave the table.
    final radius = PoolFlameGeometry.ballRadius;
    for (var i = 0; i < balls.length; i++) {
      final ball = balls[i];
      if (!ball.onTable) continue;
      final body = _bodies[i];
      final position = body.position;
      if (position.x < PoolFlameGeometry.feltLeft - radius ||
          position.x > PoolFlameGeometry.feltRight + radius ||
          position.y < PoolFlameGeometry.feltTop - radius ||
          position.y > PoolFlameGeometry.feltBottom + radius) {
        ball.offTable = true;
        body.linearVelocity = Vector2.zero();
        body.setActive(false);
        pottedThisShot.add(ball.number);
      }
    }
  }

  void _syncFromBodies(double dt) {
    for (var i = 0; i < balls.length; i++) {
      final ball = balls[i];
      if (!ball.onTable) continue;
      final body = _bodies[i];
      final position = body.position;
      ball.position = Vector2(position.x, position.y);
      final velocity = body.linearVelocity;
      ball.velocity = Vector2(velocity.x, velocity.y);
      final speed = ball.velocity.length;
      if (speed > PoolFlameGeometry.stopSpeed) {
        ball.roll =
            (ball.roll + speed * dt / PoolFlameGeometry.ballRadius) %
            (2 * math.pi);
        ball.rollDirection = Vector2(
          velocity.x / speed,
          velocity.y / speed,
        );
      }
    }
  }

  // ---------------------------------------------------------------------
  // Events for the rules and the sound
  // ---------------------------------------------------------------------

  List<PoolFlamePocketEvent> takePocketEvents() {
    final events = List<PoolFlamePocketEvent>.of(_pocketEvents);
    _pocketEvents.clear();
    return events;
  }

  List<PoolFlameImpact> takeImpacts() {
    final impacts = List<PoolFlameImpact>.of(_impacts);
    _impacts.clear();
    return impacts;
  }
}
