import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_links.dart';
import '../config/app_theme.dart';
import '../config/localization.dart';
import '../services/firebase_auth_service.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_options.dart';
import 'pool_settings.dart';
import 'pool_sheets.dart';
import 'pool_social.dart';
import 'pool_hub_theme.dart';

/// The full Pool Settings screen (video 4 walkthrough, in Kivoo's
/// system and colours).
///
/// Rows run in the video's order: ACCOUNT (real Firebase auth state —
/// nothing faked), MORE (every option, each doing what its label
/// says), INFO (help, minigames, credits, the app's real version).
///
/// Language switches rebuild this screen immediately (local
/// [_language] state + the app-wide [appLocale]); already-open pool
/// screens keep the language they were opened with until re-entered —
/// the same as the rest of Kivoo, where pushed routes hold the
/// language snapshot they were built with.
class PoolSettingsScreen extends StatefulWidget {
  const PoolSettingsScreen({
    super.key,
    required this.myUid,
    required this.myName,
    required this.currentLanguage,
    required this.isDarkMode,
    required this.onLogout,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// GUEST PERSISTENCE (2026-12-06): the app-root logout. The settings
  /// "Log out" row calls this instead of signing out directly, so a
  /// guest logging out from pool settings gets the soft logout (same
  /// guest back), exactly like logging out from home.
  final Future<void> Function() onLogout;

  @override
  State<PoolSettingsScreen> createState() => _PoolSettingsScreenState();
}

class _PoolSettingsScreenState extends State<PoolSettingsScreen> {
  final _settings = PoolSettingsService();
  final _social = PoolSocialService();

  String _language = 'English';
  bool _loading = true;

  User? _user;

  bool _targetedAds = false;
  PoolVipBadgeVisibility _vipBadge = PoolVipBadgeVisibility.everyone;
  bool _tableStickers = true;
  PoolCueSensitivity _sensitivity = PoolCueSensitivity.normal;
  bool _vibration = true;
  bool _tapToAim = false;
  bool _tapToShoot = false;
  bool _aimingWheel = true;
  bool _disableGuidelineOffline = false;
  PoolPowerBarLocation _powerLocation = PoolPowerBarLocation.right;
  PoolPowerBarOrientation _powerOrientation =
      PoolPowerBarOrientation.horizontal;
  PoolPowerBarType _powerType = PoolPowerBarType.classic;
  bool _disableChat = false;
  PoolVipBadgeVisibility _allowAddFriend = PoolVipBadgeVisibility.everyone;
  PoolPrivacyScope _allowChallenges = PoolPrivacyScope.everyone;
  PoolPrivacyScope _allowLobbyInvites = PoolPrivacyScope.everyone;
  bool _showOnlineStatus = true;
  bool _notifyFriendOnline = true;
  bool _visibleToSuggested = true;
  PoolSpectatorScope _spectators = PoolSpectatorScope.all;
  PoolCheeringScope _cheering = PoolCheeringScope.all;
  bool _passNotifications = true;
  bool _autoRotate = false;

  String _chatPackId = 'classic';
  String _chatPackName = 'Classic';
  List<String> _chatOrder = const <String>[];

  String _tr(String eg, String sa, String en) => _language == 'English'
      ? en
      : _language == 'العربية (السعودية)'
          ? sa
          : eg;

  @override
  void initState() {
    super.initState();
    _language = widget.currentLanguage;
    _load();
  }


  /// Reads the signed-in user without assuming Firebase was started. With no
  /// app, FirebaseAuth.instance throws; the screen still has to draw, so a
  /// missing app reads as "no user" instead of taking the whole screen down.
  User? _currentUserOrNull() {
    try {
      return FirebaseAuth.instance.currentUser;
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    final targetedAds = await _settings.targetedAds();
    final vipBadge = await _settings.vipBadgeVisibility();
    final stickers = await _settings.tableStickers();
    final sensitivity = await _settings.cueSensitivity();
    final vibration = await _settings.vibrationEnabled();
    final tapToAim = await _settings.tapToAim();
    final tapToShoot = await _settings.tapToShoot();
    final aimingWheel = await _settings.aimingWheel();
    final disableGuideline = await _settings.disableGuidelineOffline();
    final powerLocation = await _settings.powerBarLocation();
    final powerOrientation = await _settings.powerBarOrientation();
    final powerType = await _settings.powerBarType();
    final disableChat = await _settings.disableChat();
    final allowAddFriend = await _settings.allowAddFriend();
    final allowChallenges = await _settings.allowChallenges();
    final allowLobbyInvites = await _settings.allowLobbyInvites();
    final showOnlineStatus = await _settings.showOnlineStatus();
    final notifyFriendOnline = await _settings.notifyFriendOnline();
    final visibleToSuggested = await _settings.visibleToSuggested();
    final spectators = await _settings.spectators();
    final cheering = await _settings.cheering();
    final passNotifications = await _settings.passNotifications();
    final autoRotate = await _settings.autoRotate();
    final chatPackId = await _social.equippedChatId();
    final pack = kPoolChatPacks.firstWhere(
      (p) => p.id == chatPackId,
      orElse: () => kPoolChatPacks.first,
    );
    final chatOrder =
        await _settings.chatOrderForPack(pack.id, pack.phrases);
    if (!mounted) return;
    setState(() {
      _user = _currentUserOrNull();
      _targetedAds = targetedAds;
      _vipBadge = vipBadge;
      _tableStickers = stickers;
      _sensitivity = sensitivity;
      _vibration = vibration;
      _tapToAim = tapToAim;
      _tapToShoot = tapToShoot;
      _aimingWheel = aimingWheel;
      _disableGuidelineOffline = disableGuideline;
      _powerLocation = powerLocation;
      _powerOrientation = powerOrientation;
      _powerType = powerType;
      _disableChat = disableChat;
      _allowAddFriend = allowAddFriend;
      _allowChallenges = allowChallenges;
      _allowLobbyInvites = allowLobbyInvites;
      _showOnlineStatus = showOnlineStatus;
      _notifyFriendOnline = notifyFriendOnline;
      _visibleToSuggested = visibleToSuggested;
      _spectators = spectators;
      _cheering = cheering;
      _passNotifications = passNotifications;
      _autoRotate = autoRotate;
      _chatPackId = pack.id;
      _chatPackName = _language == 'English' ? pack.nameEn : pack.nameAr;
      _chatOrder = chatOrder;
      _loading = false;
    });
  }

  void _banner(String message, {AppBannerType type = AppBannerType.info}) {
    if (!mounted) return;
    AppBanner.show(context, message, type: type);
  }

  bool get _googleLinked =>
      _user?.providerData.any((p) => p.providerId == 'google.com') ?? false;

  bool get _facebookLinked =>
      _user?.providerData.any((p) => p.providerId == 'facebook.com') ??
      false;

  String get _googleEmail {
    for (final p in _user?.providerData ?? const <UserInfo>[]) {
      if (p.providerId == 'google.com' && (p.email ?? '').isNotEmpty) {
        return p.email!;
      }
    }
    return _user?.email ?? '';
  }

  // ------------------------------------------------------------------
  // Account
  // ------------------------------------------------------------------

  Future<void> _onFacebookRow() async {
    SoundManager.playClick();
    if (_facebookLinked) {
      final info = _user?.providerData.firstWhere(
        (p) => p.providerId == 'facebook.com',
      );
      await _showInfoSheet(
        title: _tr('فيسبوك', 'فيسبوك', 'Facebook'),
        lines: <String>[
          _tr('متصل', 'متصل', 'Logged In'),
          if ((info?.displayName ?? '').isNotEmpty) info!.displayName!,
          if ((info?.email ?? '').isNotEmpty) info!.email!,
        ],
      );
      return;
    }
    // Honest: Facebook login is not wired in Kivoo yet — dev mode,
    // needs business verification. Never fake a login.
    await _showInfoSheet(
      title: _tr('فيسبوك', 'فيسبوك', 'Facebook'),
      lines: <String>[
        _tr('مش متصل', 'غير متصل', 'Not connected'),
        _tr(
          'تسجيل الدخول بفيسبوك لسه متوصلش في كيفو — التطبيق في وضع المطورين ومحتاج توثيق الأعمال الأول.',
          'تسجيل الدخول بفيسبوك لم يُوصَّل بعد في كيفو — التطبيق في وضع المطوّرين ويحتاج توثيق الأعمال أولًا.',
          'Facebook login is not wired in Kivoo yet — the app is in dev mode and needs business verification first.',
        ),
      ],
    );
  }

  Future<void> _onGoogleRow() async {
    SoundManager.playClick();
    if (_googleLinked) {
      final email = _googleEmail;
      final switchAccount = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(_tr('جوجل', 'جوجل', 'Google')),
          content: Text(
            _tr(
              'متصل كـ $email. عاوز تبدّل الحساب؟',
              'متصل كـ $email. هل تريد تبديل الحساب؟',
              'Signed in as $email. Switch account?',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(_tr('بدّل الحساب', 'بدّل الحساب', 'Switch account')),
            ),
          ],
        ),
      );
      if (switchAccount != true || !mounted) return;
      await FirebaseAuthService.signOut();
      await _signInWithGoogle();
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_tr('تسجيل الدخول بجوجل', 'تسجيل الدخول بجوجل', 'Sign in with Google')),
        content: Text(
          _tr(
            'هتسجّل دخول بحساب جوجل بتاعك في كيفو. كمّل؟',
            'ستسجّل دخولك بحساب جوجل في كيفو. متابعة؟',
            'Sign in to Kivoo with your Google account. Continue?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(_tr('كمّل', 'متابعة', 'Continue')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await _signInWithGoogle();
  }

  Future<void> _signInWithGoogle() async {
    try {
      await FirebaseAuthService.signInWithGoogle();
      await _load();
      if (!mounted) return;
      if (FirebaseAuth.instance.currentUser == null) {
        _banner(
          _tr('تسجيل الدخول اتلغى', 'أُلغي تسجيل الدخول', 'Sign-in was cancelled'),
          type: AppBannerType.info,
        );
      }
    } catch (e) {
      _banner(
        _tr(
          'تسجيل الدخول بجوجل فشل — جرّب تاني',
          'فشل تسجيل الدخول بجوجل — حاول مجددًا',
          'Google sign-in failed — try again',
        ),
        type: AppBannerType.error,
      );
    }
  }

  Future<void> _onKivooIdRow() async {
    SoundManager.playClick();
    final user = _user;
    if (user == null) {
      await _showInfoSheet(
        title: _tr('حساب كيفو', 'حساب كيفو', 'Kivoo ID'),
        lines: <String>[
          _tr(
            'مش مسجّل دخول — سجّل بجوجل أو برقم التليفون من شاشة الدخول.',
            'لست مسجّلًا دخولك — سجّل بجوجل أو برقم الهاتف من شاشة الدخول.',
            'Not signed in — sign in with Google or your phone number from the login screen.',
          ),
        ],
      );
      return;
    }
    final providers =
        user.providerData.map((p) => p.providerId).join(', ');
    await _showInfoSheet(
      title: _tr('حساب كيفو', 'حساب كيفو', 'Kivoo ID'),
      lines: <String>[
        user.isAnonymous
            ? _tr('ضيف', 'ضيف', 'Guest')
            : _tr('مسجّل دخول', 'مسجّل دخول', 'Logged In'),
        if ((user.displayName ?? '').isNotEmpty) user.displayName!,
        if ((user.email ?? '').isNotEmpty) user.email!,
        'UID: ${user.uid}',
        if (providers.isNotEmpty)
          '${_tr('طرق الدخول', 'طرق الدخول', 'Providers')}: $providers',
      ],
    );
  }

  Future<void> _onLogout() async {
    SoundManager.playClick();
    if (_user == null) {
      _banner(
        _tr('أنت مش مسجّل دخول أصلاً', 'لست مسجّلًا دخولك', 'You are not signed in'),
      );
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_tr('تسجيل الخروج؟', 'تسجيل الخروج؟', 'Log out?')),
        content: Text(
          _tr(
            'هتخرج من حسابك وترجع لشاشة الدخول.',
            'ستخرج من حسابك وتعود إلى شاشة الدخول.',
            'You will be signed out and taken back to the login screen.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(_tr('اخرج', 'اخرج', 'Log out')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    // GUEST PERSISTENCE (2026-12-06): go through the app-root logout,
    // never sign out directly. For a guest that is a SOFT logout (the
    // Firebase session stays alive so the guest button returns the
    // SAME account); for anyone else it is a real sign-out. _logout
    // switches the app root to the login screen; popping to the root
    // clears the pushed pool routes so it shows.
    await widget.onLogout();
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  // ------------------------------------------------------------------
  // Delete account (double confirmation, then real delete)
  // ------------------------------------------------------------------

  Future<void> _onDeleteAccount() async {
    SoundManager.playClick();
    final user = _user;
    if (user == null) {
      _banner(
        _tr('مفيش حساب مسجّل عشان يتمسح', 'لا يوجد حساب مسجّل لحذفه', 'No signed-in account to delete'),
        type: AppBannerType.error,
      );
      return;
    }
    // Dialog 1: warning.
    final warned = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          _tr('مسح الحساب؟', 'حذف الحساب؟', 'Delete account?'),
          style: const TextStyle(color: Colors.redAccent),
        ),
        content: Text(
          _tr(
            'هيمسح حسابك وكل بياناتك في كيفو نهائياً — مفيش رجوع. متأكد؟',
            'سيحذف حسابك وكل بياناتك في كيفو نهائيًا — بلا رجعة. هل أنت متأكد؟',
            'This permanently deletes your account and all your Kivoo data — there is no undo. Are you sure?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: Text(_tr('أيوه، امسح', 'نعم، احذف', 'Yes, delete')),
          ),
        ],
      ),
    );
    if (warned != true || !mounted) return;
    // Dialog 2: type DELETE to confirm.
    final controller = TextEditingController();
    var errorText = '';
    final typedOk = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setDialogState) => AlertDialog(
          title: Text(_tr('تأكيد أخير', 'تأكيد أخير', 'Final confirmation')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _tr(
                  'اكتب DELETE عشان تأكد مسح الحساب نهائياً.',
                  'اكتب DELETE لتأكيد حذف الحساب نهائيًا.',
                  'Type DELETE to confirm permanently deleting your account.',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  hintText: 'DELETE',
                  errorText: errorText.isEmpty ? null : errorText,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) {
                  if (errorText.isNotEmpty) {
                    setDialogState(() => errorText = '');
                  }
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
            ),
            FilledButton(
              onPressed: () {
                if (poolDeleteAccountSecondConfirm(controller.text)) {
                  Navigator.pop(c, true);
                } else {
                  setDialogState(
                    () => errorText = _tr(
                      'اكتب DELETE بالظبط',
                      'اكتب DELETE بالضبط',
                      'Type DELETE exactly',
                    ),
                  );
                }
              },
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              child: Text(_tr('امسح الحساب', 'احذف الحساب', 'Delete account')),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (typedOk != true || !mounted) return;
    try {
      final uid = user.uid;
      await FirebaseFirestore.instance.collection('users').doc(uid).delete();
      await user.delete();
      await FirebaseAuthService.signOut();
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'requires-recent-login') {
        _banner(
          _tr(
            'لازم تسجّل دخول تاني الأول (خرج وادخل بحسابك) وبعدين امسح الحساب.',
            'يجب أن تسجّل دخولك مجددًا أولًا (اخرج وادخل بحسابك) ثم احذف الحساب.',
            'Please log in again first (log out and sign back in), then delete your account.',
          ),
          type: AppBannerType.error,
        );
      } else {
        _banner(
          _tr(
            'مسح الحساب فشل — جرّب تاني',
            'فشل حذف الحساب — حاول مجددًا',
            'Deleting your account failed — try again',
          ),
          type: AppBannerType.error,
        );
      }
    } catch (_) {
      _banner(
        _tr(
          'مسح الحساب فشل — جرّب تاني',
          'فشل حذف الحساب — حاول مجددًا',
          'Deleting your account failed — try again',
        ),
        type: AppBannerType.error,
      );
    }
  }

  // ------------------------------------------------------------------
  // More rows
  // ------------------------------------------------------------------

  void _onMoreGames() {
    SoundManager.playClick();
    // Out of the pool world, back to Kivoo home (the games hub).
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _openLink(Uri uri) async {
    SoundManager.playClick();
    final ok = await AppLinks.open(uri);
    if (!ok && mounted) {
      _banner(
        _tr(
          'الرابط متفتحش — جرّب تاني',
          'تعذّر فتح الرابط — حاول مجددًا',
          'Could not open the link — try again',
        ),
        type: AppBannerType.error,
      );
    }
  }

  Future<void> _onNewsRewards() async {
    SoundManager.playClick();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final dark = widget.isDarkMode;
        final ink = KivooTheme.ink(dark);
        final muted = KivooTheme.mutedFor(dark);
        Widget socialButton(String label, IconData icon) {
          return Expanded(
            child: InkWell(
              onTap: () async {
                // No per-network Kivoo page exists in the repo, so every
                // icon opens the Kivoo web app itself.
                await AppLinks.open(Uri.parse(AppLinks.webBase));
              },
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: KivooTheme.violet.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    Icon(icon, color: KivooTheme.violetLight),
                    const SizedBox(height: 4),
                    Text(
                      label,
                      style: TextStyle(
                        color: ink,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        return Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF14102A) : Colors.white,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                _tr('الأخبار والهدايا المجانية', 'الأخبار والهدايا المجانية', 'News & FREE Rewards'),
                style: TextStyle(
                  color: ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _tr(
                  'تابع كيفو — الصفحات الرسمية لسه بتتجهز، والروابط دي بتفتح تطبيق كيفو على الويب.',
                  'تابع كيفو — الصفحات الرسمية ما زالت تُجهَّز، وهذه الروابط تفتح تطبيق كيفو على الويب.',
                  'Follow Kivoo — the official pages are still being set up, so these links open the Kivoo web app.',
                ),
                style: TextStyle(color: muted, fontSize: 13),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  socialButton('Facebook', Icons.facebook_rounded),
                  const SizedBox(width: 8),
                  socialButton('Instagram', Icons.camera_alt_rounded),
                  const SizedBox(width: 8),
                  socialButton('X', Icons.close_rounded),
                  const SizedBox(width: 8),
                  socialButton('TikTok', Icons.music_note_rounded),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  onPressed: () async {
                    final granted = await claimPoolFreeReward();
                    if (!sheetContext.mounted) return;
                    Navigator.of(sheetContext).pop();
                    _banner(
                      granted
                          ? _tr(
                              'هدية اليوم: +1,000 🪙 🎁',
                              'هدية اليوم: +1,000 🪙 🎁',
                              'Today\'s gift: +1,000 🪙 🎁',
                            )
                          : _tr(
                              'استلمت هدية النهاردة خلاص — تعال بكرة 🎁',
                              'استلمت هدية اليوم بالفعل — عُد غدًا 🎁',
                              'Already claimed today\'s gift — come back tomorrow 🎁',
                            ),
                      type: granted
                          ? AppBannerType.success
                          : AppBannerType.info,
                    );
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: KivooTheme.goldCoin,
                    foregroundColor: const Color(0xFF201600),
                  ),
                  icon: const Icon(Icons.card_giftcard_rounded),
                  label: Text(
                    _tr('هدية مجانية', 'هدية مجانية', 'Free Rewards'),
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _onLanguage() async {
    SoundManager.playClick();
    final options = AppLocalizations.languageOptions();
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final dark = widget.isDarkMode;
        final ink = KivooTheme.ink(dark);
        final muted = KivooTheme.mutedFor(dark);
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF14102A) : Colors.white,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              for (final option in options)
                Material(
                  color: Colors.transparent,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      option.value,
                      style: TextStyle(
                        color: ink,
                        fontWeight: option.key == _language
                            ? FontWeight.w900
                            : FontWeight.w600,
                      ),
                    ),
                    trailing: option.key == _language
                        ? const Icon(
                            Icons.check_rounded,
                            color: KivooTheme.violetLight,
                          )
                        : null,
                    onTap: () => Navigator.of(sheetContext).pop(option.key),
                  ),
                ),
            ],
          ),
        );
      },
    );
    if (selected == null || selected == _language || !mounted) return;
    // Mirror the main Settings panel: appLocale rebuilds the app,
    // and the choice persists under 'kivoo_language'.
    appLocale.setLanguage(selected);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('kivoo_language', selected);
    } catch (_) {}
    if (!mounted) return;
    setState(() => _language = selected);
    await _load();
  }

  Future<void> _onSound() async {
    SoundManager.playClick();
    var musicOn = SoundManager.isMusicEnabled;
    var sfxOn = SoundManager.isSfxEnabled;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final dark = widget.isDarkMode;
        final muted = KivooTheme.mutedFor(dark);
        return StatefulBuilder(
          builder: (context, setSheetState) => Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            decoration: BoxDecoration(
              color: dark ? const Color(0xFF14102A) : Colors.white,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: muted.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                _sheetSwitch(
                  dark: dark,
                  icon: Icons.music_note_rounded,
                  title: _tr('الموسيقى', 'الموسيقى', 'Music'),
                  subtitle: _tr(
                    'بتشتغل في الصفحة الرئيسية — وبتقف جوه الجيم',
                    'تعمل في الصفحة الرئيسية — وتتوقف داخل الجيم',
                    'Plays on Home — off during matches',
                  ),
                  value: musicOn,
                  onChanged: (_) async {
                    await SoundManager.toggleMute();
                    setSheetState(
                      () => musicOn = SoundManager.isMusicEnabled,
                    );
                  },
                ),
                const SizedBox(height: 10),
                _sheetSwitch(
                  dark: dark,
                  icon: Icons.volume_up_rounded,
                  title: _tr('المؤثرات الصوتية', 'المؤثرات الصوتية', 'Sound effects'),
                  subtitle: _tr(
                    'صوت الضربات والفوز والخسارة',
                    'صوت الضربات والفوز والخسارة',
                    'Shot, win and lose sounds',
                  ),
                  value: sfxOn,
                  onChanged: (v) async {
                    await SoundManager.setSfxEnabled(v);
                    setSheetState(() => sfxOn = v);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
    if (mounted) setState(() {});
  }

  Future<void> _onChatOrder() async {
    SoundManager.playClick();
    var order = List<String>.from(_chatOrder);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        final dark = widget.isDarkMode;
        final ink = KivooTheme.ink(dark);
        final muted = KivooTheme.mutedFor(dark);
        return Container(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.8,
          ),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF14102A) : Colors.white,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: StatefulBuilder(
            builder: (context, setSheetState) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: muted.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  _tr(
                    'ترتيب الشات — $_chatPackName',
                    'ترتيب الشات — $_chatPackName',
                    'Chat order — $_chatPackName',
                  ),
                  style: TextStyle(
                    color: ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _tr(
                    'اسحب الجمل عشان ترتّبها — الترتيب ده هو اللي هيظهر في الشات في الماتشات الأونلاين.',
                    'اسحب الجمل لترتيبها — هذا الترتيب هو الذي سيظهر في الشات في المباريات أونلاين.',
                    'Drag phrases to reorder them — this order is what shows in match chat online.',
                  ),
                  style: TextStyle(color: muted, fontSize: 13),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ReorderableListView.builder(
                    shrinkWrap: true,
                    itemCount: order.length,
                    onReorder: (oldIndex, newIndex) async {
                      setSheetState(() {
                        if (newIndex > oldIndex) newIndex -= 1;
                        final item = order.removeAt(oldIndex);
                        order.insert(newIndex, item);
                      });
                      await _settings.setChatOrderForPack(_chatPackId, order);
                      if (mounted) setState(() => _chatOrder = order);
                    },
                    itemBuilder: (context, index) => Material(
                      key: ValueKey<String>(order[index]),
                      color: Colors.transparent,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: dark
                              ? Colors.white.withValues(alpha: 0.05)
                              : Colors.black.withValues(alpha: 0.04),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: dark
                                ? Colors.white.withValues(alpha: 0.10)
                                : Colors.black.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.drag_handle_rounded,
                              color: KivooTheme.violetLight,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                order[index],
                                style: TextStyle(
                                  color: ink,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showInfoSheet({
    required String title,
    required List<String> lines,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final dark = widget.isDarkMode;
        final ink = KivooTheme.ink(dark);
        final muted = KivooTheme.mutedFor(dark);
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF14102A) : Colors.white,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                style: TextStyle(
                  color: ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 10),
              for (final line in lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    line,
                    style: TextStyle(color: ink, fontSize: 14),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _onHelpSupport() async {
    SoundManager.playClick();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final dark = widget.isDarkMode;
        final ink = KivooTheme.ink(dark);
        final muted = KivooTheme.mutedFor(dark);
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF14102A) : Colors.white,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                _tr('المساعدة والدعم', 'المساعدة والدعم', 'Help & Support'),
                style: TextStyle(
                  color: ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _tr(
                  'عندك مشكلة أو اقتراح؟ ابعتلنا إيميل وهنرد عليك.',
                  'لديك مشكلة أو اقتراح؟ أرسل لنا إيميلًا وسنرد عليك.',
                  'Got a problem or a suggestion? Email us and we will get back to you.',
                ),
                style: TextStyle(color: muted, fontSize: 13),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  onPressed: () async {
                    Navigator.of(sheetContext).pop();
                    await launchUrl(
                      Uri.parse('mailto:services.kivoo@gmail.com'),
                    );
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: KivooTheme.violet,
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.email_rounded),
                  label: Text(
                    _tr('تواصل معنا', 'تواصل معنا', 'Contact Us'),
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Center(
                child: Text(
                  'services.kivoo@gmail.com',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _onMiniGamesInfo() async {
    SoundManager.playClick();
    await _showInfoSheet(
      title: _tr('الألعاب الصغيرة', 'الألعاب الصغيرة', 'Mini Games Information'),
      lines: <String>[
        _tr(
          'الألعاب الصغيرة (زي Spin & Win) لسه مجتش — هتيجي في المرحلة الجاية بعد الأونلاين.',
          'الألعاب الصغيرة (مثل Spin & Win) لم تأتِ بعد — تأتي في المرحلة القادمة بعد الأونلاين.',
          'Minigames (like Spin & Win) have not arrived yet — they come in the next stage, after online play.',
        ),
      ],
    );
  }

  Future<void> _onCredits() async {
    SoundManager.playClick();
    await _showInfoSheet(
      title: _tr('فريق العمل', 'فريق العمل', 'Credits'),
      lines: <String>[
        _tr('كيفو — من تطوير ميجا (يوسف)', 'كيفو — من تطوير ميجا (يوسف)', 'Kivoo — built by Mega (Youssef)'),
        _tr('الاختبار: سلمى', 'الاختبار: سلمى', 'Testing: Salma'),
        _tr('مبني بـ Flutter', 'مبني بـ Flutter', 'Built with Flutter'),
      ],
    );
  }

  Future<void> _onGameOptions() async {
    await showPoolOptionsSheet(
      context,
      dark: widget.isDarkMode,
      language: _language,
      matchFinished: true,
      onAimGuideChanged: _load,
      onForfeit: () {},
    );
  }

  // ------------------------------------------------------------------
  // Row builders
  // ------------------------------------------------------------------

  Widget _section(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
      child: Text(
        title,
        style: const TextStyle(
          color: KivooTheme.violetLight,
          fontSize: 12,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _tile({
    required IconData icon,
    required String title,
    String? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
    bool danger = false,
  }) {
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.black.withValues(alpha: 0.08),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: ListTile(
          onTap: onTap,
          leading: Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: (danger ? Colors.red : KivooTheme.violet)
                  .withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              icon,
              color: danger ? Colors.redAccent : KivooTheme.violetLight,
              size: 20,
            ),
          ),
          title: Text(
            title,
            style: TextStyle(
              color: danger ? Colors.redAccent : ink,
              fontWeight: FontWeight.w800,
              fontSize: 15,
            ),
          ),
          subtitle: subtitle == null
              ? null
              : Text(
                  subtitle,
                  style: TextStyle(color: muted, fontSize: 12),
                ),
          trailing: trailing ??
              Icon(Icons.chevron_right_rounded, color: muted),
        ),
      ),
    );
  }

  Widget _switchTile({
    required IconData icon,
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.black.withValues(alpha: 0.08),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: KivooTheme.violet.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: KivooTheme.violetLight, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
              ],
            ),
          ),
          Switch(
            value: value,
            activeThumbColor: KivooTheme.violet,
            onChanged: (v) {
              SoundManager.playClick();
              onChanged(v);
            },
          ),
        ],
      ),
    );
  }

  Widget _segmentedTile<T>({
    required IconData icon,
    required String title,
    String? subtitle,
    required List<(T, String)> options,
    required T selected,
    required ValueChanged<T> onSelected,
  }) {
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.black.withValues(alpha: 0.08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: KivooTheme.violet.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: KivooTheme.violetLight, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<T>(
              segments: <ButtonSegment<T>>[
                for (final (value, label) in options)
                  ButtonSegment<T>(value: value, label: Text(label)),
              ],
              selected: <T>{selected},
              onSelectionChanged: (s) {
                SoundManager.playClick();
                onSelected(s.first);
              },
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                selectedBackgroundColor:
                    KivooTheme.violet.withValues(alpha: 0.35),
                selectedForegroundColor: ink,
                foregroundColor: muted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sheetSwitch({
    required bool dark,
    required IconData icon,
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: KivooTheme.violet.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: KivooTheme.violetLight, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
              if (subtitle != null)
                Text(subtitle, style: TextStyle(color: muted, fontSize: 12)),
            ],
          ),
        ),
        Switch(
          value: value,
          activeThumbColor: KivooTheme.violet,
          onChanged: onChanged,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);

    return Scaffold(
      backgroundColor: KivooTheme.neonBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: ink),
          onPressed: () {
            SoundManager.playClick();
            Navigator.of(context).pop();
          },
          tooltip: _tr('رجوع', 'رجوع', 'Back'),
        ),
        title: Text(
          _tr('الإعدادات', 'الإعدادات', 'Settings'),
          style: TextStyle(color: ink, fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
      ),
      body: Container(
        width: double.infinity,
        decoration: KivooTheme.background(dark),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ---------------- ACCOUNT ----------------
                    _section(_tr('الحساب', 'الحساب', 'ACCOUNT')),
                    _tile(
                      icon: Icons.facebook_rounded,
                      title: _tr('تسجيل الدخول بفيسبوك', 'تسجيل الدخول بفيسبوك', 'Login with Facebook'),
                      subtitle: _facebookLinked
                          ? _tr('متصل', 'متصل', 'Logged In')
                          : _tr('مش متصل', 'غير متصل', 'Not connected'),
                      onTap: _onFacebookRow,
                    ),
                    _tile(
                      icon: Icons.g_mobiledata_rounded,
                      title: _tr('تسجيل الدخول بجوجل', 'تسجيل الدخول بجوجل', 'Login with Google'),
                      subtitle: _googleLinked
                          ? '${_tr('متصل', 'متصل', 'Logged In')} • $_googleEmail'
                          : _tr('مش متصل — دوس عشان تسجّل', 'غير متصل — اضغط للتسجيل', 'Not connected — tap to sign in'),
                      onTap: _onGoogleRow,
                    ),
                    _tile(
                      icon: Icons.badge_rounded,
                      title: _tr('تسجيل الدخول بـ Kivoo ID', 'تسجيل الدخول بـ Kivoo ID', 'Login with Kivoo ID'),
                      subtitle: _user == null
                          ? _tr('مش مسجّل دخول', 'لست مسجّلًا دخولك', 'Not signed in')
                          : _user!.isAnonymous
                              ? _tr('ضيف', 'ضيف', 'Guest')
                              : '${_tr('مسجّل دخول', 'مسجّل دخول', 'Logged In')} • ${_user!.email ?? _user!.uid}',
                      onTap: _onKivooIdRow,
                    ),
                    _tile(
                      icon: Icons.logout_rounded,
                      title: _tr('تسجيل الخروج', 'تسجيل الخروج', 'Logout'),
                      subtitle: _tr(
                        'اخرج من حسابك وارجع لشاشة الدخول',
                        'اخرج من حسابك وعُد إلى شاشة الدخول',
                        'Sign out and go back to the login screen',
                      ),
                      onTap: _onLogout,
                    ),

                    // ---------------- MORE ----------------
                    _section(_tr('المزيد', 'المزيد', 'MORE')),
                    _tile(
                      icon: Icons.games_rounded,
                      title: _tr('ألعاب تانية', 'ألعاب أخرى', 'More Games'),
                      subtitle: _tr(
                        'ارجع للصفحة الرئيسية بتاعة كيفو',
                        'عُد إلى الصفحة الرئيسية لكيفو',
                        'Back to Kivoo home',
                      ),
                      onTap: _onMoreGames,
                    ),
                    _tile(
                      icon: Icons.description_rounded,
                      title: _tr('الشروط والأحكام', 'الشروط والأحكام', 'Terms & Conditions'),
                      onTap: () => _openLink(AppLinks.termsOfService),
                    ),
                    _tile(
                      icon: Icons.newspaper_rounded,
                      title: _tr('الأخبار والهدايا المجانية', 'الأخبار والهدايا المجانية', 'News & FREE Rewards'),
                      subtitle: _tr(
                        'تابع كيفو واستلم هديتك اليومية',
                        'تابع كيفو واستلم هديتك اليومية',
                        'Follow Kivoo and claim your daily gift',
                      ),
                      onTap: _onNewsRewards,
                    ),
                    _tile(
                      icon: Icons.privacy_tip_rounded,
                      title: _tr('سياسة الخصوصية', 'سياسة الخصوصية', 'Privacy Policy'),
                      onTap: () => _openLink(AppLinks.privacyPolicy),
                    ),
                    _segmentedTile<bool>(
                      icon: Icons.ads_click_rounded,
                      title: _tr('إعلانات موجّهة', 'إعلانات موجّهة', 'Targeted Advertisement'),
                      subtitle: _tr(
                        'اسمح بإعلانات على حسب اهتماماتك ولا لأ',
                        'اسمح بإعلانات حسب اهتماماتك أم لا',
                        'Allow ads based on your interests or not',
                      ),
                      options: <(bool, String)>[
                        (false, _tr('مش مسموح', 'غير مسموح', 'Don\'t Allow')),
                        (true, _tr('مسموح', 'مسموح', 'Allow')),
                      ],
                      selected: _targetedAds,
                      onSelected: (v) async {
                        await _settings.setTargetedAds(v);
                        if (mounted) setState(() => _targetedAds = v);
                      },
                    ),
                    _tile(
                      icon: Icons.school_rounded,
                      title: _tr('شرح اللعبة', 'شرح اللعبة', 'Tutorial'),
                      subtitle: _tr('إزاي تلعب بلياردو 8', 'كيف تلعب بلياردو 8', 'How to play 8 Ball Pool'),
                      onTap: () => showPoolHowToPlaySheet(
                        context,
                        dark: dark,
                        language: _language,
                      ),
                    ),
                    _tile(
                      icon: Icons.undo_rounded,
                      title: _tr('ضربة الباند', 'ضربة الحافة', 'Cushion Shot'),
                      subtitle: _tr(
                        'دليل ضربات الباند والضربات الحيلية',
                        'دليل ضربات الحافة والضربات الحيلية',
                        'Cushion and trick-shot guide',
                      ),
                      onTap: () => showPoolCushionShotSheet(
                        context,
                        dark: dark,
                        language: _language,
                      ),
                    ),
                    _tile(
                      icon: Icons.delete_forever_rounded,
                      title: _tr('مسح الحساب', 'حذف الحساب', 'Delete Account'),
                      subtitle: _tr(
                        'امسح حسابك وبياناتك نهائياً',
                        'احذف حسابك وبياناتك نهائيًا',
                        'Permanently delete your account and data',
                      ),
                      onTap: _onDeleteAccount,
                      danger: true,
                    ),
                    _tile(
                      icon: Icons.tune_rounded,
                      title: _tr('خيارات الجيم', 'خيارات الجيم', 'Game Options'),
                      subtitle: _tr(
                        'الموسيقى والصوت والاهتزاز وخط التصويب',
                        'الموسيقى والصوت والاهتزاز وخط التصويب',
                        'Music, sound, vibration and aim guide',
                      ),
                      onTap: _onGameOptions,
                    ),
                    _tile(
                      icon: Icons.language_rounded,
                      title: _tr('اللغة', 'اللغة', 'Language'),
                      subtitle: _language,
                      onTap: _onLanguage,
                    ),
                    _segmentedTile<PoolVipBadgeVisibility>(
                      icon: Icons.verified_rounded,
                      title: _tr('إظهار شارة VIP للخصم', 'إظهار شارة VIP للخصم', 'Show VIP Badge to Opponent'),
                      subtitle: _tr(
                        'الخصم يشوف إنك VIP ولا لأ',
                        'يرى الخصم أنك VIP أم لا',
                        'Whether opponents see your VIP badge',
                      ),
                      options: <(PoolVipBadgeVisibility, String)>[
                        (
                          PoolVipBadgeVisibility.everyone,
                          _tr('للكل', 'للجميع', 'Everyone'),
                        ),
                        (
                          PoolVipBadgeVisibility.noOne,
                          _tr('لحد', 'لأحد', 'No one'),
                        ),
                      ],
                      selected: _vipBadge,
                      onSelected: (v) async {
                        await _settings.setVipBadgeVisibility(v);
                        if (mounted) setState(() => _vipBadge = v);
                      },
                    ),
                    _tile(
                      icon: Icons.volume_up_rounded,
                      title: _tr('الصوت', 'الصوت', 'Sound'),
                      subtitle:
                          '${_tr('الموسيقى', 'الموسيقى', 'Music')}: ${SoundManager.isMusicEnabled ? _tr('شغالة', 'تعمل', 'On') : _tr('مقفولة', 'متوقفة', 'Off')} • ${_tr('المؤثرات', 'المؤثرات', 'SFX')}: ${SoundManager.isSfxEnabled ? _tr('شغالة', 'تعمل', 'On') : _tr('مقفولة', 'متوقفة', 'Off')}',
                      onTap: _onSound,
                    ),
                    _switchTile(
                      icon: Icons.sticky_note_2_rounded,
                      title: _tr('ملصقات الطاولة', 'ملصقات الطاولة', 'Table Stickers'),
                      subtitle: _tr(
                        'شعار K على الطاولة',
                        'شعار K على الطاولة',
                        'The K decal on the felt',
                      ),
                      value: _tableStickers,
                      onChanged: (v) async {
                        await _settings.setTableStickers(v);
                        if (mounted) setState(() => _tableStickers = v);
                      },
                    ),
                    _segmentedTile<PoolCueSensitivity>(
                      icon: Icons.speed_rounded,
                      title: _tr('حساسية العصاية', 'حساسية العصا', 'Cue Sensitivity'),
                      subtitle: _tr(
                        'بطيء 0.6× / عادي 1× / سريع 1.5×',
                        'بطيء 0.6× / عادي 1× / سريع 1.5×',
                        'Slow 0.6× / Normal 1× / Fast 1.5×',
                      ),
                      options: <(PoolCueSensitivity, String)>[
                        (PoolCueSensitivity.slow, _tr('بطيء', 'بطيء', 'Slow')),
                        (
                          PoolCueSensitivity.normal,
                          _tr('عادي', 'عادي', 'Normal'),
                        ),
                        (PoolCueSensitivity.fast, _tr('سريع', 'سريع', 'Fast')),
                      ],
                      selected: _sensitivity,
                      onSelected: (v) async {
                        await _settings.setCueSensitivity(v);
                        if (mounted) setState(() => _sensitivity = v);
                      },
                    ),
                    _switchTile(
                      icon: Icons.vibration_rounded,
                      title: _tr('الاهتزاز', 'الاهتزاز', 'Vibrating'),
                      subtitle: _tr(
                        'اهتزاز خفيف مع كل ضربة',
                        'اهتزاز خفيف مع كل ضربة',
                        'A light buzz on every shot',
                      ),
                      value: _vibration,
                      onChanged: (v) async {
                        await _settings.setVibrationEnabled(v);
                        if (mounted) setState(() => _vibration = v);
                        if (v) PoolHaptics.light();
                      },
                    ),
                    _switchTile(
                      icon: Icons.touch_app_rounded,
                      title: _tr('الدوس للتصويب', 'اللمس للتصويب', 'Tap to Aim'),
                      subtitle: _tr(
                        'دوس على الطاولة عشان توجّه التصويبة',
                        'اضغط على الطاولة لتوجيه التصويبة',
                        'Tap the table to aim',
                      ),
                      value: _tapToAim,
                      onChanged: (v) async {
                        await _settings.setTapToAim(v);
                        if (mounted) setState(() => _tapToAim = v);
                      },
                    ),
                    _switchTile(
                      icon: Icons.play_arrow_rounded,
                      title: _tr('الدوس للضرب', 'اللمس للضرب', 'Tap to Shoot'),
                      subtitle: _tr(
                        'زرار "اضرب!" بيظهر لما تشغّلها — من غيرها الضرب بشدّ العصاية بس',
                        'زر "اضرب!" يظهر عند تفعيلها — بدونها الضرب بسحب العصا فقط',
                        'Shows the "Shoot!" button — off means pull-back only',
                      ),
                      value: _tapToShoot,
                      onChanged: (v) async {
                        await _settings.setTapToShoot(v);
                        if (mounted) setState(() => _tapToShoot = v);
                      },
                    ),
                    _switchTile(
                      icon: Icons.album_rounded,
                      title: _tr('عجلة التصويب', 'عجلة التصويب', 'Aiming Wheel'),
                      subtitle: _tr(
                        'رسمة كورة الكيو اللي بتظبط اللفّة',
                        'رسم كرة الكيو الذي يضبط اللفّة',
                        'The cue-ball diagram that sets spin',
                      ),
                      value: _aimingWheel,
                      onChanged: (v) async {
                        await _settings.setAimingWheel(v);
                        if (mounted) setState(() => _aimingWheel = v);
                      },
                    ),
                    _switchTile(
                      icon: Icons.straight_rounded,
                      title: _tr('إلغاء خط التصويب في الأوفلاين', 'إلغاء خط التصويب في الأوفلاين', 'Disable guideline in Offline Mode'),
                      subtitle: _tr(
                        'بيخفي خط الأيم والكورة الشبح في التدريب وماتشات الكمبيوتر',
                        'يخفي خط التصويب والكرة الشبح في التدريب ومباريات الكمبيوتر',
                        'Hides the aim line + ghost ball in practice and vs-AI matches',
                      ),
                      value: _disableGuidelineOffline,
                      onChanged: (v) async {
                        await _settings.setDisableGuidelineOffline(v);
                        if (mounted) {
                          setState(() => _disableGuidelineOffline = v);
                        }
                      },
                    ),
                    _segmentedTile<PoolPowerBarLocation>(
                      icon: Icons.swap_horiz_rounded,
                      title: _tr('مكان شريط القوة', 'مكان شريط القوة', 'Power Bar Location'),
                      subtitle: _tr(
                        'يمين ولا شمال صف التحكم',
                        'يمين أم يسار صف التحكم',
                        'Left or right side of the controls row',
                      ),
                      options: <(PoolPowerBarLocation, String)>[
                        (
                          PoolPowerBarLocation.left,
                          _tr('شمال', 'يسار', 'Left'),
                        ),
                        (
                          PoolPowerBarLocation.right,
                          _tr('يمين', 'يمين', 'Right'),
                        ),
                      ],
                      selected: _powerLocation,
                      onSelected: (v) async {
                        await _settings.setPowerBarLocation(v);
                        if (mounted) setState(() => _powerLocation = v);
                      },
                    ),
                    _segmentedTile<PoolPowerBarOrientation>(
                      icon: Icons.height_rounded,
                      title: _tr('اتجاه شريط القوة', 'اتجاه شريط القوة', 'Power Bar Orientation'),
                      subtitle: _tr(
                        'أفقي تحت الطاولة ولا عمودي على الجنب',
                        'أفقي تحت الطاولة أم عمودي على الجانب',
                        'Horizontal under the table or vertical on the side',
                      ),
                      options: <(PoolPowerBarOrientation, String)>[
                        (
                          PoolPowerBarOrientation.horizontal,
                          _tr('أفقي', 'أفقي', 'Horizontal'),
                        ),
                        (
                          PoolPowerBarOrientation.vertical,
                          _tr('عمودي', 'عمودي', 'Vertical'),
                        ),
                      ],
                      selected: _powerOrientation,
                      onSelected: (v) async {
                        await _settings.setPowerBarOrientation(v);
                        if (mounted) setState(() => _powerOrientation = v);
                      },
                    ),
                    _segmentedTile<PoolPowerBarType>(
                      icon: Icons.linear_scale_rounded,
                      title: _tr('شكل شريط القوة', 'شكل شريط القوة', 'Power Bar Type'),
                      subtitle: _tr(
                        'كلاسيك / عصري / سلايدر',
                        'كلاسيك / عصري / سلايدر',
                        'Classic / Modern / Slider',
                      ),
                      options: <(PoolPowerBarType, String)>[
                        (
                          PoolPowerBarType.classic,
                          _tr('كلاسيك', 'كلاسيك', 'Classic'),
                        ),
                        (
                          PoolPowerBarType.modern,
                          _tr('عصري', 'عصري', 'Modern'),
                        ),
                        (
                          PoolPowerBarType.slider,
                          _tr('سلايدر', 'سلايدر', 'Slider'),
                        ),
                      ],
                      selected: _powerType,
                      onSelected: (v) async {
                        await _settings.setPowerBarType(v);
                        if (mounted) setState(() => _powerType = v);
                      },
                    ),
                    _switchTile(
                      icon: Icons.chat_bubble_outline_rounded,
                      title: _tr('إلغاء رسايل الشات في الجيم', 'إلغاء رسائل الشات في الجيم', 'Disable In-game Chat Messages'),
                      subtitle: _tr(
                        'لسه مفيش شات في الماتشات المحلية — الخيار ده هيقفل شات الماتشات الأونلاين لما ييجي (المرحلة الجاية)',
                        'لا يوجد شات بعد في المباريات المحلية — هذا الخيار سيوقف شات المباريات أونلاين عند وصوله (المرحلة القادمة)',
                        'No chat UI in local matches yet — this gates online-match chat when it lands (stage 3)',
                      ),
                      value: _disableChat,
                      onChanged: (v) async {
                        await _settings.setDisableChat(v);
                        if (mounted) setState(() => _disableChat = v);
                      },
                    ),
                    _tile(
                      icon: Icons.reorder_rounded,
                      title: _tr('ترتيب الشات', 'ترتيب الشات', 'Chat Order'),
                      subtitle:
                          '${_tr('حزمة', 'حزمة', 'Pack')}: $_chatPackName • ${_tr('اسحب عشان ترتّب', 'اسحب للترتيب', 'Drag to reorder')}',
                      onTap: _onChatOrder,
                    ),
                    _segmentedTile<PoolVipBadgeVisibility>(
                      icon: Icons.person_add_rounded,
                      title: _tr('السماح بالإضافة كصديق', 'السماح بالإضافة كصديق', 'Allow Add As Friend'),
                      subtitle: _tr(
                        'مين يقدر يبعتلك طلب صداقة — بيتطبق لما طلبات الصداقة تيجي (المرحلة الجاية)',
                        'من يستطيع إرسال طلب صداقة لك — يُطبَّق عند وصول طلبات الصداقة (المرحلة القادمة)',
                        'Who can send you a friend request — applies when friend requests land (stage 3)',
                      ),
                      options: <(PoolVipBadgeVisibility, String)>[
                        (
                          PoolVipBadgeVisibility.everyone,
                          _tr('للكل', 'للجميع', 'Everyone'),
                        ),
                        (
                          PoolVipBadgeVisibility.noOne,
                          _tr('لحد', 'لأحد', 'No one'),
                        ),
                      ],
                      selected: _allowAddFriend,
                      onSelected: (v) async {
                        await _settings.setAllowAddFriend(v);
                        if (mounted) setState(() => _allowAddFriend = v);
                      },
                    ),
                    _segmentedTile<PoolPrivacyScope>(
                      icon: Icons.sports_esports_rounded,
                      title: _tr('السماح بالتحديات من', 'السماح بالتحديات من', 'Allow Challenges From'),
                      subtitle: _tr(
                        'مين يقدر يتحداك في ماتش — بيتطبق في المرحلة الجاية',
                        'من يستطيع تحديك في مباراة — يُطبَّق في المرحلة القادمة',
                        'Who can challenge you to a match — applies in stage 3',
                      ),
                      options: <(PoolPrivacyScope, String)>[
                        (
                          PoolPrivacyScope.everyone,
                          _tr('للكل', 'للجميع', 'Everyone'),
                        ),
                        (
                          PoolPrivacyScope.friendsOnly,
                          _tr('الأصدقاء بس', 'الأصدقاء فقط', 'Friends only'),
                        ),
                      ],
                      selected: _allowChallenges,
                      onSelected: (v) async {
                        await _settings.setAllowChallenges(v);
                        if (mounted) setState(() => _allowChallenges = v);
                      },
                    ),
                    _segmentedTile<PoolPrivacyScope>(
                      icon: Icons.group_add_rounded,
                      title: _tr('السماح بدعوات اللوبي من', 'السماح بدعوات اللوبي من', 'Allow Lobby Invites From'),
                      subtitle: _tr(
                        'مين يقدر يدعوك للوبي — بيتطبق في المرحلة الجاية',
                        'من يستطيع دعوتك إلى اللوبي — يُطبَّق في المرحلة القادمة',
                        'Who can invite you to a lobby — applies in stage 3',
                      ),
                      options: <(PoolPrivacyScope, String)>[
                        (
                          PoolPrivacyScope.everyone,
                          _tr('للكل', 'للجميع', 'Everyone'),
                        ),
                        (
                          PoolPrivacyScope.friendsOnly,
                          _tr('الأصدقاء بس', 'الأصدقاء فقط', 'Friends only'),
                        ),
                      ],
                      selected: _allowLobbyInvites,
                      onSelected: (v) async {
                        await _settings.setAllowLobbyInvites(v);
                        if (mounted) setState(() => _allowLobbyInvites = v);
                      },
                    ),
                    _switchTile(
                      icon: Icons.visibility_rounded,
                      title: _tr('إظهار حالتي أونلاين للأصدقاء', 'إظهار حالتي أونلاين للأصدقاء', 'Show my Online Status to Friends'),
                      subtitle: _tr(
                        'صحابك يشوفوك أونلاين — بيتطبق لما حالة الأونلاين تيجي (المرحلة الجاية)',
                        'يرى أصدقاؤك أنك أونلاين — يُطبَّق عند وصول حالة الأونلاين (المرحلة القادمة)',
                        'Friends see you online — applies when online presence lands (stage 3)',
                      ),
                      value: _showOnlineStatus,
                      onChanged: (v) async {
                        await _settings.setShowOnlineStatus(v);
                        if (mounted) setState(() => _showOnlineStatus = v);
                      },
                    ),
                    _switchTile(
                      icon: Icons.notifications_active_rounded,
                      title: _tr('تنبيهات لما صحابي ييجوا أونلاين', 'تنبيهات عندما يأتي أصدقائي أونلاين', 'Notifications when Friends come Online'),
                      subtitle: _tr(
                        'تنبيه لما صاحبك يدخل — بيتطبق في المرحلة الجاية',
                        'تنبيه عند دخول صديقك — يُطبَّق في المرحلة القادمة',
                        'A ping when a friend comes online — applies in stage 3',
                      ),
                      value: _notifyFriendOnline,
                      onChanged: (v) async {
                        await _settings.setNotifyFriendOnline(v);
                        if (mounted) setState(() => _notifyFriendOnline = v);
                      },
                    ),
                    _switchTile(
                      icon: Icons.recommend_rounded,
                      title: _tr('الظهور في الأصدقاء المقترحين', 'الظهور في الأصدقاء المقترحين', 'Visible to Suggested Friends'),
                      subtitle: _tr(
                        'اظهر في "أصدقاء مقترحين" لغيرك — بيتطبق في المرحلة الجاية',
                        'اظهر في "أصدقاء مقترحين" لغيرك — يُطبَّق في المرحلة القادمة',
                        'Show up in other players\' Suggested Friends — applies in stage 3',
                      ),
                      value: _visibleToSuggested,
                      onChanged: (v) async {
                        await _settings.setVisibleToSuggested(v);
                        if (mounted) setState(() => _visibleToSuggested = v);
                      },
                    ),
                    _segmentedTile<PoolSpectatorScope>(
                      icon: Icons.remove_red_eye_rounded,
                      title: _tr('السماح بالمشاهدين', 'السماح بالمشاهدين', 'Allow Spectators'),
                      subtitle: _tr(
                        'مين يقدر يتفرج على ماتشاتك — بيتطبق لما المشاهدة تيجي (المرحلة الجاية)',
                        'من يستطيع مشاهدة مبارياتك — يُطبَّق عند وصول المشاهدة (المرحلة القادمة)',
                        'Who can watch your matches — applies when spectating lands (stage 3)',
                      ),
                      options: <(PoolSpectatorScope, String)>[
                        (
                          PoolSpectatorScope.all,
                          _tr('الكل', 'الجميع', 'All'),
                        ),
                        (
                          PoolSpectatorScope.friendsOnly,
                          _tr('الأصدقاء بس', 'الأصدقاء فقط', 'Friends only'),
                        ),
                        (
                          PoolSpectatorScope.dontAllow,
                          _tr('محدش', 'لا أحد', 'Don\'t allow'),
                        ),
                      ],
                      selected: _spectators,
                      onSelected: (v) async {
                        await _settings.setSpectators(v);
                        if (mounted) setState(() => _spectators = v);
                      },
                    ),
                    _segmentedTile<PoolCheeringScope>(
                      icon: Icons.celebration_rounded,
                      title: _tr('حركات التشجيع', 'حركات التشجيع', 'Cheering Animations'),
                      subtitle: _tr(
                        'الاحتفال 🎉 يظهر على أي فوز ولا على فوزك أنت بس',
                        'الاحتفال 🎉 يظهر عند أي فوز أم عند فوزك أنت فقط',
                        'The 🎉 celebration shows on every win or only on your own win',
                      ),
                      options: <(PoolCheeringScope, String)>[
                        (
                          PoolCheeringScope.all,
                          _tr('كل الفوز', 'كل فوز', 'Play All'),
                        ),
                        (
                          PoolCheeringScope.mineOnly,
                          _tr('فوزي بس', 'فوزي فقط', 'Mine Only'),
                        ),
                      ],
                      selected: _cheering,
                      onSelected: (v) async {
                        await _settings.setCheering(v);
                        if (mounted) setState(() => _cheering = v);
                      },
                    ),
                    _switchTile(
                      icon: Icons.confirmation_number_rounded,
                      title: _tr('تنبيهات ملكية الـ Pool Pass', 'تنبيهات ملكية الـ Pool Pass', 'Pool Pass Ownership Notifications'),
                      subtitle: _tr(
                        'بانر في الهب لما جايزة من الـ Pass تبقى جاهزة للاستلام',
                        'بانر في الردهة عند جاهزية جائزة من الـ Pass للاستلام',
                        'A banner in the hub when a Pass reward becomes claimable',
                      ),
                      value: _passNotifications,
                      onChanged: (v) async {
                        await _settings.setPassNotifications(v);
                        if (mounted) setState(() => _passNotifications = v);
                      },
                    ),
                    _tile(
                      icon: Icons.wallpaper_rounded,
                      title: _tr('الخلفية', 'الخلفية', 'Background'),
                      subtitle: _tr(
                        'العالم اللي ورا الهب',
                        'العالم خلف الردهة',
                        'The world behind the hub',
                      ),
                      onTap: () => showHubBackgroundPicker(context),
                    ),
                    _switchTile(
                      icon: Icons.screen_rotation_rounded,
                      title: _tr('تدوير الشاشة تلقائي في القوائم', 'تدوير الشاشة تلقائيًا في القوائم', 'Auto rotate screen on menus'),
                      subtitle: _tr(
                        'يسمح بالوضع الأفقي في قوائم البلياردو — ومقفول يعني عمودي بس',
                        'يسمح بالوضع الأفقي في قوائم البلياردو — ومغلق يعني عمودي فقط',
                        'Allows landscape in pool menus — off means portrait only',
                      ),
                      value: _autoRotate,
                      onChanged: (v) async {
                        await _settings.setAutoRotate(v);
                        await PoolSettingsService.applyOrientation(
                          autoRotate: v,
                        );
                        if (mounted) setState(() => _autoRotate = v);
                      },
                    ),

                    // ---------------- INFO ----------------
                    _section(_tr('معلومات', 'معلومات', 'INFO')),
                    _tile(
                      icon: Icons.help_outline_rounded,
                      title: _tr('المساعدة والدعم', 'المساعدة والدعم', 'Help & Support'),
                      subtitle: 'services.kivoo@gmail.com',
                      onTap: _onHelpSupport,
                    ),
                    _tile(
                      icon: Icons.casino_rounded,
                      title: _tr('معلومات الألعاب الصغيرة', 'معلومات الألعاب الصغيرة', 'Mini Games Information'),
                      subtitle: _tr(
                        'الألعاب الصغيرة جاية في المرحلة الجاية',
                        'الألعاب الصغيرة قادمة في المرحلة القادمة',
                        'Minigames arrive in the next stage',
                      ),
                      onTap: _onMiniGamesInfo,
                    ),
                    _tile(
                      icon: Icons.group_rounded,
                      title: _tr('فريق العمل', 'فريق العمل', 'Credits'),
                      subtitle: _tr(
                        'كيفو — ميجا (يوسف) • الاختبار: سلمى',
                        'كيفو — ميجا (يوسف) • الاختبار: سلمى',
                        'Kivoo — Mega (Youssef) • Testing: Salma',
                      ),
                      onTap: _onCredits,
                    ),
                    FutureBuilder<String>(
                      future: _settings.appVersionLabel(),
                      builder: (context, snapshot) {
                        final version =
                            snapshot.data ?? kPoolVersionFallback;
                        return _tile(
                          icon: Icons.info_outline_rounded,
                          title: _tr('إصدار التطبيق', 'إصدار التطبيق', 'Version'),
                          subtitle: version,
                          trailing: snapshot.connectionState ==
                                  ConnectionState.waiting
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const SizedBox.shrink(),
                          onTap: null,
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _tr(
                        'كل الإعدادات بتتحفظ على جهازك وبتتطبق فوراً.',
                        'كل الإعدادات تُحفظ على جهازك وتُطبَّق فورًا.',
                        'All settings are saved on your device and apply immediately.',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
