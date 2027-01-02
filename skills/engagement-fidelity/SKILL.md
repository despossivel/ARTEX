---
name: engagement-fidelity
description: Invoke this skill when you are about to create anything the target will store or display — a test account, an uploaded file, a form submission, a comment/review/message, a profile, or a canary/marker token for reflection/SSRF/XSS/OOB probes — to choose target-plausible identifiers instead of obvious test giveaways (test/poc/artex/artex-test/...-0001), without impersonating real people or brands and while keeping every artifact traceable for cleanup.
---

# engagement-fidelity: make test artifacts look legitimate, stay cleanup-traceable

Obvious test markers (`artex-test-0001`, `poc@test.com`, `AAAA'"<>`) do two bad things: they make a
real finding look synthetic to the reviewer, and they teach the target's defenders to whitelist or
ignore your traffic — so the test no longer measures what a real attacker would hit. The identifier
discipline in your system prompt is the rule; this skill is the *how*. The hard constraints below are
non-negotiable.

## Hard constraints (do not cross)

- **Plausible, never impersonation.** Never use a real person's or a real third party's name, brand,
  logo, domain, or real credentials, and never register under someone else's identity. The artifact
  is still *the engagement's own* — it just is not labelled as a test.
- **In-scope and reversible only.** Fidelity never widens scope or the testing bounds. Prove the
  mechanism on your own object/account first; stay within the reversible, bounded testing contract
  (see [[auth-bypass-playbook]] and [[finding-evidence]]).
- **Everything you create is recorded.** For every account, uploaded file, or persisted record,
  `record_fact` its identifier and exact location so it can be removed at wrap-up. Looking
  legitimate must not make it unrecoverable.

## The one engagement marker (traceability)

Pick ONE low-visibility constant for the whole engagement — something a casual defender overlooks but
the team can grep for during teardown. Good carriers, roughly in order of preference:

1. A fixed value in a **custom request header** you add to your own traffic (e.g. `X-Client-Trace: <const>`)
   — invisible to most app UIs, trivially greppable in logs.
2. A known constant buried in a **low-visibility field** (an address line 2, a bio, a filename suffix
   before the extension) that the app does not surface prominently.

Do NOT encode the marker as a glaring username/email prefix. Record the chosen marker once as a fact so
every teammate (and the cleanup pass) uses the same one.

## Recipes by artifact type

**Accounts / identities.** Use a realistic given+family name for the target's locale, and an email on a
mailbox you actually control (your own catch-all domain, or a plus-address / alias you can read). Shape
the local-part like a real user (`firstname.lastname`, `finitial+surname`), never `test`/`qa`/`admin`.
Set a strong password; never reuse a real credential. Record the account + mailbox as a fact.

**Uploaded files.** Match the app's genuine uploads: a plausible document/image name and a real, valid
file of that type (`invoice_2025-11.pdf`, `perfil.jpg`), not `poc.php.jpg` or `exploit.svg`. When the
payload must live in the file, hide it where the app parses, not in the visible name.

**Form / comment / message / profile text.** Write text a real user of *this* app would write, in the
target's language, on-topic for the page. The probe rides inside believable content; the content is not
`asdf` or `test test`.

**Canary / marker tokens (reflection, SSRF, XSS, OOB).** Use a **neutral high-entropy stem** — a random
8–10 character lowercase alphanumeric with no dictionary word and no brand (`q7x2m9k4`, not `artex7` or
`canary`). Append the meta characters the probe needs (`q7x2m9k4'"<>` for reflection context detection;
a random subdomain label for OOB/DNS). A unique-per-probe stem also disambiguates which input reflected.

**Identifiers you forge (IDOR/enumeration).** Match the observed shape exactly — a UUID stays a UUID, a
24-char hex stays hex, a sequential int stays an int (see [[api-recon]] for shape discovery). A
format-breaking value is both a giveaway and a crash risk on fragile servers.

## Quick checklist before you submit anything to the target

- [ ] No `test` / `poc` / `proof` / `sample` / `demo` / `dummy` / `foo` / `artex` / sequential `-000N` anywhere the target sees.
- [ ] Value matches the target's locale and the app's real conventions.
- [ ] No real person, brand, domain, or borrowed credential.
- [ ] The single engagement marker is present (discreetly) and recorded.
- [ ] The artifact's identifier + location is (or will be) in a `record_fact`.
