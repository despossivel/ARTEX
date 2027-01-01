---
name: auth-bypass-playbook
description: Invoke this skill to test authentication and authorization controls on an in-scope web app for bypass — IDOR/BOLA, broken function-level access control, forced browsing to protected routes, JWT and session flaws, and password-reset / OAuth-SSO logic issues — proving each on your own objects first, then confirming cross-entity reach within strict, reversible bounds.
---

# auth-bypass-playbook: break authN/authZ with bounded, reproducible proof

Access-control flaws are the top web-app finding class: the app authenticates you, then fails to
check *what* you are allowed to do or see. This playbook tests those controls methodically and
proves them to the platform's evidence bar, without trashing the target.

## Boundaries (the testing contract — non-negotiable)

- In-scope app only; confirm RoE allows authenticated testing.
- **Prove the mechanism on your own object/account first.** Then confirm cross-entity reach on
  **at most three** non-owned objects, with the smallest request that demonstrates the boundary.
- Prefer **read** proofs; for a state-changing control, use reversible values, restore originals,
  and record **every touched object ID** in the evidence.
- Low-value oracles alone (username enumeration, timing) are facts, not findings, unless they
  chain into takeover or mass exposure (see [[mitre-attack-mapping]] priority discipline).

## Prerequisites

Map the auth surface first with [[api-recon]] (routes, methods, parameters, which endpoints
require which role) and mine [[secrets-in-js]] for tokens/JWTs/roles baked into the client. Know
the object-reference shapes (ids, uuids, slugs) and the role model before testing.

## Test matrix

**1. IDOR / BOLA (object-level authz).** For every endpoint keyed by an object reference, swap
your id for another in-scope object's id (sequential, uuid you obtained, or a teammate account's).
A `200` with *another* entity's data = broken object-level authz.
```sh
curl -sSk -D - --max-time 12 -H "Authorization: Bearer $MY_TOKEN" https://<in-scope-host>/api/orders/1001
curl -sSk -D - --max-time 12 -H "Authorization: Bearer $MY_TOKEN" https://<in-scope-host>/api/orders/1002  # not mine
```

**2. Broken function-level access control / forced browsing.** Call admin/privileged endpoints
with a low-priv (or no) token; try hidden methods (`PUT`/`DELETE`/`PATCH`) the UI never exposes.

**3. JWT flaws.** Decode the token (`echo <jwt>|cut -d. -f2|base64 -d`). Test:
- `alg:none` (strip the signature), `HS256`↔`RS256` confusion (sign with the public key as HMAC
  secret), weak HMAC secret (crack offline), `kid` path-traversal/SQLi, unverified `exp`.
- Tamper a claim (`role`, `tenant`, `sub`) and see if the server honours it.

**4. Session / cookie.** Session fixation, missing rotation on privilege change, predictable
tokens, cookie scope/flags that allow reuse across the boundary.

**5. Password reset / OTP / MFA logic.** Reset-token predictability or reuse, host-header
poisoning of reset links, OTP brute bounds, response differences that leak validity, MFA that can
be skipped by replaying the pre-MFA step.

**6. OAuth / SSO.** `redirect_uri` validation gaps, missing or replayable `state` (CSRF),
authorization-code reuse, `id_token` audience/issuer not checked.

## Write-back

- **Finding** (`report_finding`): a confirmed bypass — the request(s)/response(s), the measured
  impact as a number with its denominator ("read 3 of 3 probed non-owned orders; blocked: 0"),
  the proof basis `executed-live`, every touched object id, and the control that failed. Register
  distinct entry points / parameters / privilege levels as **separate** findings. See
  [[finding-evidence]].
- **Facts** (`record_fact`): negative results ("BOLA tested on orders/users/invoices across GET+PUT;
  object checks enforced; clean"), oracles, and partial leads for the planner. A precise negative
  is real work.
- Tag with [[mitre-attack-mapping]] — T1190 *Exploit Public-Facing Application*, T1078 *Valid
  Accounts* (when a bypass yields another identity), and T1548 when it escalates privilege.
