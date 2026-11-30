import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Background notifications on the free plan.
///
/// The device registers its FCM token on the player's own profile
/// (`users/{uid}.fcm_tokens`), so no rules change is needed: the owner already
/// writes their own doc. When something happens, the app asks the game server
/// to push it (`POST /api/push`) with the player's Firebase ID token, and the
/// server sends it to the recipient's registered devices.
///
/// Free-plan notes worth knowing:
///   * Android works with a normal FCM setup.
///   * Web works while the browser allows notifications; on iPhone the web app
///     must be added to the home screen first (free, no Apple developer plan).
///   * Nothing here costs money: FCM itself is free and no Cloud Functions are
///     used. The server only needs the FCM service key as an env variable.
class PushService {
  PushService._();

  /// The web push certificate from the Firebase console (public key, safe to
  /// ship in the app).
  static const String vapidKey =
      'BLgWAGotyuXVIOPfErMNF4CKdAKo7DPwdYrtPxPxSmQDNey2JqYfRg7Z_ecc5fWm3wk6Xh6gsPyhV18NbYwaUxc';

  /// The game server that sends the pushes.
  static const String serverBase = 'https://megaserver-production.up.railway.app';

  static bool _started = false;

  /// Asks for permission, stores this device's token and listens for pushes
  /// that arrive while the app is open.
  static Future<void> start(String uid) async {
    if (uid.isEmpty || _started) return;
    _started = true;
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      await _saveToken(uid);
      messaging.onTokenRefresh.listen((token) {
        if (token.isNotEmpty) _storeToken(uid, token);
      });
      FirebaseMessaging.onMessage.listen((message) {
        // While the app is open the system banner may not show: keep the entry
        // in the bell list so nothing is lost.
        final data = message.data;
        NotificationCenterBridge.add(
          toUid: uid,
          kind: (data['kind'] ?? 'message').toString(),
          title: (message.notification?.title ?? '').toString(),
          body: (message.notification?.body ?? '').toString(),
          fromUid: (data['fromUid'] ?? '').toString(),
          chatId: (data['chatId'] ?? '').toString(),
          roomCode: (data['roomCode'] ?? '').toString(),
        );
      });
    } catch (_) {
      // Push is an extra: a failure here must never break the app.
    }
  }

  static Future<void> _saveToken(String uid) async {
    try {
      final token = await FirebaseMessaging.instance.getToken(
        vapidKey: kIsWeb ? vapidKey : null,
      );
      if (token == null || token.isEmpty) return;
      await _storeToken(uid, token);
    } catch (_) {}
  }

  static Future<void> _storeToken(String uid, String token) async {
    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).set(
        <String, dynamic>{
          'fcm_tokens': FieldValue.arrayUnion(<String>[token]),
          'fcm_updated_at': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    } catch (_) {}
  }

  /// Asks the server to push a notification to [toUid]. Fire and forget: a
  /// failed push never blocks the action that caused it.
  static Future<void> notify({
    required String toUid,
    required String title,
    required String body,
    String kind = 'message',
    String chatId = '',
    String roomCode = '',
  }) async {
    if (toUid.isEmpty) return;
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      final idToken = await user.getIdToken();
      if (idToken == null || idToken.isEmpty) return;
      await http
          .post(
            Uri.parse('$serverBase/api/push'),
            headers: <String, String>{
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $idToken',
            },
            body: jsonEncode(<String, dynamic>{
              'toUid': toUid,
              'title': title,
              'body': body,
              'kind': kind,
              'chatId': chatId,
              'roomCode': roomCode,
            }),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }
}

/// Small bridge so this file does not need to import the notification screen:
/// it writes the same bell entries the app already shows.
class NotificationCenterBridge {
  NotificationCenterBridge._();

  static Future<void> add({
    required String toUid,
    required String kind,
    required String title,
    required String body,
    String fromUid = '',
    String chatId = '',
    String roomCode = '',
  }) async {
    if (toUid.isEmpty) return;
    if (title.isEmpty && body.isEmpty) return;
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(toUid)
          .collection('notifications')
          .add(<String, dynamic>{
            'kind': kind,
            'title': title,
            'body': body,
            'from_uid': fromUid,
            'from_name': '',
            'room_code': roomCode,
            'chat_id': chatId,
            'read': false,
            'created_at': FieldValue.serverTimestamp(),
          });
    } catch (_) {}
  }
}
