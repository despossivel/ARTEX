---
name: subdomain-takeover
description: Invoke this skill after subdomain enumeration on an in-scope domain turns up hosts with dangling DNS records (CNAME/A/NS pointing at a de-provisioned cloud/SaaS resource) to verify which are actually claimable — confirming the takeover signal non-destructively, without registering or claiming the resource.
---

# subdomain-takeover: verify dangling DNS that points at unclaimed resources

A subdomain takeover happens when an in-scope name still points (CNAME/ALIAS/NS) at a
third-party resource that no longer exists, so anyone who registers that resource serves content
on the victim's domain. This skill **verifies** the condition from its fingerprint; it never
claims the resource.

## Boundaries (read first)

- **Authorized, in-scope target only.** Only verify names inside the authorized scope
  ([[scope-pivot-recon]]). A dangling name outside scope is intel only.
- **Never claim the resource.** Do **not** register the S3 bucket / Heroku app / GitHub Pages
  repo / Azure resource the record points to. Registering it to "prove" takeover is a
  state-changing action on third-party infrastructure and is out of bounds. The fingerprint +
  the unresolved backend is the proof.
- **Non-destructive.** Read-only DNS + HTTP.

## Step 1 — Get the candidate set

Enumerate with [[bbot-recon]] / ARTEX `subfinder`+`dnsx`, then resolve each and keep the ones
whose records point at a **third-party provider**:

```sh
px host staging.smgeo.com.br          # follow the CNAME chain, remote DNS via the proxy
curl -sS -o /dev/null -w '%{remote_ip}\n' --max-time 10 https://staging.smgeo.com.br/
```

Look for CNAMEs to: `*.s3.amazonaws.com`, `*.cloudfront.net`, `*.herokuapp.com`,
`*.github.io`, `*.azurewebsites.net` / `*.cloudapp.net` / `*.trafficmanager.net`,
`*.fastly.net`, `*.pantheonsite.io`, `*.zendesk.com`, `*.readthedocs.io`, `*.surge.sh`,
`*.netlify.app`, `*.wpengine.com`; or NS records delegated to a zone that no longer exists.

## Step 2 — Confirm the record dangles AND the backend is unclaimed

Both must hold. A live CNAME serving the app is **not** a takeover.

```sh
# 1) the CNAME resolves to a provider host, but the provider returns "not found" / no such bucket
curl -sSk -D - --max-time 12 "https://staging.smgeo.com.br/"
# 2) the provider's specific fingerprint in the body/headers:
#    S3  -> "NoSuchBucket"            CloudFront -> "The request could not be satisfied" (no dist)
#    Heroku -> "No such app"          GitHub Pages -> "There isn't a GitHub Pages site here"
#    Azure -> "404 Web Site not found"  Fastly -> "Fastly error: unknown domain"
```

Cross-check the provider's own takeover criteria (some, like modern S3/GitHub, require the target
zone/bucket to be genuinely claimable — verify the provider currently treats it as unregistered,
not merely a 404). Match the record, the provider 404 fingerprint, and the "claimable" condition
before calling it.

## Step 3 — Rule out false positives

- A 404 from the **app itself** (app-shaped error, app cookies) is not a takeover.
- Some providers bind the resource to the original account's zone verification — note when
  takeover is *blocked by provider policy* so it is a fact, not a finding.
- NS takeovers: confirm the delegated nameservers are registrable and authoritative-NXDOMAIN, not
  just slow.

## Write-back

- **Finding** (`report_finding`): a verified claimable dangling record — the subdomain, the full
  CNAME/NS chain, the provider 404 fingerprint, and why it is claimable, with impact ("dangling
  CNAME to deprovisioned S3 bucket `…`; claimable → content/cookie hijack on in-scope host").
  Proof basis `executed-live`. **State explicitly that the resource was not claimed.** See
  [[finding-evidence]].
- **Fact** (`record_fact`): dangling-looking records that are **not** claimable (provider policy
  blocks it) with the reason; and candidates pending confirmation. Source `target_response`.
- **Assets** (`insert_assets`): each verified host with its dangling backend recorded.
- Tag with [[mitre-attack-mapping]] — T1584.001 *Compromise Infrastructure: Domains* /
  *Acquire Infrastructure*, and T1190 for the resulting app-level impact.
