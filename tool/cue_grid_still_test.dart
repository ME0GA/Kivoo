import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kivoo/config/app_theme.dart';
import 'package:kivoo/pool/pool_collections.dart';
import 'package:kivoo/pool/pool_cue_art.dart';
import 'package:kivoo/pool/pool_cues.dart';

Widget _card(PoolCue cue, {bool owned = false, bool equipped = false}) {
  return PoolCueCard(
    cue: cue,
    name: cue.name,
    dark: true,
    owned: owned,
    equipped: equipped,
    level: 1,
    maxed: false,
    force: cue.force,
    aim: cue.aim,
    spin: cue.spin,
    time: cue.time,
    pieces: 0,
    needPieces: PoolCueCollection.piecesNeededForLevel(1),
    charges: 3,
    maxCharges: 3,
    actionLabel: owned ? 'Equip' : (cue.priceCoins > 0 ? 'Buy' : 'Earned'),
    priceLabel: cue.priceCoins > 0 ? '${cue.priceCoins}' : '',
    priceIsCash: false,
    onTap: () {},
    rarityLabel: cue.rarity.label.toUpperCase(),
    levelLabel: 'Lv',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final bytes = await rootBundle.load('assets/fonts/Cairo-Variable.ttf');
    for (final fam in <String>['Cairo', 'Roboto', 'Ahem']) {
      final l = FontLoader(fam)..addFont(Future<ByteData>.value(bytes));
      await l.load();
    }
  });

  for (final s in <Size>[const Size(844, 390), const Size(844, 800), const Size(390, 500)]) {
    testWidgets('grid only ${s.width.toInt()}x${s.height.toInt()}',
        (tester) async {
      tester.view.physicalSize = s;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final cues = kPoolCues.where((c) => c.priceCoins > 0).take(4).toList();
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          fontFamily: 'Cairo',
          useMaterial3: true,
          // Harness only: the card's button textStyle carries no family, so in
          // the test environment it falls back to the Ahem test font. The app
          // uses the platform font; this makes the still readable.
          filledButtonTheme: FilledButtonThemeData(
            style: ButtonStyle(
              textStyle: WidgetStatePropertyAll(
                TextStyle(fontFamily: 'Cairo', fontWeight: FontWeight.w900),
              ),
            ),
          ),
        ),
        home: Scaffold(
          backgroundColor: KivooTheme.neonBg,
          body: GridView.builder(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 2.6,
            ),
            itemCount: cues.length,
            itemBuilder: (context, i) =>
                _card(cues[i], owned: i == 0, equipped: i == 0),
          ),
        ),
      ));
      await tester.pump();
      // Let the real image codecs decode the cue PNGs before painting.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await expectLater(
        find.byType(GridView),
        matchesGoldenFile('cue_stills/gr${s.width.toInt()}x${s.height.toInt()}.png'),
      );
    });
  }
}
