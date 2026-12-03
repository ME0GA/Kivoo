import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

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

  Future<List<RoomMusicTrack>> loadSavedTracks() async {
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
    final response = await request.send();
    final responseBody = await response.stream.bytesToString();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw StateError('Music upload failed (${response.statusCode}).');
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
    await saveTrack(track);
    return track;
  }


  /// The one shared library every room reads: the server keeps it, not the phone.
  Future<List<Map<String, dynamic>>> fetchSharedLibrary() async {
    try {
      final response = await http.get(
        Uri.parse(SocketService.serverUrl + '/api/music-library'),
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

  Future<void> pause() => player.pause();
  Future<void> resume() => player.resume();
  Future<void> stop() => player.stop();
  Future<void> seek(Duration position) => player.seek(position);

  Future<void> setVolume(double volume) =>
      player.setVolume(volume.clamp(0.0, 1.0));

  Future<Duration?> currentPosition() => player.getCurrentPosition();

  Future<Duration?> trackDuration() => player.getDuration();

  Future<void> dispose() => player.dispose();
}
