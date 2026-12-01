import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'kivoo_env.dart';

/// Links and share text for game invites.
///
/// A shared invite carries the room code (plus the room and game names), so a
/// friend who opens it lands in that room. The app address is [webBase]:
///
///   * by default it is the hosted web app, https://kivoo-kivoo.web.app, so a
///     share from an APK build still opens a working link;
///   * local testing: `flutter run -d chrome --dart-define=KIVOO_WEB_URL=http://localhost:8080`
///     (or any other host) overrides it.
class AppLinks {
  AppLinks._();

  /// The app address invite/profile links point at. Follows the
  /// `--dart-define=KIVOO_ENV=dev|staging|prod` environment (default prod,
  /// https://kivoo-kivoo.web.app); `KIVOO_WEB_URL` overrides it for any
  /// environment (local testing: `http://localhost:8080`). See [KivooEnv].
  static String get webBase => KivooEnv.webBase;

  /// Privacy policy and terms pages hosted with the web app (M18).
  static Uri get privacyPolicy => Uri.parse('${_trimBase()}/privacy.html');

  static Uri get termsOfService => Uri.parse('${_trimBase()}/terms.html');

  /// Query parameter the app reads on start: `?join=1234`.
  static const String joinParam = 'join';

  /// The join code captured at launch, kept here until the home screen
  /// consumes it. Stored in main() so the code survives the splash and a
  /// possible login detour before the invitee reaches the home screen.
  static String? pendingJoinCode;

  /// Query parameter a profile QR carries: `?player=UID`.
  static const String playerParam = 'player';

  /// The player uid read from a scanned profile code at launch, kept until the
  /// home screen opens that profile.
  static String? pendingPlayerUid;

  /// Reads the app's launch URL once and remembers any join code it carried.
  /// Called from main() before runApp.
  static void captureLaunchJoinCode() {
    pendingJoinCode ??= joinCodeFrom(Uri.base);
    pendingPlayerUid ??= playerUidFrom(Uri.base);
  }

  static String _trimBase() => webBase.endsWith('/')
      ? webBase.substring(0, webBase.length - 1)
      : webBase;

  /// The link a friend opens to land in [roomCode].
  static Uri roomLink({
    required String roomCode,
    String roomName = '',
    String gameType = 'Tile Match',
  }) {
    final name = roomName.trim();
    return Uri.parse(_trimBase()).replace(
      queryParameters: <String, String>{
        joinParam: roomCode.trim(),
        if (name.isNotEmpty) 'room': name,
        if (gameType.trim().isNotEmpty) 'game': gameType.trim(),
      },
    );
  }

  /// The message that goes into WhatsApp/Messenger: the code stays readable
  /// even if the link cannot open the app yet.
  static String shareText({
    required String roomCode,
    String roomName = '',
    String gameType = 'Tile Match',
    bool arabic = true,
  }) {
    final link = roomLink(
      roomCode: roomCode,
      roomName: roomName,
      gameType: gameType,
    ).toString();
    final name = roomName.trim();
    if (arabic) {
      final where = name.isEmpty ? '' : ' في غرفة "$name"';
      return 'تعالى نلعب $gameType$where 🎮\n'
          'كود الغرفة: ${roomCode.trim()}\n'
          'افتح اللينك وادخل معانا: $link';
    }
    final where = name.isEmpty ? '' : ' in room "$name"';
    return "Come play $gameType$where 🎮\n"
        'Room code: ${roomCode.trim()}\n'
        'Open the link to join: $link';
  }

  static Uri whatsapp(String text) =>
      Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}');

  static Uri telegram(String text, String link) => Uri.parse(
    'https://t.me/share/url?url=${Uri.encodeComponent(link)}'
    '&text=${Uri.encodeComponent(text)}',
  );

  /// Messenger's share scheme. Works where the Messenger app is installed;
  /// [open] returns false elsewhere and the caller can fall back to copying.
  static Uri messenger(String link) =>
      Uri.parse('fb-messenger://share/?link=${Uri.encodeComponent(link)}');

  static Future<bool> open(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.platformDefault);
    } catch (_) {
      return false;
    }
  }

  static Future<void> copy(String text) =>
      Clipboard.setData(ClipboardData(text: text));

  /// The link behind the QR code on a profile page. Opening it lands on that
  /// player's profile, where a friend can add or message them.
  static Uri playerLink(String uid) => Uri.parse(
    _trimBase(),
  ).replace(queryParameters: <String, String>{playerParam: uid.trim()});

  /// The player uid carried by the URL the app was opened with, if any.
  /// Accepts `?player=UID` and the `#/?player=UID` form Flutter web uses.
  static String? playerUidFrom(Uri uri) {
    final direct = (uri.queryParameters[playerParam] ?? '').trim();
    if (direct.isNotEmpty) return direct;
    final fragment = uri.fragment;
    if (fragment.isEmpty) return null;
    final q = fragment.indexOf('?');
    if (q < 0) return null;
    final value =
        (Uri.splitQueryString(fragment.substring(q + 1))[playerParam] ?? '')
            .trim();
    return value.isEmpty ? null : value;
  }

  /// The room code carried by the URL the app was opened with, if any.
  /// Handles both `?join=1234` and the hash form `#/?join=1234` that Flutter
  /// web uses by default.
  static String? joinCodeFrom(Uri uri) {
    final direct = _codeFromQuery(uri.queryParameters);
    if (direct != null) return direct;

    final fragment = uri.fragment;
    if (fragment.isEmpty) return null;
    final q = fragment.indexOf('?');
    if (q >= 0) {
      final fromFragment = _codeFromQuery(
        Uri.splitQueryString(fragment.substring(q + 1)),
      );
      if (fromFragment != null) return fromFragment;
    }
    final match = RegExp(r'join[/=]([A-Za-z0-9]+)').firstMatch(fragment);
    return match?.group(1);
  }

  static String? _codeFromQuery(Map<String, String> query) {
    for (final key in const <String>[joinParam, 'room', 'roomCode', 'code']) {
      final value = query[key]?.trim();
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }
}
