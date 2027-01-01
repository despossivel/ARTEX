---
name: cors-misconfig
description: Invoke this skill to test an in-scope web app's Cross-Origin Resource Sharing policy for misconfigurations that let an attacker-controlled origin read authenticated responses — reflected/null/weak-suffix origin trust combined with credentialed requests — proving the read is actually possible, not just that a header is permissive.
---

# cors-misconfig: prove a cross-origin read of authenticated data

A CORS bug matters only when a malicious origin can read a response that carries the victim's
data — which needs both a **trusted attacker origin** and `Access-Control-Allow-Credentials:
true` (or a response with no auth to protect, which is usually not a finding). This skill tests
the combination and proves the actual read condition, avoiding the classic false positive of "the
header is there."

## Boundaries (read first)

- **Authorized, in-scope target only.** Confirm RoE; record it.
- **Prove the read, not the header.** A permissive `Access-Control-Allow-Origin` on an endpoint
  that returns no sensitive/credentialed data is a fact, not a finding. The finding is: attacker
  origin + credentials + a response with the victim's data.
- **Non-destructive.** GET/read proofs; no cross-origin state change beyond demonstrating the
  boundary with your own object.

## Step 1 — Find credentialed, sensitive endpoints

Map with [[api-recon]]; target endpoints that return user data and rely on cookies or
`Authorization`. Know which use cookie auth (the dangerous case for `ACAC:true`).

## Step 2 — Probe origin-reflection variants

Send an `Origin` header and read what comes back. Test each class (one at a time):

```sh
# reflected arbitrary origin + credentials allowed  => exploitable
curl -sSk -D - -o /dev/null --max-time 12 -H "Origin: https://evil.example" \
  "https://smgeo.com.br/api/me"
# null origin (sandboxed iframe / data: can send it)
curl -sSk -D - -o /dev/null --max-time 12 -H "Origin: null" "https://smgeo.com.br/api/me"
# weak suffix/prefix matching
curl -sSk -D - -o /dev/null --max-time 12 -H "Origin: https://smgeo.com.br.evil.example" \
  "https://smgeo.com.br/api/me"
curl -sSk -D - -o /dev/null --max-time 12 -H "Origin: https://evilsmgeo.com.br" \
  "https://smgeo.com.br/api/me"
# trusted-subdomain reuse: if *.smgeo.com.br is trusted and one subdomain has XSS → chain
```

Inspect the response headers: the finding condition is
`Access-Control-Allow-Origin: <your attacker origin>` **and**
`Access-Control-Allow-Credentials: true`. `ACAO: *` cannot be combined with credentials by
browsers, so `*` alone on public data is usually not exploitable — say so rather than flag it.

## Step 3 — Prove the authenticated read

With a session you own, confirm the reflected-origin response actually carries your
authenticated data (so a real attacker origin would read a victim's). Capture the request with
`Origin:` + your cookie and the response body proving the data crossed.

## Write-back

- **Finding** (`report_finding`): the exploitable misconfig — the endpoint, the origin variant
  that was trusted (reflected/null/suffix), the `ACAO`+`ACAC` evidence headers, and a captured
  authenticated response proving readable data, with impact ("any origin + credentials can read
  `/api/me`; account data exposed cross-site"). Proof basis `executed-live`. See
  [[finding-evidence]].
- **Fact** (`record_fact`): permissive-but-not-exploitable cases (`ACAO:*` on public data,
  reflection without `ACAC`), and which origin variants were rejected — so the result is not
  re-flagged. Source `target_response`.
- Tag with [[mitre-attack-mapping]] — T1190 *Exploit Public-Facing Application*; T1539 *Steal Web
  Session Cookie* when the read yields session/credential data.
