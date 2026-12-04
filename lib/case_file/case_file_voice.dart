import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

/// Voice for one Case File table.
///
/// The case room already keeps a document per player, and the rules already let
/// a player write only their own, so the call rides on those same documents
/// instead of a second server: every player writes their own offer, answer and
/// ice candidates, and reads everybody else's. Nothing here can write another
/// player's document.
class CaseFileVoice {
  CaseFileVoice({required this.roomCode, required this.myUid});

  final String roomCode;
  final String myUid;

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final Map<String, RTCPeerConnection> _peers = <String, RTCPeerConnection>{};
  final Map<String, bool> _remoteSet = <String, bool>{};
  final Map<String, List<RTCIceCandidate>> _pending =
      <String, List<RTCIceCandidate>>{};
  final Set<String> _seenIce = <String>{};
  final Set<String> _seenOffers = <String>{};
  final Set<String> _seenAnswers = <String>{};
  final Set<String> _known = <String>{};

  MediaStream? _local;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _sub;
  bool _started = false;
  bool _muted = false;

  static const Map<String, dynamic> _rtcConfig = <String, dynamic>{
    'iceServers': <Map<String, dynamic>>[
      <String, dynamic>{'urls': 'stun:stun.l.google.com:19302'},
      <String, dynamic>{'urls': 'stun:stun1.l.google.com:19302'},
    ],
    'sdpSemantics': 'unified-plan',
  };

  bool get isLive => _started;

  DocumentReference<Map<String, dynamic>> get _roomRef =>
      _db.collection('case_file_rooms').doc(roomCode);

  DocumentReference<Map<String, dynamic>> _playerRef(String uid) =>
      _roomRef.collection('players').doc(uid);

  /// Asks for the microphone once and starts watching who is at the table.
  /// A refused microphone leaves the game running silently.
  Future<void> start() async {
    if (_started || myUid.isEmpty || roomCode.isEmpty) return;
    try {
      _local = await navigator.mediaDevices.getUserMedia(<String, dynamic>{
        'audio': true,
        'video': false,
      });
    } catch (e) {
      debugPrint('[CaseFileVoice] microphone unavailable: $e');
      return;
    }
    _started = true;
    _applyMuted();
    _sub = _roomRef
        .collection('players')
        .snapshots()
        .listen(_onPlayers, onError: (Object _) {});
  }

  void setMuted(bool muted) {
    _muted = muted;
    _applyMuted();
  }

  void _applyMuted() {
    final tracks = _local?.getAudioTracks() ?? const <MediaStreamTrack>[];
    for (final track in tracks) {
      track.enabled = !_muted;
    }
  }

  Future<void> setSpeaker(bool on) async {
    try {
      await Helper.setSpeakerphoneOn(on);
    } catch (e) {
      debugPrint('[CaseFileVoice] speaker: $e');
    }
  }

  void _onPlayers(QuerySnapshot<Map<String, dynamic>> snap) {
    if (!_started) return;
    final present = <String>{};
    for (final doc in snap.docs) {
      if (doc.id == myUid) continue;
      if ((doc.data()['left'] ?? false) == true) continue;
      present.add(doc.id);
    }
    for (final id in present) {
      _known.add(id);
      unawaited(_ensurePeer(id));
    }
    for (final id in _known.toList()) {
      if (present.contains(id)) continue;
      _known.remove(id);
      unawaited(_closePeer(id));
    }
    for (final doc in snap.docs) {
      if (doc.id == myUid) continue;
      _readSignals(doc.id, doc.data());
    }
  }

  void _readSignals(String peerId, Map<String, dynamic> data) {
    final offer = data['voiceOffer'];
    if (offer is Map) {
      final signal = Map<String, dynamic>.from(offer);
      final key = '$peerId:${signal['at']}';
      if ((signal['to'] ?? '').toString() == myUid &&
          !_seenOffers.contains(key)) {
        _seenOffers.add(key);
        unawaited(_applyOffer(peerId, signal));
      }
    }
    final answer = data['voiceAnswer'];
    if (answer is Map) {
      final signal = Map<String, dynamic>.from(answer);
      final key = '$peerId:${signal['at']}';
      if ((signal['to'] ?? '').toString() == myUid &&
          !_seenAnswers.contains(key)) {
        _seenAnswers.add(key);
        unawaited(_applyAnswer(peerId, signal));
      }
    }
    final ice = data['voiceIce'];
    if (ice is List) {
      for (final raw in ice) {
        if (raw is! Map) continue;
        final candidate = Map<String, dynamic>.from(raw);
        if ((candidate['to'] ?? '').toString() != myUid) continue;
        final key = '$peerId:${candidate['c']}';
        if (_seenIce.contains(key)) continue;
        _seenIce.add(key);
        unawaited(_applyIce(peerId, candidate));
      }
    }
  }

  /// The lower uid always makes the offer, so a pair never offers at once.
  bool _iOffer(String peerId) => myUid.compareTo(peerId) < 0;

  Future<void> _ensurePeer(String peerId, {bool? offer}) async {
    if (!_started || peerId == myUid) return;
    if (_peers.containsKey(peerId)) return;
    final peer = await createPeerConnection(_rtcConfig);
    _peers[peerId] = peer;
    final tracks = _local?.getTracks() ?? const <MediaStreamTrack>[];
    for (final track in tracks) {
      await peer.addTrack(track, _local!);
    }
    peer.onIceCandidate = (candidate) {
      if (candidate.candidate == null) return;
      unawaited(_sendIce(peerId, candidate));
    };
    peer.onConnectionState = (state) {
      debugPrint('[CaseFileVoice] $peerId $state');
    };
    final shouldOffer = offer ?? _iOffer(peerId);
    if (shouldOffer) {
      final description = await peer.createOffer(<String, dynamic>{
        'offerToReceiveAudio': true,
      });
      await peer.setLocalDescription(description);
      await _playerRef(myUid).set(<String, dynamic>{
        'voiceOffer': <String, dynamic>{
          'to': peerId,
          'sdp': description.sdp ?? '',
          'type': description.type ?? 'offer',
          'at': DateTime.now().millisecondsSinceEpoch,
        },
      }, SetOptions(merge: true));
    }
  }

  Future<void> _applyOffer(
    String peerId,
    Map<String, dynamic> offer,
  ) async {
    try {
      await _ensurePeer(peerId, offer: false);
      final peer = _peers[peerId];
      if (peer == null) return;
      await peer.setRemoteDescription(
        RTCSessionDescription(
          offer['sdp']?.toString(),
          offer['type']?.toString() ?? 'offer',
        ),
      );
      _remoteSet[peerId] = true;
      await _flushPending(peerId);
      final answer = await peer.createAnswer(<String, dynamic>{
        'offerToReceiveAudio': true,
      });
      await peer.setLocalDescription(answer);
      await _playerRef(myUid).set(<String, dynamic>{
        'voiceAnswer': <String, dynamic>{
          'to': peerId,
          'sdp': answer.sdp ?? '',
          'type': answer.type ?? 'answer',
          'at': DateTime.now().millisecondsSinceEpoch,
        },
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('[CaseFileVoice] offer failed: $e');
    }
  }

  Future<void> _applyAnswer(
    String peerId,
    Map<String, dynamic> answer,
  ) async {
    try {
      final peer = _peers[peerId];
      if (peer == null) return;
      await peer.setRemoteDescription(
        RTCSessionDescription(
          answer['sdp']?.toString(),
          answer['type']?.toString() ?? 'answer',
        ),
      );
      _remoteSet[peerId] = true;
      await _flushPending(peerId);
    } catch (e) {
      debugPrint('[CaseFileVoice] answer failed: $e');
    }
  }

  Future<void> _sendIce(String peerId, RTCIceCandidate candidate) async {
    try {
      await _playerRef(myUid).set(<String, dynamic>{
        'voiceIce': FieldValue.arrayUnion(<Map<String, dynamic>>[
          <String, dynamic>{
            'to': peerId,
            'c': candidate.candidate ?? '',
            'mid': candidate.sdpMid ?? '',
            'idx': candidate.sdpMLineIndex ?? 0,
          },
        ]),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('[CaseFileVoice] ice send failed: $e');
    }
  }

  Future<void> _applyIce(
    String peerId,
    Map<String, dynamic> raw,
  ) async {
    final candidate = RTCIceCandidate(
      raw['c']?.toString(),
      raw['mid']?.toString(),
      (raw['idx'] as num?)?.toInt() ?? 0,
    );
    final peer = _peers[peerId];
    if (peer == null || _remoteSet[peerId] != true) {
      _pending.putIfAbsent(peerId, () => <RTCIceCandidate>[]).add(candidate);
      return;
    }
    try {
      await peer.addCandidate(candidate);
    } catch (e) {
      debugPrint('[CaseFileVoice] ice add failed: $e');
    }
  }

  Future<void> _flushPending(String peerId) async {
    final peer = _peers[peerId];
    final pending = _pending.remove(peerId);
    if (peer == null || pending == null) return;
    for (final candidate in pending) {
      try {
        await peer.addCandidate(candidate);
      } catch (_) {}
    }
  }

  Future<void> _closePeer(String peerId) async {
    _remoteSet.remove(peerId);
    _pending.remove(peerId);
    final peer = _peers.remove(peerId);
    if (peer == null) return;
    try {
      await peer.close();
    } catch (_) {}
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    for (final id in _peers.keys.toList()) {
      await _closePeer(id);
    }
    final tracks = _local?.getTracks() ?? const <MediaStreamTrack>[];
    for (final track in tracks) {
      await track.stop();
    }
    await _local?.dispose();
    _local = null;
    _started = false;
  }
}
