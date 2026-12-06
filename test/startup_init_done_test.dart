import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/config/startup_init.dart';

// GOOGLE SIGN-IN LOOP REGRESSION (2026-12-06):
//
// Root cause: `_MyAppState.initState` reads `StartupInit.instance.done`
// BEFORE `_runApp` calls `start()`, so the old `_done ?? Future.value()`
// returned an already-completed future and the session restore ran BEFORE
// `Firebase.initializeApp`. Every `FirebaseAuth` touch threw, the Google
// redirect result was never collected, the rescue listener never attached,
// and every return from Google landed on the login page — in a fresh
// Incognito tab, with the hotfix live.
//
// This test reproduces the exact app-start ordering: read `done` first,
// then call `start()`. The pre-start `done` future must NOT complete
// before init settles. (In tests `initializeApp` throws for the missing
// platform channel and `_init` catches it, so init still settles.)
void main() {
  test('done read before start() waits for init to settle', () async {
    final preStartDone = StartupInit.instance.done;
    var settledWhenDoneCompleted = false;
    final check = preStartDone.then((_) {
      settledWhenDoneCompleted = StartupInit.instance.settled.value;
    });

    // start() runs right after runApp in the app; here it runs after the
    // pre-start read, exactly like the real order.
    StartupInit.instance.start();
    await check;

    expect(
      settledWhenDoneCompleted,
      isTrue,
      reason: 'done must not complete before Firebase init settles — '
          'otherwise the session restore runs before initializeApp and '
          'a Google redirect return loops back to login',
    );
    expect(StartupInit.instance.started, isTrue);
  });
}
