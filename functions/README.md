# Kivoo economy Cloud Functions

Server-side economy for Kivoo (project `kivoo-kivoo`, region `us-central1`).
Implemented 2026-12-03 as the S1/S2 follow-up to the security-fix round:
the Firestore rules on main deny every client write to `coins`, `gems`,
`season`, `stats` and `daily`, and `users/{uid}` is readable only by its
owner. These functions are the only writer of those fields, and the
`mirrorPublicProfile` trigger is the only writer of public `stats`.

## Deploy

```sh
cd functions
npm install
firebase deploy --only functions
```

Then run the one-off backfill once (existing users have no public profile
until something writes their `users` doc):

```sh
GOOGLE_APPLICATION_CREDENTIALS=/path/to/service-account.json npm run backfill
```

Deploying needs the Firebase CLI logged in as a project owner/editor.
Nothing here deploys itself from GitHub — there is no functions workflow
yet; add one to `.github/workflows/` if auto-deploy is wanted.

## Functions

All callables require a signed-in user. Amounts always come from the
server catalogs in `index.js`, never from caller parameters. A failed
claim/purchase returns `{ok: false, reason}` (`already-claimed`,
`target-not-reached`, `insufficient`, `already-owned`, `duplicate`,
`not-faster`); malformed calls throw `invalid-argument` /
`unauthenticated` / `already-exists`.

| Function | What it does |
|---|---|
| `claimTask({taskId})` | Daily-task reward from `DAILY_TASKS`; also checks the counter reached the target. |
| `claimChest({threshold})` | Chest coins from `CHEST_COINS`; also checks `activity >= threshold`. |
| `claimDailyLogin()` | +25 coins, once per UTC day. |
| `claimSeasonLevel({level})` | +50 coins; XP requirement `(level-1)*100` checked server-side. |
| `recordActivity({kind})` | Daily counters + season XP for `play` / `win` / `react` / `invite`. No coins. |
| `recordGameResult({game, gameId, won, tileMatchSeconds})` | Stats + daily + XP in one transaction, deduped by game id (except `quiz`, which has no id). |
| `recordTileMatchTime({seconds})` | Best cleared Tile Match time only (slower runs never overwrite). |
| `buyShopItem({itemId})` | Price from `SHOP_ITEMS`; balance + ownership re-checked in the transaction. Frames are equipped on purchase, as before. |
| `sendGift({toUid, giftId})` | Gift price from `GIFTS` (1–500); sender debited in a transaction. The receiver gets no coins — a gift is a chat display. `toUid` may be empty for a guest recipient. |
| `renameUser({newName})` | Paid username change (ladder 6000/9000/12000/16000, then +5000); reservation + public profile updated in the same transaction. |
| `getFriendsPlaying()` | Friends in rooms right now — friendship-gated; `playing` stays private in `users/{uid}`. |
| `mirrorPublicProfile` (trigger) | `users/{uid}` write → `public_profiles/{uid}` (username / player_id / photo + public stats). Deletes the public doc when the user doc is deleted. |

`buyShopItem` and `sendGift` also write a server-only `economy_ledger`
entry (no client rule allows reading it) for auditing.

## Server day

Daily counters use the **UTC** calendar day (`todayKey`). The client
shows its local day, so near midnight (Cairo is UTC+2/+3) the counters
can look one day off until local midnight — claims are still enforced
server-side, only the display can lag.

## Honest limits

- Game outcomes are still **client-declared**. `recordGameResult`
  makes the accounting atomic and replay-safe, but it cannot prove the
  game happened (S7 needs server-side game logic).
- `recordActivity` counters only move by fixed amounts per call, but a
  hostile client can call it repeatedly; the task-target checks on claims
  are the backstop, not a proof of play.
- No per-user rate limiting beyond the per-day / per-game idempotency.
- App Check is **not** enforced on these callables yet; flip it on in
  `index.js` (`enforceAppCheck`) only after App Check metrics look clean,
  or the economy breaks for legit players.

## Tests

```sh
cd functions
npm install
npm test        # pure-logic tests, no credentials, no emulator
node --check index.js
```

There is no Firestore emulator run here (no Java on the build machine),
so the transaction bodies are verified by reading, not by execution —
deploy to the project and watch the Functions logs on first use.
