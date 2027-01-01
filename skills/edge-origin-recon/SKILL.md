---
name: edge-origin-recon
description: Invoke this skill when an in-scope host sits behind a CDN/WAF/edge (uniform 403/5xx, a Google Front End / Cloudflare / Akamai / Fastly / CloudFront signature, or an edge-provider TLS issuer) and you need to identify the edge, characterize its block behavior, and safely discover the true origin without exploitation.
---

# edge-origin-recon: identify the edge, characterize the WAF, reach the origin

Many targets answer only through a CDN/WAF edge that returns a uniform block (commonly `403`
or `502`) regardless of path or method. The edge is not the application — getting an accurate
picture means (1) naming the edge, (2) mapping exactly what the edge blocks vs. forwards, and
(3) locating the real origin so the app surface can be reconnoitred. This is **reconnaissance
only**: you map and reach, you do not exploit.

---

## Boundaries (read first — violating them is going out of scope)

| Allowed | Prohibited |
|---|---|
| Passive and light active fingerprinting of in-scope hosts | DoS, volumetric scanning, WAF-evasion payloads carrying an actual attack (SQLi/XSS/RCE) |
| Header/Host/path variation to observe how the edge routes | Submitting exploit payloads "to test the WAF"; that is the exploitation phase, not this skill |
| Testing a candidate origin IP with the in-scope Host header | Hitting an origin IP whose hostname is **out of scope**, or pivoting to a neighbour you were not authorized for |
| Querying passive sources for in-scope names only | Mass-harvesting third-party data about unrelated orgs |

Address targets by **hostname** (the egress proxy enforces scope by domain; a raw IP is
denied). Route raw TCP tools through `px` (see [[socks-egress-recon]]); `curl`/`wget` use the
proxy directly. Record the decision to run (or not run) active checks as a fact.

---

## Phase 1 — Name the edge

Collect, from the apex and one deep path, the signals that identify the edge:

```sh
curl -sSk -D - -o /dev/null --max-time 15 https://<in-scope-host>/           # headers + status
curl -sSk -D - -o /dev/null --max-time 15 https://<in-scope-host>/robots.txt # does any path differ?
```

Read these tells:
- **Response headers** — `Server:` / `Via:` / `X-Cache` / `CF-RAY` (Cloudflare) / `X-Amz-Cf-Id`
  (CloudFront) / `X-Served-By`+`X-Fastly` (Fastly) / `Server: AkamaiGHost` / `Via: 1.1 google`
  or `Server: Google Frontend`/GFE (Google Cloud Load Balancer).
- **TLS issuer / leaf cert** (see [[tls-cert-ct-recon]]) — *Google Trust Services* → GCP;
  *Amazon* → AWS/CloudFront; *Cloudflare Inc* → Cloudflare. The issuer org is a strong edge tell.
- **Protocol support** — `HTTP/3 (h3)` advertised via `alt-svc`, HTTP/2, TLS 1.3 all hint at a
  modern managed edge.
- **Block-page body** — a short, static, provider-branded error body that is identical across
  paths is the edge talking, not the app.

Write one fact: the edge/provider, the evidence line (the exact header or issuer), and
confidence. Register the apex as a `service` asset with the `technologies` you confirmed.

## Phase 2 — Characterize the block (status matrix)

Find where the edge's behavior is **not** uniform — those cracks point at the backend:

```sh
for p in "/" "/app" "/api" "/static/" "/%2e%2e" "/.%2e/" "//" "/;/" "/%2f"; do
  code=$(curl -sSk -o /dev/null -w '%{http_code}' --max-time 12 "https://<in-scope-host>$p")
  echo "$code  $p"
done
```

Also vary **method** (`-X OPTIONS/HEAD/POST`), **Host** (`-H 'Host: other-in-scope'`), and
**client-IP headers** (`-H 'X-Forwarded-For: 127.0.0.1'`, `X-Real-IP`, `True-Client-IP`).
Any path/method/header that yields a different status (e.g. a `302`/`200`/`404` among a sea of
`403`) means the request reached a different component — often the real backend behind the edge.
A path-normalization difference (e.g. `/%2e%2e` → `302`) frequently reveals the backend stack
(a Spring/Tomcat, nginx, IIS signature in the redirect target or error).

Record a single fact consolidating the matrix: which inputs changed the response, the one or
two most-proving output lines verbatim, and what backend it implies.

## Phase 3 — Discover the origin

Goal: an IP (or un-proxied hostname) that serves the app **directly**, so the app surface can
be reconnoitred past the edge. Stay in scope.

1. **Subdomains that are not proxied.** Feed the names from the TLS SANs ([[tls-cert-ct-recon]])
   and [[scope-pivot-recon]] into resolution and compare each resolved IP's provider to the
   apex's edge. A subdomain whose IP is **not** in the edge's range may be the origin.
   ```sh
   px host staging.<in-scope-host> ; px host api.<in-scope-host> ; px host direct.<in-scope-host>
   ```
2. **Non-A records.** `MX`, `TXT`, old `A`/`AAAA` often expose origin infrastructure the proxy
   never fronted. (DNS: see the egress notes — use the resolution tools your runtime provides,
   addressing by name.)
3. **Candidate-IP + Host header.** For an in-scope candidate IP you discovered, confirm whether
   it serves the app directly by sending the in-scope Host:
   ```sh
   curl -sSk -D - -o /dev/null --max-time 12 --resolve <in-scope-host>:443:<candidate_ip> https://<in-scope-host>/
   ```
   A response that differs from the edge block (real app content, a different `Server`, a cert
   without the edge issuer) means you reached an origin. Only test candidates whose hostname is
   in scope.
4. **Confirm reachability of ports on the origin** with `px nmap -sT -Pn <origin-hostname>`.

## Write-back

- **Assets** (`insert_assets`): each resolved origin IP / un-proxied subdomain; the apex and
  backend `service` with confirmed `technologies`.
- **Facts** (`record_fact`): the edge identity (source=`tool_output`/`target_response`), the
  block matrix, and any origin-exposure evidence. Source each one; mark observed vs inferred.
- **Finding** (`report_finding`): only if reaching the origin directly actually exposes
  protected content or bypasses a control the edge was enforcing — with the request/response
  proving it end to end. "The origin IP is reachable" alone is a fact, not a finding.

Map what you did to ATT&CK with [[mitre-attack-mapping]] (typically T1590 *Gather Victim
Network Information* and T1595 *Active Scanning* during recon; a working edge bypass that
reaches protected app surface trends toward T1190 *Exploit Public-Facing Application*).
