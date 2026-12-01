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


if __name__ == '__main__':
    sys.exit(main())
