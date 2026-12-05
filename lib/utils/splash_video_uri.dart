import 'package:flutter/services.dart';

/// The intro clip as one real mp4 asset.
///
/// It used to ship as four base64 text files (`assets/splash_b64_*.txt`,
/// 478 KB of text) that were concatenated and decoded at startup, so the
/// base64 string, the decoded bytes and the data-URI string were all alive
/// at once. The clip is now `assets/splash_intro.mp4` — the WhatsApp
/// original (956,402 bytes, H.264 478x850, 7.9 s,
/// md5 b17a1028378e65674683c67d52dc585b) — and is played directly as a
/// bundled asset — see `SplashScreen._tryOpenIntro`.
///
/// `splashVideoUri()` stays as the fallback for a build that has not picked
/// the asset up yet: it loads the same mp4 bytes and hands them to the video
/// player as a data: URI. Any failure returns null, and the splash falls
/// back to the animation it has always shown.
///
/// NOTE (merge time): `pubspec.yaml` must declare the asset, otherwise the
/// bundle does not contain the clip and both paths fall back to the animated
/// splash:
/// ```yaml
///   assets:
///     - assets/splash_intro.mp4
/// ```
const String splashIntroAsset = 'assets/splash_intro.mp4';

Future<Uint8List?> splashIntroBytes() async {
  try {
    final data = await rootBundle.load(splashIntroAsset);
    if (data.lengthInBytes == 0) return null;
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } catch (_) {
    return null;
  }
}

Future<Uri?> splashVideoUri() async {
  try {
    final bytes = await splashIntroBytes();
    if (bytes == null || bytes.isEmpty) return null;
    return Uri.dataFromBytes(bytes, mimeType: 'video/mp4');
  } catch (_) {
    return null;
  }
}
