import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/main.dart';
import 'package:kivoo/services/firebase_auth_service.dart';

// GUEST PERSISTENCE (2026-12-06): Youssef's spec — a guest who logs
// out and taps guest again must come back as the SAME guest account
// (same UID, same coins, same username); closing/reopening without
// logging out keeps the same guest; deleting + reinstalling starts a
// brand-new guest; a Google/phone/email user tapping guest still gets
// a FRESH guest; logout for non-guests stays a REAL sign-out.
//
// What these tests CAN cover without a live Firebase backend (there
// are no Firebase mocks in dev_dependencies, and the app reads the
// static `FirebaseAuth.instance` everywhere, so a mock cannot be
// injected without a refactor): the pure decision tables that produce
// the spec behaviour — `guestSignInAction` (what the guest button does
// with the session already signed in) and `useSoftLogout` (whether
// logout keeps the Firebase session alive) — plus the username-dialog
// gate `kivooShouldShowUsernameSetup`.
//
// What they CANNOT cover (needs a real device/browser + the parent's
// live check after the push): the end-to-end UID identity across a
// real soft logout, which follows from the decisions tested here —
// the soft logout never calls `_auth.signOut()`, so the SDK session
// survives, and the guest button returns `_auth.currentUser` as-is.
// The live test is: guest -> logout -> guest shows the SAME coins and
// username; delete + reinstall -> guest starts fresh.
void main() {
  group('guest persistence: guest button decision', () {
    test('(a) soft-logged-out guest tapping guest reuses the SAME account',
        () {
      // The session is still alive (soft logout never signed out), so
      // the guest button must NOT sign out and must NOT create a new
      // account — it returns the current anonymous user as-is.
      expect(
        FirebaseAuthService.guestSignInAction(
          hasCurrentUser: true,
          currentIsAnonymous: true,
        ),
        GuestSignInAction.reuseCurrentGuest,
      );
      // And the logout that got us here was a soft logout.
      expect(
        FirebaseAuthService.useSoftLogout(
          hasCurrentUser: true,
          currentIsAnonymous: true,
        ),
        isTrue,
      );
    });

    test('(b) non-anonymous user tapping guest gets a FRESH guest', () {
      // KIVOO_FRESH_GUEST intent survives: a Google/phone/email user
      // never lands in their own account via the guest button.
      expect(
        FirebaseAuthService.guestSignInAction(
          hasCurrentUser: true,
          currentIsAnonymous: false,
        ),
        GuestSignInAction.signOutThenFreshGuest,
      );
    });

    test('nobody signed in: guest creates a fresh guest', () {
      // Fresh install, real logout, or app deleted + reinstalled: the
      // SDK session is gone, so a new guest account is created.
      expect(
        FirebaseAuthService.guestSignInAction(
          hasCurrentUser: false,
          currentIsAnonymous: false,
        ),
        GuestSignInAction.freshGuest,
      );
    });
  });

  group('guest persistence: logout kind', () {
    test('(c) real sign-out still happens for non-guests', () {
      expect(
        FirebaseAuthService.useSoftLogout(
          hasCurrentUser: true,
          currentIsAnonymous: false,
        ),
        isFalse,
      );
    });

    test('no user at all is never a soft logout', () {
      expect(
        FirebaseAuthService.useSoftLogout(
          hasCurrentUser: false,
          currentIsAnonymous: false,
        ),
        isFalse,
      );
    });
  });

  group('guest persistence: auto-home after restart', () {
    test('signed-in user, no soft logout: splash may take them home', () {
      expect(
        kivooShouldAutoGoHome(hasCurrentUser: true, softLoggedOut: false),
        isTrue,
      );
    });

    test('soft-logged-out guest: restart lands on the login screen', () {
      // The session is alive, but the player explicitly logged out —
      // only an explicit sign-in (guest button, Google, phone) brings
      // them home, and that same guest account comes back.
      expect(
        kivooShouldAutoGoHome(hasCurrentUser: true, softLoggedOut: true),
        isFalse,
      );
    });

    test('nobody signed in: no auto-home', () {
      expect(
        kivooShouldAutoGoHome(hasCurrentUser: false, softLoggedOut: false),
        isFalse,
      );
      expect(
        kivooShouldAutoGoHome(hasCurrentUser: false, softLoggedOut: true),
        isFalse,
      );
    });
  });

  group('guest persistence: username setup dialog', () {
    test('(d) returning guest WITH a stored username skips the dialog',
        () {
      // The stored name resolves before home builds, so the dialog
      // must not open again for them.
      expect(
        kivooShouldShowUsernameSetup(uid: 'guest-uid-123', userName: 'Mega_1'),
        isFalse,
      );
    });

    test('guest who never picked a name still sees the dialog', () {
      expect(
        kivooShouldShowUsernameSetup(uid: 'guest-uid-123', userName: 'Guest'),
        isTrue,
      );
      expect(
        kivooShouldShowUsernameSetup(uid: 'guest-uid-123', userName: ''),
        isTrue,
      );
      expect(
        kivooShouldShowUsernameSetup(
          uid: 'guest-uid-123',
          userName: 'bad name!',
        ),
        isTrue,
      );
    });

    test('no uid means no dialog', () {
      expect(
        kivooShouldShowUsernameSetup(uid: '', userName: 'Guest'),
        isFalse,
      );
    });
  });
}
