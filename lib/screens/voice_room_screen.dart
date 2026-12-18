import '../../chess/chess_game_screen.dart';

import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'dart:math';

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../config/app_links.dart';
import 'coin_shop_screen.dart';
import '../../services/firebase_database_service.dart';
import '../../services/game_invite_service.dart';
import 'game_placeholder_screen.dart';
import 'game_screen.dart';
import '../../services/player_actions.dart';
import '../../services/music_search.dart';
import '../../services/room_music_service.dart';
import '../../models/room_memory.dart';
import '../../services/socket_service.dart';
import 'package:socket_io_client/socket_io_client.dart' as socket_io;
import '../../services/sound_manager.dart';
import '../tile_match/room_game_picker.dart';
import '../tile_match/tile_match_lobby_screen.dart';
import '../../uno/uno_game_screen.dart';
import '../ghamza/ghamza_online_screen.dart';
import '../../services/voice_webrtc_service.dart';
import '../../widgets/app_banner.dart';
import '../../services/economy_service.dart';
import '../../widgets/mini_player_capsule.dart';
import '../../widgets/profile_photo.dart';
import '../../config/app_theme.dart';
import '../case_file/case_file_screen.dart';

class VoiceRoomScreen extends StatefulWidget {
  final String roomCode;
  final String roomName;
  final String roomType;
  final bool isHost;
  final String playerName;
  final List<Map<String, dynamic>> initialMembers;
  final String currentLanguage;
  final bool isDarkMode;

  /// True when the room we are walking into already has a Tile Match lobby
  /// open (a friend just accepted an invite, for example).
  final bool initialGameOpen;

  /// The room's member limit, and how many players the leader picked for the
  /// game (2 to 8). The live values arrive with every room snapshot.
  final int initialMaxMembers;
  final int initialGamePlayers;

  /// The room's music state at the moment we join, from the join snapshot,
  /// so a late joiner sees the real state on the first paint.
  final bool initialMusicEnabled;
  final double initialMusicVolume;

  const VoiceRoomScreen({
    super.key,
    required this.roomCode,
    required this.roomName,
    required this.roomType,
    required this.isHost,
    required this.playerName,
    this.initialMembers = const [],
    this.currentLanguage = 'العربية (مصر)',
    this.isDarkMode = true,
    this.initialGameOpen = false,
    this.initialMaxMembers = 8,
    this.initialGamePlayers = 4,
    this.initialMusicEnabled = false,
    this.initialMusicVolume = 0.8,
  });

  @override
  State<VoiceRoomScreen> createState() => _VoiceRoomScreenState();
}

class _VoiceRoomScreenState extends State<VoiceRoomScreen>
    with SingleTickerProviderStateMixin {
  late List<Map<String, dynamic>> _members;
  final _messageController = TextEditingController();
  final List<Map<String, dynamic>> _messages = [];
  bool _isMuted = false;
  bool _isSpeakerOn = true;
  late final RoomMusicService _musicService;
  List<RoomMusicTrack> _tracks = RoomMusicService.defaultTracks;
  RoomMusicTrack? _currentTrack;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isPlaying = false;
  bool _isUploadingTrack = false;
  bool _shuffle = false;
  bool _musicRequestPending = false;
  List<Map<String, dynamic>> _library = const [];
  List<Map<String, dynamic>> _queue = const [];
  double _volume = 0.8;
  late String _roomType;

  /// Room types travel to the server as Arabic keys; show them in the UI language.
  String _roomTypeLabel(String type) {
    if (_isArabic) return type;
    switch (type) {
      case 'عادي':
        return 'Chill';
      case 'الموسيقى':
        return 'Music';
      case 'الألعاب':
        return 'Games';
      case 'تعـارف':
        return 'Meet people';
      case 'مزاد':
        return 'Auction';
      default:
        return type;
    }
  }

  late bool _isOwnerState;
  bool _isCoHostState = false;
  String _coHostId = '';
  bool _musicEnabled = false;
  late final AnimationController _cohostBarController;
  bool _isMinimized = false;
  // The welcome banner hides itself a few seconds after entering the room,
  // and the X on it hides it at once. Both paths cancel the timer.
  bool _showWelcomeNotice = true;
  Timer? _welcomeNoticeTimer;
  // The "not in this room" error gets one automatic re-join attempt per
  // screen lifetime, then stays quiet instead of looping.
  bool _rejoinAttempted = false;
  bool _gameOpen = false;
  String? _openGameType;
  int _roomMaxMembers = 8;
  // كراسي الغرفة من السيرفر: مين قاعد على كل كرسي وإيه المقفول. فاضية لو
  // السيرفر قديم ومبيبعتهمش، وساعتها بنرسم بالشكل القديم.
  List<dynamic> _seats = const [];
  List<dynamic> _lockedSeats = const [];
  int _gamePlayers = 4;
  final ValueNotifier<int> _musicSheetTick = ValueNotifier(0);
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration?>? _durationSubscription;
  StreamSubscription<PlayerState>? _playerStateSubscription;
  Timer? _positionPollTimer;
  bool _seeking = false;

  bool get _isOwner => _isOwnerState;

  bool get _isCoHost => _isCoHostState;

  /// المساعد معاه كل صلاحيات المالك ما عدا طرد المالك نفسه.
  bool get _canManage => _isOwnerState || _isCoHostState;

  /// الموسيقى شغالة بس لما المالك يفعّلها، وبعدها المالك والمساعد يتحكموا فيها.
  bool get _canPlayMusic => _musicEnabled && _canManage;

  /// Adding a song is never locked for the host: every new room starts with
  /// music off, so a plain `!_musicEnabled` check locks the owner out of his
  /// own room's library. Guests still respect the lock.
  bool get _canAddMusic => _musicEnabled || _isOwner;

  bool get _isArabic => widget.currentLanguage != 'English';

  String _tr3(String eg, String sa, String en) {
    final l = widget.currentLanguage;
    if (l == 'English') return en;
    if (l == 'العربية (السعودية)') return sa;
    return eg;
  }

  Color get _background => KivooTheme.scaffoldFor(widget.isDarkMode);
  Color get _textColor => KivooTheme.ink(widget.isDarkMode);
  Color get _mutedColor => KivooTheme.mutedFor(widget.isDarkMode);

  @override
  void initState() {
    super.initState();
    _musicEnabled = widget.initialMusicEnabled;
    _volume = widget.initialMusicVolume.clamp(0.0, 1.0);
    // Remember the room so a reload lands back here, on the same seat.
    RoomMemory.remember(code: widget.roomCode, name: widget.roomName);
    unawaited(SoundManager.enterVoiceRoom());
    _watchCaseFileRoom();
    _members = widget.initialMembers.isEmpty
        ? [
            {
              'id': SocketService.myPlayerId,
              'name': widget.playerName,
              'isHost': widget.isHost,
              'isMuted': false,
              'isSpeaking': false,
            },
          ]
        : List<Map<String, dynamic>>.from(widget.initialMembers);
    _roomType = widget.roomType;
    _isOwnerState = widget.isHost;
    _cohostBarController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);
    _roomMaxMembers = widget.initialMaxMembers;
    // Ghamza tables hold up to 16; the picker re-clamps per game.
    _gamePlayers = widget.initialGamePlayers.clamp(2, 16);
    _voiceWebRtc = VoiceWebRtcService(
      roomCode: widget.roomCode,
      localId: SocketService.socket.id ?? SocketService.myPlayerId,
    );
    _musicService = RoomMusicService();
    unawaited(_musicService.setVolume(_volume));
    // The audioplayers position stream goes quiet on some phones, so poll the
    // player once a second as well: the bar has to move everywhere.
    _positionPollTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(_pollMusicPosition()),
    );
    _positionSubscription = _musicService.positionStream.listen((position) {
      if (mounted && !_seeking) {
        setState(() => _position = position);
        _musicSheetTick.value++;
      }
    });
    _durationSubscription = _musicService.durationStream.listen((duration) {
      if (mounted && duration != null) {
        setState(() => _duration = duration);
        _musicSheetTick.value++;
      }
    });
    _playerStateSubscription = _musicService.stateStream.listen((state) {
      if (mounted) {
        setState(() => _isPlaying = state == PlayerState.playing);
        _musicSheetTick.value++;
      }
    });
    _listenToRoom();
    // The welcome banner goes away on its own after a few seconds; the X on
    // it (see `_buildSystemNotice`) hides it sooner.
    _welcomeNoticeTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _showWelcomeNotice = false);
    });
    if (widget.initialGameOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openGame('Tile Match');
      });
    }
    unawaited(_startVoice(SocketService.socket.id ?? SocketService.myPlayerId));
    unawaited(_loadSavedMusic());
    unawaited(_loadSharedLibrary());
  }

  late final VoiceWebRtcService _voiceWebRtc;
  Future<void> _startVoice(String localId) async {
    try {
      await _voiceWebRtc.start(
        _members
            .map((member) => member['id']?.toString() ?? '')
            .where((id) => id.isNotEmpty && id != localId)
            .toList(),
      );
    } catch (_) {
      if (!mounted) return;
      AppBanner.show(
        context,
        _isArabic
            ? 'اسمح للتطبيق باستخدام الميكروفون لتشغيل الصوت'
            : 'Allow microphone access to use voice chat',
        type: AppBannerType.info,
      );
    }
  }

  Future<void> _loadSavedMusic() async {
    final savedTracks = await _musicService.loadSavedTracks();
    if (mounted && savedTracks.isNotEmpty) {
      setState(
        () => _tracks = [...RoomMusicService.defaultTracks, ...savedTracks],
      );
      _musicSheetTick.value++;
    }
  }


  /// The shared library lives on the server, so every room reads the same list.
  Future<void> _loadSharedLibrary() async {
    try {
      final tracks = await _musicService.fetchSharedLibrary();
      if (mounted) {
        setState(() => _library = tracks);
        _musicSheetTick.value++;
      }
    } catch (_) {
      // A failed load leaves the last list on screen.
    }
  }

  String _absoluteMusicUrl(String raw) {
    if (raw.isEmpty) return raw;
    if (raw.startsWith('http')) return raw;
    final base = SocketService.serverUrl;
    return raw.startsWith('/') ? base + raw : base + '/' + raw;
  }

  String get _myName {
    for (final member in _members) {
      if (member['id']?.toString() == _localSocketId) {
        return (member['name'] ?? '').toString();
      }
    }
    return '';
  }

  RoomMusicTrack _trackFromLibrary(Map<String, dynamic> item) {
    return RoomMusicTrack(
      id: (item['id'] ?? '').toString(),
      name: (item['title'] ?? item['name'] ?? 'Music').toString(),
      artist: (item['addedByName'] ?? '').toString(),
      url: _absoluteMusicUrl((item['url'] ?? '').toString()),
      isAsset: false,
      art: (item['art'] ?? item['artRemote'] ?? '').toString(),
    );
  }

  void _playLibraryTrack(Map<String, dynamic> item) {
    if (!_canPlayMusic) return;
    unawaited(_playTrack(_trackFromLibrary(item)));
  }

  /// Anybody in the room may put a track in the queue once music is open; the
  /// server decides whether it waits for the host's check or plays at once.
  /// The host adding a song also turns music on (see
  /// `_ensureMusicEnabledForOwner`): without it the server refuses the add.
  void _queueAdd(Map<String, dynamic> item, {bool fromDevice = false}) {
    _ensureMusicEnabledForOwner();
    SocketService.voiceRoomAction(
      widget.roomCode,
      'musicQueueAdd',
      data: <String, dynamic>{
        'track': <String, dynamic>{
          'id': (item['id'] ?? '').toString(),
          'title': (item['title'] ?? item['name'] ?? 'Music').toString(),
          'name': (item['name'] ?? item['title'] ?? 'Music').toString(),
          'url': _absoluteMusicUrl((item['url'] ?? '').toString()),
          'art': (item['art'] ?? item['artRemote'] ?? '').toString(),
          'fromDevice': fromDevice,
        },
      },
    );
    _musicSheetTick.value++;
  }

  void _queueApprove(Map<String, dynamic> entry) {
    SocketService.voiceRoomAction(
      widget.roomCode,
      'musicQueueApprove',
      data: <String, dynamic>{'id': (entry['id'] ?? '').toString()},
    );
    _musicSheetTick.value++;
  }

  void _queueReject(Map<String, dynamic> entry) {
    SocketService.voiceRoomAction(
      widget.roomCode,
      'musicQueueReject',
      data: <String, dynamic>{'id': (entry['id'] ?? '').toString()},
    );
    _musicSheetTick.value++;
  }

  void _queueMove(int from, int to) {
    SocketService.voiceRoomAction(
      widget.roomCode,
      'musicQueueMove',
      data: <String, dynamic>{'from': from, 'to': to},
    );
    _musicSheetTick.value++;
  }

  void _queueRemove(int index) {
    SocketService.voiceRoomAction(
      widget.roomCode,
      'musicQueueRemove',
      data: <String, dynamic>{'index': index},
    );
    _musicSheetTick.value++;
  }

  void _onMusicQueue(dynamic rawData) {
    if (!mounted || rawData is! Map) return;
    final data = Map<String, dynamic>.from(rawData);
    final queue = data['queue'];
    if (queue is List) {
      setState(
        () => _queue = queue
            .whereType<Map>()
            .map(Map<String, dynamic>.from)
            .toList(),
      );
      _musicSheetTick.value++;
    }
  }

  void _onMusicPending(dynamic rawData) {
    if (!mounted || rawData is! Map) return;
    if (!_canManage) return;
    final data = Map<String, dynamic>.from(rawData);
    final entry = data['entry'];
    final title = entry is Map ? (entry['title'] ?? '').toString() : '';
    final by = data['by'] is Map
        ? ((data['by'] as Map)['name'] ?? '').toString()
        : '';
    AppBanner.show(
      context,
      _tr3(
        'أغنية مستنية موافقتك: ' + title + ' من ' + by,
        'أغنية مستنية موافقتك: ' + title + ' من ' + by,
        'Waiting for your check: ' + title + ' from ' + by,
      ),
      type: AppBannerType.info,
    );
    _musicSheetTick.value++;
  }

  void _onMusicRejected(dynamic rawData) {
    if (!mounted || rawData is! Map) return;
    final data = Map<String, dynamic>.from(rawData);
    AppBanner.show(
      context,
      data['message']?.toString() ??
          (_isArabic ? 'الأغنية اترفضت' : 'The track was rejected'),
      type: AppBannerType.error,
    );
  }

  /// The background search came back empty: the host decides whether this
  /// phone song joins the shared library for every room.
  void _onLibraryOffer(dynamic rawData) {
    if (!mounted || rawData is! Map) return;
    if (!_canManage) return;
    final data = Map<String, dynamic>.from(rawData);
    final title = (data['title'] ?? '').toString();
    final id = (data['id'] ?? data['entryId'] ?? '').toString();
    // Online (search) songs are not files the server can keep: never offer them.
    if ((data['url'] ?? '').toString().startsWith('https://api.audius.co')) {
      return;
    }
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_isArabic ? 'مش موجودة في المكتبة' : 'Not in the library'),
        content: Text(
          _isArabic
              ? 'الأغنية "' +
                  title +
                  '" مش موجودة على السيرفر. نضيفها للمكتبة عشان تبقى في كل الرومات؟'
              : '"' +
                  title +
                  '" is not on the server. Add it to the library for every room?',
        ),
        actions: [
          TextButton(
            onPressed: () {
              SocketService.voiceRoomAction(
                widget.roomCode,
                'musicLibraryAdopt',
                data: <String, dynamic>{'id': id, 'adopt': false},
              );
              Navigator.pop(dialogContext);
            },
            child: Text(_isArabic ? 'لا' : 'No'),
          ),
          FilledButton(
            onPressed: () {
              SocketService.voiceRoomAction(
                widget.roomCode,
                'musicLibraryAdopt',
                data: <String, dynamic>{'id': id, 'adopt': true},
              );
              Navigator.pop(dialogContext);
            },
            child: Text(_isArabic ? 'أضفها' : 'Add it'),
          ),
        ],
      ),
    );
  }

  void _onLibraryChanged(dynamic rawData) {
    if (!mounted) return;
    unawaited(_loadSharedLibrary());
  }

  void _onMusicVolume(dynamic rawData) {
    if (!mounted || rawData is! Map) return;
    final data = Map<String, dynamic>.from(rawData);
    final volume = (data['volume'] as num?)?.toDouble();
    if (volume != null) {
      final clamped = volume.clamp(0.0, 1.0);
      setState(() => _volume = clamped);
      unawaited(_musicService.setVolume(clamped));
    }
    _musicSheetTick.value++;
  }

  void _listenToRoom() {
    // Registered through the service so a re-created socket gets them back:
    // a reconnect used to leave this screen listening on a dead instance,
    // which is why the room went quiet and Start looked like a no-op.
    SocketService.onConnected(_attachRoomHandlers);
    _attachRoomHandlers(SocketService.socket);
  }

  void _attachRoomHandlers(socket_io.Socket s) {
    s.on('voiceRoomState', _applyRoomState);
    s.on('voiceRoomMemberJoined', _onMemberJoined);
    s.on('voiceRoomMemberLeft', _onMemberLeft);
    s.on('voiceRoomMessage', _onMessage);
    s.on('voiceRoomMusicChanged', _onMusicChanged);
    s.on('voiceRoomMusicRequest', _onMusicRequest);
    s.on('voiceRoomMusicDecision', _onMusicDecision);
    s.on('voiceRoomMusicQueue', _onMusicQueue);
    s.on('voiceRoomMusicPending', _onMusicPending);
    s.on('voiceRoomMusicRejected', _onMusicRejected);
    s.on('voiceRoomMusicLibraryOffer', _onLibraryOffer);
    s.on('voiceRoomLibraryChanged', _onLibraryChanged);
    s.on('voiceRoomMusicVolume', _onMusicVolume);
    s.on('voiceRoomGameStarted', _onGameStarted);
    s.on('voiceRoomGamePreparing', _onGamePreparing);
    s.on('voiceRoomRoomTypeChanged', _onRoomTypeChanged);
    s.on('voiceRoomError', _onRoomError);
    s.on('voiceRoomKicked', _onKicked);
    s.on('voiceRoomForceMuted', _onForceMuted);
  }

  void _onKicked(dynamic rawData) {
    if (!mounted) return;
    final data = rawData is Map ? rawData : const {};
    final code = data['roomCode']?.toString() ?? '';
    if (code.isNotEmpty && code != widget.roomCode) return;
    AppBanner.show(
      context,
      _isArabic
          ? 'المالك طردك من الغرفة'
          : 'The owner removed you from the room',
      type: AppBannerType.success,
    );
    // Back to the first page. Popping the room page also tells the server we
    // left, which is a harmless no-op since it already removed us.
    if (_isMinimized) setState(() => _isMinimized = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    });
  }

  void _onForceMuted(dynamic rawData) {
    if (!mounted) return;
    final data = rawData is Map
        ? Map<String, dynamic>.from(rawData)
        : <String, dynamic>{};
    final muted = data['isMuted'] == true;
    if (muted == _isMuted) return;
    setState(() => _isMuted = muted);
    unawaited(_voiceWebRtc.setMuted(muted));
    AppBanner.show(
      context,
      muted
          ? _tr3(
              'المالك كتم الميكروفون بتاعك',
              'المالك كتم المايك حقك',
              'The owner muted your microphone',
            )
          : _tr3(
              'المالك فك الكتم عنك',
              'المالك شال الكتم عنك',
              'The owner unmuted you',
            ),
      type: AppBannerType.success,
    );
  }

  void _applyRoomState(dynamic rawData) {
    if (!mounted || rawData is! Map) return;
    final data = Map<String, dynamic>.from(rawData);
    final members = data['members'];
    if (members is List) {
      final wasMusicEnabled = _musicEnabled;
      setState(() {
        _members = members
            .whereType<Map>()
            .map(Map<String, dynamic>.from)
            .toList();
        final localMember = _members.firstWhere(
          (member) => member['id']?.toString() == _localSocketId,
          orElse: () => <String, dynamic>{},
        );
        _isOwnerState = localMember['isHost'] == true;
        _isCoHostState = localMember['isCoHost'] == true;
        _coHostId = data['coHost']?.toString() ?? '';
        _musicEnabled = data['musicEnabled'] == true;
        final serverQueue = data['musicQueue'];
        if (serverQueue is List) {
          _queue = serverQueue
              .whereType<Map>()
              .map(Map<String, dynamic>.from)
              .toList();
        }
        final serverVolume = (data['musicVolume'] as num?)?.toDouble();
        if (serverVolume != null) _volume = serverVolume.clamp(0.0, 1.0);
        final serverSeats = data['seats'];
        if (serverSeats is List) _seats = List<dynamic>.from(serverSeats);
        final serverLocks = data['lockedSeats'];
        if (serverLocks is List) {
          _lockedSeats = List<dynamic>.from(serverLocks);
        }
      });
      // The Shared library sheet only rebuilds on `_musicSheetTick`: a room
      // state that flips music on/off must wake it, or the sheet keeps
      // showing the old lock text and toggle.
      if (_musicEnabled != wasMusicEnabled) _musicSheetTick.value++;
      final seats = (data['maxMembers'] as num?)?.toInt();
      if (seats != null && seats > 0) _roomMaxMembers = seats;
      final gameSeats = (data['gamePlayers'] as num?)?.toInt();
      if (gameSeats != null && gameSeats > 0) {
        _gamePlayers = gameSeats.clamp(2, 16);
      }
      _applyRoomMusic(data['music']);
    }
    final gameType = (data['gameType'] ?? '').toString();
    if (data['gameOpen'] == true && gameType == 'Tile Match') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openGame('Tile Match');
      });
    }
  }

  void _applyRoomMusic(dynamic rawMusic) {
    if (rawMusic is! Map) return;
    _onMusicChanged(rawMusic);
  }

  void _onMusicChanged(dynamic rawData) {
    if (!mounted || rawData is! Map) return;
    final data = Map<String, dynamic>.from(rawData);
    if (data['senderId']?.toString() == _localSocketId) return;
    final rawTrack = data['track'];
    if (rawTrack == null || rawTrack is! Map) {
      unawaited(_musicService.stop());
      setState(() {
        _currentTrack = null;
        _isPlaying = false;
      });
      _musicSheetTick.value++;
      return;
    }
    final track = RoomMusicTrack.fromJson(Map<String, dynamic>.from(rawTrack));
    final positionMs = int.tryParse(data['positionMs']?.toString() ?? '') ?? 0;
    final sentAtMs = int.tryParse(data['sentAt']?.toString() ?? '') ?? 0;
    final networkElapsedMs = data['isPlaying'] == true && sentAtMs > 0
        ? DateTime.now().millisecondsSinceEpoch - sentAtMs
        : 0;
    final syncedPositionMs = (positionMs + networkElapsedMs).clamp(0, 86400000);
    setState(() => _currentTrack = track);
    _musicSheetTick.value++;
    if (data['isPlaying'] == true) {
      unawaited(
        _musicService
            .play(
              track,
              position: Duration(milliseconds: syncedPositionMs),
            )
            .then((_) => _musicService.setVolume(_volume)),
      );
    } else {
      unawaited(_pauseAt(track, Duration(milliseconds: syncedPositionMs)));
    }
  }

  Future<void> _pauseAt(RoomMusicTrack track, Duration position) async {
    await _musicService.seek(position);
    await _musicService.pause();
  }

  String get _localSocketId =>
      SocketService.socket.id ?? SocketService.myPlayerId;

  void _onMemberJoined(dynamic rawData) {
    if (!mounted || rawData is! Map) return;
    final member = Map<String, dynamic>.from(rawData);
    final id = member['id']?.toString() ?? member['playerId']?.toString() ?? '';
    if (id.isEmpty || _members.any((item) => item['id']?.toString() == id)) {
      return;
    }
    setState(() => _members.add(member));
    unawaited(_voiceWebRtc.addMember(id));
  }

  void _onMemberLeft(dynamic rawData) {
    if (!mounted) return;
    final id = rawData is Map ? rawData['id']?.toString() : rawData?.toString();
    if (id == null) return;
    setState(
      () => _members.removeWhere((item) => item['id']?.toString() == id),
    );
    unawaited(_voiceWebRtc.removeMember(id));
  }

  void _onMessage(dynamic rawData) {
    if (!mounted || rawData is! Map) return;
    final data = Map<String, dynamic>.from(rawData);
    // The server relays every message back to the room, sender included; the
    // sender already added a local echo, so drop the relayed copy.
    if (data['senderId']?.toString() == _localSocketId) return;
    // A blocked player's messages stay out of the room chat.
    final senderUid = (data['senderUid'] ?? '').toString();
    if (FirebaseDatabaseService.isBlocked(senderUid)) return;
    final text = (data['message'] ?? '').toString();
    if (FirebaseDatabaseService.containsBannedWord(text)) return;
    if (text.startsWith('\u{1F381}GIFT|')) {
      final parts = text.split('|');
      if (parts.length >= 3) _showGiftAnimation(parts[2]);
    }
    setState(() => _messages.add(data));
  }

  void _onMusicRequest(dynamic rawData) {
    if (!mounted || !_isOwner || rawData is! Map) return;
    final data = Map<String, dynamic>.from(rawData);
    final requesterId = data['requesterId']?.toString() ?? '';
    final requesterName =
        data['requesterName']?.toString() ?? (_isArabic ? 'عضو' : 'Member');
    if (requesterId.isEmpty) return;

    showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_isArabic ? 'طلب إضافة موسيقى' : 'Music request'),
        content: Text(
          _isArabic
              ? '$requesterName يريد إضافة أغنية للغرفة. هل توافق؟'
              : '$requesterName wants to add a track. Allow it?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_isArabic ? 'رفض' : 'Reject'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_isArabic ? 'موافقة' : 'Allow'),
          ),
        ],
      ),
    ).then((approved) {
      if (!mounted || approved == null) return;
      SocketService.voiceRoomAction(
        widget.roomCode,
        'musicRequestDecision',
        data: {'requesterId': requesterId, 'approved': approved},
      );
    });
  }

  void _onMusicDecision(dynamic rawData) {
    if (!mounted || rawData is! Map) return;
    final data = Map<String, dynamic>.from(rawData);
    setState(() => _musicRequestPending = false);
    AppBanner.show(
      context,
      data['message']?.toString() ?? '',
      type: AppBannerType.info,
    );
    if (data['approved'] == true) {
      unawaited(_uploadTrack(fromApproval: true));
    }
  }

  void _onRoomError(dynamic message) {
    if (!mounted) return;
    final text = message?.toString() ?? '';
    // The server only knows members by their live socket id: after a
    // reconnect the owner can look "not in the room" to the server while
    // this screen still shows him as OWNER. Re-attach once instead of
    // leaving the red banner as the last word.
    if (!_rejoinAttempted && text.contains('لست داخل هذه الغرفة')) {
      _rejoinAttempted = true;
      SocketService.rejoinActiveVoiceRoom();
    }
    AppBanner.show(
      context,
      text.isEmpty
          ? (_isArabic ? 'حدث خطأ في الغرفة' : 'Room error')
          : text,
      type: AppBannerType.error,
    );
  }

  void _onGameStarted(dynamic rawData) {
    if (!mounted || rawData is! Map) return;
    final selectedGame = rawData['gameType']?.toString() ?? 'Quiz Game';
    _openMatch(selectedGame);
  }

  /// The host picked a game, so everyone in the room walks into the same
  /// gathering lobby. The match itself still waits for the host's Start.
  void _onGamePreparing(dynamic rawData) {
    if (!mounted || rawData is! Map) return;
    final maxPlayers = (rawData['maxPlayers'] as num?)?.toInt();
    if (maxPlayers != null && maxPlayers > 0) {
      setState(() => _gamePlayers = maxPlayers);
    }
    final game = rawData['gameType']?.toString() ?? 'Quiz Game';
    // The host can change the game while the lobby is already open. Members
    // must follow to the new game's lobby instead of staying on the old one.
    if (_gameOpen) {
      if (_openGameType == game) return;
      _replaceGameLobby(game);
      return;
    }
    _openGame(game);
  }

  /// Close the lobby of the previous game before opening the new one, so a
  /// member sees the game the host actually picked.
  void _replaceGameLobby(String selectedGame) {
    final nav = Navigator.of(context);
    _gameOpen = false;
    _openGameType = null;
    if (nav.canPop()) nav.pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _openGame(selectedGame);
    });
  }

  void _onRoomTypeChanged(dynamic rawData) {
    if (!mounted || rawData is! Map) return;
    setState(() => _roomType = rawData['roomType']?.toString() ?? _roomType);
  }

  void _toggleMinimized() {
    setState(() => _isMinimized = !_isMinimized);
  }

  /// المالك يفعّل أو يقفل الموسيقى؛ محدش يقدر يشغّل
  /// أغاني قبل كده، ولا حتى المساعد. The switch lives in the Shared library
  /// sheet, not in the ••• menu. The flip is optimistic so the sheet updates
  /// at once; the server's room state confirms it right after.
  void _toggleMusicEnabled() {
    if (!_isOwner) return;
    final enabled = !_musicEnabled;
    setState(() => _musicEnabled = enabled);
    _musicSheetTick.value++;
    SocketService.voiceRoomAction(
      widget.roomCode,
      'setMusicEnabled',
      data: <String, dynamic>{'enabled': enabled},
    );
  }

  /// The host adding a song turns music on: the server refuses every queue
  /// add while music is off, even the host's own, so an owner-only "add"
  /// without this would upload the file and then fail the queue add.
  void _ensureMusicEnabledForOwner() {
    if (_musicEnabled || !_isOwner) return;
    _toggleMusicEnabled();
  }

  void _removeCoHost() {
    if (!_isOwner) return;
    SocketService.voiceRoomAction(widget.roomCode, 'removeCoHost');
  }

  /// Name one seated member co-host. Only the host names or drops the
  /// co-host; the picker that used to do this from the ••• menu is gone —
  /// tapping the person in their seat opens the small sheet that calls this.
  void _setCoHost(String memberId) {
    if (!_isOwner || memberId.isEmpty) return;
    SocketService.voiceRoomAction(
      widget.roomCode,
      'setCoHost',
      data: <String, dynamic>{'memberId': memberId},
    );
  }

  void _transferHost(Map<String, dynamic> member) {
    if (!_canManage) return;
    final memberId = member['id']?.toString() ?? '';
    if (memberId.isEmpty || member['isHost'] == true) return;
    // المساعد يدي الملكية لأي حد تاني، لكن مينفعش ياخدها لنفسه.
    if (!_isOwner && memberId == _localSocketId) return;
    SocketService.voiceRoomAction(
      widget.roomCode,
      'transferHost',
      data: {'memberId': memberId},
    );
  }

  /// The owner's menu for a member: mute, make/remove co-host, hand over
  /// the room, or kick. Before this, tapping a member silently transferred
  /// ownership.
  void _showMemberOptions(Map<String, dynamic> member) {
    if (!_canManage) return;
    final memberId = member['id']?.toString() ?? '';
    if (memberId.isEmpty || member['isHost'] == true) return;
    final name = member['name']?.toString() ?? (_isArabic ? 'عضو' : 'Member');
    final isMuted = member['isMuted'] == true;
    final isCoHost = member['isCoHost'] == true;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: widget.isDarkMode
          ? VoicePalette.panel
          : KivooTheme.inkOnDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: _textColor,
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                ),
              ),
            ),
            ListTile(
              leading: Icon(
                isMuted ? Icons.mic_rounded : Icons.mic_off_rounded,
                color: KivooTheme.cyanBright,
              ),
              title: Text(
                isMuted
                    ? (_isArabic ? 'فك الكتم عنه' : 'Unmute')
                    : (_isArabic ? 'كتم' : 'Mute'),
                style: TextStyle(
                  color: _textColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                SocketService.voiceRoomAction(
                  widget.roomCode,
                  'setMemberMuted',
                  data: {'memberId': memberId, 'isMuted': !isMuted},
                );
              },
            ),
            // Co-host lives here now, on the person, not in the ••• menu.
            if (_isOwner)
              ListTile(
                leading: Icon(
                  isCoHost
                      ? Icons.group_remove_rounded
                      : Icons.group_add_rounded,
                  color: KivooTheme.gold,
                ),
                title: Text(
                  isCoHost
                      ? (_isArabic ? 'إزالة المساعد' : 'Remove co-host')
                      : (_isArabic ? 'خليه مساعد' : 'Make co-host'),
                  style: TextStyle(
                    color: _textColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  isCoHost
                      ? _tr3(
                          'هيرجع عضو عادي',
                          'بيرجع عضو عادي',
                          'They go back to being a regular member',
                        )
                      : _tr3(
                          'هيبقى معاه صلاحيات المالك ما عدا طرد المالك',
                          'بيكون معه صلاحيات المالك ما عدا طرد المالك',
                          'They get the owner powers, except kicking the owner',
                        ),
                  style: TextStyle(color: _mutedColor, fontSize: 12),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  if (isCoHost) {
                    _removeCoHost();
                  } else {
                    _setCoHost(memberId);
                  }
                },
              ),
            if (_isOwner || memberId != _localSocketId)
            ListTile(
              leading: const Icon(
                Icons.workspace_premium_rounded,
                color: KivooTheme.gold,
              ),
              title: Text(
                _tr3('إدّيه الهوست', 'خلّيه الهوست', 'Make host'),
                style: TextStyle(
                  color: _textColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                _tr3(
                  'هيبقى هو مالك الغرفة',
                  'بيكون هو مالك الغرفة',
                  'They become the room owner',
                ),
                style: TextStyle(color: _mutedColor, fontSize: 12),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                _transferHost(member);
              },
            ),
            ListTile(
              leading: const Icon(
                Icons.logout_rounded,
                color: KivooTheme.errorAccent,
              ),
              title: Text(
                _isArabic ? 'طرد من الغرفة' : 'Kick from the room',
                style: const TextStyle(
                  color: KivooTheme.errorAccent,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                SocketService.voiceRoomAction(
                  widget.roomCode,
                  'kickMember',
                  data: {'memberId': memberId},
                );
              },
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  bool _matchOpen = false;

  /// Every game started inside a voice room opens the gathering lobby first,
  /// the same one the games list uses. Only the host can start from it.
  void _openGame(String selectedGame) {
    if (_gameOpen) return;
    _gameOpen = true;
    _openGameType = selectedGame;
    if (_canManage) {
      SocketService.voiceRoomAction(
        widget.roomCode,
        'prepareGame',
        data: <String, dynamic>{
          'gameType': selectedGame,
          'maxPlayers': _gamePlayers,
        },
      );
    }
    final route = MaterialPageRoute(
      builder: (_) => GameLobbyScreen(
        roomCode: widget.roomCode,
        roomName: widget.roomName,
        game: selectedGame,
        isHost: _canManage,
        playerName: widget.playerName,
        initialPlayers: _members
            .map(
              (m) => <String, dynamic>{
                'name': (m['name'] ?? m['username'] ?? 'Player').toString(),
                'isHost': m['isHost'] == true,
                'isReady': true,
                'id': m['id']?.toString() ?? '',
              },
            )
            .toList(),
        initialMaxPlayers: _gamePlayers,
        currentLanguage: widget.currentLanguage,
        isDarkMode: widget.isDarkMode,
        onStartRequested: (options) =>
            _launchRoomGame(selectedGame, options),
      ),
    );
    Navigator.of(context).push(route).whenComplete(() {
      if (mounted && _openGameType == selectedGame) {
        _gameOpen = false;
        _openGameType = null;
      }
    });
  }

  /// The lobby's Start button asks the room to launch the match; the server
  /// then tells every member, and each one opens the game itself. The
  /// [gameOptions] are the lobby's host settings (Ghamza: killerCount and
  /// roundMinutes); the server stores them on the room before it deals.
  void _launchRoomGame(
    String game, [
    Map<String, dynamic> gameOptions = const <String, dynamic>{},
  ]) {
    final sent = SocketService.voiceRoomAction(
      widget.roomCode,
      'launchGame',
      data: <String, dynamic>{
        'gameType': game,
        'maxPlayers': _gamePlayers,
        'gameOptions': gameOptions,
      },
    );
    if (!sent && mounted) {
      AppBanner.show(
        context,
        _isArabic
            ? 'الاتصال بالسيرفر اتقطع. جرّب تاني.'
            : 'The server connection dropped. Try again.',
        type: AppBannerType.error,
      );
    }
  }

  // ---- ملف القضية (Case File) ----
  //
  // The case game keeps its own temporary room document in Firestore, so the
  // voice room only watches that document: the host opening a case pulls every
  // member in, and the host closing it drops them back into the room.
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _caseFileSub;
  bool _caseFileOpen = false;

  void _watchCaseFileRoom() {
    unawaited(_caseFileSub?.cancel());
    _caseFileSub = FirebaseFirestore.instance
        .collection('case_file_rooms')
        .doc(widget.roomCode)
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      if (snap.exists) {
        if (_caseFileOpen || _isOwner) return;
        _caseFileOpen = true;
        Navigator.of(context)
            .push(MaterialPageRoute(
              builder: (_) => CaseFileScreen(
                roomCode: widget.roomCode,
                isHost: false,
                currentLanguage: widget.currentLanguage,
                isDarkMode: widget.isDarkMode,
                playerName: widget.playerName,
                ownVoice: false,
                initialMuted: _isMuted,
                initialSpeakerOn: _isSpeakerOn,
                onMicPressed: _toggleMute,
                onSpeakerPressed: _toggleSpeaker,
              ),
            ))
            .whenComplete(() => _caseFileOpen = false);
        return;
      }
      if (_caseFileOpen) {
        _caseFileOpen = false;
        final nav = Navigator.of(context);
        if (nav.canPop()) nav.pop();
      }
    }, onError: (Object _) {});
  }

  void _openCaseFile() {
    if (_caseFileOpen) return;
    _caseFileOpen = true;
    Navigator.of(context)
        .push(MaterialPageRoute(
          builder: (_) => CaseFileScreen(
            roomCode: widget.roomCode,
            isHost: _isOwner,
            currentLanguage: widget.currentLanguage,
            isDarkMode: widget.isDarkMode,
            playerName: widget.playerName,
            ownVoice: false,
            initialMuted: _isMuted,
            initialSpeakerOn: _isSpeakerOn,
            onMicPressed: _toggleMute,
            onSpeakerPressed: _toggleSpeaker,
          ),
        ))
        .whenComplete(() => _caseFileOpen = false);
  }

  void _openMatch(String selectedGame) {
    if (_matchOpen) return;
    _matchOpen = true;

    final route = selectedGame == 'UNO'
        ? MaterialPageRoute(
            builder: (_) => UnoGameScreen(
              roomCode: widget.roomCode,
              initialPlayers: _members,
              currentLanguage: widget.currentLanguage,
              isDarkMode: widget.isDarkMode,
              isHost: _isOwner,
            ),
          )
        : selectedGame == 'Ghamza'
        ? MaterialPageRoute(
            builder: (_) => GhamzaOnlineGameScreen(
              roomCode: widget.roomCode,
              initialPlayers: _members,
              currentLanguage: widget.currentLanguage,
              isDarkMode: widget.isDarkMode,
              isHost: _isOwner,
              initialMaxPlayers: _gamePlayers.clamp(4, 16),
            ),
          )
        : selectedGame == 'Tile Match'
        ? MaterialPageRoute(
            builder: (_) => TileMatchLobbyScreen(
              roomCode: widget.roomCode,
              roomName: widget.roomName,
              game: 'Tile Match',
              playerName: widget.playerName,
              isHost: _isOwner,
              currentLanguage: widget.currentLanguage,
              isDarkMode: widget.isDarkMode,
              initialPlayers: _members,
              initialHostId: _hostMemberId,
              initialMaxPlayers: _gamePlayers,
            ),
          )
        : selectedGame == 'Quiz Game'
        ? MaterialPageRoute(
            builder: (_) => GameScreen(
              roomCode: widget.roomCode,
              gameType: selectedGame,
              currentLanguage: widget.currentLanguage,
            ),
          )
        : selectedGame == 'Chess'
        ? MaterialPageRoute(
            builder: (_) => ChessGameScreen(
              roomCode: widget.roomCode,
              currentLanguage: widget.currentLanguage,
              isDarkMode: widget.isDarkMode,
            ),
          )
        : MaterialPageRoute(
            builder: (_) => GamePlaceholderScreen(
              roomCode: widget.roomCode,
              gameType: selectedGame,
              currentLanguage: widget.currentLanguage,
              isDarkMode: widget.isDarkMode,
            ),
          );
    Navigator.of(context).push(route).whenComplete(() {
      if (mounted) _matchOpen = false;
    });
  }

  /// The leader is whoever the room marks as host right now: leadership moves
  /// with the room, and the game follows it.
  String get _hostMemberId {
    for (final member in _members) {
      if (member['isHost'] == true) return member['id']?.toString() ?? '';
    }
    return '';
  }

  Future<void> _chooseRoomGame() async {
    if (!_isOwner) return;
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: widget.isDarkMode
          ? VoicePalette.panel
          : KivooTheme.inkOnDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => RoomGamePickerBody(
        isArabic: _isArabic,
        isDarkMode: widget.isDarkMode,
        initialGame: _roomType == 'الألعاب' ? 'Tile Match' : 'Quiz Game',
        initialPlayers: _gamePlayers.clamp(2, _roomMaxMembers.clamp(2, 16)),
        memberCount: _members.length,
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      _gamePlayers = (result['maxPlayers'] as num?)?.toInt() ?? _gamePlayers;
    });
    final chosenGame = result['gameType']?.toString() ?? 'Quiz Game';
    if (chosenGame == 'Case File') {
      // ملف القضية runs on its own Firestore room, not through the
      // socket lobby: the host opens it here and members follow the doc.
      _openCaseFile();
      return;
    }
    _openGame(chosenGame);
  }

  void _toggleMute() {
    setState(() => _isMuted = !_isMuted);
    SocketService.voiceRoomAction(
      widget.roomCode,
      'toggleMic',
      data: {'isMuted': _isMuted},
    );
    unawaited(_voiceWebRtc.setMuted(_isMuted));
  }

  void _sendMessage() {
    final message = _messageController.text.trim();
    if (message.isEmpty) return;
    // The same word filter as usernames: a blocked word never leaves the app.
    if (FirebaseDatabaseService.containsBannedWord(message)) {
      AppBanner.show(
        context,
        _tr3(
          'الرسالة فيها كلمة ممنوعة، اكتبها بطريقة تانية',
          'الرسالة فيها كلمة ممنوعة، اكتبها بطريقة ثانية',
          'That message has a blocked word, please rephrase it',
        ),
        type: AppBannerType.error,
      );
      return;
    }
    SocketService.voiceRoomAction(
      widget.roomCode,
      'sendMessage',
      data: {'message': message, 'senderName': widget.playerName},
    );
    setState(() {
      _messages.add({
        'senderName': widget.playerName,
        'message': message,
        'isMine': true,
      });
      _messageController.clear();
    });
  }


  // ------------------------------------------------------------ music sheet

  /// A colour that belongs to the track, so the sheet has a face of its own.
  Color _musicAccent(String seed) {
    const palette = <Color>[
      Color(0xFF5B4BFF),
      Color(0xFF00C2A8),
      Color(0xFFB23BFF),
      Color(0xFFFF7A45),
      Color(0xFF2D8CFF),
      Color(0xFFE0457B),
    ];
    if (seed.isEmpty) return palette.first;
    var sum = 0;
    for (final unit in seed.codeUnits) {
      sum = (sum + unit) % 100000;
    }
    return palette[sum % palette.length];
  }

  String _musicClock(Duration value) {
    final total = value.inSeconds;
    final minutes = (total ~/ 60).toString().padLeft(2, '0');
    final seconds = (total % 60).toString().padLeft(2, '0');
    return minutes + ':' + seconds;
  }

  /// The song's own cover when the server has one, and the coloured letter
  /// tile when it does not. Every place a song is drawn goes through here, so
  /// the artwork travels with the track instead of being redrawn per screen.
  Widget _musicArtwork(
    String title,
    double size, {
    bool glow = false,
    String artUrl = '',
  }) {
    final tile = _musicArtTile(title, size, glow: glow);
    final url = _absoluteMusicUrl(artUrl.trim());
    if (url.isEmpty) return tile;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.24),
        boxShadow: glow
            ? [
                BoxShadow(
                  color: _musicAccent(title).withValues(alpha: 0.45),
                  blurRadius: 28,
                  spreadRadius: -4,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      // KIVOO_SPEED (K9): decode at ~2x the display size instead of full
      // resolution — covers are shown at [size] px, and the 2x headroom
      // keeps them sharp on dense screens.
      child: Image.network(
        url,
        fit: BoxFit.cover,
        cacheWidth: (size * 2).toInt(),
        cacheHeight: (size * 2).toInt(),
        errorBuilder: (_, __, ___) => tile,
      ),
    );
  }

  Widget _musicArtTile(String title, double size, {bool glow = false}) {
    final accent = _musicAccent(title);
    final initial = title.trim().isEmpty ? '♪' : title.trim().substring(0, 1).toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: 0.95),
            Color.lerp(accent, KivooTheme.inkOnDark, 0.55) ?? accent,
          ],
        ),
        boxShadow: glow
            ? [
                BoxShadow(
                  color: accent.withValues(alpha: 0.45),
                  blurRadius: 28,
                  spreadRadius: -4,
                  offset: const Offset(0, 10),
                ),
              ]
            : null,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            right: -size * 0.18,
            bottom: -size * 0.22,
            child: Icon(
              Icons.graphic_eq_rounded,
              size: size * 0.9,
              color: Colors.white.withValues(alpha: 0.12),
            ),
          ),
          Text(
            initial,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.92),
              fontSize: size * 0.38,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _musicWaveform(Color accent, {double height = 26}) {
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: List<Widget>.generate(34, (i) {
          final wave = (sin(i * 0.62) + 1) / 2;
          final tall = 0.25 + wave * 0.75;
          return Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1.2),
              child: Container(
                height: height * tall,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  color: accent.withValues(alpha: i.isEven ? 0.85 : 0.45),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _musicRoundAction({
    required IconData icon,
    required Color color,
    VoidCallback? onTap,
    double size = 40,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Material(
        color: color.withValues(alpha: onTap == null ? 0.08 : 0.16),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(
              icon,
              size: size * 0.5,
              color: color.withValues(alpha: onTap == null ? 0.35 : 1),
            ),
          ),
        ),
      ),
    );
  }

  Widget _musicSectionTitle(String label, {String? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 10),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(
              color: _textColor,
              fontSize: 13,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
            ),
          ),
          const Spacer(),
          if (trailing != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: KivooTheme.cyanBright.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                trailing,
                style: const TextStyle(
                  color: KivooTheme.cyanBright,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _musicSurface({required Widget child, double radius = 20}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: widget.isDarkMode ? 0.06 : 0.55),
            Colors.white.withValues(alpha: widget.isDarkMode ? 0.02 : 0.3),
          ],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: child,
    );
  }

  Widget _musicNowPlayingBlock(RoomMusicTrack track) {
    final accent = _musicAccent(track.name);
    final maxMs = _duration.inMilliseconds > 0 ? _duration.inMilliseconds : 1;
    final done = _position.inMilliseconds.clamp(0, maxMs);
    final left = Duration(milliseconds: (maxMs - done).clamp(0, maxMs));
    return _musicSurface(
      radius: 26,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          children: [
            Row(
              children: [
                _musicArtwork(track.name, 74, glow: true, artUrl: track.art),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _textColor,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        track.artist.isEmpty
                            ? (_isArabic ? 'من المكتبة المشتركة' : 'From the shared library')
                            : track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: _mutedColor, fontSize: 12),
                      ),
                      const SizedBox(height: 10),
                      _musicWaveform(accent, height: 24),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final ratio = maxMs == 0 ? 0.0 : (done / maxMs).clamp(0.0, 1.0);
                return Column(
                  children: [
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 5,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 7,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 14,
                        ),
                      ),
                      child: Slider(
                        value: done.toDouble(),
                        max: maxMs.toDouble(),
                        activeColor: accent,
                        inactiveColor: Colors.white.withValues(alpha: 0.12),
                        onChanged: !_canPlayMusic || maxMs <= 1
                            ? null
                            : (value) {
                                _seeking = true;
                                setState(
                                  () => _position = Duration(
                                    milliseconds: value.round(),
                                  ),
                                );
                                _musicSheetTick.value++;
                              },
                        onChangeEnd: !_canPlayMusic || maxMs <= 1
                            ? null
                            : (value) {
                                _seeking = false;
                                final position = Duration(
                                  milliseconds: value.round(),
                                );
                                unawaited(_musicService.seek(position));
                                _broadcastMusic(
                                  isPlaying: _isPlaying,
                                  position: position,
                                );
                              },
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text(
                          _musicClock(Duration(milliseconds: done)),
                          style: TextStyle(color: _mutedColor, fontSize: 11),
                        ),
                        const Spacer(),
                        Text(
                          '-' + _musicClock(left),
                          style: TextStyle(color: _mutedColor, fontSize: 11),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
            if (_canPlayMusic) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _musicRoundAction(
                    icon: Icons.skip_previous_rounded,
                    color: _textColor,
                    size: 44,
                    onTap: () => _stepQueue(-1),
                  ),
                  const SizedBox(width: 6),
                  Material(
                    color: accent,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _toggleMusicPlayback,
                      child: SizedBox(
                        width: 58,
                        height: 58,
                        child: Icon(
                          _isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 32,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _musicRoundAction(
                    icon: Icons.skip_next_rounded,
                    color: _textColor,
                    size: 44,
                    onTap: () => _stepQueue(1),
                  ),
                  const SizedBox(width: 10),
                  _musicRoundAction(
                    icon: Icons.stop_rounded,
                    color: _mutedColor,
                    size: 40,
                    onTap: _stopMusic,
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _musicQueueCard(int index, Map<String, dynamic> entry) {
    final pending = entry['pending'] == true;
    final by = (entry['addedByName'] ?? '').toString();
    final accent = _musicAccent((entry['title'] ?? '').toString());
    return _musicSurface(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                _musicArtwork(
                  (entry['title'] ?? entry['name'] ?? 'Music').toString(),
                  38,
                  artUrl: (entry['art'] ?? '').toString(),
                ),
                Positioned(
                  left: -5,
                  top: -5,
                  child: Container(
                    width: 18,
                    height: 18,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: pending ? KivooTheme.gold : accent,
                      border: Border.all(
                        color: VoicePalette.panel,
                        width: 1.5,
                      ),
                    ),
                    child: Text(
                      (index + 1).toString(),
                      style: TextStyle(
                        color: pending ? KivooTheme.inkOnDark : Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (entry['title'] ?? entry['name'] ?? 'Music').toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _textColor,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    pending
                        ? _tr3(
                            'مستنية موافقة • ' + by,
                            'مستنية موافقة • ' + by,
                            'Waiting for approval • ' + by,
                          )
                        : (by.isEmpty ? '' : _tr3('من ' + by, 'من ' + by, 'by ' + by)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: pending ? KivooTheme.gold : _mutedColor,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            if (_canPlayMusic)
              if (pending) ...[
                _musicRoundAction(
                  icon: Icons.check_rounded,
                  color: const Color(0xFF3DDC84),
                  size: 38,
                  onTap: () => _queueApprove(entry),
                ),
                _musicRoundAction(
                  icon: Icons.close_rounded,
                  color: const Color(0xFFFF6B6B),
                  size: 38,
                  onTap: () => _queueReject(entry),
                ),
              ] else ...[
                _musicRoundAction(
                  icon: Icons.keyboard_arrow_up_rounded,
                  color: _mutedColor,
                  size: 34,
                  onTap: index == 0 ? null : () => _queueMove(index, index - 1),
                ),
                _musicRoundAction(
                  icon: Icons.keyboard_arrow_down_rounded,
                  color: _mutedColor,
                  size: 34,
                  onTap: index == _queue.length - 1
                      ? null
                      : () => _queueMove(index, index + 1),
                ),
                _musicRoundAction(
                  icon: Icons.delete_outline_rounded,
                  color: const Color(0xFFFF6B6B),
                  size: 34,
                  onTap: () => _queueRemove(index),
                ),
              ],
          ],
        ),
      ),
    );
  }

  Widget _musicLibraryCard(Map<String, dynamic> item) {
    final title = (item['title'] ?? item['name'] ?? 'Music').toString();
    final by = (item['addedByName'] ?? '').toString();
    return _musicSurface(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
        child: Row(
          children: [
            _musicArtwork(
              title,
              46,
              artUrl: (item['art'] ?? item['artRemote'] ?? '').toString(),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _textColor,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    by.isEmpty
                        ? ''
                        : _tr3(
                            'تم الرفع بواسطة: ' + by,
                            'تم الرفع بواسطة: ' + by,
                            'uploaded by ' + by,
                          ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: _mutedColor, fontSize: 11),
                  ),
                ],
              ),
            ),
            if (_canPlayMusic)
              _musicRoundAction(
                icon: Icons.play_arrow_rounded,
                color: KivooTheme.cyanBright,
                onTap: () => _playLibraryTrack(item),
              ),
            _musicRoundAction(
              icon: Icons.playlist_add_rounded,
              color: _textColor,
              onTap: _canAddMusic ? () => _queueAdd(item) : null,
            ),
          ],
        ),
      ),
    );
  }

  /// Next / previous inside the room queue, for the host and the co-host.
  void _stepQueue(int delta) {
    if (!_canPlayMusic || _queue.isEmpty) return;
    final currentId = _currentTrack?.id ?? '';
    var index = _queue.indexWhere((e) => (e['id'] ?? '').toString() == currentId);
    if (index < 0) index = delta > 0 ? -1 : _queue.length;
    final next = (index + delta).clamp(0, _queue.length - 1);
    final entry = _queue[next];
    if (entry['pending'] == true) return;
    unawaited(_playTrack(_trackFromLibrary(entry)));
  }

  Future<void> _showMusicSheet() async {
    unawaited(_loadSharedLibrary());
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => ValueListenableBuilder<int>(
        valueListenable: _musicSheetTick,
        builder: (context, _, child) {
          final track = _currentTrack;
          final accent = _musicAccent(track?.name ?? '');
          return Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.9,
            ),
            decoration: BoxDecoration(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
              color: VoicePalette.panel,
            ),
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
              child: Stack(
                children: [
                  Positioned(
                    top: -90,
                    left: -60,
                    right: -60,
                    child: ImageFiltered(
                      imageFilter: ImageFilter.blur(sigmaX: 70, sigmaY: 70),
                      child: Container(
                        height: 260,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              accent.withValues(alpha: 0.9),
                              KivooTheme.indigoSoft.withValues(alpha: 0.7),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 10, bottom: 6),
                        child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _isArabic
                                              ? 'المكتبة المشتركة'
                                              : 'Shared library',
                                          style: TextStyle(
                                            color: _textColor,
                                            fontSize: 20,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          _musicEnabled
                                              ? _tr3(
                                                  'أي حد يضيف • الترتيب والصوت للمالك والمساعد',
                                                  'أي حد يضيف • الترتيب والصوت للمالك والمساعد',
                                                  'Anyone can add • order and volume stay with the host',
                                                )
                                              : _isOwner
                                              ? _tr3(
                                                  'الموسيقى مقفولة — بس إنت كمالك تقدر تضيف، وفعّلها من تحت عشان الكل يضيف',
                                                  'الموسيقى مقفلة — بس أنت كمالك تقدر تضيف، وفعّلها من تحت عشان الكل يضيف',
                                                  'Music is off — as the host you can still add; switch it on below so everyone can add',
                                                )
                                              : (_isArabic
                                                    ? 'الموسيقى مقفلة من المضيف'
                                                    : 'Music is locked by the host'),
                                          style: TextStyle(
                                            color: _mutedColor,
                                            fontSize: 11.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  _musicRoundAction(
                                    icon: Icons.close_rounded,
                                    color: _textColor,
                                    onTap: () => Navigator.pop(sheetContext),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              if (track != null)
                                _musicNowPlayingBlock(track)
                              else
                                _musicSurface(
                                  radius: 24,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 20,
                                    ),
                                    child: Row(
                                      children: [
                                        _musicArtwork(
                                          _currentTrack?.name ?? '',
                                          56,
                                          artUrl: _currentTrack?.art ?? '',
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Text(
                                            _isArabic
                                                ? 'مفيش حاجة شغالة — اختار من المكتبة أو من الترتيب'
                                                : 'Nothing playing - pick from the library or the queue',
                                            style: TextStyle(
                                              color: _mutedColor,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              if (_canPlayMusic)
                                Padding(
                                  padding: const EdgeInsets.only(top: 12),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.volume_down_rounded,
                                        size: 20,
                                        color: _mutedColor,
                                      ),
                                      Expanded(
                                        child: SliderTheme(
                                          data: SliderTheme.of(context).copyWith(
                                            trackHeight: 3,
                                            thumbShape:
                                                const RoundSliderThumbShape(
                                              enabledThumbRadius: 7,
                                            ),
                                            overlayShape:
                                                const RoundSliderOverlayShape(
                                              overlayRadius: 14,
                                            ),
                                          ),
                                          child: Slider(
                                            value: _volume.clamp(0.0, 1.0),
                                            activeColor: accent,
                                            inactiveColor:
                                                Colors.white.withValues(alpha: 0.12),
                                            onChanged: (value) {
                                              setState(() => _volume = value);
                                              _musicSheetTick.value++;
                                              unawaited(
                                                _musicService.setVolume(value),
                                              );
                                            },
                                            onChangeEnd: (value) {
                                              SocketService.voiceRoomAction(
                                                widget.roomCode,
                                                'musicVolume',
                                                data: <String, dynamic>{
                                                  'volume': value,
                                                },
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                      Icon(
                                        Icons.volume_up_rounded,
                                        size: 20,
                                        color: _mutedColor,
                                      ),
                                    ],
                                  ),
                                ),
                              if (_queue.isNotEmpty) ...[
                                _musicSectionTitle(
                                  _isArabic ? 'الترتيب' : 'Up next',
                                  trailing: _queue.length.toString(),
                                ),
                                ...List<Widget>.generate(
                                  _queue.length,
                                  (index) => GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: !_canPlayMusic ||
                                            _queue[index]['pending'] == true
                                        ? null
                                        : () => unawaited(
                                            _playTrack(
                                              _trackFromLibrary(_queue[index]),
                                            ),
                                          ),
                                    child: _musicQueueCard(index, _queue[index]),
                                  ),
                                ),
                              ],
                              _musicSectionTitle(
                                _isArabic ? 'المكتبة' : 'Library',
                                trailing: _library.isEmpty
                                    ? null
                                    : _library.length.toString(),
                              ),
                              if (_library.isEmpty)
                                _musicSurface(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 18,
                                    ),
                                    child: Text(
                                      _isArabic
                                          ? 'المكتبة فاضية — ابدأ برفع أول أغنية'
                                          : 'The library is empty - add the first song',
                                      style: TextStyle(
                                        color: _mutedColor,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                )
                              else
                                ..._library.map(_musicLibraryCard),
                              const SizedBox(height: 8),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  onPressed: !_canAddMusic
                                      ? null
                                      : () => _openMusicSearch(accent),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: accent.withValues(alpha: 0.9),
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 15,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                  ),
                                  icon: const Icon(Icons.search_rounded),
                                  label: Text(
                                    _isArabic ? 'ابحث عن أغنية' : 'Search a song',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed: !_canAddMusic || _isUploadingTrack
                                      ? null
                                      : () => _uploadTrack(),
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 15,
                                    ),
                                    side: BorderSide(
                                      color: accent.withValues(alpha: 0.55),
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(18),
                                    ),
                                  ),
                                  icon: _isUploadingTrack
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.add_rounded),
                                  label: Text(
                                    !_canAddMusic
                                        ? (_isArabic
                                              ? 'الموسيقى مقفلة من المضيف'
                                              : 'Music is locked by the host')
                                        : (_isArabic
                                              ? 'إضافة أغنية من الجهاز'
                                              : 'Add from device'),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              // The music on/off switch lives here, for the
                              // host only — never in the ••• menu.
                              if (_isOwner)
                                Padding(
                                  padding: const EdgeInsets.only(top: 12),
                                  child: _musicSurface(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 6,
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.music_note_rounded,
                                            color: _musicEnabled
                                                ? accent
                                                : _mutedColor,
                                            size: 22,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  _isArabic
                                                      ? 'الموسيقى'
                                                      : 'Music',
                                                  style: TextStyle(
                                                    color: _textColor,
                                                    fontWeight:
                                                        FontWeight.w700,
                                                    fontSize: 14,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  _musicEnabled
                                                      ? (_isArabic
                                                            ? 'شغالة — أي حد يقدر يضيف'
                                                            : 'On — anyone can add')
                                                      : (_isArabic
                                                            ? 'مقفولة — بس إنت تقدر تضيف'
                                                            : 'Off — only you can add'),
                                                  style: TextStyle(
                                                    color: _mutedColor,
                                                    fontSize: 11.5,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Switch(
                                            value: _musicEnabled,
                                            activeThumbColor: accent,
                                            onChanged: (_) =>
                                                _toggleMusicEnabled(),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openMusicSearch(Color accent) {
    showMusicSearchSheet(
      context,
      accent: accent,
      panel: VoicePalette.panel,
      textColor: _textColor,
      mutedColor: _mutedColor,
      isArabic: _isArabic,
      onPick: (result) {
        final item = <String, dynamic>{
          'id': 'audius:' + result.id,
          'title': result.title,
          'name': result.title,
          'url': result.streamUrl,
          'art': result.artUrl,
        };
        _queueAdd(item);
        // Nothing is playing: the host's pick starts straight away, so a
        // searched song (which is not in the library list) is never stuck.
        if (_canManage && _currentTrack == null) {
          unawaited(_playTrack(_trackFromLibrary(item)));
        }
      },
    );
  }

  Future<void> _uploadTrack({bool fromApproval = false}) async {
    if (!_canAddMusic && !fromApproval) {
      if (_musicRequestPending) return;
      setState(() => _musicRequestPending = true);
      SocketService.voiceRoomAction(widget.roomCode, 'requestMusicUpload');
      AppBanner.show(
        context,
        _isArabic
            ? 'تم إرسال طلبك للمضيف'
            : 'Your request was sent to the host',
        type: AppBannerType.success,
      );
      return;
    }
    setState(() => _isUploadingTrack = true);
    try {
      final track = await _musicService.pickAndUploadTrack();
      if (track != null && mounted) {
        _queueAdd(
          <String, dynamic>{
            'id': track.id,
            'title': track.name,
            'name': track.name,
            'url': track.url,
          },
          fromDevice: true,
        );
        // The host's own upload joins the shared library on the server, but
        // this sheet only reloads the library when it opens: refresh it now
        // or the new song never shows up in the Library section.
        unawaited(_loadSharedLibrary());
        _musicSheetTick.value++;
      }
    } catch (error) {
      if (mounted) {
        AppBanner.show(
          context,
          _isArabic
              ? 'تعذر رفع الأغنية: $error'
              : 'Could not upload track: $error',
          type: AppBannerType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _isUploadingTrack = false);
    }
  }

  Future<void> _playTrack(RoomMusicTrack track) async {
    if (!_canPlayMusic) return;
    setState(() {
      _currentTrack = track;
      _position = Duration.zero;
      _isPlaying = true;
    });
    _musicSheetTick.value++;
    _broadcastMusic(isPlaying: true, position: Duration.zero);
    try {
      await _musicService.play(track);
      // A fresh source can reset the element volume, so re-apply ours.
      unawaited(_musicService.setVolume(_volume));
    } catch (_) {
      if (mounted) {
        setState(() => _isPlaying = false);
        _musicSheetTick.value++;
        AppBanner.show(
          context,
          _isArabic
              ? 'الأغنية معملتش بلاي، دوس تاني'
              : 'The song did not start, tap play again',
          type: AppBannerType.error,
        );
      }
    }
  }

  /// Position fallback for players whose stream stays quiet (some phones):
  /// read the real position once a second while a song plays.
  Future<void> _pollMusicPosition() async {
    if (!mounted || !_isPlaying || _currentTrack == null || _seeking) return;
    try {
      final position = await _musicService.currentPosition();
      if (!mounted) return;
      if (position != null &&
          (position - _position).abs() > const Duration(milliseconds: 350)) {
        setState(() => _position = position);
        _musicSheetTick.value++;
      }
      if (_duration == Duration.zero) {
        final duration = await _musicService.trackDuration();
        if (mounted && duration != null && duration > Duration.zero) {
          setState(() => _duration = duration);
          _musicSheetTick.value++;
        }
      }
    } catch (_) {
      // A player that is not ready yet has nothing to report.
    }
  }

  Future<void> _toggleMusicPlayback() async {
    if (!_canPlayMusic) return;
    final track = _currentTrack;
    if (track == null) return;
    final shouldPlay = !_isPlaying;
    setState(() => _isPlaying = shouldPlay);
    _musicSheetTick.value++;
    _broadcastMusic(isPlaying: shouldPlay, position: _position);
    if (shouldPlay) {
      await _musicService.resume();
    } else {
      await _musicService.pause();
    }
  }

  Future<void> _stopMusic() async {
    if (!_canPlayMusic) return;
    setState(() {
      _currentTrack = null;
      _position = Duration.zero;
      _isPlaying = false;
    });
    _musicSheetTick.value++;
    _broadcastMusic(
      isPlaying: false,
      position: Duration.zero,
      clearTrack: true,
    );
    await _musicService.stop();
  }

  Future<void> _skipTrack(int direction) async {
    if (!_isOwner) return;
    final track = _currentTrack;
    if (track == null || _tracks.isEmpty) return;
    final currentIndex = _tracks.indexWhere((item) => item.id == track.id);
    var nextIndex = currentIndex + direction;
    if (_shuffle) {
      nextIndex = DateTime.now().millisecondsSinceEpoch % _tracks.length;
    } else if (nextIndex >= _tracks.length) {
      nextIndex = 0;
    } else if (nextIndex < 0) {
      nextIndex = _tracks.length - 1;
    }
    await _playTrack(_tracks[nextIndex]);
  }

  void _broadcastMusic({
    required bool isPlaying,
    required Duration position,
    bool clearTrack = false,
  }) {
    if (!_isOwner) return;
    SocketService.voiceRoomAction(
      widget.roomCode,
      'musicChanged',
      data: {
        'track': clearTrack ? null : _currentTrack?.toJson(),
        'isPlaying': isPlaying,
        'positionMs': position.inMilliseconds,
      },
    );
  }

  String _formatDuration(Duration value) {
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Future<void> _changeRoomType() async {
    if (!_isOwner) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: widget.isDarkMode
          ? VoicePalette.panel
          : KivooTheme.inkOnDark,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                _isArabic ? 'تغيير نوع الغرفة' : 'Change room type',
                style: TextStyle(
                  color: _textColor,
                  fontWeight: FontWeight.bold,
                ),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(sheetContext),
              ),
            ),
            for (final type in const [
              'عادي',
              'الموسيقى',
              'الألعاب',
              'تعـارف',
              'مزاد',
            ])
              ListTile(
                selected: _roomType == type,
                leading: Icon(
                  type == 'الألعاب'
                      ? Icons.sports_esports_rounded
                      : Icons.groups_rounded,
                  color: type == _roomType ? KivooTheme.cyanPale : _mutedColor,
                ),
                title: Text(
                  _roomTypeLabel(type),
                  style: TextStyle(color: _textColor),
                ),
                onTap: () => Navigator.pop(sheetContext, type),
              ),
          ],
        ),
      ),
    );
    if (!mounted || selected == null || selected == _roomType) return;
    SocketService.voiceRoomAction(
      widget.roomCode,
      'changeRoomType',
      data: {'roomType': selected},
    );
  }

  /// The host widens or narrows the room while it is open, 2 to 8 seats.
  /// Choices below the number already inside stay disabled, so the limit can
  /// never throw anyone out; joins and the open rooms list read the new cap
  /// from the server straight away.
  Future<void> _changeMaxMembers() async {
    if (!_isOwner) return;
    final inside = _members.length;
    final selected = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: widget.isDarkMode
          ? VoicePalette.panel
          : KivooTheme.inkOnDark,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                _isArabic ? 'عدد أعضاء الغرفة' : 'Room capacity',
                style: TextStyle(
                  color: _textColor,
                  fontWeight: FontWeight.bold,
                ),
              ),
              subtitle: Text(
                _isArabic
                    ? 'الموجودين دلوقتي: $inside'
                    : 'Inside now: $inside',
                style: TextStyle(color: _mutedColor, fontSize: 12),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(sheetContext),
              ),
            ),
            for (var n = 2; n <= 8; n++)
              ListTile(
                enabled: n >= inside,
                selected: _roomMaxMembers == n,
                leading: Icon(
                  Icons.groups_rounded,
                  color: n >= inside
                      ? (_roomMaxMembers == n
                          ? KivooTheme.cyanPale
                          : _mutedColor)
                      : _mutedColor.withValues(alpha: 0.4),
                ),
                title: Text(
                  '$n',
                  style: TextStyle(
                    color: n >= inside
                        ? _textColor
                        : _mutedColor.withValues(alpha: 0.4),
                  ),
                ),
                onTap: n >= inside
                    ? () => Navigator.pop(sheetContext, n)
                    : null,
              ),
          ],
        ),
      ),
    );
    if (!mounted || selected == null || selected == _roomMaxMembers) return;
    SocketService.voiceRoomAction(
      widget.roomCode,
      'setMaxMembers',
      data: {'maxMembers': selected},
    );
  }

  Widget _toolRow(IconData icon, String label, {bool danger = false}) {
    final color = danger ? KivooTheme.errorAccent : _textColor;
    return Row(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      children: <Widget>[
        Icon(
          icon,
          size: 18,
          color: danger ? KivooTheme.errorAccent : KivooTheme.cyanPale,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  /// Share the room by code or by link (WhatsApp, Messenger, Telegram).
  void _shareRoomCode() {
    final text = AppLinks.shareText(
      roomCode: widget.roomCode,
      roomName: widget.roomName,
      arabic: _isArabic,
    );
    final link = AppLinks.roomLink(
      roomCode: widget.roomCode,
      roomName: widget.roomName,
    ).toString();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: widget.isDarkMode
          ? VoicePalette.panel
          : KivooTheme.inkOnDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
              child: Row(
                children: [
                  const Icon(
                    Icons.ios_share_rounded,
                    color: KivooTheme.cyanBright,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _isArabic
                          ? 'كود الغرفة ${widget.roomCode}'
                          : 'Room code ${widget.roomCode}',
                      style: TextStyle(
                        color: _textColor,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Text(
                _tr3(
                  'ابعت اللينك لصاحبك، وأول ما يفتحه هيدخل الغرفة على طول.',
                  'أرسل اللينك لصاحبك، وأول ما يفتحه بيدخل الغرفة على طول.',
                  'Send the link to a friend: opening it walks them into this room.',
                ),
                style: TextStyle(color: _mutedColor, fontSize: 12),
              ),
            ),
            const SizedBox(height: KivooSpacing.md),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  _shareAction(
                    _isArabic ? 'واتساب' : 'WhatsApp',
                    Icons.chat_rounded,
                    KivooTheme.whatsappGreen,
                    () => _openShare(AppLinks.whatsapp(text), text),
                  ),
                  _shareAction(
                    _isArabic ? 'ماسنجر' : 'Messenger',
                    Icons.messenger_rounded,
                    KivooTheme.messengerBlue,
                    () => _openShare(AppLinks.messenger(link), text),
                  ),
                  _shareAction(
                    _isArabic ? 'تليجرام' : 'Telegram',
                    Icons.send_rounded,
                    KivooTheme.telegramBlue,
                    () => _openShare(AppLinks.telegram(text, link), text),
                  ),
                  _shareAction(
                    _isArabic ? 'نسخ' : 'Copy',
                    Icons.copy_rounded,
                    KivooTheme.violet,
                    () async {
                      await AppLinks.copy(text);
                      if (!mounted) return;
                      AppBanner.show(
                        context,
                        _tr3('اللينك اتنسخ', 'اننسخ اللينك', 'Link copied'),
                        type: AppBannerType.success,
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: KivooSpacing.lg),
          ],
        ),
      ),
    );
  }

  Future<void> _openShare(Uri uri, String fallbackText) async {
    final opened = await AppLinks.open(uri);
    if (opened || !mounted) return;
    await AppLinks.copy(fallbackText);
    if (!mounted) return;
    AppBanner.show(
      context,
      _tr3(
        'التطبيق مفتحش، بس اللينك اتنسخ',
        'التطبيق ما فتح، بس اللينك اننسخ',
        'That app did not open, so the link is copied',
      ),
      type: AppBannerType.success,
    );
  }

  Widget _shareAction(
    String label,
    IconData icon,
    Color color,
    VoidCallback onTap,
  ) {
    return Material(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(KivooTheme.rSm),
      child: InkWell(
        borderRadius: BorderRadius.circular(KivooTheme.rSm),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: _textColor,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _leaveRoom() {
    RoomMemory.forget();
    if (_isMinimized) {
      // PopScope blocks pops while minimized: expand first, then leave.
      setState(() => _isMinimized = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        SocketService.leaveVoiceRoom(widget.roomCode);
        if (Navigator.of(context).canPop()) Navigator.of(context).pop();
      });
      return;
    }
    SocketService.leaveVoiceRoom(widget.roomCode);
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _welcomeNoticeTimer?.cancel();
    _cohostBarController.dispose();
    SocketService.offConnected(_attachRoomHandlers);
    SocketService.socket.off('voiceRoomState');
    SocketService.socket.off('voiceRoomMemberJoined');
    SocketService.socket.off('voiceRoomMemberLeft');
    SocketService.socket.off('voiceRoomMessage');
    SocketService.socket.off('voiceRoomMusicChanged');
    SocketService.socket.off('voiceRoomMusicRequest');
    SocketService.socket.off('voiceRoomMusicDecision');
    SocketService.socket.off('voiceRoomGameStarted');
    SocketService.socket.off('voiceRoomGamePreparing');
    SocketService.socket.off('voiceRoomRoomTypeChanged');
    SocketService.socket.off('voiceRoomError');
    SocketService.socket.off('voiceRoomKicked');
    SocketService.socket.off('voiceRoomForceMuted');
    _positionPollTimer?.cancel();
    unawaited(_caseFileSub?.cancel());
    unawaited(_positionSubscription?.cancel());
    unawaited(_durationSubscription?.cancel());
    unawaited(_playerStateSubscription?.cancel());
    _musicSheetTick.dispose();
    _messageController.dispose();
    unawaited(_voiceWebRtc.dispose());
    unawaited(_musicService.dispose());
    unawaited(SoundManager.exitVoiceRoom());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isMinimized,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          SocketService.leaveVoiceRoom(widget.roomCode);
        } else if (_isMinimized) {
          // Back while minimized: expand the room, never leave it silently.
          setState(() => _isMinimized = false);
        }
      },
      child: Directionality(
        textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
        // Minimized: only the floating bubble, no Scaffold at all. The route
        // is transparent (VoiceRoomRoute), so the app underneath keeps
        // showing and receiving touches while the call stays alive.
        child: _isMinimized
            ? _buildMinimizedRoom()
            : Scaffold(
                backgroundColor: _background,
                body: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: widget.isDarkMode
                          ? const [
                              VoicePalette.dockStart,
                              VoicePalette.dockMid,
                              VoicePalette.dockEnd,
                            ]
                          : const [
                              VoicePalette.dockLightStart,
                              VoicePalette.dockLightMid,
                              VoicePalette.dockLightEnd,
                            ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                  ),
                  child: Column(
                    children: [
                      // Content starts below the system status bar; the
                      // gradient still fills the strip behind it.
                      SafeArea(bottom: false, child: _buildReferenceTopBar()),
                      Expanded(child: _buildRoomBody()),
                      _buildChatBar(),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  /// Minimized room: the floating capsule from `mini_player_capsule.dart`
  /// (item 8) — mic at the start, room name in the middle (tap to re-enter),
  /// power at the end (leave, with confirmation). Draggable, snaps to the
  /// nearest edge, and the side is persisted by the capsule itself.
  Widget _buildMinimizedRoom() {
    return MiniPlayerCapsule(
      roomName: widget.roomName,
      isMuted: _isMuted,
      onToggleMute: _toggleMute,
      onLeave: _showMinimizedLeaveSheet,
      onReenter: _toggleMinimized,
      isDark: widget.isDarkMode,
    );
  }

  /// The power button on the bubble: leaving is a choice, never one tap
  /// away by accident.
  void _showMinimizedLeaveSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: widget.isDarkMode
          ? VoicePalette.panel
          : KivooTheme.inkOnDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(
                Icons.logout_rounded,
                color: KivooTheme.errorAccent,
              ),
              title: Text(
                _isArabic ? 'الخروج من الغرفة' : 'Leave the room',
                style: const TextStyle(
                  color: KivooTheme.errorAccent,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                _leaveRoom();
              },
            ),
            ListTile(
              leading: Icon(Icons.close_rounded, color: _mutedColor),
              title: Text(
                _isArabic ? 'إلغاء' : 'Cancel',
                style: TextStyle(
                  color: _textColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onTap: () => Navigator.pop(sheetContext),
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  Widget _buildRoomBody() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
      children: [
        _buildOwnerStage(),
        const SizedBox(height: 20),
        _buildSeatGrid(),
        const SizedBox(height: 18),
        if (_roomType == 'الألعاب') ...[
          _buildGameLauncher(),
          const SizedBox(height: 14),
        ],
        _buildSystemNotice(),
        const SizedBox(height: 14),
        if (_messages.isNotEmpty) _buildRecentMessages(),
      ],
    );
  }

  Widget _buildReferenceTopBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      child: Row(
        children: [
          IconButton(
            onPressed: _toggleMinimized,
            icon: Icon(
              Icons.keyboard_arrow_down_rounded,
              color: _textColor,
              size: 30,
            ),
          ),
          Expanded(
            child: Column(
              children: [
                Text(
                  widget.roomName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _textColor,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${widget.roomCode}  •  ${_roomTypeLabel(_roomType)}',
                  style: TextStyle(color: _mutedColor, fontSize: 11),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: _isArabic ? 'خيارات الغرفة' : 'Room options',
            offset: const Offset(0, 40),
            color: widget.isDarkMode
                ? VoicePalette.cardDark
                : KivooTheme.inkOnDark,
            elevation: 10,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(KivooTheme.rMd),
            ),
            onSelected: (value) {
              if (value == 'type') _changeRoomType();
              if (value == 'capacity') _changeMaxMembers();
              if (value == 'invite') _shareRoomCode();
              if (value == 'leave') _leaveRoom();
              if (value == 'report') _reportRoom();
            },
            itemBuilder: (context) => <PopupMenuEntry<String>>[
              if (_canManage)
                PopupMenuItem<String>(
                  value: 'type',
                  child: _toolRow(
                    Icons.tune_rounded,
                    _isArabic ? 'تغيير نوع الغرفة' : 'Change room type',
                  ),
                ),
              if (_canManage)
                PopupMenuItem<String>(
                  value: 'capacity',
                  child: _toolRow(
                    Icons.groups_rounded,
                    _isArabic ? 'عدد أعضاء الغرفة' : 'Room capacity',
                  ),
                ),
              PopupMenuItem<String>(
                value: 'invite',
                child: _toolRow(
                  Icons.person_add_alt_1_rounded,
                  _isArabic ? 'دعوة الأصدقاء' : 'Invite friends',
                ),
              ),
              // No reason for the host to report his own room.
              if (!_isOwner)
                PopupMenuItem<String>(
                  value: 'report',
                  child: _toolRow(
                    Icons.report_gmailerrorred_outlined,
                    _isArabic ? 'الإبلاغ عن الغرفة' : 'Report room',
                  ),
                ),
              PopupMenuItem<String>(
                value: 'leave',
                child: _toolRow(
                  Icons.logout_rounded,
                  _isArabic ? 'خروج' : 'Leave room',
                  danger: true,
                ),
              ),
            ],
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: KivooTheme.inkOnDark.withValues(alpha: 0.06),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.more_horiz_rounded,
                color: _textColor,
                size: 24,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSystemNotice() {
    if (!_showWelcomeNotice) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: widget.isDarkMode
            ? VoicePalette.overlayDark.withValues(alpha: .9)
            : KivooTheme.inkOnDark.withValues(alpha: .88),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: KivooTheme.gold.withValues(alpha: .25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.notifications_active_rounded,
            color: KivooTheme.gold,
            size: 24,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _isArabic
                  ? 'مرحبًا بك في الغرفة الصوتية. احترم الجميع وحافظ على جو لطيف وآمن.'
                  : 'Welcome to the voice room. Be kind and keep the room safe.',
              style: TextStyle(color: _textColor, height: 1.45, fontSize: 12),
            ),
          ),
          const SizedBox(width: 4),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              _welcomeNoticeTimer?.cancel();
              setState(() => _showWelcomeNotice = false);
            },
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Icon(
                Icons.close_rounded,
                color: _mutedColor,
                size: 18,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGameLauncher() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [VoicePalette.waveStart, VoicePalette.waveEnd],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: VoicePalette.waveLavender.withValues(alpha: .35),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.sports_esports_rounded,
            color: KivooTheme.violetPale,
            size: 28,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _isArabic ? 'ابدأ لعبة داخل الغرفة' : 'Start a game in this room',
              style: TextStyle(color: _textColor, fontWeight: FontWeight.w800),
            ),
          ),
          FilledButton(
            onPressed: _isOwner ? _chooseRoomGame : null,
            style: FilledButton.styleFrom(
              backgroundColor: VoicePalette.speakingPurple,
              foregroundColor: KivooTheme.inkOnDark,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            ),
            child: Text(_tr3('اختار', 'اختر', 'Choose')),
          ),
        ],
      ),
    );
  }

  Widget _buildMusicPlayer() {
    final track = _currentTrack!;
    final maxSeconds = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds.toDouble()
        : 1.0;
    final currentSeconds = _position.inMilliseconds
        .clamp(0, maxSeconds.toInt())
        .toDouble();
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      decoration: BoxDecoration(
        color: widget.isDarkMode
            ? VoicePalette.headerDark
            : KivooTheme.inkOnDark,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: KivooTheme.cyanBright.withValues(alpha: .25)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [KivooTheme.cyanBright, KivooTheme.indigoSoft],
                  ),
                ),
                child: const Icon(
                  Icons.album_rounded,
                  color: KivooTheme.inkOnDark,
                ),
              ),
              const SizedBox(width: KivooSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _textColor,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: _mutedColor, fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(Icons.close_rounded, color: _mutedColor),
                onPressed: _isOwner ? _stopMusic : null,
              ),
            ],
          ),
          Slider(
            value: currentSeconds,
            max: maxSeconds,
            activeColor: KivooTheme.cyanBright,
            inactiveColor: KivooTheme.inkOnDark.withValues(alpha: .12),
            onChanged: _duration == Duration.zero
                ? null
                : (value) => setState(
                    () => _position = Duration(milliseconds: value.round()),
                  ),
            onChangeEnd: _isOwner
                ? (value) {
                    final position = Duration(milliseconds: value.round());
                    unawaited(_musicService.seek(position));
                    _broadcastMusic(isPlaying: _isPlaying, position: position);
                  }
                : null,
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _formatDuration(_position),
                style: TextStyle(color: _mutedColor, fontSize: 11),
              ),
              Text(
                '-${_formatDuration(_duration - _position)}',
                style: TextStyle(color: _mutedColor, fontSize: 11),
              ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: Icon(
                  Icons.shuffle_rounded,
                  color: _shuffle ? KivooTheme.cyanPale : _mutedColor,
                ),
                onPressed: _isOwner
                    ? () => setState(() => _shuffle = !_shuffle)
                    : null,
              ),
              IconButton(
                icon: Icon(Icons.skip_previous_rounded, color: _textColor),
                onPressed: _isOwner ? () => _skipTrack(-1) : null,
              ),
              IconButton(
                iconSize: 46,
                icon: Icon(
                  _isPlaying
                      ? Icons.pause_circle_filled_rounded
                      : Icons.play_circle_fill_rounded,
                  color: KivooTheme.cyanBright,
                ),
                onPressed: _isOwner ? _toggleMusicPlayback : null,
              ),
              IconButton(
                icon: Icon(Icons.skip_next_rounded, color: _textColor),
                onPressed: _isOwner ? () => _skipTrack(1) : null,
              ),
              IconButton(
                icon: Icon(Icons.library_music_rounded, color: _mutedColor),
                onPressed: _showMusicSheet,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Map<String, dynamic>? get _ownerMember {
    for (final member in _members) {
      if (member['isHost'] == true) return member;
    }
    return null;
  }

  Map<String, dynamic>? get _coHostMember {
    for (final member in _members) {
      if (member['isCoHost'] == true) return member;
    }
    return null;
  }

  String _memberName(Map<String, dynamic> member) {
    return member['name']?.toString() ??
        member['playerName']?.toString() ??
        (_isArabic ? '\u0639\u0636\u0648' : 'Member');
  }

  Widget _buildOwnerStage() {
    final owner = _ownerMember;
    if (owner == null) return const SizedBox(height: KivooSpacing.xl);
    final coHost = _coHostId.isEmpty ? null : _coHostMember;
    if (coHost == null) {
      return _buildStageCircle(owner, isOwnerCircle: true);
    }
    // أول ما يتعيّن مساعد، الدائرة الواحدة تتحول لدائرتين جنب بعض
    // وبينهم شريط بيتحرك بهدوء رايح جاي.
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _buildStageCircle(owner, isOwnerCircle: true),
        Padding(
          padding: const EdgeInsets.only(bottom: 40),
          child: _buildConnectionBar(),
        ),
        TweenAnimationBuilder<double>(
          key: ValueKey('cohost-${coHost['id']}'),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 650),
          curve: Curves.easeOutBack,
          builder: (context, value, child) => Transform.scale(
            scale: value,
            child: Opacity(
              opacity: value.clamp(0.0, 1.0),
              child: child,
            ),
          ),
          child: _buildStageCircle(coHost, isOwnerCircle: false),
        ),
      ],
    );
  }

  Widget _buildConnectionBar() {
    return AnimatedBuilder(
      animation: _cohostBarController,
      builder: (context, child) {
        final t = _cohostBarController.value;
        return SizedBox(
          width: 56,
          height: 4,
          child: Stack(
            children: [
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    color: KivooTheme.gold.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Align(
                alignment: Alignment(-1 + (2 * t), 0),
                child: Container(
                  width: 18,
                  height: 4,
                  decoration: BoxDecoration(
                    color: KivooTheme.gold,
                    borderRadius: BorderRadius.circular(2),
                    boxShadow: [
                      BoxShadow(
                        color: KivooTheme.gold.withValues(alpha: 0.55),
                        blurRadius: 6,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStageCircle(
    Map<String, dynamic> member, {
    required bool isOwnerCircle,
  }) {
    final name = _memberName(member);
    final isSpeaking = member['isSpeaking'] == true;
    final isMuted = member['isMuted'] == true;
    return Column(
      children: [
        Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.bottomRight,
          children: [
            Container(
              padding: const EdgeInsets.all(KivooSpacing.xs),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSpeaking ? KivooTheme.cyanBright : KivooTheme.gold,
                  width: 2,
                ),
              ),
              child: UserAvatar(
                name: name,
                size: 84,
                background: KivooTheme.gold,
                textStyle: const TextStyle(
                  color: KivooTheme.inkOnDark,
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const Positioned(
              top: -12,
              right: -12,
              child: Text('👑', style: TextStyle(fontSize: 22)),
            ),
            if (isMuted)
              const CircleAvatar(
                radius: 11,
                backgroundColor: VoicePalette.panel,
                child: Icon(
                  Icons.mic_off_rounded,
                  size: 13,
                  color: KivooTheme.errorAccent,
                ),
              ),
          ],
        ),
        const SizedBox(height: KivooSpacing.sm),
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _textColor,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          isOwnerCircle
              ? (_isArabic ? 'المالك' : 'OWNER')
              : (_isArabic ? 'المساعد' : 'CO-HOST'),
          style: const TextStyle(color: KivooTheme.gold, fontSize: 10),
        ),
      ],
    );
  }

  Widget _buildSeatGrid() {
    final hasServerSeats = _seats.isNotEmpty;
    final seated = _members.where((m) => m['isHost'] != true).toList();
    final seatCount = hasServerSeats
        ? _seats.length
        : seated.length < 8
        ? 8
        : seated.length + (4 - seated.length % 4) % 4;
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 14,
        crossAxisSpacing: 8,
        mainAxisExtent: 96,
      ),
      itemCount: seatCount,
      itemBuilder: (context, index) {
        if (hasServerSeats) {
          final occupantId = _seats[index]?.toString() ?? '';
          final locked =
              index < _lockedSeats.length && _lockedSeats[index] == true;
          if (occupantId.isNotEmpty && occupantId != 'null') {
            final member = _members.firstWhere(
              (m) => m['id']?.toString() == occupantId,
              orElse: () => <String, dynamic>{},
            );
            if (member.isNotEmpty) return _buildSeatMember(member);
          }
          return _buildEmptySeat(index, locked);
        }
        if (index < seated.length) return _buildSeatMember(seated[index]);
        return _buildEmptySeat(-1, false);
      },
    );
  }

  /// كرسي فاضي: العضو يقعد عليه بضغطة، المالك يفتح قائمته (قفل/دعوة)،
  /// والمقفول يبان بالقفل وميفتحش إلا للمالك. index سالب يعني مفيش كراسي
  /// من السيرفر (نسخة قديمة) فنرجع لسلوك المشاركة القديم.
  Widget _buildEmptySeat(int index, bool locked) {
    final VoidCallback? onTap = index < 0
        ? _shareRoomCode
        : locked
        ? (_canManage ? () => _showSeatOptions(index, true) : null)
        : () {
            if (_canManage) {
              _showSeatOptions(index, false);
            } else {
              SocketService.voiceRoomAction(
                widget.roomCode,
                'takeSeat',
                data: {'seatIndex': index},
              );
            }
          };
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(40),
      child: Center(
        child: Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: locked
                  ? KivooTheme.errorAccent.withValues(alpha: .4)
                  : KivooTheme.gold.withValues(alpha: .35),
              width: 1.2,
            ),
          ),
          child: Icon(
            locked ? Icons.lock_rounded : Icons.add_rounded,
            color: locked
                ? KivooTheme.errorAccent.withValues(alpha: .7)
                : KivooTheme.inkOnDark.withValues(alpha: .45),
            size: 26,
          ),
        ),
      ),
    );
  }

  /// قائمة المالك للكرسي الفاضي أو المقفول: قفل/فتح الكرسي أو دعوة أصحابه.
  void _showSeatOptions(int index, bool locked) {
    if (!_canManage) return;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: widget.isDarkMode
          ? VoicePalette.panel
          : KivooTheme.inkOnDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                locked ? Icons.lock_open_rounded : Icons.lock_rounded,
                color: KivooTheme.cyanBright,
              ),
              title: Text(
                locked
                    ? _tr3('افتح الكرسي تاني', 'افتح الكرسي', 'Unlock seat')
                    : _tr3('اقفل الكرسي ده', 'اقفل الكرسي', 'Lock seat'),
                style: TextStyle(
                  color: _textColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                locked
                    ? _tr3(
                        'أي حد يقدر يقعد عليه تاني',
                        'أي أحد يقدر يقعد عليه',
                        'Anyone can take it again',
                      )
                    : _tr3(
                        'محدش هيعرف يقعد عليه',
                        'ما حد بيقعد عليه',
                        'Nobody can take it',
                      ),
                style: TextStyle(color: _mutedColor, fontSize: 12),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                SocketService.voiceRoomAction(
                  widget.roomCode,
                  'lockSeat',
                  data: {'seatIndex': index, 'locked': !locked},
                );
              },
            ),
            ListTile(
              leading: const Icon(
                Icons.group_rounded,
                color: KivooTheme.cyanBright,
              ),
              title: Text(
                _tr3(
                  'ادعُ صديق من اللعبة',
                  'ادعُ صديق من اللعبة',
                  'Invite a friend from the game',
                ),
                style: TextStyle(
                  color: _textColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                _tr3(
                  'يوصله إشعار دعوة للغرفة دي',
                  'يوصله إشعار دعوة لهذه الغرفة',
                  'They get an invite to this room',
                ),
                style: TextStyle(color: _mutedColor, fontSize: 12),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                unawaited(_showInviteGameFriendSheet());
              },
            ),
            ListTile(
              leading: const Icon(
                Icons.person_add_alt_1_rounded,
                color: KivooTheme.gold,
              ),
              title: Text(
                _tr3('دعوة الأصدقاء', 'دعوة الأصدقاء', 'Invite friends'),
                style: TextStyle(
                  color: _textColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onTap: () {
                Navigator.pop(sheetContext);
                _shareRoomCode();
              },
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  /// The in-game friends list for a seat invite: one tap sends a game invite
  /// (the same invite the lobby uses), so the friend walks straight into
  /// this voice room. The external link/code share stays untouched next to it.
  Future<void> _showInviteGameFriendSheet() async {
    final myUid = _myUid;
    List<Map<String, dynamic>> friends = const <Map<String, dynamic>>[];
    try {
      friends = await FirebaseDatabaseService.getFriends(myUid, limit: 100);
    } catch (_) {}
    if (!mounted) return;
    final invited = <String>{};
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: widget.isDarkMode
          ? VoicePalette.panel
          : KivooTheme.inkOnDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, sheetSetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _tr3(
                    'ادعُ صديق من اللعبة',
                    'ادعُ صديق من اللعبة',
                    'Invite a friend from the game',
                  ),
                  style: TextStyle(
                    color: _textColor,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 12),
                if (friends.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      _isArabic
                          ? 'لسه مفيش أصحاب في اللعبة — ضيف صاحب من صفحة الأصدقاء الأول'
                          : 'No friends in the game yet — add one from the friends tab first',
                      style: TextStyle(color: _mutedColor),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: friends.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: 4),
                      itemBuilder: (_, index) {
                        final friend = friends[index];
                        final friendUid =
                            (friend['uid'] ?? friend['id'] ?? '').toString();
                        final friendName =
                            (friend['username'] ?? friend['name'] ?? 'Player')
                                .toString();
                        final wasInvited = invited.contains(friendUid);
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: UserAvatar(
                            uid: friendUid,
                            name: friendName,
                            size: 36,
                            background: VoicePalette.cardTeal,
                          ),
                          title: Text(
                            friendName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _textColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          trailing: FilledButton(
                            onPressed: wasInvited
                                ? null
                                : () => unawaited(
                                      _inviteGameFriend(
                                        friend,
                                        sheetSetState,
                                        invited,
                                      ),
                                    ),
                            style: FilledButton.styleFrom(
                              backgroundColor: wasInvited
                                  ? Colors.green.shade700
                                  : VoicePalette.speakingPurple,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                            ),
                            child: Text(
                              wasInvited
                                  ? (_isArabic ? 'تمت الدعوة' : 'Invited')
                                  : (_isArabic ? 'دعوة' : 'Invite'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _inviteGameFriend(
    Map<String, dynamic> friend,
    void Function(void Function()) sheetSetState,
    Set<String> invited,
  ) async {
    final myUid = _myUid;
    final friendUid = (friend['uid'] ?? friend['id'] ?? '').toString();
    if (myUid.isEmpty || friendUid.isEmpty) return;
    final friendName =
        (friend['username'] ?? friend['name'] ?? 'Player').toString();
    try {
      await GameInviteService.sendInvite(
        fromUid: myUid,
        fromName: widget.playerName,
        toUid: friendUid,
        toName: friendName,
        roomCode: widget.roomCode,
        roomName: widget.roomName,
      );
      sheetSetState(() => invited.add(friendUid));
      if (mounted) {
        AppBanner.show(
          context,
          _tr3(
            'تم إرسال الدعوة لـ $friendName',
            'تم إرسال الدعوة إلى $friendName',
            'Invite sent to $friendName',
          ),
          type: AppBannerType.success,
        );
      }
    } catch (_) {
      if (mounted) {
        AppBanner.show(
          context,
          _isArabic ? 'تعذّر إرسال الدعوة' : 'Could not send the invite',
          type: AppBannerType.error,
        );
      }
    }
  }

  Widget _buildSeatMember(Map<String, dynamic> member) {
    final name = _memberName(member);
    final isMuted = member['isMuted'] == true;
    final isSpeaking = member['isSpeaking'] == true;
    return GestureDetector(
      onTap: _isOwner ? () => _showMemberOptions(member) : null,
      // Long press any member (in a room or a game lobby) to report or block.
      onLongPress: () => showPlayerActions(
        context,
        uid: (member['uid'] ?? '').toString(),
        name: name,
        isArabic: _isArabic,
        isDarkMode: widget.isDarkMode,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.bottomRight,
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isSpeaking
                        ? KivooTheme.cyanBright
                        : KivooTheme.inkOnDark.withValues(alpha: .18),
                    width: isSpeaking ? 2 : 1,
                  ),
                ),
                child: UserAvatar(
                  name: name,
                  size: 54,
                  background: VoicePalette.cardTeal,
                  textStyle: const TextStyle(
                    color: KivooTheme.inkOnDark,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (isMuted)
                const CircleAvatar(
                  radius: 10,
                  backgroundColor: VoicePalette.panel,
                  child: Icon(
                    Icons.mic_off_rounded,
                    size: 12,
                    color: KivooTheme.errorAccent,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _textColor,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  String _renderMessageText(Map<String, dynamic> message) {
    final sender = (message['senderName'] ?? '').toString();
    final raw = (message['message'] ?? '').toString();
    if (raw.startsWith('\u{1F381}GIFT|')) {
      final parts = raw.split('|');
      if (parts.length >= 4) {
        final gift = _gifts.firstWhere(
          (item) => item['id'] == parts[1],
          orElse: () => _gifts.first,
        );
        return _tr3(
          '$sender بعت ${_giftName(gift)} ${parts[2]} لـ ${parts[3]}',
          '$sender أرسل ${_giftName(gift)} ${parts[2]} لـ ${parts[3]}',
          '$sender sent ${_giftName(gift)} ${parts[2]} to ${parts[3]}',
        );
      }
    }
    return '$sender: $raw';
  }

  Widget _buildRecentMessages() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _isArabic ? 'آخر الرسائل' : 'Recent messages',
          style: TextStyle(color: _mutedColor, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: KivooSpacing.sm),
        ..._messages
            .take(3)
            .map(
              (message) => Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text(
                  _renderMessageText(message),
                  style: TextStyle(color: _textColor, fontSize: 13),
                ),
              ),
            ),
      ],
    );
  }

  /// One row that always fits: the message field takes whatever width is
  /// left after the round buttons, and the send button is a button of its
  /// own — never a suffix icon inside the field. The old bar squeezed six
  /// 48px buttons plus the field into a ~360dp web viewport, so the field
  /// collapsed to zero width and its send icon painted over the emoji
  /// button next to it.
  Widget _buildChatBar() {
    final dark = widget.isDarkMode;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Row 1: the message field, with emoji inside it and send beside it.
            Row(
              children: [
                Expanded(
                  child: Container(
                    height: 46,
                    decoration: BoxDecoration(
                      color: dark
                          ? KivooTheme.inkOnDark.withValues(alpha: .08)
                          : KivooTheme.inkOnDark,
                      borderRadius: BorderRadius.circular(23),
                      border: Border.all(
                        color: KivooTheme.inkOnDark.withValues(
                          alpha: dark ? .10 : .0,
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          icon: Icon(
                            Icons.emoji_emotions_outlined,
                            color: _mutedColor,
                            size: 22,
                          ),
                          onPressed: _showEmojiSheet,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 44,
                            height: 44,
                          ),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _messageController,
                            onSubmitted: (_) => _sendMessage(),
                            textInputAction: TextInputAction.send,
                            style: TextStyle(color: _textColor, fontSize: 14),
                            decoration: InputDecoration(
                              hintText: _isArabic
                                  ? 'اكتب رسالة هنا'
                                  : 'Write a message',
                              hintStyle: TextStyle(
                                color: _mutedColor,
                                fontSize: 14,
                              ),
                              border: InputBorder.none,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 12,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: _sendMessage,
                  child: Container(
                    width: 46,
                    height: 46,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [KivooTheme.violet, KivooTheme.cyanBright],
                      ),
                    ),
                    child: const Icon(
                      Icons.send_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Row 2: the dock. Big mic in the centre, labelled tools either side.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              decoration: BoxDecoration(
                color: dark
                    ? KivooTheme.inkOnDark.withValues(alpha: .07)
                    : KivooTheme.inkOnDark,
                borderRadius: BorderRadius.circular(30),
                border: Border.all(
                  color: KivooTheme.inkOnDark.withValues(
                    alpha: dark ? .10 : .0,
                  ),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _dockItem(
                    _isSpeakerOn
                        ? Icons.volume_up_rounded
                        : Icons.volume_off_rounded,
                    _isArabic ? 'السماعة' : 'Speaker',
                    _toggleSpeaker,
                    active: _isSpeakerOn,
                  ),
                  _dockItem(
                    Icons.card_giftcard_rounded,
                    _isArabic ? 'هدية' : 'Gift',
                    _showGiftSheet,
                  ),
                  _dockMic(),
                  _dockItem(
                    Icons.storefront_rounded,
                    _isArabic ? 'المتجر' : 'Shop',
                    _openCoinShop,
                  ),
                  _dockItem(
                    Icons.apps_rounded,
                    _isArabic ? 'المزيد' : 'More',
                    _showRoomMenuSheet,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dockItem(
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool active = false,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 24,
                color: active ? KivooTheme.cyanPale : _mutedColor,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: active ? KivooTheme.cyanPale : _mutedColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dockMic() {
    final live = !_isMuted;
    return Expanded(
      child: GestureDetector(
        onTap: _toggleMute,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: live
                    ? const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [KivooTheme.cyan, KivooTheme.violet],
                      )
                    : null,
                color: live
                    ? null
                    : KivooTheme.inkOnDark.withValues(alpha: .12),
                boxShadow: live
                    ? [
                        BoxShadow(
                          color: KivooTheme.cyan.withValues(alpha: .45),
                          blurRadius: 18,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              child: Icon(
                live ? Icons.mic_rounded : Icons.mic_off_rounded,
                color: live ? Colors.white : _mutedColor,
                size: 28,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              live
                  ? (_isArabic ? 'مفتوح' : 'Live')
                  : (_isArabic ? 'مكتوم' : 'Muted'),
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: live ? KivooTheme.cyanPale : _mutedColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _toggleSpeaker() {
    final enabled = !_isSpeakerOn;
    setState(() => _isSpeakerOn = enabled);
    unawaited(_voiceWebRtc.setSpeakerphone(enabled));
  }

  void _openCoinShop() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            CoinShopScreen(isArabic: _isArabic, isDarkMode: widget.isDarkMode),
      ),
    );
  }

  String get _myUid {
    for (final member in _members) {
      if (member['id']?.toString() == _localSocketId) {
        return (member['uid'] ?? '').toString();
      }
    }
    return '';
  }

  void _sendText(String text) {
    SocketService.voiceRoomAction(
      widget.roomCode,
      'sendMessage',
      data: {'message': text, 'senderName': widget.playerName},
    );
    setState(() {
      _messages.add({
        'senderName': widget.playerName,
        'message': text,
        'isMine': true,
      });
    });
  }

  void _showEmojiSheet() {
    const emojis = [
      '\u{1F602}',
      '\u{1F60D}',
      '\u{1F525}',
      '\u{1F44F}',
      '\u{1F62E}',
      '\u{1F622}',
      '\u{1F621}',
      '\u{1F389}',
      '\u{1F4AF}',
      '\u{1F923}',
      '\u{1F618}',
      '\u{1F60E}',
      '\u{1F914}',
      '\u{1F64C}',
      '\u{1F494}',
      '\u{2728}',
      '\u{26BD}',
      '\u{1F3C6}',
      '\u{1F3AF}',
      '\u{1F3AE}',
      '\u{1F3B5}',
      '\u{2764}\u{FE0F}',
      '\u{1F44D}',
      '\u{1F64F}',
    ];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: widget.isDarkMode
          ? VoicePalette.panelAlt
          : KivooTheme.inkOnDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _tr3(
                    'ابعت إيموجي للغرفة',
                    'أرسل إيموجي للغرفة',
                    'Send an emoji',
                  ),
                  style: TextStyle(
                    color: _textColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: KivooSpacing.md),
                GridView.count(
                  shrinkWrap: true,
                  crossAxisCount: 6,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  children: [
                    for (final emoji in emojis)
                      InkWell(
                        borderRadius: BorderRadius.circular(KivooTheme.rSm),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          _sendText(emoji);
                        },
                        child: Center(
                          child: Text(
                            emoji,
                            style: const TextStyle(fontSize: 26),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static const List<Map<String, Object>> _gifts = [
    {
      'id': 'rose',
      'emoji': '\u{1F339}',
      'eg': 'وردة',
      'sa': 'وردة',
      'en': 'a Rose',
      'price': 10,
    },
    {
      'id': 'heart',
      'emoji': '\u{2764}\u{FE0F}',
      'eg': 'قلب',
      'sa': 'قلب',
      'en': 'a Heart',
      'price': 25,
    },
    {
      'id': 'cake',
      'emoji': '\u{1F382}',
      'eg': 'تورتة',
      'sa': 'كيكة',
      'en': 'a Cake',
      'price': 50,
    },
    {
      'id': 'car',
      'emoji': '\u{1F3CE}\u{FE0F}',
      'eg': 'عربية',
      'sa': 'سيارة',
      'en': 'a Car',
      'price': 100,
    },
    {
      'id': 'plane',
      'emoji': '\u{2708}\u{FE0F}',
      'eg': 'طيارة',
      'sa': 'طيارة',
      'en': 'a Plane',
      'price': 200,
    },
    {
      'id': 'castle',
      'emoji': '\u{1F3F0}',
      'eg': 'قلعة',
      'sa': 'قصر',
      'en': 'a Castle',
      'price': 500,
    },
  ];

  String _giftName(Map<String, Object> gift) =>
      _tr3(gift['eg'] as String, gift['sa'] as String, gift['en'] as String);

  void _showGiftSheet() {
    final others = _members
        .where((m) => m['id']?.toString() != _localSocketId)
        .toList();
    if (others.isEmpty) {
      AppBanner.show(
        context,
        _tr3(
          'استنى حد يدخل الغرفة الأول',
          'انتظر أحد يدخل الغرفة أول',
          'Wait for someone to join first',
        ),
        type: AppBannerType.info,
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: widget.isDarkMode
          ? VoicePalette.panelAlt
          : KivooTheme.inkOnDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _tr3('اختار هدية', 'اختر هدية', 'Pick a gift'),
                  style: TextStyle(
                    color: _textColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: KivooSpacing.md),
                GridView.count(
                  shrinkWrap: true,
                  crossAxisCount: 3,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.5,
                  children: [
                    for (final gift in _gifts)
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          _pickGiftTarget(gift, others);
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            color: KivooTheme.inkOnDark.withValues(alpha: .05),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: KivooTheme.gold.withValues(alpha: .25),
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                gift['emoji'] as String,
                                style: const TextStyle(fontSize: 26),
                              ),
                              const SizedBox(height: KivooSpacing.xs),
                              Text(
                                _giftName(gift),
                                style: TextStyle(
                                  color: _textColor,
                                  fontSize: 12,
                                ),
                              ),
                              Text(
                                '${gift['price']}',
                                style: const TextStyle(
                                  color: KivooTheme.gold,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _pickGiftTarget(
    Map<String, Object> gift,
    List<Map<String, dynamic>> others,
  ) {
    if (others.length == 1) {
      unawaited(_sendGift(gift, others.first));
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: widget.isDarkMode
          ? VoicePalette.panelAlt
          : KivooTheme.inkOnDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _tr3('لمين الهدية؟', 'لمن الهدية؟', 'Send it to whom?'),
                  style: TextStyle(
                    color: _textColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 10),
                for (final member in others)
                  ListTile(
                    leading: UserAvatar(
                      name: _memberName(member),
                      size: 36,
                      background: VoicePalette.cardTeal,
                    ),
                    title: Text(
                      _memberName(member),
                      style: TextStyle(color: _textColor),
                    ),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      unawaited(_sendGift(gift, member));
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _sendGift(
    Map<String, Object> gift,
    Map<String, dynamic> target,
  ) async {
    final uid = _myUid;
    if (uid.isEmpty) return;
    // KIVOO_SECFIX (S1): the price is NEVER taken from the passed-in gift
    // map at face value. The gift must exist in [_gifts] and the price used
    // is the one defined there; anything else — unknown id, a price that
    // does not match the definition, <= 0, or above the most expensive
    // defined gift — is rejected before any balance check or write, so a
    // negative price can never reach FieldValue.increment(-price) and add
    // coins instead of spending them. The cap is derived from [_gifts]
    // (500 for the castle today), not invented here.
    final giftId = (gift['id'] ?? '').toString();
    Map<String, Object>? defined;
    for (final g in _gifts) {
      if (g['id'] == giftId) defined = g;
    }
    final definedPrice =
        defined != null && defined['price'] is num
            ? (defined['price'] as num).toInt()
            : -1;
    final passedPrice = gift['price'] is num ? (gift['price'] as num).toInt() : -1;
    final maxGiftPrice = _gifts.fold<int>(0, (highest, g) {
      final value = g['price'] is num ? (g['price'] as num).toInt() : 0;
      return value > highest ? value : highest;
    });
    if (defined == null ||
        definedPrice <= 0 ||
        passedPrice != definedPrice ||
        definedPrice > maxGiftPrice) {
      if (!mounted) return;
      AppBanner.show(
        context,
        _tr3(
          'الهدية دي سعرها مش سليم',
          'سعر الهدية هذه غير سليم',
          'This gift has an invalid price',
        ),
        type: AppBannerType.error,
      );
      return;
    }
    final targetUid = (target['uid'] ?? '').toString();
    // KIVOO_ECONOMY (S1): the balance check and the debit run in the
    // `sendGift` Cloud Function, inside one server transaction, so the
    // read and the write cannot be split by a second device or a double
    // tap (the old client transaction could be denied by the rules now:
    // `coins` is server-only). The price is the server catalog price for
    // this gift id, 1..500. The receiver gets no coins — a gift is a chat
    // display, exactly as before.
    var insufficient = false;
    var failed = false;
    try {
      final result = await EconomyService.sendGift(
        toUid: targetUid,
        giftId: giftId,
      );
      if (result == null || result['ok'] != true) {
        insufficient = result?['reason'] == 'insufficient';
        failed = !insufficient;
      }
    } catch (_) {
      failed = true;
    }
    if (failed) {
      if (!mounted) return;
      AppBanner.show(
        context,
        _tr3(
          'الهدية ماتبعتتش، جرب تاني',
          'الهدية ما انرسلت، جرب مرة ثانية',
          'Gift failed, try again',
        ),
        type: AppBannerType.error,
      );
      return;
    }
    if (insufficient) {
      if (!mounted) return;
      AppBanner.show(
        context,
        _tr3(
          'الكوينز مش كفاية. العب مهام يومية تاخد كوينز.',
          'الكوينز ما تكفي. العب مهام يومية عشان تكسب كوينز.',
          'Not enough coins. Play daily tasks to earn more.',
        ),
        type: AppBannerType.error,
      );
      return;
    }
    if (!mounted) return;
    final targetName = _memberName(target);
    // Show the validated definition's name/emoji, not the passed-in map's.
    final giftName = _giftName(defined);
    final emoji = defined['emoji'] as String;
    _sendText('\u{1F381}GIFT|${gift['id']}|$emoji|$targetName');
    AppBanner.show(
      context,
      _tr3(
        'بعتت $giftName لـ $targetName',
        'أرسلت $giftName لـ $targetName',
        'You sent $giftName to $targetName',
      ),
      type: AppBannerType.success,
    );
  }

  void _showGiftAnimation(String emoji) {
    final overlay = Overlay.of(context);
    late final OverlayEntry entry;
    entry = OverlayEntry(builder: (context) => _FloatingGift(emoji: emoji));
    overlay.insert(entry);
    Future.delayed(const Duration(milliseconds: 2200), () {
      entry.remove();
    });
  }

  void _showRoomMenuSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: widget.isDarkMode
          ? VoicePalette.panelAlt
          : KivooTheme.inkOnDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) {
        final tools = <Map<String, Object>>[
          {
            'icon': Icons.person_add_alt_1_rounded,
            'label': _tr3('دعوة أصحابك', 'دعوة أصحابك', 'Invite friends'),
            'run': _shareRoomCode,
          },
          {
            'icon': Icons.music_note_rounded,
            'label': _tr3('الموسيقى', 'الموسيقى', 'Music'),
            'run': _showMusicSheet,
          },
          if (_isOwner)
            {
              'icon': Icons.sports_esports_rounded,
              'label': _tr3('ابدأ لعبة', 'ابدأ لعبة', 'Start a game'),
              'run': _chooseRoomGame,
            },
          if (_isOwner)
            {
              'icon': Icons.tune_rounded,
              'label': _tr3('نوع الغرفة', 'نوع الغرفة', 'Room type'),
              'run': _changeRoomType,
            },
          // No reason for the host to report his own room — same rule as
          // the ••• menu.
          if (!_isOwner)
            {
              'icon': Icons.report_gmailerrorred_outlined,
              'label': _tr3('بلاغ عن الغرفة', 'بلاغ عن الغرفة', 'Report room'),
              'run': _reportRoom,
            },
          {
            'icon': Icons.expand_more_rounded,
            'label': _tr3('تصغير الغرفة', 'تصغير الغرفة', 'Minimize'),
            'run': _toggleMinimized,
          },
          {
            'icon': Icons.logout_rounded,
            'label': _tr3('خروج', 'خروج', 'Leave'),
            'run': _leaveRoom,
            'danger': true,
          },
        ];
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: GridView.count(
              shrinkWrap: true,
              crossAxisCount: 4,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.05,
              children: [
                for (final tool in tools)
                  InkWell(
                    borderRadius: BorderRadius.circular(KivooTheme.rMd),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      (tool['run'] as VoidCallback)();
                    },
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: tool['danger'] == true
                              ? KivooTheme.errorAccent.withValues(alpha: .15)
                              : KivooTheme.inkOnDark.withValues(alpha: .07),
                          child: Icon(
                            tool['icon'] as IconData,
                            color: tool['danger'] == true
                                ? KivooTheme.errorAccent
                                : KivooTheme.cyanPale,
                            size: 22,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          tool['label'] as String,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tool['danger'] == true
                                ? KivooTheme.errorAccent
                                : _textColor,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _reportRoom() async {
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final reasons = <String>[
          _tr3(
            'محتوى مسيء أو غير لائق',
            'محتوى مسيء أو غير لائق',
            'Abusive or inappropriate content',
          ),
          _tr3('تحرش أو تنمر', 'تحرش أو تنمر', 'Harassment or bullying'),
          _tr3('غش أو احتيال', 'غش أو احتيال', 'Cheating or scam'),
          _tr3('سبب تاني', 'سبب ثاني', 'Something else'),
        ];
        return SimpleDialog(
          backgroundColor: widget.isDarkMode
              ? VoicePalette.panelAlt
              : KivooTheme.inkOnDark,
          title: Text(
            _tr3('بلاغ عن الغرفة', 'بلاغ عن الغرفة', 'Report room'),
            style: TextStyle(color: _textColor),
          ),
          children: [
            for (final reason in reasons)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, reason),
                child: Text(reason, style: TextStyle(color: _textColor)),
              ),
          ],
        );
      },
    );
    if (reason == null || !mounted) return;
    final uid = _myUid;
    if (uid.isEmpty) return;
    try {
      await FirebaseFirestore.instance
          .collection('reports')
          .add(<String, dynamic>{
            'type': 'room',
            'room_code': widget.roomCode,
            'room_name': widget.roomName,
            'reason': reason,
            'reporter_uid': uid,
            'reporter_name': widget.playerName,
            'created_at': FieldValue.serverTimestamp(),
          });
      if (!mounted) return;
      AppBanner.show(
        context,
        _tr3(
          'وصل البلاغ، شكرًا. صاحب الغرفة مش هيعرف.',
          'وصلنا بلاغك، شكرًا. صاحب الغرفة ما بيدري.',
          'Report sent, thanks. They are not told.',
        ),
        type: AppBannerType.success,
      );
    } catch (_) {
      if (!mounted) return;
      AppBanner.show(
        context,
        _tr3(
          'البلاغ ماتبعتش، جرب تاني',
          'البلاغ ما انرسل، جرب مرة ثانية',
          'Report failed, try again',
        ),
        type: AppBannerType.error,
      );
    }
  }

}

/// A gift emoji that floats up and fades when someone sends a gift.
class _FloatingGift extends StatefulWidget {
  const _FloatingGift({required this.emoji});

  final String emoji;

  @override
  State<_FloatingGift> createState() => _FloatingGiftState();
}

class _FloatingGiftState extends State<_FloatingGift>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  )..forward();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // m35: positioned from this widget's own LayoutBuilder constraints,
    // not raw MediaQuery screen math.
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        return IgnorePointer(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final t = _controller.value;
              return Positioned(
                left: width / 2 - 40,
                bottom: 120 + t * (height * 0.45),
                child: Opacity(
                  opacity: (1 - t).clamp(0.0, 1.0),
                  // M21: the 80px emoji scales down instead of clipping
                  // when the OS text scale is large.
                  child: SizedBox(
                    width: 80,
                    height: 80,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(widget.emoji, style: TextStyle(fontSize: 80)),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

/// The room page keeps the pages below it alive and visible: when the room
/// is minimized it turns transparent except for the floating bubble, so the
/// user can move around the app and still hear the room.
///
/// It cannot extend [MaterialPageRoute]: that route asserts `opaque` is true
/// (a material page is always opaque), so a transparent room threw
/// "'opaque': is not true" while the route was being created and the room
/// never opened. A plain [PageRoute] is allowed to be transparent.
class VoiceRoomRoute<T> extends PageRoute<T> {
  VoiceRoomRoute({required this.builder, super.settings});

  final WidgetBuilder builder;

  @override
  bool get opaque => false;

  @override
  bool get maintainState => true;

  @override
  bool get barrierDismissible => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 260);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 220);

  /// No barrier: while the room is minimized it paints only the floating
  /// bubble, and every other tap has to reach the app underneath. The default
  /// barrier would swallow those taps and leave the app looking frozen.
  @override
  Widget buildModalBarrier() => const SizedBox.shrink();

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return Semantics(
      scopesRoute: true,
      explicitChildNodes: true,
      child: builder(context),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final Animation<double> fade = animation.drive(
      CurveTween(curve: Curves.easeOutCubic),
    );
    return FadeTransition(
      opacity: fade,
      child: SlideTransition(
        position: fade.drive(
          Tween<Offset>(begin: const Offset(0, 0.02), end: Offset.zero),
        ),
        child: child,
      ),
    );
  }
}
