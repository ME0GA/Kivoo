// One-off migration: rewrite every user's player_id to the new 8-character
// format (alphabet 23456789ABCDEFGHJKLMNPQRSTUVWXYZ), keeping ids unique.
//
// Run from the "Migrate player ids" GitHub workflow on the branch, never on
// main. Without APPLY=APPLY it is a dry run: it prints exactly what it would
// change and writes nothing.
// Run 2 (apply): first full sweep of all user docs.
const admin = require('firebase-admin');

const ALPHABET = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
const NEW_ID = /^[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{8}$/;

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
  const used = new Set();
  snap.forEach((doc) => {
    const id = doc.get('player_id');
    if (typeof id === 'string' && NEW_ID.test(id)) used.add(id);
  });

  const todo = [];
  snap.forEach((doc) => {
    const id = doc.get('player_id');
    if (!(typeof id === 'string' && NEW_ID.test(id))) {
      todo.push({ uid: doc.id, old: id === undefined ? null : id });
    }
  });

  console.log(
    `users=${snap.size} already_new=${snap.size - todo.length} to_migrate=${todo.length} apply=${apply}`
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
    already_new: snap.size - todo.length,
    to_migrate: todo.length,
    rows: results,
    created_at: admin.firestore.FieldValue.serverTimestamp(),
  });
  console.log('report written:', reportRef.path);
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
