import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'firebase_auth_service.dart';
import 'localization.dart';

class PhoneLoginScreen extends StatefulWidget {
  const PhoneLoginScreen({
    super.key,
    required this.onLogin,
    required this.language,
    required this.onLanguageChanged,
  });

  final ValueChanged<Map<String, dynamic>> onLogin;
  final String language;
  final ValueChanged<String> onLanguageChanged;

  @override
  State<PhoneLoginScreen> createState() => _PhoneLoginScreenState();
}

class _PhoneLoginScreenState extends State<PhoneLoginScreen> {
  final TextEditingController _countryCodeController = TextEditingController(
    text: '+20',
  );
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _otpController = TextEditingController();
  bool _isLoading = false;
  bool _isCodeSent = false;
  String? _verificationId;
  late AppLocalizations _l10n;

  @override
  void initState() {
    super.initState();
    _l10n = AppLocalizations(widget.language);
  }

  @override
  void didUpdateWidget(covariant PhoneLoginScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.language != widget.language) {
      _l10n = AppLocalizations(widget.language);
    }
  }

  @override
  void dispose() {
    _countryCodeController.dispose();
    _phoneController.dispose();
    _otpController.dispose();
    super.dispose();
  }

  Future<void> _sendPhoneCode() async {
    final countryCode = _countryCodeController.text.trim();
    final phoneNumber = _phoneController.text.trim();

    if (countryCode.isEmpty || phoneNumber.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_l10n.translate('phone_or_country_required'))),
        );
      }
      return;
    }

    final fullPhoneNumber = '$countryCode$phoneNumber';
    if (!fullPhoneNumber.startsWith('+')) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_l10n.translate('country_code_format'))),
        );
      }
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      await FirebaseAuthService.verifyPhoneNumber(
        phoneNumber: fullPhoneNumber,
        codeSent: (verificationId, resendToken) {
          if (mounted) {
            setState(() {
              _verificationId = verificationId;
              _isCodeSent = true;
            });
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(_l10n.translate('otp_sent'))),
            );
          }
        },
        verificationFailed: (exception) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('${_l10n.translate('phone_fail')}: $exception'),
              ),
            );
          }
        },
        codeAutoRetrievalTimeout: (verificationId) {
          if (mounted) {
            setState(() {
              _verificationId = verificationId;
            });
          }
        },
        verificationCompleted: (user) {
          if (mounted) {
            widget.onLogin({
              'name': user.phoneNumber ?? 'Phone User',
              'uid': user.uid,
            });
          }
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${_l10n.translate('send_code_failed')}: $e')),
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

  Future<void> _confirmPhoneCode() async {
    final smsCode = _otpController.text.trim();
    if (_verificationId == null || smsCode.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_l10n.translate('otp_required'))),
        );
      }
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: _verificationId!,
        smsCode: smsCode,
      );
      final user = await FirebaseAuthService.signInWithPhoneCredential(
        credential,
      );

      if (user == null) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(_l10n.translate('otp_fail'))));
        }
        return;
      }

      widget.onLogin({
        'name': user.phoneNumber ?? 'Phone User',
        'uid': user.uid,
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${_l10n.translate('otp_fail')}: $e')),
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
          title: Text(
            _l10n.translate('phone_login_title'),
            style: const TextStyle(color: Colors.white),
          ),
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
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          SizedBox(
                            width: constraints.maxWidth < 360 ? 80 : 100,
                            child: TextField(
                              controller: _countryCodeController,
                              keyboardType: TextInputType.phone,
                              style: const TextStyle(color: Colors.white),
                              decoration: _filledDecoration(
                                _l10n.translate('country_code_hint'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _phoneController,
                              keyboardType: TextInputType.phone,
                              style: const TextStyle(color: Colors.white),
                              decoration: _filledDecoration(
                                _l10n.translate('phone_hint'),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (_isCodeSent)
                        TextField(
                          controller: _otpController,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(color: Colors.white),
                          decoration: _filledDecoration(
                            _l10n.translate('otp_hint'),
                          ),
                        ),
                      const SizedBox(height: 16),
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
                          onPressed: _isLoading
                              ? null
                              : (_isCodeSent
                                    ? _confirmPhoneCode
                                    : _sendPhoneCode),
                          child: _isLoading
                              ? const CircularProgressIndicator(
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Colors.white,
                                  ),
                                )
                              : Text(
                                  _isCodeSent
                                      ? _l10n.translate('confirm_code')
                                      : _l10n.translate('send_code'),
                                  style: const TextStyle(fontSize: 16),
                                ),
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
