import 'dart:convert';

import 'package:flutter/services.dart';

/// The intro clip ships in the repo as four base64 text files instead of an
/// mp4, because this project is maintained through the web editor, which
/// cannot take a binary file. 478 KB of base64 costs almost nothing next to
/// the rest of the web bundle.
///
/// The bytes are decoded once and handed to the video player as a data: URI,
/// which every browser plays. Any failure returns null, and the splash falls
/// back to the animation it has always shown.
const List<String> _splashParts = <String>[
  'assets/splash_b64_1.txt',
  'assets/splash_b64_2.txt',
  'assets/splash_b64_3.txt',
  'assets/splash_b64_4.txt',
];

Future<Uri?> splashVideoUri() async {
  try {
    final buffer = StringBuffer();
    for (final part in _splashParts) {
      buffer.write(await rootBundle.loadString(part));
    }
    final bytes = base64Decode(buffer.toString().replaceAll(RegExp(r'\s'), ''));
    if (bytes.isEmpty) return null;
    return Uri.dataFromBytes(bytes, mimeType: 'video/mp4');
  } catch (_) {
    return null;
  }
}
