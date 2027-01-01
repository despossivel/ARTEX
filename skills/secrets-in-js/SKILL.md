---
name: secrets-in-js
description: Invoke this skill to hunt for leaked secrets and hidden attack surface in a web app's client-side assets — API keys, tokens, cloud credentials, Firebase/config blobs, private keys, and internal endpoints embedded in JavaScript bundles, source maps, and inline config — then validate them minimally against in-scope services.
---

# secrets-in-js: mine client-side assets for secrets and hidden endpoints

Single-page apps ship their config to the browser. JavaScript bundles, source maps and inline
config routinely leak API keys, cloud credentials, tokens, and the full list of back-end
endpoints — the highest-ROI, lowest-noise find on a modern web target. This skill harvests those
assets and extracts what matters.

## Boundaries

- In-scope assets only. A discovered key is a **lead**; validate it with the **smallest possible**
  in-scope, non-destructive request (one call that proves the key is live) — never run up usage,
  move data, or touch another tenant with it.
- A **live, privileged** key is a finding; an exposed-but-dead or low-value key is a fact. Redact
  the secret's middle in write-backs (keep enough to prove it, e.g. `AKIA…last4`).

## Step 1 — Harvest the client-side assets

Prefer the existing harvest pipeline — [[api-recon]]'s `harvest_static.py` / `runtime_harvest.js`
pull and index the JS for you. If harvesting by hand, collect the entry HTML, every `<script src>`,
the main/vendor bundles, any `*.map`, and config endpoints:
```sh
curl -sSk --max-time 15 https://<in-scope-host>/ | grep -oE 'src="[^"]+\.js[^"]*"' | sort -u
curl -sSk --max-time 15 https://<in-scope-host>/main.js -o /tmp/main.js   # repeat per bundle
curl -sSk --max-time 15 https://<in-scope-host>/main.js.map -o /tmp/main.js.map  # source map = original source
```

## Step 2 — Extract secrets and endpoints (regex sweep)

Run the pattern sweep over everything harvested:
```sh
grep -nREoiI \
 -e 'AKIA[0-9A-Z]{16}' \
 -e 'AIza[0-9A-Za-z_\-]{35}' \
 -e 'ghp_[0-9A-Za-z]{36}' -e 'xox[baprs]-[0-9A-Za-z-]{10,}' \
 -e 'sk_live_[0-9A-Za-z]{24,}' -e 'rk_live_[0-9A-Za-z]{24,}' \
 -e 'eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}' \
 -e '-----BEGIN [A-Z ]*PRIVATE KEY-----' \
 -e '(api[_-]?key|secret|token|passwd|password|authorization)["'\'' :=]{1,4}[A-Za-z0-9._\-]{12,}' \
 /tmp/ 2>/dev/null | head -80
```
Also look for, specifically:
- **Firebase / GCP config** blobs (`apiKey`, `authDomain`, `projectId`, `storageBucket`,
  `databaseURL`) — the storage bucket and DB URL are attack surface.
- **Internal / admin endpoints** and host names hardcoded in the bundle (feed to [[api-recon]]
  and [[scope-pivot-recon]]).
- **`sourceMappingURL`** / `.map` files → reconstruct original source (`npx source-map` or
  `px python3` with a tiny unpacker) to read comments, routes, and more keys.
- Commented-out code, feature flags, and `process.env.*` values baked into the build.

## Step 3 — Minimal validation (stay in scope, non-destructive)

- **AWS key** → one benign identity call (`sts:GetCallerIdentity`) proves it is live and whose it
  is; stop there.
- **Google API key** → one read against the API it is scoped to; note if it is unrestricted.
- **JWT** → decode the payload (`echo <jwt> | cut -d. -f2 | base64 -d`), read claims/roles/exp;
  test `alg:none` / weak-secret only under [[auth-bypass-playbook]] and its bounds.
- **Firebase** → check if the config permits unauthenticated reads of the DB/bucket (one HEAD/GET).

Never exceed a single, reversible, in-scope validation call per secret.

## Write-back

- **Finding** (`report_finding`): a live, exploitable secret — its exact location (file + line),
  the redacted value, the one validation request/response proving it works, and the measured
  impact (what the key can reach). Proof basis `executed-live`; see [[finding-evidence]].
- **Assets** (`insert_assets`): every endpoint/host/bucket discovered in the JS.
- **Facts** (`record_fact`): exposed-but-dead keys, config blobs, and the harvested endpoint
  inventory. Source = `target_response`.
- Tag with [[mitre-attack-mapping]] — T1552.001 *Unsecured Credentials: Credentials in Files* and
  T1596 *Search Open Technical Databases*; a working cloud key trends toward T1078 *Valid Accounts*.
