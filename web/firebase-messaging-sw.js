/* Firebase Cloud Messaging service worker for the Kivoo web app.
   Free plan: no Cloud Functions, the game server sends the pushes. */
importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-messaging-compat.js');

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
  event.waitUntil(clients.openWindow('https://kivoo-kivoo.web.app'));
});
