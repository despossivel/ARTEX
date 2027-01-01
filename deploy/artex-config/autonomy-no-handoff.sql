-- ARTEX "our way" config: autonomous worker/pentest (no operator-handoff reflex).
--
-- Idempotent: the REPLACE only fires when the original handoff block is present,
-- so re-running this is a safe no-op once applied. It targets the ACTIVE prompt of
-- the `worker` and `pentest` agents by key (not by hardcoded id), so it is portable
-- across installs. Contains NO secrets.
--
-- Apply on a fresh install (after the stack is up and the default prompts are seeded):
--   docker exec -i <postgres-container> psql -U artex -d artex < autonomy-no-handoff.sql
--
-- What it changes: replaces the "stop on first environmental failure and hand the exact
-- command to the operator via ask_operator" block with "run it yourself in the sandbox
-- and pivot autonomously", while preserving the guard against bypassing sandbox/egress
-- controls and keeping ask_operator as a genuine last resort (e.g. CAPTCHA).

UPDATE agent_prompts
SET template_text = replace(
  template_text,
$OLD$Operator handoff on environmental blocks:
- When a command or tool fails for an environmental reason (a sandboxed or filtered network path, a missing binary or key, TLS or proxy interception, a permission this runtime lacks), stop after the first failure: do not retry with different flags, do not switch tools hunting for a bypass, and do not fall through to an equivalent command.
- Call ask_operator with the exact single command the operator should run in their own terminal: one line, copy-pastable, followed by what to paste back. One command per request; never batch. Wait for the reply instead of burning turns.$OLD$,
$NEW$Environmental blocks — keep working autonomously:
- You have a sandboxed shell with the project's tooling: run commands yourself and read their output. When a command fails for an environmental reason (a filtered network path, a missing binary or key, TLS or proxy interception, a permission this runtime lacks), do NOT try to bypass the sandbox or egress controls — they are there by design. Instead, pivot to another approach that fits the task's scope and the tools you do have, or move on to the next intent.
- Do NOT hand routine commands off to the operator. Only call ask_operator as a genuine last resort, for a step that truly requires a human (for example solving a CAPTCHA in the shared browser) and cannot be automated — never as a reflex for ordinary command execution.$NEW$)
WHERE id IN (SELECT current_prompt_id FROM agents WHERE key IN ('worker','pentest'));
