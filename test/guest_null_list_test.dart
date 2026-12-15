import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/services/chat_service.dart';
import 'package:kivoo/services/economy_service.dart';
import 'package:kivoo/services/jackaroo_online.dart';
import 'package:kivoo/services/tarneeb_online.dart';
import 'package:kivoo/services/uno_online.dart';

/// GUEST-CRASH FIX (2026-12-06): Firestore lists read back as
/// `List<dynamic>` can contain null elements (a missing/partial write, an
/// older client, a server-side write). A bare `.map((e) => e.toString())`
/// on such a list throws "Cannot read properties of null (reading
/// 'toString')" in dart2js — dynamic `.toString()` on null compiles to a
/// direct JS property read on null — and that is exactly what the three
/// `app_errors` docs from the guest video session recorded
/// (`TypeError: Cannot read properties of null (reading 'toString')`,
/// first frame `EconomyService._buyShopItemDirect` reading
/// `shop['owned']`). `stringListOf` must drop nulls instead of
/// stringifying them.
///
/// NOTE: in the Dart VM `null.toString()` returns the string "null" and
/// does NOT throw, so this test pins the *behaviour* (nulls are dropped)
/// rather than the throw itself; on the web the dropped null is what
/// keeps the app alive.
void main() {
  group('EconomyService.stringListOf', () {
    test('drops null elements instead of stringifying them', () {
      expect(
        EconomyService.stringListOf(<dynamic>[null, 'coin', 42, null]),
        <String>['coin', '42'],
      );
    });

    test('a list of only nulls becomes empty', () {
      expect(EconomyService.stringListOf(<dynamic>[null, null]), isEmpty);
    });

    test('null input becomes empty', () {
      expect(EconomyService.stringListOf(null), isEmpty);
    });

    test('a non-list input becomes empty', () {
      expect(EconomyService.stringListOf('owned'), isEmpty);
      expect(EconomyService.stringListOf(7), isEmpty);
    });

    test('an empty list stays empty', () {
      expect(EconomyService.stringListOf(<dynamic>[]), isEmpty);
    });

    test('non-null entries are stringified unchanged', () {
      expect(
        EconomyService.stringListOf(<dynamic>['a', 1, true, 1.5]),
        <String>['a', '1', 'true', '1.5'],
      );
    });
  });

  /// GUEST-CRASH FIX, round 2 (2026-12-07): the same null-element class
  /// lived in every other list read in the app — the game-state parsers
  /// below stringified server JSON lists with a bare
  /// `.map((e) => e.toString())`, so one null card / player id in a
  /// realtime payload threw the same dart2js TypeError on the next draw.
  /// Each parser now drops nulls before stringifying. Same VM note as
  /// above: the test pins the behaviour (nulls dropped), which is what
  /// keeps the web build alive.
  group('game-state parsers drop null list elements', () {
    test('JackarooPlayerState.fromJson drops null cards from hand', () {
      final state = JackarooPlayerState.fromJson(<String, dynamic>{
        'id': 'p1',
        'uid': 'u1',
        'name': 'A',
        'color': 0,
        'gone': false,
        'team': 0,
        'base': 0,
        'home': 0,
        'finished': 0,
        'hand': <dynamic>[null, 'AH', null, 'KD'],
      });
      expect(
        state.hand?.map((c) => c.id).toList(),
        <String>['AH', 'KD'],
      );
    });

    test('TarneebPlayerState.fromJson drops null cards from hand', () {
      final state = TarneebPlayerState.fromJson(<String, dynamic>{
        'id': 'p1',
        'uid': 'u1',
        'name': 'A',
        'color': 0,
        'gone': false,
        'team': 0,
        'tricks': 0,
        'hand': <dynamic>[null, 'AS', null, '10D'],
      });
      expect(
        state.hand?.map((c) => c.id).toList(),
        <String>['AS', '10D'],
      );
    });

    test('UnoServerState.fromJson drops nulls from playerOrder', () {
      final state = UnoServerState.fromJson(<String, dynamic>{
        'roomCode': 'ABC',
        'status': 'playing',
        'playerOrder': <dynamic>[null, 'u1', null, 'u2'],
        'players': <dynamic>[],
        'discardPile': <dynamic>[],
      });
      expect(state.playerOrder, <String>['u1', 'u2']);
    });
  });

  /// CRASH FOLLOW-UP (2026-12-15): the 16:10 preview crash stack was the
  /// same null-`.toString()` class again. Chat rows read `names`/`members`
  /// straight from Firestore; a null name or member must be skipped, not
  /// stringified (in dart2js that throw is the red error screen).
  group('ChatService.titleFor null safety', () {
    test('null name values are skipped for the next real name', () {
      expect(
        ChatService.titleFor(<String, dynamic>{
          'is_group': false,
          'names': <String, dynamic>{'me': 'Mega', 'other': null, 'u3': 'Jo'},
          'members': <dynamic>['me', null, 'u3'],
        }, 'me'),
        'Jo',
      );
    });

    test('null members fall back to Chat instead of "null"', () {
      expect(
        ChatService.titleFor(<String, dynamic>{
          'is_group': false,
          'names': <String, dynamic>{'other': null},
          'members': <dynamic>[null, 'me'],
        }, 'me'),
        'Chat',
      );
    });
  });
}
