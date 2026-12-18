# Mega_Server load test

Node + `socket.io-client` load test that simulates virtual users (VUs)
against Mega_Server: each VU connects over websocket, authenticates as a
guest, joins the pool queue, and sends jittered periodic chat messages.
Default ramp: **100 → 500 → 1,000 VUs** with holds between stages.

> **Never run this against production to see what happens.** The script
> defaults to `http://localhost:3000` and hard-refuses known production
> hosts (Railway production domain, Firebase Hosting domains) unless
> `ALLOW_PROD=1` is set explicitly. `ALLOW_PROD=1` exists for a deliberate,
> Youssef-approved production test only — a 1,000-VU run against the single
> production process can degrade or drop real players.

## Why Node/socket.io-client (not k6)

k6 does not speak socket.io out of the box; it needs the `xk6` extension
build (e.g. xk6-socketio) and a custom k6 binary, which is extra toolchain
for a first ceiling-finding test. The real client already uses socket.io,
so `socket.io-client` exercises the same protocol path players use. If load
testing becomes routine, revisit k6+xk6 for its reporting — the scenarios
here (connect / guest auth / pool queue / chat) port directly.

## Before you run — verify the protocol

Event names must match the real Mega_Server protocol or the test measures
only connection handling (still useful, but not matchmaking/chat). Defaults
are placeholders, overridable by env:

| Env | Default | Meaning |
|---|---|---|
| `AUTH_EVENT` | `auth:guest` | Guest authentication emit |
| `POOL_QUEUE_EVENT` | `pool:queue:join` | Join pool matchmaking queue |
| `POOL_LEAVE_EVENT` | `pool:queue:leave` | Leave queue (sent on shutdown) |
| `CHAT_EVENT` | `chat:message` | Chat message emit |

Check the server source for the real names and payload shapes, set the env
vars (and adjust payloads in `loadtest.js` if the server expects specific
fields), and confirm acks: the script counts ack callbacks when the server
sends them; `authAck`/`queueAck`/`chatAck` staying at 0 while `*Sent`
climbs means the server does not ack those events (or the names are wrong)
— either way, that is a finding to record, not to ignore.

Also confirm how guest auth really works (handshake `auth`, query, or an
emit after connect). The script sends all three signals (`auth` handshake
object, `loadtest` query params, and the auth emit) so the server side can
identify and, if needed, segregate load-test traffic.

## Staging setup

1. **Run a staging Mega_Server** — a second Railway service/environment or
   a local process — with the same code as production. It must not share
   production Firestore data in a way that pollutes real players (separate
   Firebase project or clearly-namespaced test data; load-test guests must
   never touch real coin balances).
2. Note the staging URL. If it is a `*.up.railway.app` host, the prod guard
   will refuse it — that is deliberate. For a staging Railway host, either
   run the server locally, use a custom staging domain, or get explicit
   approval and set `ALLOW_PROD=1` understanding it disables the guard for
   that run. Do not edit the guard out.
3. Install deps (once):
   ```bash
   cd tools/loadtest
   npm install
   ```
4. Smoke test small first — 10 VUs, short holds — and watch staging logs:
   ```bash
   BASE_URL=http://localhost:3000 STAGES=10:5 node loadtest.js
   ```
5. Then the real ramp:
   ```bash
   BASE_URL=http://localhost:3000 node loadtest.js
   # or custom stages / output file:
   BASE_URL=https://staging.example.com STAGES=100:15,500:20,1000:30 \
     OUTPUT=run-1000vu.json node loadtest.js
   ```
6. While it runs, watch the server side: CPU, memory (RSS), event-loop lag
   if instrumented, Railway metrics, and Firestore usage if staging shares
   a project. The client summary alone cannot tell you *why* it bent.
7. Ctrl+C stops early and prints a partial summary.

### Configuration (env)

| Env | Default | Meaning |
|---|---|---|
| `BASE_URL` | `http://localhost:3000` | Target server |
| `ALLOW_PROD` | unset | `1` overrides the production-host refusal |
| `STAGES` | `100:15,500:20,1000:30` | `vus:holdSeconds` ramp stages |
| `CONNECT_BATCH` | `50` | Sockets started per tick |
| `CONNECT_TICK_MS` | `250` | Ms between connect batches |
| `CHAT_INTERVAL_MS` | `5000` | Per-VU chat cadence (jittered 0.5–1.5x) |
| `CONNECT_TIMEOUT_MS` | `10000` | Socket connect timeout |
| `OUTPUT` | unset | Path for JSON summary file |

Mind the load generator itself: 1,000 websockets from one laptop is fine;
if connect failures appear while the server looks idle, check local file
descriptor limits (`ulimit -n`) before blaming the server.

## Reading the summary

- `connectOk` / `connectFail` and `connectLatencyMs` p50/p95/p99: where
  connection handling saturates. A p99 cliff between stages marks the
  ceiling more honestly than averages.
- `authAck` / `queueAck` / `chatAck` vs `*Sent`: whether the server keeps
  up with application work, not just TCP.
- `disconnects` + `disconnectReasons`: server-initiated drops
  (`transport close`, `ping timeout`) during a hold = the process is
  struggling; a clean run disconnects only at shutdown.
- `errors`: grouped messages; read them, do not just count them.
- `peakConnected`: confirms the ramp actually reached the target.

Record each run with: date, server commit, instance size, stages, summary
JSON. A number without the server version is not evidence.

## Expected bottlenecks (hypotheses to confirm/refute)

From `docs/scale/SCALE-REPORT.md`, in expected order of appearance:

1. **Single-process event loop** — all matchmaking, chat fan-out and
   physics share one core. Expect connect latency and ack latency to bend
   together, then ping timeouts. There is no second instance to absorb it.
2. **Broadcast fan-out** — chat/presence emits cost O(recipients). Watch
   whether degradation tracks *connected* count or *messages/sec*
   (halve `CHAT_INTERVAL_MS` at fixed VUs to separate the two).
3. **Quadratic disconnect/cleanup scans** — most visible at shutdown or
   if VUs churn: mass disconnect is where O(N²) cleanup shows up as a
   CPU spike and slow socket teardown.
4. **Unthrottled full-collection scans (poolOnline)** — queue joins that
   trigger collection scans show up as queue-ack latency + Firestore read
   spikes on the server side.
5. **Synchronous physics CPU** — this script does not play shots; if queue
   pairs form real matches, shot simulation will add blocking CPU the
   chat-only profile does not. A follow-up scenario should drive actual
   matches once event names/payloads are verified.
6. **Memory growth** — in-RAM state with no external store: compare server
   RSS before the run, at peak, and after shutdown. RSS that does not come
   back down after 1,000 disconnects is a leak finding (repeat connect/
   disconnect cycles to confirm).

## Safety rules

- Staging/localhost only; production requires Youssef's explicit approval
  plus `ALLOW_PROD=1`.
- Load-test accounts/data must be identifiable (`loadtest` flags are sent)
  and disposable; never against real balances.
- Start at 10 VU, then 100, then the full ramp. Stop if staging starts
  erroring in ways that suggest data corruption, not just slowness.
- This script was syntax-checked only (`node --check loadtest.js`); it has
  not been run against production, and its first real run is the staging
  smoke test above.
