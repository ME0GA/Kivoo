import 'package:flutter_test/flutter_test.dart';

import 'package:game_hub/firebase_database_service.dart';

// اختبارات بسيطة على المنطق اللي مش محتاج Firebase أو شاشة.
void main() {
  group('username validation', () {
    test('accepts English letters', () {
      expect(FirebaseDatabaseService.isValidUsername('Youssef'), isTrue);
    });

    test('accepts Arabic letters', () {
      expect(FirebaseDatabaseService.isValidUsername('يوسف'), isTrue);
    });

    test('rejects empty, spaces, digits and symbols', () {
      expect(FirebaseDatabaseService.isValidUsername(''), isFalse);
      expect(FirebaseDatabaseService.isValidUsername('   '), isFalse);
      expect(FirebaseDatabaseService.isValidUsername('you ssef'), isFalse);
      expect(FirebaseDatabaseService.isValidUsername('youssef1'), isFalse);
      expect(FirebaseDatabaseService.isValidUsername('you_ssef'), isFalse);
    });

    test('normalizes to lowercase and strips non letters', () {
      expect(FirebaseDatabaseService.normalizeUsername(' YouSsef '), 'youssef');
      expect(FirebaseDatabaseService.normalizeUsername('يوسف'), 'يوسف');
    });
  });

  group('player id validation', () {
    test('accepts 12 digit ids starting with 50 and 8 digit ids', () {
      expect(FirebaseDatabaseService.isValidPlayerId('501234567890'), isTrue);
      expect(FirebaseDatabaseService.isValidPlayerId('12345678'), isTrue);
    });

    test('rejects malformed ids', () {
      expect(FirebaseDatabaseService.isValidPlayerId('abc'), isFalse);
      expect(FirebaseDatabaseService.isValidPlayerId('601234567890'), isFalse);
      expect(FirebaseDatabaseService.isModernPlayerId('12345678'), isFalse);
      expect(FirebaseDatabaseService.isModernPlayerId('501234567890'), isTrue);
    });
  });
}
