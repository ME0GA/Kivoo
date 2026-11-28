# Firebase security checklist (Kivoo)

These steps are done in the Firebase / Google Cloud consoles, not from code.

## 1. Firestore rules
1. Open Firebase Console > project `kivoo-kivoo` > Firestore Database > Rules.
2. Paste the content of `firestore.rules` from this repo and press Publish.
3. Before publishing, try it in the Rules Playground (login, register, send/accept a friend request, start a UNO game). The rules were written from reading the app code; they were not run against the app.

Known limit: UNO hands are stored in Firestore, so any signed-in player can still read them. Fixing that needs UNO logic on the server.

## 2. Restrict the API key
Google Cloud Console > APIs & Services > Credentials > the Android/iOS/Web API keys used by Firebase:
- Android key: restrict to "Android apps" with the package name and SHA-1 of your signing keys.
- iOS key: restrict to the iOS bundle id.
- Web key: restrict to HTTP referrers (your domains).
- Under "API restrictions", allow only the Firebase APIs you use (Identity Toolkit, Firestore, Token Service, Firebase Installations).

## 3. App Check
Firebase Console > App Check: register the Android app (Play Integrity) and iOS app (App Attest / DeviceCheck), start in "monitor" mode, then enforce for Firestore and Authentication once the metrics look clean. The app also needs the `firebase_app_check` package and `FirebaseAppCheck.instance.activate(...)` in `main.dart` (not added here because it cannot be verified without a build).

## 4. Voice (TURN)
Voice works with STUN only on most networks but fails on some mobile networks. To enable a TURN server, run the app with:

    flutter run --dart-define=TURN_URLS=turn:your.server:3478 --dart-define=TURN_USERNAME=user --dart-define=TURN_CREDENTIAL=pass

(same flags for `flutter build`). Without them nothing changes.
