---
name: firebase-recon
description: Invoke this skill when a target embeds Google Firebase / GCP config in its client (an apiKey + authDomain + projectId blob, a *.firebaseio.com or *.firebasestorage.app / *.appspot.com host, or the firebase-js SDK) to test for open Realtime Database reads, world-readable Firestore, public Storage buckets, and anonymous sign-in. Non-destructive and in-scope only.
---

# firebase-recon: test an exposed Firebase / GCP backend

Firebase ships its web config to the browser by design; the `apiKey` is an identifier, not a
secret. Security rests on **Security Rules**. Default-open or misconfigured rules expose the
Realtime Database, Firestore and Storage to the public web client — a classic high-ROI finding.

## Boundaries

- **In scope only.** The Firebase project is in scope because the target's own bundle embeds it.
  Confirm before touching; do not hit arbitrary `*.firebaseio.com` hosts.
- **Read-only, minimal.** `GET`/`HEAD` only, `shallow=true` / small `limitTo*` to prove access
  without pulling data. Never write to the DB/Storage, never delete, never create real users
  (checking whether anonymous auth is *enabled* ≠ keeping sessions), never touch another project.
- **Redact** in write-backs: prove the class of exposure (node/collection/bucket + that it is
  world-readable), not the data itself.

## Step 1 — Harvest the Firebase config

Enter from [[secrets-in-js]]. The config blob looks like:
```
apiKey, authDomain (<project>.firebaseapp.com), projectId, databaseURL
(https://<project>-default-rtdb.<region>.firebasedatabase.app or <project>.firebaseio.com),
storageBucket (<project>.appspot.com / <project>.firebasestorage.app), appId, messagingSenderId
```
```sh
PROJECT=<project>
RTDB=https://<project>-default-rtdb.<region>.firebasedatabase.app   # or https://<project>.firebaseio.com
BUCKET=<project>.appspot.com
APIKEY=<web-api-key>
```

## Step 2 — Realtime Database: open read?

```sh
# shallow keeps it to top-level keys; a 200 with data = world-readable DB (finding)
curl -sS --max-time 15 "$RTDB/.json?shallow=true" -w '\n[%{http_code}]\n'
```
- `200` with keys → **open Realtime Database** (data exposure). Drill one node shallow to scope it
  (`$RTDB/<node>.json?shallow=true`) — do not dump contents.
- `401`/`{"error":"Permission denied"}` → rules enforced (record as fact).

## Step 3 — Firestore: world-readable documents?

```sh
curl -sS --max-time 15 \
 "https://firestore.googleapis.com/v1/projects/$PROJECT/databases/(default)/documents/<collection>?pageSize=1"
```
A document returned without auth = open Firestore rules on that collection (finding).

## Step 4 — Storage bucket

```sh
curl -sSI --max-time 15 "https://firebasestorage.googleapis.com/v0/b/$BUCKET/o?maxResults=1"
curl -sSI --max-time 15 "https://storage.googleapis.com/$BUCKET/"   # GCS-style public listing
```
A listable bucket or reachable sensitive object = finding.

## Step 5 — Auth surface (probe, don't persist)

```sh
# is anonymous sign-up enabled? (Identity Toolkit) — observe the response, do not keep the token
curl -sS --max-time 15 -X POST \
 "https://identitytoolkit.googleapis.com/v1/accounts:signUp?key=$APIKEY" \
 -H 'Content-Type: application/json' --data '{"returnSecureToken":true}'
```
An `idToken` back = anonymous auth is open (note as surface; only exercise further if explicitly in
scope). Do not enumerate users or run password/reset flows.

## Step 6 — Hand off

- Open DB/Firestore/Storage or open anonymous auth → **finding** via `record_fact` + one redacted
  proving line; source = `target_response`.
- Sibling checks: if the same bundle also had a Supabase or generic API config, pivot to
  [[supabase-recon]] / [[api-recon]]; feed new hosts to [[scope-pivot-recon]].
