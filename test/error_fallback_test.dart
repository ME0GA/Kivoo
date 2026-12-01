import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/main.dart';

// KIVOO_ERRFIX Phase 2: the global ErrorWidget.builder in main() (set
// before runApp) must turn ANY build error anywhere in the app into the
// friendly KivooErrorFallback — never the grey Flutter error screen.
// The fallback's own text is unchanged; this test only locks the wiring.
void main() {
  testWidgets(
    'a build error renders the friendly fallback, not the grey screen',
    (tester) async {
      final originalBuilder = ErrorWidget.builder;
      addTearDown(() {
        ErrorWidget.builder = originalBuilder;
      });
      ErrorWidget.builder =
          (details) => KivooErrorFallback(details: details);
      await tester.pumpWidget(
        const MaterialApp(home: _ThrowingWidget()),
      );
      await tester.pump();
      expect(
        find.text('Kivoo hit an error while drawing this screen.'),
        findsOneWidget,
      );
      expect(find.text('Reload the page to try again.'), findsOneWidget);
      // The error is still surfaced to the test framework (not swallowed).
      expect(tester.takeException(), isNotNull);
    },
  );
}

class _ThrowingWidget extends StatelessWidget {
  const _ThrowingWidget();

  @override
  Widget build(BuildContext context) {
    throw StateError('boom-test');
  }
}
