---
name: waf-bypass-tamper
description: Invoke this skill when an in-scope target is fronted by a WAF/CDN/edge that blocks probes with uniform 403/406/429 or challenge pages, and you need to get a legitimate-but-blocked test payload through to the origin — by reaching the origin directly, tuning request shape/encoding/timing, and confirming which layer (edge vs app) actually rejected the request. Detection and minimal bypass only, never flooding.
---

# waf-bypass-tamper: get past the edge to test the real app

A WAF in front of the app turns many true findings into false negatives: the payload never
reaches the code that is actually vulnerable. This skill distinguishes an **edge block** from an
**app response**, and finds the narrowest way through so the underlying control gets tested. It
does not attack the WAF and never relies on volume.

## Boundaries (read first)

- **Authorized, in-scope target only.** Direct-to-origin traffic stays inside the authorized
  scope ([[scope-pivot-recon]]); an origin IP that is not in scope is intel only, never a target.
- **Low and slow.** No rate-based or volumetric evasion. A bypass is a crafted *single* request,
  not a flood. Respect the target noise governor.
- **Stop at proof.** The finding is "control X is bypassable / reachable past the edge", shown
  with the minimal request pair (blocked vs. accepted). Do not weaponize beyond that.

## Step 1 — Attribute the block (edge or app?)

Never assume a 403 is the app. Fingerprint the rejecting layer with [[edge-origin-recon]]:

```sh
# Baseline vs. an obviously-malicious probe — compare status, Server, timing, body signature
curl -sSk -D - -o /dev/null --max-time 12 "https://smgeo.com.br/"
curl -sSk -D - -o /dev/null --max-time 12 "https://smgeo.com.br/?x=<script>alert(1)</script>"
```

A generic block page, a `Server`/`cf-ray`/`x-amz`/edge header, a 403 with no app cookie, or a
sub-50 ms rejection = the **edge** blocked it. The same request that reaches the origin returns an
app-shaped error = the app saw it. Record which signature means which.

## Step 2 — Reach the origin directly (highest-value bypass)

If recon found an in-scope origin hostname that is not on the edge, send the test there with a
spoofed `Host` so the app routes normally:

```sh
# origin.smgeo.com.br is in scope and answers off the edge → test the app directly
curl -sSk --resolve smgeo.com.br:443:ORIGIN_IP --max-time 15 "https://smgeo.com.br/protected"
px curl ...   # only for raw-TCP paths; plain curl already egresses via the proxy
```

Origin discovery: historical DNS / CT ([[tls-cert-ct-recon]]), SSRF-leaked egress IP
([[ssrf-cloud-metadata]]), favicon/cert correlation ([[scope-pivot-recon]]), or a subdomain that
shares the app but skips the WAF.

## Step 3 — Tamper the request shape (when you must go through the edge)

Apply one transformation at a time and keep the pair that flips blocked→accepted:

- **Encoding**: URL/double-URL, unicode/overlong UTF-8, HTML entities, mixed case, comment
  breakers (`/**/`, `%0a`), nullbytes where tolerated.
- **Parameter placement**: move the payload body↔query↔header↔JSON, parameter pollution
  (`id=1&id=payload`), array/nested JSON keys, `Content-Type` swap (`text/plain`,
  `application/json`, multipart).
- **HTTP layer**: alternate methods, header folding, chunked body, `X-Original-URL` /
  `X-Rewrite-URL` / path-normalization (`..;/`, `%2e%2e`, trailing dot) that the edge and app
  normalize differently — overlaps with [[http-smuggling-recon]] when the disagreement is structural.
- **Identity**: `X-Forwarded-For` / `X-Real-IP` trust, allow-listed user-agents, geo/ASN if the
  edge trusts client-supplied origin headers.

```sh
# example: same XSS probe, body+alt-content-type, single transform at a time
curl -sSk -D - --max-time 12 -X POST "https://smgeo.com.br/search" \
  -H 'Content-Type: application/json' --data-raw '{"q":"<svg/onload=alert(1)>"}'
```

## Step 4 — Confirm

Re-send the accepted variant and a clean control two or three times; a stable blocked/accepted
delta (not a flaky 429) is the proof. Then hand the working shape to the relevant exploit skill
([[auth-bypass-playbook]], [[api-security]], [[injection-sqlmap]]) so the underlying finding is
proven through the bypass.

## Write-back

- **Finding** (`report_finding`): a WAF bypass that exposes a real control — the minimal
  blocked-vs-accepted request pair, the single transform (or origin-direct path) that worked, the
  layer attribution, and the impact ("XSS filter on /search bypassed via JSON body; app reflects
  unescaped"). Proof basis `executed-live`. See [[finding-evidence]].
- **Fact** (`record_fact`): the edge vendor/fingerprint and what it blocks, transforms that did
  **not** work (so later workers skip them), and any in-scope origin path found. Source
  `target_response`.
- Tag with [[mitre-attack-mapping]] — T1190 *Exploit Public-Facing Application*, T1027
  *Obfuscated/Encoded* techniques for the tamper layer.
