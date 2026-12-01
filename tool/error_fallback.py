"""Inject a fail-safe ErrorWidget so a build error never leaves a grey screen."""
import sys

PATH = 'lib/main.dart'
MARKER = 'KIVOO_ERROR_FALLBACK'

INJECT = """
  // KIVOO_ERROR_FALLBACK: a build error must never leave a dead grey screen.
  ErrorWidget.builder = (FlutterErrorDetails details) {
    return KivooErrorFallback(details: details);
  };
"""

WIDGET = """

class KivooErrorFallback extends StatelessWidget {
  const KivooErrorFallback({super.key, required this.details});

  final FlutterErrorDetails details;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        color: const Color(0xFF040307),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Text(
                  'Kivoo hit an error while drawing this screen.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  details.exceptionAsString(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.orangeAccent,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Reload the page to try again.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
"""


def main() -> int:
    src = open(PATH, encoding='utf-8').read()
    if MARKER in src:
        print('already patched')
        return 0
    start = src.index('void main()')
    brace = src.index('{', start)
    patched = src[:brace + 1] + INJECT + src[brace + 1:] + WIDGET
    open(PATH, 'w', encoding='utf-8').write(patched)
    print('patched', PATH)
    return 0


LOBBY_PATH = 'lib/lobby_screen.dart'
LOBBY_MARKER = 'KIVOO_HOST_START_FIX'
LOBBY_OLD = """  void _handleGameStarted(dynamic data) {
    if (mounted) _startCountdownAndLaunchGame();
  }"""
LOBBY_NEW = """  void _handleGameStarted(dynamic data) {
    // KIVOO_HOST_START_FIX: the host sets _gameLaunching before it emits
    // startGame as a double-tap guard, and that guard then rejected the
    // server's own confirmation, so the host stayed in the lobby while the
    // joiner entered the game. Clear the guard when the server confirms.
    if (!mounted) return;
    _gameLaunching = false;
    _startCountdownAndLaunchGame();
  }"""


def patch_lobby() -> int:
    src = open(LOBBY_PATH, encoding='utf-8').read()
    if LOBBY_MARKER in src:
        print('lobby already patched')
        return 0
    if LOBBY_OLD not in src:
        print('lobby anchor not found - skipping')
        return 0
    open(LOBBY_PATH, 'w', encoding='utf-8').write(src.replace(LOBBY_OLD, LOBBY_NEW, 1))
    print('patched', LOBBY_PATH)
    return 0


UNO_PATH = 'lib/uno_game_screen.dart'
UNO_MARKER = 'KIVOO_UNO_DRAW_TARGET_FIX'
UNO_OLD = "        final targetRef = _playersRef.doc(nextTurnUid);"
UNO_NEW = """        // KIVOO_UNO_DRAW_TARGET_FIX: in a two-player game stepping 2 lands
        // back on the player who played the card, so the penalty went to their
        // own hand and was then overwritten by their own hand write - the
        // cards left the draw pile and reached nobody. The penalty always goes
        // to the next player in turn order; only the turn itself skips.
        final targetUid =
            order[_nextIndex(currentIndex, 1, nextDirection, order.length)];
        final targetRef = _playersRef.doc(targetUid);"""


def patch_uno() -> int:
    src = open(UNO_PATH, encoding='utf-8').read()
    if UNO_MARKER in src:
        print('uno already patched')
        return 0
    if src.count(UNO_OLD) != 1:
        print('uno anchor count', src.count(UNO_OLD), '- skipping')
        return 0
    open(UNO_PATH, 'w', encoding='utf-8').write(src.replace(UNO_OLD, UNO_NEW, 1))
    print('patched', UNO_PATH)
    return 0




CARD_FACE_PATH = 'lib/uno_card_face.dart'
CARD_FACE_MARKER = 'KIVOO_UNO_CARD_ART'

CARD_FACE_DART = r"""// KIVOO_UNO_CARD_ART: realistic card faces for UNO, drawn in Flutter.
//
// Presentation only: nothing here reads or writes game state. UnoGameScreen
// keeps its own logic and renders its cards through UnoCardFace.
//
// The art is our own: true 2.5:3.5 card proportions, a paper-grain face, a soft
// inner edge, a gloss sweep across the top left, a real drop shadow, and drawn
// symbols (two-arrow reverse, barred skip, +2 as two mini cards, wild as four
// quadrants, wild+4 as four mini cards). Symbol shapes were informed by the
// CC0 "4 Colour Cards" pack by VerzatileDev (see CREDITS.md); none of its files
// ship in the app.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'uno_card_styles.dart';

class UnoFaceColors {
  static const Color red = Color(0xFFD8261F);
  static const Color yellow = Color(0xFFF2C410);
  static const Color green = Color(0xFF1E9E45);
  static const Color blue = Color(0xFF1478C8);
  static const Color black = Color(0xFF151515);

  static Color of(String color) {
    switch (color) {
      case 'red':
        return red;
      case 'yellow':
        return yellow;
      case 'green':
        return green;
      case 'blue':
        return blue;
      default:
        return black;
    }
  }
}

class UnoCardFace extends StatelessWidget {
  const UnoCardFace({
    super.key,
    required this.color,
    required this.value,
    this.width = 74,
    this.dimmed = false,
    this.lifted = false,
  });

  final String color;
  final String value;
  final double width;
  final bool dimmed;
  final bool lifted;

  double get height => width * 1.4;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(width * 0.13),
        boxShadow: lifted
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.40),
                  blurRadius: width * 0.18,
                  offset: Offset(0, width * 0.07),
                ),
              ]
            : null,
      ),
      child: UnoRealisticCardFace(color: color, value: value, width: width),
    );
    return Opacity(
      opacity: dimmed ? 0.5 : 1,
      child: AnimatedSlide(
        duration: const Duration(milliseconds: 160),
        offset: lifted ? const Offset(0, -0.07) : Offset.zero,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 160),
          scale: lifted ? 1.06 : 1,
          child: card,
        ),
      ),
    );
  }
}

class UnoCardBack extends StatelessWidget {
  const UnoCardBack({super.key, this.width = 74});
  final double width;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: width * 1.4,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(width * 0.13),
      ),
      child: UnoRealisticCardFace(color: 'back', value: 'back', width: width),
    );
  }
}

class _UnoCardPainter extends CustomPainter {
  _UnoCardPainter({required this.color, required this.value, required this.width});

  final String color;
  final String value;
  final double width;

  bool get _isWild => color == 'wild';

  String get _label {
    switch (value) {
      case 'draw2':
        return '+2';
      case 'wild_draw4':
        return '+4';
      case 'skip':
        return '';
      case 'reverse':
        return '';
      case 'wild':
        return '';
      default:
        return value;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;
    final face = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.13));
    final faceColor = _isWild ? UnoFaceColors.black : UnoFaceColors.of(color);

    canvas.drawRRect(face, Paint()..color = Colors.white);
    final inner = RRect.fromRectAndRadius(
      rect.deflate(w * 0.055),
      Radius.circular(w * 0.10),
    );

    canvas.save();
    canvas.clipRRect(inner);
    canvas.drawRRect(inner, Paint()..color = faceColor);
    _paintFaceGradient(canvas, inner, faceColor);
    _paintGrain(canvas, inner, w);
    canvas.restore();

    _paintInnerEdge(canvas, inner, w);

    if (_isWild) {
      _paintQuadrantOval(canvas, w, h);
      _paintWildFour(canvas, w, h);
    } else {
      _paintTiltedOval(canvas, w, h);
      _paintCentre(canvas, w, h, faceColor);
    }

    _paintCorners(canvas, w, h);

    canvas.save();
    canvas.clipRRect(face);
    _paintGloss(canvas, w, h);
    canvas.restore();
  }

  void _paintFaceGradient(Canvas canvas, RRect inner, Color base) {
    final shade = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.16),
          Colors.white.withValues(alpha: 0.0),
          Colors.black.withValues(alpha: 0.14),
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(inner.outerRect);
    canvas.drawRRect(inner, shade);
  }

  void _paintGrain(Canvas canvas, RRect inner, double w) {
    if (w < 34) return;
    final rand = math.Random(7);
    final grain = Paint()..strokeWidth = math.max(0.6, w * 0.006);
    for (var i = 0; i < 90; i++) {
      final x = inner.left + rand.nextDouble() * inner.width;
      final y = inner.top + rand.nextDouble() * inner.height;
      final len = w * (0.02 + rand.nextDouble() * 0.05);
      final light = rand.nextBool();
      grain.color = (light ? Colors.white : Colors.black)
          .withValues(alpha: light ? 0.055 : 0.045);
      canvas.drawLine(Offset(x, y), Offset(x + len, y + len * 0.35), grain);
    }
  }

  void _paintInnerEdge(Canvas canvas, RRect inner, double w) {
    canvas.drawRRect(
      inner.deflate(w * 0.012),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, w * 0.012)
        ..color = Colors.white.withValues(alpha: 0.22),
    );
  }

  void _paintTiltedOval(Canvas canvas, double w, double h) {
    canvas.save();
    canvas.translate(w / 2, h / 2);
    canvas.rotate(-math.pi / 9);
    final oval = Rect.fromCenter(
      center: Offset.zero,
      width: w * 0.82,
      height: h * 0.58,
    );
    canvas.drawOval(
      oval,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.10)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.02),
    );
    canvas.drawOval(
      oval.shift(Offset(0, -w * 0.008)),
      Paint()..color = Colors.white,
    );
    canvas.drawOval(
      oval.shift(Offset(0, -w * 0.008)).deflate(w * 0.012),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.7, w * 0.008)
        ..color = Colors.black.withValues(alpha: 0.07),
    );
    canvas.restore();
  }

  void _paintCentre(Canvas canvas, double w, double h, Color ink) {
    final centre = Offset(w / 2, h / 2);
    if (value == 'draw2') {
      _paintMiniCards(canvas, centre, w * 0.20, 2);
      return;
    }
    if (_label.isNotEmpty) {
      _text(
        canvas,
        _label,
        centre,
        w * (_label.length > 2 ? 0.30 : 0.42),
        ink,
      );
      return;
    }
    _paintGlyph(canvas, centre, w * 0.36, ink);
  }

  void _paintMiniCards(Canvas canvas, Offset centre, double cw, int count) {
    final ch = cw * 1.4;
    for (var i = 0; i < count; i++) {
      final dx = count == 2 ? (i == 0 ? -cw * 0.30 : cw * 0.30) : 0.0;
      final dy = count == 2 ? (i == 0 ? -ch * 0.12 : ch * 0.12) : 0.0;
      final r = RRect.fromRectAndRadius(
        Rect.fromCenter(center: centre.translate(dx, dy), width: cw, height: ch),
        Radius.circular(cw * 0.16),
      );
      canvas.drawRRect(r, Paint()..color = UnoFaceColors.black.withValues(alpha: 0.85));
      canvas.drawRRect(
        r.deflate(cw * 0.10),
        Paint()..color = Colors.white,
      );
    }
  }

  void _paintWildFour(Canvas canvas, double w, double h) {
    if (value != 'wild_draw4') return;
    _paintMiniCards(canvas, Offset(w / 2, h / 2), w * 0.17, 2);
  }

  void _paintQuadrantOval(Canvas canvas, double w, double h) {
    canvas.save();
    canvas.translate(w / 2, h / 2);
    canvas.rotate(-math.pi / 9);
    final oval = Rect.fromCenter(
      center: Offset.zero,
      width: w * 0.82,
      height: h * 0.58,
    );
    canvas.drawOval(
      oval,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.10)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.02),
    );
    canvas.drawOval(oval, Paint()..color = Colors.white);
    _paintQuadrants(canvas, w * 0.52);
    canvas.restore();
  }

  String _cornerGlyph() {
    switch (value) {
      case 'skip':
        return 'X';
      case 'reverse':
        return 'R';
      case 'wild':
        return 'W';
      case 'wild_draw4':
        return '+4';
      default:
        return '';
    }
  }

  void _paintQuadrants(Canvas canvas, double r) {
    const colours = [
      UnoFaceColors.red,
      UnoFaceColors.yellow,
      UnoFaceColors.green,
      UnoFaceColors.blue,
    ];
    const angles = [
      math.pi / 4,
      3 * math.pi / 4,
      5 * math.pi / 4,
      7 * math.pi / 4,
    ];
    for (var i = 0; i < 4; i++) {
      final c = Offset(
        math.cos(angles[i]) * r * 0.5,
        math.sin(angles[i]) * r * 0.5,
      );
      canvas.drawOval(
        Rect.fromCenter(center: c, width: r * 0.64, height: r * 0.46),
        Paint()..color = colours[i],
      );
    }
  }

  void _paintGlyph(Canvas canvas, Offset centre, double size, Color ink) {
    final paint = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = size * 0.17
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (value == 'skip') {
      canvas.drawCircle(centre, size * 0.46, paint);
      canvas.drawLine(
        centre.translate(-size * 0.33, size * 0.33),
        centre.translate(size * 0.33, -size * 0.33),
        paint,
      );
      return;
    }
    if (value == 'reverse') {
      _paintReverseArrow(canvas, centre.translate(0, -size * 0.16), size, paint);
      canvas.save();
      canvas.translate(centre.dx, centre.dy);
      canvas.rotate(math.pi);
      _paintReverseArrow(canvas, Offset(0, -size * 0.16), size, paint);
      canvas.restore();
      return;
    }
    if (value == 'wild') {
      canvas.save();
      canvas.translate(centre.dx, centre.dy);
      _paintQuadrants(canvas, size * 1.15);
      canvas.restore();
    }
  }

  void _paintReverseArrow(
    Canvas canvas,
    Offset origin,
    double size,
    Paint paint,
  ) {
    final shaftY = origin.dy;
    canvas.drawLine(
      Offset(origin.dx - size * 0.42, shaftY),
      Offset(origin.dx + size * 0.26, shaftY),
      paint,
    );
    final head = Path()
      ..moveTo(origin.dx + size * 0.44, shaftY)
      ..lineTo(origin.dx + size * 0.16, shaftY - size * 0.20)
      ..moveTo(origin.dx + size * 0.44, shaftY)
      ..lineTo(origin.dx + size * 0.16, shaftY + size * 0.20);
    canvas.drawPath(head, paint);
  }

  void _paintCorners(Canvas canvas, double w, double h) {
    final corner = _label.isNotEmpty ? _label : _cornerGlyph();
    if (corner.isEmpty) return;
    final fs = w * (corner.length > 2 ? 0.15 : 0.17);
    _text(canvas, corner, Offset(w * 0.22, h * 0.145), fs, Colors.white);
    canvas.save();
    canvas.translate(w * 0.78, h * 0.855);
    canvas.rotate(math.pi);
    _text(canvas, corner, Offset.zero, fs, Colors.white);
    canvas.restore();
  }

  void _paintGloss(Canvas canvas, double w, double h) {
    final sweep = Path()
      ..moveTo(-w * 0.1, h * 0.62)
      ..lineTo(w * 0.62, -h * 0.1)
      ..lineTo(w * 1.1, -h * 0.1)
      ..lineTo(w * 0.24, h * 0.78)
      ..close();
    canvas.drawPath(
      sweep,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.20),
            Colors.white.withValues(alpha: 0.02),
          ],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );
  }

  void _text(
    Canvas canvas,
    String text,
    Offset centre,
    double fontSize,
    Color ink,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: ink,
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          height: 1,
          shadows: [
            Shadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: fontSize * 0.10,
              offset: Offset(0, fontSize * 0.03),
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset(centre.dx - painter.width / 2, centre.dy - painter.height / 2),
    );
  }

  @override
  bool shouldRepaint(_UnoCardPainter old) =>
      old.color != color || old.value != value;
}

class _UnoBackPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(w * 0.13)),
      Paint()..color = Colors.white,
    );
    final inner = RRect.fromRectAndRadius(
      rect.deflate(w * 0.055),
      Radius.circular(w * 0.10),
    );
    canvas.save();
    canvas.clipRRect(inner);
    canvas.drawRRect(inner, Paint()..color = UnoFaceColors.black);
    final rand = math.Random(11);
    final grain = Paint()..strokeWidth = math.max(0.6, w * 0.006);
    for (var i = 0; i < 80; i++) {
      final x = inner.left + rand.nextDouble() * inner.width;
      final y = inner.top + rand.nextDouble() * inner.height;
      final len = w * (0.02 + rand.nextDouble() * 0.05);
      grain.color = Colors.white.withValues(alpha: 0.04);
      canvas.drawLine(Offset(x, y), Offset(x + len, y + len * 0.35), grain);
    }
    canvas.restore();

    canvas.save();
    canvas.translate(w / 2, h / 2);
    canvas.rotate(-math.pi / 9);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: w * 0.74, height: h * 0.50),
      Paint()..color = const Color(0xFFC4201B),
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: w * 0.74, height: h * 0.50),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, w * 0.012)
        ..color = Colors.white.withValues(alpha: 0.55),
    );
    canvas.restore();

    const dots = [
      UnoFaceColors.yellow,
      UnoFaceColors.green,
      UnoFaceColors.blue,
      Colors.white,
    ];
    for (var i = 0; i < 4; i++) {
      canvas.drawCircle(
        Offset(w * (0.32 + 0.12 * i), h * 0.5),
        w * 0.05,
        Paint()..color = dots[i],
      );
    }

    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(w * 0.13)));
    final sweep = Path()
      ..moveTo(-w * 0.1, h * 0.62)
      ..lineTo(w * 0.62, -h * 0.1)
      ..lineTo(w * 1.1, -h * 0.1)
      ..lineTo(w * 0.24, h * 0.78)
      ..close();
    canvas.drawPath(
      sweep,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.16),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_UnoBackPainter old) => false;
}
"""

UNO_CARD_OLD_HEAD = '  Widget _buildUnoCardVisual({'
UNO_CARD_OLD_START = '  Widget _buildUnoCardVisual('
UNO_CARD_OLD_END = '  Widget _miniMark('

UNO_CARD_NEW = """  // KIVOO_UNO_CARD_ART: every card in the game now renders through
  // UnoCardFace, so the hand, the discard pile and previews all share one
  // classic card design. Signature is unchanged: callers keep working.
  Widget _buildUnoCardVisual(
    Map<String, dynamic> card, {
    required bool playable,
    required bool compact,
    bool tableStyle = false,
  }) {
    return UnoCardFace(
      color: card['color']?.toString() ?? 'wild',
      value: card['value']?.toString() ?? '',
      width: compact ? 74.0 : 96.0,
      dimmed: !playable && !tableStyle,
      lifted: playable,
    );
  }

"""


def write_card_face() -> int:
    src = open(CARD_FACE_PATH, encoding='utf-8').read() if __import__('os').path.exists(CARD_FACE_PATH) else ''
    if src == CARD_FACE_DART:
        print('card face already current')
        return 0
    open(CARD_FACE_PATH, 'w', encoding='utf-8').write(CARD_FACE_DART)
    print('wrote', CARD_FACE_PATH)
    return 0


def patch_uno_cards() -> int:
    src = open(UNO_PATH, encoding='utf-8').read()
    if 'UnoCardFace' in src and CARD_FACE_MARKER + '_WIRED' in src:
        print('uno cards already wired')
        return 0
    if 'import ' not in src:
        print('uno import anchor missing - skipping')
        return 0
    if "import 'uno_card_face.dart';" not in src:
        first = src.index('import ')
        src = src[:first] + "import 'uno_card_face.dart';\n" + src[first:]
    start = src.find(UNO_CARD_OLD_START)
    end = src.find(UNO_CARD_OLD_END, start + 1) if start >= 0 else -1
    if start < 0 or end < 0 or end <= start:
        print('uno card visual anchor missing - skipping', start, end)
        open(UNO_PATH, 'w', encoding='utf-8').write(src)
        return 0
    src = src[:start] + UNO_CARD_NEW + src[end:]
    src = src.replace(UNO_CARD_OLD_START, '  // KIVOO_UNO_CARD_ART_WIRED\n' + UNO_CARD_OLD_START, 1) if False else src
    open(UNO_PATH, 'w', encoding='utf-8').write(src)
    print('wired card art into', UNO_PATH)
    return 0


UNO_TABLE_PATH = 'lib/uno_table.dart'
UNO_TABLE_MARKER = 'KIVOO_UNO_TABLE'

UNO_TABLE_DART = r"""// KIVOO_UNO_TABLE: the UNO game surface.
//
// Presentation only. Every value and every action comes from UnoGameScreen;
// this widget draws the table: felt with depth and a rim, the opponent plate
// and their hand, the discard pile as the anchor with the current colour
// ringed around it, the draw stack, and a full-width fanned hand.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'uno_card_face.dart';

class UnoTable extends StatelessWidget {
  const UnoTable({
    super.key,
    required this.isArabic,
    required this.isDarkMode,
    required this.myName,
    required this.opponentName,
    required this.opponentCount,
    required this.myHand,
    required this.topColor,
    required this.topValue,
    required this.currentColor,
    required this.drawCount,
    required this.canAct,
    required this.status,
    required this.winnerName,
    required this.opponentLeft,
    required this.isPlayable,
    required this.onPlay,
    required this.onDraw,
    required this.onReaction,
    required this.onRematch,
    required this.onLeave,
    required this.reactions,
  });

  final bool isArabic;
  final bool isDarkMode;
  final String myName;
  final String opponentName;
  final int opponentCount;
  final List<Map<String, dynamic>> myHand;
  final String topColor;
  final String topValue;
  final String currentColor;
  final int drawCount;
  final bool canAct;
  final String status;
  final String winnerName;
  final bool opponentLeft;
  final bool Function(Map<String, dynamic>) isPlayable;
  final void Function(Map<String, dynamic>) onPlay;
  final VoidCallback onDraw;
  final void Function(String) onReaction;
  final VoidCallback onRematch;
  final VoidCallback onLeave;
  final List<String> reactions;

  Color get _inkSoft => Colors.white70;

  String get _yourTurn => isArabic ? 'دورك' : 'Your turn';
  String get _theirTurn => isArabic ? 'دور الخصم' : 'Their turn';
  String get _cardsWord => isArabic ? 'كارت' : 'cards';

  @override
  Widget build(BuildContext context) {
    final tint = UnoFaceColors.of(currentColor);
    final finished = status == 'finished';
    return Container(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.1),
          radius: 1.1,
          colors: <Color>[
            Color(0xFF1B6B4A),
            Color(0xFF12503A),
            Color(0xFF08281E),
          ],
          stops: <double>[0.0, 0.55, 1.0],
        ),
      ),
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _FeltPainter(tint: tint)),
            ),
          ),
          Column(
            children: <Widget>[
              _opponentPlate(),
              Expanded(child: _playArea(tint)),
              _handFan(),
              _bottomBar(),
            ],
          ),
          if (finished) _resultOverlay(),
          if (opponentLeft && !finished) _notice(),
        ],
      ),
    );
  }

  Widget _opponentPlate() {
    final backs = math.min(opponentCount, 7);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.fromLTRB(8, 6, 16, 6),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.30),
              borderRadius: BorderRadius.circular(40),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: <Color>[Color(0xFFE5322D), Color(0xFF1C86D6)],
                    ),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Center(
                    child: Text(
                      opponentName.isEmpty
                          ? '?'
                          : opponentName.substring(0, 1).toUpperCase(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      opponentName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '$opponentCount $_cardsWord',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Spacer(),
          SizedBox(
            height: 66,
            width: 52.0 + (backs - 1) * 20.0,
            child: Stack(
              children: <Widget>[
                for (var i = 0; i < backs; i++)
                  Positioned(
                    left: i * 20.0,
                    top: 4,
                    child: Transform.rotate(
                      angle: (i - (backs - 1) / 2) * 0.06,
                      child: const UnoCardBack(width: 48),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _playArea(Color tint) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final big = math.min(c.maxWidth * 0.34, c.maxHeight * 0.62);
        final card = math.max(big, 96.0);
        final small = card * 0.74;
        return Stack(
          alignment: Alignment.center,
          children: <Widget>[
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.10),
                      width: 2,
                    ),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[
                        Colors.white.withValues(alpha: 0.05),
                        Colors.black.withValues(alpha: 0.10),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Container(
              width: card * 1.5,
              height: card * 1.5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: <Color>[
                    tint.withValues(alpha: 0.34),
                    tint.withValues(alpha: 0.10),
                    Colors.transparent,
                  ],
                  stops: const <double>[0.55, 0.80, 1.0],
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                GestureDetector(
                  onTap: canAct ? onDraw : null,
                  child: Stack(
                    children: <Widget>[
                      for (var i = 2; i >= 0; i--)
                        Positioned(
                          left: i * 5.0,
                          top: i * 5.0,
                          child: UnoCardBack(width: small),
                        ),
                      SizedBox(
                        width: small + 12,
                        height: small * 1.42 + 12,
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.60),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '$drawCount',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: card * 0.30),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  transitionBuilder: (Widget child, Animation<double> a) {
                    return FadeTransition(
                      opacity: a,
                      child: ScaleTransition(
                        scale: Tween<double>(begin: 0.82, end: 1).animate(a),
                        child: child,
                      ),
                    );
                  },
                  child: Transform.rotate(
                    key: ValueKey<String>('$topColor-$topValue'),
                    angle: 0.05,
                    child: UnoCardFace(
                      color: topColor,
                      value: topValue,
                      width: card,
                    ),
                  ),
                ),
              ],
            ),
            Positioned(
              bottom: 10,
              child: _turnBanner(),
            ),
          ],
        );
      },
    );
  }

  Widget _turnBanner() {
    final mine = canAct;
    return TweenAnimationBuilder<double>(
      key: ValueKey<bool>(mine),
      tween: Tween<double>(begin: 0.84, end: 1),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutBack,
      builder: (BuildContext context, double v, Widget? child) {
        return Transform.scale(scale: v, child: child);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 9),
        decoration: BoxDecoration(
          color: mine
              ? const Color(0xFF2FA84F).withValues(alpha: 0.30)
              : Colors.black.withValues(alpha: 0.42),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: mine
                ? const Color(0xFF34D399).withValues(alpha: 0.85)
                : Colors.white.withValues(alpha: 0.14),
            width: 1.5,
          ),
          boxShadow: mine
              ? <BoxShadow>[
                  BoxShadow(
                    color: const Color(0xFF34D399).withValues(alpha: 0.35),
                    blurRadius: 18,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: Text(
          mine ? _yourTurn : _theirTurn,
          style: TextStyle(
            color: mine ? const Color(0xFF9BF6C0) : Colors.white70,
            fontSize: 15,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.4,
          ),
        ),
      ),
    );
  }

  Widget _handFan() {
    return SizedBox(
      height: 190,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints c) {
          final n = myHand.length;
          if (n == 0) {
            return Center(
              child: Text(
                isArabic ? 'لا كروت' : 'No cards',
                style: TextStyle(color: _inkSoft),
              ),
            );
          }
          final cardW = math.min(
            math.max(c.maxWidth / (n <= 4 ? 4.4 : 6.2), 56.0),
            96.0,
          );
          final usable = math.max(c.maxWidth - 24 - cardW, 0.0);
          final step = n <= 1 ? 0.0 : math.min(cardW * 0.70, usable / (n - 1));
          final total = cardW + step * (n - 1);
          final startX = math.max((c.maxWidth - total) / 2, 12.0);
          return TweenAnimationBuilder<double>(
            key: ValueKey<int>(n),
            tween: Tween<double>(begin: 0, end: 1),
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            builder: (BuildContext context, double v, Widget? child) {
              return Opacity(
                opacity: v,
                child: Transform.translate(
                  offset: Offset(0, (1 - v) * 34),
                  child: child,
                ),
              );
            },
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                for (var i = 0; i < n; i++)
                  Positioned(
                    left: startX + step * i,
                    top: 26 - (canAct && isPlayable(myHand[i]) ? 10 : 0),
                    child: Transform.rotate(
                      angle: (i - (n - 1) / 2) * 0.028,
                      child: _handCard(myHand[i], cardW),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _handCard(Map<String, dynamic> card, double width) {
    final playable = canAct && isPlayable(card);
    return GestureDetector(
      onTap: playable ? () => onPlay(card) : null,
      child: Opacity(
        opacity: playable ? 1 : 0.76,
        child: UnoCardFace(
          color: card['color']?.toString() ?? 'wild',
          value: card['value']?.toString() ?? '',
          width: width,
          lifted: playable,
        ),
      ),
    );
  }

  Widget _bottomBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
      child: Row(
        children: <Widget>[
          for (final emoji in reactions.take(4))
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onTap: () => onReaction(emoji),
                child: Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(emoji, style: const TextStyle(fontSize: 15)),
                ),
              ),
            ),
          const Spacer(),
          GestureDetector(
            onTap: () => onReaction('\u{1F525}'),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFE5322D),
                borderRadius: BorderRadius.circular(18),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: const Color(0xFFE5322D).withValues(alpha: 0.45),
                    blurRadius: 16,
                  ),
                ],
              ),
              child: const Text(
                'UNO!',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.4,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _resultOverlay() {
    return Positioned.fill(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        builder: (BuildContext context, double v, Widget? child) {
          return Opacity(
            opacity: v,
            child: Transform.scale(scale: 0.92 + 0.08 * v, child: child),
          );
        },
        child: Container(
          color: Colors.black.withValues(alpha: 0.66),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  isArabic ? 'انتهت اللعبة' : 'Game over',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  isArabic ? 'الفائز: $winnerName' : 'Winner: $winnerName',
                  style: const TextStyle(
                    color: Color(0xFF34D399),
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    ElevatedButton(
                      onPressed: onRematch,
                      child: Text(isArabic ? 'لعبة جديدة' : 'Rematch'),
                    ),
                    const SizedBox(width: 10),
                    TextButton(
                      onPressed: onLeave,
                      child: Text(
                        isArabic ? 'خروج' : 'Leave',
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _notice() {
    return Positioned(
      left: 16,
      right: 16,
      top: 84,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          isArabic ? 'خصمك خرج من الغرفة' : 'Your opponent left the room',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _FeltPainter extends CustomPainter {
  _FeltPainter({required this.tint});

  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.022)
      ..strokeWidth = 1;
    const gap = 26.0;
    for (var x = -size.height; x < size.width; x += gap) {
      canvas.drawLine(Offset(x, 0), Offset(x + size.height, size.height), grid);
    }
    final vignette = Paint()
      ..shader = RadialGradient(
        center: Alignment.center,
        radius: 0.95,
        colors: <Color>[
          Colors.transparent,
          Colors.black.withValues(alpha: 0.34),
        ],
        stops: const <double>[0.55, 1.0],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, vignette);
  }

  @override
  bool shouldRepaint(_FeltPainter old) => old.tint != tint;
}
"""

UNO_TABLE_IMPORT = "import 'uno_table.dart';"

UNO_TABLE_NEW = """                  return SafeArea(
                    child: UnoTable(
                      isArabic: isArabic,
                      isDarkMode: widget.isDarkMode,
                      myName: _playerName(
                        players.cast<Map<String, dynamic>>(),
                        _myUid,
                        isArabic: isArabic,
                      ),
                      opponentName: players
                          .where(
                            (p) => (p['id']?.toString() ?? '') != _myUid,
                          )
                          .map((p) => (p['name'] ?? '').toString())
                          .firstWhere(
                            (n) => n.isNotEmpty,
                            orElse: () => isArabic ? 'الخصم' : 'Opponent',
                          ),
                      opponentCount: players
                          .where(
                            (p) => (p['id']?.toString() ?? '') != _myUid,
                          )
                          .map(
                            (p) => p['hand'] is List
                                ? (p['hand'] as List).length
                                : 0,
                          )
                          .fold<int>(0, (a, b) => a + b),
                      myHand: myHand,
                      topColor: topCard['color']?.toString() ?? currentColor,
                      topValue: topCard['value']?.toString() ?? currentValue,
                      currentColor: currentColor,
                      drawCount: drawPile.length,
                      canAct: canAct,
                      status: status,
                      winnerName: _playerName(
                        players.cast<Map<String, dynamic>>(),
                        winnerUid,
                        isArabic: isArabic,
                      ),
                      opponentLeft: opponentLeft,
                      isPlayable: (card) => _isPlayable(card: card, room: room),
                      onPlay: (card) => _playCard(card),
                      onDraw: () => _drawAndEndTurn(
                        room,
                        myDoc?.first.data() ?? <String, dynamic>{},
                      ),
                      onReaction: (emoji) => _sendReaction(emoji),
                      onRematch: _requestRematch,
                      onLeave: _confirmLeave,
                      reactions: _reactionChoices,
                    ),
                  );"""

UNO_CLOSERS = "\n                },\n              );\n            },\n          ),\n        ),\n      ),\n    );\n  }\n\n"


def write_uno_table() -> int:
    import os
    src = open(UNO_TABLE_PATH, encoding='utf-8').read() if os.path.exists(UNO_TABLE_PATH) else ''
    if src == UNO_TABLE_DART:
        print('uno table already current')
        return 0
    open(UNO_TABLE_PATH, 'w', encoding='utf-8').write(UNO_TABLE_DART)
    print('wrote', UNO_TABLE_PATH)
    return 0


def patch_uno_table() -> int:
    src = open(UNO_PATH, encoding='utf-8').read()
    if 'UnoTable(' in src:
        print('uno table already wired')
        return 0
    if UNO_TABLE_IMPORT not in src:
        first = src.index('import ')
        src = src[:first] + UNO_TABLE_IMPORT + '\n' + src[first:]
    start = src.find('                  return SafeArea(')
    end = src.find('  Widget _buildRoomFallback(')
    if start < 0 or end < 0 or end <= start:
        print('uno table anchors missing', start, end)
        open(UNO_PATH, 'w', encoding='utf-8').write(src)
        return 0
    tail = src[end - 140:end]
    if not tail.endswith(UNO_CLOSERS):
        print('uno table tail mismatch - skipping')
        open(UNO_PATH, 'w', encoding='utf-8').write(src)
        return 0
    src = src[:start] + UNO_TABLE_NEW + UNO_CLOSERS + src[end:]
    open(UNO_PATH, 'w', encoding='utf-8').write(src)
    print('wired UNO table into', UNO_PATH)
    return 0


LOBBY_READY_OLD = """                            style: ElevatedButton.styleFrom(
                              backgroundColor: isReady
                                  ? Colors.redAccent
                                  : Colors.green,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text(
                              isReady ? _t('not_ready') : _t('ready'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),"""

LOBBY_READY_NEW = """                            style: ElevatedButton.styleFrom(
                              // KIVOO_READY_LABEL_FIX: green only when you
                              // really are ready.
                              backgroundColor: isReady
                                  ? const Color(0xFF2E7D32)
                                  : const Color(0xFF455A64),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            // KIVOO_READY_LABEL_FIX: this used to print the
                            // state you would switch TO, so a ready player read
                            // "NOT READY" and the host and the guest saw two
                            // different truths. It now states what is true and
                            // what the tap does.
                            child: Text(
                              isReady
                                  ? (isArabic
                                      ? 'أنت مستعد — اضغط للإلغاء'
                                      : "You're ready - tap to cancel")
                                  : (isArabic
                                      ? 'اضغط للاستعداد'
                                      : 'Tap to get ready'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),"""



CREDITS_PATH = 'CREDITS.md'

CREDITS_MD = """# Credits

## Card art

The UNO-style card faces in `lib/uno_card_face.dart` are drawn in code for this
app. Their symbol shapes (reverse arrows, skip bar, two mini cards for +2, four
quadrants for wild, four mini cards for +4) were informed by:

- "4 Colour Cards (CC0)" by VerzatileDev - https://verzatiledev.itch.io/4colour
  Licence: CC0 1.0 Universal (public domain dedication).
  No files from that pack are shipped in this repository.

No Mattel artwork, logo or other UNO trademark material is used. UNO is a
trademark of Mattel; the card faces here are original drawings.
"""


def write_credits() -> int:
    import os
    src = open(CREDITS_PATH, encoding='utf-8').read() if os.path.exists(CREDITS_PATH) else ''
    if src == CREDITS_MD:
        print('credits already current')
        return 0
    open(CREDITS_PATH, 'w', encoding='utf-8').write(CREDITS_MD)
    print('wrote', CREDITS_PATH)
    return 0



STYLES_PATH = 'lib/uno_card_styles.dart'

STYLES_DART = r"""// KIVOO_UNO_CARD_STYLES: debug-only preview of four UNO card styles.
//
// Reachable only through the URL fragment "#cardstyles"; there is no menu entry
// and the game never imports it. Presentation only: no game state is read here.
// All four styles are our own drawings. No third-party artwork is used.

import 'dart:math' as math;

import 'package:flutter/material.dart';

enum UnoCardStyle { classic, glossy, minimal, boldDark }

extension UnoCardStyleText on UnoCardStyle {
  String get letter {
    switch (this) {
      case UnoCardStyle.classic:
        return 'A';
      case UnoCardStyle.glossy:
        return 'B';
      case UnoCardStyle.minimal:
        return 'C';
      case UnoCardStyle.boldDark:
        return 'D';
    }
  }

  String get title {
    switch (this) {
      case UnoCardStyle.classic:
        return 'Real UNO';
      case UnoCardStyle.glossy:
        return 'Glossy 3D';
      case UnoCardStyle.minimal:
        return 'Modern minimal';
      case UnoCardStyle.boldDark:
        return 'Bold dark';
    }
  }
}

class UnoCardSample {
  const UnoCardSample(this.color, this.value);
  final String color;
  final String value;
}

const List<UnoCardSample> unoCardSamples = [
  UnoCardSample('red', '7'),
  UnoCardSample('blue', 'skip'),
  UnoCardSample('green', 'draw2'),
  UnoCardSample('yellow', 'reverse'),
  UnoCardSample('wild', 'wild'),
  UnoCardSample('wild', 'wild_draw4'),
  UnoCardSample('back', 'back'),
];

Color unoStyleColour(String name) {
  switch (name) {
    case 'red':
      return const Color(0xFFD8261F);
    case 'yellow':
      return const Color(0xFFF2C410);
    case 'green':
      return const Color(0xFF1E9E45);
    case 'blue':
      return const Color(0xFF1478C8);
    default:
      return const Color(0xFF151515);
  }
}

class UnoStyledCard extends StatelessWidget {
  const UnoStyledCard({
    super.key,
    required this.style,
    required this.color,
    required this.value,
    this.width = 96,
    this.material = false,
  });

  final UnoCardStyle style;
  final String color;
  final String value;
  final double width;
  final bool material;

  double get height => width * 1.4;

  @override
  Widget build(BuildContext context) {
    final shadows = <BoxShadow>[];
    switch (style) {
      case UnoCardStyle.classic:
        // Flat print look: no shadow, no gradient, no texture.
        break;
      case UnoCardStyle.glossy:
        shadows.add(
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.55),
            blurRadius: width * 0.22,
            offset: Offset(0, width * 0.10),
          ),
        );
        break;
      case UnoCardStyle.minimal:
        shadows.add(
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: width * 0.04,
            offset: Offset(0, width * 0.015),
          ),
        );
        break;
      case UnoCardStyle.boldDark:
        shadows.add(
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.50),
            blurRadius: width * 0.16,
            offset: Offset(0, width * 0.07),
          ),
        );
        break;
    }

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(width * 0.12),
        boxShadow: shadows,
      ),
      child: CustomPaint(
        painter: _StyledCardPainter(
          style: style,
          color: color,
          value: value,
          width: width,
          material: material,
        ),
        isComplex: true,
        willChange: false,
      ),
    );
  }
}

class _StyledCardPainter extends CustomPainter {
  _StyledCardPainter({
    required this.style,
    required this.color,
    required this.value,
    required this.width,
    this.material = false,
  });

  final UnoCardStyle style;
  final String color;
  final String value;
  final double width;
  final bool material;

  bool get _isBack => value == 'back' || color == 'back';
  bool get _isWild => color == 'wild';
  Color get _base => unoStyleColour(color);

  String get _label {
    switch (value) {
      case 'draw2':
        return '+2';
      case 'wild_draw4':
        return '+4';
      case 'skip':
      case 'reverse':
      case 'wild':
      case 'back':
        return '';
      default:
        return value;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (_isBack) {
      _paintBack(canvas, size);
      return;
    }
    switch (style) {
      case UnoCardStyle.classic:
        _paintClassic(canvas, w, h);
        break;
      case UnoCardStyle.glossy:
        _paintGlossy(canvas, w, h);
        break;
      case UnoCardStyle.minimal:
        _paintMinimal(canvas, w, h);
        break;
      case UnoCardStyle.boldDark:
        _paintBoldDark(canvas, w, h);
        break;
    }
  }

  // ---------------------------------------------------------------- style A
  // Real UNO geometry, checked against the product shots: light card body with
  // the coloured face inset, a white ELLIPSE OUTLINE on the colour cards (the
  // colour shows through it), white symbols and values with a thick black
  // outline, and outlined white corner values.
  void _paintClassic(Canvas canvas, double w, double h) {
    if (material) {
      _paintContactShadow(canvas, w, h, w * 0.10);
    }
    final rect = Offset.zero & Size(w, h);
    final outer = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.10));
    canvas.drawRRect(outer, Paint()..color = const Color(0xFFF3F3F3));

    final face = RRect.fromRectAndRadius(
      rect.deflate(w * 0.05),
      Radius.circular(w * 0.075),
    );
    final isDark = _isWild || value == 'wild_draw4';
    canvas.drawRRect(
      face,
      Paint()..color = isDark ? const Color(0xFF121212) : _base,
    );

    final oval = Rect.fromCenter(
      center: Offset.zero,
      width: h * 0.86,
      height: w * 0.62,
    );
    canvas.save();
    canvas.clipRRect(face);
    canvas.translate(w / 2, h / 2);
    canvas.rotate(-math.pi / 9);
    if (isDark) {
      canvas.drawOval(oval, Paint()..color = const Color(0xFFF2F2F2));
    } else {
      canvas.drawOval(
        oval,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.045
          ..color = const Color(0xFFF7F7F7),
      );
    }
    if (value == 'wild') {
      _paintWildQuadrants(canvas, oval);
    }
    canvas.restore();

    _paintRealCentre(canvas, w, h);
    _paintRealCorners(canvas, w, h);
    if (material) {
      _paintMaterialFinish(canvas, w, h, w * 0.10);
    }
  }

  void _paintWildQuadrants(Canvas canvas, Rect oval) {
    canvas.save();
    canvas.clipPath(Path()..addOval(oval));
    final cx = oval.center.dx;
    final cy = oval.center.dy;
    canvas.drawRect(
      Rect.fromLTRB(oval.left, oval.top, cx, cy),
      Paint()..color = const Color(0xFFD8261F),
    );
    canvas.drawRect(
      Rect.fromLTRB(cx, oval.top, oval.right, cy),
      Paint()..color = const Color(0xFF1478C8),
    );
    canvas.drawRect(
      Rect.fromLTRB(oval.left, cy, cx, oval.bottom),
      Paint()..color = const Color(0xFFF2C410),
    );
    canvas.drawRect(
      Rect.fromLTRB(cx, cy, oval.right, oval.bottom),
      Paint()..color = const Color(0xFF1E9E45),
    );
    canvas.restore();
  }

  void _paintRealCentre(Canvas canvas, double w, double h) {
    final centre = Offset(w / 2, h / 2);
    if (value == 'wild') {
      _paintWildWord(canvas, centre, w * 0.72);
      return;
    }
    if (value == 'wild_draw4') {
      _paintMiniCards(
        canvas,
        centre,
        w * 0.22,
        count: 4,
        colours: const [
          Color(0xFF1E9E45),
          Color(0xFF1478C8),
          Color(0xFFD8261F),
          Color(0xFFF2C410),
        ],
      );
      return;
    }
    if (value == 'draw2') {
      _paintMiniCards(canvas, centre, w * 0.26, count: 2);
      return;
    }
    if (value == 'skip') {
      _paintSkip(canvas, centre, w * 0.50);
      return;
    }
    if (value == 'reverse') {
      _paintReverse(canvas, centre, w * 0.60);
      return;
    }
    _textOutlined(
      canvas,
      value,
      centre,
      w * 0.66,
      Colors.white,
      const Color(0xFF1A1A1A),
    );
  }

  void _paintWildWord(Canvas canvas, Offset centre, double targetWidth) {
    // The app's own wordmark on the wild card: one UNO colour per letter,
    // scaled so the whole word spans targetWidth.
    const letters = ['K', 'i', 'n', 'o'];
    const colours = [
      Color(0xFFD8261F),
      Color(0xFF1478C8),
      Color(0xFF1E9E45),
      Color(0xFFF2C410),
    ];
    var fs = targetWidth / 3.0;
    var total = 0.0;
    for (final letter in letters) {
      total += _measure(letter, fs);
    }
    if (total > 0) {
      fs = fs * (targetWidth / total);
    }
    var x = centre.dx - targetWidth / 2;
    for (var i = 0; i < letters.length; i++) {
      final lw = _measure(letters[i], fs);
      final outline = TextPainter(
        text: TextSpan(
          text: letters[i],
          style: TextStyle(
            fontSize: fs,
            fontWeight: FontWeight.w900,
            height: 1,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = fs * 0.16
              ..strokeJoin = StrokeJoin.round
              ..color = const Color(0xFF1A1A1A),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      outline.paint(canvas, Offset(x, centre.dy - outline.height / 2));
      final fill = TextPainter(
        text: TextSpan(
          text: letters[i],
          style: TextStyle(
            fontSize: fs,
            fontWeight: FontWeight.w900,
            height: 1,
            color: colours[i],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      fill.paint(canvas, Offset(x, centre.dy - fill.height / 2));
      x += lw;
    }
  }

  double _measure(String text, double fs) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: fs, fontWeight: FontWeight.w900, height: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    return painter.width;
  }

  void _paintRealCorners(Canvas canvas, double w, double h) {
    if (value == 'skip' || value == 'reverse') {
      void cornerSymbol(Offset c) {
        if (value == 'skip') {
          _paintSkip(canvas, c, w * 0.22);
        } else {
          _paintReverse(canvas, c, w * 0.25);
        }
      }

      cornerSymbol(Offset(w * 0.190, h * 0.150));
      canvas.save();
      canvas.translate(w * 0.810, h * 0.850);
      canvas.rotate(math.pi);
      cornerSymbol(Offset.zero);
      canvas.restore();
      return;
    }
    if (value == 'wild') {
      _paintQuadrantOval(canvas, Offset(w * 0.215, h * 0.165), w * 0.17);
      canvas.save();
      canvas.translate(w * 0.785, h * 0.835);
      canvas.rotate(math.pi);
      _paintQuadrantOval(canvas, Offset.zero, w * 0.17);
      canvas.restore();
      return;
    }
    final corner = _label.isNotEmpty ? _label : _cornerGlyph();
    if (corner.isEmpty) return;
    final fs = w * 0.26;
    _textOutlined(
      canvas,
      corner,
      Offset(w * 0.205, h * 0.160),
      fs,
      Colors.white,
      const Color(0xFF1A1A1A),
    );
    canvas.save();
    canvas.translate(w * 0.795, h * 0.840);
    canvas.rotate(math.pi);
    _textOutlined(
      canvas,
      corner,
      Offset.zero,
      fs,
      Colors.white,
      const Color(0xFF1A1A1A),
    );
    canvas.restore();
  }

  void _paintQuadrantOval(Canvas canvas, Offset centre, double size) {
    const colours = [
      Color(0xFFD8261F),
      Color(0xFF1478C8),
      Color(0xFFF2C410),
      Color(0xFF1E9E45),
    ];
    final oval = Rect.fromCenter(
      center: centre,
      width: size,
      height: size * 0.72,
    );
    canvas.save();
    canvas.clipPath(Path()..addOval(oval));
    canvas.drawRect(
      Rect.fromLTRB(oval.left, oval.top, centre.dx, centre.dy),
      Paint()..color = colours[0],
    );
    canvas.drawRect(
      Rect.fromLTRB(centre.dx, oval.top, oval.right, centre.dy),
      Paint()..color = colours[1],
    );
    canvas.drawRect(
      Rect.fromLTRB(oval.left, centre.dy, centre.dx, oval.bottom),
      Paint()..color = colours[2],
    );
    canvas.drawRect(
      Rect.fromLTRB(centre.dx, centre.dy, oval.right, oval.bottom),
      Paint()..color = colours[3],
    );
    canvas.restore();
    canvas.drawOval(
      oval,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, size * 0.10)
        ..color = const Color(0xFFF2F2F2),
    );
  }

  void _paintSkip(Canvas canvas, Offset centre, double size) {
    // Real card: a white RING with a thick black outline, the card colour
    // showing through the hole, and a black bar across the diagonal.
    final ro = size * 0.46;
    final ri = size * 0.235;
    final ring = Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: centre, radius: ro))
      ..addOval(Rect.fromCircle(center: centre, radius: ri));
    canvas.drawPath(ring, Paint()..color = Colors.white);
    canvas.drawPath(
      ring,
      Paint()
        ..color = const Color(0xFF1A1A1A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = size * 0.085,
    );
    canvas.save();
    canvas.clipPath(
      Path()
        ..addOval(
          Rect.fromCircle(center: centre, radius: ro + size * 0.043),
        ),
    );
    canvas.drawLine(
      centre.translate(-ro, ro),
      centre.translate(ro, -ro),
      Paint()
        ..color = const Color(0xFF1A1A1A)
        ..strokeWidth = size * 0.17,
    );
    canvas.restore();
  }

  void _paintReverse(Canvas canvas, Offset centre, double size) {
    // Real card: two chunky BENT arrows, each with a right-angle elbow, one
    // pointing right along the top and one pointing left along the bottom,
    // interlocking in the middle.
    final s = size;
    final edge = Paint()
      ..color = const Color(0xFF1A1A1A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.055
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    final arrow = Path()
      ..moveTo(-0.36 * s, -0.30 * s)
      ..lineTo(0.13 * s, -0.30 * s)
      ..lineTo(0.13 * s, -0.41 * s)
      ..lineTo(0.47 * s, -0.205 * s)
      ..lineTo(0.13 * s, 0.00 * s)
      ..lineTo(0.13 * s, -0.11 * s)
      ..lineTo(-0.17 * s, -0.11 * s)
      ..lineTo(-0.17 * s, 0.20 * s)
      ..lineTo(-0.36 * s, 0.20 * s)
      ..close();

    void drawArrow() {
      canvas.drawPath(arrow, Paint()..color = Colors.white);
      canvas.drawPath(arrow, edge);
    }

    canvas.save();
    canvas.translate(centre.dx, centre.dy);
    drawArrow();
    canvas.restore();
    canvas.save();
    canvas.translate(centre.dx, centre.dy);
    canvas.rotate(math.pi);
    drawArrow();
    canvas.restore();
  }

  // ------------------------------------------------------------- material
  // Physical card stock under the same printed artwork: paper grain, a lit
  // rim with a dark line under it, a tight contact shadow and a gentle sheen
  // falloff. Restrained on purpose - no gloss sweep, no plastic highlight.
  void _paintContactShadow(Canvas canvas, double w, double h, double radius) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.02, h * 0.030, w * 0.96, h * 0.978),
        Radius.circular(radius),
      ),
      Paint()
        ..color = const Color(0x45000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.050),
    );
  }

  bool get _darkCard => _isBack || _isWild;

  void _paintPaperGrain(
    Canvas canvas,
    double w,
    double h,
    double radius,
    double density,
  ) {
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & Size(w, h), Radius.circular(radius)),
    );
    var seed = 20261201;
    int next() {
      seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
      return seed;
    }

    final count = (w * h / 11 * density).round();
    for (var i = 0; i < count; i++) {
      final x = (next() % 10000) / 10000.0 * w;
      final y = (next() % 10000) / 10000.0 * h;
      final light = next() % 2 == 0;
      final r = w * 0.0035 + (next() % 100) / 100.0 * w * 0.0035;
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()
          ..color = light ? const Color(0x0FFFFFFF) : const Color(0x0B000000),
      );
    }
    canvas.restore();
  }

  void _paintSheen(Canvas canvas, double w, double h, double radius) {
    final rect = Offset.zero & Size(w, h);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0x14FFFFFF),
            Color(0x00FFFFFF),
            Color(0x0D000000),
          ],
          stops: [0.0, 0.58, 1.0],
        ).createShader(rect),
    );
    canvas.restore();
  }

  void _paintCardEdge(Canvas canvas, double w, double h) {
    final rect = Offset.zero & Size(w, h);
    final rim = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.008, w * 0.008, w * 0.984, h - w * 0.016),
      Radius.circular(w * 0.115),
    );
    canvas.drawRRect(
      rim,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.018
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0x40FFFFFF),
            Color(0x10FFFFFF),
            Color(0x3D000000),
          ],
          stops: [0.0, 0.45, 1.0],
        ).createShader(rect),
    );
    canvas.save();
    canvas.translate(0, w * 0.012);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.008, w * 0.008, w * 0.984, h - w * 0.016),
        Radius.circular(w * 0.115),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.012
        ..color = const Color(0x1A000000),
    );
    canvas.restore();
  }

  void _paintMaterialFinish(Canvas canvas, double w, double h, double radius) {
    // Black stock shows speckle much more than colour stock, so the wilds and
    // the back get a thinner grain: card stock, not dust.
    _paintPaperGrain(canvas, w, h, radius, _darkCard ? 0.32 : 1.0);
    _paintSheen(canvas, w, h, radius);
    _paintCardEdge(canvas, w, h);
  }

  void _textOutlined(
    Canvas canvas,
    String text,
    Offset centre,
    double fontSize,
    Color fill,
    Color outline,
  ) {
    final styles = <TextStyle>[
      TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w900,
        height: 1,
        foreground: Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = fontSize * 0.14
          ..strokeJoin = StrokeJoin.round
          ..color = outline,
      ),
      TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w900,
        height: 1,
        color: fill,
      ),
    ];
    for (final style in styles) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(
        canvas,
        Offset(centre.dx - painter.width / 2, centre.dy - painter.height / 2),
      );
    }
  }

  // ---------------------------------------------------------------- style B
  void _paintGlossy(Canvas canvas, double w, double h) {
    final rect = Offset.zero & Size(w, h);
    final face = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.12));
    canvas.drawRRect(face, Paint()..color = Colors.white);
    final inner = RRect.fromRectAndRadius(
      rect.deflate(w * 0.045),
      Radius.circular(w * 0.09),
    );
    final base = _isWild ? const Color(0xFF151515) : _base;

    canvas.save();
    canvas.clipRRect(inner);
    canvas.drawRRect(inner, Paint()..color = base);
    canvas.drawRRect(
      inner,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.34),
            Colors.white.withValues(alpha: 0.04),
            Colors.black.withValues(alpha: 0.22),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(rect),
    );
    final spec = Rect.fromCenter(
      center: Offset(w * 0.30, h * 0.16),
      width: w * 0.62,
      height: h * 0.26,
    );
    canvas.drawOval(
      spec,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.30)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.06),
    );
    canvas.restore();

    canvas.drawRRect(
      inner.deflate(w * 0.012),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, w * 0.016)
        ..color = Colors.white.withValues(alpha: 0.55),
    );
    canvas.drawRRect(
      inner.deflate(w * 0.030),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.6, w * 0.010)
        ..color = Colors.black.withValues(alpha: 0.18),
    );

    _paintOval(canvas, w, h, tilt: -math.pi / 9, filled: true, shadowed: true);
    final ink = _isWild ? Colors.white : _base;
    _paintCentre(canvas, w, h, ink, 1.0);
    _paintCorners(canvas, w, h, Colors.white, 0.16, true);
  }

  // ---------------------------------------------------------------- style C
  void _paintMinimal(Canvas canvas, double w, double h) {
    final rect = Offset.zero & Size(w, h);
    final face = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.10));
    final base = _isWild ? const Color(0xFF151515) : _base;
    canvas.drawRRect(face, Paint()..color = base);
    canvas.drawRRect(
      face.deflate(w * 0.035),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, w * 0.012)
        ..color = Colors.white.withValues(alpha: 0.85),
    );
    final ink = _isWild ? Colors.white : Colors.white;
    _paintCentre(canvas, w, h, ink, 1.35);
    _paintCorners(canvas, w, h, Colors.white, 0.13, false, spaced: true);
  }

  // ---------------------------------------------------------------- style D
  void _paintBoldDark(Canvas canvas, double w, double h) {
    final rect = Offset.zero & Size(w, h);
    final face = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.12));
    canvas.drawRRect(face, Paint()..color = const Color(0xFF0E0E10));

    canvas.save();
    canvas.clipRRect(face);
    final band = Rect.fromLTWH(0, h * 0.055, w, h * 0.055);
    canvas.drawRect(
      band,
      Paint()..color = _isWild ? const Color(0xFFEDEDED) : _base,
    );
    canvas.drawRect(
      Rect.fromLTWH(w * 0.055, h * 0.83, w * 0.16, h * 0.045),
      Paint()..color = _isWild ? const Color(0xFFEDEDED) : _base,
    );
    canvas.restore();

    canvas.drawRRect(
      face.deflate(w * 0.012),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.7, w * 0.010)
        ..color = (_isWild ? const Color(0xFFEDEDED) : _base)
            .withValues(alpha: 0.75),
    );

    final ink = _isWild ? const Color(0xFFEDEDED) : _base;
    final glow = Paint()
      ..color = ink.withValues(alpha: 0.45)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.05);
    canvas.drawCircle(Offset(w * 0.5, h * 0.5), w * 0.22, glow);
    _paintCentre(canvas, w, h, ink, 1.15);
    _paintCorners(canvas, w, h, ink, 0.14, true);
  }

  // ------------------------------------------------------------------ back
  void _paintBack(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;
    final face = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.12));

    switch (style) {
      case UnoCardStyle.classic:
        if (material) {
          _paintContactShadow(canvas, w, h, w * 0.12);
        }
        canvas.drawRRect(face, Paint()..color = const Color(0xFFF3F3F3));
        final inner = RRect.fromRectAndRadius(
          rect.deflate(w * 0.05),
          Radius.circular(w * 0.075),
        );
        canvas.drawRRect(inner, Paint()..color = const Color(0xFF121212));
        // Real back: a tilted ellipse, long axis 0.80 of the card height and
        // short axis 0.62 of the card width, leaning top-right, with the UNO
        // wordmark scaled to span about 0.72 of the card width.
        canvas.save();
        canvas.clipRRect(inner);
        canvas.translate(w / 2, h / 2);
        canvas.rotate(math.pi * 25 / 180);
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset.zero,
            width: w * 0.62,
            height: h * 0.80,
          ),
          Paint()..color = const Color(0xFFD8261F),
        );
        canvas.restore();
        var unoFont = w * 0.30;
        final unoWidth = _measure('Kino', unoFont);
        if (unoWidth > 0) {
          unoFont = unoFont * (w * 0.72) / unoWidth;
        }
        canvas.save();
        canvas.translate(w / 2, h / 2);
        canvas.rotate(-math.pi / 12);
        _textOutlined(
          canvas,
          'Kino',
          Offset.zero,
          unoFont,
          const Color(0xFFF2C410),
          Colors.white,
        );
        canvas.restore();
        if (material) {
          _paintMaterialFinish(canvas, w, h, w * 0.12);
        }
        break;
      case UnoCardStyle.glossy:
        canvas.drawRRect(face, Paint()..color = Colors.white);
        final inner = RRect.fromRectAndRadius(
          rect.deflate(w * 0.045),
          Radius.circular(w * 0.09),
        );
        canvas.save();
        canvas.clipRRect(inner);
        canvas.drawRRect(inner, Paint()..color = const Color(0xFF121214));
        canvas.drawRRect(
          inner,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(-0.4, -0.6),
              radius: 1.1,
              colors: [
                Colors.white.withValues(alpha: 0.28),
                Colors.white.withValues(alpha: 0.02),
                Colors.black.withValues(alpha: 0.30),
              ],
            ).createShader(rect),
        );
        canvas.restore();
        canvas.save();
        canvas.translate(w / 2, h / 2);
        canvas.rotate(-math.pi / 9);
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: w * 0.72, height: h * 0.48),
          Paint()..color = const Color(0xFFC4201B),
        );
        canvas.restore();
        _paintDots(canvas, w, h, const Color(0xFF121214));
        break;
      case UnoCardStyle.minimal:
        canvas.drawRRect(face, Paint()..color = const Color(0xFF1A1A1C));
        canvas.drawRRect(
          face.deflate(w * 0.035),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.8, w * 0.012)
            ..color = Colors.white.withValues(alpha: 0.85),
        );
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset(w / 2, h / 2),
            width: w * 0.30,
            height: w * 0.30,
          ),
          Paint()..color = const Color(0xFFD8261F),
        );
        break;
      case UnoCardStyle.boldDark:
        canvas.drawRRect(face, Paint()..color = const Color(0xFF0E0E10));
        canvas.save();
        canvas.clipRRect(face);
        canvas.drawRect(
          Rect.fromLTWH(0, h * 0.055, w, h * 0.055),
          Paint()..color = const Color(0xFFD8261F),
        );
        canvas.restore();
        canvas.drawRRect(
          face.deflate(w * 0.012),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.7, w * 0.010)
            ..color = const Color(0xFFD8261F).withValues(alpha: 0.75),
        );
        final ring = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.2, w * 0.035)
          ..color = const Color(0xFFD8261F);
        canvas.drawCircle(Offset(w / 2, h / 2), w * 0.18, ring);
        break;
    }
  }

  void _paintDots(Canvas canvas, double w, double h, Color ring) {
    const dots = [
      Color(0xFFF2C410),
      Color(0xFF1E9E45),
      Color(0xFF1478C8),
      Colors.white,
    ];
    for (var i = 0; i < 4; i++) {
      canvas.drawCircle(
        Offset(w * (0.32 + 0.12 * i), h * 0.5),
        w * 0.045,
        Paint()..color = dots[i],
      );
    }
  }

  // ------------------------------------------------------------- shared bits
  void _paintOval(
    Canvas canvas,
    double w,
    double h, {
    required double tilt,
    required bool filled,
    bool shadowed = false,
  }) {
    canvas.save();
    canvas.translate(w / 2, h / 2);
    canvas.rotate(tilt);
    final oval = Rect.fromCenter(
      center: Offset.zero,
      width: w * 0.82,
      height: h * 0.58,
    );
    if (shadowed) {
      canvas.drawOval(
        oval,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.18)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.03),
      );
    }
    if (filled) {
      canvas.drawOval(oval, Paint()..color = Colors.white);
    }
    canvas.restore();
  }

  void _paintCentre(Canvas canvas, double w, double h, Color ink, double scale) {
    final centre = Offset(w / 2, h / 2);
    if (value == 'draw2') {
      _paintMiniCards(canvas, centre, w * 0.20 * scale);
      return;
    }
    if (value == 'wild_draw4') {
      _paintMiniCards(canvas, centre, w * 0.17 * scale);
      return;
    }
    if (_label.isNotEmpty) {
      _text(
        canvas,
        _label,
        centre,
        w * (style == UnoCardStyle.minimal ? 0.56 : 0.44) * scale,
        ink,
      );
      return;
    }
    _paintGlyph(canvas, centre, w * 0.38 * scale, ink);
  }

  void _paintMiniCards(
    Canvas canvas,
    Offset centre,
    double cw, {
    int count = 2,
    List<Color>? colours,
  }) {
    final ch = cw * 1.4;
    final offsets = count == 4
        ? const [
            Offset(-0.62, 0.62),
            Offset(-0.20, 0.20),
            Offset(0.20, -0.20),
            Offset(0.62, -0.62),
          ]
        : const [Offset(-0.32, -0.10), Offset(0.32, 0.10)];
    for (var i = 0; i < offsets.length; i++) {
      final r = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: centre.translate(offsets[i].dx * cw, offsets[i].dy * ch),
          width: cw,
          height: ch,
        ),
        Radius.circular(cw * 0.14),
      );
      canvas.drawRRect(
        r,
        Paint()..color = colours == null ? Colors.white : colours[i % colours.length],
      );
      canvas.drawRRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.8, cw * 0.10)
          ..color = const Color(0xFF1A1A1A),
      );
    }
  }

  void _paintCorners(
    Canvas canvas,
    double w,
    double h,
    Color ink,
    double size,
    bool shadowed, {
    bool spaced = false,
  }) {
    final corner = _label.isNotEmpty ? _label : _cornerGlyph();
    if (corner.isEmpty) return;
    final fs = w * size;
    _text(canvas, corner, Offset(w * 0.20, h * 0.135), fs, ink, spaced: spaced);
    canvas.save();
    canvas.translate(w * 0.80, h * 0.865);
    canvas.rotate(math.pi);
    _text(canvas, corner, Offset.zero, fs, ink, spaced: spaced);
    canvas.restore();
  }

  String _cornerGlyph() {
    switch (value) {
      case 'skip':
        return 'X';
      case 'reverse':
        return 'R';
      case 'wild':
        return 'W';
      case 'wild_draw4':
        return '+4';
      default:
        return '';
    }
  }

  void _paintGlyph(Canvas canvas, Offset centre, double size, Color ink) {
    final paint = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = size * 0.17
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (value == 'skip') {
      canvas.drawCircle(centre, size * 0.46, paint);
      canvas.drawLine(
        centre.translate(-size * 0.33, size * 0.33),
        centre.translate(size * 0.33, -size * 0.33),
        paint,
      );
      return;
    }
    if (value == 'reverse') {
      _paintReverseArrow(canvas, centre.translate(0, -size * 0.16), size, paint);
      canvas.save();
      canvas.translate(centre.dx, centre.dy);
      canvas.rotate(math.pi);
      _paintReverseArrow(canvas, Offset(0, -size * 0.16), size, paint);
      canvas.restore();
      return;
    }
    if (value == 'wild') {
      canvas.save();
      canvas.translate(centre.dx, centre.dy);
      _paintQuadrants(canvas, size * 1.15);
      canvas.restore();
    }
  }

  void _paintReverseArrow(
    Canvas canvas,
    Offset origin,
    double size,
    Paint paint,
  ) {
    canvas.drawLine(
      Offset(origin.dx - size * 0.42, origin.dy),
      Offset(origin.dx + size * 0.26, origin.dy),
      paint,
    );
    final head = Path()
      ..moveTo(origin.dx + size * 0.44, origin.dy)
      ..lineTo(origin.dx + size * 0.16, origin.dy - size * 0.20)
      ..moveTo(origin.dx + size * 0.44, origin.dy)
      ..lineTo(origin.dx + size * 0.16, origin.dy + size * 0.20);
    canvas.drawPath(head, paint);
  }

  void _paintQuadrants(Canvas canvas, double r, [Offset? at]) {
    const colours = [
      Color(0xFFD8261F),
      Color(0xFFF2C410),
      Color(0xFF1E9E45),
      Color(0xFF1478C8),
    ];
    const angles = [
      math.pi / 4,
      3 * math.pi / 4,
      5 * math.pi / 4,
      7 * math.pi / 4,
    ];
    final origin = at ?? Offset.zero;
    for (var i = 0; i < 4; i++) {
      final c = origin.translate(
        math.cos(angles[i]) * r * 0.5,
        math.sin(angles[i]) * r * 0.5,
      );
      canvas.drawOval(
        Rect.fromCenter(center: c, width: r * 0.64, height: r * 0.46),
        Paint()..color = colours[i],
      );
    }
  }

  void _text(
    Canvas canvas,
    String text,
    Offset centre,
    double fontSize,
    Color ink, {
    bool spaced = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: ink,
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          height: 1,
          letterSpacing: spaced ? fontSize * 0.12 : 0,
          shadows: [
            Shadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: fontSize * 0.10,
              offset: Offset(0, fontSize * 0.03),
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset(centre.dx - painter.width / 2, centre.dy - painter.height / 2),
    );
  }

  @override
  bool shouldRepaint(_StyledCardPainter old) =>
      old.style != style || old.color != color || old.value != value;
}

class UnoRealisticCardFace extends StatelessWidget {
  const UnoRealisticCardFace({
    super.key,
    required this.color,
    required this.value,
    this.width = 74,
  });

  final String color;
  final String value;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: width * 1.4,
      child: CustomPaint(
        painter: _StyledCardPainter(
          style: UnoCardStyle.classic,
          color: color,
          value: value,
          width: width,
          material: true,
        ),
        isComplex: true,
        willChange: false,
      ),
    );
  }
}

class UnoCardMaterialCompareScreen extends StatelessWidget {
  const UnoCardMaterialCompareScreen({super.key});

  static const List<UnoCardSample> _samples = [
    UnoCardSample('red', '7'),
    UnoCardSample('blue', 'skip'),
    UnoCardSample('wild', 'wild'),
    UnoCardSample('back', 'back'),
  ];

  Widget _row(bool material, double width) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final sample in _samples)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: UnoStyledCard(
              style: UnoCardStyle.classic,
              color: sample.color,
              value: sample.value,
              width: width,
              material: material,
            ),
          ),
      ],
    );
  }

  Widget _label(String text) {
    return Text(
      text,
      style: TextStyle(
        color: Colors.white.withValues(alpha: 0.85),
        fontSize: 13,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.4,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0E3B2E),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _label('FLAT PRINT'),
              const SizedBox(height: 10),
              _row(false, 80),
              const SizedBox(height: 40),
              _label('REALISTIC PAPER'),
              const SizedBox(height: 10),
              _row(true, 80),
              const SizedBox(height: 34),
              Text(
                'Same geometry and printed colours. Only the card stock differs.',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class UnoCardStylesPreviewScreen extends StatefulWidget {
  const UnoCardStylesPreviewScreen({super.key});

  @override
  State<UnoCardStylesPreviewScreen> createState() =>
      _UnoCardStylesPreviewScreenState();
}

class _UnoCardStylesPreviewScreenState
    extends State<UnoCardStylesPreviewScreen> {
  UnoCardStyle _style = UnoCardStyle.classic;

  @override
  Widget build(BuildContext context) {
    if (Uri.base.queryParameters['compare'] == '1') {
      return const UnoCardMaterialCompareScreen();
    }
    return Scaffold(
      backgroundColor: const Color(0xFF0E3B2E),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _style.letter,
                      style: const TextStyle(
                        color: Color(0xFF0E3B2E),
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _style.title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  for (final s in UnoCardStyle.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: GestureDetector(
                        onTap: () => setState(() => _style = s),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: s == _style
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            s.letter,
                            style: TextStyle(
                              color: s == _style
                                  ? const Color(0xFF0E3B2E)
                                  : Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Expanded(
                child: Center(
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 14,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final sample in unoCardSamples)
                        UnoStyledCard(
                          style: _style,
                          color: sample.color,
                          value: sample.value,
                          width: 96,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'A classic   B glossy   C minimal   D bold dark',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.7),
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
"""

MAIN_STYLES_IMPORT_OLD = "import 'splash_screen.dart';"
MAIN_STYLES_IMPORT_NEW = "import 'splash_screen.dart';\nimport 'uno_card_styles.dart'; // KIVOO_CARD_STYLES"

MAIN_STYLES_HOME_OLD = "      home: switch (_currentPage) {"
MAIN_STYLES_HOME_NEW = """      // KIVOO_CARD_STYLES: debug-only preview, reachable only via ?cardstyles.
      home: (Uri.base.queryParameters.containsKey('cardstyles') ||
              Uri.base.fragment.contains('cardstyles'))
          ? const UnoCardStylesPreviewScreen()
          : switch (_currentPage) {"""


MAIN_STYLES_HOME_V1 = """      // KIVOO_CARD_STYLES: debug-only preview, reachable only via #cardstyles.
      home: Uri.base.fragment.contains('cardstyles')
          ? const UnoCardStylesPreviewScreen()
          : switch (_currentPage) {"""

def write_uno_card_styles() -> int:
    import os
    src = open(STYLES_PATH, encoding='utf-8').read() if os.path.exists(STYLES_PATH) else ''
    if src == STYLES_DART:
        print('card styles already current')
        return 0
    open(STYLES_PATH, 'w', encoding='utf-8').write(STYLES_DART)
    print('wrote', STYLES_PATH)
    return 0


def patch_main_styles() -> int:
    src = open(PATH, encoding='utf-8').read()
    if 'KIVOO_CARD_STYLES' in src:
        if 'queryParameters.containsKey' in src:
            print('main card styles already patched')
            return 0
        if src.count(MAIN_STYLES_HOME_V1) == 1:
            src = src.replace(MAIN_STYLES_HOME_V1, MAIN_STYLES_HOME_NEW, 1)
            open(PATH, 'w', encoding='utf-8').write(src)
            print('upgraded main card styles trigger')
            return 0
        print('main card styles present but not upgradable - skipping')
        return 0
    if src.count(MAIN_STYLES_IMPORT_OLD) != 1 or src.count(MAIN_STYLES_HOME_OLD) != 1:
        print('main styles anchors', src.count(MAIN_STYLES_IMPORT_OLD), src.count(MAIN_STYLES_HOME_OLD), '- skipping')
        return 0
    src = src.replace(MAIN_STYLES_IMPORT_OLD, MAIN_STYLES_IMPORT_NEW, 1)
    src = src.replace(MAIN_STYLES_HOME_OLD, MAIN_STYLES_HOME_NEW, 1)
    open(PATH, 'w', encoding='utf-8').write(src)
    print('patched main for card styles')
    return 0


def patch_lobby_ready() -> int:
    src = open(LOBBY_PATH, encoding='utf-8').read()
    if 'KIVOO_READY_LABEL_FIX' in src:
        print('lobby ready already patched')
        return 0
    if src.count(LOBBY_READY_OLD) != 1:
        print('lobby ready anchor count', src.count(LOBBY_READY_OLD), '- skipping')
        return 0
    open(LOBBY_PATH, 'w', encoding='utf-8').write(
        src.replace(LOBBY_READY_OLD, LOBBY_READY_NEW, 1)
    )
    print('patched lobby ready label')
    return 0


if __name__ == '__main__':
    rc = main()
    rc = patch_lobby() or rc
    rc = patch_uno() or rc
    rc = write_card_face() or rc
    rc = patch_uno_cards() or rc
    rc = write_uno_table() or rc
    rc = patch_uno_table() or rc
    rc = patch_lobby_ready() or rc
    rc = write_credits() or rc
    rc = write_uno_card_styles() or rc
    rc = patch_main_styles() or rc
    sys.exit(rc)
