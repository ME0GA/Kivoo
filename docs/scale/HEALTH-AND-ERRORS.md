# Kivoo — Health Checks and Error Reporting

> **Status:** plan/runbook only. This chunk created documentation and a load
> test; it did **not** edit server or app code, create a Sentry project, or
> change any account setting. Steps marked **[Youssef]** are account actions
> for the owner; steps marked **[code chunk]** are implementation work for a
> future, separately-approved change.

## 1. Where things stand (evidence)

- Mega_Server (Node/socket.io, single process on Railway) has **no
  `/health` endpoint**: production `/` returns **200**, `/health` returns
  **404**. There is currently no cheap way for Railway, an uptime monitor,
  or a human to ask "is the process alive and able to serve?" without
  opening a socket.
- **Crashlytics is already present** in the Flutter app
  (`firebase_crashlytics` in `pubspec.yaml`). It covers mobile only:
  Crashlytics does not support web, so calls go through a sink that is a
  no-op on web, and web errors are written to the Firestore **`app_errors`**
  collection instead.
- Consequence: web error volume = Firestore write volume (billed per write
  on Blaze), and `app_errors` grows forever until a retention policy exists
  (Section 4).

## 2. Health endpoint plan **[code chunk]**

Add to Mega_Server (separate approved change; not done here):

```text
GET /health  ->  200  {"status":"ok","uptimeSec":<n>,"sockets":<n>,"rooms":<n>}
```

Design rules:

1. **Cheap and dependency-light.** Liveness must not query Firestore or do
   a full-collection scan — a health check that can hang or bill reads is
   worse than none. Report in-memory counters only (connected sockets,
   room count, process uptime, memory RSS if trivially available).
2. **Two levels if needed later:** `/health` = process alive (liveness);
   `/ready` = able to accept players (readiness, e.g. not shutting down).
   Start with `/health` only; add `/ready` when there is a load balancer or
   multi-instance setup that can use it.
3. **No secrets, no user data** in the response — counts and uptime only.
   The endpoint will be public; treat it as public.
4. **Fail honestly:** during graceful shutdown, return 503 so Railway/the
   monitor sees the instance leaving instead of a hard disappearance.
5. **Wire it up after it exists:**
   - Railway service settings → healthcheck path = `/health` **[Youssef]**
     (so deploys wait for a healthy process before switching traffic).
   - External uptime monitor (any free pinger) → `GET /health` every
     1–5 minutes, alert to Youssef on non-200. **[Youssef]** creates the
     monitor account; the URL is the production Mega_Server URL + `/health`.
   - Load test (`tools/loadtest/`) can poll `/health` during a run to
     correlate socket count with latency — staging only.
6. **Verify like a user would:** after deploy, `curl -i <prod>/health`
   returns 200 with the JSON shape above, and `/` still returns 200.
   Record both; "deployed" is not "verified".

## 3. Sentry setup (decision + steps)

Crashlytics already covers mobile crashes. Sentry's added value here is
**web + server** error visibility with grouping, breadcrumbs, and release
tracking — the two places Crashlytics does not reach. Adopting it is a
decision for Youssef (free tier limits vs. another account to own); the
steps below are ready if he says yes. Do not create the project or add the
SDK without that word.

### 3a. Create the project **[Youssef]**

1. sentry.io → sign up / log in → **Create Project**.
2. Platform: **Flutter** for the app (create a second **Node.js** project
   later if Mega_Server gets Sentry too — keep app and server errors in
   separate projects so alerts stay readable).
3. Name it clearly, e.g. `kivoo-flutter`. Note the **DSN** Sentry shows —
   it is a public client identifier, but treat it as configuration, not as
   something to paste into random chats.

### 3b. Wire the DSN without committing it **[code chunk]**

- Add the `sentry_flutter` package in a normal code change.
- Pass the DSN at build time via `--dart-define`, never hard-coded and
  **never committed** to the repo:

  ```bash
  flutter build apk --dart-define=SENTRY_DSN=<dsn-from-sentry>
  flutter build web  --dart-define=SENTRY_DSN=<dsn-from-sentry>
  ```

- In code, read it with `String.fromEnvironment('SENTRY_DSN')` and
  initialize Sentry only when it is non-empty, so local/dev builds without
  the define run exactly as today.
- CI: store the DSN as a GitHub Actions **secret** and pass it in the build
  step; do not put it in workflow YAML. (Actions storage is at 2/2 GB —
  see `BACKUPS-AND-BILLING.md` — so keep workflow changes artifact-light.)
- Release naming: set Sentry `release` from the app version (`1.0.0+2`
  today) so errors group by build; bump it with the version, not by hand.
- Keep Crashlytics as-is for mobile; Sentry complements it. Decide
  explicitly which system pages Youssef for what, or alerts will double up
  and both will get ignored.
- Privacy: no passwords, tokens, chat content, or payment data in Sentry
  events/breadcrumbs. Scrub before send; when in doubt, send less.

### 3c. Verify

1. Build with a real DSN, trigger a deliberate test error in a debug/internal
   build (Sentry docs provide a capture-test snippet), confirm the event
   appears in the Sentry project within a minute.
2. Build **without** the define and confirm the app runs unchanged.
3. Confirm `git status` shows no DSN anywhere in the diff.

## 4. `app_errors` retention (Firestore TTL)

Web errors land in Firestore `app_errors`. Without retention, the
collection grows unbounded: storage cost, slower console browsing, and a
scan hazard if anything ever queries it broadly.

### Policy

- Keep **30 days** of `app_errors` (enough to debug a bad release; older
  errors are archaeology). Adjust only with a stated reason.
- TTL deletes are **not instant**: Firestore TTL typically deletes expired
  documents within ~24 hours of expiry, and TTL deletes are billed as
  deletes on Blaze. That is still far cheaper than keeping everything.

### Enable TTL **[Youssef]** (console) — prerequisite check first

1. Confirm `app_errors` documents carry a **timestamp field** (Firestore
   Timestamp type, e.g. `timestamp` or `createdAt`) on every write. TTL
   only works on a timestamp-typed field; a string/number date will not
   expire anything. If some documents lack the field, they will never
   expire — backfill or accept and note it. **[code chunk]** if the field
   is missing/inconsistent.
2. Firebase console → Firestore → **TTL** (or Google Cloud console →
   Firestore → Databases → `(default)` → Time-to-live).
3. **Create TTL policy**: collection group `app_errors`, timestamp field =
   the verified field name from step 1.
4. Wait for the policy to become active (can take a while on first enable;
   the console shows state). Existing documents older than 30 days then
   expire over the following day(s) — watch the collection count drop and
   record before/after counts.
5. Note the expiry semantics: a document expires when its timestamp field
   value passes; to get "delete 30 days after creation", the stored field
   must be **creation time + 30 days**, or use a dedicated `expireAt`
   timestamp written at insert. Pick one convention, document it in code,
   and do not mix them. **[code chunk]** if writes need the `expireAt`
   field added.

CLI equivalent (for whoever Youssef authorizes, after the same checks):

```bash
gcloud firestore fields ttls update <TIMESTAMP_FIELD> \
  --collection-group=app_errors \
  --enable-ttl
```

(Confirm exact flags with `gcloud firestore fields ttls update --help` on
the installed version before running.)

## 5. Log cleanup

- **Railway logs:** check the plan's log retention in the Railway dashboard
  **[Youssef]**; know how far back logs actually go before an incident
  teaches you. Export anything needed for a post-mortem before it ages out.
- **Server log volume:** at 100x, per-connection/per-message info logs
  become cost and noise. **[code chunk]** audit: log state changes and
  errors, sample or drop per-message chatter, never log tokens/passwords/
  chat content.
- **Firestore `app_errors`:** covered by TTL above; also cap error payload
  size at write time so one pathological error cannot store a novel.
  **[code chunk]**
- **GitHub Actions logs/artifacts:** storage is 2/2 GB (100%), 63 old runs.
  Deletion is **Youssef's pending decision** — recorded here so nobody
  "cleans up" unilaterally. Future workflows should set short artifact
  retention (`retention-days`) so this does not recur. **[code chunk]**
- **Local/build logs in repo:** large log files committed to the repo bloat
  every clone forever. Flag candidates to the coordinator; removal is a
  separate approved change, not part of this docs chunk.

## 6. Checklist

- [ ] **[code chunk]** `GET /health` on Mega_Server (cheap, counts only,
      503 on shutdown); verified with `curl` on prod after deploy.
- [ ] **[Youssef]** Railway healthcheck path set to `/health`; external
      uptime monitor alerting on non-200.
- [ ] **[Youssef]** Sentry yes/no decision; if yes, project created and
      DSN handed over as build config (never committed).
- [ ] **[code chunk]** Sentry init behind `--dart-define=SENTRY_DSN`,
      no-op when absent; test event verified.
- [ ] `app_errors` timestamp/`expireAt` field verified on real documents.
- [ ] **[Youssef]** Firestore TTL policy enabled on `app_errors`
      (30-day retention); before/after counts recorded.
- [ ] Log retention known (Railway), server log audit queued, Actions
      artifact retention set for future workflows.
