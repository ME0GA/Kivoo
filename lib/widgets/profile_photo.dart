import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../config/app_theme.dart';

/// Profile pictures without Firebase Storage.
///
/// Storage needs the paid plan, so the picked picture is shrunk on the device
/// and kept as a small data URI on the player's Firestore document. Google
/// sign-in stores the Google photo URL the same way.
class ProfilePhoto {
  ProfilePhoto._();

  /// Longest side of a stored picture. 160px keeps the data URI small enough
  /// for a Firestore document and still looks sharp on the avatar sizes used.
  static const int maxSide = 160;

  static final Map<String, String> _cache = <String, String>{};

  /// Bumped whenever a picture changes, so avatars on screen reload.
  static final ValueNotifier<int> version = ValueNotifier<int>(0);

  static String cachedFor(String uid) => _cache[uid] ?? '';

  static final Map<String, String> _nameCache = <String, String>{};

  /// Looks a picture up by username, for screens that only carry a player
  /// name (voice rooms, lobbies). The usernames collection maps name to uid.
  static Future<String> loadByName(String name) async {
    final normalized = name.trim().toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9_]'),
      '',
    );
    if (normalized.isEmpty) return '';
    final cached = _nameCache[normalized];
    if (cached != null) return cached;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('usernames')
          .doc(normalized)
          .get();
      final uid = (doc.data()?['uid'] ?? '').toString();
      final photo = uid.isEmpty ? '' : await loadFor(uid);
      _nameCache[normalized] = photo;
      return photo;
    } catch (_) {
      return '';
    }
  }

  static void setCached(String uid, String photo) {
    if (uid.isEmpty) return;
    _cache[uid] = photo;
    version.value = version.value + 1;
  }

  /// The picture saved on the player's public profile, '' when there is
  /// none. KIVOO_ECONOMY (S2): photos are public, so this reads
  /// `public_profiles` — the `users` doc is owner-only now.
  static Future<String> loadFor(String uid, {bool force = false}) async {
    if (uid.isEmpty) return '';
    if (!force && _cache.containsKey(uid)) return _cache[uid] ?? '';
    try {
      final doc = await FirebaseFirestore.instance
          .collection('public_profiles')
          .doc(uid)
          .get();
      final photo = (doc.data()?['photo'] ?? '').toString();
      _cache[uid] = photo;
      return photo;
    } catch (_) {
      return _cache[uid] ?? '';
    }
  }

  static bool isStored(String? photo) =>
      photo != null && photo.startsWith('data:image/');

  static bool hasPhoto(String? photo) => (photo ?? '').trim().isNotEmpty;

  static Uint8List? bytesOf(String? photo) {
    if (!isStored(photo)) return null;
    final comma = photo!.indexOf(',');
    if (comma < 0) return null;
    try {
      return base64Decode(photo.substring(comma + 1));
    } catch (_) {
      return null;
    }
  }

  /// Image to draw for a picture value: stored bytes first, then a web URL.
  /// Only `https://` URLs are accepted (m21): a user-controlled Firestore
  /// value pointing at plain `http://` would be mixed content on web and
  /// unencrypted on mobile, so anything else falls back to initials.
  static ImageProvider<Object>? provider(String? photo) {
    final bytes = bytesOf(photo);
    if (bytes != null) return MemoryImage(bytes);
    final value = (photo ?? '').trim();
    if (value.startsWith('https://')) {
      return NetworkImage(value);
    }
    return null;
  }

  /// Lets the player pick an image and returns it as a `data:image/png` URI,
  /// or null when the picker was closed without choosing anything.
  static Future<String?> pickCompressed({
    bool camera = false,
    bool files = false,
  }) async {
    Uint8List? bytes;
    if (camera) {
      final shot = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 640,
        imageQuality: 85,
      );
      if (shot == null) return null;
      bytes = await shot.readAsBytes();
    } else if (files || kIsWeb) {
      // Files is the picker that already worked. A browser cannot open a phone
      // gallery, so on web the gallery choice uses the same file input.
      final PlatformFile? picked = await FilePicker.pickFile(
        type: FileType.image,
      );
      if (picked == null) return null;
      bytes = await picked.xFile.readAsBytes();
    } else {
      // On a phone this goes straight into the photo library, not a file
      // browser.
      final shot = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 640,
        imageQuality: 85,
      );
      if (shot == null) return null;
      bytes = await shot.readAsBytes();
    }
    if (bytes.isEmpty) return null;
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: maxSide);
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return null;
    return 'data:image/png;base64,' + base64Encode(data.buffer.asUint8List());
  }
}

/// Round player picture: the stored or Google photo when there is one,
/// otherwise the first letter of the name.
class UserAvatar extends StatefulWidget {
  const UserAvatar({
    super.key,
    this.uid = '',
    this.photo,
    required this.name,
    this.size = 48,
    this.background,
    this.textStyle,
  });

  final String uid;
  final String? photo;
  final String name;
  final double size;
  final Color? background;
  final TextStyle? textStyle;

  @override
  State<UserAvatar> createState() => _UserAvatarState();
}

class _UserAvatarState extends State<UserAvatar> {
  String _photo = '';

  @override
  void initState() {
    super.initState();
    _photo = (widget.photo ?? '').trim().isNotEmpty
        ? widget.photo!.trim()
        : ProfilePhoto.cachedFor(widget.uid);
    ProfilePhoto.version.addListener(_reload);
    _reload();
  }

  @override
  void didUpdateWidget(UserAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Lobbies build the avatar before the player's real name arrives, so look
    // the picture up again when the name or uid changes.
    if (oldWidget.name != widget.name ||
        oldWidget.uid != widget.uid ||
        oldWidget.photo != widget.photo) {
      if ((widget.photo ?? '').trim().isNotEmpty) {
        _photo = widget.photo!.trim();
      }
      _reload();
    }
  }

  @override
  void dispose() {
    ProfilePhoto.version.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    String photo = widget.uid.isEmpty
        ? ''
        : await ProfilePhoto.loadFor(widget.uid, force: true);
    if (photo.isEmpty) photo = await ProfilePhoto.loadByName(widget.name);
    if (!mounted) return;
    if (photo != _photo) {
      setState(() => _photo = photo);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = ProfilePhoto.provider(_photo);
    if (provider != null) {
      // m45: decode at the displayed size, not full resolution.
      final sized = ResizeImage(
        provider,
        width: widget.size.round(),
        height: widget.size.round(),
      );
      return ClipOval(
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: Image(
            image: sized,
            width: widget.size,
            height: widget.size,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stack) => _initials(),
          ),
        ),
      );
    }
    return _initials();
  }

  /// Branded default avatar (m30): the Kivoo mark as the tile, with the
  /// player's initial on top so the face stays identifiable.
  Widget _initials() {
    final name = widget.name.trim();
    final initial = name.isEmpty
        ? '?'
        : String.fromCharCode(name.runes.first).toUpperCase();
    return ClipOval(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              'assets/images/default_avatar.png',
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) =>
                  Container(color: widget.background ?? KivooTheme.inkOnDark24),
            ),
            Center(
              child: Text(
                initial,
                style:
                    widget.textStyle ??
                    TextStyle(
                      color: KivooTheme.inkOnDark,
                      fontSize: widget.size * 0.42,
                      fontWeight: FontWeight.bold,
                      shadows: const [
                        Shadow(color: KivooTheme.inkOnLight54, blurRadius: 4),
                      ],
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
