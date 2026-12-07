// The Flame edition of the pool game: one FlameGame that owns the Forge2D
// world, the rules, the aiming state and the opponent.
//
// This is a separate game from lib/pool/. It shares the table's numbers and
// the feel of the shot, not the code: nothing here imports the working
// Kivoo pool game, so the live build cannot break because of it.

import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'package:flame/components.dart';
import 'package:flame/game.dart';

import 'pool_flame_ai.dart';
import 'pool_flame_audio.dart';
import 'pool_flame_geometry.dart';
import 'pool_flame_renderer.dart';
import 'pool_flame_rules.dart';
import 'pool_flame_world.dart';

class PoolFlameGame extends FlameGame<PoolFlameWorld> {
  PoolFlameGame()
    : super(
        world: PoolFlameWorld(),
        camera: _createCamera(),
      );

  static CameraComponent _createCamera() {
    final camera = CameraComponent.withFixedResolution(
      width: PoolFlameGeometry.canvasWidth,
      height: PoolFlameGeometry.canvasHeight,
    );
    camera.viewfinder.position = Vector2(
      PoolFlameGeometry.canvasWidth / 2,
      PoolFlameGeometry.canvasHeight / 2,
    );
    return camera;
  }

  /// The new-rack button, in world coordinates. The renderer draws it here
  /// and [tapAt] tests against the same numbers.
  static const Offset newRackCenter = Offset(105, 65.6);
  static const Size newRackSize = Size(24, 5.4);

  final PoolFlameRules rules = PoolFlameRules();

  /// Direction the cue is pointing, in radians.
  double aimAngle = 0;

  /// How far the cue has been pulled back, 0-1.
  double power = 0;

  /// True while a finger or the mouse is dragging the shot.
  bool dragging = false;

  String hint = 'Drag back and release to shoot';

  bool _aiPending = false;
  double _aiDelay = 0;

  @override
  Future<void> onLoad() async {
    await super.onLoad();
    world.onShotFinished = _handleShotFinished;
    world.add(PoolFlameRenderer());
  }

  /// True while the player may see and move the cue.
  bool get showCue =>
      !world.isShooting &&
      !rules.gameOver &&
      rules.current == PoolFlamePlayer.you;

  bool get showHint => showCue && !dragging && hint.isNotEmpty;

  /// The strip under the table shows the last result, except on the opening
  /// rack where it tells you how to shoot.
  String get statusLine {
    if (!rules.gameOver && rules.message == 'Break to start') {
      return 'Drag back from the cue ball and release to shoot';
    }
    return rules.message;
  }

  PoolFlameAim get currentAim =>
      world.aim(Vector2(math.cos(aimAngle), math.sin(aimAngle)));

  // ---------------------------------------------------------------------
  // Input
  // ---------------------------------------------------------------------

  void beginAim(Vector2 position) {
    if (!showCue) return;
    dragging = true;
    updateAim(position);
  }

  void updateAim(Vector2 position) {
    final cue = world.cueBall;
    if (!dragging || cue == null) return;
    final pull = Vector2(
      cue.position.x - position.x,
      cue.position.y - position.y,
    );
    final distance = pull.length;
    if (distance < 0.01) return;
    aimAngle = math.atan2(pull.y, pull.x);
    final span = 22.0;
    power = ((distance - PoolFlameGeometry.ballRadius) / span)
        .clamp(0.0, 1.0)
        .toDouble();
  }

  void releaseAim() {
    if (!dragging) return;
    dragging = false;
    if (power > 0.06 && showCue) {
      world.shoot(angle: aimAngle, power: power);
      hint = '';
    }
    power = 0;
  }

  void cancelAim() {
    dragging = false;
    power = 0;
  }

  void tapAt(Vector2 position) {
    final rect = Rect.fromCenter(
      center: newRackCenter,
      width: newRackSize.width,
      height: newRackSize.height,
    );
    if (rect.contains(Offset(position.x, position.y))) {
      newRack();
    }
  }

  // ---------------------------------------------------------------------
  // Rack and turns
  // ---------------------------------------------------------------------

  void newRack() {
    rules.reset();
    world.rack();
    dragging = false;
    power = 0;
    _aiPending = false;
    _aiDelay = 0;
    hint = 'Drag back and release to shoot';
  }

  void _handleShotFinished() {
    final potted = List<int>.of(world.pottedThisShot);
    final cuePotted = potted.contains(0);
    final result = rules.applyShot(
      potted: potted,
      cuePotted: cuePotted,
      firstHit: world.firstHitNumber,
      railAfterContact: world.railAfterContact,
    );
    if (cuePotted) {
      world.respawnCueBall();
    }
    if (result.rerack) {
      world.rack();
      rules.reset();
      return;
    }
    if (rules.gameOver) {
      hint = '';
      return;
    }
    if (rules.current == PoolFlamePlayer.opponent) {
      _aiPending = true;
      _aiDelay = 0.85;
    } else {
      hint = 'Drag back and release to shoot';
    }
  }

  void _playOpponentShot() {
    if (rules.gameOver || world.isShooting) return;
    final cue = world.cueBall;
    if (cue == null || !cue.onTable) return;
    final shot = PoolFlameAi.choose(
      balls: world.balls,
      cue: cue,
      isMine: rules.isTheirs,
      tableOpen: rules.tableOpen,
    );
    aimAngle = shot.angle;
    power = shot.power;
    world.shoot(angle: shot.angle, power: shot.power);
    power = 0;
  }

  @override
  void update(double dt) {
    super.update(dt);

    final impacts = world.takeImpacts();
    if (impacts.isNotEmpty) {
      PoolFlameAudio.playImpacts(impacts);
    }

    if (_aiPending) {
      _aiDelay -= dt;
      if (_aiDelay <= 0) {
        _aiPending = false;
        _playOpponentShot();
      }
    }
  }
}
