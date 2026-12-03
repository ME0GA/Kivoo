# Firebase security checklist (Kivoo)

These steps are done in the Firebase / Google Cloud consoles, not from code — except §1, which is the rules file in this repo.

## 1. Firestore rules — the model (security-fix round 2026-12-03)

`firestore.rules` in this repo is the live model. It deploys automatically from `main` via `.github/workflows/deploy-rules.yml` whenever `firestore.rules` or `firestore.indexes.json` changes (and on manual dispatch of that workflow). Do not paste rules by hand any more — the repo is the source of truth; a console edit will be overwritten by the next rules deploy. Before trusting a deploy, try the rules in the Rules Playground (login, register, send/accept a friend request, start a UNO game). The rules were written from reading the app code; they were not run against the app.

### 1a. Users: private doc + public profile (S1, S2)

- `users/{uid}` is readable **only by its owner**. It holds the email, the FCM tokens and the live `playing` room code — no other player may read any of it.
- `public_profiles/{uid}` is the public half, readable by any signed-in user: `username`, `player_id`, `photo`. `stats` is deliberately **not** writable by the client there — public stats may only be written by the server (Admin SDK bypasses rules), otherwise S1 would just move to the new collection.
- Owner writes to `users/{uid}` are allowlisted to safe profile fields only (username, player_id, email, photo, birthday, country, blocked_uids, fcm_tokens, playing, shop frame selection, timestamps, deletion flags), each with type/shape checks. **Any write touching `coins`, `gems`, `season`, `stats` or `daily` is denied** — that is the S1 fix, and it is intentionally breaking (see §5).

### 1b. UNO rooms (S3 — fixed server-side, 2026-12-03 polish round)

- UNO state is authoritative on Mega_Server (`unoOnline.js`): the server
  deals, validates every play and draw, decides the winner and ends the
  game on leave. The client (`lib/uno_game_screen.dart` via
  `lib/uno_online.dart`) renders the per-viewer socket state and sends
  intents only. It creates, reads and writes **no** `uno_rooms` document.
- The staged rules for the pre-publish deploy (`firestore.rules` change,
  staged separately — NOT live yet) close `uno_rooms` and
  `uno_rooms/{code}/players` to all client access (`allow read, write:
  if false`). The server reads nothing from Firestore for UNO — its state
  is in memory, finished/abandoned rooms drop out after 48h — and the
  Firestore sweep (`unoRoomSweep.js`, Admin SDK, bypasses rules) only
  deletes pre-migration Firestore rooms left behind.
- Until those staged rules deploy, the old mitigation rules below are
  still live: a room doc and its player docs are readable only by the host
  and the players in `playerOrder`, and a player may update only their own
  hand (plus the turn player's penalty write). Old clients still play
  Firestore UNO against them; new clients ignore Firestore entirely, so a
  mixed-version room plays two different games — ship the client, the
  server and the rules together.

### 1c. Bell notifications (S4)

- A notification may only be created by its authenticated sender (`from_uid` == the caller), of a closed kind (`friend_request`, `friend_accept`, `invite`, `message`), with title ≤ 120 chars, body ≤ 300 chars, `room_code` empty or 4–8 digits, and a server timestamp. The owner may only flip `read` afterwards.
- **Residual:** no per-user unread cap is expressible in rules (rules cannot count documents). Capping unread entries — or, better, writing notifications only from a Cloud Function after verifying the event — is still open.

### 1d. Chats, DMs and invites (S5, S11)

- Creating a DM requires an accepted friendship with the other member (they must be in the creator's `users/{uid}/friends` list) and the id must be the canonical `dm_<sorted uids>` id. Creating a game invite requires the same friendship.
- Group creation requires the creator to be the owner, members 2–20, no duplicates.
- Any member may remove **themselves** from a chat (leave); adding members is for existing members only; deleting a chat stays denied.
- **Residual:** "every group member is a friend of the creator" cannot be checked in rules (no iteration over a list), and neither can the friendship of members added later. A member can still add a stranger to a group. That check needs a Cloud Function.

### 1e. Error logs (S8)

- `guest_errors` no longer accepts unauthenticated writes: it needs a signed-in user, like `app_errors`, with the same locked shape (type ≤ 200, stack ≤ 4000, version ≤ 50, timestamp within the last 5 minutes). Guest errors thrown while signed out are lost; the app swallows that failure.
- True bot-proofing needs App Check **enforced** in the console (§3) — rules cannot attest an App Check token by themselves.

## 2. Restrict the API key
Google Cloud Console > APIs & Services > Credentials > the Android/iOS/Web API keys used by Firebase:
- Android key: restrict to "Android apps" with the package name and SHA-1 of your signing keys.
- iOS key: restrict to the iOS bundle id.
- Web key: restrict to HTTP referrers (your domains).
- Under "API restrictions", allow only the Firebase APIs you use (Identity Toolkit, Firestore, Token Service, Firebase Installations).

## 3. App Check
Firebase Console > App Check: register the Android app (Play Integrity) and iOS app (App Attest / DeviceCheck), start in "monitor" mode, then enforce for Firestore and Authentication once the metrics look clean. The app also needs the `firebase_app_check` package and `FirebaseAppCheck.instance.activate(...)` in `main.dart` (not added here because it cannot be verified without a build).

## 4. Voice (TURN)
Voice works with STUN only on most networks but fails on some mobile networks. To enable a TURN server, run the app with:

    flutter run --dart-define=TURN_URLS=turn:your.server:3478 --dart-define=TURN_USERNAME=user --dart-define=TURN_CREDENTIAL=pass

(same flags for `flutter build`). Without them nothing changes.

## 5. What the new rules break on purpose — client/server follow-ups

Deploying these rules without the follow-ups below breaks real flows. That is the price of closing S1/S2; do not "fix" it by loosening the rules.

1. **Rewards, shop and stats must move to the server (S1).** The client flows that wrote `coins`/`gems`/`season`/`stats`/`daily` — daily tasks, chests, daily login, season-level claims, game-result stats, voice-room gifts, shop purchases — now fail closed (the app catches the failure, so the game keeps running, but no coins are granted and no purchase completes). A Cloud Function (or Mega_Server) must grant rewards after verifying the game result, and own the shop transaction. Until then, coins/gems/XP are frozen at their current values.

   **Done in this tree (2026-12-03, economy round — NOT deployed yet):** `functions/` holds the 2nd-gen Cloud Functions (`claimTask`, `claimChest`, `claimDailyLogin`, `claimSeasonLevel`, `recordActivity`, `recordGameResult`, `recordTileMatchTime`, `buyShopItem`, `sendGift`, `renameUser`, `getFriendsPlaying`, `mirrorPublicProfile` trigger) and the client calls them via `lib/economy_service.dart` instead of writing Firestore. Deploy with `firebase deploy --only functions` (see `functions/README.md`), then run the one-off `backfill-public-profiles.js` once. Until the functions are deployed, the economy calls fail closed (no coins granted, no purchase completes) — the app keeps working, the economy stays frozen.
2. **The client must migrate to `public_profiles` (S2).** Friend lookup by `player_id`, `getUsernameForUid` / `getPhotoForUid`, the friends-playing-now list, and the `topPlayers` leaderboard all read `users/{uid}` today and will get permission-denied for other players. The migration: write `username`/`player_id`/`photo` into `public_profiles/{uid}` whenever the profile changes, read public data from there, and move the leaderboard to server-written public stats. Presence (`playing`) also needs a friend-visible home — it can no longer be read from the private doc.

   **Done in this tree (2026-12-03, economy round — live only after the functions deploy + backfill):** the leaderboard (`topFastest`/`topPlayers`), `ProfilePhoto.loadFor`, the add-friend lookup, `findUidByPlayerId` / `findUidByUsername`, and `getUsernameForUid` / `getPlayerIdForUid` / `getPhotoForUid` all read `public_profiles`; profile writes mirror the display fields there immediately (`saveUserProfile`, `updatePlayerId`, `savePhoto`, `ensureProfileDocument`); the `mirrorPublicProfile` trigger keeps it in sync server-side. Presence goes through the friendship-gated `getFriendsPlaying` function instead of a public mirror, so the live room code stays visible to friends only. Players whose public profile does not exist yet (created before the trigger + backfill) are invisible to friend lookup and the leaderboard until the backfill runs.
3. **Bell entries for long messages (S4).** A chat message longer than 300 chars still sends, but its bell entry is dropped. If that matters, truncate the bell body client-side instead of sending the full text.
4. **UNO cleanup (S3).** Server-side since the 2026-12-03 polish round: in-memory rooms expire after 48h, and `unoRoomSweep.js` deletes pre-migration Firestore rooms. The client-side sweep (`UnoRoomCleanup`) is deleted. What still needs the staged rules deploy (see §1b): closing `uno_rooms` to clients.
5. **Unread cap + group friend check (S4, S5).** Both need a Cloud Function; see §1c/§1d.
