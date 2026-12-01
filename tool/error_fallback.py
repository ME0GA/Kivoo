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

CARD_FACE_DART = r"""
// KIVOO_UNO_CARD_ART: classic card faces for UNO, drawn in Flutter.
//
// Presentation only: nothing here reads or writes game state. UnoGameScreen
// keeps its own logic and renders its cards through UnoCardFace.
//
// The art is our own: saturated colour faces, a tilted white oval, the value
// in the card's colour inside the oval, small corner values, and drawn glyphs
// for +2, skip, reverse, wild and wild+4. No third-party artwork is used.

import 'dart:math' as math;

import 'package:flutter/material.dart';

class UnoFaceColors {
  static const Color red = Color(0xFFE5322D);
  static const Color yellow = Color(0xFFF7C90E);
  static const Color green = Color(0xFF2FA84F);
  static const Color blue = Color(0xFF1C86D6);
  static const Color black = Color(0xFF141414);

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

  double get height => width * 1.42;

  @override
  Widget build(BuildContext context) {
    final card = SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: _UnoCardPainter(color: color, value: value),
        isComplex: true,
        willChange: false,
      ),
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
    return SizedBox(
      width: width,
      height: width * 1.42,
      child: CustomPaint(painter: _UnoBackPainter()),
    );
  }
}

class _UnoCardPainter extends CustomPainter {
  _UnoCardPainter({required this.color, required this.value});

  final String color;
  final String value;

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
    canvas.drawRRect(face, Paint()..color = Colors.white);
    final inner = RRect.fromRectAndRadius(
      rect.deflate(w * 0.055),
      Radius.circular(w * 0.10),
    );
    canvas.drawRRect(
      inner,
      Paint()..color = _isWild ? UnoFaceColors.black : UnoFaceColors.of(color),
    );

    final ovalRect = Rect.fromCenter(
      center: Offset(w / 2, h / 2),
      width: w * 0.80,
      height: h * 0.60,
    );
    canvas.save();
    canvas.translate(w / 2, h / 2);
    canvas.rotate(-math.pi / 9);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: w * 0.80, height: h * 0.60),
      Paint()..color = Colors.white,
    );
    if (_isWild) _paintQuadrants(canvas, w * 0.46);
    canvas.restore();

    final centreInk = _isWild ? Colors.white : UnoFaceColors.of(color);
    if (_label.isNotEmpty) {
      _text(canvas, _label, Offset(w / 2, h / 2),
          w * (_label.length > 2 ? 0.30 : 0.40), centreInk);
    } else {
      _paintGlyph(canvas, Offset(w / 2, h / 2), w * 0.34, centreInk);
    }

    final corner = _label.isNotEmpty ? _label : _cornerGlyph();
    if (corner.isNotEmpty) {
      _text(canvas, corner, Offset(w * 0.21, h * 0.15), w * 0.17, Colors.white);
      _text(canvas, corner, Offset(w * 0.79, h * 0.85), w * 0.17, Colors.white);
    }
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
        Rect.fromCenter(center: c, width: r * 0.62, height: r * 0.45),
        Paint()..color = colours[i],
      );
    }
  }

  void _paintGlyph(Canvas canvas, Offset centre, double size, Color ink) {
    final paint = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = size * 0.16
      ..strokeCap = StrokeCap.round;

    if (value == 'skip') {
      canvas.drawCircle(centre, size * 0.5, paint);
      canvas.drawLine(
        centre.translate(-size * 0.36, size * 0.36),
        centre.translate(size * 0.36, -size * 0.36),
        paint,
      );
      return;
    }
    if (value == 'reverse') {
      final path = Path()
        ..moveTo(centre.dx - size * 0.5, centre.dy - size * 0.22)
        ..lineTo(centre.dx + size * 0.42, centre.dy - size * 0.22)
        ..lineTo(centre.dx + size * 0.16, centre.dy - size * 0.48)
        ..moveTo(centre.dx + size * 0.5, centre.dy + size * 0.22)
        ..lineTo(centre.dx - size * 0.42, centre.dy + size * 0.22)
        ..lineTo(centre.dx - size * 0.16, centre.dy + size * 0.48);
      canvas.drawPath(path, paint);
      return;
    }
    if (value == 'wild') {
      canvas.save();
      canvas.translate(centre.dx, centre.dy);
      _paintQuadrants(canvas, size * 1.15);
      canvas.restore();
    }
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
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.deflate(w * 0.055),
        Radius.circular(w * 0.10),
      ),
      Paint()..color = UnoFaceColors.black,
    );
    canvas.save();
    canvas.translate(w / 2, h / 2);
    canvas.rotate(-math.pi / 9);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: w * 0.72, height: h * 0.50),
      Paint()..color = UnoFaceColors.red,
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
        w * 0.045,
        Paint()..color = dots[i],
      );
    }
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
    if CARD_FACE_MARKER in src:
        print('card face already written')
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


if __name__ == '__main__':
    rc = main()
    rc = patch_lobby() or rc
    rc = patch_uno() or rc
    rc = write_card_face() or rc
    rc = patch_uno_cards() or rc
    sys.exit(rc)
