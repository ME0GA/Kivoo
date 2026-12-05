import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as socket_io;
import 'error_reporter.dart';
import 'firebase_database_service.dart';
import '../../config/kivoo_env.dart';
import '../../utils/kivoo_log.dart';

class SocketService {
  static socket_io.Socket? _socket;

  // Screen listeners survive a socket being re-created: connectToServer
  // disposes the old instance, so anything registered on it is gone. Screens
  // register here instead of on one instance, and are re-attached to every
  // new socket.
  static final List<void Function(socket_io.Socket)> _connectHandlers =
      <void Function(socket_io.Socket)>[];

  static void onConnected(void Function(socket_io.Socket) handler) {
    if (!_connectHandlers.contains(handler)) _connectHandlers.add(handler);
  }

  static void offConnected(void Function(socket_io.Socket) handler) {
    _connectHandlers.remove(handler);
  }
  // Lazy getter: بدل late اللي كانت بتكراش لو اتستخدم قبل connectToServer
  static socket_io.Socket get socket {
    // NULL-CRASH FIX (2026-12-05): never surface a bare null-check
    // failure. If the connect could not produce a socket (offline, bad
    // URL), say so plainly — room flows already handle errors.
    if (_socket == null) {
      try {
        connectToServer();
      } catch (e) {
        kivooLogError('SocketService.socket', e);
      }
    }
    final s = _socket;
    if (s == null) {
      throw StateError('SocketService: no socket (connect failed)');
    }
    return s;
  }

  /// The socket only if one already exists — never creates one. Dispose
  /// paths must use this: the lazy [socket] getter would silently spin a
  /// fresh connection back up after an intentional disconnect.
  static socket_io.Socket? get maybeSocket => _socket;

  static String myPlayerId = '';
  static final ValueNotifier<String> myPlayerIdNotifier = ValueNotifier('');
  static String myFirebaseUid = '';
  static bool _socketCreated = false;
  // جلسة إعادة الاتصال: الـ token بيخلي السيرفر يرجّعك لنفس الغرفة بعد قطع قصير
  static String _sessionToken = '';
  static String _freshSessionToken = '';
  static bool _resumePending = false;
  // Handle for the session-resume fallback timer: a second `your_player_id`
  // event cancels the first timer instead of letting both fire.
  static Timer? _resumeTimer;
  // توكن Firebase اللي بيروح للسيرفر مع الاتصال: منه السيرفر بيعرف الهوية
  // (مستخدم ولا ضيف) بدل ما ياخد uid من بيانات كل رسالة.
  static String _authToken = '';
  static bool _connecting = false;
  // Firebase uid the open socket was authenticated with ('' = guest).
  static String _identityUid = '';
  // الغرفة الصوتية اللي المستخدم جواها دلوقتي (لو فيه). لو السوكت قطع ورجع
  // وصل، بندخلها تاني أوتوماتيك: السيرفر بيتعرف على الـ uid ويرجّع العضو على
  // كرسيه وملكيته بدل ما الشاشة تفضل شغالة بحالة قديمة.
  static String? _activeVoiceRoomCode;
  static String _activeVoiceRoomName = '';
  static String _activeVoiceRoomPassword = '';
  static bool _hadConnection = false;
  // Listeners run on every (re)connect, first connect included — handlers
  // must be idempotent (UNO re-syncs its room state here, so a reconnect
  // mid-game re-binds the seat and refreshes the table). They live in a
  // list instead of a second 'connect' listener, so no screen can clear
  // the service's own connect handler with off('connect').
  static final List<void Function()> _reconnectListeners =
      <void Function()>[];

  static void addReconnectListener(void Function() listener) {
    if (!_reconnectListeners.contains(listener)) {
      _reconnectListeners.add(listener);
    }
  }

  static void removeReconnectListener(void Function() listener) {
    _reconnectListeners.remove(listener);
  }

  // آخر رد من السيرفر على إنشاء/دخول غرفة. بيتحفظ هنا عشان شاشة اللوبي تلاقي
  // كود الغرفة الحقيقي حتى لو الحدث وصل قبل ما الشاشة تبدأ تسمع.
  static Map<String, dynamic>? lastRoomSnapshot;

  // KIVOO_ERRFIX P3: reconnect backoff. The socket.io Manager already
  // retries with exponential backoff + jitter (the delay doubles on every
  // failed attempt up to the max, ±50% jitter — see Manager._Backoff);
  // these constants only set its floor and ceiling. The old config was a
  // flat 2s delay capped at the Manager default of 5s, so a dead server
  // got hammered every ~2s forever. Attempts stay effectively infinite:
  // disconnect() stops the loop explicitly (see below), and a manual
  // disconnect must never be "retried" back to life.
  static const int reconnectDelayMs = 1000;
  static const int reconnectDelayMaxMs = 30000;
  static const int reconnectAttempts = 999999;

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

  /// Override with --dart-define=KIVOO_SERVER_URL=http://192.168.x.x:3000 to
  /// reach a local test server from another device (a phone on the same
  /// Wi-Fi). localhost only works on the machine that runs the server.
  /// `--dart-define=KIVOO_ENV=dev|staging|prod` (default prod) picks the
  /// environment; see [KivooEnv] for the per-env overrides. The default
  /// production URL is unchanged.
  static String get serverUrl => KivooEnv.serverUrl;

  static void connectToServer() {
    if (_socketCreated) {
      try {
        _socket?.dispose();
      } catch (e) {
        kivooLogError('SocketService.connectToServer dispose', e);
      }
    }
    _socketCreated = true;
    _connecting = false;
    _socket = socket_io.io(
      serverUrl,
      socket_io.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .enableForceNew()
          .setReconnectionAttempts(reconnectAttempts)
          .setReconnectionDelay(reconnectDelayMs)
          .setReconnectionDelayMax(reconnectDelayMaxMs)
          .setAuth(<String, dynamic>{'token': _authToken})
          .build(),
    );

    // بنجيب توكن جديد قبل أول اتصال والسوكت بيوصل بعده، عشان أول رسالة
    // توصل السيرفر تكون بهوية صح بدل ما تتعامل كضيف.
    unawaited(_connectWithFreshToken(socket));
    // The previous socket was disposed above, so hand every registered
    // screen its handlers back on the new instance.
    for (final handler
        in List<void Function(socket_io.Socket)>.from(_connectHandlers)) {
      try {
        handler(socket);
      } catch (e) {
        kivooLogError('SocketService.connectToServer handler', e);
      }
    }
    // KIVOO_AUTHFIX P78: also reconnect when the account shows up after
    // the socket was opened (reload while signed in).
    _watchAuthChanges();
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
          _resumeTimer?.cancel();
          _resumeTimer = Timer(const Duration(seconds: 3), () {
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
    socket.on('roomCreated', (data) {
      if (data is Map) {
        lastRoomSnapshot = Map<String, dynamic>.from(data);
      }
    });
    socket.on('roomJoined', (data) {
      if (data is Map) {
        lastRoomSnapshot = Map<String, dynamic>.from(data);
      }
    });
    // The voice room this socket belongs to, by the server's own answer:
    // `createVoiceRoom` cannot know the code yet (the server generates it),
    // so the code is recorded here, when `voiceRoomCreated` comes back.
    // Without this, the owner never re-joins after a reconnect (see
    // `createVoiceRoom` below) and every room action is refused with
    // "not in this room" while the screen still shows him as OWNER.
    socket.on('voiceRoomCreated', (data) {
      if (data is Map) {
        lastRoomSnapshot = Map<String, dynamic>.from(data);
        final code = data['roomCode']?.toString() ?? '';
        if (code.isNotEmpty) _activeVoiceRoomCode = code;
      }
    });
    socket.on('voiceRoomJoined', (data) {
      if (data is Map) {
        lastRoomSnapshot = Map<String, dynamic>.from(data);
        final code = data['roomCode']?.toString() ?? '';
        if (code.isNotEmpty) _activeVoiceRoomCode = code;
      }
    });
    socket.onConnect((_) {
      if (kDebugMode) {
        print(
          '✅ [SocketService] Connected to Railway Server! Socket ID: ${socket.id}',
        );
      }
      // رجوع بعد انقطاع مش أول اتصال: نرجّع المستخدم لغرفته الصوتية. أول
      // اتصال بيتم قبل ما حد يدخل غرفة أصلاً، فمفيش إيه نرجّعه له.
      if (_hadConnection && _activeVoiceRoomCode != null) {
        joinVoiceRoom(
          roomCode: _activeVoiceRoomCode!,
          playerName: _activeVoiceRoomName,
          password: _activeVoiceRoomPassword,
        );
      }
      _hadConnection = true;
      for (final listener in List<void Function()>.of(_reconnectListeners)) {
        try {
          listener();
        } catch (e) {
          kivooLogError('SocketService reconnect listener', e);
        }
      }
    });

    socket.onError((error) {
      if (kDebugMode) {
        print('❌ [SocketService] Socket error: $error');
      }
      // KIVOO_ERRFIX P3: transient socket errors are logged, not hidden.
      // The reporter dedups per session (same error once), so a dead
      // server retrying every few seconds files one report, not thousands.
      if (error != null) {
        unawaited(ErrorReporter.instance.report(error));
      }
    });

    socket.onDisconnect((_) {
      if (kDebugMode) {
        print('❌ [SocketService] Disconnected from Railway Server');
      }
      // إعادة الاتصال بتحصل بعد ثانيتين: بنحدّث التوكن قبلها عشان الهوية متضيعش.
      unawaited(_refreshAuthToken(socket));
    });

    socket.onConnectError((error) {
      if (kDebugMode) {
        print('❌ [SocketService] Connection error: $error');
      }
      // KIVOO_ERRFIX P3: same as onError — one report per session per
      // signature, so repeated failed reconnects do not spam the log.
      // (The Manager keeps retrying with backoff regardless; reporting
      // never interferes with the retry loop.)
      if (error != null) {
        unawaited(ErrorReporter.instance.report(error));
      }
    });
  }

  // توكن الهوية: بيتقرا من Firebase قبل الاتصال وقبل كل إعادة اتصال.
  static Future<String> _readAuthToken() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return '';
      final token = await user.getIdToken().timeout(const Duration(seconds: 6));
      return token ?? '';
    } catch (e) {
      kivooLogError('SocketService._readAuthToken', e);
      return '';
    }
  }

  static Future<void> _connectWithFreshToken(socket_io.Socket target) async {
    if (_connecting) return;
    _connecting = true;
    try {
      final token = await _readAuthToken();
      if (token.isNotEmpty) {
        final changed = _authToken != token;
        _authToken = token;
        // KIVOO_AUTHFIX P79: rebuild the socket when the token changed so
        // it travels in the handshake options themselves. Assigning
        // `auth` on the live socket was not enough on the first connect
        // after a reload: the server still treated it as a guest.
        if (changed) {
          _connecting = false;
          connectToServer();
          return;
        }
        target.auth = <String, dynamic>{'token': token};
      }
      _identityUid = token.isNotEmpty
          ? (FirebaseAuth.instance.currentUser?.uid ?? '')
          : '';
      // KIVOO_AUTHFIX P80: the sign-in path sets myFirebaseUid before the
      // socket reconnects, which is what lets your_player_id restore the
      // stored player id. A restored session skipped that, so the account
      // never got its player id back after a reload.
      if (_identityUid.isNotEmpty) {
        if (myFirebaseUid.isEmpty) {
          myFirebaseUid = _identityUid;
        }
        unawaited(restorePersistentPlayerId());
      }
      // The token read is async: by the time it returns, the socket may
      // have been disconnected (or replaced by a fresh one). Never connect
      // a stale socket — that would resurrect a connection the user (or a
      // dispose) intentionally tore down.
      if (target != _socket) return;
      if (!target.connected) target.connect();
      // KIVOO_AUTHFIX P81: the server settles identity once, from the
      // handshake token, and offers a 'refreshToken' event to upgrade it
      // mid-connection (identity.js). The client never sent it, so a
      // socket that opened before Firebase restored the session stayed a
      // guest for its whole life.
      unawaited(_pushFreshTokenWhenConnected(target, token));
    } catch (e) {
      kivooLogError('SocketService._connectWithFreshToken', e);
      // أي فشل هنا ميوقفش التطبيق: بيكمل ضيف لحد ما التوكن ييجي في إعادة اتصال.
    } finally {
      _connecting = false;
    }
  }

  static Future<void> _refreshAuthToken(socket_io.Socket target) async {
    final token = await _readAuthToken();
    if (token.isEmpty) return;
    _authToken = token;
    target.auth = <String, dynamic>{'token': token};
  }

  // KIVOO_AUTHFIX P78: one auth-state listener. Firebase restores the
  // signed-in user a moment after a reload, which is after the socket has
  // already opened as a guest. Reconnect with the account identity when
  // that happens instead of waiting for the next manual sign-in.
  static bool _authWatchAttached = false;

  static void _watchAuthChanges() {
    if (_authWatchAttached) return;
    _authWatchAttached = true;
    try {
      FirebaseAuth.instance.authStateChanges().listen((user) {
        final uid = user?.uid ?? '';
        if (uid.isEmpty) {
          _identityUid = '';
          return;
        }
        if (uid != _identityUid) {
          unawaited(refreshIdentity());
        }
      });
    } catch (e) {
      kivooLogError('SocketService._watchAuthChanges', e);
    }
  }

  /// Makes sure the socket is connected as the current account before an
  /// action the server only allows for signed-in players (creating a room).
  /// Returns false when there is no account, or the token never landed.
  static Future<bool> ensureAuthed({
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return false;
    // KIVOO_AUTHFIX P79: do exactly what a form sign-in does (main.dart
    // sets myFirebaseUid, then refreshes the socket identity) before the
    // first create attempt, so a restored session behaves like a fresh
    // sign-in.
    if (myFirebaseUid.isEmpty) {
      myFirebaseUid = uid;
    }
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final live = maybeSocket;
      if (live != null && live.connected && _identityUid == uid) {
        if (myFirebaseUid.isEmpty) {
          myFirebaseUid = uid;
        }
        await restorePersistentPlayerId();
        if (hasStablePlayerId) {
          unawaited(syncPlayerIdToFirebase());
        }
        // KIVOO_AUTHFIX P81: make sure the server has upgraded this
        // connection to the account before a privileged action goes out.
        final fresh = await _readAuthToken();
        if (fresh.isNotEmpty && live != null) {
          try {
            live.emit('refreshToken', <String, dynamic>{'token': fresh});
          } catch (e) {
            kivooLogError('SocketService.ensureAuthed refreshToken', e);
          }
          await Future<void>.delayed(const Duration(milliseconds: 150));
        }
        return true;
      }
      if (live != null && live.connected && _identityUid != uid) {
        // Connected as a guest: drop it so the next attempt rebuilds with
        // the account token.
        try {
          live.disconnect();
        } catch (e) {
          kivooLogError('SocketService.ensureAuthed disconnect', e);
        }
      }
      _connecting = false;
      await _connectWithFreshToken(socket);
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    final last = maybeSocket;
    return last != null && last.connected && _identityUid == uid;
  }

  /// Pushes a freshly read ID token to the server once the socket is up,
  /// so the server can upgrade a guest connection to the signed-in user.
  static Future<void> _pushFreshTokenWhenConnected(
    socket_io.Socket target,
    String token,
  ) async {
    if (token.isEmpty) return;
    final deadline = DateTime.now().add(const Duration(seconds: 8));
    while (!target.connected && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!target.connected) return;
    try {
      target.emit('refreshToken', <String, dynamic>{'token': token});
    } catch (e) {
      kivooLogError('SocketService._pushFreshTokenWhenConnected', e);
    }
  }

  /// The socket is opened before anyone signs in, so it starts as a guest.
  /// Call this after a sign-in or sign-out to reconnect with the right
  /// identity instead of staying a guest until the next reconnect.
  static Future<void> refreshIdentity() async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (socket.connected && uid == _identityUid) return;
    try {
      socket.disconnect();
    } catch (e) {
      kivooLogError('SocketService.refreshIdentity disconnect', e);
    }
    _connecting = false;
    await _connectWithFreshToken(socket);
  }

  static bool get isConnected => socket.connected;

  static void ensureConnected() {
    try {
      if (!socket.connected || socket.disconnected) {
        // مش بنعمل connect() هنا على طول: الاتصال لازم يستنى التوكن، وإلا
        // أول اتصال يبقى ضيف والسيرفر ميعرفش صاحب الحساب.
        unawaited(_connectWithFreshToken(socket));
      }
    } catch (e) {
      kivooLogError('SocketService.ensureConnected', e);
      connectToServer();
    }
  }

  static void createVoiceRoom({
    required String roomName,
    required String roomType,
    required String password,
    required String playerName,
    int maxMembers = 20,
    bool isPublic = true,
    String gameType = 'Quiz Game',
    int gamePlayers = 4,
  }) {
    ensureConnected();
    // The owner must be re-attached after a reconnect too: remember who
    // created this room and with which password, so the auto re-join on
    // connect (and `rejoinActiveVoiceRoom` below) covers the host as well
    // as joiners. The room code itself only arrives with `voiceRoomCreated`,
    // where it is recorded (see `connectToServer`).
    _activeVoiceRoomName = playerName;
    _activeVoiceRoomPassword = password;
    socket.emit('createVoiceRoom', {
      // The firebase uid lets the server give this player the same seat when
      // they come back after a reload.
      'uid': FirebaseAuth.instance.currentUser?.uid ?? '',
      'roomName': roomName,
      'roomType': roomType,
      'password': password,
      'playerName': playerName,
      'maxMembers': maxMembers,
      'isPublic': isPublic,
      'gameType': gameType,
      'gamePlayers': gamePlayers,
    });
  }

  static void joinVoiceRoom({
    required String roomCode,
    required String playerName,
    String password = '',
  }) {
    ensureConnected();
    _activeVoiceRoomCode = roomCode;
    _activeVoiceRoomName = playerName;
    _activeVoiceRoomPassword = password;
    socket.emit('joinVoiceRoom', {
      'uid': FirebaseAuth.instance.currentUser?.uid ?? '',
      'roomCode': roomCode,
      'playerName': playerName,
      'password': password,
    });
  }

  /// Emits a voice-room action on the socket that is actually connected.
  /// Never creates a connection: the lazy [socket] getter would spin up a
  /// fresh, unjoined socket whose emits the server rejects and whose answers
  /// nobody is listening for. Returns false when there is no live socket so
  /// the caller can tell the player instead of doing nothing.
  static bool voiceRoomAction(
    String roomCode,
    String action, {
    Map<String, dynamic> data = const {},
  }) {
    final live = maybeSocket;
    if (live == null || !live.connected) {
      kivooLogError(
        'SocketService.voiceRoomAction',
        'no live socket for ' + action,
      );
      return false;
    }
    live.emit('voiceRoomAction', {
      'roomCode': roomCode,
      'action': action,
      ...data,
    });
    return true;
  }

  /// BUG 19 (2026-12-05): tells the server this player left the app
  /// (background) or came back, so the other players in the room can see
  /// them as away / back. The server finds the socket's rooms itself, so
  /// only the flag travels. The server does not handle this event yet —
  /// socket.io ignores unknown events, so emitting early is harmless and
  /// the room display lights up as soon as the server change lands (see
  /// the round report for the exact server change).
  static void emitAway(bool away) {
    try {
      maybeSocket?.emit('playerAway', <String, dynamic>{'away': away});
    } catch (_) {}
  }

  static void leaveVoiceRoom(String roomCode) {
    // خروج بإرادة المستخدم أو طرد: مفيش رجوع أوتوماتيك بعدها.
    if (_activeVoiceRoomCode == roomCode) {
      _activeVoiceRoomCode = null;
      _activeVoiceRoomName = '';
      _activeVoiceRoomPassword = '';
    }
    socket.emit('leaveVoiceRoom', {'roomCode': roomCode});
  }

  /// Re-attaches the current socket to the voice room it belongs to, if any.
  /// The server only knows members by their live socket id, so after a
  /// reconnect the client must re-join or every room action is refused with
  /// "not in this room" — even for the owner. The auto re-join on connect
  /// covers the usual case; this is the manual retry for the error path.
  static void rejoinActiveVoiceRoom() {
    final code = _activeVoiceRoomCode;
    if (code == null || code.isEmpty) return;
    joinVoiceRoom(
      roomCode: code,
      playerName: _activeVoiceRoomName,
      password: _activeVoiceRoomPassword,
    );
  }
  /// Disconnects and disposes the socket client, if one exists, and forgets
  /// it so the [socket] getter creates a fresh client next time (m36).
  /// Calling this with no socket is a no-op — it never creates a sacrificial
  /// client just to disconnect it.
  static void disconnect() {
    _resumeTimer?.cancel();
    _resumeTimer = null;
    final s = _socket;
    if (s == null) return;
    // Stopping the socket alone leaves its Manager's reconnect loop alive:
    // the 20s connect-timeout timer survives (and re-arms on every reconnect
    // attempt, with reconnectionAttempts set to 999999). Disconnect the
    // Manager too: it sets skipReconnect and runs cleanup(), which cancels
    // the timeout timer. Without this the client keeps reconnecting in the
    // background after every intentional disconnect.
    try {
      s.io.disconnect();
    } catch (e) {
      kivooLogError('SocketService.disconnect manager', e);
    }
    s.disconnect();
    s.dispose();
    _socket = null;
    _socketCreated = false;
  }
}
