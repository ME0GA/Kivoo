import 'package:flutter_test/flutter_test.dart';

import 'package:kivoo/services/firebase_database_service.dart';

// اختبارات بسيطة على المنطق اللي مش محتاج Firebase أو شاشة.
void main() {
  group('username validation', () {
    test('accepts English letters', () {
      expect(FirebaseDatabaseService.isValidUsername('Youssef'), isTrue);
    });

    test('accepts digits and underscore', () {
      expect(FirebaseDatabaseService.isValidUsername('youssef1'), isTrue);
      expect(FirebaseDatabaseService.isValidUsername('you_ssef'), isTrue);
      expect(FirebaseDatabaseService.isValidUsername('Mega_2001'), isTrue);
    });

    test('rejects empty, spaces, Arabic and symbols', () {
      expect(FirebaseDatabaseService.isValidUsername(''), isFalse);
      expect(FirebaseDatabaseService.isValidUsername('   '), isFalse);
      expect(FirebaseDatabaseService.isValidUsername('you ssef'), isFalse);
      expect(FirebaseDatabaseService.isValidUsername('يوسف'), isFalse);
      expect(FirebaseDatabaseService.isValidUsername('you-ssef'), isFalse);
      expect(FirebaseDatabaseService.isValidUsername('youssef!'), isFalse);
    });

    test('normalizes to lowercase and strips disallowed characters', () {
      expect(FirebaseDatabaseService.normalizeUsername(' YouSsef '), 'youssef');
      expect(FirebaseDatabaseService.normalizeUsername('Mega_2001'), 'mega_2001');
      expect(FirebaseDatabaseService.normalizeUsername('يوسف'), '');
    });
  });

  group('player id validation', () {
    test('accepts generated 8-character ids and hand-set custom ids', () {
      // Generated ids use the unambiguous alphabet (no 0, O, 1, I).
      expect(FirebaseDatabaseService.isValidPlayerId('KX7P4Q2M'), isTrue);
      expect(FirebaseDatabaseService.isValidPlayerId('kx7p 4q2m'), isTrue);
      // Hand-set ids: 3-16 letters/digits with at least one letter.
      expect(FirebaseDatabaseService.isValidPlayerId('MEGA2026'), isTrue);
      expect(FirebaseDatabaseService.isValidPlayerId('YOUSSEF'), isTrue);
    });

    test('rejects malformed ids', () {
      // The old numeric schemes are retired: 12-digit ids starting with 50
      // and 8-digit numeric ids are not writable under the live rules
      // (firestore.rules isValidPlayerId) and are regenerated on login, so
      // they are not valid anymore.
      expect(FirebaseDatabaseService.isValidPlayerId('501234567890'), isFalse);
      expect(FirebaseDatabaseService.isValidPlayerId('12345678'), isFalse);
      expect(FirebaseDatabaseService.isValidPlayerId('601234567890'), isFalse);
      expect(FirebaseDatabaseService.isValidPlayerId(''), isFalse);
      expect(FirebaseDatabaseService.isValidPlayerId('12'), isFalse);
      expect(FirebaseDatabaseService.isValidPlayerId('KX7P4Q2M!'), isFalse);
      expect(FirebaseDatabaseService.isModernPlayerId('12345678'), isFalse);
      expect(FirebaseDatabaseService.isModernPlayerId('501234567890'), isFalse);
      expect(FirebaseDatabaseService.isModernPlayerId('KX7P4Q2M'), isTrue);
    });
  });
}
