# ARTEX-native LiteLLM gateway

Run ARTEX's own LiteLLM proxy so ARTEX no longer depends on the external
Decepticon stack being up. It uses the same gateway image and the same
model-routing config (`litellm.yaml`) the Decepticon gateway uses, so the
Claude Code subscription path (`auth/claude-*`) keeps working — but now owned
by ARTEX's own `docker compose` lifecycle.

## Files

- `docker-compose.litellm.yml` (repo root) — adds two services: `litellm`
  (the proxy) and `litellm-db` (its dedicated Postgres).
- `deploy/litellm/litellm.yaml` — model list + routing/fallbacks. No secrets
  (everything is `os.environ/...`). Safe to edit and commit.
- `deploy/litellm/env.example` — the env vars the gateway needs.

## Setup

1. Copy the vars from `deploy/litellm/env.example` into your local `.env` and fill in
   real values. `.env` is gitignored — **never commit secrets**.

   Minimum: `LITELLM_MASTER_KEY`, `LITELLM_SALT_KEY`, `LITELLM_DB_PASSWORD`,
   and `ANTHROPIC_OAUTH_TOKEN` (for the Claude Code subscription models).

2. Bring it up:

   ```bash
   docker compose -f docker-compose.yml -f docker-compose.litellm.yml up -d litellm litellm-db
   ```

3. Confirm it is serving (from the host — the proxy is internal-only, so exec in):

   ```bash
   docker exec artex-litellm python -c \
     "import urllib.request;print(urllib.request.urlopen('http://localhost:4000/health/readiness').read())"
   ```

## Point ARTEX at it

The engine reaches the gateway on the project's default network as
`http://litellm:4000`. Set ARTEX's **active LLM profile**:

- base URL: `http://litellm:4000`
- API key:  the value of `LITELLM_MASTER_KEY`

ARTEX stores the profile in its database (DB profile takes precedence over env),
so update it there (admin UI / DB) rather than only in env. The previous value
was typically `http://host.docker.internal:4000` (the Decepticon gateway).

## Caveat — one gateway per subscription

This gateway and the Decepticon one authenticate the **same** Claude Code
subscription via `ANTHROPIC_OAUTH_TOKEN`. Running both at once can make them
contend on OAuth token refresh (one rotates the token, the other goes stale →
401s). Prefer running only one gateway against a given subscription: if you use
ARTEX's, stop the Decepticon one (`docker stop decepticon-litellm`), and vice
versa.

## Updating the model catalog

`litellm.yaml` was copied from the Decepticon gateway's generated catalog. To
refresh it, copy a newer version over `deploy/litellm/litellm.yaml` and
recreate the `litellm` service. Keep it free of hardcoded keys.
