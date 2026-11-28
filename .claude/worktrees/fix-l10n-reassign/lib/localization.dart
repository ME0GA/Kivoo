import 'dart:ui' show PlatformDispatcher;
import 'package:flutter/material.dart' show TextDirection;

/// Centralized localization helper for the auth flow (login + register + phone).
///
/// Two supported languages:
///   - 'العربية'  (Arabic, RTL)
///   - 'English'  (English, LTR)
///
/// Use [translate] to look up a string. Falls back to Arabic if the requested
/// language or key is missing, and finally to the key itself, so the UI never
/// crashes on missing translations.
class AppLocalizations {
  AppLocalizations(this.language);

  /// The currently selected language. One of [supportedLanguages].
  final String language;

  /// The two languages the auth flow supports today. The first entry is the
  /// fallback language.
  static const List<String> supportedLanguages = ['العربية', 'English'];

  /// Detect the device's preferred language on startup. Returns 'العربية' for
  /// any Arabic locale, 'English' otherwise.
  ///
  /// Pass [languageCode] explicitly in tests.
  static String detectDeviceLanguage({String? languageCode}) {
    final code = languageCode ?? PlatformDispatcher.instance.locale.languageCode;
    return code == 'ar' ? 'العربية' : 'English';
  }

  bool get isArabic => language == 'العربية';

  /// Convenience getter for `TextDirection` based on the active language.
  TextDirection get textDirection =>
      isArabic ? TextDirection.rtl : TextDirection.ltr;

  /// Translate [key] using the active [language]. Falls back to Arabic and
  /// then to the key itself.
  String translate(String key) => translateWith(key, language);

  /// Translate [key] using an explicit [language]. Falls back to Arabic and
  /// then to the key itself.
  static String translateWith(String key, String language) {
    final byLang = _strings[language];
    if (byLang != null) {
      final v = byLang[key];
      if (v != null) return v;
    }
    final fallback = _strings['العربية'];
    if (fallback != null) {
      final v = fallback[key];
      if (v != null) return v;
    }
    return key;
  }

  /// Two-item list used by the language switcher in the auth screens.
  static List<MapEntry<String, String>> languageOptions() => const [
        MapEntry('العربية', 'العربية'),
        MapEntry('English', 'English'),
      ];

  static const Map<String, Map<String, String>> _strings = {
    'العربية': {
      'app_title': 'Kivoo',
      'kivoo_subtitle': 'عالمك الخاص للألعاب والتحديات',
      'login': 'تسجيل الدخول',
      'register': 'إنشاء حساب جديد',
      'or_via': 'أو عبر',
      'phone_number': 'رقم الهاتف',
      'google': 'Google',
      'guest': 'دخول كضيف',
      'email': 'البريد الإلكتروني',
      'password': 'كلمة المرور',
      'username': 'اسم المستخدم',
      'login_button': 'دخول',
      'register_button': 'إنشاء الحساب',
      'no_account': 'ليس لديك حساب؟ سجل الآن',
      'have_account': 'لديك حساب بالفعل؟ سجل دخولك',
      'complete_data': 'من فضلك أكمل جميع البيانات',
      'auth_failed': 'فشل العملية',
      'cancel_google': 'تم إلغاء تسجيل الدخول عبر Google أو فشل الاتصال',
      'guest_failed': 'فشل تسجيل الدخول كضيف',
      'login_failed': 'فشل تسجيل الدخول',
      'login_failed_retry': 'فشل تسجيل الدخول، حاول مرة أخرى',
      'phone_login_title': 'دخول برقم الهاتف',
      'country_code_hint': '+20',
      'phone_hint': 'رقم الهاتف',
      'otp_hint': 'رمز التحقق',
      'send_code': 'إرسال رمز التحقق',
      'confirm_code': 'تأكيد الرمز',
      'otp_sent': 'تم إرسال رمز التحقق إلى رقمك',
      'phone_fail': 'فشل التحقق من الهاتف',
      'otp_fail': 'فشل تأكيد الرمز',
      'phone_or_country_required': 'من فضلك ادخل رمز الدولة ورقم الهاتف',
      'country_code_format': 'رمز الدولة يجب أن يبدأ بـ + مثل +20',
      'send_code_failed': 'فشل إرسال رمز التحقق',
      'otp_required': 'من فضلك ادخل رمز التحقق',
      'change_language': 'تغيير اللغة',
    },
    'English': {
      'app_title': 'Kivoo',
      'kivoo_subtitle': 'Your world of games and challenges',
      'login': 'Sign In',
      'register': 'Create New Account',
      'or_via': 'or via',
      'phone_number': 'Phone Number',
      'google': 'Google',
      'guest': 'Continue as Guest',
      'email': 'Email',
      'password': 'Password',
      'username': 'Username',
      'login_button': 'Sign In',
      'register_button': 'Create Account',
      'no_account': "Don't have an account? Sign up",
      'have_account': 'Already have an account? Sign in',
      'complete_data': 'Please complete all fields',
      'auth_failed': 'Operation failed',
      'cancel_google': 'Google sign-in was cancelled or failed',
      'guest_failed': 'Guest sign-in failed',
      'login_failed': 'Sign-in failed',
      'login_failed_retry': 'Sign-in failed, please try again',
      'phone_login_title': 'Sign in with phone',
      'country_code_hint': '+20',
      'phone_hint': 'Phone number',
      'otp_hint': 'Verification code',
      'send_code': 'Send verification code',
      'confirm_code': 'Confirm code',
      'otp_sent': 'Verification code sent to your phone',
      'phone_fail': 'Phone verification failed',
      'otp_fail': 'Code confirmation failed',
      'phone_or_country_required': 'Please enter country code and phone number',
      'country_code_format': 'Country code must start with + (e.g. +20)',
      'send_code_failed': 'Failed to send verification code',
      'otp_required': 'Please enter the verification code',
      'change_language': 'Change language',
    },
  };
}
