import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/main.dart';
import 'package:kivoo/pool/pool_store.dart';
import 'package:kivoo/screens/login_register_screen.dart';
import 'package:kivoo/services/firebase_database_service.dart';

// HOTFIX (2026-12-06): the live web app showed the global error screen
// ("Null check operator used on a null value") on load, Google sign-in
// looped back to login, and guest sign-in crashed immediately.
//
// What these tests CAN cover without a live Firebase backend (there are
// no Firebase mocks in dev_dependencies, and the app reads the static
// `FirebaseAuth.instance` everywhere, so a mock cannot be injected
// without a refactor):
//   1. a fresh load reaches the login screen without ever showing the
//      red error fallback (the "crashes on load" reproduction);
//   2. the batch-3 suspect, PoolStoreService.init(), never throws and
//      reports the store unavailable when no native store answers;
//   3. the guest-path fallbacks the home screen relies on (empty
//      username -> invalid -> 'Guest') never throw on null/empty input.
//
// What they CANNOT cover (needs a real device/browser + the parent's
// live check after the push): a real guest sign-in rendering home, and
// a real Google redirect landing on home instead of looping to login.
void main() {
  group('hotfix: fresh load', () {
    testWidgets('reaches the login screen without the error fallback',
        (tester) async {
      await tester.pumpWidget(const MyApp());
      // Splash (non-web test branch) + session restore, then login.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(seconds: 1));
        if (find.byType(LoginRegisterScreen).evaluate().isNotEmpty) break;
      }
      expect(find.byType(KivooErrorFallback), findsNothing);
      expect(find.byType(LoginRegisterScreen), findsOneWidget);
    });
  });

  group('hotfix: batch-3 store suspect', () {
    test('PoolStoreService.init() never throws and reports unavailable',
        () async {
      await PoolStoreService.instance.init();
      expect(PoolStoreService.instance.isStoreAvailable, isFalse);
    });
  });

  group('hotfix: guest fallbacks', () {
    test('empty username is invalid and normalizes to empty (Guest path)',
        () {
      expect(FirebaseDatabaseService.isValidUsername(''), isFalse);
      expect(FirebaseDatabaseService.normalizeUsername(''), '');
      expect(FirebaseDatabaseService.isValidUsername('Guest'), isTrue);
    });
  });
}
