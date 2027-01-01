---
name: jwt-analysis
description: Invoke this skill when a JWT turns up (an eyJ… token in a client bundle, a response body, a Set-Cookie, or an Authorization header) to decode and audit it for signature-bypass and weak-secret flaws — alg=none, algorithm confusion (RS256→HS256), weak HMAC secrets, kid/jku/x5u injection, and dangerous claims/expiry. Offline analysis first; validate a forged token against an in-scope endpoint only minimally.
---

# jwt-analysis: audit a JSON Web Token

A JWT is only as strong as how the server verifies it. The classic breaks let you forge a valid
token: the server accepts `alg:none`, accepts an HMAC token signed with the public key
(RS256→HS256 confusion), or uses a guessable HMAC secret. Analysis is **offline** on a token you
already captured; any forged-token check is one minimal request to an in-scope endpoint.

## Boundaries

- **In scope only**, and only tokens captured from the in-scope target (via [[secrets-in-js]],
  responses, cookies). Never use a real user's live token to act as them beyond the single,
  non-destructive request that proves a forgery is accepted.
- Offline decode/crack never touches the target. When validating a forged token, send **one**
  read-only request to a low-impact authenticated endpoint; stop once accept/reject is known. No
  brute force against the live server, no privilege actions.
- A forged token the server accepts is the finding; redact the token's signature in write-backs.

## Step 1 — Decode header + payload

```sh
JWT='<eyJ...token...>'
for i in 1 2; do echo "$JWT" | cut -d. -f$i | tr '_-' '/+' | base64 -d 2>/dev/null; echo; done
```
Read: `alg`, `kid`/`jku`/`x5u` (header); `exp`, `iat`, `iss`, `aud`, `sub`, `role`/`scope`/`admin`
(payload). Flag a long/absent `exp`, a role/scope that looks escalatable, and any header URL claim.

## Step 2 — alg:none

Craft a token with header `{"alg":"none","typ":"JWT"}`, the same payload, and an empty signature
(`header.payload.`). Send it once to an in-scope authenticated endpoint; if it is accepted, the
server trusts unsigned tokens — **critical finding**.

## Step 3 — Weak HMAC secret (offline crack)

For an `HS256`/`HS*` token, try to recover the secret offline (no target traffic):
```sh
# if hashcat/john is available in the sandbox:
echo "$JWT" > /tmp/jwt.txt
hashcat -m 16500 /tmp/jwt.txt <wordlist> --quiet   # e.g. rockyou / a small curated list
```
A cracked secret lets you mint arbitrary tokens → **critical**. Prove it by signing a minimally
modified payload and one in-scope request; do not escalate further.

## Step 4 — Algorithm confusion (RS256 → HS256)

If the token is `RS256` and you can obtain the server's **public** key (JWKS at
`/.well-known/jwks.json`, `jku`, or a cert), test whether the server will verify an `HS256` token
signed with that public key as the HMAC secret. Acceptance = algorithm confusion (**critical**).

## Step 5 — kid / jku / x5u injection

If the header carries `kid`, `jku`, or `x5u`, test whether it is trusted unsafely: a `kid` that is
used in a file path or SQL lookup (path traversal / injection), or a `jku`/`x5u` that the server
will fetch from an attacker-controlled (but in-scope) location to load a key. One controlled probe;
note the sink.

## Step 6 — Hand off

- Any accepted forgery (none / weak secret / confusion / kid-jku abuse) or dangerous claim →
  **finding** via `record_fact` with the technique and one redacted proving line; source =
  `tool_output` (your crafted token) + `target_response` (the accept). Cross-link
  [[auth-bypass-playbook]] and [[api-security]].
