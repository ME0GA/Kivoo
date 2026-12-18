# Kivoo — Scale Report (100x)

> **Status: DRAFT / placeholder structure.** This document was created as
> implementation chunk D (docs + load test). The per-step mapping numbers
> (measured timings, collection sizes, bundle sizes, per-request Firestore
> read/write counts) are filled in and finalized by the coordinator from the
> other chunks' evidence. Every `TBD (coordinator)` below is a deliberate
> placeholder — do not quote it as a measurement.
>
> Scope guardrails honoured here: no existing code was edited for this chunk,
> nothing was committed or pushed, and no load test was run against
> production.

## 1. System as it stands (evidence from context)

| Layer | Reality today | Scale consequence |
|---|---|---|
| Client | Flutter app (Android / web), version `1.0.0+2` | One codebase; web bundle + asset payload is a first-load cost per user |
| Backend data | Firebase: Firestore + Auth + Hosting | Scales by Google, but billed **per document read/write/delete** and per GB stored/egressed |
| Realtime server | Mega_Server: Node + socket.io, **single process** on Railway, **all state in RAM**, no Redis, no cluster | Hard ceiling = one process's CPU + memory; restart = all rooms/queues/matches in flight are lost |
| Health surface | No `/health` endpoint: prod `/` returns 200, `/health` returns 404 | No cheap liveness/readiness signal for Railway, uptime checks, or load balancers (see `HEALTH-AND-ERRORS.md`) |
| Error reporting | Crashlytics on mobile (no-op on web); web errors go to the Firestore `app_errors` collection | Web error volume is itself Firestore write volume (see retention policy in `HEALTH-AND-ERRORS.md`) |
| Backups | Firestore scheduled backups require the Blaze plan | No scheduled backup exists until Youssef enables Blaze (see `BACKUPS-AND-BILLING.md`) |
| CI | GitHub Actions storage at **2/2 GB (100%)**, 63 old runs | New artifact uploads can fail at 100%; deleting the 63 runs is **Youssef's pending decision — nobody deletes them without his word** |

Explicitly **not** in this stack (do not plan around them): Vercel, Supabase,
any SQL database, any AI API, any transactional email service. If a future
plan assumes one of these, it is planning for a different app.

## 2. Per-step mapping (placeholder — coordinator finalizes)

One row per user-visible step. The coordinator fills the measured columns
from the code-audit chunks; this chunk only fixes the structure so every
step is measured the same way.

| # | Step | Client work | Server (Mega_Server) work | Firestore reads | Firestore writes | Payload | Cost driver at 100x | Measured |
|---|---|---|---|---|---|---|---|---|
| 1 | App cold start / splash | TBD (coordinator) | — | TBD | TBD | bundle + assets | Hosting egress, first-load latency | TBD |
| 2 | Guest / Google login | TBD | TBD (token verify) | TBD | TBD | TBD | Auth + profile doc reads | TBD |
| 3 | Home / hub load | TBD | TBD | TBD | TBD | TBD | Fan-out of profile/friends/leaderboard reads | TBD |
| 4 | Pool hub → venues/cities | TBD | TBD | TBD | TBD | city images | Asset payload | TBD |
| 5 | Pool queue → matchmaking | TBD | TBD (queue scan) | TBD | TBD | TBD | Queue algorithm complexity | TBD |
| 6 | Pool match (per shot) | TBD (physics) | TBD (sync physics CPU) | TBD | TBD | TBD | Server CPU per shot × concurrent matches | TBD |
| 7 | Chat / voice room join | TBD | TBD (broadcast fan-out) | TBD | TBD | TBD | Fan-out per message × room size | TBD |
| 8 | Shop / rewards / daily claim | TBD | TBD | TBD | TBD | TBD | Transaction contention on hot docs | TBD |
| 9 | Disconnect / reconnect | TBD | TBD (disconnect scans) | TBD | TBD | TBD | Quadratic cleanup scans | TBD |
| 10 | Error reporting (web) | TBD | — | — | 1 per error (`app_errors`) | TBD | Error storm = write storm | TBD |

How to fill a row (so numbers stay comparable):

1. Count Firestore reads/writes from code paths, not from the console —
   console totals mix every step together.
2. Record server work as algorithmic complexity in `N` (connected sockets,
   room members, queued players), plus a measured ms figure at a stated `N`.
3. Record payload in KB on the wire (compressed), not source size.
4. State the assumption behind every 100x extrapolation (e.g. "100x =
   100x concurrent sockets, same messages/user/minute").

## 3. Ranked risks at 100x

Ranked by "what breaks first / hurts most", not by ease of fixing. Evidence
numbers are the ones available in context today; the coordinator replaces
estimates with measured values before this report is treated as final.

### Risk 1 — Single-process server, all state in RAM (breaks first)

Mega_Server is one Node process on Railway with rooms, queues, matches and
presence held in memory: no Redis adapter, no cluster mode, no shared state.
Consequences at 100x:

- CPU and memory ceiling is one process. Socket.io itself is not the limit;
  the event loop doing matchmaking, physics and broadcast on one core is.
- Any restart/redeploy/crash drops **every** live room, queue and match —
  there is nothing to fail over to and no state to recover from.
- Horizontal scaling is impossible until state moves out (Redis adapter for
  socket.io + externalized room/match state, or sticky sessions as a
  stopgap). This is an architecture change, not a Railway slider.
- Serverless scale-to-zero is currently **on** (Youssef's 2026-12-03
  decision): at low traffic the first connection after idle pays a cold
  start; at 100x traffic it simply never scales to zero, so the cost model
  flips from "~$0.08 usage" to always-on compute. Revisit the setting with
  real numbers, don't flip it blindly.

**Evidence:** single process, in-RAM state, no Redis/cluster (context);
prod `/` = 200, `/health` = 404 (no health endpoint to even detect a sick
instance). **Mitigation path:** `/health` first (`HEALTH-AND-ERRORS.md`),
then load-test to find the real per-process ceiling
(`tools/loadtest/`), then decide Redis/cluster vs. bigger instance.

### Risk 2 — Quadratic disconnect / cleanup scans

If disconnect handling scans all rooms/sockets to find and remove one
socket, cost per disconnect is O(N) and a disconnect *storm* (deploy,
network blip, Railway restart) is O(N²): at 100x users that is 10,000x the
cleanup work of today, executed exactly when the server is least healthy.
The same shape applies to any "loop over everyone to find X" helper
(presence, queue pruning, room GC). **Evidence:** flagged in context as a
known scan pattern; exact loops and measured ms at stated N are
TBD (coordinator). **Mitigation:** index by socket id / user id (Map
lookups), scope cleanup to the rooms that socket was actually in.

### Risk 3 — Unthrottled full-collection scans in poolOnline

Pool-online paths that read/scan a whole Firestore collection (or the whole
in-memory player set) per request, with no throttle, cache, or pagination,
turn one cheap-looking request into O(collection) reads. At 100x that is
both a latency cliff and a Firestore bill multiplier: reads are billed per
document, so a scan of a 10,000-doc collection is 10,000 billed reads
*per request* (illustrative shape — real collection sizes TBD
(coordinator)). **Mitigation:** targeted queries with indexes, pagination,
short-TTL caching of hot aggregates, and rate-limiting the endpoint.

### Risk 4 — Broadcast fan-out

Every room broadcast costs O(room members) socket writes; global broadcasts
(presence, announcements, lobby lists) cost O(all connected sockets).
At 100x, a single global emit is 100x the writes, and chatty presence
updates multiply that by frequency. Fan-out also amplifies payload size:
a fat payload (see Risk 8) × 100x recipients is an egress and CPU problem
simultaneously. **Evidence:** socket.io single process (context); per-event
fan-out table TBD (coordinator). **Mitigation:** room-scoped emits only,
delta updates instead of full-state rebroadcasts, throttle/coalesce
presence, cap payload size.

### Risk 5 — Synchronous physics CPU on the event loop

Pool physics simulated synchronously on the server's single event loop
blocks every other socket for the duration of each simulation. One shot is
cheap; 100x concurrent matches × shots/minute is a queue of blocking work
that shows up as latency for *unrelated* rooms (chat lag during someone
else's break shot). **Evidence:** sync physics flagged in context; ms/shot
and shots/sec at target concurrency TBD (coordinator + load test).
**Mitigation:** measure first; then worker threads / separate physics
process, or client-simulated with server validation if the trust model
allows.

### Risk 6 — Firestore per-request billing shape

Firestore has no "server size" to upgrade: cost is reads + writes + deletes
+ storage + egress, per operation, forever. Design choices that are free
at today's scale become the bill at 100x: full-collection scans (Risk 3),
chatty listeners, `app_errors` writes per web error, fat documents read
whole to display one field (Risk 8). Blaze is also the gate for scheduled
backups, so the billing decision and the backup decision are the same
decision (see `BACKUPS-AND-BILLING.md`). **Mitigation:** budget alerts
before Blaze, per-step read/write counts (Section 2), TTL on `app_errors`,
and query discipline.

### Risk 7 — Memory leaks in long-lived in-RAM state

All state in RAM (Risk 1) means every leaked room, listener, timer, or
per-socket entry accumulates until the process dies — and a process death
is a total outage (no failover). Leaks are invisible at today's traffic and
fatal at 100x uptime × connection churn. **Evidence:** in-RAM state with no
external store (context); heap growth per 1,000 connect/disconnect cycles
TBD (load test, `tools/loadtest/`). **Mitigation:** soak test with churn,
heap snapshots, explicit cleanup on disconnect (which must stay O(1)-ish —
see Risk 2), and a memory ceiling alert.

### Risk 8 — Fat documents / base64 avatars

Storing avatars (or any image) as base64 inside Firestore documents inflates
every read of that document by ~33% over the binary size, counts against
the 1 MiB document limit, defeats HTTP/CDN caching, and multiplies through
broadcast fan-out (Risk 4) and list screens (friends, leaderboard, lobby).
At 100x users the same avatar is re-read and re-sent constantly instead of
being cached once from a URL. **Evidence:** base64 avatars flagged in
context; average/max document sizes TBD (coordinator). **Mitigation:**
Firebase Storage + URL in the doc, resized thumbnails, and a hard size cap
on upload.

### Risk 9 — Asset bundle size (web first load + APK)

The Flutter web build ships the app plus a large asset tree (hub backdrops
at 2400×1080 shipped untouched, cards, buttons, icons, shop art, pool art,
audio, fonts — see `pubspec.yaml` asset list). At 100x users this is
Hosting egress cost and, worse, first-load latency on Egyptian mobile
networks: users who bounce during load never become users. **Evidence:**
asset directories enumerated in `pubspec.yaml`; total bundle MB and
per-directory breakdown TBD (coordinator). **Mitigation:** measure the
built bundle, compress/resize backdrops, lazy-load non-critical art,
consider deferred loading for game-specific assets.

### Risk 10 — Immutable cache headers on unversioned filenames

`firebase.json` serves `/main.dart.js`, `/flutter_bootstrap.js`,
`/flutter.js`, `/canvaskit/**`, `/assets/**`, `/icons/**`, `/favicon.png`
and `/manifest.json` with `Cache-Control: public, max-age=31536000,
immutable` — a full year — while the filenames are **not content-hashed**.
`index.html` and `version.json` are correctly `no-cache`. This already bit
once: immutable headers pinned a pre-fix bundle on Youssef's phone while the
fixed bundle was live. At 100x, a bad deploy is pinned on 100x phones for
up to a year, and "clear site data" is not a support strategy.
**Evidence:** header table in `firebase.json` (verified in-repo);
`/assets/**`, icons and manifest still immutable at unversioned names.
**Mitigation:** version/hash asset URLs, or drop `immutable` + shorten
`max-age` for unversioned paths and rely on revalidation; keep `no-cache`
on `index.html`/`version.json` either way. (Header changes are a code/config
change for another chunk — this report only records the risk.)

## 4. What "100x" must be pinned down before acting

- 100x of what: registered users, DAU, concurrent sockets, matches/hour?
  The server cares about **concurrent sockets + messages/sec**; Firestore
  cares about **operations/day**; Hosting cares about **first loads/day**.
  These scale differently and the coordinator's final numbers should state
  each baseline explicitly. Baseline values: TBD (coordinator).
- The load-test target in `tools/loadtest/` is **1,000 virtual users**
  (connect, guest auth, pool queue, chat) against staging/localhost — a
  first ceiling-finding step, not a claim that 1,000 = 100x.
- Cost at 100x cannot be quoted until Section 2 is filled and Blaze pricing
  is applied to measured operations. Any EGP/USD figure before that is a
  guess and must be labelled as one.

## 5. Recommended order of work

1. `/health` endpoint + uptime check (cheap, unblocks everything else) —
   plan in `HEALTH-AND-ERRORS.md`.
2. Load test on staging at 100 → 500 → 1,000 VU; record where latency,
   CPU, and memory bend (`tools/loadtest/README.md`).
3. Fix quadratic scans + full-collection scans found by the audit
   (Risks 2–3) — algorithmic fixes buy more than hardware.
4. Blaze + scheduled backups + budget alerts as one decision
   (`BACKUPS-AND-BILLING.md`) — account actions are Youssef's.
5. `app_errors` TTL + Sentry decision (`HEALTH-AND-ERRORS.md`).
6. Cache-header fix (Risk 10) before the next public push, not after.
7. Only then: Redis/cluster decision for Mega_Server, sized by load-test
   evidence rather than by fear.

## Coordinator final numbers (2026-12-18 scale round)
- Bundled assets: 71.55 MB -> 42.44 MB (-29.11 MB, -40.7%): unreferenced hub/cards unbundled (-20.52 MB, art kept in repo), 4 hub backdrops PNG->WebP q85 (-8.59 MB, PSNR 36.8-43.8 dB).
- Pagination: chats/friends/requests capped at 20/page (invite pickers explicit 100). Avatar N+1 cache bypass removed. Firestore cache capped 50 MB (was unlimited).
- Timeouts on all HTTP + economy callables; retry+backoff on idempotent GETs only. Sentry added DSN-guarded no-op without --dart-define.
- Cache headers: unversioned assets/JS 1yr-immutable -> 1h + stale-while-revalidate; bootstrap/manifest/SW no-cache; canvaskit stays immutable.
- app_errors: max 20 distinct reports/session client-side; TTL policy is a console action (see HEALTH-AND-ERRORS.md).
- Load test written (tools/loadtest, 1000 VU ramp, prod-guarded), NOT run against prod.
