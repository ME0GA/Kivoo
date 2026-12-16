import 'package:flutter/material.dart';
import '../../config/app_theme.dart';
import 'package:flutter/services.dart';
import '../../services/firebase_auth_service.dart';
import '../../services/firebase_database_service.dart';
import '../../config/localization.dart';
import '../../utils/auth_error_text.dart';
import '../../widgets/app_banner.dart';
import 'elastic_password_field.dart';

class EmailAuthScreen extends StatefulWidget {
  const EmailAuthScreen({
    super.key,
    required this.onLogin,
    required this.language,
    required this.onLanguageChanged,
    this.initialMode = true,
  });

  final ValueChanged<Map<String, dynamic>> onLogin;
  final String language;
  final ValueChanged<String> onLanguageChanged;
  final bool initialMode;

  @override
  State<EmailAuthScreen> createState() => _EmailAuthScreenState();
}

class _EmailAuthScreenState extends State<EmailAuthScreen> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  bool _isLoading = false;
  final _elasticKey = GlobalKey<ElasticPasswordFieldState>();
  late bool _isLoginMode;
  late AppLocalizations _l10n;

  @override
  void initState() {
    super.initState();
    _isLoginMode = widget.initialMode;
    _l10n = AppLocalizations(widget.language);
  }

  @override
  void didUpdateWidget(covariant EmailAuthScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.language != widget.language) {
      _l10n = AppLocalizations(widget.language);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleAuth() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final rawUserName = _nameController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      _elasticKey.currentState?.playWeakDump();
      if (mounted) {
        AppBanner.show(
          context,
          _l10n.translate('complete_data'),
          type: AppBannerType.error,
        );
      }
      return;
    }

    if (!_isLoginMode) {
      if (!FirebaseDatabaseService.isValidUsername(rawUserName)) {
        if (mounted) {
          AppBanner.show(
            context,
            _l10n.translate('username_invalid'),
            type: AppBannerType.error,
          );
        }
        return;
      }

      if (!AuthErrorText.isStrongPassword(password)) {
        _elasticKey.currentState?.playWeakDump();
        if (mounted) {
          AppBanner.show(
            context,
            AuthErrorText.passwordRule(widget.language),
            type: AppBannerType.error,
          );
        }
        return;
      }

      final normalizedUserName = FirebaseDatabaseService.normalizeUsername(
        rawUserName,
      );
      // The availability check needs a Firestore read and the rules only let
      // signed-in users read usernames, so before the account exists the read
      // is denied. A failure here must not block sign-up: the reservation step
      // after registration is what actually guarantees the name is unique.
      var usernameTaken = false;
      final serverVerdict =
          await FirebaseDatabaseService.serverUsernameAvailable(
            normalizedUserName,
          );
      if (serverVerdict != null) {
        usernameTaken = !serverVerdict;
      } else {
        try {
          usernameTaken = await FirebaseDatabaseService.isUsernameTaken(
            normalizedUserName,
          );
        } catch (_) {
          usernameTaken = false;
        }
      }
      if (usernameTaken) {
        if (mounted) {
          AppBanner.show(
            context,
            _l10n.translate('username_taken'),
            type: AppBannerType.error,
          );
        }
        return;
      }
    }

    setState(() {
      _isLoading = true;
    });

    try {
      dynamic user;
      final normalizedUserName = FirebaseDatabaseService.normalizeUsername(
        rawUserName,
      );
      if (_isLoginMode) {
        user = await FirebaseAuthService.signInWithEmailAndPassword(
          email: email,
          password: password,
        );
      } else {
        user = await FirebaseAuthService.registerWithEmailAndPassword(
          email: email,
          password: password,
          displayName: normalizedUserName,
        );
      }

      if (user != null) {
        await _elasticKey.currentState?.playSuccess();
        // Signing in must not write a username: the stored profile already
        // has one, and guessing from the email prefix can collide with
        // somebody else's name and fail the whole sign-in after it succeeded.
        final displayName = _isLoginMode ? '' : normalizedUserName;
        widget.onLogin({
          'name': displayName,
          'uid': user.uid,
          if (!_isLoginMode) 'reserveUsername': true,
        });
        if (mounted) Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        AppBanner.show(
          context,
          AuthErrorText.of(e, widget.language),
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

  Future<void> _sendResetEmail() async {
    final email = _emailController.text.trim();
    if (email.isEmpty) {
      if (mounted) {
        AppBanner.show(
          context,
          widget.language == 'العربية'
              ? 'اكتب الإيميل الأول.'
              : 'Enter your email first.',
          type: AppBannerType.warning,
        );
      }
      return;
    }
    setState(() {
      _isLoading = true;
    });
    try {
      await FirebaseAuthService.sendPasswordResetEmail(email);
      if (!mounted) return;
      AppBanner.show(
        context,
        widget.language == 'العربية'
            ? 'بعتنا لينك إعادة تعيين الباسورد على الإيميل.'
            : 'Password reset link sent to your email.',
        type: AppBannerType.success,
      );
    } catch (e) {
      if (!mounted) return;
      AppBanner.show(
        context,
        AuthErrorText.of(e, widget.language),
        type: AppBannerType.error,
      );
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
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
      setState(() {
        _l10n = AppLocalizations(selected);
      });
    }
  }

  // Reel shape (Code XR): dark charcoal inputs, thin outline, radius 12.
  InputDecoration _filledDecoration(String hint) => InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: Colors.white38, fontSize: 14),
    filled: true,
    fillColor: const Color(0xFF232323),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Colors.white12),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Colors.white12),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: Color(0xFFFF8A00)),
    ),
  );

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Text(
        text,
        style: const TextStyle(
          color: Color(0xFFD8D8D8),
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final ar = widget.language == 'العربية';
    return Directionality(
      textDirection: _l10n.textDirection,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          iconTheme: const IconThemeData(color: Colors.white),
          actions: [
            IconButton(
              icon: const Icon(Icons.language, color: Colors.white),
              tooltip: _l10n.translate('change_language'),
              onPressed: _showLanguageMenu,
            ),
          ],
        ),
        body: Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.25),
              radius: 1.1,
              colors: [Color(0xFF2A1A12), Color(0xFF140D10), Colors.black],
              stops: [0.0, 0.55, 1.0],
            ),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxWidth = constraints.maxWidth < 420
                  ? constraints.maxWidth
                  : 420.0;
              return SingleChildScrollView(
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: maxWidth,
                      minHeight: constraints.maxHeight,
                    ),
                    child: Center(
                      child: Padding(
                        padding: EdgeInsets.all(
                          constraints.maxWidth < 360 ? 16.0 : 24.0,
                        ),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(24, 26, 24, 22),
                          decoration: BoxDecoration(
                            color: const Color(0xE61A1210),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.white12),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(
                                  0xFFFF7A00,
                                ).withValues(alpha: 0.18),
                                blurRadius: 48,
                                spreadRadius: 2,
                                offset: const Offset(0, -6),
                              ),
                              const BoxShadow(
                                color: Colors.black54,
                                blurRadius: 24,
                                offset: Offset(0, 12),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Header: orange rounded-square K mark + title/subtitle,
                              // start-aligned like the reel.
                              Row(
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        colors: [
                                          Color(0xFFFF8A00),
                                          Color(0xFFFFB300),
                                        ],
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                      ),
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    alignment: Alignment.center,
                                    child: const Text(
                                      'K',
                                      style: TextStyle(
                                        color: Colors.black,
                                        fontSize: 24,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _isLoginMode
                                              ? (ar
                                                    ? 'أهلاً بعودتك إلى كيفو'
                                                    : 'Welcome back to Kivoo')
                                              : (ar
                                                    ? 'انضم إلى كيفو'
                                                    : 'Join Kivoo'),
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 20,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _isLoginMode
                                              ? (ar
                                                    ? 'سجّل دخولك وكمل اللعب.'
                                                    : 'Sign in and keep playing.')
                                              : (ar
                                                    ? 'اعمل حسابك وابدأ اللعب.'
                                                    : 'Create your account and start playing.'),
                                          style: const TextStyle(
                                            color: Colors.white54,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 26),
                              if (!_isLoginMode) ...[
                                _label(_l10n.translate('username')),
                                TextField(
                                  controller: _nameController,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.allow(
                                      FirebaseDatabaseService
                                          .usernameCharPattern,
                                    ),
                                  ],
                                  textCapitalization: TextCapitalization.none,
                                  autocorrect: false,
                                  style: const TextStyle(color: Colors.white),
                                  decoration: _filledDecoration(
                                    _l10n.translate('username'),
                                  ),
                                ),
                                const SizedBox(height: 16),
                              ],
                              _label(_l10n.translate('email')),
                              TextField(
                                controller: _emailController,
                                keyboardType: TextInputType.emailAddress,
                                style: const TextStyle(color: Colors.white),
                                decoration: _filledDecoration(
                                  _l10n.translate('email'),
                                ),
                              ),
                              const SizedBox(height: 16),
                              _label(_l10n.translate('password')),
                              ElasticPasswordField(
                                key: _elasticKey,
                                controller: _passwordController,
                                hintText: _l10n.translate('password'),
                                isArabic: ar,
                              ),
                              const SizedBox(height: 22),
                              SizedBox(
                                width: double.infinity,
                                height: 52,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: const LinearGradient(
                                      colors: [
                                        Color(0xFFFF7A00),
                                        Color(0xFFFFB300),
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.transparent,
                                      shadowColor: Colors.transparent,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    onPressed: _isLoading ? null : _handleAuth,
                                    child: _isLoading
                                        ? const SizedBox(
                                            width: 22,
                                            height: 22,
                                            child: CircularProgressIndicator(
                                              color: Colors.black,
                                              strokeWidth: 2.5,
                                            ),
                                          )
                                        : Text(
                                            _isLoginMode
                                                ? _l10n.translate(
                                                    'login_button',
                                                  )
                                                : _l10n.translate(
                                                    'register_button',
                                                  ),
                                            style: const TextStyle(
                                              fontSize: 16,
                                              color: Colors.black,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                              if (_isLoginMode)
                                TextButton(
                                  onPressed: _isLoading
                                      ? null
                                      : _sendResetEmail,
                                  child: Text(
                                    ar ? 'نسيت الباسورد؟' : 'Forgot password?',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 6),
                              // Centered footer: gray text + brighter link (reel).
                              Center(
                                child: TextButton(
                                  onPressed: () {
                                    setState(() {
                                      _isLoginMode = !_isLoginMode;
                                    });
                                  },
                                  child: Text(
                                    _isLoginMode
                                        ? _l10n.translate('no_account')
                                        : _l10n.translate('have_account'),
                                    style: const TextStyle(
                                      color: Color(0xFFFFB300),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
