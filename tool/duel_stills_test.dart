import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_duel_screen.dart';
import 'package:kivoo/pool/pool_online_service.dart';
import 'package:kivoo/pool/pool_venues_screen.dart';

/// The four states of Muse's 1v1 screen, shot at 914x411 from the real
/// widget tree with a fake socket playing the server's side.
class _FakeSocket implements PoolSocket {
  final List<Map<String, dynamic>> emitted = <Map<String, dynamic>>[];
  final Map<String, List<void Function(dynamic)>> _handlers =
      <String, List<void Function(dynamic)>>{};

  @override
  bool connected = true;

  @override
  void emit(String event, [dynamic data]) {
    emitted.add(<String, dynamic>{'event': event, 'data': data});
    if (event == 'pool:request' && data is Map && data['kind'] == 'venues') {
      serverSends('pool:response', <String, dynamic>{
        'requestId': data['requestId'],
        'kind': 'venues',
        'ok': true,
        'data': <String, dynamic>{'venues': venues},
      });
    }
  }

  @override
  void on(String event, void Function(dynamic data) handler) {
    _handlers.putIfAbsent(event, () => <void Function(dynamic)>[]).add(handler);
  }

  @override
  void off(String event, [void Function(dynamic data)? handler]) {
    if (handler == null) {
      _handlers.remove(event);
    } else {
      _handlers[event]?.remove(handler);
    }
  }

  void serverSends(String event, dynamic data) {
    for (final void Function(dynamic) h
        in List<void Function(dynamic)>.of(_handlers[event] ?? const <void Function(dynamic)>[])) {
      h(data);
    }
  }
}

const List<Map<String, dynamic>> venues = <Map<String, dynamic>>[
  <String, dynamic>{'id': 'london', 'cityEn': 'London', 'cityAr': 'لندن', 'entryFee': 100, 'minTrophies': 0, 'prize': 'Winner takes 200 coins'},
  <String, dynamic>{'id': 'sydney', 'cityEn': 'Sydney', 'cityAr': 'سيدني', 'entryFee': 500, 'minTrophies': 0, 'prize': 'Winner takes 1,000 coins'},
  <String, dynamic>{'id': 'tokyo', 'cityEn': 'Tokyo', 'cityAr': 'طوكيو', 'entryFee': 1000, 'minTrophies': 200, 'prize': 'Winner takes 2,000 coins'},
  <String, dynamic>{'id': 'cairo', 'cityEn': 'Cairo', 'cityAr': 'القاهرة', 'entryFee': 2500, 'minTrophies': 500, 'prize': 'Winner takes 5,000 coins'},
  <String, dynamic>{'id': 'dubai', 'cityEn': 'Dubai', 'cityAr': 'دبي', 'entryFee': 10000, 'minTrophies': 1000, 'prize': 'Winner takes 20,000 coins'},
  <String, dynamic>{'id': 'jakarta', 'cityEn': 'Jakarta', 'cityAr': 'جاكرتا', 'entryFee': 50000, 'minTrophies': 2000, 'prize': 'Winner takes 100,000 coins'},
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final bytes = await rootBundle.load('assets/fonts/Cairo-Variable.ttf');
    for (final fam in <String>['Cairo', 'Roboto', 'CupertinoSystemText']) {
      final l = FontLoader(fam)..addFont(Future<ByteData>.value(bytes));
      await l.load();
    }
    // The SDK lives at /tmp/fl on the machine these stills were first
    // recorded on, and under ~/.flutter-sdk on this VM; try both so the
    // icons render as icons instead of tofu boxes in the goldens.
    File? iconFile;
    for (final candidate in <String>[
      '/home/hatch/workspace/.flutter-sdk/flutter/bin/cache/artifacts/'
          'material_fonts/MaterialIcons-Regular.otf',
      '/tmp/fl/flutter/bin/cache/artifacts/material_fonts/'
          'MaterialIcons-Regular.otf',
    ]) {
      final f = File(candidate);
      if (f.existsSync()) {
        iconFile = f;
        break;
      }
    }
    if (iconFile != null) {
      final l = FontLoader('MaterialIcons')
        ..addFont(Future<ByteData>.value(
          ByteData.sublistView(iconFile.readAsBytesSync()),
        ));
      await l.load();
    }
    final serifBytes = await rootBundle.load('assets/fonts/ClubhouseSerif-Bold.ttf');
    await (FontLoader('ClubhouseSerif')..addFont(Future<ByteData>.value(serifBytes))).load();
    final cinzel = await rootBundle.load('assets/fonts/Cinzel.ttf');
    await (FontLoader('Cinzel')..addFont(Future<ByteData>.value(cinzel))).load();
  });

  // The first frame is laid out before the loaded font reaches the shaper,
  // which draws Arabic as unjoined boxes in whichever still comes first.
  testWidgets('font warm-up', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: Center(child: Text('كمّل المهام واكسب ١٢٣'))),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  });

  Widget wrap(Widget child) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Cairo'),
        home: Directionality(textDirection: TextDirection.rtl, child: child),
      );

  Future<void> boot(WidgetTester tester, PoolOnlineService service) async {
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(PoolDuelScreen(
      myUid: 'test-uid',
      myName: 'MEGA',
      currentLanguage: 'ar',
      isDarkMode: true,
      service: service,
      // The hub always hands the AI game in, so the stills show the card the
      // app really draws on a timeout.
      onPlayVsAi: () {},
    )));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump(const Duration(milliseconds: 500));
    tester.takeException();
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    tester.takeException();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('duel_stills/$name.png'),
    );
  }

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('venues inside the hub chrome 914x411', (tester) async {
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(const PoolVenuesScreen(
      myUid: 'test-uid',
      myName: 'MEGA',
      currentLanguage: 'ar',
      isDarkMode: true,
    )));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await shoot(tester, 'venues_in_chrome_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('duel idle 914x411', (tester) async {
    final _FakeSocket socket = _FakeSocket();
    await boot(tester, PoolOnlineService(socket: socket));
    await shoot(tester, 'duel_idle_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('duel searching 914x411', (tester) async {
    final _FakeSocket socket = _FakeSocket();
    await boot(tester, PoolOnlineService(socket: socket));
    await tester.tap(find.text('دوّر على خصم'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await shoot(tester, 'duel_searching_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('duel found 914x411', (tester) async {
    final _FakeSocket socket = _FakeSocket();
    await boot(tester, PoolOnlineService(socket: socket));
    await tester.tap(find.text('دوّر على خصم'));
    await tester.pump();
    socket.serverSends('pool:matched', <String, dynamic>{
      'matchId': 'pool_abc123',
      'opponent': <String, dynamic>{'uid': 'u2', 'name': 'RIVAL', 'trophies': 640},
      'entryFee': 100,
      'pot': 200,
      'venueId': 'london',
      'yourSeat': 0,
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await shoot(tester, 'duel_found_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('duel no match 914x411', (tester) async {
    final _FakeSocket socket = _FakeSocket();
    await boot(tester, PoolOnlineService(socket: socket));
    await tester.tap(find.text('دوّر على خصم'));
    await tester.pump();
    socket.serverSends('pool:queueTimeout', <String, dynamic>{'waitedMs': 15000});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await shoot(tester, 'duel_nomatch_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('venues scrolled to the last row 914x411', (tester) async {
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(const PoolVenuesScreen(
      myUid: 'test-uid',
      myName: 'MEGA',
      currentLanguage: 'ar',
      isDarkMode: true,
    )));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump(const Duration(milliseconds: 500));
    // The list has to scroll inside the frame and reach the last venue
    // (Jakarta), not spill past the bottom bar.
    final Finder list = find.byType(ListView).first;
    for (int i = 0; i < 3; i++) {
      await tester.fling(list, const Offset(0, -700), 1800);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    tester.takeException();
    expect(find.text('جاكرتا'), findsOneWidget,
        reason: 'the last venue has to be reachable by scrolling');
    await shoot(tester, 'venues_last_row_914x411');
    await tester.pumpWidget(const SizedBox());
  });
}
