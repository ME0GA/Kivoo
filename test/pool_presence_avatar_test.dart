import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/config/localization.dart';
import 'package:kivoo/pool/pool_presence_avatar.dart';

void main() {
  testWidgets('offline avatar is dimmed to 45% with offline marker', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PoolPresenceAvatar(
            name: 'Salma',
            presence: PoolPresence.offline,
          ),
        ),
      ),
    );
    final opacity = tester.widget<Opacity>(find.byType(Opacity));
    expect(opacity.opacity, 0.45);
    expect(find.byIcon(Icons.remove_rounded), findsOneWidget);
  });

  testWidgets('online avatar is not dimmed and has no offline marker', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PoolPresenceAvatar(
            name: 'Ammar',
            presence: PoolPresence.online,
          ),
        ),
      ),
    );
    final opacity = tester.widget<Opacity>(find.byType(Opacity));
    expect(opacity.opacity, 1.0);
    expect(find.byIcon(Icons.remove_rounded), findsNothing);
  });

  testWidgets('unknown presence: no dimming, no marker', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: PoolPresenceAvatar(name: 'X')),
      ),
    );
    final opacity = tester.widget<Opacity>(find.byType(Opacity));
    expect(opacity.opacity, 1.0);
    expect(find.byIcon(Icons.remove_rounded), findsNothing);
  });

  test('last seen label from lastSeenMs', () {
    appLocale.setLanguageSilently('العربية (مصر)');
    final now = DateTime(2026, 12, 17, 14, 0);
    final twoHoursAgo = now.subtract(const Duration(hours: 2));
    expect(
      poolLastSeenLabel(twoHoursAgo.millisecondsSinceEpoch, now: now),
      'آخر ظهور من 2 ساعة',
    );
    expect(poolLastSeenLabel(null, now: now), isNull);
    expect(poolLastSeenLabel(0, now: now), isNull);
  });
}
