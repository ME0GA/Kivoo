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


if __name__ == '__main__':
    rc = main()
    rc = patch_lobby() or rc
    rc = patch_uno() or rc
    sys.exit(rc)
