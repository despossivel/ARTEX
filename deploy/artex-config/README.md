# ARTEX "our way" — post-install config

Our fork's code config (LiteLLM overlay, Codex fallback, cwd fix, tool cap) lives in the
repo and ships automatically. Two pieces of config live in the **database**, not in code,
so they must be applied after a fresh install. This folder captures them — **without any
secrets**.

## 1. LLM profiles + role routing (Phase 2)

The profile `api_key` is stored **encrypted** (`enc:v1:…`) with the install's own key
material, so it is neither portable across hosts nor committable as SQL. First create the
**default** profile in the ARTEX UI (Settings → LLM profiles), pasting the LiteLLM master
key (`LITELLM_MASTER_KEY` from `.env`) as the API key; ARTEX encrypts it on save. Then run
`phase2-routing.sql` (below), which clones that profile's encrypted key to create the other
two and binds roles.

| Field | Profile 1 (default) | Profile 2 (fallback) | Profile 3 (fast) |
|---|---|---|---|
| name | `Claude Code (LiteLLM)` | `Claude Opus 4.7 (fallback)` | `Claude Sonnet 4.6 (fast)` |
| format | `openai` | `openai` | `openai` |
| base_url | `http://litellm:4000/v1` | `http://litellm:4000/v1` | `http://litellm:4000/v1` |
| model | `auth/claude-opus-4-8` | `auth/claude-opus-4-7` | `auth/claude-sonnet-4-6` |
| api_key | LiteLLM master key (from `.env`) | (cloned from default) | (cloned from default) |
| is_default | ✅ yes | no | no |
| priority | `0` | `1` | `2` |

**Role routing** (`agents.llm_profile_id`, applied by `phase2-routing.sql`):

| Profile | Agents |
|---|---|
| Opus 4.8 (deep) | `worker`, `pentest`, `retester` |
| Sonnet 4.6 (fast) | `goals`, `planner`, `mainagent`, `auto`, `reporter` |

Failover chain by priority: Opus 4.8 → Opus 4.7 → Sonnet; `llm_pool_enabled` +
`llm_pool_bind_fallback` are set `true` so a bound role also falls back through the chain,
and the LiteLLM gateway additionally fails over across Claude models underneath. Apply:

```sh
docker exec -i <postgres-container> psql -U artex -d artex -v ON_ERROR_STOP=1 < deploy/artex-config/phase2-routing.sql
# then restart the artex engine (pool settings are read at startup)
```

> **Why no Codex.** OpenAI's Codex/ChatGPT backend flags authorized-pentest content
> ("flagged for possible cybersecurity risk … apply for Daybreak access"), so on real
> pentest traffic it refuses. The fallback is a second **Claude** model instead. Add Codex
> (`auth/gpt-*`) only if you have Daybreak access on the OpenAI account.

Also required in `.env` for the profiles to be reachable (the engine blocks private LLM
hosts otherwise): `ARTEX_LLM_PRIVATE_ENDPOINTS=litellm:4000` (comma-separate additional
host:port pairs). See `deploy/litellm/` for the gateway itself and its `.env` keys.

## 2. Autonomy: no operator-handoff (portable SQL)

`autonomy-no-handoff.sql` makes the `worker` and `pentest` agents run commands themselves
in the sandbox and pivot autonomously, instead of pausing to hand each command to the
operator via `ask_operator`. It preserves the guard against bypassing sandbox/egress
controls and keeps `ask_operator` as a genuine last resort (e.g. solving a CAPTCHA).

```sh
docker exec -i <postgres-container> psql -U artex -d artex < deploy/artex-config/autonomy-no-handoff.sql
```

Idempotent and secret-free; targets agents by key, so it is portable. It takes effect on
the next worker/pentest run (the engine reads the active prompt from the DB); if a run
still hands off, restart the `artex` engine.

### What stays ON (by design)

The **target gate** (startup approval of declared targets) and **scope/egress enforcement**
(scope CIDRs/domains, `ARTEX_SANDBOX=required`) are left untouched. "Autonomous" means the
agents don't stop to ask *within the authorized scope* — not that they attack anything.

## 3. Operational fidelity: identifier discipline (portable SQL)

`operational-fidelity.sql` appends an always-on rule to the `worker` and `pentest` prompts
so they never emit automated-test giveaways to the target (`test`/`poc`/`artex`/`artex-test`/
`...-0001`, the branded canary stem `artex7`, etc.), derive target-plausible identifiers
instead, never impersonate real people or brands, and keep every created artifact
cleanup-traceable via `record_fact`. Apply **after** `autonomy-no-handoff.sql`:

```sh
docker exec -i <postgres-container> psql -U artex -d artex < deploy/artex-config/operational-fidelity.sql
```

Idempotent and secret-free: it only appends when the block is absent, so re-running it — and
running it on a fresh install whose seeded prompt already carries the block (Go const
`fidelityRule`) — are safe no-ops. Takes effect on the next worker/pentest run. The paired
skill `engagement-fidelity` (the how-to recipe) and the neutral canary example in
`traffic/blind_diff.go` ship in the **image**, not here.
