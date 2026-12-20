# Pool wallet — server authority plan (2026-12-21)
Status: pool coins/cash are LOCAL (SharedPreferences). Local caps +
purchase-id idempotency landed as hardening, but a rooted/tampered
client can still edit local storage. This is acceptable only while
pool coins have no real-money cash-out and online pots are not
settled from this balance.
Full fix needs Youssef's decision (already open: mini-games coins):
A) Mega_Server wallet endpoints (Firebase ID token verified server
   side, balance in Firestore via Admin SDK / server DB, entry fee
   debited + pot credited by server only, IAP receipt verified
   server side before grant), or
B) Firebase Blaze + Cloud Functions callables (same, Google-hosted).
Until then: do not enable real-money coin packs for online play,
and treat local balance as display/play money.
