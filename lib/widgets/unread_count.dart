import 'package:flutter/material.dart';

import '../../services/notification_service.dart';

/// Bell badge with its own Firestore listener: the unread count rebuilds
/// only this badge instead of the whole home screen on every notification
/// change. Used by the AppBar bell and the Me-tab notifications row.
class UnreadCount extends StatelessWidget {
  const UnreadCount({super.key, required this.uid, required this.builder});

  final String uid;
  final Widget Function(BuildContext context, int unreadCount) builder;

  @override
  Widget build(BuildContext context) {
    if (uid.isEmpty) return builder(context, 0);
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: NotificationService.stream(uid),
      builder: (context, snapshot) {
        final rows = snapshot.data ?? const <Map<String, dynamic>>[];
        return builder(context, NotificationService.unreadCount(rows));
      },
    );
  }
}
