import 'package:firebase_auth/firebase_auth.dart';

/// Player-facing text for auth failures. The raw Firebase exception is never
/// shown in the UI, and every message follows the app's current language.
class AuthErrorText {
  static String of(Object error, String language) {
    final isArabic = language == 'العربية';
    final code = error is FirebaseAuthException ? error.code : null;
    switch (code) {
      case 'invalid-email':
        return isArabic
            ? 'الإيميل غير صحيح.'
            : 'That email address is not valid.';
      case 'user-disabled':
        return isArabic ? 'الحساب ده متوقف.' : 'This account is disabled.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return isArabic
            ? 'الإيميل أو الباسورد غلط.'
            : 'Wrong email or password.';
      case 'email-already-in-use':
        return isArabic
            ? 'الإيميل ده مستخدم بالفعل.'
            : 'That email is already registered.';
      case 'weak-password':
        return passwordRule(language);
      case 'too-many-requests':
        return isArabic
            ? 'محاولات كتير. استنى شوية وجرب تاني.'
            : 'Too many attempts. Please wait and try again.';
      case 'network-request-failed':
        return isArabic
            ? 'مشكلة في الإنترنت. جرب تاني.'
            : 'Network problem. Please try again.';
      case 'requires-recent-login':
        return isArabic
            ? 'سجّل دخول تاني قبل العملية دي.'
            : 'Please sign in again to continue.';
      case 'permission-denied':
        return isArabic
            ? 'مش مسموح بالعملية دي.'
            : 'That action is not allowed.';
      case 'operation-not-allowed':
        return isArabic
            ? 'طريقة الدخول دي مش مفعّلة.'
            : 'This sign-in method is not enabled.';
      case 'missing-password':
        return isArabic ? 'اكتب الباسورد.' : 'Enter your password.';
      case 'invalid-verification-code':
      case 'invalid-verification-id':
        return isArabic
            ? 'كود التحقق غلط. جرب تاني.'
            : 'That verification code is not correct.';
      default:
        return isArabic
            ? 'حصل خطأ. جرب تاني.'
            : 'Something went wrong. Please try again.';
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
