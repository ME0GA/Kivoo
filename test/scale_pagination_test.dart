import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/config/startup_init.dart';
import 'package:kivoo/services/chat_service.dart';
import 'package:kivoo/services/firebase_database_service.dart';
import 'package:kivoo/widgets/profile_photo.dart';

// KIVOO_SCALE: guards the bounds that keep Firestore reads flat as
// accounts grow — page sizes, the finite offline cache, the composite
// indexes the paged queries need, and the avatar cache that stops the
// per-row public_profiles N+1. The query shapes themselves need a live
// Firestore, so these tests pin the constants/defaults they are built
// from (the defaults reference the constants directly).
void main() {
  test('chat and friends pages are capped at 20', () {
    expect(ChatService.chatPageSize, 20);
    expect(FirebaseDatabaseService.friendsPageSize, 20);
  });

  test('Firestore offline cache is finite (50 MB, not unlimited)', () {
    expect(StartupInit.firestoreCacheSizeBytes, 50 * 1024 * 1024);
    expect(StartupInit.firestoreCacheSizeBytes, greaterThan(0));
  });

  test('avatar empty-result cache expires instead of pinning forever', () {
    expect(ProfilePhoto.emptyCacheTtl, greaterThan(Duration.zero));
    expect(ProfilePhoto.emptyCacheTtl, lessThan(const Duration(hours: 1)));
  });

  test('loadFor serves a cached photo without touching Firestore', () async {
    // No Firebase app exists in this test: if loadFor tried to read
    // public_profiles it would fall into its catch and return the
    // cache anyway, so also pin that a fresh setCached value (the
    // own-photo update path) is what comes back.
    ProfilePhoto.setCached('scale-test-uid', 'https://example.com/a.png');
    expect(
      ProfilePhoto.cachedFor('scale-test-uid'),
      'https://example.com/a.png',
    );
    expect(
      await ProfilePhoto.loadFor('scale-test-uid'),
      'https://example.com/a.png',
    );
    // Empty uid never reads.
    expect(await ProfilePhoto.loadFor(''), '');
    expect(await ProfilePhoto.loadByName('  '), '');
  });

  test('firestore.indexes.json covers invite thread + paged chats', () {
    final decoded =
        jsonDecode(File('firestore.indexes.json').readAsStringSync())
            as Map<String, dynamic>;
    final indexes = (decoded['indexes'] as List<dynamic>)
        .cast<Map<String, dynamic>>();

    bool hasIndex(String collection, List<String> fields) {
      return indexes.any((index) {
        if (index['collectionGroup'] != collection) return false;
        final paths = (index['fields'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .map((f) => f['fieldPath'] as String)
            .toList();
        return paths.length == fields.length &&
            List.generate(
              paths.length,
              (i) => paths[i] == fields[i],
            ).every((same) => same);
      });
    }

    // Invite thread Filter.or branches: (from_uid, to_uid) both ways.
    expect(hasIndex('game_invites', ['from_uid', 'to_uid']), isTrue);
    // Pre-existing indexes stay.
    expect(
      hasIndex('game_invites', ['status', 'to_uid', 'created_at']),
      isTrue,
    );
    expect(hasIndex('game_invites', ['from_uid', 'to_uid', 'status']), isTrue);
    expect(hasIndex('game_invites', ['to_uid', 'status']), isTrue);
    // Paged/live chat list: members array-contains + updated_at.
    expect(hasIndex('chats', ['members', 'updated_at']), isTrue);
  });
}
