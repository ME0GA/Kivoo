import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;

/// Web Firebase config for Kivoo — the single source of truth (m19).
///
/// The values are public client identifiers already in the repo (they were
/// inline in main.dart and duplicated in web/firebase-messaging-sw.js);
/// they are not secrets. The service worker cannot import Dart, so it
/// keeps its own copy — see the comment at the top of
/// web/firebase-messaging-sw.js. web/index.html still carries a third copy
/// of the Google client id; that line belongs to another worker.
class DefaultFirebaseOptions {
  DefaultFirebaseOptions._();

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyA7CWAnmuXnZenlt6IqUy7crZnYg0BIpxg',
    authDomain: 'kivoo-kivoo.firebaseapp.com',
    projectId: 'kivoo-kivoo',
    storageBucket: 'kivoo-kivoo.firebasestorage.app',
    messagingSenderId: '419256001992',
    appId: '1:419256001992:web:3a6ab459070f9b8c3f0cfd',
    measurementId: 'G-ZSQKVKK2SM',
  );
}
