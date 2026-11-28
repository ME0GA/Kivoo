// ignore: library_prefixes
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as socket_io;
import 'firebase_database_service.dart';

class SocketService {
  static late socket_io.Socket socket;

  // --- الإضافة: متغيرة حفظ الـ ID والـ getter الخاص بها ---
  static String myPlayerId = '';
  static final ValueNotifier<String> myPlayerIdNotifier = ValueNotifier('');
  // UID from Firebase (ثابت بعد تسجيل الدخول)
  static String myFirebaseUid = '';

  static Future<void> syncPlayerIdToFirebase() async {
    if (myFirebaseUid.isEmpty || myPlayerId.isEmpty) {
      return;
    }

    await FirebaseDatabaseService.updatePlayerId(myPlayerId, myFirebaseUid);
  }

  static String resolvePlayerId(dynamic data, {required String fallbackId}) {
    if (data is String) {
      final trimmed = data.trim();
      return trimmed.isNotEmpty ? trimmed : fallbackId;
    }

    if (data is Map) {
      final possibleKeys = ['id', 'player_id', 'playerid', 'uid', 'socket_id'];
      for (final key in possibleKeys) {
        if (data.containsKey(key) && data[key] != null) {
          final val = data[key].toString().trim();
          if (val.isNotEmpty) return val;
        }
      }
    }

    return fallbackId;
  }

  // استماع لحدث إنشاء الغرفة بنجاح من السيرفر
  static void onRoomCreated(Function(Map<String, dynamic>) callback) {
    socket.on('roomCreated', (data) {
      callback(data);
    });
  }

  // 🚀 تم إضافة https:// في البداية لكي يتعرف عليها الـ Socket بشكل صحيح
  static const String serverUrl =
      'https://megaserver-production.up.railway.app';

  static void connectToServer() {
    socket = socket_io.io(
      serverUrl,
      socket_io.OptionBuilder()
          .setTransports(['websocket', 'polling'])
          .enableAutoConnect()
          .enableForceNew()
          // لم نعد بحاجة إلى هيدر ngrok لأن السيرفر أصبح على بيئة استضافة حقيقية
          .setReconnectionAttempts(5)
          .setReconnectionDelay(2000)
          .build(),
    );

    socket.connect();

    // --- الإضافة: استقبال الـ Player ID من السيرفر عند الاتصال ---
    socket.on('your_player_id', (data) {
      final resolvedId = resolvePlayerId(data, fallbackId: myPlayerId);
      if (resolvedId.isNotEmpty) {
        myPlayerId = resolvedId;
        myPlayerIdNotifier.value = myPlayerId;
        // ignore: avoid_print
        print('🎯 Received Player ID: $myPlayerId');
        // Persist the server player_id in Firestore whenever the Firebase UID is known.
        if (myFirebaseUid.isNotEmpty) {
          unawaited(syncPlayerIdToFirebase());
        }
      }
    });

    // الأحداث الأساسية للـ Connection Lifecycle
    socket.onConnect((_) {
      // ignore: avoid_print
      print('✅ Connected to Railway Server! Socket ID: ${socket.id}');
    });

    socket.onDisconnect((_) {
      // ignore: avoid_print
      print('❌ Disconnected from Server');
    });

    socket.onConnectError((data) {
      // ignore: avoid_print
      print('⚠️ Connect Error: $data');
    });

    socket.onError((data) {
      // ignore: avoid_print
      print('🔴 Socket Error: $data');
    });
  }

  // التحقق من حالة الاتصال
  static bool get isConnected => socket.connected;

  // 1. دالة إنشاء الغرفة
  static void createRoom({
    required String playerName,
    required String gameType,
    int maxPlayers = 4,
    bool allowChat = true,
    bool allowMic = false,
    bool isPublic = true,
  }) {
    socket.emit('createRoom', {
      'playerName': playerName,
      'gameType': gameType,
      'maxPlayers': maxPlayers,
      'allowChat': allowChat,
      'allowMic': allowMic,
      'isPublic': isPublic,
    });
  }

  // 2. دالة الانضمام للغرفة
  static void joinRoom(String roomCode, String playerName) {
    socket.emit('joinRoom', {'roomCode': roomCode, 'playerName': playerName});
  }

  // 3. تغيير حالة الاستعداد (Ready)
  static void toggleReady(String roomCode) {
    socket.emit('toggleReady', {'roomCode': roomCode});
  }

  // 4. بدء اللعبة (خاص بالمضيف/Host)
  static void startGame(String roomCode) {
    socket.emit('startGame', {'roomCode': roomCode});
  }

  // 5. مغادرة الغرفة
  static void leaveRoom(String roomCode) {
    socket.emit('leaveRoom', {'roomCode': roomCode});
  }

  // 6. قطع الاتصال تماماً عند إغلاق التطبيق
  static void disconnect() {
    socket.disconnect();
    socket.dispose();
  }
}
