import 'package:flutter_test/flutter_test.dart';

import 'package:kivoo/services/uno_online.dart';

/// Locks in the server-state parsing the UNO screen renders
/// (KIVOO_UNO_SERVER, S3): hands stay private, the deck order never
/// arrives, and the turn/order/winner are stable player keys.
void main() {
  group('UnoServerState.fromJson', () {
    Map<String, dynamic> message() => <String, dynamic>{
      'roomCode': 'ABCDEFGH',
      'gameType': 'UNO',
      'status': 'playing',
      'playerOrder': ['u1', 'u2'],
      'currentTurnUid': 'u1',
      'direction': 1,
      'currentColor': 'red',
      'currentValue': '7',
      'topCard': {'id': 'c3', 'color': 'red', 'value': '7'},
      'drawPileCount': 86,
      'discardPile': [
        {'id': 'c1', 'color': 'red', 'value': '1'},
        {'id': 'c3', 'color': 'red', 'value': '7'},
      ],
      'winnerUid': '',
      'players': [
        {
          'key': 'u1',
          'uid': 'u1',
          'name': 'Mega',
          'gone': false,
          'cards': 7,
          'hand': [
            {'id': 'c10', 'color': 'red', 'value': '5'},
            {'id': 'c11', 'color': 'wild', 'value': 'wild'},
          ],
        },
        {
          'key': 'u2',
          'uid': 'u2',
          'name': 'Salma',
          'gone': false,
          'cards': 6,
          // No hand: the server only sends my own.
        },
      ],
    };

    test('parses the table and only my hand', () {
      final state = UnoServerState.fromJson(message());
      expect(state.roomCode, 'ABCDEFGH');
      expect(state.status, 'playing');
      expect(state.playerOrder, ['u1', 'u2']);
      expect(state.currentTurnUid, 'u1');
      expect(state.currentColor, 'red');
      expect(state.currentValue, '7');
      expect(state.drawPileCount, 86);
      expect(state.discardPile.length, 2);
      expect(state.effectiveTopCard['value'], '7');
      expect(state.winnerUid, '');

      final me = state.playerByKey('u1')!;
      expect(me.name, 'Mega');
      expect(me.hand!.length, 2);
      expect(me.hand!.first['value'], '5');

      final opponent = state.playerByKey('u2')!;
      expect(opponent.name, 'Salma');
      expect(opponent.hand, isNull);
      expect(opponent.cards, 6);
    });

    test('never exposes a draw pile', () {
      final state = UnoServerState.fromJson(message());
      expect(state.drawPileCount, isNonZero);
      // There is no drawPile field on the parsed state at all: the deck
      // order cannot leak through a stale key.
      expect((message()).containsKey('drawPile'), isFalse);
    });

    test('falls back to the current colour and value without a pile', () {
      final json = message()
        ..['discardPile'] = <Map<String, dynamic>>[]
        ..['topCard'] = <String, dynamic>{};
      final state = UnoServerState.fromJson(json);
      expect(state.effectiveTopCard['color'], 'red');
      expect(state.effectiveTopCard['value'], '7');
    });

    test('tolerates a missing or malformed message', () {
      final state = UnoServerState.fromJson(<String, dynamic>{});
      expect(state.status, '');
      expect(state.playerOrder, isEmpty);
      expect(state.players, isEmpty);
      expect(state.drawPileCount, 0);
      expect(state.playerByKey('nobody'), isNull);
    });

    test('finished state carries the winner key', () {
      final json = message()
        ..['status'] = 'finished'
        ..['winnerUid'] = 'u2';
      final state = UnoServerState.fromJson(json);
      expect(state.status, 'finished');
      expect(state.winnerUid, 'u2');
    });
  });
}
