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

- base URL: `http://litellm:4000/v1`
- API key:  the value of `LITELLM_MASTER_KEY`

ARTEX stores the profile in its database (DB profile takes precedence over env),
so update it there (admin UI / DB) rather than only in env. The previous value
was typically `http://host.docker.internal:4000/v1` (the Decepticon gateway).

**Allowlist gotcha.** `litellm` resolves to a private Docker IP, and ARTEX
refuses private LLM endpoints by default (`... URL host is not allowed`). Add
the gateway's `host:port` to `ARTEX_LLM_PRIVATE_ENDPOINTS` (comma-separated) in
`.env` and recreate the `artex` engine:

```
ARTEX_LLM_PRIVATE_ENDPOINTS=host.docker.internal:4000,litellm:4000
```

## Codex/ChatGPT fallback (auth/gpt-* models)

ARTEX fails over across LLM profiles by `priority`. To add the Codex
subscription as a fallback behind Claude:

1. In `.env`: `DECEPTICON_AUTH_CHATGPT=true` and
   `CODEX_AUTH_HOST_PATH=/absolute/path/to/your/.codex/auth.json` (from
   `codex login`). The file is mounted **outside** the runtime HOME at
   `/codex-auth/auth.json` (mounting into HOME breaks the startup's strict
   HOME-permission check) and `CODEX_AUTH_PATH` points there.
2. The model slug must be one your ChatGPT account actually supports — match it
   to your `~/.codex/config.toml` `model`. `litellm.yaml` ships
   `auth/gpt-6.3-astra`; edit that entry if your account uses a different slug.
   Note the `codex-oauth/oauth-<slug>` form is required (a bare `gpt-*` slug
   short-circuits to api.openai.com).
3. Add a second ARTEX LLM profile (base URL `http://litellm:4000/v1`, same
   master key) with the codex model and a lower priority than the Claude
   profile. ARTEX uses it only when the primary profile's breaker trips.

## Build your own image (don't pull from the Decepticon registry)

The gateway image is upstream LiteLLM (`ghcr.io/berriai/litellm`) plus
Decepticon's Apache-2.0 OAuth handler files. To build it yourself instead of
pulling `ghcr.io/bittersecurity/decepticon-litellm`, use a local checkout of
the Decepticon repo and:

```bash
deploy/litellm/build-image.sh /path/to/decepticon   # -> artex-litellm:local
```

Then set in `.env`:

```
ARTEX_LITELLM_IMAGE=artex-litellm:local
```

The overlay's `image:` honors `ARTEX_LITELLM_IMAGE` and falls back to the
published image when it is unset. The handler sources are NOT vendored into
this repo; the build reads them from the Decepticon checkout (Apache-2.0).

Note: recent gateway images run **non-root** with a writable `HOME`. A
credential path env (`CLAUDE_CODE_CREDENTIALS_PATH` / `CODEX_AUTH_PATH` /
`GROK_AUTH_PATH`) must point at a readable file (or `/dev/null`) or the startup
validates it and aborts — and the mount must be **outside** `HOME`
(`/tmp/decepticon-home`), since bind-mounting into HOME breaks its strict
0700/owner check. Claude auth works from `ANTHROPIC_OAUTH_TOKEN` alone (no
file); Codex is file-based — see the fallback section above.

## Caveat — same subscription, two gateways

This gateway and the Decepticon one can authenticate the **same** Claude Code
subscription via `ANTHROPIC_OAUTH_TOKEN`. When the token is supplied through
that env var it is treated as static (never refreshed), so running both at once
is safe. **Codex is different** — it is file-based and the gateway refreshes it,
so only one gateway per subscription should have Codex enabled at a time. This
is safe as long as the Decepticon gateway keeps `DECEPTICON_AUTH_CHATGPT=false`
(it does by default): only ARTEX's gateway refreshes the token, no contention.

## Updating the model catalog

`litellm.yaml` was copied from the Decepticon gateway's generated catalog. To
refresh it, copy a newer version over `deploy/litellm/litellm.yaml` and
recreate the `litellm` service. Keep it free of hardcoded keys.
