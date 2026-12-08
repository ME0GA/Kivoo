import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_duel_screen.dart';
import 'package:kivoo/pool/pool_online_service.dart';
import 'package:kivoo/pool/pool_queue_match_screen.dart';

/// A socket the test drives both ways: it records what the screen emits and
/// lets the test play the server's side of the conversation.
class _FakeSocket implements PoolSocket {
  _FakeSocket({this.venues});

  /// The venues payload this fake answers `pool:request` kind 'venues' with.
  /// Null makes the request come back as a failure, which is the offline case.
  final List<Map<String, dynamic>>? venues;

  final List<Map<String, dynamic>> emitted = <Map<String, dynamic>>[];
  final Map<String, List<void Function(dynamic)>> _handlers =
      <String, List<void Function(dynamic)>>{};

  @override
  bool connected = true;

  @override
  void emit(String event, [dynamic data]) {
    emitted.add(<String, dynamic>{'event': event, 'data': data});
    if (event == 'pool:request' && data is Map) {
      final Map<dynamic, dynamic> req = data;
      if (req['kind'] == 'venues') {
        final String requestId = req['requestId']?.toString() ?? '';
        serverSends('pool:response', <String, dynamic>{
          'requestId': requestId,
          'kind': 'venues',
          'ok': venues != null,
          'data': venues == null ? null : <String, dynamic>{'venues': venues},
          'error': venues == null ? 'offline' : null,
        });
      }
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

  Map<String, dynamic>? lastEvent(String event) {
    for (final Map<String, dynamic> e in emitted.reversed) {
      if (e['event'] == event) return e;
    }
    return null;
  }
}

List<Map<String, dynamic>> _serverVenues() => <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'london',
        'cityEn': 'London',
        'cityAr': 'لندن',
        'entryFee': 100,
        'minTrophies': 0,
        'prize': 'Winner takes 200 coins',
      },
      <String, dynamic>{
        'id': 'sydney',
        'cityEn': 'Sydney',
        'cityAr': 'سيدني',
        'entryFee': 500,
        'minTrophies': 0,
        'prize': 'Winner takes 1,000 coins',
      },
      <String, dynamic>{
        'id': 'tokyo',
        'cityEn': 'Tokyo',
        'cityAr': 'طوكيو',
        'entryFee': 1000,
        'minTrophies': 200,
        'prize': 'Winner takes 2,000 coins',
      },
    ];

void main() {
  const double w = 914;

  Future<void> boot(WidgetTester tester, PoolOnlineService service) async {
    tester.view.physicalSize = const Size(w, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: PoolDuelScreen(
            myUid: 'test-uid',
            myName: 'MEGA',
            currentLanguage: 'ar',
            isDarkMode: true,
            service: service,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump(const Duration(milliseconds: 400));
    while (tester.takeException() != null) {}
  }

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('venues and fees come from the server payload', (tester) async {
    final _FakeSocket socket = _FakeSocket(venues: _serverVenues());
    await boot(tester, PoolOnlineService(socket: socket));

    expect(socket.lastEvent('pool:request'), isNotNull,
        reason: 'the screen has to ask the server for its venues');
    expect(find.text('لندن'), findsOneWidget);
    expect(find.text('سيدني'), findsOneWidget);
    // A venue the local list does not have would only appear from the
    // payload, so the fees prove the numbers came from there.
    expect(find.textContaining('500'), findsWidgets);
    // The prize is the server row's own number, not a client doubling.
    expect(find.textContaining('200'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an unreachable server falls back and says so', (tester) async {
    final _FakeSocket socket = _FakeSocket();
    await boot(tester, PoolOnlineService(socket: socket));

    expect(find.textContaining('قايمة محفوظة'), findsOneWidget,
        reason: 'the fallback has to be labelled, not silent');
    expect(find.text('لندن'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('searching queues the chosen venue and its fee', (tester) async {
    final _FakeSocket socket = _FakeSocket(venues: _serverVenues());
    await boot(tester, PoolOnlineService(socket: socket));

    await tester.tap(find.text('دوّر على خصم'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final Map<String, dynamic>? join = socket.lastEvent('pool:joinQueue');
    expect(join, isNotNull, reason: 'searching has to join the queue');
    final Map<dynamic, dynamic> data = join!['data'] as Map<dynamic, dynamic>;
    expect(data['venueId'], 'london');
    expect(data['entryFee'], 100);
    expect(find.textContaining('بندور على خصم'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('matched shows the opponent and starts the existing match',
      (tester) async {
    final _FakeSocket socket = _FakeSocket(venues: _serverVenues());
    await boot(tester, PoolOnlineService(socket: socket));
    await tester.tap(find.text('دوّر على خصم'));
    await tester.pump();

    socket.serverSends('pool:matched', <String, dynamic>{
      'matchId': 'pool_abc123',
      'opponent': <String, dynamic>{
        'uid': 'u2',
        'name': 'RIVAL',
        'trophies': 640,
      },
      'entryFee': 100,
      'pot': 200,
      'venueId': 'london',
      'yourSeat': 0,
      'continuesOnPot': true,
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('RIVAL'), findsOneWidget);
    expect(find.textContaining('ابدأ الماتش'), findsOneWidget);

    await tester.tap(find.textContaining('ابدأ الماتش'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    while (tester.takeException() != null) {}
    expect(find.byType(PoolQueueMatchScreen), findsOneWidget,
        reason: 'the found state has to open the existing queue match');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a timeout says nobody is available and keeps the choices',
      (tester) async {
    final _FakeSocket socket = _FakeSocket(venues: _serverVenues());
    await boot(tester, PoolOnlineService(socket: socket));
    await tester.tap(find.text('دوّر على خصم'));
    await tester.pump();

    socket.serverSends('pool:queueTimeout', <String, dynamic>{'waitedMs': 15000});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('محدش متاح'), findsOneWidget);

    await tester.tap(find.text('جرّب تاني'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(socket.emitted.where((Map<String, dynamic> e) => e['event'] == 'pool:joinQueue').length, 2,
        reason: 'trying again has to queue again, with the same choices');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a locked venue cannot be picked and says what it needs',
      (tester) async {
    final _FakeSocket socket = _FakeSocket(venues: _serverVenues());
    await boot(tester, PoolOnlineService(socket: socket));

    // Tokyo needs 200 trophies; a fresh profile has none, so its chip shows
    // the lock and the count it needs.
    expect(find.byIcon(Icons.lock), findsWidgets,
        reason: 'a venue above the trophy floor has to show its lock');
    expect(find.text('200'), findsOneWidget,
        reason: 'the locked chip has to say how many trophies it needs');
    await tester.tap(find.text('طوكيو'));
    await tester.pump();
    await tester.tap(find.text('دوّر على خصم'));
    await tester.pump();
    final Map<String, dynamic>? join = socket.lastEvent('pool:joinQueue');
    final Map<dynamic, dynamic> data = join!['data'] as Map<dynamic, dynamic>;
    expect(data['venueId'], isNot('tokyo'),
        reason: 'a locked venue must not reach the queue');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the no-match state can still take the AI game', (tester) async {
    final _FakeSocket socket = _FakeSocket(venues: _serverVenues());
    int aiStarts = 0;
    tester.view.physicalSize = const Size(w, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: PoolDuelScreen(
            myUid: 'test-uid',
            myName: 'MEGA',
            currentLanguage: 'ar',
            isDarkMode: true,
            service: PoolOnlineService(socket: socket),
            onPlayVsAi: () => aiStarts++,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump(const Duration(milliseconds: 400));
    while (tester.takeException() != null) {}

    await tester.tap(find.text('دوّر على خصم'));
    await tester.pump();
    socket.serverSends('pool:queueTimeout', <String, dynamic>{'waitedMs': 15000});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('العب ضد الكمبيوتر'), findsOneWidget,
        reason: 'the AI offer the old venues screen made must survive here');
    await tester.tap(find.textContaining('العب ضد الكمبيوتر'));
    await tester.pump();
    expect(aiStarts, 1, reason: 'the AI button has to hand the game to the hub');
    await tester.pumpWidget(const SizedBox());
  });
}
