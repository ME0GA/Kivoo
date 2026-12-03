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
| `recordActivity({kind})` | Daily counters + season XP for `play` / `win` / `react` / `invite`. No coins. Rate-limited (60/hour, 10/minute burst). |
| `recordGameResult({game, gameId, won, tileMatchSeconds})` | Stats + daily + XP in one transaction, deduped by game id (except `quiz`, which has no id). Strict payload validation + rate limit (60/hour, 5/minute burst). |
| `recordTileMatchTime({seconds})` | Best cleared Tile Match time only (slower runs never overwrite). Rate-limited (60/hour, 5/minute burst). |
| `buyShopItem({itemId})` | Price from `SHOP_ITEMS`; balance + ownership re-checked in the transaction. Frames are equipped on purchase, as before. |
| `sendGift({toUid, giftId})` | Gift price from `GIFTS` (1–500); sender debited in a transaction. The receiver gets no coins — a gift is a chat display. `toUid` may be empty for a guest recipient. |
| `renameUser({newName})` | Paid username change (ladder 6000/9000/12000/16000, then +5000); reservation + public profile updated in the same transaction. |
| `getFriendsPlaying()` | Friends in rooms right now — friendship-gated; `playing` stays private in `users/{uid}`. |
| `createGroupChat({title, memberUids})` | Creates a group chat (S5): every member must exist and be an accepted friend of the caller; display names resolved server-side. Rate-limited (20/hour, 3/minute burst). |
| `mirrorPublicProfile` (trigger) | `users/{uid}` write → `public_profiles/{uid}` (username / player_id / photo + public stats). Deletes the public doc when the user doc is deleted. |
| `trimUnreadNotifications` (trigger) | `users/{uid}/notifications/{id}` create → trims the oldest unread entries past 100 per user (S4). |

`buyShopItem` and `sendGift` also write a server-only `economy_ledger`
entry (no client rule allows reading it) for auditing.

## Authoritative outcomes (S7) — what the server checks

`recordGameResult` and `recordActivity` are still client-declared calls,
but the server now bounds what a hostile client can do with them:

- **Strict payload validation, before any read or write.** `won` must be
  a boolean (`won: "yes"` used to record a silent loss); `tileMatchSeconds`
  must be an integer in 0..3600 when present, and a positive time on any
  game other than Tile Match is rejected as contradictory; `gameId` must
  be a string of at most 100 chars with no control characters. A bad
  payload throws `invalid-argument` and writes nothing. The client sends
  no `tileMatchSeconds` today and no game id for UNO / Tile Match /
  quiz — those payloads stay accepted.
- **Dedupe.** A replayed game id returns `{ok: true, recorded: false,
  reason: 'duplicate'}` and counts once (last 30 ids per game kept).
- **Per-user rate limits.** `recordGameResult` 60/hour + 5/minute burst,
  `recordActivity` 60/hour + 10/minute burst, `recordTileMatchTime`
  60/hour + 5/minute burst. State lives in `function_limits/{uid}` —
  a server-only collection (no client rule touches it) — checked and
  advanced inside the same transaction as the work. Over the cap the call
  returns `{ok: false, reason: 'rate-limited'}` and writes nothing; a
  denied call consumes no quota and cannot extend its window.

What this still cannot do: prove the game happened. A hostile client can
still claim wins it did not earn — only slower (60/hour) and with
strictly shaped payloads. Real proof needs server-side game logic (a
server-authoritative engine, or a check of the room state on
Mega_Server), which is a separate project, not a validation round.

## Unread-notifications cap (S4)

The rules cannot express "at most N unread docs", so the cap lives in
the `trimUnreadNotifications` trigger: every new bell entry that pushes
a user past **100 unread** deletes the oldest unread entries beyond the
cap (newest 100 kept). The bell UI only shows 60, so nothing a player
would read is ever trimmed. The trigger only acts on creates, never on
reads or mark-all-read updates, and its own deletes cannot loop it.
The query uses only the automatic single-field index on `read` — no
composite index is needed (and none is added: an index change would
deploy with the new `firestore.rules` this round, which is forbidden
until pre-publish — see below).

## Group friendship check (S5)

Group creation moved to `createGroupChat`. The function checks, with
the Admin SDK, that every member exists and is an accepted friend of
the creator (`users/{creator}/friends/{member}`), resolves display names
from `public_profiles` (never trusting caller-supplied names), sanitizes
the title server-side, and writes the chat doc itself. The client
(`ChatService.createGroup`) keeps a fast local pre-check and then calls
the function; it no longer writes the chat doc directly. User-facing
failures return `{ok: false, reason}` — `not-friends`,
`unknown-member`, `too-few-members`, `too-many-members`, `bad-members`,
`rate-limited`.

One half is still staged, not live: the rules still allow a modified
client to create a group directly (`validChatCreate` cannot check
friendship per member — rules have no loop over a list). The rules
change that denies client-created groups outright (groups only via this
function) is staged for pre-publish in
`hidden_files/polish-func-rules-staged.md`. Do NOT deploy it yet: it
ships with the new `firestore.rules`, which would freeze the economy
until the functions are deployed. Adding members to an existing group
(`chatAddMembers`) is likewise still rules-only and has no client call
site — a future `addGroupMembers` callable, not this round.

## App Check

Every callable takes `APP_CHECK_OPTIONS`, driven by the
`ENFORCE_APP_CHECK` flag at the top of `index.js` — **OFF by default**.

**One-line flip (pre-publish only):**

```js
const ENFORCE_APP_CHECK = false;   // index.js, near the top
//  → change to `true`, then: firebase deploy --only functions
```

Do not flip it before App Check is enabled in the Firebase console AND
the App Check metrics show clean attestation for the real apps (web +
Android). Flipping it early rejects every call without a valid App
Check token — legit players lose the economy, the leaderboard and group
creation. The flag is exported in `__test` and a unit test asserts it
defaults to `false`, so an accidental flip fails `npm test`.

## Server day

Daily counters use the **UTC** calendar day (`todayKey`). The client
shows its local day, so near midnight (Cairo is UTC+2/+3) the counters
can look one day off until local midnight — claims are still enforced
server-side, only the display can lag.

## Honest limits

- Game outcomes are still **client-declared**. `recordGameResult`
  validates strictly, dedupes and rate-limits, but it cannot prove the
  game happened (S7 needs server-side game logic). A win claimed with
  no game id cannot be rejected either: the UNO and Tile Match clients
  send no id today, so requiring one would break legit finishes —
  plumbing real ids through those games is the follow-up that would let
  the server reject "a win with no matching game".
- `recordActivity` counters only move by fixed amounts per call and are
  rate-limited now, but the calls are still not proof of play; the
  task-target checks on claims remain the backstop.
- Rate limits cover `recordGameResult`, `recordActivity`,
  `recordTileMatchTime` and `createGroupChat` only. Claims, shop, gifts
  and renames still rely on their per-day / idempotency / balance checks.
- Group creation is checked by `createGroupChat`, but until the staged
  rules change lands (pre-publish), a modified client can still write a
  group directly — and adding members to an existing group is still
  rules-only with no server check.
- App Check is **not** enforced on these callables yet (see "App Check"
  above): `ENFORCE_APP_CHECK` is `false` by default. Flip it only after
  App Check metrics look clean, or the economy breaks for legit players.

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
