import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'socket_service.dart';

import '../../utils/kivoo_log.dart';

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

  /// The game server that sends the pushes. Single source of truth:
  /// [SocketService.serverUrl] (M20 — the duplicate hardcoded URL is gone).
  static String get serverBase => SocketService.serverUrl;

  /// Persisted notifications on/off setting (M15). On by default.
  static const String notificationsPrefsKey = 'kivoo_notifications_enabled';

  static Future<bool> notificationsEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(notificationsPrefsKey) ?? true;
    } catch (_) {
      return true;
    }
  }

  /// Turns notifications on/off. Turning them off deletes this device's FCM
  /// token (so the server cannot push to it any more) and removes the token
  /// from the player's profile. Turning them back on takes effect on the
  /// next [start] call.
  static Future<void> setNotificationsEnabled(
    bool enabled, {
    String uid = '',
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(notificationsPrefsKey, enabled);
    } catch (_) {}
    if (enabled) return;
    _started = false;
    try {
      final messaging = FirebaseMessaging.instance;
      final token = await messaging.getToken(
        vapidKey: kIsWeb ? vapidKey : null,
      );
      await messaging.deleteToken();
      if (uid.isNotEmpty && token != null && token.isNotEmpty) {
        await FirebaseFirestore.instance.collection('users').doc(uid).set(
          <String, dynamic>{
            'fcm_tokens': FieldValue.arrayRemove(<String>[token]),
          },
          SetOptions(merge: true),
        );
      }
    } catch (_) {}
  }

  /// KIVOO_SECFIX S10: deletes this device's FCM token on sign-out and
  /// removes it from the OLD account's `fcm_tokens`, so a shared device
  /// stops receiving the old account's pushes. Same token-deletion block
  /// as [setNotificationsEnabled(false)], but without touching the
  /// notifications on/off preference: turning notifications back on (or
  /// signing in again) re-registers a fresh token via [start]. Never
  /// throws: sign-out must never be blocked by push cleanup.
  static Future<void> deleteTokenForLogout(String uid) async {
    try {
      final messaging = FirebaseMessaging.instance;
      final token = await messaging.getToken(
        vapidKey: kIsWeb ? vapidKey : null,
      );
      await messaging.deleteToken();
      if (uid.isNotEmpty && token != null && token.isNotEmpty) {
        await FirebaseFirestore.instance.collection('users').doc(uid).set(
          <String, dynamic>{
            'fcm_tokens': FieldValue.arrayRemove(<String>[token]),
          },
          SetOptions(merge: true),
        );
      }
    } catch (_) {}
  }

  static bool _started = false;
  static StreamSubscription<String>? _tokenRefreshSub;
  static StreamSubscription<RemoteMessage>? _messageSub;

  /// Cancels the listeners registered by [start] and allows a later
  /// [start] to register them again for a different uid. Call this on
  /// sign-out, before [start] is called for the next user.
  /// Never throws: sign-out awaits this, and a stuck subscription cancel
  /// must not block it (or leave [_started] set for the next user).
  static Future<void> stop() async {
    try {
      await _tokenRefreshSub?.cancel();
      await _messageSub?.cancel();
    } catch (e) {
      kivooLogError('PushService.stop', e);
    } finally {
      _tokenRefreshSub = null;
      _messageSub = null;
      _started = false;
    }
  }

  /// Asks for permission, stores this device's token and listens for pushes
  /// that arrive while the app is open. Does nothing when the player turned
  /// notifications off in Settings (M15).
  static Future<void> start(String uid) async {
    if (uid.isEmpty || _started) return;
    if (!await notificationsEnabled()) return;
    _started = true;
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        // Not started after all: clear the flag so a later start() (e.g.
        // after the player allows notifications in system settings) can
        // try again instead of being blocked for the whole session.
        _started = false;
        return;
      }
      await _saveToken(uid);
      _tokenRefreshSub = messaging.onTokenRefresh.listen((token) {
        if (token.isNotEmpty) _storeToken(uid, token);
      });
      _messageSub = FirebaseMessaging.onMessage.listen((message) {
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
    } catch (e) {
      kivooLogError('PushService.start', e);
      // Push is an extra: a failure here must never break the app. Undo
      // any half-registered listeners and clear _started so the next
      // start() retries cleanly instead of no-oping forever.
      await stop();
    }
  }

  static Future<void> _saveToken(String uid) async {
    try {
      final token = await FirebaseMessaging.instance.getToken(
        vapidKey: kIsWeb ? vapidKey : null,
      );
      if (token == null || token.isEmpty) return;
      await _storeToken(uid, token);
    } catch (e) {
      kivooLogError('PushService._saveToken', e);
    }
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
    } catch (e) {
      kivooLogError('PushService._storeToken', e);
    }
  }

  /// Asks the server to push a notification to [toUid]. Fire and forget: a
  /// failed push never blocks the action that caused it. Single attempt
  /// with an 8 s timeout, deliberately no retry — a retried POST could
  /// deliver the same notification twice.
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
      final response = await http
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
      // A failed push used to be indistinguishable from a sent one: the
      // status was never checked. Still fire-and-forget, but a non-2xx now
      // surfaces in debug instead of vanishing.
      if (response.statusCode < 200 || response.statusCode >= 300) {
        kivooLogError(
          'PushService.notify',
          'POST /api/push returned ${response.statusCode} for $toUid',
        );
      }
    } catch (e) {
      kivooLogError('PushService.notify', e);
    }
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
    } catch (e) {
      kivooLogError('NotificationCenterBridge.add', e);
    }
  }
}
