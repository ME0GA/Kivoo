'use strict';

/**
 * One-off backfill: create `public_profiles/{uid}` for every existing user.
 *
 * The `mirrorPublicProfile` trigger only fires on writes AFTER it is
 * deployed, so players who never edit their profile afterwards would stay
 * invisible to the leaderboard and friend lookup. Run this once, after the
 * functions are deployed:
 *
 *   cd functions
 *   npm install
 *   GOOGLE_APPLICATION_CREDENTIALS=/path/to/service-account.json \
 *     node backfill-public-profiles.js
 *
 * It reads `users` in pages of 500 and writes the matching public profile
 * (username / player_id / photo + public stats) with merge, so it is safe
 * to re-run. It prints only counts and uids — never profile contents.
 * The service account needs Firestore read/write on this project.
 */

const admin = require('firebase-admin');

admin.initializeApp();
const db = admin.firestore();
const FieldValue = admin.firestore.FieldValue;

const PAGE_SIZE = 500;

async function main() {
  let last = null;
  let scanned = 0;
  let written = 0;
  let skipped = 0;
  for (;;) {
    let query = db.collection('users').orderBy('__name__').limit(PAGE_SIZE);
    if (last) query = query.startAfter(last);
    const snap = await query.get();
    if (snap.empty) break;
    for (const doc of snap.docs) {
      scanned += 1;
      last = doc;
      const data = doc.data() || {};
      const stats = data.stats && typeof data.stats === 'object' ? data.stats : {};
      const patch = {updated_at: FieldValue.serverTimestamp()};
      if (typeof data.username === 'string') patch.username = data.username;
      if (typeof data.player_id === 'string') patch.player_id = data.player_id;
      if (typeof data.photo === 'string') patch.photo = data.photo;
      const publicStats = {};
      for (const key of ['games', 'wins', 'points', 'tile_match_best']) {
        if (typeof stats[key] === 'number') publicStats[key] = stats[key];
      }
      if (Object.keys(publicStats).length > 0) patch.stats = publicStats;
      if (Object.keys(patch).length <= 1) {
        skipped += 1;
        continue;
      }
      await db.collection('public_profiles').doc(doc.id).set(patch, {merge: true});
      written += 1;
    }
    // eslint-disable-next-line no-console
    console.log(`scanned=${scanned} written=${written} skipped=${skipped}`);
  }
  // eslint-disable-next-line no-console
  console.log(`DONE scanned=${scanned} written=${written} skipped=${skipped}`);
}

main().catch((error) => {
  // eslint-disable-next-line no-console
  console.error('BACKFILL FAILED:', error && error.message ? error.message : error);
  process.exit(1);
});
