import 'package:flutter/material.dart';

import '../../services/account_deletion.dart';
import '../../widgets/app_banner.dart';
import '../../config/app_theme.dart';
import '../../services/firebase_database_service.dart';

class AccountProtectionScreen extends StatefulWidget {
  final bool isDarkMode;
  final bool isArabic;
  final String uid;
  final VoidCallback? onChangePassword;
  final VoidCallback onDeleteAccount;
  final VoidCallback? onLinkEmail;

  const AccountProtectionScreen({
    super.key,
    this.onLinkEmail,
    required this.isDarkMode,
    required this.isArabic,
    required this.uid,
    required this.onChangePassword,
    required this.onDeleteAccount,
  });

  @override
  State<AccountProtectionScreen> createState() =>
      _AccountProtectionScreenState();
}

class _AccountProtectionScreenState extends State<AccountProtectionScreen> {
  DateTime? _purgeAfter;
  List<String> _blockedUids = [];
  bool _loadingBlocked = true;
  final Map<String, String> _blockedNames = <String, String>{};

  @override
  void initState() {
    super.initState();
    _loadPending();
    _loadBlocked();
  }

  Future<void> _loadPending() async {
    final purgeAfter = await AccountDeletion.pendingPurgeAfter(widget.uid);
    if (!mounted) return;
    setState(() => _purgeAfter = purgeAfter);
  }

  Future<void> _loadBlocked() async {
    final uids = await FirebaseDatabaseService.blockedUids(widget.uid);
    if (!mounted) return;
    setState(() {
      _blockedUids = uids;
      _loadingBlocked = false;
    });
    for (final uid in uids) {
      final name = await FirebaseDatabaseService.getUsernameForUid(uid);
      if (!mounted) return;
      setState(() {
        _blockedNames[uid] = name.isEmpty ? uid : name;
      });
    }
  }

  Future<void> _cancelDeletion() async {
    final cancelled = await AccountDeletion.cancelIfPending(widget.uid);
    if (!mounted) return;
    if (cancelled) {
      setState(() => _purgeAfter = null);
      AppBanner.auto(context, widget.isArabic
                ? 'تم إلغاء حذف الحساب، حسابك رجع زي ما كان'
                : 'Account deletion cancelled, your account is back as it was');
    }
  }

  Future<void> _unblock(String uid) async {
    await FirebaseDatabaseService.unblockUser(widget.uid, uid);
    if (!mounted) return;
    setState(() {
      _blockedUids.remove(uid);
      _blockedNames.remove(uid);
    });
    AppBanner.auto(context, widget.isArabic ? 'اتشال الحظر' : 'Unblocked');
  }

  String _ar(String ar, String en) => widget.isArabic ? ar : en;

  @override
  Widget build(BuildContext context) {
    final isDarkMode = widget.isDarkMode;
    final textColor = KivooTheme.ink(isDarkMode);
    final mutedColor = isDarkMode ? Colors.white60 : Colors.black54;
    final cardColor = isDarkMode
        ? Colors.white.withValues(alpha: 0.07)
        : Colors.white;

    Widget row(
      IconData icon,
      Color iconColor,
      String title,
      VoidCallback onTap,
    ) {
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: KivooTheme.glassViolet.withValues(alpha: 0.25),
          ),
        ),
        child: ListTile(
          leading: Icon(icon, color: iconColor),
          title: Text(
            title,
            style: TextStyle(color: textColor, fontWeight: FontWeight.w600),
          ),
          trailing: Icon(
            widget.isArabic
                ? Icons.chevron_left_rounded
                : Icons.chevron_right_rounded,
            color: mutedColor,
          ),
          onTap: onTap,
        ),
      );
    }

    final purgeAfter = _purgeAfter;
    final purgeDate = purgeAfter == null
        ? ''
        : '${purgeAfter.year}-${purgeAfter.month.toString().padLeft(2, '0')}-${purgeAfter.day.toString().padLeft(2, '0')}';

    return Directionality(
      textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          elevation: 0,
          backgroundColor: Colors.transparent,
          title: Text(
            _ar('حماية الحساب', 'Account protection'),
            style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
          ),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
            children: [
              if (widget.onLinkEmail != null)
                row(
                  Icons.mark_email_read_rounded,
                  KivooTheme.successMint,
                  _ar('اربط حسابك بإيميل', 'Link an email to your account'),
                  widget.onLinkEmail!,
                ),
              if (widget.onChangePassword != null)
                row(
                  Icons.lock_reset_rounded,
                  KivooTheme.violetSoft,
                  _ar('تغيير كلمة المرور', 'Change password'),
                  widget.onChangePassword!,
                ),
              row(
                Icons.delete_forever_rounded,
                KivooTheme.errorAlt,
                _ar('حذف الحساب', 'Delete account'),
                widget.onDeleteAccount,
              ),
              // M13: a pending deletion is visible here, with a Cancel
              // option. Note: the final purge after the 14 days still needs
              // the server-side job (see AccountDeletion).
              if (purgeAfter != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: KivooTheme.errorAlt.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: KivooTheme.errorAlt.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            color: KivooTheme.errorAlt,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _ar(
                                'طلب حذف الحساب لسه مستني',
                                'Account deletion pending',
                              ),
                              style: TextStyle(
                                color: textColor,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _ar(
                          'طلب حذف حسابك اتسجّل. حسابك هيفضل موجود لحد يوم $purgeDate (فترة سماح 14 يوم) — لو سجّلت دخول قبلها الحذف بيتلغي. الحذف بيكمل خلال 30 يوم من طلبك.',
                          'Your deletion request is recorded. Your account stays until $purgeDate (14-day grace period) — signing in before then cancels the deletion. Deletion is completed within 30 days of your request.',
                        ),
                        style: TextStyle(color: mutedColor, fontSize: 13),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _cancelDeletion,
                        style: FilledButton.styleFrom(
                          backgroundColor: KivooTheme.glassViolet,
                        ),
                        child: Text(_ar('إلغاء الحذف', 'Cancel deletion')),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                _ar('المحظورين', 'Blocked users'),
                style: TextStyle(
                  color: textColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 10),
              if (_loadingBlocked)
                const Center(child: CircularProgressIndicator())
              else if (_blockedUids.isEmpty)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: cardColor,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: KivooTheme.glassViolet.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Text(
                    _ar('مفيش حد محظور', 'Nobody is blocked'),
                    style: TextStyle(color: mutedColor),
                  ),
                )
              else
                for (final uid in _blockedUids)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: KivooTheme.glassViolet.withValues(alpha: 0.25),
                      ),
                    ),
                    child: ListTile(
                      leading: const Icon(
                        Icons.block_rounded,
                        color: Colors.redAccent,
                      ),
                      title: Text(
                        _blockedNames[uid] ?? uid,
                        style: TextStyle(
                          color: textColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      trailing: TextButton(
                        onPressed: () => _unblock(uid),
                        child: Text(_ar('إلغاء الحظر', 'Unblock')),
                      ),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
