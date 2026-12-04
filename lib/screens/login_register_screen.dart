import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../config/app_theme.dart';

import '../../config/app_links.dart';
import '../../services/firebase_auth_service.dart';
import 'phone_login_screen.dart';
import 'email_auth_screen.dart';
import '../../config/localization.dart';
import '../../widgets/app_banner.dart';
import '../../widgets/profile_photo.dart';
import '../../services/firebase_database_service.dart';

class LoginRegisterScreen extends StatefulWidget {
  const LoginRegisterScreen({
    super.key,
    required this.onLogin,
    required this.language,
    required this.onLanguageChanged,
  });

  final ValueChanged<Map<String, dynamic>> onLogin;
  final String language;
  final ValueChanged<String> onLanguageChanged;

  @override
  State<LoginRegisterScreen> createState() => _LoginRegisterScreenState();
}

class _LoginRegisterScreenState extends State<LoginRegisterScreen> {
  bool _isLoading = false;
  bool _navigatingToPhone = false;
  late AppLocalizations _l10n;

  /// KIVOO_GOOGLE_REDIRECT: a Google popup that has not answered in 90
  /// seconds is not going to answer. The old code waited forever, with every
  /// button on the page disabled, which is what a player in an in-app
  /// browser saw as "nothing happened".
  static const Duration _googleSignInTimeout = Duration(seconds: 90);

  @override
  void initState() {
    super.initState();
    _l10n = AppLocalizations(widget.language);
  }

  @override
  void didUpdateWidget(covariant LoginRegisterScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.language != widget.language) {
      _l10n = AppLocalizations(widget.language);
    }
  }

  Future<void> _signInWithGoogle() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final user = await FirebaseAuthService.signInWithGoogle().timeout(
        _googleSignInTimeout,
      );
      if (user == null) {
        // KIVOO_GOOGLE_REDIRECT: a web redirect took the page to Google, so
        // there is no result to report here and nothing was cancelled.
        if (FirebaseAuthService.googleRedirectStarted) return;
        if (mounted) {
          AppBanner.show(
            context,
            _l10n.translate('cancel_google'),
            type: AppBannerType.info,
          );
        }
        return;
      }

      final googlePhoto = (user.photoURL ?? '').trim();
      if (googlePhoto.isNotEmpty) {
        try {
          final existing = await FirebaseDatabaseService.getPhotoForUid(
            user.uid,
          );
          if (!ProfilePhoto.isStored(existing)) {
            await FirebaseDatabaseService.savePhoto(user.uid, googlePhoto);
            ProfilePhoto.setCached(user.uid, googlePhoto);
          }
        } catch (_) {
          // The picture is a nicety; sign-in must not fail because of it.
        }
      }
      widget.onLogin({'name': '', 'uid': user.uid, 'needsUsername': true});
    } catch (e) {
      // The page is already on its way to Google; a slow redirect is not a
      // failed sign-in.
      if (FirebaseAuthService.googleRedirectStarted) return;
      if (mounted) {
        final blocked = _isGoogleBlockedError(e);
        AppBanner.show(
          context,
          blocked
              ? _googleBlockedMessage()
              : '${_l10n.translate('login_failed')}: $e',
          type: AppBannerType.error,
          duration: Duration(seconds: blocked ? 12 : 4),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  /// KIVOO_GOOGLE_REDIRECT: the ways Google sign-in fails when the page runs
  /// inside the browser built into WhatsApp, Instagram, Facebook or
  /// Messenger. The popup is blocked, the sign-in window cannot talk back to
  /// the page, or it never answers at all. A player who opened the link from
  /// a chat hits one of these, not a real cancellation.
  static bool _isGoogleBlockedError(Object e) {
    if (e is TimeoutException) return true;
    if (e is! FirebaseAuthException) return false;
    switch (e.code) {
      case 'popup-blocked':
      case 'operation-not-supported-in-this-environment':
      case 'popup-closed-by-user':
      case 'cancelled-popup-request':
      case 'web-storage-unsupported':
        return true;
      default:
        return false;
    }
  }

  /// Says what to do about it instead of leaving the player on a dead end.
  String _googleBlockedMessage() {
    if (widget.language == 'العربية') {
      return 'تسجيل الدخول بجوجل مش شغال جوه المتصفح اللي بيفتح من واتساب أو انستجرام أو فيسبوك. افتح اللينك في Chrome أو Safari وجرب تاني.';
    }
    return 'Google sign-in does not work inside the browser that opens from WhatsApp, Instagram or Facebook. Open this link in Chrome or Safari, then try again.';
  }

  Future<void> _signInAnonymously() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final user = await FirebaseAuthService.signInAnonymously();
      if (user == null) {
        if (mounted) {
          AppBanner.show(
            context,
            _l10n.translate('guest_failed'),
            type: AppBannerType.error,
          );
        }
        return;
      }

      widget.onLogin({'name': '', 'uid': user.uid, 'needsUsername': true});
    } catch (e) {
      if (mounted) {
        AppBanner.show(
          context,
          '${_l10n.translate('login_failed')}: $e',
          type: AppBannerType.error,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  /// First-tap fix: the phone button used to push the route with no
  /// feedback at all, so when the phone form's first frame was late the tap
  /// looked dead and a second tap was needed. Acknowledge the tap in this
  /// frame (spinner + disabled button, so a second tap cannot push a second
  /// copy of the form), then push on the next frame so the feedback paints
  /// before the route builds. Nothing about the phone form changes: its
  /// init does no work and verifyPhoneNumber still only runs when the
  /// player taps Send Code.
  void _openPhoneLogin() {
    if (_isLoading || _navigatingToPhone) return;
    setState(() {
      _navigatingToPhone = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context)
          .push(
            MaterialPageRoute(
              builder: (_) => PhoneLoginScreen(
                onLogin: widget.onLogin,
                language: widget.language,
                onLanguageChanged: widget.onLanguageChanged,
              ),
            ),
          )
          .then((_) {
            if (mounted) {
              setState(() {
                _navigatingToPhone = false;
              });
            }
          });
    });
  }

  Future<void> _showLanguageMenu() async {
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        MediaQuery.of(context).size.width - 56,
        kToolbarHeight + MediaQuery.of(context).padding.top,
        16,
        0,
      ),
      color: KivooTheme.panelDark,
      items: AppLocalizations.languageOptions()
          .map(
            (e) => PopupMenuItem<String>(
              value: e.key,
              child: Text(
                e.value,
                style: TextStyle(
                  color: e.key == widget.language
                      ? Colors.deepOrange
                      : Colors.white,
                ),
              ),
            ),
          )
          .toList(),
    );
    if (selected != null && mounted) {
      widget.onLanguageChanged(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _l10n.textDirection,
      child: Scaffold(
        backgroundColor: KivooTheme.loginBg,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          iconTheme: const IconThemeData(color: Colors.white),
          title: Text(
            _l10n.translate('app_title'),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              letterSpacing: 2,
            ),
          ),
          centerTitle: true,
          actions: [
            IconButton(
              icon: const Icon(Icons.language, color: Colors.white),
              tooltip: _l10n.translate('change_language'),
              onPressed: _showLanguageMenu,
            ),
          ],
        ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = constraints.maxWidth < 420
                ? constraints.maxWidth
                : 420.0;

            return Padding(
              padding: EdgeInsets.all(constraints.maxWidth < 360 ? 16.0 : 24.0),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.sports_esports,
                          size: 90,
                          color: Colors.deepOrange,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _l10n.translate('kivoo_subtitle'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.grey,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 50),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.deepOrange,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: const Icon(Icons.login, color: Colors.white),
                            label: Text(
                              _l10n.translate('login'),
                              style: const TextStyle(
                                fontSize: 18,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            onPressed: _isLoading
                                ? null
                                : () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => EmailAuthScreen(
                                    onLogin: widget.onLogin,
                                    initialMode: true,
                                    language: widget.language,
                                    onLanguageChanged: widget.onLanguageChanged,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Colors.white54),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(
                              Icons.person_add,
                              color: Colors.white,
                            ),
                            label: Text(
                              _l10n.translate('register'),
                              style: const TextStyle(
                                fontSize: 16,
                                color: Colors.white,
                              ),
                            ),
                            onPressed: _isLoading
                                ? null
                                : () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => EmailAuthScreen(
                                    onLogin: widget.onLogin,
                                    initialMode: false,
                                    language: widget.language,
                                    onLanguageChanged: widget.onLanguageChanged,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            const Expanded(
                              child: Divider(color: Colors.white24),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: Text(
                                _l10n.translate('or_via'),
                                style: const TextStyle(color: Colors.grey),
                              ),
                            ),
                            const Expanded(
                              child: Divider(color: Colors.white24),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Colors.white54),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: (_isLoading || _navigatingToPhone)
                                ? null
                                : _openPhoneLogin,
                            child: _navigatingToPhone
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      valueColor:
                                          AlwaysStoppedAnimation<Color>(
                                            Colors.white,
                                          ),
                                    ),
                                  )
                                : Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.phone_iphone,
                                        color: Colors.white,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        _l10n.translate('phone_number'),
                                        style: const TextStyle(fontSize: 16),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Colors.white54),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(
                              Icons.g_mobiledata,
                              size: 30,
                              color: Colors.white,
                            ),
                            label: Text(
                              _l10n.translate('google'),
                              style: const TextStyle(fontSize: 16),
                            ),
                            onPressed: _isLoading ? null : _signInWithGoogle,
                          ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Colors.white54),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(
                              Icons.person_outline,
                              color: Colors.white,
                            ),
                            label: Text(
                              _l10n.translate('guest'),
                              style: const TextStyle(fontSize: 16),
                            ),
                            onPressed: _isLoading ? null : _signInAnonymously,
                          ),
                        ),
                        const SizedBox(height: 24),
                        // M18: privacy policy and terms, before signing in.
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            TextButton(
                              onPressed: () async {
                                await AppLinks.open(AppLinks.privacyPolicy);
                              },
                              child: Text(
                                _l10n.translate('privacy_policy'),
                                style: const TextStyle(
                                  color: Colors.grey,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () async {
                                await AppLinks.open(AppLinks.termsOfService);
                              },
                              child: Text(
                                _l10n.translate('terms_of_service'),
                                style: const TextStyle(
                                  color: Colors.grey,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
