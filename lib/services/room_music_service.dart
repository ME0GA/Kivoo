import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'retry.dart';
import 'socket_service.dart';

class RoomMusicTrack {
  final String id;
  final String name;
  final String artist;
  final String url;
  final bool isAsset;
  /// The song's own cover, so the artwork follows the track into the queue,
  /// the library and every other place it is drawn.
  final String art;

  const RoomMusicTrack({
    required this.id,
    required this.name,
    required this.artist,
    required this.url,
    this.isAsset = false,
    this.art = '',
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'artist': artist,
    'url': url,
    'isAsset': isAsset,
    'art': art,
  };

  factory RoomMusicTrack.fromJson(Map<String, dynamic> json) {
    return RoomMusicTrack(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Unknown track',
      artist: json['artist']?.toString() ?? 'Unknown artist',
      url: json['url']?.toString() ?? '',
      isAsset: json['isAsset'] == true,
      art: json['art']?.toString() ?? '',
    );
  }
}

class RoomMusicService {
  static const _savedTracksKey = 'room_music_tracks';

  final AudioPlayer player = AudioPlayer();

  Stream<Duration> get positionStream => player.onPositionChanged;
  Stream<Duration?> get durationStream => player.onDurationChanged;
  Stream<PlayerState> get stateStream => player.onPlayerStateChanged;

  static const defaultTracks = <RoomMusicTrack>[
    RoomMusicTrack(
      id: 'asset-calm-night',
      name: 'Calm night',
      artist: 'Kivoo Sounds',
      url: 'audio/bg_music.mp3',
      isAsset: true,
    ),
    RoomMusicTrack(
      id: 'asset-intro',
      name: 'Intro music',
      artist: 'Kivoo Sounds',
      url: 'audio/intro.mp3',
      isAsset: true,
    ),
  ];

  /// Never throws: the caller loads these fire-and-forget when the music
  /// sheet opens, so a prefs failure degrades to "no saved tracks" (the
  /// default tracks still show) instead of an uncaught async error.
  Future<List<RoomMusicTrack>> loadSavedTracks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawTracks = prefs.getStringList(_savedTracksKey) ?? const [];
      return rawTracks
          .map((raw) {
            try {
              return RoomMusicTrack.fromJson(
                Map<String, dynamic>.from(jsonDecode(raw) as Map),
              );
            } catch (_) {
              return null;
            }
          })
          .whereType<RoomMusicTrack>()
          .where((track) => track.url.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<RoomMusicTrack?> pickAndUploadTrack() async {
    final file = await FilePicker.pickFile(type: FileType.audio);
    if (file == null) return null;

    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw StateError('The selected audio file could not be read.');
    }

    final request =
        http.MultipartRequest(
            'POST',
            Uri.parse('${SocketService.serverUrl}/api/room-music'),
          )
          // The server refuses uploads from anything but a live app socket.
          ..headers['x-socket-id'] = SocketService.socket.id ?? ''
          ..files.add(
            http.MultipartFile.fromBytes('file', bytes, filename: file.name),
          );
    // One 60 s deadline for the whole upload (send + read the answer): a
    // stalled connection must not spin the upload button forever. This is
    // a non-idempotent POST, so it is deliberately NOT retried — a retry
    // could upload (and library-add) the same track twice. The caller
    // catches and shows the failure, so throwing here is the UI signal.
    final (statusCode, responseBody) = await (() async {
      final response = await request.send();
      return (response.statusCode, await response.stream.bytesToString());
    })().timeout(const Duration(seconds: 60));
    if (statusCode < 200 || statusCode >= 300) {
      throw StateError('Music upload failed ($statusCode).');
    }
    final uploadData = Map<String, dynamic>.from(
      jsonDecode(responseBody) as Map,
    );
    final trackId = uploadData['id']?.toString() ?? file.name;
    final url = uploadData['url']?.toString() ?? '';
    if (url.isEmpty) throw StateError('The server returned no music URL.');
    final track = RoomMusicTrack(
      id: trackId,
      name: file.name.replaceFirst(RegExp(r'\.[^.]+$'), ''),
      artist: 'Your library',
      url: url,
    );
    // The upload already succeeded on the server; a local prefs failure
    // must not report the whole upload as failed. Best-effort save.
    try {
      await saveTrack(track);
    } catch (_) {}
    return track;
  }


  /// The one shared library every room reads: the server keeps it, not the phone.
  ///
  /// Idempotent GET: 10 s per attempt, retried on timeout / connection
  /// error / 5xx (see retry.dart). Any final failure degrades to an empty
  /// library — never throws to the UI.
  Future<List<Map<String, dynamic>>> fetchSharedLibrary() async {
    try {
      final response = await retryingHttpGet(
        Uri.parse('${SocketService.serverUrl}/api/music-library'),
        timeout: const Duration(seconds: 10),
      );
      if (response.statusCode != 200) return const [];
      final body = jsonDecode(response.body);
      final tracks = body is Map ? body['tracks'] : null;
      if (tracks is! List) return const [];
      return tracks
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveTrack(RoomMusicTrack track) async {
    final prefs = await SharedPreferences.getInstance();
    final tracks = await loadSavedTracks();
    final updated = [...tracks.where((item) => item.id != track.id), track];
    await prefs.setStringList(
      _savedTracksKey,
      updated.map((item) => jsonEncode(item.toJson())).toList(),
    );
  }

  Future<void> play(RoomMusicTrack track, {Duration? position}) async {
    if (track.isAsset) {
      await player.play(AssetSource(track.url));
    } else {
      await player.play(UrlSource(track.url));
    }
    if (position != null && position > Duration.zero) {
      await player.seek(position);
    }
  }

  // The transport controls below never throw: several call sites fire
  // them unawaited (volume, seek, stop on leave, dispose) and the toggle
  // awaits pause/resume without a catch, so a player that is not ready
  // (or already disposed) must degrade to a no-op, not an uncaught async
  // error. play() above still throws — its caller catches and tells the
  // user the track could not start.
  Future<void> pause() => _guard(player.pause);
  Future<void> resume() => _guard(player.resume);
  Future<void> stop() => _guard(player.stop);
  Future<void> seek(Duration position) => _guard(() => player.seek(position));

  Future<void> setVolume(double volume) =>
      _guard(() => player.setVolume(volume.clamp(0.0, 1.0)));

  Future<Duration?> currentPosition() async {
    try {
      return await player.getCurrentPosition();
    } catch (_) {
      return null;
    }
  }

  Future<Duration?> trackDuration() async {
    try {
      return await player.getDuration();
    } catch (_) {
      return null;
    }
  }

  Future<void> dispose() => _guard(player.dispose);

  static Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      // Best-effort transport control; see the note above.
    }
  }
}
