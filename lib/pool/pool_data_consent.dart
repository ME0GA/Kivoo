import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_theme.dart';

/// Data-consent popup (audit item 34, video 1 [00:00–01:10]).
///
/// The first time the pool world is entered, the loading screen asks
/// for data consent before anything loads. The truth it states is
/// the actual Kivoo behaviour: pool progress (coins, cues, trophies,
/// missions) is stored ON THIS DEVICE only (SharedPreferences) until
/// the server stage lands — nothing is uploaded, nothing is shared
/// with advertisers, and declining simply keeps everything local
/// (the pool world still works offline). The answer is stored once
/// and the popup never shows again.
class PoolDataConsent {
  static const _answeredKey = 'pool_data_consent_answered';
  static const _acceptedKey = 'pool_data_consent_accepted';

  /// True once the player has answered (either way).
  static Future<bool> get answered async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_answeredKey) ?? false;
  }

  /// What the player answered (false when never answered / declined).
  static Future<bool> get accepted async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_acceptedKey) ?? false;
  }

  static Future<void> _record(bool accepted) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_answeredKey, true);
    await prefs.setBool(_acceptedKey, accepted);
  }

  /// Shows the consent popup when it has never been answered.
  /// Returns the player's answer (true = accepted). No-op when
  /// already answered.
  static Future<bool> ensureAsked(BuildContext context, {
    required bool dark,
    required String language,
  }) async {
    if (await answered) return await accepted;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        String tr(String eg, String sa, String en) =>
            language == 'English'
                ? en
                : language == 'العربية (السعودية)'
                    ? sa
                    : eg;
        final ink = KivooTheme.ink(dark);
        final muted = KivooTheme.mutedFor(dark);
        return PopScope(
          canPop: false,
          child: AlertDialog(
            backgroundColor:
                dark ? const Color(0xFF14102A) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Text(
              tr(
                'بياناتك بتتخزن فين؟ 🔒',
                'أين تُخزَّن بياناتك؟ 🔒',
                'Where is your data stored? 🔒',
              ),
              style: TextStyle(color: ink, fontWeight: FontWeight.w900),
            ),
            content: Text(
              tr(
                'تقدّمك في البلياردو (الكوينز، العصيان، الكؤوس، المهام) بيتخزن على جهازك بس، ومش بيتبعت لأي حد ولا لأي معلنين. لما الأونلاين يشتغل هنسألك تاني قبل ما أي حاجة تترفع على السيرفر.',
                'تقدّمك في البلياردو (العملات، العصي، الكؤوس، المهام) يُخزَّن على جهازك فقط، ولا يُرسَل إلى أي طرف أو معلنين. وعندما يعمل الأونلاين سنسألك مجددًا قبل رفع أي شيء إلى الخادم.',
                'Your pool progress (coins, cues, trophies, missions) is stored on this device only — nothing is sent anywhere or shared with advertisers. When online play launches we will ask again before anything is uploaded to a server.',
              ),
              style: TextStyle(color: muted, fontSize: 13, height: 1.6),
            ),
            actions: [
              TextButton(
                onPressed: () =>
                    Navigator.of(dialogContext).pop(false),
                child: Text(
                  tr('مش موافق', 'غير موافق', 'Not now'),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.of(dialogContext).pop(true),
                style: FilledButton.styleFrom(
                  backgroundColor: KivooTheme.violet,
                  foregroundColor: Colors.white,
                ),
                child: Text(
                  tr('موافق', 'موافق', 'I understand'),
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
        );
      },
    );
    final acceptedAnswer = result ?? false;
    await _record(acceptedAnswer);
    return acceptedAnswer;
  }
}
