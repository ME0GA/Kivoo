import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_club_view.dart';
import 'package:kivoo/pool/pool_shell.dart';
import 'package:kivoo/pool/pool_widgets.dart';

/// Prints the box and the font size of every text run on the populated Club
/// card, in logical px and in the physical px of the 2400x1080 still, so a
/// measurement can be taken inside a run's own box instead of a guessed one.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final bytes = await rootBundle.load('assets/fonts/Cairo-Variable.ttf');
    for (final fam in <String>['Cairo', 'Roboto', 'CupertinoSystemText']) {
      final l = FontLoader(fam)..addFont(Future<ByteData>.value(bytes));
      await l.load();
    }
    final serif = await rootBundle.load('assets/fonts/ClubhouseSerif-Bold.ttf');
    await (FontLoader(
      'ClubhouseSerif',
    )..addFont(Future<ByteData>.value(serif))).load();
    final cinzel = await rootBundle.load('assets/fonts/Cinzel.ttf');
    await (FontLoader(
      'Cinzel',
    )..addFont(Future<ByteData>.value(cinzel))).load();
  });

  testWidgets('club type probe', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 2.625;
    tester.view.padding = const FakeViewPadding(
      top: 24,
      bottom: 18,
      left: 40,
      right: 40,
    );
    tester.view.viewPadding = const FakeViewPadding(
      top: 24,
      bottom: 18,
      left: 40,
      right: 40,
    );
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Cairo'),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Builder(
            builder: (BuildContext context) {
              final metrics = PoolMetrics.of(context);
              final k = kitScale(metrics);
              return PoolScreenShell(
                metrics: metrics,
                dark: true,
                title: 'النادي',
                onBack: () {},
                headerBottom: PoolKitSegmented<int>(
                  items: const <(int, String)>[
                    (0, 'ناديي'),
                    (1, 'بحث'),
                    (2, 'الشات'),
                  ],
                  selected: 0,
                  onSelected: (_) {},
                ),
                showBottomBar: true,
                currentDest: 'club',
                myUid: 'test-uid',
                myName: 'MEGA',
                child: PoolClubBody(
                  k: k,
                  club: const PoolClubSummary(
                    name: 'Cairo Sharks',
                    members: 24,
                    maxMembers: 30,
                    league: 'Gold',
                    questProgress: 62,
                    questTarget: 100,
                  ),
                  onViewAll: () {},
                  rows: const <PoolClubMember>[
                    PoolClubMember(
                      name: 'MEGA',
                      level: 1,
                      trophies: 0,
                      rank: PoolClubRank.leader,
                      online: true,
                    ),
                    PoolClubMember(name: 'CairoShark', online: true),
                    PoolClubMember(name: 'PoolFan_99'),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump(const Duration(milliseconds: 600));

    const double dpr = 2.625;
    for (final Element e in find.byType(PoolPill).evaluate()) {
      final RenderBox box = e.renderObject! as RenderBox;
      final Rect r = MatrixUtils.transformRect(
        box.getTransformTo(null),
        Offset.zero & box.size,
      );
      // ignore: avoid_print
      print(
        'PILL|logical=${r.left.toStringAsFixed(1)},${r.top.toStringAsFixed(1)},'
        '${r.width.toStringAsFixed(1)}x${r.height.toStringAsFixed(1)}',
      );
    }
    final Finder all = find.byType(RichText);
    for (int i = 0; i < all.evaluate().length; i++) {
      final RenderParagraph p = tester.renderObject<RenderParagraph>(
        all.at(i),
      );
      final Rect r = MatrixUtils.transformRect(
        p.getTransformTo(null),
        Offset.zero & p.size,
      );
      final double? size = p.text.style?.fontSize;
      final String text = p.text.toPlainText().replaceAll('\n', ' ');
      // ignore: avoid_print
      print(
        'PROBE|$text|size=${size?.toStringAsFixed(2)}|'
        'logical=${r.left.toStringAsFixed(1)},${r.top.toStringAsFixed(1)},'
        '${r.width.toStringAsFixed(1)}x${r.height.toStringAsFixed(1)}|'
        'phys=${(r.left * dpr).round()},${(r.top * dpr).round()},'
        '${(r.width * dpr).round()}x${(r.height * dpr).round()}',
      );
    }
  });
}
