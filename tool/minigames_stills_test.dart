import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_minigames_hub_screen.dart';
import 'package:kivoo/pool/pool_online_service.dart';

/// Muse's minigames tab at 914x411, shot from the real widget tree with a fake
/// socket playing the server's side. Every number in these stills came back in
/// a reply, which is the point of the screen.
class _FakeSocket implements PoolSocket {
  _FakeSocket({required this.state});

  Map<String, dynamic> state;
  final List<Map<String, dynamic>> emitted = <Map<String, dynamic>>[];
  final Map<String, List<void Function(dynamic)>> _handlers =
      <String, List<void Function(dynamic)>>{};

  @override
  bool connected = true;

  @override
  void emit(String event, [dynamic data]) {
    emitted.add(<String, dynamic>{'event': event, 'data': data});
    if (event != 'pool:request' || data is! Map) return;
    final Map<dynamic, dynamic> req = data;
    final String kind = '${req['kind']}';
    final String requestId = '${req['requestId']}';
    void reply(Map<String, dynamic> body) {
      serverSends('pool:response', <String, dynamic>{
        'requestId': requestId,
        'kind': kind,
        'ok': true,
        'data': body,
      });
    }

    switch (kind) {
      case 'spinState':
      case 'scratchState':
        reply(state);
        return;
      case 'spin':
        state = Map<String, dynamic>.from(state)..['freeSpinsLeft'] = 0;
        reply(<String, dynamic>{
          'segment': <String, dynamic>{'id': 'seg250', 'coins': 250},
          'awardedCoins': 250,
          'chargedCoins': 0,
          'state': state,
        });
        return;
      case 'scratch':
        state = Map<String, dynamic>.from(state)..['freeCardsLeft'] = 2;
        reply(<String, dynamic>{
          'tiles': <String>[
            'coins_100', 'coins_250', 'cash_5', 'coins_250',
            'free_spin', 'coins_500', 'coins_250', 'coins_100',
            'cash_5', 'coins_1000', 'free_spin', 'coins_100',
          ],
          'prize': <String, dynamic>{'id': 'coins_250', 'coins': 250, 'cash': 0, 'freeSpins': 0},
          'state': state,
        });
        return;
      default:
        reply(state);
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
        in List<void Function(dynamic)>.from(_handlers[event] ?? const <void Function(dynamic)>[])) {
      h(data);
    }
  }
}

/// A pinned clock, so the countdown in the still is a fixed number and the
/// golden is not a race against the wall clock.
final DateTime kNow = DateTime.utc(2026, 12, 8, 12, 0, 0);

Map<String, dynamic> _state({int freeSpins = 1, int cards = 3}) {
  final int nextFreeAt = DateTime.utc(2026, 12, 9).millisecondsSinceEpoch;
  return <String, dynamic>{
    'day': '2026-12-08',
    'nextFreeAt': nextFreeAt,
    'freeSpinsLeft': freeSpins,
    'bankedSpins': 0,
    'freeCardsLeft': cards,
    'paidSpinCost': 100,
    'balance': <String, dynamic>{'coins': 0, 'cash': 0},
    'wheel': <Map<String, dynamic>>[
      <String, dynamic>{'id': 'seg50', 'coins': 50},
      <String, dynamic>{'id': 'seg100', 'coins': 100},
      <String, dynamic>{'id': 'seg250', 'coins': 250},
      <String, dynamic>{'id': 'seg500', 'coins': 500},
      <String, dynamic>{'id': 'seg1000', 'coins': 1000},
      <String, dynamic>{'id': 'jackpot', 'coins': 5000},
    ],
    'scratchSymbols': <Map<String, dynamic>>[
      <String, dynamic>{'id': 'coins_100', 'coins': 100},
      <String, dynamic>{'id': 'coins_250', 'coins': 250},
      <String, dynamic>{'id': 'coins_500', 'coins': 500},
      <String, dynamic>{'id': 'coins_1000', 'coins': 1000},
      <String, dynamic>{'id': 'free_spin', 'coins': 0, 'freeSpins': 1},
      <String, dynamic>{'id': 'cash_5', 'coins': 0, 'cash': 5},
    ],
    'durable': true,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final ByteData bytes = await rootBundle.load('assets/fonts/Cairo-Variable.ttf');
    for (final String fam in <String>['Cairo', 'Roboto', 'CupertinoSystemText']) {
      final FontLoader l = FontLoader(fam)..addFont(Future<ByteData>.value(bytes));
      await l.load();
    }
    final File iconFile = File(
      '/tmp/fl/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (iconFile.existsSync()) {
      final FontLoader l = FontLoader('MaterialIcons')
        ..addFont(Future<ByteData>.value(ByteData.sublistView(iconFile.readAsBytesSync())));
      await l.load();
    }
    // The hub chrome's wallet chip and the panel numerals use these.
    final ByteData serif = await rootBundle.load('assets/fonts/ClubhouseSerif-Bold.ttf');
    await (FontLoader('ClubhouseSerif')..addFont(Future<ByteData>.value(serif))).load();
    final ByteData cinzel = await rootBundle.load('assets/fonts/Cinzel.ttf');
    await (FontLoader('Cinzel')..addFont(Future<ByteData>.value(cinzel))).load();
  });

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Widget wrap(Widget child) => MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Directionality(textDirection: TextDirection.rtl, child: child),
      );

  Future<void> boot(WidgetTester tester, _FakeSocket socket) async {
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(PoolMinigamesHubScreen(
      myUid: 'test-uid',
      myName: 'MEGA',
      currentLanguage: 'ar',
      isDarkMode: true,
      service: PoolOnlineService(socket: socket),
      clock: () => kNow,
    )));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(milliseconds: 400));
    while (tester.takeException() != null) {}
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 250));
    tester.takeException();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('minigames_stills/$name.png'),
    );
  }

  testWidgets('minigames idle 914x411', (tester) async {
    final _FakeSocket socket = _FakeSocket(state: _state());
    await boot(tester, socket);
    expect(find.textContaining('فاضل 1'), findsWidgets, reason: 'the free spin comes from the reply');
    await shoot(tester, 'minigames_idle_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('minigames landed 914x411', (tester) async {
    final _FakeSocket socket = _FakeSocket(state: _state());
    await boot(tester, socket);
    await tester.tap(find.textContaining('لفّ العجلة'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1600));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('اجمع الجايزة'), findsOneWidget, reason: 'a landed spin waits for Collect');
    expect(find.textContaining('كسبت 250'), findsOneWidget, reason: 'the won amount is the reply\'s');
    await shoot(tester, 'minigames_landed_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('minigames scratch revealed 914x411', (tester) async {
    final _FakeSocket socket = _FakeSocket(state: _state());
    await boot(tester, socket);
    await tester.tap(find.textContaining('امسح الكارت'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('كسبت 250'), findsOneWidget, reason: 'the card pays what the reply says');
    await shoot(tester, 'minigames_scratch_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('minigames empty 914x411', (tester) async {
    final _FakeSocket socket = _FakeSocket(state: _state(freeSpins: 0, cards: 0));
    await boot(tester, socket);
    expect(find.textContaining('لفّ بـ100'), findsOneWidget,
        reason: 'with no free spins the button is the paid one at the server price');
    expect(find.textContaining('فاضل 0 كروت'), findsOneWidget);
    await shoot(tester, 'minigames_empty_914x411');
    await tester.pumpWidget(const SizedBox());
  });
}
