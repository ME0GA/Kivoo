import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/services/economy_service.dart';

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
}
