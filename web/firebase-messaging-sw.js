/* Firebase Cloud Messaging service worker for the Kivoo web app.
   Free plan: no Cloud Functions, the game server sends the pushes.
   Firebase JS SDK pinned to the version FlutterFire uses
   (firebase_core_web's supportedFirebaseJsSdkVersion).
   NOTE (m19): the Firebase config below duplicates lib/firebase_options.dart,
   which is the single source of truth in the Dart app. A service worker
   cannot import Dart, so this copy is kept in sync by hand; if the Firebase
   project changes, update both files (and the google-signin-client_id in
   web/index.html). */
importScripts('https://www.gstatic.com/firebasejs/12.19.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/12.19.0/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyA7CWAnmuXnZenlt6IqUy7crZnYg0BIpxg',
  authDomain: 'kivoo-kivoo.firebaseapp.com',
  projectId: 'kivoo-kivoo',
  storageBucket: 'kivoo-kivoo.firebasestorage.app',
  messagingSenderId: '419256001992',
  appId: '1:419256001992:web:3a6ab459070f9b8c3f0cfd',
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage((payload) => {
  const note = payload.notification || {};
  const data = payload.data || {};
  const title = note.title || 'Kivoo';
  const options = {
    body: note.body || '',
    icon: '/icons/Icon-192.png',
    data: data,
  };
  self.registration.showNotification(title, options);
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  // Keep the deep link: a room invite opens straight into that room
  // (?join=CODE), instead of always landing on home.
  const data = (event.notification && event.notification.data) || {};
  const roomCode = data.roomCode || data.room_code || '';
  let url = 'https://kivoo-kivoo.web.app';
  if (roomCode) {
    url = 'https://kivoo-kivoo.web.app/?join=' + encodeURIComponent(roomCode);
  }
  event.waitUntil(clients.openWindow(url));
});
