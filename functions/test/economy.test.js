'use strict';

/**
 * Pure-logic tests for the economy functions. No credentials, no emulator:
 * they exercise the catalogs and helpers exported as `__test` from
 * index.js — the same tables the callables use, so a catalog drift between
 * client and server shows up here first (compare with kDailyTasks,
 * chestThresholds/chestCoins, _gifts, kShopItems, usernameChangePrices).
 */
const test = require('node:test');
const assert = require('node:assert/strict');

const {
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
} = require('../index.js').__test;

test('daily task catalog mirrors the client (kDailyTasks)', () => {
  assert.deepEqual(Object.keys(DAILY_TASKS).sort(), [
    'invite_1', 'play_1', 'play_3', 'react_3', 'win_1',
  ]);
  assert.equal(DAILY_TASKS.play_1.coins, 30);
  assert.equal(DAILY_TASKS.play_3.coins, 60);
  assert.equal(DAILY_TASKS.play_3.gems, 1);
  assert.equal(DAILY_TASKS.win_1.coins, 50);
  assert.equal(DAILY_TASKS.win_1.gems, 1);
  assert.equal(DAILY_TASKS.react_3.coins, 20);
  assert.equal(DAILY_TASKS.invite_1.coins, 40);
  assert.equal(DAILY_TASKS.invite_1.gems, 1);
  for (const task of Object.values(DAILY_TASKS)) {
    assert.ok(task.coins >= 0 && task.gems >= 0, 'no negative rewards');
    assert.ok(task.target >= 1, 'target must be reachable');
  }
});

test('chest catalog mirrors the client thresholds and coins', () => {
  assert.deepEqual(CHEST_THRESHOLDS, [10, 40, 70, 100]);
  assert.deepEqual(CHEST_COINS, [20, 40, 70, 120]);
  assert.equal(chestCoinsFor(10), 20);
  assert.equal(chestCoinsFor(40), 40);
  assert.equal(chestCoinsFor(70), 70);
  assert.equal(chestCoinsFor(100), 120);
  assert.equal(chestCoinsFor(999), -1, 'unknown threshold pays nothing');
  assert.equal(chestCoinsFor(0), -1);
});

test('gift catalog mirrors _gifts and caps at 500', () => {
  assert.deepEqual(GIFTS, {
    rose: 10, heart: 25, cake: 50, car: 100, plane: 200, castle: 500,
  });
  assert.equal(MAX_GIFT_PRICE, 500);
  assert.equal(giftPriceFor('castle'), 500);
  assert.equal(giftPriceFor('rose'), 10);
  assert.equal(giftPriceFor('nope'), -1, 'unknown gift pays nothing');
  for (const price of Object.values(GIFTS)) {
    assert.ok(price >= 1 && price <= MAX_GIFT_PRICE, 'price in 1..500');
  }
});

test('shop catalog mirrors kShopItems', () => {
  assert.deepEqual(Object.keys(SHOP_ITEMS).sort(), [
    'chat_green', 'chat_violet', 'emote_crown', 'emote_fire',
    'frame_bronze', 'frame_gold', 'frame_neon', 'frame_obsidian',
    'frame_rose', 'frame_silver',
  ]);
  assert.equal(SHOP_ITEMS.frame_bronze.price, 100);
  assert.equal(SHOP_ITEMS.frame_silver.price, 250);
  assert.equal(SHOP_ITEMS.frame_gold.price, 500);
  assert.equal(SHOP_ITEMS.frame_neon.price, 800);
  assert.equal(SHOP_ITEMS.frame_rose.price, 650);
  assert.equal(SHOP_ITEMS.frame_obsidian.price, 900);
  assert.equal(SHOP_ITEMS.chat_violet.price, 150);
  assert.equal(SHOP_ITEMS.chat_green.price, 150);
  assert.equal(SHOP_ITEMS.emote_fire.price, 80);
  assert.equal(SHOP_ITEMS.emote_crown.price, 120);
  for (const item of Object.values(SHOP_ITEMS)) {
    assert.ok(item.price > 0, 'shop prices are positive');
  }
});

test('season level requirement is (level-1)*100', () => {
  assert.equal(seasonLevelRequirement(1), 0);
  assert.equal(seasonLevelRequirement(2), 100);
  assert.equal(seasonLevelRequirement(30), 2900);
});

test('username price ladder mirrors the client table', () => {
  assert.equal(priceForUsernameChange(1), 0, 'first change is free');
  assert.equal(priceForUsernameChange(2), 6000);
  assert.equal(priceForUsernameChange(3), 9000);
  assert.equal(priceForUsernameChange(4), 12000);
  assert.equal(priceForUsernameChange(5), 16000);
  assert.equal(priceForUsernameChange(6), 21000);
  assert.equal(priceForUsernameChange(7), 26000);
});

test('username normalization and guards mirror the client', () => {
  assert.equal(normalizeUsername('  Mega_99 '), 'mega_99');
  assert.equal(normalizeUsername('a-b c!'), 'abc');
  assert.equal(isValidUsername('mega_99'), true);
  assert.equal(isValidUsername(''), false);
  assert.equal(isValidUsername('a'.repeat(31)), false, 'max 30 chars');
  assert.equal(containsBannedWord('xshitx'), true);
  assert.equal(containsBannedWord('clean'), false);
  assert.equal(containsReservedBrandWord('xKivoo'), true);
  assert.equal(containsReservedBrandWord('MEGA2'), true);
  assert.equal(containsReservedBrandWord('plain'), false);
});

test('todayKey is UTC yyyy-mm-dd', () => {
  assert.equal(todayKey(new Date('2026-12-03T23:30:00+03:00')), '2026-12-03');
  assert.match(todayKey(), /^\d{4}-\d{2}-\d{2}$/);
});

test('dailyForToday resets on a new day and keeps today', () => {
  const today = todayKey();
  const fresh = dailyForToday({daily: {date: '2000-01-01', play: 9}}, today);
  assert.equal(fresh.date, today);
  assert.equal(fresh.play, 0);
  assert.deepEqual(fresh.claimed_tasks, []);
  const kept = dailyForToday(
    {daily: {date: today, play: 2, claimed_tasks: ['play_1']}},
    today,
  );
  assert.equal(kept.play, 2);
  assert.deepEqual(kept.claimed_tasks, ['play_1']);
});

test('applyActivity mirrors recordInTransaction', () => {
  const base = emptyDaily('2026-12-03');
  const win = applyActivity(base, 'win');
  assert.equal(win.daily.win, 1);
  assert.equal(win.daily.play, 1, 'a win also counts as a play');
  assert.equal(win.daily.activity, 25);
  assert.equal(win.seasonXp, 70);
  const play = applyActivity(base, 'play');
  assert.equal(play.daily.play, 1);
  assert.equal(play.daily.win, 0);
  assert.equal(play.daily.activity, 10);
  assert.equal(play.seasonXp, 40);
  const react = applyActivity(base, 'react');
  assert.equal(react.daily.react, 1);
  assert.equal(react.daily.activity, 2);
  assert.equal(react.seasonXp, 0);
  const invite = applyActivity(base, 'invite');
  assert.equal(invite.daily.invite, 1);
  assert.equal(invite.daily.activity, 5);
  assert.equal(invite.seasonXp, 0);
  const capped = applyActivity({...base, activity: 95}, 'win');
  assert.equal(capped.daily.activity, 100, 'activity clamps at 100');
  assert.deepEqual(Object.keys(ACTIVITY).sort(), ['invite', 'play', 'react', 'win']);
});

// ---------------------------------------------------------------------------
// S7: game-result validation (validateGameResultInput)
// ---------------------------------------------------------------------------

test('validateGameResultInput accepts every legit client payload', () => {
  // What the real clients send today: quiz/uno/tilematch with no game id,
  // chess/ludo/racing with a room-code id, won always a boolean.
  assert.equal(validateGameResultInput({game: 'quiz', won: true}), null);
  assert.equal(validateGameResultInput({game: 'quiz', won: false}), null);
  assert.equal(validateGameResultInput({game: 'uno', won: false}), null);
  assert.equal(validateGameResultInput({game: 'tilematch', won: true}), null);
  assert.equal(
    validateGameResultInput({game: 'chess', gameId: '123456', won: true}),
    null,
  );
  assert.equal(
    validateGameResultInput({
      game: 'tilematch', gameId: 'room_abc-1', won: true,
      tileMatchSeconds: 87,
    }),
    null,
  );
  // Null/absent time is "no time to record", as the client sends today.
  assert.equal(
    validateGameResultInput({game: 'tilematch', won: true, tileMatchSeconds: null}),
    null,
  );
  assert.equal(
    validateGameResultInput({game: 'tilematch', won: true, tileMatchSeconds: 0}),
    null,
  );
  assert.deepEqual(GAMES.slice().sort(), [
    'chess', 'ludo', 'quiz', 'racing', 'tilematch', 'uno',
  ]);
});

test('validateGameResultInput rejects impossible and contradictory payloads', () => {
  assert.equal(
    validateGameResultInput({game: 'checkers', won: true}),
    'unknown-game',
  );
  assert.equal(validateGameResultInput({game: 'quiz'}), 'bad-won');
  assert.equal(
    validateGameResultInput({game: 'quiz', won: 'yes'}),
    'bad-won',
  );
  assert.equal(validateGameResultInput({game: 'quiz', won: 1}), 'bad-won');
  assert.equal(
    validateGameResultInput({game: 'quiz', won: true, gameId: 42}),
    'bad-game-id',
  );
  assert.equal(
    validateGameResultInput({game: 'quiz', won: true, gameId: 'a'.repeat(101)}),
    'bad-game-id',
  );
  assert.equal(
    validateGameResultInput({game: 'quiz', won: true, gameId: 'ab\u0007cd'}),
    'bad-game-id',
  );
  // Time bounds: negative, fractional, over one hour, non-numeric.
  assert.equal(
    validateGameResultInput({game: 'tilematch', won: true, tileMatchSeconds: -5}),
    'bad-time',
  );
  assert.equal(
    validateGameResultInput({game: 'tilematch', won: true, tileMatchSeconds: 3601}),
    'bad-time',
  );
  assert.equal(
    validateGameResultInput({game: 'tilematch', won: true, tileMatchSeconds: 12.5}),
    'bad-time',
  );
  assert.equal(
    validateGameResultInput({game: 'tilematch', won: true, tileMatchSeconds: '90'}),
    'bad-time',
  );
  // A time on a game that is not Tile Match contradicts the payload.
  assert.equal(
    validateGameResultInput({game: 'chess', won: true, tileMatchSeconds: 90}),
    'time-for-wrong-game',
  );
  assert.equal(
    validateGameResultInput({game: 'uno', won: true, tileMatchSeconds: 30}),
    'time-for-wrong-game',
  );
});

// ---------------------------------------------------------------------------
// S7/S8: rate limiting (checkRateLimit + RATE_LIMITS)
// ---------------------------------------------------------------------------

test('rate limits are generous for legit play and tight for scripts', () => {
  assert.deepEqual(RATE_LIMITS.recordGameResult, {perHour: 60, burstPerMinute: 5});
  assert.deepEqual(RATE_LIMITS.recordActivity, {perHour: 60, burstPerMinute: 10});
  assert.deepEqual(RATE_LIMITS.recordTileMatchTime, {perHour: 60, burstPerMinute: 5});
  assert.deepEqual(RATE_LIMITS.createGroupChat, {perHour: 20, burstPerMinute: 3});
});

test('checkRateLimit allows, bursts, rolls windows over and denies', () => {
  const limit = {perHour: 3, burstPerMinute: 2};
  const t0 = 1_000_000;
  // Fresh user: first two calls allowed, third hits the burst cap.
  const first = checkRateLimit(null, t0, limit);
  assert.equal(first.allowed, true);
  assert.equal(first.state.hourCount, 1);
  assert.equal(first.state.minCount, 1);
  const second = checkRateLimit(first.state, t0 + 1000, limit);
  assert.equal(second.allowed, true);
  const third = checkRateLimit(second.state, t0 + 2000, limit);
  assert.equal(third.allowed, false, 'burst cap of 2 per minute');
  assert.equal(third.state.minCount, 2, 'denied call consumes nothing');
  // A minute later the burst window rolls over; the hour count continues.
  const later = checkRateLimit(third.state, t0 + 61_000, limit);
  assert.equal(later.allowed, true);
  assert.equal(later.state.hourCount, 3);
  assert.equal(later.state.minCount, 1);
  // Now the hour cap is reached; only a new hour re-opens it.
  const over = checkRateLimit(later.state, t0 + 62_000, limit);
  assert.equal(over.allowed, false, 'hour cap of 3');
  const nextHour = checkRateLimit(over.state, t0 + 3_601_000, limit);
  assert.equal(nextHour.allowed, true);
  assert.equal(nextHour.state.hourCount, 1);
  assert.equal(nextHour.state.minCount, 1);
  // Garbage stored state fails open into a fresh window, never crashes.
  assert.equal(checkRateLimit('junk', t0, limit).allowed, true);
  assert.equal(checkRateLimit({}, t0, limit).allowed, true);
});

// ---------------------------------------------------------------------------
// S4: unread cap constant
// ---------------------------------------------------------------------------

test('unread notification cap is 100', () => {
  assert.equal(MAX_UNREAD_NOTIFICATIONS, 100);
});

// ---------------------------------------------------------------------------
// S5: group title sanitizer + member-list validation
// ---------------------------------------------------------------------------

test('sanitizeGroupTitle strips control/bidi marks and caps at 40', () => {
  assert.equal(sanitizeGroupTitle('  Family group  '), 'Family group');
  assert.equal(sanitizeGroupTitle('a\u202eb\u200bc'), 'abc');
  assert.equal(sanitizeGroupTitle('x'.repeat(50)), 'x'.repeat(40));
  assert.equal(sanitizeGroupTitle(''), 'Group chat');
  assert.equal(sanitizeGroupTitle('   '), 'Group chat');
  assert.throws(() => sanitizeGroupTitle(42), TypeError);
  assert.throws(() => sanitizeGroupTitle(null), TypeError);
});

test('normalizeGroupMembers enforces the 2..20 shape', () => {
  assert.equal(GROUP_MIN_MEMBERS, 2);
  assert.equal(GROUP_MAX_MEMBERS, 20);
  const ok = normalizeGroupMembers(['b', 'c', 'b'], 'a');
  assert.deepEqual(ok, {members: ['b', 'c']}, 'creator + dupes removed');
  assert.deepEqual(normalizeGroupMembers(['a', 'b'], 'a'), {members: ['b']});
  assert.equal(normalizeGroupMembers([], 'a').reason, 'too-few-members');
  assert.equal(normalizeGroupMembers(['a'], 'a').reason, 'too-few-members');
  assert.equal(
    normalizeGroupMembers(Array.from({length: 20}, (_, i) => `u${i}`), 'a').reason,
    'too-many-members',
  );
  assert.equal(
    normalizeGroupMembers(Array.from({length: 19}, (_, i) => `u${i}`), 'a').members.length,
    19,
  );
  assert.equal(normalizeGroupMembers('b', 'a').reason, 'bad-members');
  assert.equal(normalizeGroupMembers([42], 'a').reason, 'bad-members');
  assert.equal(normalizeGroupMembers([''], 'a').reason, 'bad-members');
  assert.equal(normalizeGroupMembers(['x'.repeat(129)], 'a').reason, 'bad-members');
  assert.equal(normalizeGroupMembers(['a\u0007b'], 'a').reason, 'bad-members');
});

// ---------------------------------------------------------------------------
// App Check flag: off by default, one-line flip
// ---------------------------------------------------------------------------

test('App Check enforcement defaults to OFF', () => {
  assert.equal(ENFORCE_APP_CHECK, false);
});
