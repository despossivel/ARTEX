# ARTEX "our way" — post-install config

Our fork's code config (LiteLLM overlay, Codex fallback, cwd fix, tool cap) lives in the
repo and ships automatically. Two pieces of config live in the **database**, not in code,
so they must be applied after a fresh install. This folder captures them — **without any
secrets**.

## 1. LLM profiles (recreate via the ARTEX UI)

The profile `api_key` is stored **encrypted** (`enc:v1:…`) with the install's own key
material, so it is neither portable across hosts nor committable as SQL. Recreate the two
profiles in the ARTEX UI (Settings → LLM profiles). Paste the LiteLLM master key
(`LITELLM_MASTER_KEY` from `.env`) as the API key; ARTEX encrypts it on save.

| Field | Profile 1 (default) | Profile 2 (fallback) |
|---|---|---|
| name | `Claude Code (LiteLLM)` | `Codex (LiteLLM fallback)` |
| format | `openai` | `openai` |
| base_url | `http://litellm:4000/v1` | `http://litellm:4000/v1` |
| model | `auth/claude-opus-4-8` | `auth/gpt-6.3-astra` |
| api_key | LiteLLM master key (from `.env`) | LiteLLM master key (from `.env`) |
| is_default | ✅ yes | no |
| priority | `0` | `1` |
| reasoning_effort | (default) | `low` |

ARTEX fails over by priority: Profile 1 (Claude) first, then Profile 2 (Codex).

> **Note — Codex is a weak fallback for pentest work.** OpenAI's Codex/ChatGPT backend
> flags authorized-pentest content ("flagged for possible cybersecurity risk … apply for
> Daybreak access"), so on real pentest traffic the Codex fallback usually refuses. Prefer
> a second **Claude** model (e.g. `auth/claude-opus-4-7` or `auth/claude-sonnet-*`) as the
> fallback instead, unless you have Daybreak access on the OpenAI account.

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
