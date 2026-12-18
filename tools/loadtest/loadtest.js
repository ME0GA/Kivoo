#!/usr/bin/env node
'use strict';

/**
 * Kivoo / Mega_Server load test — Node + socket.io-client.
 *
 * Simulates virtual users (default ramp to 1,000) that connect, authenticate
 * as guests, join the pool queue, and send periodic chat messages, while
 * recording connect latency, event acknowledgements, errors and disconnects.
 *
 * SAFETY: defaults to http://localhost:3000. A hard guard refuses known
 * production URLs unless ALLOW_PROD=1 is set explicitly. Do not point this
 * at production to "see what happens" — run it against staging/localhost
 * (see README.md in this directory).
 *
 * Event names are configurable via env because they must match the real
 * Mega_Server protocol; defaults below are placeholders to verify against
 * the server code before a staging run (see README "Before you run").
 */

const fs = require('node:fs');

// ---------------------------------------------------------------------------
// Config (env)
// ---------------------------------------------------------------------------
function envInt(name, fallback) {
  const raw = process.env[name];
  if (raw === undefined || raw === '') return fallback;
  const value = Number.parseInt(raw, 10);
  if (Number.isNaN(value) || value < 0) {
    console.error(`Invalid ${name}=${raw} (expected a non-negative integer)`);
    process.exit(2);
  }
  return value;
}

const BASE_URL = (process.env.BASE_URL || 'http://localhost:3000').replace(/\/+$/, '');
const ALLOW_PROD = process.env.ALLOW_PROD === '1';

// Ramp stages: "vus:holdSeconds,vus:holdSeconds,..." — each stage tops the
// connected population up to `vus`, then holds for that many seconds.
// Default: 100 -> 500 -> 1,000 virtual users.
const STAGES_RAW = process.env.STAGES || '100:15,500:20,1000:30';
const CONNECT_BATCH = envInt('CONNECT_BATCH', 50); // sockets started per tick
const CONNECT_TICK_MS = envInt('CONNECT_TICK_MS', 250); // ms between batches
const CHAT_INTERVAL_MS = envInt('CHAT_INTERVAL_MS', 5000); // per-VU chat cadence (jittered)
const CONNECT_TIMEOUT_MS = envInt('CONNECT_TIMEOUT_MS', 10000);
const OUTPUT = process.env.OUTPUT || ''; // optional path for JSON summary

// Protocol event names — VERIFY against Mega_Server before a staging run.
const EVENTS = {
  auth: process.env.AUTH_EVENT || 'auth:guest',
  poolQueue: process.env.POOL_QUEUE_EVENT || 'pool:queue:join',
  poolLeave: process.env.POOL_LEAVE_EVENT || 'pool:queue:leave',
  chat: process.env.CHAT_EVENT || 'chat:message',
};

// ---------------------------------------------------------------------------
// Production guard (hard refusal)
// ---------------------------------------------------------------------------
const PROD_PATTERNS = [
  /megaserver-production/i, // known production service host
  /\.up\.railway\.app$/i, // any Railway production domain
  /kivoo.*\.web\.app$/i, // Firebase Hosting production domains
  /kivoo.*\.firebaseapp\.com$/i,
];

function assertNotProd(url) {
  let host;
  try {
    host = new URL(url).hostname;
  } catch {
    console.error(`BASE_URL is not a valid URL: ${url}`);
    process.exit(2);
  }
  const isLocal = host === 'localhost' || host === '127.0.0.1' || host === '::1';
  const looksProd = PROD_PATTERNS.some((re) => re.test(host));
  if (looksProd && !ALLOW_PROD) {
    console.error(
      `REFUSING to run against production-looking host "${host}".\n` +
        'Run against staging/localhost. If you truly mean production and have\n' +
        "Youssef's explicit approval for a production load test, re-run with\n" +
        'ALLOW_PROD=1 — and understand it can degrade real players.'
    );
    process.exit(2);
  }
  if (!isLocal && !looksProd) {
    console.warn(
      `WARNING: BASE_URL host "${host}" is not localhost. ` +
        'Make sure this is staging, not production.'
    );
  }
  if (looksProd && ALLOW_PROD) {
    console.warn('WARNING: ALLOW_PROD=1 — running against a production-looking host.');
  }
}

// ---------------------------------------------------------------------------
// Stages parsing
// ---------------------------------------------------------------------------
function parseStages(raw) {
  const stages = raw.split(',').map((part) => {
    const [vus, hold] = part.split(':').map((s) => Number.parseInt(s.trim(), 10));
    if (!Number.isInteger(vus) || vus <= 0 || !Number.isInteger(hold) || hold < 0) {
      console.error(`Invalid STAGES entry "${part}" (expected "vus:holdSeconds")`);
      process.exit(2);
    }
    return { vus, holdSeconds: hold };
  });
  for (let i = 1; i < stages.length; i += 1) {
    if (stages[i].vus < stages[i - 1].vus) {
      console.error('STAGES must be non-decreasing in vus (ramp up only).');
      process.exit(2);
    }
  }
  return stages;
}

// ---------------------------------------------------------------------------
// Metrics
// ---------------------------------------------------------------------------
const metrics = {
  startedAt: new Date().toISOString(),
  baseUrl: BASE_URL,
  connectAttempts: 0,
  connectOk: 0,
  connectFail: 0,
  disconnects: 0,
  disconnectReasons: {},
  authSent: 0,
  authAck: 0,
  queueSent: 0,
  queueAck: 0,
  chatSent: 0,
  chatAck: 0,
  errors: {},
  connectLatencyMs: [],
  peakConnected: 0,
};

function recordError(kind, err) {
  const key = `${kind}: ${err && err.message ? err.message : String(err)}`.slice(0, 160);
  metrics.errors[key] = (metrics.errors[key] || 0) + 1;
}

function percentile(sorted, p) {
  if (sorted.length === 0) return null;
  const idx = Math.min(sorted.length - 1, Math.floor((p / 100) * sorted.length));
  return sorted[idx];
}

function latencySummary(values) {
  const sorted = [...values].sort((a, b) => a - b);
  return {
    count: sorted.length,
    min: sorted.length ? sorted[0] : null,
    p50: percentile(sorted, 50),
    p95: percentile(sorted, 95),
    p99: percentile(sorted, 99),
    max: sorted.length ? sorted[sorted.length - 1] : null,
  };
}

// ---------------------------------------------------------------------------
// Virtual user
// ---------------------------------------------------------------------------
let ioFactory = null;
const liveSockets = new Set();
let vuSeq = 0;
let shuttingDown = false;

function spawnVu() {
  vuSeq += 1;
  const id = vuSeq;
  metrics.connectAttempts += 1;
  const startedAt = Date.now();

  const socket = ioFactory(BASE_URL, {
    transports: ['websocket'],
    reconnection: false, // a load test must see failures, not hide them
    timeout: CONNECT_TIMEOUT_MS,
    auth: { guest: true, loadtest: true, vu: id },
    query: { loadtest: '1', vu: String(id) },
  });
  liveSockets.add(socket);
  metrics.peakConnected = Math.max(metrics.peakConnected, liveSockets.size);

  let chatTimer = null;

  socket.on('connect', () => {
    metrics.connectOk += 1;
    metrics.connectLatencyMs.push(Date.now() - startedAt);

    // 1) Guest auth (ack counted if the server acks; absence of ack is data).
    metrics.authSent += 1;
    socket.emit(EVENTS.auth, { guest: true, name: `loadtest-${id}` }, () => {
      metrics.authAck += 1;
    });

    // 2) Pool queue join.
    metrics.queueSent += 1;
    socket.emit(EVENTS.poolQueue, { mode: '1v1', loadtest: true }, () => {
      metrics.queueAck += 1;
    });

    // 3) Periodic chat with jitter so 1,000 VUs do not fire in lockstep.
    const tick = () => {
      if (shuttingDown || !socket.connected) return;
      metrics.chatSent += 1;
      socket.emit(
        EVENTS.chat,
        { text: `loadtest ping from vu ${id}`, loadtest: true },
        () => {
          metrics.chatAck += 1;
        }
      );
      chatTimer = setTimeout(tick, CHAT_INTERVAL_MS * (0.5 + Math.random()));
    };
    chatTimer = setTimeout(tick, CHAT_INTERVAL_MS * Math.random());
  });

  socket.on('connect_error', (err) => {
    metrics.connectFail += 1;
    recordError('connect_error', err);
    liveSockets.delete(socket);
  });

  socket.on('error', (err) => recordError('socket_error', err));

  socket.on('disconnect', (reason) => {
    metrics.disconnects += 1;
    metrics.disconnectReasons[reason] = (metrics.disconnectReasons[reason] || 0) + 1;
    if (chatTimer) clearTimeout(chatTimer);
    liveSockets.delete(socket);
  });

  return socket;
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

async function rampTo(targetVus) {
  while (!shuttingDown && metrics.connectAttempts < targetVus) {
    const batch = Math.min(CONNECT_BATCH, targetVus - metrics.connectAttempts);
    for (let i = 0; i < batch; i += 1) spawnVu();
    console.log(
      `[ramp] attempts=${metrics.connectAttempts}/${targetVus} ` +
        `connected~=${liveSockets.size} ok=${metrics.connectOk} fail=${metrics.connectFail}`
    );
    if (metrics.connectAttempts < targetVus) await sleep(CONNECT_TICK_MS);
  }
}

async function shutdown() {
  shuttingDown = true;
  console.log(`[shutdown] leaving queue + disconnecting ${liveSockets.size} sockets...`);
  for (const socket of [...liveSockets]) {
    try {
      socket.emit(EVENTS.poolLeave, { loadtest: true });
      socket.disconnect();
    } catch (err) {
      recordError('shutdown', err);
    }
  }
  await sleep(1000);
}

function printSummary() {
  const summary = {
    ...metrics,
    connectLatencyMs: latencySummary(metrics.connectLatencyMs),
    finishedAt: new Date().toISOString(),
    events: EVENTS,
    stages: STAGES_RAW,
  };
  console.log('\n===== LOAD TEST SUMMARY =====');
  console.log(JSON.stringify(summary, null, 2));
  if (OUTPUT) {
    fs.writeFileSync(OUTPUT, `${JSON.stringify(summary, null, 2)}\n`);
    console.log(`Summary written to ${OUTPUT}`);
  }
  return summary;
}

// ---------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------
async function main() {
  assertNotProd(BASE_URL);
  const stages = parseStages(STAGES_RAW);

  try {
    // Loaded lazily so the prod guard and --help-style errors run even
    // before `npm install`.
    ({ io: ioFactory } = require('socket.io-client'));
  } catch {
    console.error(
      'Missing dependency "socket.io-client". From tools/loadtest run:\n' +
        '  npm install\n' +
        'then re-run. (Nothing was connected to.)'
    );
    process.exit(2);
  }

  console.log(`Target: ${BASE_URL}`);
  console.log(`Stages: ${stages.map((s) => `${s.vus} VU hold ${s.holdSeconds}s`).join(' -> ')}`);
  console.log(`Events: ${JSON.stringify(EVENTS)}`);
  console.log('Ctrl+C stops the test and prints a partial summary.\n');

  process.on('SIGINT', async () => {
    await shutdown();
    printSummary();
    process.exit(130);
  });

  for (const stage of stages) {
    await rampTo(stage.vus);
    console.log(
      `[stage] at ${stage.vus} VU target, holding ${stage.holdSeconds}s ` +
        `(connected~=${liveSockets.size}, chatSent=${metrics.chatSent}, ` +
        `errors=${Object.values(metrics.errors).reduce((a, b) => a + b, 0)})`
    );
    await sleep(stage.holdSeconds * 1000);
  }

  await shutdown();
  printSummary();
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
