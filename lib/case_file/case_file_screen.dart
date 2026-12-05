import 'dart:async';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import 'case_file_data.dart';
import 'case_file_voice.dart';

/// ملف القضية — the party mystery game.
///
/// The host's phone is the referee: it picks the case, deals a job to every
/// player, decides who is the culprit, runs the clock, counts the votes and
/// reveals the truth. Everything the table needs to agree on lives in one
/// Firestore room document, so the room code the players already share is the
/// only thing they need to be in the same case.
///
/// Privacy: a player's job is written to `roles/{uid}` and only that player
/// can read it (see firestore.rules). The culprit is written to `host/secret`,
/// which only the host can read, and is published into the room document only
/// when the case is over.
class CaseFileScreen extends StatefulWidget {
  final String roomCode;
  final bool isHost;
  final String currentLanguage;
  final bool isDarkMode;
  final String playerName;

  /// When false the caller already carries the audio for this table (the
  /// voice room does), so the game only shows the controls and asks the
  /// caller to flip them.
  final bool ownVoice;
  final bool initialMuted;
  final bool initialSpeakerOn;
  final VoidCallback? onMicPressed;
  final VoidCallback? onSpeakerPressed;

  const CaseFileScreen({
    super.key,
    required this.roomCode,
    this.isHost = false,
    this.currentLanguage = 'العربية',
    this.isDarkMode = true,
    this.playerName = 'لاعب',
    this.ownVoice = true,
    this.initialMuted = false,
    this.initialSpeakerOn = true,
    this.onMicPressed,
    this.onSpeakerPressed,
  });

  @override
  State<CaseFileScreen> createState() => _CaseFileScreenState();
}

class _CaseFileScreenState extends State<CaseFileScreen> {
  static const int clueSeconds = 120;
  static const int finalSeconds = 180;
  static const int minPlayers = 3;
  static const int maxPlayers = 8;

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final List<StreamSubscription<dynamic>> _subs = <StreamSubscription<dynamic>>[];

  String _uid = '';
  String _name = 'لاعب';
  bool _micMuted = false;
  bool _speakerOn = true;
  CaseFileVoice? _voice;
  bool _ready = false;
  bool _leaving = false;
  String _error = '';
  Timer? _ticker;
  bool _autoBusy = false;

  Map<String, dynamic>? _room;
  Map<String, Map<String, dynamic>> _players = <String, Map<String, dynamic>>{};
  Map<String, Map<String, dynamic>> _votes = <String, Map<String, dynamic>>{};
  Map<String, Map<String, dynamic>> _juryVotes = <String, Map<String, dynamic>>{};
  Map<String, dynamic>? _role;
  Map<String, dynamic>? _secret;

  bool get _isAr => widget.currentLanguage != 'English';

  String _t(String ar, String en) => _isAr ? ar : en;

  DocumentReference<Map<String, dynamic>> get _roomRef =>
      _db.collection('case_file_rooms').doc(widget.roomCode);

  @override
  void initState() {
    super.initState();
    // BUG 16 FIX (2026-12-05): entering any game stops the music — see
    // chess_game_screen.dart. Case File is entered from the lobby, the
    // voice room and the Tile Match lobby; stopping here covers every path.
    SoundManager.stopMusic();
    final trimmed = widget.playerName.trim();
    _name = trimmed.isEmpty ? 'لاعب' : trimmed;
    _micMuted = widget.initialMuted;
    _speakerOn = widget.initialSpeakerOn;
    unawaited(_boot());
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      unawaited(_hostAuto());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    final voice = _voice;
    _voice = null;
    if (voice != null) {
      unawaited(voice.dispose());
    }
    for (final sub in _subs) {
      unawaited(sub.cancel());
    }
    super.dispose();
  }

  // ---------------------------------------------------------------- plumbing

  Future<void> _boot() async {
    try {
      User? user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        final cred = await FirebaseAuth.instance.signInAnonymously();
        user = cred.user;
      }
      if (user == null) {
        throw StateError('no user');
      }
      _uid = user.uid;
      final given = widget.playerName.trim();
      if (given.isEmpty || given == 'لاعب' || given == 'Player') {
        String resolved = '';
        try {
          final me = await _db.collection('users').doc(_uid).get();
          resolved = (me.data()?['username'] ?? '').toString().trim();
        } catch (_) {}
        if (resolved.isEmpty) {
          resolved = (user.displayName ?? '').toString().trim();
        }
        if (resolved.isEmpty) {
          final mail = (user.email ?? '').toString().trim();
          if (mail.contains('@')) {
            resolved = mail.split('@').first;
          }
        }
        if (resolved.isNotEmpty) {
          _name = resolved;
        }
      }
      if (widget.isHost) {
        final snap = await _roomRef.get();
        if (!snap.exists) {
          await _roomRef.set(<String, dynamic>{
            'hostUid': _uid,
            'hostName': _name,
            'phase': 'lobby',
            'round': 1,
            'caseIndex': -1,
            'jailed': <String>[],
            'finalists': <String>[],
            'jailUid': '',
            'verdict': '',
            'tie': false,
            'timerEnd': 0,
            'culpritUid': '',
            'createdAt': DateTime.now().millisecondsSinceEpoch,
          });
        }
      }
      var roomSnap = await _roomRef.get();
      var phase = (roomSnap.data()?['phase'] ?? '').toString();
      // Everyone opens this screen the moment the owner starts the game, so a
      // player can arrive before the owner's room doc exists. Wait for it and
      // then join; otherwise the joiner never writes players/{uid} and the
      // table stays at 1 player.
      for (var attempt = 0; attempt < 24 && phase.isEmpty; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        roomSnap = await _roomRef.get();
        phase = (roomSnap.data()?['phase'] ?? '').toString();
      }
      if (phase.isEmpty) {
        // No case open in this room yet.
        if (mounted) {
          setState(() {
            _ready = true;
            _error = _t(
              'مفيش قضية مفتوحة في الغرفة دي. صاحب الغرفة هو اللي يفتحها.',
              'No case is open in this room. The room owner opens it.',
            );
          });
        }
        _listen();
        return;
      }
      if (phase == 'lobby' || _role != null) {
        await _joinRoom();
      }
      unawaited(_startVoice());
      _listen();
      if (mounted) {
        setState(() => _ready = true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _ready = true;
          _error = _t(
            'مش قادر أفتح ملف القضية. جرب تاني.',
            'Could not open the case file. Try again.',
          );
        });
      }
    }
  }

  Future<void> _startVoice() async {
    if (!widget.ownVoice || widget.roomCode.trim().isEmpty || _uid.isEmpty) {
      return;
    }
    final voice = CaseFileVoice(roomCode: widget.roomCode, myUid: _uid);
    _voice = voice;
    voice.setMuted(_micMuted);
    await voice.start();
  }

  void _toggleMic() {
    final next = !_micMuted;
    setState(() => _micMuted = next);
    if (widget.ownVoice) {
      _voice?.setMuted(next);
    } else {
      widget.onMicPressed?.call();
    }
  }

  void _toggleSpeaker() {
    final next = !_speakerOn;
    setState(() => _speakerOn = next);
    if (widget.ownVoice) {
      unawaited(_voice?.setSpeaker(next) ?? Future<void>.value());
    } else {
      widget.onSpeakerPressed?.call();
    }
  }

  Future<void> _joinRoom() async {
    if (_uid.isEmpty) return;
    await _roomRef.collection('players').doc(_uid).set(<String, dynamic>{
      'name': _name,
      'joined': DateTime.now().millisecondsSinceEpoch,
    }, SetOptions(merge: true));
  }

  bool _roomGoneShown = false;

  void _roomGone() {
    if (_roomGoneShown || _leaving) return;
    _roomGoneShown = true;
    final ctx = context;
    final messenger = ScaffoldMessenger.maybeOf(ctx);
    if (messenger != null) {
      messenger.showSnackBar(const SnackBar(
        content: Text('The host closed the room'),
        duration: Duration(seconds: 4),
      ));
    }
    Navigator.of(ctx).pop();
  }

  void _listen() {
    _subs.add(_roomRef.snapshots().listen((snap) {
      if (!mounted) return;
      if (!snap.exists) {
        _roomGone();
        return;
      }
      setState(() => _room = snap.data());
    }, onError: (Object _) {}));
    _subs.add(_roomRef.collection('players').snapshots().listen((snap) {
      final next = <String, Map<String, dynamic>>{};
      for (final doc in snap.docs) {
        next[doc.id] = doc.data();
      }
      if (mounted) setState(() => _players = next);
    }, onError: (Object _) {}));
    _subs.add(_roomRef.collection('votes').snapshots().listen((snap) {
      final next = <String, Map<String, dynamic>>{};
      for (final doc in snap.docs) {
        next[doc.id] = doc.data();
      }
      if (mounted) setState(() => _votes = next);
    }, onError: (Object _) {}));
    _subs.add(_roomRef.collection('jury_votes').snapshots().listen((snap) {
      final next = <String, Map<String, dynamic>>{};
      for (final doc in snap.docs) {
        next[doc.id] = doc.data();
      }
      if (mounted) setState(() => _juryVotes = next);
    }, onError: (Object _) {}));
    if (_uid.isNotEmpty) {
      _subs.add(_roomRef.collection('roles').doc(_uid).snapshots().listen((snap) {
        if (!mounted) return;
        setState(() => _role = snap.data());
      }, onError: (Object _) {}));
    }
    if (widget.isHost) {
      _subs.add(_roomRef.collection('host').doc('secret').snapshots().listen((snap) {
        if (!mounted) return;
        setState(() => _secret = snap.data());
      }, onError: (Object _) {}));
    }
  }

  // ------------------------------------------------------------------- reads

  String get _phase => (_room?['phase'] ?? 'lobby').toString();
  int get _round => (_room?['round'] as num?)?.toInt() ?? 1;
  int get _caseIndex => (_room?['caseIndex'] as num?)?.toInt() ?? -1;
  String get _jailUid => (_room?['jailUid'] ?? '').toString();
  String get _verdict => (_room?['verdict'] ?? '').toString();
  int get _timerEnd => (_room?['timerEnd'] as num?)?.toInt() ?? 0;
  bool get _tie => _room?['tie'] == true;
  bool get _isHost => (_room?['hostUid']?.toString() ?? '') == _uid && _uid.isNotEmpty;

  CaseFileCase? get _caseFile {
    if (_caseIndex < 0 || _caseIndex >= kCaseFiles.length) return null;
    return kCaseFiles[_caseIndex];
  }

  List<String> get _jailed {
    final raw = _room?['jailed'];
    if (raw is List) {
      return raw.map((e) => e.toString()).toList();
    }
    return <String>[];
  }

  List<String> get _finalists {
    final raw = _room?['finalists'];
    if (raw is List) {
      return raw.map((e) => e.toString()).toList();
    }
    return <String>[];
  }

  List<String> get _alive => _players.keys.where((u) => !_jailed.contains(u)).toList();

  String _nameOf(String uid) {
    if (uid == _uid) return _t('إنت', 'You');
    final p = _players[uid];
    if (p == null) return _t('لاعب', 'Player');
    final n = (p['name'] ?? '').toString().trim();
    return n.isEmpty ? _t('لاعب', 'Player') : n;
  }

  bool get _iAmJailed => _jailed.contains(_uid);

  bool get _iAmFinalist => _finalists.contains(_uid);

  int get _votesForRound {
    var count = 0;
    for (final entry in _votes.entries) {
      if ((entry.value['round'] as num?)?.toInt() != _round) continue;
      if (_jailed.contains(entry.key)) continue;
      count++;
    }
    return count;
  }

  String get _myVoteTarget {
    final mine = _votes[_uid];
    if (mine == null) return '';
    if ((mine['round'] as num?)?.toInt() != _round) return '';
    return (mine['target'] ?? '').toString();
  }

  int get _remaining {
    final end = _timerEnd;
    if (end <= 0) return 0;
    final left = end - DateTime.now().millisecondsSinceEpoch;
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  // ------------------------------------------------------------ host actions

  Future<void> _startCase() async {
    if (!_isHost || _players.length < minPlayers) return;
    final uids = _players.keys.toList();
    final rnd = math.Random();
    final caseIdx = rnd.nextInt(kCaseFiles.length);
    final culprit = uids[rnd.nextInt(uids.length)];
    final picked = kCaseFiles[caseIdx];
    final jobs = List<CaseJob>.from(picked.jobs)..shuffle(rnd);
    final batch = _db.batch();
    for (var i = 0; i < uids.length; i++) {
      final job = jobs[i % jobs.length];
      batch.set(_roomRef.collection('roles').doc(uids[i]), <String, dynamic>{
        'jobAr': job.ar,
        'jobEn': job.en,
        'meansAr': job.meansAr,
        'meansEn': job.meansEn,
        'isCulprit': uids[i] == culprit,
        'name': (_players[uids[i]]?['name'] ?? '').toString(),
      });
    }
    for (final key in _votes.keys) {
      batch.delete(_roomRef.collection('votes').doc(key));
    }
    for (final key in _juryVotes.keys) {
      batch.delete(_roomRef.collection('jury_votes').doc(key));
    }
    batch.set(_roomRef.collection('host').doc('secret'), <String, dynamic>{
      'culpritUid': culprit,
    });
    batch.update(_roomRef, <String, dynamic>{
      'phase': 'reveal',
      'caseIndex': caseIdx,
      'round': 1,
      'jailed': <String>[],
      'finalists': <String>[],
      'jailUid': '',
      'verdict': '',
      'tie': false,
      'timerEnd': 0,
      'culpritUid': '',
      'startedAt': DateTime.now().millisecondsSinceEpoch,
    });
    await batch.commit();
  }

  Future<void> _showClue(int round) async {
    if (!_isHost) return;
    await _roomRef.update(<String, dynamic>{
      'phase': 'clue',
      'round': round,
      'timerEnd': DateTime.now().millisecondsSinceEpoch + clueSeconds * 1000,
    });
  }

  Future<void> _openVoting() async {
    if (!_isHost) return;
    await _roomRef.update(<String, dynamic>{'phase': 'vote', 'timerEnd': 0});
  }

  Future<void> _openJury() async {
    if (!_isHost) return;
    await _roomRef.update(<String, dynamic>{'phase': 'jury', 'timerEnd': 0});
  }

  String get _culpritUid {
    final fromSecret = (_secret?['culpritUid'] ?? '').toString();
    if (fromSecret.isNotEmpty) return fromSecret;
    return (_room?['culpritUid'] ?? '').toString();
  }

  Future<void> _tallyVotes() async {
    if (!_isHost) return;
    final alive = _alive;
    final counts = <String, int>{};
    for (final entry in _votes.entries) {
      if (!alive.contains(entry.key)) continue;
      if ((entry.value['round'] as num?)?.toInt() != _round) continue;
      final target = (entry.value['target'] ?? '').toString();
      if (target.isEmpty) continue;
      counts[target] = (counts[target] ?? 0) + 1;
    }
    if (counts.isEmpty) return;
    final top = counts.values.reduce(math.max);
    final leaders = counts.entries.where((e) => e.value == top).map((e) => e.key).toList();
    final culprit = _culpritUid;

    if (leaders.length != 1) {
      // A tie jails nobody. On the last clue the case closes without a result.
      if (_round >= 3) {
        await _roomRef.update(<String, dynamic>{
          'phase': 'result',
          'tie': true,
          'jailUid': '',
          'verdict': 'tie',
          'timerEnd': 0,
          'culpritUid': culprit,
        });
        return;
      }
      await _roomRef.update(<String, dynamic>{
        'phase': 'clue',
        'round': _round + 1,
        'tie': true,
        'jailUid': '',
        'timerEnd': DateTime.now().millisecondsSinceEpoch + clueSeconds * 1000,
      });
      return;
    }

    final jailed = leaders.first;
    final nextJailed = List<String>.from(_jailed)..add(jailed);
    if (jailed == culprit && culprit.isNotEmpty) {
      await _roomRef.update(<String, dynamic>{
        'phase': 'result',
        'jailed': nextJailed,
        'jailUid': jailed,
        'tie': false,
        'verdict': 'players',
        'timerEnd': 0,
        'culpritUid': culprit,
      });
      return;
    }
    final stillIn = _players.keys.where((u) => !nextJailed.contains(u)).toList();
    if (stillIn.length <= 2 || _round >= 3) {
      await _roomRef.update(<String, dynamic>{
        'phase': 'final',
        'jailed': nextJailed,
        'jailUid': jailed,
        'finalists': stillIn.take(2).toList(),
        'tie': false,
        'timerEnd': DateTime.now().millisecondsSinceEpoch + finalSeconds * 1000,
      });
      return;
    }
    await _roomRef.update(<String, dynamic>{
      'phase': 'clue',
      'round': _round + 1,
      'jailed': nextJailed,
      'jailUid': jailed,
      'tie': false,
      'timerEnd': DateTime.now().millisecondsSinceEpoch + clueSeconds * 1000,
    });
  }

  Future<void> _tallyJury() async {
    if (!_isHost) return;
    final counts = <String, int>{};
    for (final entry in _juryVotes.entries) {
      final target = (entry.value['target'] ?? '').toString();
      if (target.isEmpty) continue;
      counts[target] = (counts[target] ?? 0) + 1;
    }
    if (counts.isEmpty) return;
    final top = counts.values.reduce(math.max);
    final leaders = counts.entries.where((e) => e.value == top).map((e) => e.key).toList();
    final culprit = _culpritUid;
    final picked = leaders.length == 1 ? leaders.first : '';
    final verdict = (picked.isNotEmpty && picked == culprit) ? 'players' : 'culprit';
    await _roomRef.update(<String, dynamic>{
      'phase': 'result',
      'verdict': verdict,
      'timerEnd': 0,
      'culpritUid': culprit,
    });
  }

  /// Runs on the host's phone only: moves the game on when the clock runs out
  /// or when everybody has voted.
  Future<void> _hostAuto() async {
    if (!_isHost || _autoBusy || _room == null) return;
    if (_phase == 'clue' && _timerEnd > 0 && _remaining == 0) {
      _autoBusy = true;
      try {
        await _openVoting();
      } finally {
        _autoBusy = false;
      }
      return;
    }
    if (_phase == 'vote') {
      final alive = _alive;
      if (alive.isEmpty) return;
      if (_votesForRound >= alive.length) {
        _autoBusy = true;
        try {
          await _tallyVotes();
        } finally {
          _autoBusy = false;
        }
      }
      return;
    }
    if (_phase == 'jury') {
      final jury = _jailed;
      if (jury.isEmpty) return;
      final voted = _juryVotes.keys.where(jury.contains).length;
      if (voted >= jury.length) {
        _autoBusy = true;
        try {
          await _tallyJury();
        } finally {
          _autoBusy = false;
        }
      }
    }
  }

  Future<void> _castVote(String target) async {
    if (_uid.isEmpty || target.isEmpty) return;
    await _roomRef.collection('votes').doc(_uid).set(<String, dynamic>{
      'target': target,
      'round': _round,
      'at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> _castJuryVote(String target) async {
    if (_uid.isEmpty || target.isEmpty) return;
    await _roomRef.collection('jury_votes').doc(_uid).set(<String, dynamic>{
      'target': target,
      'at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> _backToLobby() async {
    if (!_isHost) return;
    final batch = _db.batch();
    for (final key in _votes.keys) {
      batch.delete(_roomRef.collection('votes').doc(key));
    }
    for (final key in _juryVotes.keys) {
      batch.delete(_roomRef.collection('jury_votes').doc(key));
    }
    for (final key in _players.keys) {
      batch.delete(_roomRef.collection('roles').doc(key));
    }
    batch.update(_roomRef, <String, dynamic>{
      'phase': 'lobby',
      'caseIndex': -1,
      'round': 1,
      'jailed': <String>[],
      'finalists': <String>[],
      'jailUid': '',
      'verdict': '',
      'tie': false,
      'timerEnd': 0,
      'culpritUid': '',
    });
    await batch.commit();
  }

  /// The room document is temporary: it is deleted when the host leaves, so
  /// nothing about the case stays behind in Firestore.
  Future<void> _closeRoom() async {
    if (!_isHost) return;
    try {
      final batch = _db.batch();
      for (final key in _votes.keys) {
        batch.delete(_roomRef.collection('votes').doc(key));
      }
      for (final key in _juryVotes.keys) {
        batch.delete(_roomRef.collection('jury_votes').doc(key));
      }
      for (final key in _players.keys) {
        batch.delete(_roomRef.collection('roles').doc(key));
        batch.delete(_roomRef.collection('players').doc(key));
      }
      batch.delete(_roomRef.collection('host').doc('secret'));
      await batch.commit();
      await _roomRef.delete();
    } catch (_) {
      // Best effort: the room is temporary either way.
    }
  }

  Future<void> _leave() async {
    if (_leaving) return;
    if (_isHost && _phase != 'lobby' && _phase != 'result') {
      final sure = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: _panel,
          title: Text(_t('تقفل القضية؟', 'Close the case?'), style: TextStyle(color: _ink)),
          content: Text(
            _t('لو خرجت، القضية بتتقفل على كل اللاعبين.',
                'If you leave, the case closes for every player.'),
            style: TextStyle(color: _ink),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(_t('أكمل', 'Stay')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(_t('اخرج', 'Leave'), style: const TextStyle(color: KivooTheme.error)),
            ),
          ],
        ),
      );
      if (sure != true) return;
    }
    _leaving = true;
    try {
      if (!_isHost) {
        await _roomRef.collection('players').doc(_uid).delete();
      }
    } catch (_) {
      // Best effort: a leave must never be blocked by Firestore.
    }
    await _closeRoom();
    if (mounted) Navigator.of(context).pop();
  }

  // --------------------------------------------------------------- painting

  bool get _dark => widget.isDarkMode;

  Color get _ink => KivooTheme.ink(_dark);
  Color get _muted => KivooTheme.mutedFor(_dark);
  Color get _panel => _dark ? KivooTheme.panelDark : KivooTheme.glassBg;
  Color get _line => _dark ? Colors.white.withValues(alpha: 0.10) : Colors.black.withValues(alpha: 0.08);
  Color get _accent => KivooTheme.accent(_dark);

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _isAr ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: KivooTheme.backgroundFor(_dark),
        body: SafeArea(
          child: Column(
            children: <Widget>[
              _header(),
              Expanded(child: _body()),
              _footer(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() {
    final title = _caseFile == null ? _t('ملف القضية', 'Case File') : (_isAr ? _caseFile!.titleAr : _caseFile!.titleEn);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
      child: Row(
        children: <Widget>[
          IconButton(
            onPressed: () => unawaited(_leave()),
            icon: Icon(Icons.close_rounded, color: _ink),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _t('ملف القضية', 'Case File'),
                  style: KivooTheme.labelStyle.copyWith(color: _accent, letterSpacing: 1.2),
                ),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KivooTheme.titleSmallStyle.copyWith(color: _ink),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: _t('المايك', 'Microphone'),
            onPressed: _toggleMic,
            icon: Icon(
              _micMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
              color: _micMuted ? KivooTheme.errorAlt : _ink,
            ),
          ),
          IconButton(
            tooltip: _t('السماعة', 'Speaker'),
            onPressed: _toggleSpeaker,
            icon: Icon(
              _speakerOn ? Icons.volume_up_rounded : Icons.volume_off_rounded,
              color: _speakerOn ? _ink : _muted,
            ),
          ),
          if (_phase == 'clue' || _phase == 'vote' || _phase == 'reveal')
            _chip(_t('دليل $_round من 3', 'Clue $_round of 3'), _accent),
        ],
      ),
    );
  }

  Widget _chip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        text,
        style: KivooTheme.captionStyle.copyWith(color: color, fontWeight: FontWeight.w900),
      ),
    );
  }

  Widget _card(Widget child, {EdgeInsets? pad, Color? border}) {
    return Container(
      width: double.infinity,
      padding: pad ?? const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        border: Border.all(color: border ?? _line),
      ),
      child: child,
    );
  }

  Widget _bigButton(String label, VoidCallback? onTap, {Color? color, IconData? icon}) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: onTap,
        icon: Icon(icon ?? Icons.play_arrow_rounded, size: 20),
        label: Text(label, style: const TextStyle(fontWeight: FontWeight.w900)),
        style: FilledButton.styleFrom(
          backgroundColor: color ?? KivooTheme.cyanBright,
          foregroundColor: KivooTheme.tealInk,
          disabledBackgroundColor: _muted.withValues(alpha: 0.25),
          disabledForegroundColor: _muted,
          minimumSize: const Size.fromHeight(50),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(KivooTheme.rMd)),
        ),
      ),
    );
  }

  Widget _waiting(String text) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: KivooTheme.bodyStyle.copyWith(color: _muted),
        ),
      ),
    );
  }

  Widget _countdown() {
    final left = _remaining;
    final mm = (left ~/ 60).toString().padLeft(2, '0');
    final ss = (left % 60).toString().padLeft(2, '0');
    final urgent = left <= 15;
    return _chip(
      '$mm:$ss',
      urgent ? KivooTheme.error : KivooTheme.gold,
    );
  }

  Widget _playerTile(String uid, {Widget? trailing, VoidCallback? onTap, bool selected = false, bool crossed = false}) {
    final isMe = uid == _uid;
    final name = _players[uid]?['name']?.toString().trim();
    final label = (name == null || name.isEmpty) ? _t('لاعب', 'Player') : name;
    final initial = label.substring(0, 1).toUpperCase();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KivooTheme.rMd),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? _accent.withValues(alpha: 0.16) : _panel,
            borderRadius: BorderRadius.circular(KivooTheme.rMd),
            border: Border.all(color: selected ? _accent : _line),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (crossed ? _muted : _accent).withValues(alpha: 0.18),
                ),
                child: Text(initial, style: KivooTheme.bodyStyle.copyWith(color: crossed ? _muted : _accent, fontWeight: FontWeight.w900)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isMe ? '$label ${_t('(إنت)', '(you)')}' : label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: KivooTheme.bodyStyle.copyWith(
                    color: crossed ? _muted : _ink,
                    decoration: crossed ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
              if (crossed) Icon(Icons.lock_rounded, size: 16, color: _muted),
              if (trailing != null) trailing,
            ],
          ),
        ),
      ),
    );
  }

  Widget _body() {
    if (!_ready) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_room == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(Icons.folder_off_rounded, size: 42, color: _muted),
              const SizedBox(height: 12),
              Text(
                _error.isEmpty ? _t('القضية اتقفلت', 'The case is closed') : _error,
                textAlign: TextAlign.center,
                style: KivooTheme.bodyStyle.copyWith(color: _muted),
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(_t('ارجع للغرفة', 'Back to the room')),
              ),
            ],
          ),
        ),
      );
    }
    switch (_phase) {
      case 'reveal':
        return _revealBody();
      case 'clue':
        return _clueBody();
      case 'vote':
        return _voteBody();
      case 'final':
        return _finalBody();
      case 'jury':
        return _juryBody();
      case 'result':
        return _resultBody();
      default:
        return _lobbyBody();
    }
  }

  Widget _lobbyBody() {
    final count = _players.length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
      children: <Widget>[
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Icon(Icons.folder_shared_rounded, color: KivooTheme.gold),
                  const SizedBox(width: 8),
                  Text(_t('قضية جديدة', 'A new case'), style: KivooTheme.titleSmallStyle.copyWith(color: _ink)),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                _t(
                  'كل واحد هياخد ملف بشغلانة. واحد فيكم هو اللي عمل الجريمة، والباقي بيحققوا. '
                      'بعد كل دليل بتصوّتوا مع بعض، واللي الأغلبية تختاره بيخرج من القضية. '
                      'لو الحرامي خرج، إنتو كسبتوا.',
                  'Everyone gets a job file. One of you did it and the rest investigate. '
                      'After each clue you all vote at the same time, and the player with the most votes is out. '
                      'If the culprit goes out, the table wins.',
                ),
                style: KivooTheme.bodySmallStyle.copyWith(color: _muted, height: 1.6),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  _chip(_t('من 3 لـ 8 لاعبين', '3 to 8 players'), KivooTheme.violetSoft),
                  const SizedBox(width: 8),
                  _chip(_t('3 أدلة', '3 clues'), KivooTheme.cyanPale),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: <Widget>[
              Text(_t('اللاعبين', 'Players'), style: KivooTheme.bodyStyle.copyWith(color: _ink)),
              const Spacer(),
              Text('$count/$maxPlayers', style: KivooTheme.captionStyle.copyWith(color: _muted)),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (count == 0) _waiting(_t('مستنيين اللاعبين يدخلوا', 'Waiting for players')),
        for (final uid in _players.keys) _playerTile(uid),
        if (_isHost && count < minPlayers)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              _t('محتاج $minPlayers لاعبين على الأقل عشان تبدأ.', 'You need at least $minPlayers players to start.'),
              textAlign: TextAlign.center,
              style: KivooTheme.captionStyle.copyWith(color: KivooTheme.gold),
            ),
          ),
      ],
    );
  }

  Widget _revealBody() {
    final role = _role;
    final picked = _caseFile;
    if (role == null || picked == null) {
      return _waiting(_t('بنجهّز ملفك...', 'Dealing your file...'));
    }
    final job = _isAr ? role['jobAr'] : role['jobEn'];
    final means = _isAr ? role['meansAr'] : role['meansEn'];
    final culprit = role['isCulprit'] == true;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
      children: <Widget>[
        _card(
          border: culprit ? KivooTheme.error.withValues(alpha: 0.6) : KivooTheme.success.withValues(alpha: 0.5),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(_t('ملفك السري', 'Your secret file'), style: KivooTheme.labelStyle.copyWith(color: _muted)),
              const SizedBox(height: 6),
              Text(
                (job ?? '').toString(),
                style: KivooTheme.titleStyle.copyWith(color: _ink, fontSize: 24),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: (culprit ? KivooTheme.error : KivooTheme.success).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  culprit ? _t('إنت اللي عملتها', 'You did it') : _t('إنت بريء', 'You are innocent'),
                  style: KivooTheme.captionStyle.copyWith(
                    color: culprit ? KivooTheme.errorAlt : KivooTheme.successMint,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              if (culprit) ...<Widget>[
                const SizedBox(height: 12),
                Text(
                  _t('إزاي تعملها بشغلانتك دي:', 'How your job could have done it:'),
                  style: KivooTheme.captionStyle.copyWith(color: _muted),
                ),
                const SizedBox(height: 4),
                Text((means ?? '').toString(), style: KivooTheme.bodySmallStyle.copyWith(color: _ink, height: 1.6)),
                const SizedBox(height: 10),
                Text(
                  _t('دافع عن نفسك من غير ما حد يشك فيك، وصوّت معاهم على حد تاني.',
                      'Bluff your way out and vote with the table against someone else.'),
                  style: KivooTheme.captionStyle.copyWith(color: KivooTheme.gold, height: 1.5),
                ),
              ] else ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  _t('اسمع الأدلة، وشوف مين فيكم بيكدب.', 'Listen to the clues and spot the liar.'),
                  style: KivooTheme.captionStyle.copyWith(color: _muted),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(_isAr ? picked.titleAr : picked.titleEn, style: KivooTheme.titleSmallStyle.copyWith(color: _ink)),
              const SizedBox(height: 6),
              Text(
                '${_t('المجني عليه', 'Victim')}: ${_isAr ? picked.victimAr : picked.victimEn} · ${_isAr ? picked.placeAr : picked.placeEn}',
                style: KivooTheme.captionStyle.copyWith(color: _muted),
              ),
              const SizedBox(height: 10),
              Text(_isAr ? picked.storyAr : picked.storyEn, style: KivooTheme.bodySmallStyle.copyWith(color: _ink, height: 1.7)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _jailBanner() {
    if (_jailUid.isEmpty && !_tie) return const SizedBox.shrink();
    final text = _tie
        ? _t('التصويت اتعادل، محدش خرج من القضية.', 'The vote tied, nobody is out.')
        : _t('${_nameOf(_jailUid)} خرج من القضية.', '${_nameOf(_jailUid)} is out of the case.');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: _card(
        Row(
          children: <Widget>[
            Icon(_tie ? Icons.balance_rounded : Icons.gavel_rounded, color: KivooTheme.gold, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: KivooTheme.bodySmallStyle.copyWith(color: _ink))),
          ],
        ),
        pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: KivooTheme.gold.withValues(alpha: 0.45),
      ),
    );
  }

  Widget _clueBody() {
    final picked = _caseFile;
    if (picked == null) return _waiting(_t('بنجهّز الدليل...', 'Preparing the clue...'));
    final idx = (_round - 1).clamp(0, picked.clues.length - 1);
    final clue = picked.clues[idx];
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
      children: <Widget>[
        _jailBanner(),
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  _chip(_t('الدليل ${idx + 1}', 'Clue ${idx + 1}'), KivooTheme.cyanPale),
                  const Spacer(),
                  _countdown(),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                _isAr ? clue.ar : clue.en,
                style: KivooTheme.bodyStyle.copyWith(color: _ink, height: 1.8, fontSize: 16),
              ),
            ],
          ),
          border: KivooTheme.cyanPale.withValues(alpha: 0.45),
        ),
        const SizedBox(height: 12),
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(_isAr ? picked.titleAr : picked.titleEn, style: KivooTheme.bodyStyle.copyWith(color: _ink)),
              const SizedBox(height: 6),
              Text(_isAr ? picked.storyAr : picked.storyEn, style: KivooTheme.captionStyle.copyWith(color: _muted, height: 1.6)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(_t('اللي لسه في القضية', 'Still in the case'), style: KivooTheme.captionStyle.copyWith(color: _muted)),
        const SizedBox(height: 8),
        for (final uid in _players.keys) _playerTile(uid, crossed: _jailed.contains(uid)),
      ],
    );
  }

  Widget _voteBody() {
    final targets = _alive.where((u) => u != _uid).toList();
    final mine = _myVoteTarget;
    final aliveCount = _alive.length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
      children: <Widget>[
        _jailBanner(),
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(_t('مين اللي عملها؟', 'Who did it?'), style: KivooTheme.titleSmallStyle.copyWith(color: _ink)),
              const SizedBox(height: 6),
              Text(
                _t('اختار واحد وصوّت. كل الناس بتصوّت في نفس الوقت، ومحدش بيشوف صوت التاني غير بعد الحساب.',
                    'Pick one and vote. Everyone votes at the same time; nobody sees the tally until it is counted.'),
                style: KivooTheme.captionStyle.copyWith(color: _muted, height: 1.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (mine.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _card(
              Row(
                children: <Widget>[
                  const Icon(Icons.check_circle_rounded, color: KivooTheme.successMint, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _t('صوتك لـ ${_nameOf(mine)}. مستنيين الباقي.', 'Your vote is on ${_nameOf(mine)}. Waiting for the rest.'),
                      style: KivooTheme.bodySmallStyle.copyWith(color: _ink),
                    ),
                  ),
                ],
              ),
              pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              border: KivooTheme.success.withValues(alpha: 0.4),
            ),
          ),
        for (final uid in targets)
          _playerTile(
            uid,
            selected: mine == uid,
            onTap: () => unawaited(_castVote(uid)),
            trailing: mine == uid ? Icon(Icons.how_to_vote_rounded, color: _accent, size: 18) : null,
          ),
        const SizedBox(height: 8),
        Text(
          _t('$_votesForRound من $aliveCount صوّتوا', '$_votesForRound of $aliveCount voted'),
          textAlign: TextAlign.center,
          style: KivooTheme.captionStyle.copyWith(color: _muted),
        ),
      ],
    );
  }

  Widget _finalBody() {
    final picked = _caseFile;
    final role = _role;
    final names = _finalists.map(_nameOf).join(' ${_t('و', 'and')} ');
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
      children: <Widget>[
        _jailBanner(),
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  _chip(_t('المرحلة الأخيرة', 'Final round'), KivooTheme.gold),
                  const Spacer(),
                  _countdown(),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                _t('آخر اتنين في القضية: $names', 'The last two in the case: $names'),
                style: KivooTheme.bodyStyle.copyWith(color: _ink, height: 1.6),
              ),
              const SizedBox(height: 8),
              Text(
                _t('كل واحد فيهم يدافع عن نفسه. اللي خرجوا هما لجنة التحكيم، وبعدين بيصوّتوا.',
                    'Each of them defends themselves, then the players who are already out vote as the jury.'),
                style: KivooTheme.captionStyle.copyWith(color: _muted, height: 1.5),
              ),
            ],
          ),
          border: KivooTheme.gold.withValues(alpha: 0.45),
        ),
        if (_iAmFinalist && role != null && picked != null) ...<Widget>[
          const SizedBox(height: 12),
          _card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(_t('دفاعك', 'Your defence'), style: KivooTheme.labelStyle.copyWith(color: _muted)),
                const SizedBox(height: 6),
                Text((_isAr ? (role['jobAr'] ?? '') : (role['jobEn'] ?? '')).toString(), style: KivooTheme.titleSmallStyle.copyWith(color: _ink)),
                const SizedBox(height: 8),
                Text(
                  _t('إنت في آخر جولة. دافع عن نفسك بصوت عالي، وخلّي لجنة التحكيم تشك في اللي واقف جنبك.',
                      'You are in the final. Speak up and make the jury doubt the other one.'),
                  style: KivooTheme.bodySmallStyle.copyWith(color: _ink, height: 1.6),
                ),
                if (role['isCulprit'] == true) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    _t('فكراك: إنت اللي عملتها. ${(role['meansAr'] ?? '').toString()}',
                        'Remember: you did it. ${(role['meansEn'] ?? '').toString()}'),
                    style: KivooTheme.captionStyle.copyWith(color: KivooTheme.errorAlt, height: 1.5),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        Text(_t('لجنة التحكيم', 'The jury'), style: KivooTheme.captionStyle.copyWith(color: _muted)),
        const SizedBox(height: 8),
        for (final uid in _jailed) _playerTile(uid, crossed: true),
        if (_jailed.isEmpty)
          Text(_t('مفيش حد برة القضية لسه.', 'Nobody is out yet.'), style: KivooTheme.captionStyle.copyWith(color: _muted)),
      ],
    );
  }

  Widget _juryBody() {
    final isJury = _iAmJailed;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
      children: <Widget>[
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(_t('لجنة التحكيم بتصوّت', 'The jury is voting'), style: KivooTheme.titleSmallStyle.copyWith(color: _ink)),
              const SizedBox(height: 6),
              Text(
                isJury
                    ? _t('إنت برة القضية، وصوتك هو اللي بيحكم. اختار مين فيهم الحرامي.',
                        'You are out of the case, and your vote decides. Pick the culprit.')
                    : _t('اللي خرجوا من القضية بيصوّتوا دلوقتي.', 'The players who are out are voting now.'),
                style: KivooTheme.captionStyle.copyWith(color: _muted, height: 1.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final uid in _finalists)
          _playerTile(
            uid,
            selected: (_juryVotes[_uid]?['target'] ?? '') == uid,
            onTap: isJury ? () => unawaited(_castJuryVote(uid)) : null,
            trailing: isJury ? const Icon(Icons.how_to_vote_rounded, size: 18) : null,
          ),
        const SizedBox(height: 8),
        Text(
          _t('${_juryVotes.keys.where(_jailed.contains).length} من ${_jailed.length} صوّتوا',
              '${_juryVotes.keys.where(_jailed.contains).length} of ${_jailed.length} voted'),
          textAlign: TextAlign.center,
          style: KivooTheme.captionStyle.copyWith(color: _muted),
        ),
      ],
    );
  }

  Widget _resultBody() {
    final picked = _caseFile;
    final culprit = _culpritUid;
    final playersWon = _verdict == 'players';
    final tieCase = _verdict == 'tie';
    final headline = tieCase
        ? _t('التحقيق اتقفل من غير نتيجة', 'The case closed with no verdict')
        : playersWon
            ? _t('إنتو كسبتوا القضية', 'The table cracked the case')
            : _t('الحرامي كسب', 'The culprit got away');
    final color = tieCase ? KivooTheme.gold : (playersWon ? KivooTheme.successMint : KivooTheme.errorAlt);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 20),
      children: <Widget>[
        _card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(tieCase ? Icons.balance_rounded : (playersWon ? Icons.emoji_events_rounded : Icons.theater_comedy_rounded),
                  color: color, size: 34),
              const SizedBox(height: 10),
              Text(headline, style: KivooTheme.titleSmallStyle.copyWith(color: color)),
              if (culprit.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _t('اللي عملها: ${_nameOf(culprit)}', 'The culprit: ${_nameOf(culprit)}'),
                  style: KivooTheme.bodyStyle.copyWith(color: _ink),
                ),
              ],
            ],
          ),
          border: color.withValues(alpha: 0.5),
        ),
        const SizedBox(height: 12),
        if (picked != null)
          _card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(_t('الحقيقة الكاملة', 'What really happened'), style: KivooTheme.labelStyle.copyWith(color: _muted)),
                const SizedBox(height: 8),
                Text(_isAr ? picked.solutionAr : picked.solutionEn, style: KivooTheme.bodySmallStyle.copyWith(color: _ink, height: 1.8)),
              ],
            ),
          ),
        const SizedBox(height: 14),
        Text(_t('الملفات', 'The files'), style: KivooTheme.captionStyle.copyWith(color: _muted)),
        const SizedBox(height: 8),
        for (final uid in _players.keys) _playerTile(uid, crossed: _jailed.contains(uid)),
      ],
    );
  }

  Widget _footer() {
    if (!_ready || _room == null) return const SizedBox.shrink();
    final host = _isHost;
    Widget child;
    switch (_phase) {
      case 'reveal':
        child = host
            ? _bigButton(_t('يلا نشوف أول دليل', 'Show the first clue'), () => unawaited(_showClue(1)))
            : _waiting(_t('مستنيين صاحب الغرفة', 'Waiting for the host'));
        break;
      case 'clue':
        child = host
            ? _bigButton(_t('يلا نصوّت', 'Open the vote'), () => unawaited(_openVoting()), icon: Icons.how_to_vote_rounded)
            : _waiting(_t('اقرا الدليل كويس', 'Read the clue carefully'));
        break;
      case 'vote':
        child = host
            ? _bigButton(_t('احسب الأصوات', 'Count the votes'), () => unawaited(_tallyVotes()), icon: Icons.calculate_rounded)
            : _waiting(_t('صوّت وبعدين استنى الباقي', 'Vote, then wait for the rest'));
        break;
      case 'final':
        child = host
            ? _bigButton(_t('يلا نصوّت', 'Open the jury vote'), () => unawaited(_openJury()), icon: Icons.gavel_rounded)
            : _waiting(_t('الدفاع شغال', 'The defence is on'));
        break;
      case 'jury':
        child = host
            ? _bigButton(_t('احسب صوت اللجنة', 'Count the jury vote'), () => unawaited(_tallyJury()), icon: Icons.calculate_rounded)
            : _waiting(_t('لجنة التحكيم بتصوّت', 'The jury is voting'));
        break;
      case 'result':
        child = host
            ? _bigButton(_t('قضية تانية', 'Another case'), () => unawaited(_backToLobby()), icon: Icons.refresh_rounded)
            : _waiting(_t('مستنيين صاحب الغرفة', 'Waiting for the host'));
        break;
      default:
        child = host
            ? _bigButton(
                _t('ابدأ القضية', 'Start the case'),
                _players.length >= minPlayers ? () => unawaited(_startCase()) : null,
                icon: Icons.folder_open_rounded,
              )
            : _waiting(_t('مستنيين صاحب الغرفة يبدأ', 'Waiting for the host to start'));
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
      child: child,
    );
  }
}
