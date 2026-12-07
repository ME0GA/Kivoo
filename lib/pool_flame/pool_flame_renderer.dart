// Draws one frame of the Flame table and turns pointer gestures into aiming.
//
// The component lives in the world, so every position it receives is already
// in world coordinates: the camera handles the screen mapping.

import 'dart:ui';

import 'package:flame/components.dart';
import 'package:flame/events.dart';

import 'pool_flame_art.dart';
import 'pool_flame_game.dart';
import 'pool_flame_geometry.dart';
import 'pool_flame_rules.dart';

class PoolFlameRenderer extends Component
    with HasGameReference<PoolFlameGame>, DragCallbacks, TapCallbacks {
  Picture? _tablePicture;

  @override
  bool containsLocalPoint(Vector2 point) =>
      point.x >= 0 &&
      point.y >= 0 &&
      point.x <= PoolFlameGeometry.canvasWidth &&
      point.y <= PoolFlameGeometry.canvasHeight;

  @override
  void onDragStart(DragStartEvent event) {
    super.onDragStart(event);
    game.beginAim(event.localPosition);
  }

  @override
  void onDragUpdate(DragUpdateEvent event) {
    game.updateAim(event.localEndPosition);
  }

  @override
  void onDragEnd(DragEndEvent event) {
    super.onDragEnd(event);
    game.releaseAim();
  }

  @override
  void onDragCancel(DragCancelEvent event) {
    super.onDragCancel(event);
    game.cancelAim();
  }

  @override
  void onTapDown(TapDownEvent event) {
    game.tapAt(event.localPosition);
  }

  @override
  void render(Canvas canvas) {
    final table = _tablePicture ??= buildPoolFlameTablePicture();
    canvas.drawPicture(table);

    final world = game.world;
    final cue = world.cueBall;

    if (game.showCue && cue != null) {
      paintPoolFlameAim(canvas, game.currentAim);
    }

    for (final ball in world.balls) {
      if (!ball.onTable) continue;
      paintPoolFlameBall(
        canvas,
        position: ball.position,
        number: ball.number,
        roll: ball.roll,
        rollDirection: ball.rollDirection,
      );
    }

    if (game.showCue && cue != null) {
      paintPoolFlameCue(
        canvas,
        origin: cue.position,
        angle: game.aimAngle,
        pullBack: game.power,
        power: game.power,
      );
    }

    paintPoolFlameHud(
      canvas,
      rules: game.rules,
      yourTurn: game.rules.current == PoolFlamePlayer.you,
      gameOver: game.rules.gameOver,
      message: game.statusLine,
      newRackCenter: PoolFlameGame.newRackCenter,
      newRackSize: PoolFlameGame.newRackSize,
    );
    paintPoolFlamePower(
      canvas,
      power: game.power,
      charged: game.power > 0.05,
    );
  }
}
