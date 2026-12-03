'use strict';

/**
 * Kivoo economy Cloud Functions (2nd gen, Node.js 20).
 *
 * Why this exists (S1, 2026-12-03): the Firestore rules on main deny every
 * client write that touches `coins`, `gems`, `season`, `stats` or `daily`
 * on `users/{uid}`. Those fields may only change here, through the Admin
 * SDK (which bypasses rules), inside transactions. The client keeps the
 * same screens and buttons; it just calls these functions instead of
 * writing Firestore directly.
 *
 * The single source of truth for every amount lives in this file — never
 * in a caller parameter:
 *   - daily-task rewards come from DAILY_TASKS (mirrors kDailyTasks),
 *   - chest rewards from CHEST_COINS (mirrors chestThresholds/chestCoins),
 *   - gift prices from GIFTS (mirrors _gifts; max 500),
 *   - shop prices from SHOP_ITEMS (mirrors kShopItems),
 *   - the username-change ladder from USERNAME_CHANGE_PRICES
 *     (mirrors usernameChangePrices).
 * If a price changes here, the client catalogs must change with it — the
 * client still shows its own copy, but the server is what charges.
 *
 * What the server does NOT do (stated honestly): game outcomes are still
 * client-declared. `recordGameResult` now validates the shape strictly
 * (boolean `won`, sane `tileMatchSeconds`, clean game id), rejects
 * contradictory fields, dedupes by game id and rate-limits the caller —
 * but it cannot prove the game happened. That needs server-side game
 * logic (S7, still open): a hostile client can still claim wins it did
 * not earn, only slower and in bounded numbers. Same for
 * `recordActivity`: the counters only move by fixed amounts per call, and
 * claims are idempotent, but the calls themselves are only rate-limited,
 * not proof of play.
 *
 * App Check: the callables take `APP_CHECK_OPTIONS`, driven by the
 * `ENFORCE_APP_CHECK` flag below — OFF by default. Flip it to `true`
 * (one line) and redeploy only after App Check metrics look clean, or
 * legit players get locked out. See functions/README.md "App Check".
 *
 * Every callable requires a signed-in user (`request.auth`). Amounts are
 * validated before any balance check or write. Failures return
 * `{ok: false, reason}` instead of throwing, so the client can tell
 * "not enough coins" from "already claimed" from "call failed"; only
 * malformed calls throw HttpsError (invalid-argument / unauthenticated).
 *
 * Deploy (from the repo root, after `npm install` in functions/):
 *   firebase deploy --only functions
 * The trigger `mirrorPublicProfile` needs no client change: it mirrors
 * `users/{uid}` display fields + public stats into `public_profiles/{uid}`
 * on every write, which is what the leaderboard and friend lookups read.
 */

const {onCall, HttpsError} = require('firebase-functions/v2/https');
const {onDocumentWritten} = require('firebase-functions/v2/firestore');
const {setGlobalOptions} = require('firebase-functions/v2');
const admin = require('firebase-admin');

setGlobalOptions({region: 'us-central1', maxInstances: 10});
admin.initializeApp();

const db = admin.firestore();
const FieldValue = admin.firestore.FieldValue;

// ---------------------------------------------------------------------------
// App Check — OFF by default. One-line flip, staged for pre-publish.
// ---------------------------------------------------------------------------
// When false (the default), the callables below run exactly as before:
// any signed-in client may call them. When true, every callable requires
// a valid App Check token (`enforceAppCheck: true`) and calls without one
// are rejected before the handler runs. Flip this to `true` ONLY after
// App Check is enabled in the Firebase console AND the App Check metrics
// show clean attestation for the real apps (web + Android) — flipping it
// early locks legit players out of the economy, the leaderboard and group
// creation. After the flip, redeploy (`firebase deploy --only functions`).
// See functions/README.md "App Check".
const ENFORCE_APP_CHECK = false;
const APP_CHECK_OPTIONS = ENFORCE_APP_CHECK ? {enforceAppCheck: true} : {};

// ---------------------------------------------------------------------------
// Server-side catalogs (the only prices that count)
// ---------------------------------------------------------------------------

/** Daily tasks: id -> {coins, gems, counter, target}. Mirrors kDailyTasks. */
const DAILY_TASKS = {
  play_1: {coins: 30, gems: 0, counter: 'play', target: 1},
  play_3: {coins: 60, gems: 1, counter: 'play', target: 3},
  win_1: {coins: 50, gems: 1, counter: 'win', target: 1},
  react_3: {coins: 20, gems: 0, counter: 'react', target: 3},
  invite_1: {coins: 40, gems: 1, counter: 'invite', target: 1},
};

/** Chest bar thresholds and the coins each chest pays. Mirrors WePlayService. */
const CHEST_THRESHOLDS = [10, 40, 70, 100];
const CHEST_COINS = [20, 40, 70, 120];

/** Voice-room gifts: id -> price in coins. Mirrors _gifts (max 500). */
const GIFTS = {rose: 10, heart: 25, cake: 50, car: 100, plane: 200, castle: 500};
const MAX_GIFT_PRICE = 500;

/** Shop items: id -> {price, kind}. Mirrors kShopItems. */
const SHOP_ITEMS = {
  frame_bronze: {price: 100, kind: 'frame'},
  frame_silver: {price: 250, kind: 'frame'},
  frame_gold: {price: 500, kind: 'frame'},
  frame_neon: {price: 800, kind: 'frame'},
  frame_rose: {price: 650, kind: 'frame'},
  frame_obsidian: {price: 900, kind: 'frame'},
  chat_violet: {price: 150, kind: 'chat_color'},
  chat_green: {price: 150, kind: 'chat_color'},
  emote_fire: {price: 80, kind: 'emote'},
  emote_crown: {price: 120, kind: 'emote'},
};

const DAILY_LOGIN_COINS = 25;
const SEASON_LEVELS = 30;
const SEASON_XP_PER_LEVEL = 100;
const FREE_LEVEL_COINS = 50;

/** Activity points / season XP per recorded action. Mirrors WePlayService. */
const ACTIVITY = {
  play: {points: 10, xp: 40},
  win: {points: 25, xp: 70},
  react: {points: 2, xp: 0},
  invite: {points: 5, xp: 0},
};

const WIN_POINTS = 10;
const PLAY_POINTS = 1;

/** Username-change ladder (KIVOO_USERNAME_PRICE). Mirrors the client table. */
const USERNAME_CHANGE_PRICES = [6000, 9000, 12000, 16000];
const USERNAME_CHANGE_PRICE_STEP = 5000;

/** Words that may not appear inside a username. Mirrors the client list. */
const BANNED_USERNAME_WORDS = [
  'fuck', 'fuk', 'shit', 'bitch', 'bastard', 'asshole', 'dickhead',
  'pussy', 'cunt', 'whore', 'slut', 'nigga', 'nigger', 'faggot',
  'rape', 'porn', 'nazi', 'hitler', 'kys',
];
const RESERVED_BRAND_WORDS = ['kivoo', 'mega'];

/** Games recordGameResult accepts. `quiz` has no game id, so no dedupe. */
const GAMES = ['chess', 'ludo', 'racing', 'uno', 'tilematch', 'quiz'];

/** A "playing now" marker older than this is stale. Mirrors Presence. */
const PRESENCE_STALE_MINUTES = 20;

// ---------------------------------------------------------------------------
// Rate limits (S7/S8) — per user, per function, enforced inside the
// transaction that does the work (or a small transaction of its own for
// createGroupChat). State lives in `function_limits/{uid}`, a server-only
// collection: no client rule allows reading or writing it, only the Admin
// SDK touches it. Two windows per function: a rolling hour and a 1-minute
// burst cap. Legit play is far below both — a finished game takes longer
// than 12s, and `recordActivity` is only called for reacts and invites
// now (play/win go through recordGameResult) — so the caps only bite a
// client looping the call in a script. Over the cap the call returns
// `{ok: false, reason: 'rate-limited'}` and writes nothing.
// ---------------------------------------------------------------------------
const RATE_LIMITS = {
  recordGameResult: {perHour: 60, burstPerMinute: 5},
  recordActivity: {perHour: 60, burstPerMinute: 10},
  recordTileMatchTime: {perHour: 60, burstPerMinute: 5},
  createGroupChat: {perHour: 20, burstPerMinute: 3},
};
const RATE_LIMIT_HOUR_MS = 60 * 60 * 1000;
const RATE_LIMIT_MINUTE_MS = 60 * 1000;

/** S4: at most this many unread bell entries per user; older ones are
 * trimmed by the `trimUnreadNotifications` trigger (see below). The bell
 * UI only shows 60, so 100 unread is already more than a player can see
 * at once — the cap bounds the collection, it does not hide anything a
 * player would otherwise read. */
const MAX_UNREAD_NOTIFICATIONS = 100;
/** How many docs past the cap one trigger run looks at (bounds the read). */
const NOTIFICATION_TRIM_SCAN = 100;

/** Group chats: 2..20 members including the creator (mirrors the rules). */
const GROUP_MIN_MEMBERS = 2;
const GROUP_MAX_MEMBERS = 20;

// ---------------------------------------------------------------------------
// Pure helpers (exported for tests — see module.exports at the bottom)
// ---------------------------------------------------------------------------

function asInt(value) {
  return typeof value === 'number' && Number.isFinite(value)
    ? Math.trunc(value)
    : 0;
}

function asNonEmptyString(value) {
  return typeof value === 'string' ? value.trim() : '';
}

/** UTC calendar day, yyyy-mm-dd. The server day is UTC; see README. */
function todayKey(date = new Date()) {
  const d = date instanceof Date ? date : new Date(date);
  const month = String(d.getUTCMonth() + 1).padStart(2, '0');
  const day = String(d.getUTCDate()).padStart(2, '0');
  return `${d.getUTCFullYear()}-${month}-${day}`;
}

function emptyDaily(date) {
  return {
    date,
    play: 0,
    win: 0,
    react: 0,
    invite: 0,
    activity: 0,
    claimed_tasks: [],
    claimed_chests: [],
    login_claimed: false,
  };
}

/** The stored daily map for today, or a fresh one when the day rolled over. */
function dailyForToday(data, today = todayKey()) {
  const daily = data && typeof data.daily === 'object' && data.daily !== null
    ? {...data.daily}
    : {};
  if (daily.date !== today) return emptyDaily(today);
  return {
    ...emptyDaily(today),
    ...daily,
    claimed_tasks: Array.isArray(daily.claimed_tasks) ? [...daily.claimed_tasks] : [],
    claimed_chests: Array.isArray(daily.claimed_chests) ? [...daily.claimed_chests] : [],
  };
}

function chestCoinsFor(threshold) {
  const index = CHEST_THRESHOLDS.indexOf(threshold);
  if (index < 0 || index >= CHEST_COINS.length) return -1;
  return CHEST_COINS[index];
}

function giftPriceFor(giftId) {
  const price = GIFTS[giftId];
  if (typeof price !== 'number') return -1;
  if (price <= 0 || price > MAX_GIFT_PRICE) return -1;
  return price;
}

function seasonLevelRequirement(level) {
  return (level - 1) * SEASON_XP_PER_LEVEL;
}

function priceForUsernameChange(changeNumber) {
  if (changeNumber <= 1) return 0;
  const index = changeNumber - 2;
  if (index < USERNAME_CHANGE_PRICES.length) {
    return USERNAME_CHANGE_PRICES[index];
  }
  return USERNAME_CHANGE_PRICES[USERNAME_CHANGE_PRICES.length - 1] +
    USERNAME_CHANGE_PRICE_STEP * (index - USERNAME_CHANGE_PRICES.length + 1);
}

/** Mirrors FirebaseDatabaseService.normalizeUsername. */
function normalizeUsername(value) {
  return String(value || '').trim().replace(/[^A-Za-z0-9_]/g, '').toLowerCase();
}

function isValidUsername(value) {
  const normalized = normalizeUsername(value);
  return normalized.length >= 1 && normalized.length <= 30;
}

function containsBannedWord(normalized) {
  return BANNED_USERNAME_WORDS.some((w) => normalized.includes(w));
}

function containsReservedBrandWord(normalized) {
  const lowered = normalized.toLowerCase().replace(/[^a-z0-9]/g, '');
  return RESERVED_BRAND_WORDS.some((w) => lowered.includes(w));
}

function requireAuth(request) {
  if (!request.auth || !request.auth.uid) {
    throw new HttpsError('unauthenticated', 'Sign in first.');
  }
  return request.auth.uid;
}

/**
 * Applies one activity event to a daily map + season XP, in memory.
 * Mirrors WePlayService.recordInTransaction: a win also counts as a play,
 * the activity bar clamps at 100, XP only moves on play/win.
 * Returns {daily, seasonXp} — the caller writes them.
 */
function applyActivity(daily, kind) {
  const spec = ACTIVITY[kind];
  const counter = kind === 'win' ? 'win' : kind;
  const next = {...daily};
  next[counter] = asInt(next[counter]) + 1;
  if (kind === 'win') next.play = asInt(next.play) + 1;
  next.activity = Math.min(100, Math.max(0, asInt(next.activity) + spec.points));
  return {daily: next, seasonXp: spec.xp};
}

// ---------------------------------------------------------------------------
// Rate limiting (S7/S8) — pure check + transactional apply
// ---------------------------------------------------------------------------

/**
 * Pure rolling-window check. `prev` is the stored state for one function
 * ({hourStart, hourCount, minStart, minCount} in ms) or null/undefined.
 * Returns {allowed, state}: `state` is what to store next — the counters
 * advanced by one when allowed, unchanged when denied. Windows roll over
 * by time, never by a write, so hammering past the cap cannot extend the
 * window and a denied call never consumes quota.
 */
function checkRateLimit(prev, nowMs, limit) {
  const state = prev && typeof prev === 'object' ? prev : {};
  let hourStart = asInt(state.hourStart);
  let hourCount = asInt(state.hourCount);
  let minStart = asInt(state.minStart);
  let minCount = asInt(state.minCount);
  if (!hourStart || nowMs - hourStart >= RATE_LIMIT_HOUR_MS) {
    hourStart = nowMs;
    hourCount = 0;
  }
  if (!minStart || nowMs - minStart >= RATE_LIMIT_MINUTE_MS) {
    minStart = nowMs;
    minCount = 0;
  }
  if (hourCount >= limit.perHour || minCount >= limit.burstPerMinute) {
    return {allowed: false, state: {hourStart, hourCount, minStart, minCount}};
  }
  return {
    allowed: true,
    state: {hourStart, hourCount: hourCount + 1, minStart, minCount: minCount + 1},
  };
}

/**
 * Enforces one function's rate limit inside the caller's transaction.
 * Reads `function_limits/{uid}`, applies checkRateLimit, and stores the
 * advanced state when allowed. Returns true when the call may proceed.
 * Must be called inside a transaction (it uses tx.get / tx.set only).
 */
async function applyRateLimit(tx, uid, fnName, nowMs) {
  const ref = db.collection('function_limits').doc(uid);
  const snap = await tx.get(ref);
  const data = snap.data() || {};
  const check = checkRateLimit(data[fnName], nowMs, RATE_LIMITS[fnName]);
  if (!check.allowed) return false;
  tx.set(ref, {[fnName]: check.state}, {merge: true});
  return true;
}

// ---------------------------------------------------------------------------
// Game-result validation (S7) — pure
// ---------------------------------------------------------------------------

/** Control characters never belong in an id or a title. */
const CONTROL_CHARS = /[\u0000-\u001f\u007f]/;

/**
 * Validates a `recordGameResult` payload strictly. Returns null when the
 * payload is acceptable, else a short reason string:
 *   - 'unknown-game': game is not one of GAMES.
 *   - 'bad-won': `won` is not a boolean. (The old code coerced anything
 *     non-`true` to a loss, so `won: "yes"` silently recorded a loss.)
 *   - 'bad-game-id': gameId is not a string, is over 100 chars, or
 *     contains control characters.
 *   - 'bad-time': tileMatchSeconds is present but not an integer in 0..3600.
 *   - 'time-for-wrong-game': a positive tileMatchSeconds on a game that
 *     is not Tile Match — a contradictory field combination.
 *
 * What this deliberately does NOT require: a gameId for non-quiz games.
 * The UNO and Tile Match clients send no game id today (see
 * PlayerStats.recordCurrentGame), so requiring one would reject legit
 * finishes. The dedupe below only bites where an id exists; plumbing
 * real ids through UNO/Tile Match is the follow-up that would let the
 * server reject "a win with no matching game".
 */
function validateGameResultInput(data) {
  const input = data && typeof data === 'object' ? data : {};
  const game = asNonEmptyString(input.game);
  if (!GAMES.includes(game)) return 'unknown-game';
  if (typeof input.won !== 'boolean') return 'bad-won';
  const gameId = input.gameId;
  if (gameId !== undefined && gameId !== null && gameId !== '') {
    if (typeof gameId !== 'string') return 'bad-game-id';
    if (gameId.length > 100 || CONTROL_CHARS.test(gameId)) return 'bad-game-id';
  }
  const rawTime = input.tileMatchSeconds;
  if (rawTime !== undefined && rawTime !== null) {
    if (typeof rawTime !== 'number' || !Number.isInteger(rawTime) ||
        rawTime < 0 || rawTime > 3600) {
      return 'bad-time';
    }
    if (game !== 'tilematch' && rawTime > 0) return 'time-for-wrong-game';
  }
  return null;
}

// ---------------------------------------------------------------------------
// Group-chat validation (S5) — pure
// ---------------------------------------------------------------------------

/** Characters the group-title sanitizer strips (mirrors cleanText). */
const TITLE_STRIP_CHARS =
  /[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069\u200b-\u200d\ufeff\u061c\u00ad]/g;

/**
 * Sanitizes a group title the way the client does (cleanText, max 40):
 * strips control / bidi / zero-width characters, trims, caps at 40 chars.
 * Returns 'Group chat' for an empty result. Throws TypeError when the
 * input is not a string — the caller turns that into invalid-argument.
 */
function sanitizeGroupTitle(value) {
  if (typeof value !== 'string') throw new TypeError('Group title must be a string.');
  const cleaned = value.replace(TITLE_STRIP_CHARS, '').trim().slice(0, 40);
  return cleaned === '' ? 'Group chat' : cleaned;
}

/**
 * Validates the member list for `createGroupChat`. `raw` is the caller's
 * memberUids; `creatorUid` is the signed-in user. Returns
 * `{members: [...]}` — the deduped other members, creator excluded — or
 * `{reason}` when the shape is wrong:
 *   - 'bad-members': not an array, or an entry is not a non-empty string
 *     (or over 128 chars, or with control characters).
 *   - 'too-few-members': fewer than 1 other member (a group needs 2+).
 *   - 'too-many-members': more than 19 others (20 total, rules cap).
 * Friendship and existence are NOT checked here — they need Firestore
 * reads and run in the handler.
 */
function normalizeGroupMembers(raw, creatorUid) {
  if (!Array.isArray(raw)) return {reason: 'bad-members'};
  const seen = new Set();
  const members = [];
  for (const entry of raw) {
    if (typeof entry !== 'string') return {reason: 'bad-members'};
    const uid = entry.trim();
    if (uid === '' || uid.length > 128 || CONTROL_CHARS.test(uid)) {
      return {reason: 'bad-members'};
    }
    if (uid === creatorUid || seen.has(uid)) continue;
    seen.add(uid);
    members.push(uid);
  }
  if (members.length < GROUP_MIN_MEMBERS - 1) return {reason: 'too-few-members'};
  if (members.length > GROUP_MAX_MEMBERS - 1) return {reason: 'too-many-members'};
  return {members};
}

// ---------------------------------------------------------------------------
// Daily tasks, chests, login reward, season pass
// ---------------------------------------------------------------------------

/** Claim one daily task. Amounts come from DAILY_TASKS, never the caller. */
exports.claimTask = onCall(APP_CHECK_OPTIONS, async (request) => {
  const uid = requireAuth(request);
  const taskId = asNonEmptyString(request.data && request.data.taskId);
  const task = DAILY_TASKS[taskId];
  if (!task) throw new HttpsError('invalid-argument', 'Unknown task.');
  const ref = db.collection('users').doc(uid);
  return db.runTransaction(async (tx) => {
    const data = (await tx.get(ref)).data() || {};
    const daily = dailyForToday(data);
    if (daily.claimed_tasks.includes(taskId)) {
      return {ok: false, reason: 'already-claimed'};
    }
    if (asInt(daily[task.counter]) < task.target) {
      return {ok: false, reason: 'target-not-reached'};
    }
    tx.set(ref, {
      coins: FieldValue.increment(task.coins),
      ...(task.gems > 0 ? {gems: FieldValue.increment(task.gems)} : {}),
      daily: {
        ...daily,
        claimed_tasks: FieldValue.arrayUnion([taskId]),
      },
    }, {merge: true});
    return {ok: true, coins: task.coins, gems: task.gems};
  });
});

/** Claim one activity chest. The reward comes from CHEST_COINS. */
exports.claimChest = onCall(APP_CHECK_OPTIONS, async (request) => {
  const uid = requireAuth(request);
  const threshold = asInt(request.data && request.data.threshold);
  const coins = chestCoinsFor(threshold);
  if (coins < 0) throw new HttpsError('invalid-argument', 'Unknown chest.');
  const ref = db.collection('users').doc(uid);
  return db.runTransaction(async (tx) => {
    const data = (await tx.get(ref)).data() || {};
    const daily = dailyForToday(data);
    if (daily.claimed_chests.includes(threshold)) {
      return {ok: false, reason: 'already-claimed'};
    }
    if (asInt(daily.activity) < threshold) {
      return {ok: false, reason: 'target-not-reached'};
    }
    tx.set(ref, {
      coins: FieldValue.increment(coins),
      daily: {
        ...daily,
        claimed_chests: FieldValue.arrayUnion([threshold]),
      },
    }, {merge: true});
    return {ok: true, coins};
  });
});

/** The once-a-day login reward (+25 coins). */
exports.claimDailyLogin = onCall(APP_CHECK_OPTIONS, async (request) => {
  const uid = requireAuth(request);
  const ref = db.collection('users').doc(uid);
  return db.runTransaction(async (tx) => {
    const data = (await tx.get(ref)).data() || {};
    const daily = dailyForToday(data);
    if (daily.login_claimed === true) {
      return {ok: false, reason: 'already-claimed'};
    }
    tx.set(ref, {
      coins: FieldValue.increment(DAILY_LOGIN_COINS),
      daily: {...daily, login_claimed: true},
    }, {merge: true});
    return {ok: true, coins: DAILY_LOGIN_COINS};
  });
});

/** Claim one free season-pass level. XP is checked server-side. */
exports.claimSeasonLevel = onCall(APP_CHECK_OPTIONS, async (request) => {
  const uid = requireAuth(request);
  const level = asInt(request.data && request.data.level);
  if (level < 1 || level > SEASON_LEVELS) {
    throw new HttpsError('invalid-argument', 'Unknown season level.');
  }
  const requiredXp = seasonLevelRequirement(level);
  const ref = db.collection('users').doc(uid);
  return db.runTransaction(async (tx) => {
    const data = (await tx.get(ref)).data() || {};
    const season = data.season && typeof data.season === 'object' ? data.season : {};
    const xp = asInt(season.xp);
    if (xp < requiredXp) return {ok: false, reason: 'target-not-reached'};
    const claimed = Array.isArray(season.claimed_free) ? season.claimed_free : [];
    if (claimed.includes(level)) return {ok: false, reason: 'already-claimed'};
    tx.set(ref, {
      coins: FieldValue.increment(FREE_LEVEL_COINS),
      season: {
        ...season,
        claimed_free: FieldValue.arrayUnion([level]),
      },
    }, {merge: true});
    return {ok: true, coins: FREE_LEVEL_COINS};
  });
});

/** Count one activity event (play / win / react / invite). No coins here.
 * Rate-limited per user (S7/S8): 60/hour, 10/minute burst — far above
 * legit use (reacts and invites only; play/win go through
 * recordGameResult). Over the cap: {ok: false, reason: 'rate-limited'}. */
exports.recordActivity = onCall(APP_CHECK_OPTIONS, async (request) => {
  const uid = requireAuth(request);
  const kind = asNonEmptyString(request.data && request.data.kind);
  if (!ACTIVITY[kind]) throw new HttpsError('invalid-argument', 'Unknown activity.');
  const ref = db.collection('users').doc(uid);
  const nowMs = Date.now();
  const limited = await db.runTransaction(async (tx) => {
    if (!await applyRateLimit(tx, uid, 'recordActivity', nowMs)) {
      return true;
    }
    const data = (await tx.get(ref)).data() || {};
    const {daily, seasonXp} = applyActivity(dailyForToday(data), kind);
    tx.set(ref, {
      daily,
      ...(seasonXp > 0
        ? {season: {xp: FieldValue.increment(seasonXp)}}
        : {}),
    }, {merge: true});
    return false;
  });
  if (limited) return {ok: false, reason: 'rate-limited'};
  return {ok: true};
});

// ---------------------------------------------------------------------------
// Game results + leaderboard stats
// ---------------------------------------------------------------------------

/**
 * Record one finished game for the caller: stats (games / wins / points /
 * fastest Tile Match time), the daily counters and the season XP, in one
 * transaction, deduped by game id where the game has one (chess / ludo /
 * racing / uno / tilematch). `quiz` has no game id, so it is never deduped —
 * same as the old client path.
 *
 * S7 hardening (2026-12-03): the payload is validated strictly BEFORE any
 * read or write — `won` must be a boolean, `tileMatchSeconds` (when
 * present) an integer in 0..3600 and only for Tile Match, `gameId` a
 * clean string of at most 100 chars. A bad payload throws
 * invalid-argument and writes nothing. Each caller is rate-limited
 * (60/hour, 5/minute burst); over the cap the call returns
 * `{ok: false, reason: 'rate-limited'}`. A replayed game id returns
 * `{ok: true, recorded: false, reason: 'duplicate'}` and counts once.
 *
 * What this still cannot do (stated honestly): prove the game happened.
 * The outcome is client-declared — a hostile client can claim wins it
 * did not earn, only slower and in bounded numbers now. Real proof needs
 * server-side game logic (a server-authoritative engine or room-state
 * check against Mega_Server), which is out of scope for this round.
 */
exports.recordGameResult = onCall(APP_CHECK_OPTIONS, async (request) => {
  const uid = requireAuth(request);
  const data = request.data || {};
  const invalid = validateGameResultInput(data);
  if (invalid) {
    throw new HttpsError('invalid-argument', `Bad game result: ${invalid}.`);
  }
  const game = asNonEmptyString(data.game);
  const gameId = asNonEmptyString(data.gameId).slice(0, 100);
  const won = data.won === true;
  const tileMatchSeconds = asInt(data.tileMatchSeconds);
  const hasTime = game === 'tilematch' && tileMatchSeconds > 0 && tileMatchSeconds <= 3600;
  const ref = db.collection('users').doc(uid);
  const recentField = `recent_${game}_results`;
  const nowMs = Date.now();
  return db.runTransaction(async (tx) => {
    if (!await applyRateLimit(tx, uid, 'recordGameResult', nowMs)) {
      return {ok: false, reason: 'rate-limited'};
    }
    const snap = await tx.get(ref);
    const doc = snap.data() || {};
    if (gameId) {
      const ids = Array.isArray(doc[recentField]) ? [...doc[recentField]] : [];
      if (ids.includes(gameId)) {
        return {ok: true, recorded: false, reason: 'duplicate'};
      }
      ids.push(gameId);
      if (ids.length > 30) ids.splice(0, ids.length - 30);
      doc[recentField] = ids;
    }
    const stats = doc.stats && typeof doc.stats === 'object' ? doc.stats : {};
    const best = asInt(stats.tile_match_best);
    const nextStats = {
      games: FieldValue.increment(1),
      points: FieldValue.increment(won ? WIN_POINTS : PLAY_POINTS),
      ...(won ? {wins: FieldValue.increment(1)} : {}),
      ...(hasTime && (best <= 0 || tileMatchSeconds < best)
        ? {tile_match_best: tileMatchSeconds}
        : {}),
      updated_at: FieldValue.serverTimestamp(),
    };
    const {daily, seasonXp} = applyActivity(
      dailyForToday(doc),
      won ? 'win' : 'play',
    );
    tx.set(ref, {
      ...(gameId ? {[recentField]: doc[recentField]} : {}),
      stats: nextStats,
      daily,
      ...(seasonXp > 0 ? {season: {xp: FieldValue.increment(seasonXp)}} : {}),
    }, {merge: true});
    return {ok: true, recorded: true};
  });
});

/** Save a faster cleared Tile Match round (best time only, never slower).
 * Rate-limited per user (S7/S8): 60/hour, 5/minute burst. Over the cap:
 * `{ok: false, reason: 'rate-limited'}`. */
exports.recordTileMatchTime = onCall(APP_CHECK_OPTIONS, async (request) => {
  const uid = requireAuth(request);
  const seconds = asInt(request.data && request.data.seconds);
  if (seconds <= 0 || seconds > 3600) {
    throw new HttpsError('invalid-argument', 'Bad time.');
  }
  const ref = db.collection('users').doc(uid);
  const nowMs = Date.now();
  return db.runTransaction(async (tx) => {
    if (!await applyRateLimit(tx, uid, 'recordTileMatchTime', nowMs)) {
      return {ok: false, reason: 'rate-limited'};
    }
    const data = (await tx.get(ref)).data() || {};
    const stats = data.stats && typeof data.stats === 'object' ? data.stats : {};
    const best = asInt(stats.tile_match_best);
    if (best > 0 && best <= seconds) {
      return {ok: true, recorded: false, reason: 'not-faster'};
    }
    tx.set(ref, {
      stats: {
        tile_match_best: seconds,
        updated_at: FieldValue.serverTimestamp(),
      },
    }, {merge: true});
    return {ok: true, recorded: true};
  });
});

// ---------------------------------------------------------------------------
// Shop + gifts
// ---------------------------------------------------------------------------

/** Buy one shop item. Price comes from SHOP_ITEMS, never the caller. */
exports.buyShopItem = onCall(APP_CHECK_OPTIONS, async (request) => {
  const uid = requireAuth(request);
  const itemId = asNonEmptyString(request.data && request.data.itemId);
  const item = SHOP_ITEMS[itemId];
  if (!item) throw new HttpsError('invalid-argument', 'Unknown shop item.');
  const ref = db.collection('users').doc(uid);
  return db.runTransaction(async (tx) => {
    const data = (await tx.get(ref)).data() || {};
    const coins = asInt(data.coins);
    const shop = data.shop && typeof data.shop === 'object' ? data.shop : {};
    const owned = Array.isArray(shop.owned) ? shop.owned.map(String) : [];
    if (owned.includes(itemId)) return {ok: false, reason: 'already-owned'};
    if (coins < item.price) {
      return {ok: false, reason: 'insufficient', price: item.price, balance: coins};
    }
    tx.set(ref, {
      coins: FieldValue.increment(-item.price),
      shop: {
        owned: FieldValue.arrayUnion([itemId]),
        ...(item.kind === 'frame' ? {frame: itemId} : {}),
      },
    }, {merge: true});
    tx.set(db.collection('economy_ledger').doc(), {
      type: 'shop_purchase',
      uid,
      itemId,
      price: item.price,
      created_at: FieldValue.serverTimestamp(),
    });
    return {ok: true, price: item.price};
  });
});

/**
 * Send a voice-room gift. The price comes from GIFTS (1..500) and the
 * sender's balance is re-read inside the transaction, so a double tap or a
 * second device cannot spend the same coins twice. The receiver gets no
 * coins — a gift is a chat display, exactly like the old client flow —
 * so only the sender is debited. `toUid` may be empty for a guest
 * recipient (guests have no Firebase uid); a non-empty `toUid` must be a
 * real player, so coins are never burned on a typo.
 */
exports.sendGift = onCall(APP_CHECK_OPTIONS, async (request) => {
  const uid = requireAuth(request);
  const data = request.data || {};
  const giftId = asNonEmptyString(data.giftId);
  const toUid = asNonEmptyString(data.toUid);
  const price = giftPriceFor(giftId);
  if (price < 0) throw new HttpsError('invalid-argument', 'Unknown gift.');
  if (toUid === uid) {
    throw new HttpsError('invalid-argument', 'Bad gift recipient.');
  }
  if (toUid) {
    const recipient = await db.collection('users').doc(toUid).get();
    if (!recipient.exists) {
      throw new HttpsError('invalid-argument', 'Unknown recipient.');
    }
  }
  const ref = db.collection('users').doc(uid);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const coins = asInt((snap.data() || {}).coins);
    if (coins < price) {
      return {ok: false, reason: 'insufficient', price, balance: coins};
    }
    tx.set(ref, {
      coins: FieldValue.increment(-price),
    }, {merge: true});
    tx.set(db.collection('economy_ledger').doc(), {
      type: 'gift',
      from_uid: uid,
      to_uid: toUid,
      giftId,
      price,
      created_at: FieldValue.serverTimestamp(),
    });
    return {ok: true, price};
  });
});

// ---------------------------------------------------------------------------
// Username rename (paid ladder)
// ---------------------------------------------------------------------------

/**
 * Rename the caller, charging the ladder price in the same transaction.
 * Mirrors FirebaseDatabaseService.changeUsernameWithCoins: same name = no
 * charge, reservation held by someone else = already-exists, banned /
 * brand word = invalid-argument. The public profile is mirrored in the
 * same transaction, so the new name is visible immediately.
 */
exports.renameUser = onCall(APP_CHECK_OPTIONS, async (request) => {
  const uid = requireAuth(request);
  const rawName = asNonEmptyString(request.data && request.data.newName);
  const normalized = normalizeUsername(rawName);
  if (!isValidUsername(rawName)) {
    throw new HttpsError('invalid-argument', 'Bad username.');
  }
  if (containsBannedWord(normalized)) {
    throw new HttpsError('invalid-argument', 'This name is not allowed.');
  }
  if (containsReservedBrandWord(normalized)) {
    throw new HttpsError('already-exists', 'Username is already taken.');
  }
  const userRef = db.collection('users').doc(uid);
  const reservationRef = db.collection('usernames').doc(normalized);
  return db.runTransaction(async (tx) => {
    const userSnap = await tx.get(userRef);
    const reservationSnap = await tx.get(reservationRef);
    const data = userSnap.data() || {};
    const balance = asInt(data.coins);
    const changes = asInt(data.username_changes);
    const currentName = String(data.username || '');
    if (normalizeUsername(currentName) === normalized) {
      return {ok: true, renamed: false, price: 0, username: normalized};
    }
    if (reservationSnap.exists) {
      const reservedBy = String(
        (reservationSnap.data() || {}).uid || '',
      ).trim();
      if (reservedBy !== uid) {
        throw new HttpsError('already-exists', 'Username is already taken.');
      }
    }
    const price = priceForUsernameChange(changes + 1);
    if (balance < price) {
      return {ok: false, reason: 'insufficient', price, balance};
    }
    tx.set(userRef, {
      uid,
      username: normalized,
      ...(price > 0 ? {coins: balance - price} : {}),
      username_changes: changes + 1,
      updated_at: FieldValue.serverTimestamp(),
    }, {merge: true});
    tx.set(reservationRef, {
      uid,
      username: normalized,
      reserved_at: FieldValue.serverTimestamp(),
    }, {merge: true});
    tx.set(db.collection('public_profiles').doc(uid), {
      username: normalized,
      updated_at: FieldValue.serverTimestamp(),
    }, {merge: true});
    return {ok: true, renamed: true, price, username: normalized};
  });
});

// ---------------------------------------------------------------------------
// Friends playing now (friendship-gated presence)
// ---------------------------------------------------------------------------

/**
 * Friends of the caller who are in a room right now. `playing` lives only
 * on the private `users/{uid}` doc (S2), so the client cannot read it for
 * other players — this function reads it with the Admin SDK, but only for
 * uids in the caller's own `friends` list, and only returns the room
 * marker (game / room code / name / time). Stale markers (>20 min) are
 * dropped, newest first. No params: the friend list comes from the caller.
 */
exports.getFriendsPlaying = onCall(APP_CHECK_OPTIONS, async (request) => {
  const uid = requireAuth(request);
  const friendsSnap = await db
    .collection('users').doc(uid).collection('friends')
    .limit(100).get();
  const friendUids = friendsSnap.docs.map((d) => d.id).filter(Boolean).slice(0, 30);
  if (friendUids.length === 0) return {friends: []};
  const now = Date.now();
  const rows = [];
  for (const friendUid of friendUids) {
    const snap = await db.collection('users').doc(friendUid).get();
    const data = snap.data() || {};
    const playing = data.playing;
    if (!playing || typeof playing !== 'object') continue;
    const code = String(playing.room_code || '');
    if (!code) continue;
    const at = playing.at && typeof playing.at.toDate === 'function'
      ? playing.at.toDate()
      : null;
    if (at && now - at.getTime() > PRESENCE_STALE_MINUTES * 60 * 1000) continue;
    const marked = String(playing.name || '').trim();
    const name = marked ||
      String(data.username || data.player_id || '').trim() || 'Player';
    rows.push({
      uid: friendUid,
      name,
      game: String(playing.game || ''),
      room_code: code,
      at: at ? at.toISOString() : null,
    });
  }
  rows.sort((a, b) => String(b.at || '').localeCompare(String(a.at || '')));
  return {friends: rows};
});

// ---------------------------------------------------------------------------
// Group chats (S5) — per-member friendship check, server-side
// ---------------------------------------------------------------------------

/**
 * Create a group chat with the caller as owner. The S5 gap was that the
 * rules cannot check "every member is a friend of the creator" — rules
 * have no loop over a list — so `validChatCreate` only checks the shape
 * (2..20 members, no dupes) and any client could add strangers to a
 * group. This function closes that half: every member must be an
 * existing user AND an accepted friend of the creator, checked with the
 * Admin SDK against `users/{creator}/friends/{member}`. Display names
 * are resolved server-side from `public_profiles` (fallback: the private
 * doc's username, then 'Player') — the caller's supplied names are
 * ignored, so a forged name never lands in the chat.
 *
 * The direct client write in ChatService.createGroup now calls this
 * instead. The rules half — denying client-created groups outright, so
 * the function is the only way in — is a staged pre-publish rules change
 * (see hidden_files/polish-func-rules-staged.md); until it lands, a
 * modified client can still write a group directly, and this function is
 * the check the real client uses.
 *
 * Returns {ok: true, chatId} or {ok: false, reason}:
 *   - 'not-friends': one member is not an accepted friend of the caller.
 *   - 'unknown-member': one member uid has no users doc.
 *   - 'too-few-members' / 'too-many-members' / 'bad-members': shape.
 *   - 'rate-limited': over the per-user cap (20/hour, 3/minute burst).
 * Malformed calls (title not a string) throw invalid-argument.
 */
exports.createGroupChat = onCall(APP_CHECK_OPTIONS, async (request) => {
  const uid = requireAuth(request);
  const data = request.data || {};
  let title;
  try {
    title = sanitizeGroupTitle(data.title);
  } catch (_) {
    throw new HttpsError('invalid-argument', 'Bad group title.');
  }
  const normalized = normalizeGroupMembers(data.memberUids, uid);
  if (normalized.reason) {
    return {ok: false, reason: normalized.reason};
  }
  const others = normalized.members;
  const nowMs = Date.now();
  const allowed = await db.runTransaction(async (tx) => {
    return applyRateLimit(tx, uid, 'createGroupChat', nowMs);
  });
  if (!allowed) return {ok: false, reason: 'rate-limited'};
  // Existence + friendship, one member at a time. Reads are cheap here
  // (at most 19 members) and fail closed: any unreadable member refuses
  // the whole group instead of creating it with a stranger inside.
  for (const other of others) {
    const userSnap = await db.collection('users').doc(other).get();
    if (!userSnap.exists) {
      return {ok: false, reason: 'unknown-member', uid: other};
    }
    const friendSnap = await db
      .collection('users').doc(uid).collection('friends').doc(other).get();
    if (!friendSnap.exists) {
      return {ok: false, reason: 'not-friends', uid: other};
    }
  }
  // Resolve display names server-side; never trust caller-supplied names.
  const names = {};
  const allMembers = [uid, ...others];
  for (const member of allMembers) {
    let display = '';
    const pubSnap = await db.collection('public_profiles').doc(member).get();
    if (pubSnap.exists) display = String((pubSnap.data() || {}).username || '').trim();
    if (!display) {
      const userSnap = await db.collection('users').doc(member).get();
      if (userSnap.exists) display = String((userSnap.data() || {}).username || '').trim();
    }
    names[member] = display === '' ? 'Player' : display;
  }
  const ref = db.collection('chats').doc();
  await ref.set({
    members: allMembers,
    names,
    is_group: true,
    title,
    owner: uid,
    last_message: '',
    last_sender: '',
    created_at: FieldValue.serverTimestamp(),
    updated_at: FieldValue.serverTimestamp(),
  });
  return {ok: true, chatId: ref.id};
});

// ---------------------------------------------------------------------------
// public_profiles mirror (server-written public stats)
// ---------------------------------------------------------------------------

/**
 * On every write to `users/{uid}`, mirror the public half into
 * `public_profiles/{uid}`: username / player_id / photo and the public
 * stats (games / wins / points / fastest Tile Match time). The client may
 * never write `stats` there (rules), so the leaderboard reads it from
 * here. On user-doc delete, the public profile goes away too.
 */
exports.mirrorPublicProfile = onDocumentWritten('users/{uid}', async (event) => {
  const uid = event.params.uid;
  const after = event.data && event.data.after;
  const pub = db.collection('public_profiles').doc(uid);
  if (!after || !after.exists) {
    await pub.delete();
    return;
  }
  const data = after.data() || {};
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
  await pub.set(patch, {merge: true});
});

// ---------------------------------------------------------------------------
// Unread-notifications cap (S4) — server-side trim
// ---------------------------------------------------------------------------

/**
 * Bounds the unread bell per user at MAX_UNREAD_NOTIFICATIONS (100).
 * The rules cannot express "at most N unread docs" — that is why the S4
 * cap was left open — so this trigger trims on every new bell entry:
 * when a create pushes a user past 100 unread, the oldest unread entries
 * beyond the cap are deleted (newest 100 kept).
 *
 * Only creates act (before.exists must be false): reads, mark-all-read
 * updates and deletes never trigger a trim, and the deletes this function
 * issues fire it again with after.exists false, so there is no loop.
 * The query is deliberately `where('read', '==', false)` with NO orderBy:
 * an orderBy on created_at would need a composite index that is not
 * deployed (and deploying one this round would also deploy the new
 * firestore.rules — frozen economy — so no index change ships now). The
 * single-field index on `read` exists automatically; the oldest-first
 * sort runs in memory over at most MAX + SCAN docs, and the scan cap
 * bounds the read. A burst far past the cap converges over the next few
 * creates, one trim per create.
 */
exports.trimUnreadNotifications = onDocumentWritten(
  'users/{uid}/notifications/{notificationId}',
  async (event) => {
    const before = event.data && event.data.before;
    const after = event.data && event.data.after;
    if ((before && before.exists) || !after || !after.exists) return;
    const uid = event.params.uid;
    const snap = await db
      .collection('users').doc(uid).collection('notifications')
      .where('read', '==', false)
      .limit(MAX_UNREAD_NOTIFICATIONS + NOTIFICATION_TRIM_SCAN)
      .get();
    const excess = snap.size - MAX_UNREAD_NOTIFICATIONS;
    if (excess <= 0) return;
    const byTime = (doc) => {
      const data = doc.data() || {};
      const at = data.created_at;
      if (at && typeof at.toDate === 'function') return at.toDate().getTime();
      if (at && typeof at.seconds === 'number') return at.seconds * 1000;
      return 0;
    };
    const oldest = snap.docs
      .map((doc) => ({ref: doc.ref, at: byTime(doc)}))
      .sort((a, b) => a.at - b.at)
      .slice(0, excess);
    const batch = db.batch();
    for (const entry of oldest) batch.delete(entry.ref);
    await batch.commit();
  },
);

// ---------------------------------------------------------------------------
// Test exports (pure helpers only — no Firestore access)
// ---------------------------------------------------------------------------

module.exports.__test = {
  DAILY_TASKS,
  CHEST_THRESHOLDS,
  CHEST_COINS,
  GIFTS,
  MAX_GIFT_PRICE,
  SHOP_ITEMS,
  ACTIVITY,
  GAMES,
  ENFORCE_APP_CHECK,
  RATE_LIMITS,
  MAX_UNREAD_NOTIFICATIONS,
  GROUP_MIN_MEMBERS,
  GROUP_MAX_MEMBERS,
  asInt,
  todayKey,
  emptyDaily,
  dailyForToday,
  chestCoinsFor,
  giftPriceFor,
  seasonLevelRequirement,
  priceForUsernameChange,
  normalizeUsername,
  isValidUsername,
  containsBannedWord,
  containsReservedBrandWord,
  applyActivity,
  checkRateLimit,
  validateGameResultInput,
  sanitizeGroupTitle,
  normalizeGroupMembers,
};
