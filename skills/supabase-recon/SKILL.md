---
name: supabase-recon
description: Invoke this skill when a target uses Supabase — a *.supabase.co URL, a SUPABASE_URL / SUPABASE_ANON_KEY, a supabase-js client, or an anon JWT in the client bundle — to map its exposed PostgREST, Auth and Storage surface and test for Row Level Security (RLS) misconfigurations, public storage buckets, and open sign-up. Non-destructive and in-scope only.
---

# supabase-recon: map and test an exposed Supabase backend

Supabase ships the project URL and the **anon key** to the browser by design; all security then
rests on **Row Level Security (RLS)** policies on each table. A missing or too-permissive policy
turns the public anon key into a read primitive (sometimes write) over production data through the
PostgREST data API. On a modern web target this is one of the highest-ROI, lowest-noise findings.

## Boundaries

- **In scope only.** A `*.supabase.co` host is a managed third party — confirm the project is in the
  task scope before touching it. The link is that the target's own bundle embeds this project's URL +
  anon key; that makes the project part of the target's attack surface, not a licence to hit any
  Supabase instance.
- **The anon key is a lead.** Prove exposure with the **smallest possible read** — one row
  (`limit=1`). A row returned under the anon role is the finding; you do not need to pull the data.
- **Strictly non-destructive.** `GET`/`HEAD` and `select` only. Never `INSERT`/`UPDATE`/`DELETE`/
  upsert via PostgREST, never call RPCs with side effects, never complete real auth sign-ups
  (checking whether signup is *open* ≠ creating an account), never touch another tenant or project.
- **Redact in write-backs.** Prove the *class* of exposure (table, column names, row count), not the
  PII itself. Keep just enough to prove it.

## Step 1 — Confirm Supabase and capture the anon key

Enter from [[secrets-in-js]] (it already harvests the bundles). Signs of Supabase:

- `https://<project>.supabase.co`, or a self-hosted instance exposing `/rest/v1/` + `/auth/v1/`
- `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `createClient(` (the `supabase-js` client)
- the anon key is a JWT — decode its payload and confirm `"role":"anon"`:

```sh
# middle segment of the JWT, base64url-decoded
echo '<eyJ...anon.jwt...>' | cut -d. -f2 | tr '_-' '/+' | base64 -d 2>/dev/null; echo
```

Set these for the rest of the skill (all requests go through the task sandbox/egress proxy):

```sh
SB=https://<project>.supabase.co
ANON='<anon-jwt>'
H=(-H "apikey: $ANON" -H "Authorization: Bearer $ANON")
```

## Step 2 — Enumerate the data API (PostgREST)

The REST root returns the OpenAPI spec — the full list of anon-reachable tables/views/RPCs:

```sh
curl -sS --max-time 20 "$SB/rest/v1/" "${H[@]}" \
 | python3 -c 'import sys,json;d=json.load(sys.stdin);print("\n".join(sorted(d.get("definitions",{}))))'
```

## Step 3 — Test RLS (the finding)

For each interesting table, one minimal read:

```sh
curl -sS --max-time 15 "$SB/rest/v1/<table>?select=*&limit=1" "${H[@]}" -w '\n[%{http_code}]\n'
```

- **Rows returned** → RLS is off or too permissive: **data exposure via the public anon key**.
  Record it (table, column names, the fact that anon reads it) — redact the row contents.
- `[]` with `200` → reachable but RLS blocks rows (sound posture; record as a fact, not a finding).
- `401`/`403`/`404` → not anon-readable.

Get a row **count** without pulling data:

```sh
curl -sSI --max-time 15 "$SB/rest/v1/<table>?select=id&limit=1" "${H[@]}" \
  -H 'Prefer: count=exact' | grep -i content-range
```

## Step 4 — Storage buckets

```sh
curl -sS  --max-time 15 "$SB/storage/v1/bucket" "${H[@]}"                 # list buckets the anon role sees
curl -sSI --max-time 15 "$SB/storage/v1/object/public/<bucket>/" "${H[@]}"  # public object path
```

A public bucket exposing sensitive objects is a finding.

## Step 5 — Auth surface (probe, do not complete)

```sh
curl -sS --max-time 15 "$SB/auth/v1/settings" "${H[@]}"   # enabled providers; is signup open?
```

- `disable_signup:false` → open registration. Note it as surface; only exercise it if account
  creation is **explicitly** in scope, and then with a clearly-marked test identity.
- Do not enumerate users, brute-force, or run OTP/recovery flows.

## Step 6 — Hand off

- Anon-readable tables, any writable surface, or public buckets → **finding** via `record_fact` with
  one proving (redacted) evidence line; source = `target_response`.
- New hosts/endpoints (edge functions at `/functions/v1/<name>`, internal URLs in the OpenAPI spec)
  → feed [[api-recon]] and [[scope-pivot-recon]].
