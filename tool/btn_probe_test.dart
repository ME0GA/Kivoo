import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final b = await rootBundle.load('assets/fonts/Cairo-Variable.ttf');
    for (final fam in <String>['Cairo', 'Roboto']) {
      final l = FontLoader(fam)..addFont(Future<ByteData>.value(b));
      await l.load();
    }
  });
  testWidgets('probe', (tester) async {
    tester.view.physicalSize = const Size(500, 220);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Scaffold(
        backgroundColor: Colors.black,
        body: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          FilledButton(onPressed: () {}, child: const Text('PlainButton')),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () {},
            style: FilledButton.styleFrom(
              backgroundColor: Colors.amber,
              foregroundColor: Colors.black,
              textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
            ),
            child: const Text('Buy'),
          ),
          const SizedBox(height: 12),
          const Text('PlainText', style: TextStyle(fontSize: 18)),
        ]),
      ),
    ));
    await tester.pump();
    await expectLater(find.byType(Scaffold), matchesGoldenFile('cue_stills/probe.png'));
  });
}
