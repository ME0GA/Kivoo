import 'package:firebase_auth/firebase_auth.dart';

/// Player-facing text for auth failures. The raw Firebase exception is never
/// shown in the UI, and every message follows the app's current language.
class AuthErrorText {
  static String of(Object error, String language) {
    final isArabic = language != 'English';
    String pick(String eg, String sa, String en) {
      if (language == 'English') return en;
      if (language == 'العربية (السعودية)') return sa;
      return eg;
    }
    final code = error is FirebaseAuthException ? error.code : null;
    switch (code) {
      case 'invalid-email':
        return pick('الإيميل غير صحيح.', 'الإيميل مو صحيح.', 'That email address is not valid.');
      case 'user-disabled':
        return pick('الحساب ده متوقف.', 'الحساب هذا متوقف.', 'This account is disabled.');
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return pick('الإيميل أو الباسورد غلط.', 'الإيميل أو الباسورد غلط.', 'Wrong email or password.');
      case 'email-already-in-use':
        return pick('الإيميل ده مستخدم بالفعل.', 'الإيميل هذا مستخدم من قبل.', 'That email is already registered.');
      case 'weak-password':
        return passwordRule(language);
      case 'too-many-requests':
        return pick('محاولات كتير. استنى شوية وجرب تاني.', 'محاولات كثيرة. انتظر شوي وجرّب مرة ثانية.', 'Too many attempts. Please wait and try again.');
      case 'network-request-failed':
        return pick('مشكلة في الإنترنت. جرب تاني.', 'مشكلة في الإنترنت. جرّب مرة ثانية.', 'Network problem. Please try again.');
      case 'requires-recent-login':
        return pick('سجّل دخول تاني قبل العملية دي.', 'سجّل دخول مرة ثانية قبل العملية هذه.', 'Please sign in again to continue.');
      case 'permission-denied':
        return pick('مش مسموح بالعملية دي.', 'مو مسموح بالعملية هذه.', 'That action is not allowed.');
      case 'operation-not-allowed':
        return pick('طريقة الدخول دي مش مفعّلة.', 'طريقة الدخول هذه مو مفعّلة.', 'This sign-in method is not enabled.');
      case 'missing-password':
        return pick('اكتب الباسورد.', 'اكتب كلمة المرور.', 'Enter your password.');
      case 'invalid-verification-code':
      case 'invalid-verification-id':
        return pick('كود التحقق غلط. جرب تاني.', 'كود التحقق غلط. جرّب مرة ثانية.', 'That verification code is not correct.');
      default:
        return pick('حصل خطأ. جرب تاني.', 'صار خطأ. جرّب مرة ثانية.', 'Something went wrong. Please try again.');
    }
  }

  /// Firebase rejects passwords with no non-alphanumeric character, and the
  /// app requires at least 6 characters.
  static bool isStrongPassword(String password) {
    if (password.length < 6) return false;
    return RegExp(r'[^A-Za-z0-9]').hasMatch(password);
  }

  static String passwordRule(String language) => language == 'العربية'
      ? 'الباسورد لازم ٦ حروف على الأقل وفيه رمز زي ! أو #'
      : 'Password needs at least 6 characters including a symbol like ! or #';
}

