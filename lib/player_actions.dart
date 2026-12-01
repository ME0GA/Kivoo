import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'app_theme.dart';

import 'firebase_database_service.dart';

/// The report/block sheet for any player a screen shows: friends list, a
/// lobby seat, a game player card. Reports go to the `reports` collection
/// (owner-readable only); blocking adds the uid to the blocker's own profile,
/// so the player disappears from friends, requests and invites.
Future<void> showPlayerActions(
  BuildContext context, {
  required String uid,
  required String name,
  bool isArabic = true,
  bool isDarkMode = true,
}) async {
  final myUid = FirebaseAuth.instance.currentUser?.uid ?? '';
  if (uid.isEmpty || myUid.isEmpty || uid == myUid) return;
  final displayName = name.trim().isEmpty ? 'Player' : name.trim();
  final action = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: isDarkMode ? VoicePalette.panel : Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ListTile(
            leading: const Icon(Icons.person),
            title: Text(displayName),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.flag_rounded, color: Colors.orange),
            title: Text(isArabic ? 'بلاغ' : 'Report'),
            onTap: () => Navigator.pop(sheetContext, 'report'),
          ),
          ListTile(
            leading: const Icon(Icons.block_rounded, color: Colors.redAccent),
            title: Text(isArabic ? 'حظر' : 'Block'),
            onTap: () => Navigator.pop(sheetContext, 'block'),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return;

  if (action == 'report') {
    const reasonsAr = <String>[
      'إساءة أو شتيمة',
      'غش أو تحايل',
      'اسم أو صورة غير لائقة',
      'مضايقة متكررة',
      'حاجة تانية',
    ];
    const reasonsEn = <String>[
      'Abuse or insults',
      'Cheating',
      'Offensive name or photo',
      'Repeated harassment',
      'Something else',
    ];
    final reasons = isArabic ? reasonsAr : reasonsEn;
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(isArabic ? 'سبب البلاغ' : 'Report reason'),
        children: <Widget>[
          for (final r in reasons)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, r),
              child: Text(r),
            ),
        ],
      ),
    );
    if (reason == null || !context.mounted) return;
    try {
      await FirebaseDatabaseService.reportPlayer(
        reporterUid: myUid,
        reportedUid: uid,
        reason: reason,
        reportedName: displayName,
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isArabic
                ? 'وصلنا البلاغ، شكراً. مش هيوصله إنك بلغت عنه.'
                : 'Report sent, thanks. They are not told.',
          ),
        ),
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isArabic ? 'البلاغ مافيش فشل، جرب تاني' : 'Report failed'),
        ),
      );
    }
    return;
  }

  // Block: confirm first, then refresh the blocked cache so every list and
  // invite stream drops the player right away.
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(isArabic ? 'حظر $displayName؟' : 'Block $displayName?'),
      content: Text(
        isArabic
            ? 'هيختفي من قائمة أصحابك وطلبات الصداقة والدعوات.'
            : 'They will disappear from your friends, requests and invites.',
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(isArabic ? 'إلغاء' : 'Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(isArabic ? 'حظر' : 'Block'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  try {
    await FirebaseDatabaseService.blockUser(myUid, uid);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(isArabic ? 'اتحظر $displayName' : '$displayName blocked'),
      ),
    );
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(isArabic ? 'الحظر فشل، جرب تاني' : 'Block failed')),
    );
  }
}
