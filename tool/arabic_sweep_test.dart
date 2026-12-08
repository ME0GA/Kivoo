import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every Arabic letter, drawn in every text style the pool screens use, so a
/// missing glyph or a wrong face is visible rather than assumed.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const String alphabet =
      'ء آ أ ؤ إ ئ ا ب ة ت ث ج ح خ د ذ ر ز س ش ص ض ط ظ ع غ ف ق ك ل م ن ه و ى ي';

  setUpAll(() async {
    for (final String family in <String>[
      'Cairo',
      'Cinzel',
      'ClubhouseSerif',
    ]) {
      final String file = switch (family) {
        'Cairo' => 'assets/fonts/Cairo-Variable.ttf',
        'ClubhouseSerif' => 'assets/fonts/ClubhouseSerif-Bold.ttf',
        _ => 'assets/fonts/$family.ttf',
      };
      final FontLoader l = FontLoader(family)
        ..addFont(
          Future<ByteData>.value(
            ByteData.sublistView(File(file).readAsBytesSync()),
          ),
        );
      await l.load();
    }
  });

  testWidgets('arabic alphabet in every style', (tester) async {
    tester.view.physicalSize = const Size(1800, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const Color ink = Color(0xFFF1E3C4);
    const Color ground = Color(0xFF140E08);
    Widget row(String label, TextStyle style) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 12,
              color: Color(0xFF9C8A6E),
            ),
          ),
          Text(alphabet, style: style),
        ],
      ),
    );

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.rtl,
        child: ColoredBox(
          color: ground,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                row(
                  'theme (Cairo) 22',
                  const TextStyle(fontFamily: 'Cairo', fontSize: 22, color: ink),
                ),
                row(
                  'theme (Cairo) 12 w700',
                  const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
                row(
                  'Cinzel 22',
                  const TextStyle(
                    fontFamily: 'Cinzel',
                    fontSize: 22,
                    color: ink,
                  ),
                ),
                row(
                  'ClubhouseSerif 22',
                  const TextStyle(
                    fontFamily: 'ClubhouseSerif',
                    fontSize: 22,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'the club card labels, Cairo 22',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 12,
                    color: Color(0xFF9C8A6E),
                  ),
                ),
                const Text(
                  'هدف المهمة   •   مهمة النادي   •   التقدم في مهمة النادي   •   الأعضاء',
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 22,
                    color: ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await expectLater(
      find.byType(Directionality),
      matchesGoldenFile('arabic_sweep/alphabet_by_style.png'),
    );
  });
}
