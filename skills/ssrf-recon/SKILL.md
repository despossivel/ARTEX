---
name: ssrf-recon
description: Invoke this skill when a request parameter, header or body field makes the server fetch a URL or host it is given (url, uri, callback, webhook, image/imageUrl, proxy, import, feed, redirect, next, dest, fetch, xml/svg/pdf render, link preview) — to test for Server-Side Request Forgery: whether the server will reach internal hosts, the cloud metadata service, or an out-of-band canary. Non-destructive, in-scope, reachability-proof only.
---

# ssrf-recon: find and prove Server-Side Request Forgery

When the server fetches a URL the client controls, you may be able to make it reach things the
client cannot: `localhost`, internal services, the cloud metadata endpoint, or an out-of-band host
you control. The win is **proving reachability** of an internal/sensitive target — not pillaging it.

## Boundaries

- **In scope only.** Point probes at the target's own infrastructure and at an **in-scope** OOB
  canary you were given. Never use the target's SSRF to attack a third party.
- **Reachability is the finding.** If you reach the cloud metadata service (`169.254.169.254`), stop
  at proving the response comes back — do **not** pull IAM credentials/tokens or use them. Likewise
  for internal services: one request that proves reach, no data exfiltration, no lateral actions.
- **Non-destructive.** `GET`/`HEAD`-style fetches, no writes to internal endpoints, no port floods.
  Note DNS-rebinding / filter-bypass vectors as leads; do not weaponize them into a pivot.

## Step 1 — Find the fetch sinks

Enter from [[api-recon]] / [[graphql-recon]]. Flag params/fields/headers that take a URL or host:
`url, uri, u, link, src, img, image, imageUrl, callback, webhook, redirect, next, return, dest,
continue, proxy, fetch, import, feed, rss, target, to, out, view, domain, host` — plus renderers
(HTML→PDF, SVG, image resize, link-preview/unfurl) and headers like `X-Forwarded-Host`, `Referer`.

## Step 2 — Out-of-band canary (cleanest proof)

Point the sink at an in-scope OOB listener you control and watch for the hit (DNS and/or HTTP):
```sh
# e.g. param that fetches a URL
curl -sS --max-time 15 "https://<in-scope-host>/fetch?url=http://<your-canary-host>/ssrf-$(date +%s)"
```
A DNS/HTTP callback from the **server's** egress IP = confirmed SSRF. If you have no OOB infra, use
response-based inference (Step 3).

## Step 3 — Internal & metadata reachability

One probe each; read status/size/timing differences vs. a known-bad host:
```sh
for t in http://127.0.0.1/ http://localhost/ http://169.254.169.254/latest/meta-data/ \
         http://metadata.google.internal/computeMetadata/v1/ ; do
  echo "== $t =="; curl -sS --max-time 10 "https://<in-scope-host>/fetch?url=$t" -w '\n[%{http_code}] %{size_download}b\n'
done
```
A `200` / internal banner / metadata index returned = SSRF into internal space (**finding**). For
GCP metadata note it needs `Metadata-Flavor: Google` — only test if the sink forwards headers;
**do not** read the token/credential paths.

## Step 4 — Blind SSRF & bypasses (leads, not pivots)

- Blind sinks: webhooks, PDF/SVG/image renderers, link-unfurlers — use the OOB canary; success is the
  callback alone.
- Filter bypass to record as a lead (do not exploit further): alternate encodings
  (`127.0.0.1` → `2130706433`, `0177.0.0.1`, `[::1]`, `127.1`), `@`-confusion
  (`http://expected@evil`), redirect-to-internal, DNS rebinding.

## Step 5 — Hand off

- Confirmed OOB callback, internal/metadata reachability, or a working bypass → **finding** via
  `record_fact` with the sink (param/endpoint) and one proving line (the callback or the internal
  response status), source = `target_response` + `tool_output`; redact any sensitive bytes.
- Internal hosts/ports revealed → feed [[scope-pivot-recon]]; if the reachable target is a cloud
  control plane or cluster, hand to [[cloud-k8s-audit]] (still no credential theft).
