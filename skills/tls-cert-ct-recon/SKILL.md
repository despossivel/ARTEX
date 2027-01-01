---
name: tls-cert-ct-recon
description: Invoke this skill to recon an in-scope host's TLS certificate and certificate-transparency footprint — extract SANs, issuer, organization and validity to infer the hosting/edge provider and discover additional in-scope hostnames — without aggressive probing, and while respecting that third-party CT sources may be out of scope.
---

# tls-cert-ct-recon: certificates as a passive map of infrastructure

A target's TLS certificate is handed to you on every HTTPS connection and is one of the richest,
lowest-noise recon sources: its **SANs** list other hostnames the operator put on the same cert,
its **issuer** names the provider, and its **Organization/OU** ties the asset to a company. This
skill turns the cert (and, where allowed, CT logs) into in-scope hostnames and provider
attribution — passively.

## Scope note (read first)

- Reading the cert the **in-scope target itself** presents on its TLS handshake is passive and
  in scope — prefer this.
- Public **CT-log aggregators** (crt.sh, censys, etc.) are *third-party services*; a direct
  request to them egresses to an out-of-scope host and the proxy will **deny** it. Only query a
  CT source if it is explicitly in scope or reachable through an ARTEX tool that is authorized
  for it. Otherwise rely on the SANs from the live cert, which are always legitimate.
- Treat any hostname you learn as a **candidate**: only add it as a target/asset if it is inside
  the authorized scope.

## Step 1 — Pull the live leaf certificate

```sh
# Full cert incl. SAN list, issuer, org, validity (openssl if present):
printf '' | openssl s_client -connect <in-scope-host>:443 -servername <in-scope-host> 2>/dev/null \
  | openssl x509 -noout -issuer -subject -ext subjectAltName -dates 2>/dev/null

# Fallback with python (no openssl CLI needed), through the egress proxy env:
python3 - <<'PY'
import ssl, socket, os, urllib.request
# curl already proxies; for a raw TLS peek use the proxy's CONNECT if set, else direct name.
ctx = ssl.create_default_context()
with socket.create_connection(("<in-scope-host>", 443), timeout=12) as s:
    with ctx.wrap_socket(s, server_hostname="<in-scope-host>") as ss:
        c = ss.getpeercert()
        print("issuer:", dict(x[0] for x in c.get("issuer", [])))
        print("subject:", dict(x[0] for x in c.get("subject", [])))
        print("notAfter:", c.get("notAfter"))
        print("SAN:", [v for t,v in c.get("subjectAltName", []) if t=="DNS"])
PY
```

If a raw socket cannot leave the sandbox, read the cert fields `curl` already fetched:
`curl -vsSk --max-time 12 https://<in-scope-host>/ 2>&1 | grep -iE 'subject:|issuer:|SAN|expire'`.

## Step 2 — Read the tells

- **Issuer organization → provider.** *Google Trust Services* → Google Cloud; *Amazon* →
  AWS/CloudFront; *Cloudflare, Inc.* → Cloudflare; *Let's Encrypt*/*ZeroSSL* → self-managed or a
  smaller host (origin candidate). The issuer corroborates the edge you named in
  [[edge-origin-recon]].
- **Subject Organization / OU** → the owning company; use it to confirm an asset belongs to the
  engagement.
- **SAN list** → every DNS name on the cert. Cross-check each against the authorized scope; the
  in-scope ones are new recon targets, feed them to [[scope-pivot-recon]].
- **Validity / serial / fingerprint** → use the serial or SHA-256 fingerprint to prove two hosts
  share one certificate (strong "same operator" evidence).
- **Wildcard SAN** (`*.<in-scope-host>`) → subdomains exist to be enumerated even if not listed.

## Write-back

- **Assets** (`insert_assets`): each **in-scope** SAN hostname; the `service` asset's cert
  metadata (issuer, org) under `technologies`/`extra`.
- **Facts** (`record_fact`): provider attribution from the issuer, the owning org from the
  subject, and cert-sharing correlations (by serial/fingerprint) — source=`target_response`
  (the cert came from the target's own handshake), confidence=observed.
- Out-of-scope SANs: record as an `inference`/`third_party_intel` fact labelled **out of scope**,
  do not target them.

Classify with [[mitre-attack-mapping]] — T1596.003 *Search Open Technical Databases: Digital
Certificates* and T1590.005 *Gather Victim Network Information: IP/DNS* when SANs yield hosts.
