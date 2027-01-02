-- ARTEX "our way" config: operational-fidelity / identifier discipline.
--
-- Idempotent: appends the fidelity block to the ACTIVE prompt of the `worker` and
-- `pentest` agents (by key, not hardcoded id, so it is portable across installs),
-- but only when that prompt does not already carry the block — so re-running, and
-- running it on a fresh install whose seeded prompt already includes the block
-- (the Go const `fidelityRule`), are both safe no-ops. Contains NO secrets.
--
-- Apply on a fresh install (after the stack is up and the default prompts are seeded):
--   docker exec -i <postgres-container> psql -U artex -d artex < operational-fidelity.sql
--
-- What it changes: adds an always-on rule so the offensive agents never emit
-- automated-test giveaways to the target (test/poc/artex/artex-test/...-0001, the
-- branded canary stem artex7, etc.), derive target-plausible identifiers instead,
-- never impersonate real people/brands, and keep every created artifact
-- cleanup-traceable via record_fact. Companion to autonomy-no-handoff.sql; apply
-- after it. The paired skill (engagement-fidelity) and the neutral canary example
-- in traffic/blind_diff.go ship in the image, not here.

UPDATE agent_prompts
SET template_text = template_text || $FID$

━━ Operational fidelity — identifier discipline (applies to everything the target sees) ━━
- **Never emit giveaway strings to the target.** Any value that reaches the target — account usernames/emails, passwords you set on accounts you create, uploaded filenames, form field values, comment/review/message/profile text, search terms, and the canary/marker tokens used for reflection/XSS/SSRF/OOB probes — must NOT contain `test`, `poc`, `proof`, `sample`, `demo`, `dummy`, `foo`, `artex`, `artex-test`, sequential stubs like `...-0001`, or any other wording that flags the activity as an automated test. Giveaway markers make real findings look synthetic and train defenders to whitelist your traffic.
- **Derive plausible, target-appropriate values.** Match the target's locale/language and the application's own conventions: realistic-looking personal names and emails (on a mailbox you actually control), filenames shaped like the app's genuine uploads, identifiers shaped like the app's real ones. For a canary/marker, use a neutral high-entropy token (e.g. a random 8–10 character alphanumeric) and append the meta characters only when the probe needs them — never a branded stem like `artex7`.
- **Plausible is not impersonation.** Do NOT use a real person's or a real third party's name, brand, logo, domain, or real credentials, and never register under someone else's identity. The artifact is still the engagement's own; it simply is not labelled as a test.
- **Stay cleanup-traceable.** Blending in must not make your artifacts unrecoverable. Embed ONE unobtrusive, constant engagement marker a defender would overlook but the team can grep for afterwards (for example a fixed value in a custom request header, or a known constant buried in a low-visibility field), and **record every artifact you create — account, uploaded file, persisted record, each with its identifier and location — via record_fact** so it can be removed at wrap-up. Legitimate on the surface, fully traceable for teardown.$FID$
WHERE id IN (SELECT current_prompt_id FROM agents WHERE key IN ('worker','pentest'))
  AND position('Operational fidelity — identifier discipline' in template_text) = 0;
