import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as socket_io;
import 'firebase_database_service.dart';

class SocketService {
  static socket_io.Socket? _socket;
  // Lazy getter: بدل late اللي كانت بتكراش لو اتستخدم قبل connectToServer
  static socket_io.Socket get socket {
    if (_socket == null) connectToServer();
    return _socket!;
  }
  static String myPlayerId = '';
  static final ValueNotifier<String> myPlayerIdNotifier = ValueNotifier('');
  static String myFirebaseUid = '';
  static bool _socketCreated = false;
  // جلسة إعادة الاتصال: الـ token بيخلي السيرفر يرجّعك لنفس الغرفة بعد قطع قصير
  static String _sessionToken = '';
  static String _freshSessionToken = '';
  static bool _resumePending = false;
  static Function(Map<String, dynamic>)? _pendingRoomCreatedCallback;
  static Map<String, dynamic>? _cachedRoomCreatedData;

  static bool get hasStablePlayerId =>
      myFirebaseUid.isNotEmpty &&
      FirebaseDatabaseService.isValidPlayerId(myPlayerId);

  static Future<void> restorePersistentPlayerId() async {
    if (myFirebaseUid.isEmpty) return;

    final stored = await FirebaseDatabaseService.getPlayerIdForUid(
      myFirebaseUid,
    );
    if (FirebaseDatabaseService.isValidPlayerId(stored)) {
      myPlayerId = stored;
      myPlayerIdNotifier.value = myPlayerId;
    }
  }

  static Future<void> syncPlayerIdToFirebase() async {
    if (myFirebaseUid.isEmpty || myPlayerId.isEmpty) {
      return;
    }

    final stored = await FirebaseDatabaseService.getPlayerIdForUid(
      myFirebaseUid,
    );
    if (FirebaseDatabaseService.isValidPlayerId(stored) &&
        stored != myPlayerId) {
      myPlayerId = stored;
      myPlayerIdNotifier.value = myPlayerId;
      return;
    }

    await FirebaseDatabaseService.updatePlayerId(myPlayerId, myFirebaseUid);
  }

  static String resolvePlayerId(dynamic data, {required String fallbackId}) {
    final fallback = fallbackId.trim();

    if (data is String) {
      final trimmed = data.trim();
      return trimmed.isNotEmpty ? trimmed : fallback;
    }

    if (data is Map) {
      final possibleKeys = [
        'playerId',
        'player_id',
        'playerid',
        'playerID',
        'id',
        'uid',
        'firebaseUid',
        'firebase_uid',
        'socket_id',
        'socketId',
        'userId',
        'user_id',
      ];

      for (final key in possibleKeys) {
        if (data.containsKey(key) && data[key] != null) {
          final val = data[key].toString().trim();
          if (val.isNotEmpty) return val;
        }
      }

      if (data.containsKey('user') && data['user'] is Map) {
        final nestedUser = data['user'] as Map;
        for (final key in possibleKeys) {
          if (nestedUser.containsKey(key) && nestedUser[key] != null) {
            final val = nestedUser[key].toString().trim();
            if (val.isNotEmpty) return val;
          }
        }
      }
    }

    return fallback;
  }
  static void onRoomCreated(Function(Map<String, dynamic>) callback) {
    socket.on('roomCreated', (data) {
      callback(data);
    });
  }
  static void registerPendingRoomCreatedCallback(
    Function(Map<String, dynamic>) callback,
  ) {
    if (kDebugMode) {
      print('🎯 [SocketService] Registering pending room created callback');
    }
    _pendingRoomCreatedCallback = callback;
    if (_cachedRoomCreatedData != null) {
      if (kDebugMode) {
        print(
          '🎯 [SocketService] Delivering CACHED room data: $_cachedRoomCreatedData',
        );
      }
      try {
        callback(_cachedRoomCreatedData!);
        _cachedRoomCreatedData = null;
        if (kDebugMode) {
          print('🎯 [SocketService] Cached callback delivered successfully');
        }
      } catch (e, st) {
        if (kDebugMode) {
          print('❌ [SocketService] Error delivering cached data: $e');
        }
        if (kDebugMode) {
          print('❌ Stack: $st');
        }
        _cachedRoomCreatedData = null;
      }
    } else {
      if (kDebugMode) {
        print(
          '🎯 [SocketService] No cached data yet, waiting for socket event...',
        );
      }
    }
  }
  static void clearPendingRoomCreatedCallback() {
    _pendingRoomCreatedCallback = null;
  }
  static const String serverUrl =
      'https://megaserver-production.up.railway.app';

  static void connectToServer() {
    if (_socketCreated) {
      try {
        _socket?.dispose();
      } catch (_) {}
    }
    _socketCreated = true;
    _socket = socket_io.io(
      serverUrl,
      socket_io.OptionBuilder()
          .setTransports(['websocket'])
          .enableAutoConnect()
          .enableForceNew()
          .setReconnectionAttempts(999999)
          .setReconnectionDelay(2000)
          .build(),
    );

    socket.connect();
    socket.on('sessionResumed', (_) {
      _resumePending = false;
      if (kDebugMode) {
        print('🔁 [SocketService] Session resumed after reconnect');
      }
    });
    socket.on('your_player_id', (data) async {
      final fresh = data is Map ? (data['sessionToken']?.toString() ?? '') : '';
      if (fresh.isNotEmpty) {
        _freshSessionToken = fresh;
        if (_sessionToken.isEmpty) {
          _sessionToken = fresh;
        } else if (_sessionToken != fresh) {
          _resumePending = true;
          socket.emit('resumeSession', {'token': _sessionToken});
          Timer(const Duration(seconds: 3), () {
            if (_resumePending) {
              // الجلسة القديمة انتهت: ابدأ بالجديدة
              _resumePending = false;
              _sessionToken = _freshSessionToken;
            }
          });
        }
      }
      if (myFirebaseUid.isNotEmpty) {
        await restorePersistentPlayerId();
        if (hasStablePlayerId) {
          unawaited(syncPlayerIdToFirebase());
          return;
        }
      }

      if (myPlayerId.isNotEmpty &&
          FirebaseDatabaseService.isValidPlayerId(myPlayerId)) {
        if (myFirebaseUid.isNotEmpty) {
          unawaited(syncPlayerIdToFirebase());
        }
        return;
      }

      final resolvedId = resolvePlayerId(data, fallbackId: myPlayerId);
      if (resolvedId.isNotEmpty && myFirebaseUid.isEmpty) {
        myPlayerId = resolvedId;
        myPlayerIdNotifier.value = myPlayerId;
        if (kDebugMode) {
          print('🎯 Using socket fallback Player ID: $myPlayerId');
        }
      }
    });
    socket.off('roomCreated');
    socket.on('roomCreated', (data) {
      try {
        if (kDebugMode) {
          print('🎯 [SocketService] Received roomCreated event: $data');
        }
        if (_pendingRoomCreatedCallback != null) {
          if (kDebugMode) {
            print(
              '🎯 [SocketService] Delivering roomCreated to pending callback',
            );
          }
          try {
            _pendingRoomCreatedCallback!(data);
          } catch (e, st) {
            if (kDebugMode) {
              print('❌ [SocketService] Error in callback: $e');
            }
            if (kDebugMode) {
              print('❌ Stack: $st');
            }
          }
        } else {
          if (kDebugMode) {
            print('🎯 [SocketService] No callback yet, caching data');
          }
          _cachedRoomCreatedData = data;
        }
      } catch (e, st) {
        if (kDebugMode) {
          print('❌ [SocketService] Error in roomCreated listener: $e');
        }
        if (kDebugMode) {
          print('❌ Stack: $st');
        }
      }
    });

    socket.onConnect((_) {
      if (kDebugMode) {
        print(
          '✅ [SocketService] Connected to Railway Server! Socket ID: ${socket.id}',
        );
      }
    });

    socket.onError((error) {
      if (kDebugMode) {
        print('❌ [SocketService] Socket error: $error');
      }
    });

    socket.onDisconnect((_) {
      if (kDebugMode) {
        print('❌ [SocketService] Disconnected from Railway Server');
      }
    });

    socket.onConnectError((error) {
      if (kDebugMode) {
        print('❌ [SocketService] Connection error: $error');
      }
    });
  }
  static bool get isConnected => socket.connected;

  static void ensureConnected() {
    try {
      if (!socket.connected || socket.disconnected) {
        socket.connect();
      }
    } catch (_) {
      connectToServer();
    }
  }
  static void createRoom({
    required String playerName,
    required String gameType,
    int maxPlayers = 4,
    bool allowChat = true,
    bool allowMic = false,
    bool isPublic = true,
  }) {
    ensureConnected();
    socket.emit('createRoom', {
      'playerName': playerName,
      'gameType': gameType,
      'maxPlayers': maxPlayers,
      'allowChat': allowChat,
      'allowMic': allowMic,
      'isPublic': isPublic,
    });
  }
  static void joinRoom(String roomCode, String playerName) {
    ensureConnected();
    socket.emit('joinRoom', {'roomCode': roomCode, 'playerName': playerName});
  }
  static void toggleReady(String roomCode) {
    socket.emit('toggleReady', {'roomCode': roomCode});
  }
  static void startGame(String roomCode) {
    socket.emit('startGame', {'roomCode': roomCode});
  }
  static void leaveRoom(String roomCode) {
    socket.emit('leaveRoom', {'roomCode': roomCode});
  }

  static void createVoiceRoom({
    required String roomName,
    required String roomType,
    required String password,
    required String playerName,
    int maxMembers = 20,
    bool isPublic = true,
    String gameType = 'Quiz Game',
  }) {
    ensureConnected();
    socket.emit('createVoiceRoom', {
      'roomName': roomName,
      'roomType': roomType,
      'password': password,
      'playerName': playerName,
      'maxMembers': maxMembers,
      'isPublic': isPublic,
      'gameType': gameType,
    });
  }

  static void joinVoiceRoom({
    required String roomCode,
    required String playerName,
    String password = '',
  }) {
    ensureConnected();
    socket.emit('joinVoiceRoom', {
      'roomCode': roomCode,
      'playerName': playerName,
      'password': password,
    });
  }

  static void voiceRoomAction(
    String roomCode,
    String action, {
    Map<String, dynamic> data = const {},
  }) {
    socket.emit('voiceRoomAction', {
      'roomCode': roomCode,
      'action': action,
      ...data,
    });
  }

  static void leaveVoiceRoom(String roomCode) {
    socket.emit('leaveVoiceRoom', {'roomCode': roomCode});
  }
  static void disconnect() {
    socket.disconnect();
    socket.dispose();
  }
}
