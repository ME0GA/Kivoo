import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// One line of type per face, rendered at 4x the size the header uses, so the
/// three faces can be compared at the same optical size against Muse's.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final cinzel = await rootBundle.load('assets/fonts/Cinzel.ttf');
    await (FontLoader('Cinzel')..addFont(Future<ByteData>.value(cinzel))).load();
    final serif = await rootBundle.load('assets/fonts/ClubhouseSerif-Bold.ttf');
    await (FontLoader('ClubhouseSerif')..addFont(Future<ByteData>.value(serif)))
        .load();
    final cairo = await rootBundle.load('assets/fonts/Cairo-Variable.ttf');
    for (final fam in <String>['Cairo', 'Roboto']) {
      await (FontLoader(fam)..addFont(Future<ByteData>.value(cairo))).load();
    }
    if (File('/tmp/fl/flutter/bin/cache/artifacts/material_fonts/'
            'MaterialIcons-Regular.otf')
        .existsSync()) {
      final f = File('/tmp/fl/flutter/bin/cache/artifacts/material_fonts/'
          'MaterialIcons-Regular.otf');
      await (FontLoader('MaterialIcons')
            ..addFont(Future<ByteData>.value(
                ByteData.sublistView(f.readAsBytesSync()))))
          .load();
    }
  });

  for (final face in <List<String>>[
    <String>['cinzel', 'Cinzel', '400'],
    <String>['clubhouse', 'ClubhouseSerif', '700'],
  ]) {
    testWidgets('face ${face[0]}', (tester) async {
      tester.view.physicalSize = const Size(1000, 160);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: const Color(0xFF0A0814),
          body: Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 20),
              child: Text(
                '12,450',
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontFamily: face[1],
                  fontSize: 88,
                  height: 1.0,
                  color: Colors.white,
                  fontWeight: face[2] == '700'
                      ? FontWeight.w700
                      : FontWeight.w400,
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 200));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('font_stills/digits_${face[0]}_88.png'),
      );
    });
  }
}
