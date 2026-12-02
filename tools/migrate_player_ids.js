// One-off migration: rewrite every user's player_id to the new 8-character
// format (alphabet 23456789ABCDEFGHJKLMNPQRSTUVWXYZ), keeping ids unique.
//
// Run from the "Migrate player ids" GitHub workflow on the branch, never on
// main. Without APPLY=APPLY it is a dry run: it prints exactly what it would
// change and writes nothing.
//
// A few ids are set by hand instead of generated (CUSTOM_PLAYER_IDS below).
// Those documents are marked with player_id_custom: true, and the sweep never
// rewrites a marked document, so re-running this after a production deploy
// leaves a hand-set id alone.
const admin = require('firebase-admin');

const ALPHABET = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
const NEW_ID = /^[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{8}$/;

// Hand-set ids: uid -> the exact id to keep.
const CUSTOM_PLAYER_IDS = {
  // Marwan: his name as his id, set by hand at his request.
  cjPmzSLusOP9OU5apqs3YATec5f2: 'MARWAN126',
  // His personal account (username "mega", Google mega.ymax@gmail.com).
  wJbCcchOhDXmBN1XMSRKwIsk6ok1: 'MEGA',
  // The project account (username "kivoo", Google services.kivoo@gmail.com).
  nApQxk67HcfWu6YBJGNZBIEWXHy2: 'KIVOO',
};

// Documents that used to hold a hand-set id and go back to a generated one.
const RELEASE_CUSTOM = ['DFU72Os8IMbBMZhqdTQ6oj9ICB33'];

function generate() {
  let out = '';
  for (let i = 0; i < 8; i++) {
    out += ALPHABET[Math.floor(Math.random() * ALPHABET.length)];
  }
  return out;
}

async function main() {
  const apply = (process.env.APPLY || '').trim() === 'APPLY';
  const sa = JSON.parse(process.env.SA || '{}');
  admin.initializeApp({ credential: admin.credential.cert(sa) });
  const db = admin.firestore();

  const snap = await db.collection('users').get();
  const byUid = new Map();
  snap.forEach((doc) => byUid.set(doc.id, doc));

  // 0. Documents that go back to a generated id: drop the hand-set marker so
  // the sweep below treats them like everyone else.
  const released = [];
  for (const uid of RELEASE_CUSTOM) {
    const doc = byUid.get(uid);
    if (!doc) {
      released.push({ uid, result: 'missing_doc' });
      continue;
    }
    const current = doc.get('player_id');
    if (apply) {
      await db
        .collection('users')
        .doc(uid)
        .update({ player_id_custom: admin.firestore.FieldValue.delete() });
    }
    released.push({
      uid,
      old: current === undefined ? null : current,
      result: apply ? 'released' : 'would_release',
    });
  }

  // 1. Hand-set ids first, so the sweep below can never overwrite them.
  const custom = [];
  for (const [uid, wanted] of Object.entries(CUSTOM_PLAYER_IDS)) {
    const doc = byUid.get(uid);
    if (!doc) {
      custom.push({ uid, wanted, result: 'missing_doc' });
      continue;
    }
    const current = doc.get('player_id');
    const flagged = doc.get('player_id_custom') === true;
    const alreadySet = current === wanted && flagged;

    // Uniqueness: nobody else may already hold this id, whatever its case.
    const clash = snap.docs.find(
      (other) =>
        other.id !== uid &&
        !Object.prototype.hasOwnProperty.call(CUSTOM_PLAYER_IDS, other.id) &&
        RELEASE_CUSTOM.indexOf(other.id) < 0 &&
        typeof other.get('player_id') === 'string' &&
        other.get('player_id').trim().toUpperCase() === wanted.toUpperCase()
    );
    if (clash) {
      custom.push({
        uid,
        wanted,
        result: 'collision',
        clash_uid: clash.id,
        clash_username: clash.get('username') || null,
      });
      continue;
    }
    if (!alreadySet && apply) {
      await db.collection('users').doc(uid).set(
        {
          player_id: wanted,
          player_id_custom: true,
          updated_at: admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
    }
    custom.push({
      uid,
      old: current === undefined ? null : current,
      new: wanted,
      result: alreadySet ? 'already_set' : apply ? 'set' : 'would_set',
    });
  }

  // 2. Everything else. Every id in the database is reserved, so a generated
  // one can never collide with an existing or hand-set id.
  const used = new Set(Object.values(CUSTOM_PLAYER_IDS));
  snap.forEach((doc) => {
    const id = doc.get('player_id');
    if (typeof id === 'string' && id.trim()) used.add(id.trim());
  });

  const todo = [];
  snap.forEach((doc) => {
    if (Object.prototype.hasOwnProperty.call(CUSTOM_PLAYER_IDS, doc.id)) return;
    if (doc.get('player_id_custom') === true && RELEASE_CUSTOM.indexOf(doc.id) < 0) {
      return;
    }
    const id = doc.get('player_id');
    if (!(typeof id === 'string' && NEW_ID.test(id))) {
      todo.push({ uid: doc.id, old: id === undefined ? null : id });
    }
  });

  console.log(
    `users=${snap.size} to_migrate=${todo.length} custom=${custom.length} apply=${apply}`
  );

  const results = [];
  for (const user of todo) {
    let next = generate();
    while (used.has(next)) {
      next = generate();
    }
    used.add(next);
    results.push({ uid: user.uid, old: user.old, new: next });
    if (apply) {
      await db.collection('users').doc(user.uid).update({ player_id: next });
    }
  }

  for (const row of results) {
    console.log(`${row.uid}  ${row.old}  ->  ${row.new}`);
  }
  console.log(`DONE apply=${apply} migrated=${results.length}`);

  // Keep a durable record of this run so the result can be read from the
  // Firestore console without digging through workflow logs.
  const reportRef = db
    .collection('migration_reports')
    .doc('player_ids_' + Date.now());
  await reportRef.set({
    apply,
    total_users: snap.size,
    already_new: snap.size - todo.length - custom.length,
    to_migrate: todo.length,
    rows: results,
    custom,
    released,
    users: snap.docs.map((doc) => ({
      uid: doc.id,
      username: doc.get('username') || null,
      player_id:
        CUSTOM_PLAYER_IDS[doc.id] !== undefined
          ? CUSTOM_PLAYER_IDS[doc.id]
          : doc.get('player_id') || null,
      custom: doc.get('player_id_custom') === true ||
        CUSTOM_PLAYER_IDS[doc.id] !== undefined,
    })),
    created_at: admin.firestore.FieldValue.serverTimestamp(),
  });
  console.log('report written:', reportRef.path);
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
