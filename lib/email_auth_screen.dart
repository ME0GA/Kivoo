import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'firebase_auth_service.dart';
import 'firebase_database_service.dart';
import 'localization.dart';
import 'auth_error_text.dart';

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
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_l10n.translate('complete_data'))),
        );
      }
      return;
    }

    if (!_isLoginMode) {
      if (!FirebaseDatabaseService.isValidUsername(rawUserName)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_l10n.translate('username_invalid'))),
          );
        }
        return;
      }

      if (!AuthErrorText.isStrongPassword(password)) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AuthErrorText.passwordRule(widget.language)),
            ),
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
      final serverVerdict = await FirebaseDatabaseService
          .serverUsernameAvailable(normalizedUserName);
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
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_l10n.translate('username_taken'))),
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AuthErrorText.of(e, widget.language))),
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.language == 'العربية'
                  ? 'اكتب الإيميل الأول.'
                  : 'Enter your email first.',
            ),
          ),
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.language == 'العربية'
                ? 'بعتنا لينك إعادة تعيين الباسورد على الإيميل.'
                : 'Password reset link sent to your email.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AuthErrorText.of(e, widget.language))),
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
      color: const Color(0xFF161224),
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

  InputDecoration _filledDecoration(String hint) => InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: Colors.white54),
    filled: true,
    fillColor: Colors.white.withValues(alpha: 0.08),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: BorderSide.none,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _l10n.textDirection,
      child: Scaffold(
        backgroundColor: const Color(0xFF040307),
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
        body: LayoutBuilder(
          builder: (context, constraints) {
            final maxWidth = constraints.maxWidth < 420
                ? constraints.maxWidth
                : 420.0;

            return Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(
                    constraints.maxWidth < 360 ? 16.0 : 24.0,
                  ),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.email_outlined,
                        size: 80,
                        color: Colors.deepOrange,
                      ),
                      const SizedBox(height: 24),
                      Text(
                        _isLoginMode
                            ? _l10n.translate('login')
                            : _l10n.translate('register'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 32),
                      if (!_isLoginMode) ...[
                        TextField(
                          controller: _nameController,
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              FirebaseDatabaseService.usernameCharPattern,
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
                      TextField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        style: const TextStyle(color: Colors.white),
                        decoration: _filledDecoration(_l10n.translate('email')),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: _passwordController,
                        obscureText: true,
                        style: const TextStyle(color: Colors.white),
                        decoration: _filledDecoration(
                          _l10n.translate('password'),
                        ),
                      ),
                      const SizedBox(height: 32),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.deepOrange,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: _isLoading ? null : _handleAuth,
                          child: _isLoading
                              ? const CircularProgressIndicator(
                                  color: Colors.white,
                                )
                              : Text(
                                  _isLoginMode
                                      ? _l10n.translate('login_button')
                                      : _l10n.translate('register_button'),
                                  style: const TextStyle(
                                    fontSize: 18,
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                        ),
                      ),
                      if (_isLoginMode)
                        TextButton(
                          onPressed: _isLoading ? null : _sendResetEmail,
                          child: Text(
                            widget.language == 'العربية'
                                ? 'نسيت الباسورد؟'
                                : 'Forgot password?',
                            style: const TextStyle(color: Colors.white70),
                          ),
                        ),
                      const SizedBox(height: 16),
                      TextButton(
                        onPressed: () {
                          setState(() {
                            _isLoginMode = !_isLoginMode;
                          });
                        },
                        child: Text(
                          _isLoginMode
                              ? _l10n.translate('no_account')
                              : _l10n.translate('have_account'),
                          style: const TextStyle(color: Colors.deepOrange),
                        ),
                      ),
                    ],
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
