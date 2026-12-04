import 'dart:ui' show Locale, PlatformDispatcher;
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:flutter/material.dart' show TextDirection;

/// The single localisation source for the whole app (M17).
///
/// One [ChangeNotifier] owns the current language. The app root listens to
/// it and feeds `MaterialApp.locale`, so switching the language rebuilds
/// every open screen instead of only the screens opened afterwards.
class AppLocale extends ChangeNotifier {
  AppLocale([String language = 'English']) : _language = language;

  String _language;

  String get language => _language;

  bool get isArabic => _language != 'English';

  Locale get locale =>
      _language == 'English' ? const Locale('en') : const Locale('ar');

  static Locale localeFor(String language) =>
      language == 'English' ? const Locale('en') : const Locale('ar');

  /// Switch language and rebuild the app. No-op when nothing changed.
  void setLanguage(String language) {
    if (language.isEmpty || language == _language) return;
    _language = language;
    notifyListeners();
  }

  /// Same as [setLanguage] but without notifying (for assignments that run
  /// during a build, where a notification would rebuild mid-build).
  void setLanguageSilently(String language) {
    if (language.isEmpty) return;
    _language = language;
  }
}

/// The app-wide locale notifier. Created once; [AppLocalizations.tr3] and
/// the app root both read it.
final AppLocale appLocale = AppLocale();

class AppLocalizations {
  AppLocalizations(this.language);
  final String language;
  static String detectDeviceLanguage({String? languageCode}) {
    final locale = PlatformDispatcher.instance.locale;
    final code = languageCode ?? locale.languageCode;
    if (code == 'ar') {
      return locale.countryCode == 'SA'
          ? 'العربية (السعودية)'
          : 'العربية (مصر)';
    }
    return 'English';
  }

  bool get isArabic => language != 'English';
  TextDirection get textDirection =>
      isArabic ? TextDirection.rtl : TextDirection.ltr;
  String translate(String key) => translateWith(key, language);
  static String translateWith(String key, String language) {
    final byLang = _strings[language];
    if (byLang != null) {
      final v = byLang[key];
      if (v != null) return v;
    }
    final fallback = _strings['العربية (مصر)'];
    if (fallback != null) {
      final v = fallback[key];
      if (v != null) return v;
    }
    return key;
  }

  static List<MapEntry<String, String>> languageOptions() => const [
    MapEntry('English', 'English'),
    MapEntry('العربية (مصر)', 'العربية (مصر)'),
    MapEntry('العربية (السعودية)', 'العربية (السعودية)'),
  ];

  /// The single localisation source for the whole app (M17).
  ///
  /// Screens used to keep their own language snapshot and read the static
  /// mutable [AppLocalizations.currentLanguage], so a switch in Settings did
  /// not reach already-open screens. Everything now reads [appLocale]:
  /// changing it rebuilds the app (via `MaterialApp.locale`) and every
  /// screen that reads [AppLocalizations.tr3] or `HomeScreen._t`.
  static String get currentLanguage => appLocale.language;

  /// Silent sync for legacy call sites that assign the language during a
  /// build. Prefer [AppLocale.setLanguage], which notifies listeners.
  static set currentLanguage(String language) =>
      appLocale.setLanguageSilently(language);

  static String tr3(String eg, String sa, String en) {
    if (appLocale.language == 'English') return en;
    if (appLocale.language == 'العربية (السعودية)') return sa;
    return eg;
  }

  static const Map<String, Map<String, String>> _strings = {
    'العربية (مصر)': {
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
      'complete_data': 'من فضلك كمّل كل البيانات',
      'auth_failed': 'فشل العملية',
      'cancel_google': 'تسجيل الدخول بـ Google اتلغى أو الاتصال فشل',
      'guest_failed': 'الدخول كضيف فشل',
      'login_failed': 'فشل تسجيل الدخول',
      'login_failed_retry': 'تسجيل الدخول فشل، جرب تاني',
      'phone_login_title': 'دخول برقم الهاتف',
      'country_code_hint': '+20',
      'phone_hint': 'رقم الهاتف',
      'otp_hint': 'رمز التحقق',
      'send_code': 'إرسال رمز التحقق',
      'confirm_code': 'تأكيد الرمز',
      'otp_sent': 'رمز التحقق اتبعت لرقمك',
      'phone_fail': 'فشل التحقق من الهاتف',
      'otp_fail': 'فشل تأكيد الرمز',
      'phone_or_country_required': 'من فضلك اكتب كود الدولة ورقم الهاتف',
      'country_code_format': 'كود الدولة لازم يبدأ بـ + زي +20',
      'send_code_failed': 'فشل إرسال رمز التحقق',
      'otp_required': 'من فضلك اكتب رمز التحقق',
      'change_language': 'تغيير اللغة',
      'privacy_policy': 'سياسة الخصوصية',
      'terms_of_service': 'شروط الاستخدام',
      'username_invalid':
          'اسم المستخدم لازم يكون حروف إنجليزي وأرقام و _ بس، بدون مسافات أو رموز.',
      'username_taken': 'الاسم ده متاخد، اختار اسم تاني.',
      'under_construction': 'اللعبة دي لسه تحت التجهيز',
      'back': 'رجوع',
    },
    'العربية (السعودية)': {
      'app_title': 'Kivoo',
      'kivoo_subtitle': 'عالمك الخاص للألعاب والتحديات',
      'login': 'تسجيل الدخول',
      'register': 'إنشاء حساب جديد',
      'or_via': 'أو عبر',
      'phone_number': 'رقم الجوال',
      'google': 'Google',
      'guest': 'دخول كضيف',
      'email': 'البريد الإلكتروني',
      'password': 'كلمة المرور',
      'username': 'اسم المستخدم',
      'login_button': 'دخول',
      'register_button': 'إنشاء الحساب',
      'no_account': 'ما عندك حساب؟ سجّل الحين',
      'have_account': 'عندك حساب؟ سجّل دخولك',
      'complete_data': 'فضلاً كمّل كل البيانات',
      'auth_failed': 'فشلت العملية',
      'cancel_google': 'تسجيل الدخول بـ Google انلغى أو فشل الاتصال',
      'guest_failed': 'فشل الدخول كضيف',
      'login_failed': 'فشل تسجيل الدخول',
      'login_failed_retry': 'فشل تسجيل الدخول، جرّب مرة ثانية',
      'phone_login_title': 'دخول برقم الجوال',
      'country_code_hint': '+966',
      'phone_hint': 'رقم الجوال',
      'otp_hint': 'رمز التحقق',
      'send_code': 'إرسال رمز التحقق',
      'confirm_code': 'تأكيد الرمز',
      'otp_sent': 'انرسل رمز التحقق لرقمك',
      'phone_fail': 'فشل التحقق من الجوال',
      'otp_fail': 'فشل تأكيد الرمز',
      'phone_or_country_required': 'فضلاً اكتب كود الدولة ورقم الجوال',
      'country_code_format': 'كود الدولة لازم يبدأ بـ + مثل +966',
      'send_code_failed': 'فشل إرسال رمز التحقق',
      'otp_required': 'فضلاً اكتب رمز التحقق',
      'change_language': 'تغيير اللغة',
      'privacy_policy': 'سياسة الخصوصية',
      'terms_of_service': 'شروط الاستخدام',
      'username_invalid':
          'اسم المستخدم لازم يكون حروف إنجليزية وأرقام و _ بس، بدون مسافات أو رموز.',
      'username_taken': 'الاسم هذا محجوز، اختر اسم ثاني.',
      'under_construction': 'اللعبة هذي لسا تحت التجهيز',
      'back': 'رجوع',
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
      'privacy_policy': 'Privacy policy',
      'terms_of_service': 'Terms of service',
      'username_invalid':
          'Username may only contain English letters, numbers and _, with no spaces or symbols.',
      'username_taken': 'This username is already taken, choose another one.',
      'under_construction': 'This game is still being prepared',
      'back': 'Back',
    },
  };
}
