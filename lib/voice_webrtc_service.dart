import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'socket_service.dart';

class VoiceWebRtcService {
  final String roomCode;
  final String localId;
  final void Function(String remoteId)? onPeerConnected;

  final Map<String, RTCPeerConnection> _peers = {};
  final Set<String> _pendingMembers = {};
  MediaStream? _localStream;
  bool _started = false;

  VoiceWebRtcService({
    required this.roomCode,
    required this.localId,
    this.onPeerConnected,
  });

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

    final allMembers = {...memberIds, ..._pendingMembers};
    _pendingMembers.clear();
    for (final memberId in allMembers) {
      await ensurePeer(memberId, initiate: _shouldInitiate(memberId));
    }
  }

  Future<void> addMember(String memberId) async {
    if (memberId == localId) return;
    if (!_started) {
      _pendingMembers.add(memberId);
      return;
    }
    await ensurePeer(memberId, initiate: _shouldInitiate(memberId));
  }

  Future<RTCPeerConnection> ensurePeer(
    String remoteId, {
    required bool initiate,
  }) async {
    final existing = _peers[remoteId];
    if (existing != null) return existing;

    final peer = await createPeerConnection({
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'},
        {'urls': 'stun:stun1.l.google.com:19302'},
      ],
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

    if (initiate) {
      final offer = await peer.createOffer({'offerToReceiveAudio': true});
      await peer.setLocalDescription(offer);
      _sendSignal('voiceOffer', remoteId, offer.toMap());
    }
    return peer;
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

  Future<void> _onOffer(dynamic rawData) async {
    if (rawData is! Map) return;
    final data = Map<String, dynamic>.from(rawData);
    final senderId = data['senderId']?.toString() ?? '';
    if (senderId.isEmpty || senderId == localId) return;
    final peer = await ensurePeer(senderId, initiate: false);
    final payload = _mapFrom(data['payload']);
    await peer.setRemoteDescription(
      RTCSessionDescription(
        payload['sdp']?.toString(),
        payload['type']?.toString(),
      ),
    );
    final answer = await peer.createAnswer({'offerToReceiveAudio': true});
    await peer.setLocalDescription(answer);
    _sendSignal('voiceAnswer', senderId, answer.toMap());
  }

  Future<void> _onAnswer(dynamic rawData) async {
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
  }

  Future<void> _onIceCandidate(dynamic rawData) async {
    if (rawData is! Map) return;
    final data = Map<String, dynamic>.from(rawData);
    final senderId = data['senderId']?.toString() ?? '';
    final peer = _peers[senderId];
    if (peer == null) return;
    final payload = _mapFrom(data['payload']);
    await peer.addCandidate(
      RTCIceCandidate(
        payload['candidate']?.toString(),
        payload['sdpMid']?.toString(),
        payload['sdpMLineIndex'] as int?,
      ),
    );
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

  bool _shouldInitiate(String remoteId) => localId.compareTo(remoteId) < 0;

  Map<String, dynamic> _mapFrom(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    return <String, dynamic>{};
  }

  Future<void> dispose() async {
    SocketService.socket.off('voiceOffer');
    SocketService.socket.off('voiceAnswer');
    SocketService.socket.off('voiceIceCandidate');
    for (final peer in _peers.values) {
      await peer.close();
    }
    _peers.clear();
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
