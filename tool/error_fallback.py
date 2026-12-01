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

  String get _yourTurn => isArabic ? 'Ø¯ÙØ±Ù' : 'Your turn';
  String get _theirTurn => isArabic ? 'Ø¯ÙØ± Ø§ÙØ®ØµÙ' : 'Their turn';
  String get _cardsWord => isArabic ? 'ÙØ§Ø±Øª' : 'cards';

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
                isArabic ? 'ÙØ§ ÙØ±ÙØª' : 'No cards',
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
                  isArabic ? 'Ø§ÙØªÙØª Ø§ÙÙØ¹Ø¨Ø©' : 'Game over',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  isArabic ? 'Ø§ÙÙØ§Ø¦Ø²: $winnerName' : 'Winner: $winnerName',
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
                      child: Text(isArabic ? 'ÙØ¹Ø¨Ø© Ø¬Ø¯ÙØ¯Ø©' : 'Rematch'),
                    ),
                    const SizedBox(width: 10),
                    TextButton(
                      onPressed: onLeave,
                      child: Text(
                        isArabic ? 'Ø®Ø±ÙØ¬' : 'Leave',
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
          isArabic ? 'Ø®ØµÙÙ Ø®Ø±Ø¬ ÙÙ Ø§ÙØºØ±ÙØ©' : 'Your opponent left the room',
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
                            orElse: () => isArabic ? 'Ø§ÙØ®ØµÙ' : 'Opponent',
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
                                      ? 'Ø£ÙØª ÙØ³ØªØ¹Ø¯ â Ø§Ø¶ØºØ· ÙÙØ¥ÙØºØ§Ø¡'
                                      : "You're ready - tap to cancel")
                                  : (isArabic
                                      ? 'Ø§Ø¶ØºØ· ÙÙØ§Ø³ØªØ¹Ø¯Ø§Ø¯'
                                      : 'Tap to get ready'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),"""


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
    sys.exit(rc)
