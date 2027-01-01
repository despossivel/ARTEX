---
name: scope-pivot-recon
description: Invoke this skill when an engagement authorizes several related domains or an organization and the primary apex is hardened (behind a WAF/CDN) — to correlate the in-scope assets, find the less-protected secondary apps and subdomains, and pivot recon there, staying strictly inside the authorized scope.
---

# scope-pivot-recon: correlate in-scope assets and pivot to the soft surface

A hardened apex is rarely the whole attack surface. When the scope covers several domains or a
whole org, the fastest path to real findings is usually a **secondary** asset — a staging box,
an admin panel, a legacy app, an API host — that shares ownership with the apex but is not
behind the same edge. This skill correlates the authorized assets and pivots recon to the soft
ones. **Everything here stays inside the authorized scope**; a correlated host that is not in
scope is intel only, never a target.

## Step 0 — Establish the authorized set

Read the task scope (the engagement's authorized domains/CIDRs). Treat that list as the hard
boundary. Example engagement set: `<in-scope-host>`, `<related-host-1>`, `<related-host-2>`.
Record it as a fact so every later worker shares one source of truth.

## Step 1 — Correlate ownership (which assets belong together)

Build evidence that two assets are the same operator, so a finding on one is relevant to the
engagement:

- **Shared TLS certificate** — same SANs or same cert `Organization`/serial across hosts
  ([[tls-cert-ct-recon]]).
- **Favicon hash** — identical `favicon.ico` mmh3 hash is a strong "same app/brand" signal:
  ```sh
  curl -sSk --max-time 12 https://<in-scope-host>/favicon.ico | python3 -c 'import sys,mmh3,base64,codecs
b=sys.stdin.buffer.read(); print(mmh3.hash(codecs.encode(base64.encodebytes(b))))' 2>/dev/null || \
  curl -sSk --max-time 12 https://<in-scope-host>/favicon.ico | sha256sum
  ```
  (If `mmh3` is unavailable, compare `sha256` of the icon across hosts — identical bytes still
  prove reuse. ARTEX's httpx tool reports `favicon_mmh3` directly where available.)
- **IP neighbourhood** — resolve each in-scope host and compare the `/24` (C-segment) and the
  hosting provider/ASN. Hosts in the same block under the same org are related infrastructure.
- **Reused stack / analytics** — the same framework fingerprint, the same GA/GTM/analytics id,
  the same error page, the same auth provider across hosts.

## Step 2 — Expand each in-scope domain

For every authorized domain, enumerate subdomains and pick the ones that look **less fronted**
than the apex:

- Prefer breadth tools where available: `bbot-recon` (passive + active discovery) and ARTEX's
  `dnsx`/`subfinder`/`httpx` tooling for resolution and liveness. See [[bbot-recon]].
- Names worth prioritising **when in scope**: `staging.`, `dev.`, `test.`, `qa.`, `uat.`,
  `admin.`, `api.`, `legacy.`, `old.`, `beta.`, `internal.`, `vpn.`, `mail.`, `git.`, `jenkins.`.
- For each discovered host, check liveness and whether it is behind the **same** edge as the
  apex (compare `Server`/issuer per [[edge-origin-recon]]). A live subdomain that is **not** on
  the edge is the pivot target.

```sh
for h in admin api staging dev legacy; do
  echo "== $h.<in-scope-host> =="
  curl -sSk -D - -o /dev/null --max-time 10 "https://$h.<in-scope-host>/" 2>&1 | head -1
done
```

## Step 3 — Rank and hand off

Rank the correlated, in-scope, live assets by softness (no WAF > WAF), by sensitivity (admin/api
> marketing), and by novelty (a stack you have not covered yet). Hand the top ones to the
planner as new intents; do targeted recon on them with [[api-recon]], [[nuclei-scan]], or the
HTTP tools as appropriate.

## Write-back

- **Assets** (`insert_assets`): every in-scope subdomain/host/service discovered, with
  `root_domain`, `ip`, `open_ports`, `technologies`, and liveness `status_code`.
- **Facts** (`record_fact`): each correlation with its evidence (shared cert serial, identical
  favicon hash, same /24+ASN) and confidence; and a ranked shortlist of pivot targets. Source
  the evidence (`tool_output`/`target_response`).
- Keep out-of-scope correlations as `inference`/`third_party_intel` facts labelled clearly as
  **out of scope — intel only**; never register them as targets or scan them.

Tag the activity with [[mitre-attack-mapping]] — this is T1590 *Gather Victim Network
Information*, T1591 *Gather Victim Org Information*, and T1596 *Search Open Technical Databases*.
