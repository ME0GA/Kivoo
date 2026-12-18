# Kivoo — Backups and Billing

> **Who does what:** every step marked **[Youssef]** is an account/billing
> action only the account owner can take (Blaze upgrade, budget alerts,
> Railway limits, quota requests). Nothing in this document has been
> executed; it is a runbook. Do not enable Blaze, change limits, or delete
> anything on the basis of this file alone — Youssef decides, then the steps
> below are followed exactly.
>
> Known pending decision, recorded so it is not "helpfully" done by anyone
> else: GitHub Actions storage is at **2/2 GB (100%)** with **63 old runs**;
> deleting them is **Youssef's decision** (he said wait and recheck).
> Nobody deletes those runs without his word.

## 1. Why backups are currently blocked

Firestore **scheduled backups require the Blaze (pay-as-you-go) plan**.
On the free Spark plan there is no scheduled backup to enable — this is a
plan gate, not a missing toggle. So the sequence is:

1. **[Youssef]** Decide on Blaze (it also unlocks Cloud Functions scaling,
   Storage, and removes Spark quotas — and starts real per-operation
   billing; see Section 4 for the alerts to set *first*).
2. Set budget alerts **before or immediately after** upgrading (Section 4),
   so the first bill can never be a surprise.
3. Enable the backup schedule (Section 2).
4. Run a restore drill into a throwaway database (Section 3) — an untested
   backup is a hope, not a backup.

Until Blaze: the only "backup" options are manual exports (also
Blaze-gated for managed export to Cloud Storage) or ad-hoc reads of critical
collections. Treat current data as **not backed up** and say so plainly
whenever the question comes up.

## 2. Enable Firestore scheduled backups

### 2a. Console route **[Youssef]**

1. Open the Firebase console → project **Kivoo** → **Firestore Database**.
2. If prompted to upgrade, complete the Blaze upgrade (billing account,
   payment method). Stop here if Youssef has not approved Blaze.
3. In Firestore, open the **Backups** tab (Firestore → Backups; in Google
   Cloud console: Firestore → Databases → *(default)* → Backups).
4. **Create backup schedule**:
   - Database: `(default)` (the production database).
   - Recurrence: **Daily** to start (weekly is cheaper; daily matches a
     game where coins/progress change every day).
   - Retention: start with **7 days**; extend to 30 days once the storage
     cost of one backup is known from the first bill.
5. Save, then confirm the schedule appears in the list with a next-run time.
6. Wait for the first backup to complete and record: backup id, size,
   duration. That size × retention = backup storage cost driver.

### 2b. gcloud route (equivalent; run by whoever Youssef authorizes)

Prerequisites: `gcloud` installed and authenticated as an account with
Firestore admin on the project, Blaze already enabled.

```bash
# Set the project once (use the real Firebase/GCP project id).
gcloud config set project <PROJECT_ID>

# Create a daily backup schedule with 7-day retention.
gcloud firestore backups schedules create \
  --database='(default)' \
  --recurrence=daily \
  --retention=7d

# Verify the schedule exists.
gcloud firestore backups schedules list --database='(default)'

# List backups once the first one lands.
gcloud firestore backups list --location=<DATABASE_LOCATION>
```

Notes:

- `<DATABASE_LOCATION>` is the Firestore database location (e.g. the
  region chosen at project creation); check it in Firebase console →
  Firestore → database details rather than guessing.
- Weekly alternative: `--recurrence=weekly --day-of-week=SUNDAY`
  (adjust the day to taste). Do not create both daily and weekly schedules
  unless the retention story is deliberate — each schedule bills storage.
- Changing retention later: `gcloud firestore backups schedules update`
  (check `gcloud firestore backups schedules update --help` for the exact
  flags on the installed version before running anything).

## 3. Restore drill (do this once before trusting backups, then quarterly)

Goal: prove a backup restores into a **new** database and the app data is
sane, without ever touching production data during the drill.

1. **Pick a backup.** List backups (console Backups tab, or
   `gcloud firestore backups list --location=<DATABASE_LOCATION>`) and note
   the backup resource name/id and its timestamp.
2. **Restore to a new database** — never over `(default)`:
   - Console: Backups → select backup → **Restore** → choose **new
     database** → name it e.g. `restore-drill-YYYYMMDD`.
   - Or CLI:
     ```bash
     gcloud firestore databases restore \
       --source-backup=<BACKUP_RESOURCE_NAME> \
       --destination-database='restore-drill-YYYYMMDD'
     ```
     (Confirm flag spelling with `gcloud firestore databases restore
     --help` on the installed version first.)
3. **Wait for completion.** Restore time scales with database size; record
   how long it took — that number is the real recovery-time estimate.
4. **Verify the restored data** (read-only checks):
   - Collection list matches production's expected collections.
   - Spot-check known documents: a test user profile, coin balance fields,
     a pool-related document. Values should match production as of the
     backup timestamp (not as of now — differences after the backup time
     are expected and correct).
   - Document counts per major collection are in the right ballpark.
   - Security rules / indexes: confirm what did and did not come across
     with the restore, and note anything that must be redeployed manually
     (`firestore.rules`, `firestore.indexes.json` live in this repo).
5. **Record the drill**: date, backup id, restore duration, checks passed,
   surprises. Put it in the team notes, not just in chat.
6. **Delete the drill database** after verification so it stops billing
   storage: console → Firestore → select the drill database → delete
   (type the database id to confirm). **[Youssef]** if deletion rights are
   owner-only. Never delete `(default)` — double-check the database id on
   screen before confirming.
7. **Cutover plan (real incident only, not the drill):** if production data
   is ever lost/corrupted, restore to a new database as above, verify, then
   point the app at it. Note the hard part honestly: the Flutter client and
   any server config reference the database id, so cutover means a config
   change + app update/redeploy and a window where writes must be paused or
   reconciled. There is no zero-downtime flip today; plan the maintenance
   window instead of pretending otherwise.

## 4. Billing guardrails

### 4a. GCP / Firebase budget alerts **[Youssef]**

Set these the same day Blaze is enabled — ideally minutes before.

1. Google Cloud console → **Billing** → select the billing account linked
   to the Kivoo project.
2. **Budgets & alerts** → **Create budget**.
3. Scope: the Kivoo project only (not the whole billing account, if other
   projects share it).
4. Amount: a monthly figure Youssef is comfortable being surprised by
   *never* — start low (the point of the first budget is to learn the real
   run-rate, then raise it deliberately).
5. Alert thresholds: **50% / 90% / 100%** of budget, email to Youssef.
   Add a forecasted-spend alert if offered.
6. Save, then send/confirm a test notification path (check spam folder;
   an alert nobody receives is not an alert).

Reality check to state out loud: **budget alerts notify; they do not cap
spending.** Google does not hard-stop Firestore at a budget. The real
protection is alerts + query discipline + quotas (Section 5) + someone
actually reading the alert.

### 4b. Railway usage limits and alerts **[Youssef]**

Mega_Server runs on Railway (project "endearing-vision", service
Mega_Server; free plan, ~$0.08 usage at last record; serverless
scale-to-zero **on** by Youssef's 2026-12-03 decision).

1. Railway dashboard → account/workspace **Settings → Billing / Usage**.
2. Review current usage and set a **spending/usage limit** if the plan
   offers one; if the free plan only hard-stops at its included credit,
   note that behaviour explicitly (service stops vs. overage bills).
3. Enable usage alert emails at thresholds Railway offers (e.g. 50/80/100%
   of included credit or of a set limit).
4. Per-service: open Mega_Server → **Settings** → confirm resource limits
   (CPU/memory) are deliberate, and note the current replica count (**1** —
   see the single-process risk in `SCALE-REPORT.md`).
5. Revisit scale-to-zero with load-test numbers: at sustained 100x traffic
   the service never sleeps, so budget for always-on compute; at today's
   traffic, cold-start latency after idle is the trade-off Youssef already
   accepted. Do not flip the setting without his word.

### 4c. GitHub Actions storage (recorded, not acted on)

Storage is **2/2 GB (100%)**, $0 billed, $0 spending limit, 63 old runs
remaining. At 100%, new artifact/cache uploads can fail. Deleting the 63
runs is **Youssef's pending decision** — this runbook records the state;
it does not authorize deletion.

## 5. Quotas to know before 100x

Check current values in the consoles (they change; do not trust memory):

| Quota | Where to check | Why it matters at 100x |
|---|---|---|
| Firestore reads/writes/deletes per day (Spark) → billed ops (Blaze) | Firebase console → Firestore → Usage; GCP → IAM & Admin → Quotas | Spark caps become hard failures; Blaze removes caps but every op bills |
| Firestore document size (1 MiB hard limit) | Firestore docs / console | Fat docs + base64 avatars hit this ceiling (see `SCALE-REPORT.md` Risk 8) |
| Firestore concurrent connections / listeners | GCP quotas | 100x clients × listeners per screen |
| Firebase Auth users / sign-ins per hour | Firebase console → Authentication | Login storms, guest-account creation rate |
| Hosting storage + egress | Firebase console → Hosting → Usage | Web bundle + assets × first loads (Risk 9) |
| Cloud Functions invocations / concurrency (if used) | GCP → Cloud Functions | Blaze-gated scaling; cold starts |
| Railway included credit / resource limits | Railway → Usage | Single-process ceiling + always-on cost flip |
| GitHub Actions storage (2 GB) | GitHub → Settings → Billing / Actions | Already at 100%; see 4c |

Quota **increases** are account actions: **[Youssef]** requests them in the
GCP console (IAM & Admin → Quotas → select quota → Edit) with a justification;
approval is Google's, not instant — request before the launch that needs
them, not during the outage.

## 6. Checklist (copy into the launch plan)

- [ ] **[Youssef]** Blaze decision made; budget alerts set (50/90/100%).
- [ ] Daily backup schedule created; first backup completed; size recorded.
- [ ] Restore drill done into a throwaway database; duration + checks
      recorded; drill database deleted.
- [ ] **[Youssef]** Railway usage limit/alerts reviewed; scale-to-zero
      decision re-confirmed with numbers.
- [ ] Quotas reviewed against the 100x estimate; increases requested early.
- [ ] GitHub Actions 63-run deletion: still Youssef's call — untouched
      until he says so.
