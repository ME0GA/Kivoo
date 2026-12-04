import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'socket_service.dart';

class VoiceWebRtcService {
  final String roomCode;
  String localId;
  final void Function(String remoteId)? onPeerConnected;

  // TURN اختياري: شغّل التطبيق بـ
  // --dart-define=TURN_URLS=turn:your.server:3478,turns:your.server:5349
  // --dart-define=TURN_USERNAME=user --dart-define=TURN_CREDENTIAL=pass
  // من غير TURN الصوت ممكن يفشل على بعض شبكات الموبايل.
  static const String _turnUrls = String.fromEnvironment('TURN_URLS');
  static const String _turnUsername = String.fromEnvironment('TURN_USERNAME');
  static const String _turnCredential = String.fromEnvironment(
    'TURN_CREDENTIAL',
  );
  static const int _maxPeerRetries = 3;

  final Map<String, RTCPeerConnection> _peers = {};
  final Map<String, List<RTCIceCandidate>> _pendingCandidates = {};
  final Set<String> _remoteDescriptionSet = {};
  final Map<String, int> _retryCounts = {};
  final Set<String> _pendingMembers = {};
  MediaStream? _localStream;
  bool _started = false;

  VoiceWebRtcService({
    required this.roomCode,
    required this.localId,
    this.onPeerConnected,
  });

  static List<Map<String, dynamic>> _iceServers() {
    final servers = <Map<String, dynamic>>[
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
    ];
    final urls = _turnUrls
        .split(',')
        .map((url) => url.trim())
        .where((url) => url.isNotEmpty)
        .toList();
    if (urls.isNotEmpty) {
      servers.add({
        'urls': urls,
        'username': _turnUsername,
        'credential': _turnCredential,
      });
    }
    return servers;
  }

  void _log(String message) {
    if (kDebugMode) {
      debugPrint('[VoiceWebRtc] $message');
    }
  }

  String get _myId {
    final socketId = SocketService.socket.id;
    return (socketId != null && socketId.isNotEmpty) ? socketId : localId;
  }

  Future<void> start(List<String> memberIds) async {
    if (_started) return;
    _localStream = await navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': false,
    });
    _started = true;

    SocketService.socket.on('voiceOffer', _onOffer);
    SocketService.socket.on('voiceAnswer', _onAnswer);
    SocketService.socket.on('voiceIceCandidate', _onIceCandidate);
    SocketService.socket.on('sessionResumed', _onSessionResumed);

    final allMembers = {...memberIds, ..._pendingMembers};
    _pendingMembers.clear();
    for (final memberId in allMembers) {
      if (memberId == _myId) continue;
      await _safeEnsurePeer(memberId);
    }
  }

  Future<void> addMember(String memberId) async {
    if (memberId == _myId || memberId == localId) return;
    if (!_started) {
      _pendingMembers.add(memberId);
      return;
    }
    await _safeEnsurePeer(memberId);
  }

  Future<void> removeMember(String memberId) async {
    _pendingMembers.remove(memberId);
    await _closePeer(memberId);
  }

  Future<void> _closePeer(String remoteId) async {
    _pendingCandidates.remove(remoteId);
    _remoteDescriptionSet.remove(remoteId);
    _retryCounts.remove(remoteId);
    final peer = _peers.remove(remoteId);
    if (peer != null) {
      try {
        await peer.close();
      } catch (e) {
        _log('close peer error: $e');
      }
    }
  }

  Future<void> _safeEnsurePeer(String remoteId) async {
    try {
      await ensurePeer(remoteId, initiate: _shouldInitiate(remoteId));
    } catch (e) {
      _log('ensurePeer($remoteId) failed: $e');
    }
  }

  Future<RTCPeerConnection> ensurePeer(
    String remoteId, {
    required bool initiate,
  }) async {
    final existing = _peers[remoteId];
    if (existing != null) return existing;

    final peer = await createPeerConnection({
      'iceServers': _iceServers(),
      'sdpSemantics': 'unified-plan',
    });
    _peers[remoteId] = peer;

    for (final track
        in _localStream?.getTracks() ?? const <MediaStreamTrack>[]) {
      await peer.addTrack(track, _localStream!);
    }

    peer.onIceCandidate = (candidate) {
      if (candidate.candidate == null) return;
      _sendSignal('voiceIceCandidate', remoteId, candidate.toMap());
    };
    peer.onTrack = (event) {
      if (event.track.kind == 'audio') {
        event.track.enabled = true;
        onPeerConnected?.call(remoteId);
      }
    };
    peer.onConnectionState = (state) {
      _log('peer $remoteId state: $state');
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _retryCounts.remove(remoteId);
      } else if (state ==
          RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        unawaited(_retryPeer(remoteId, peer));
      }
    };

    if (initiate) {
      final offer = await peer.createOffer({'offerToReceiveAudio': true});
      await peer.setLocalDescription(offer);
      _sendSignal('voiceOffer', remoteId, offer.toMap());
    }
    return peer;
  }

  Future<void> _retryPeer(String remoteId, RTCPeerConnection failed) async {
    // لو الـ peer ده اتبدل خلاص، تجاهل
    if (_peers[remoteId] != failed) return;
    final attempts = (_retryCounts[remoteId] ?? 0) + 1;
    if (attempts > _maxPeerRetries) {
      _log('giving up on peer $remoteId');
      return;
    }
    await _closePeer(remoteId);
    _retryCounts[remoteId] = attempts;
    if (_started) await _safeEnsurePeer(remoteId);
  }

  Future<void> setMuted(bool muted) async {
    for (final track
        in _localStream?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      track.enabled = !muted;
    }
  }

  Future<void> setSpeakerphone(bool enabled) {
    return Helper.setSpeakerphoneOn(enabled);
  }

  Future<void> _onSessionResumed(dynamic rawData) async {
    // الاتصال رجع بـ socket id جديد: اقفل كل الـ peers وابنيهم من جديد
    final newId = SocketService.socket.id;
    if (newId != null && newId.isNotEmpty) localId = newId;
    if (rawData is! Map || !_started) return;
    final voiceRoom = rawData['voiceRoom'];
    if (voiceRoom is! Map) return;
    final members = voiceRoom['members'];
    for (final id in _peers.keys.toList()) {
      await _closePeer(id);
    }
    if (members is! List) return;
    for (final member in members.whereType<Map>()) {
      final id = member['id']?.toString() ?? '';
      if (id.isEmpty || id == _myId) continue;
      await _safeEnsurePeer(id);
    }
  }

  Future<void> _flushCandidates(String remoteId) async {
    final peer = _peers[remoteId];
    final pending = _pendingCandidates.remove(remoteId);
    if (peer == null || pending == null) return;
    for (final candidate in pending) {
      try {
        await peer.addCandidate(candidate);
      } catch (e) {
        _log('addCandidate (queued) failed: $e');
      }
    }
  }

  Future<void> _onOffer(dynamic rawData) async {
    try {
      if (rawData is! Map) return;
      final data = Map<String, dynamic>.from(rawData);
      final senderId = data['senderId']?.toString() ?? '';
      if (senderId.isEmpty || senderId == _myId) return;
      final peer = await ensurePeer(senderId, initiate: false);
      final payload = _mapFrom(data['payload']);
      await peer.setRemoteDescription(
        RTCSessionDescription(
          payload['sdp']?.toString(),
          payload['type']?.toString(),
        ),
      );
      _remoteDescriptionSet.add(senderId);
      await _flushCandidates(senderId);
      final answer = await peer.createAnswer({'offerToReceiveAudio': true});
      await peer.setLocalDescription(answer);
      _sendSignal('voiceAnswer', senderId, answer.toMap());
    } catch (e) {
      _log('offer handling failed: $e');
    }
  }

  Future<void> _onAnswer(dynamic rawData) async {
    try {
      if (rawData is! Map) return;
      final data = Map<String, dynamic>.from(rawData);
      final senderId = data['senderId']?.toString() ?? '';
      final peer = _peers[senderId];
      if (peer == null) return;
      final payload = _mapFrom(data['payload']);
      await peer.setRemoteDescription(
        RTCSessionDescription(
          payload['sdp']?.toString(),
          payload['type']?.toString(),
        ),
      );
      _remoteDescriptionSet.add(senderId);
      await _flushCandidates(senderId);
    } catch (e) {
      _log('answer handling failed: $e');
    }
  }

  Future<void> _onIceCandidate(dynamic rawData) async {
    try {
      if (rawData is! Map) return;
      final data = Map<String, dynamic>.from(rawData);
      final senderId = data['senderId']?.toString() ?? '';
      if (senderId.isEmpty) return;
      final payload = _mapFrom(data['payload']);
      final candidate = RTCIceCandidate(
        payload['candidate']?.toString(),
        payload['sdpMid']?.toString(),
        payload['sdpMLineIndex'] as int?,
      );
      final peer = _peers[senderId];
      if (peer == null || !_remoteDescriptionSet.contains(senderId)) {
        // الـ candidate وصل قبل الـ offer/answer: خزّنه لحد ما الوصف يتظبط
        _pendingCandidates.putIfAbsent(senderId, () => []).add(candidate);
        return;
      }
      await peer.addCandidate(candidate);
    } catch (e) {
      _log('ice candidate handling failed: $e');
    }
  }

  void _sendSignal(
    String action,
    String targetId,
    Map<String, dynamic> payload,
  ) {
    SocketService.voiceRoomAction(
      roomCode,
      action,
      data: {'targetId': targetId, 'payload': payload},
    );
  }

  bool _shouldInitiate(String remoteId) => _myId.compareTo(remoteId) < 0;

  Map<String, dynamic> _mapFrom(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    return <String, dynamic>{};
  }

  Future<void> dispose() async {
    SocketService.socket.off('voiceOffer');
    SocketService.socket.off('voiceAnswer');
    SocketService.socket.off('voiceIceCandidate');
    SocketService.socket.off('sessionResumed');
    for (final peer in _peers.values) {
      try {
        await peer.close();
      } catch (_) {}
    }
    _peers.clear();
    _pendingCandidates.clear();
    _remoteDescriptionSet.clear();
    _retryCounts.clear();
    _pendingMembers.clear();
    for (final track
        in _localStream?.getTracks() ?? const <MediaStreamTrack>[]) {
      await track.stop();
    }
    await _localStream?.dispose();
    _localStream = null;
    _started = false;
  }
}
