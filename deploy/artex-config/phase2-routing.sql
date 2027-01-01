-- ARTEX "our way" — Phase 2: role-based model routing + robust failover.
--
-- Idempotent and secret-free. Requires a default Claude profile to already exist
-- (the "Claude Code (LiteLLM)" profile from deploy/artex-config/README.md step 1,
-- with its api_key set via the UI so ARTEX encrypts it). This script clones that
-- default profile's columns — including its host-encrypted api_key, which is valid
-- on the same install — to create the fallback and fast profiles, then binds roles.
--
-- Apply:
--   docker exec -i <postgres-container> psql -U artex -d artex -v ON_ERROR_STOP=1 < phase2-routing.sql

BEGIN;

-- Fallback profile: Claude Opus 4.7 (Codex is NOT used — it refuses pentest content).
INSERT INTO llm_profiles
  (name, format, base_url, proxy, model, api_key, api_key_hint,
   rate_per_second, rate_per_minute, context_window_k, reasoning_effort, thinking_type,
   is_default, priority, pool_exclude, streaming, max_tokens, max_tokens_field,
   session_header_key, user_agent, custom_headers,
   retry_connect_attempts, retry_connect_interval_ms, retry_empty_attempts,
   retry_empty_interval_ms, retry_stream_attempts, retry_stream_interval_ms,
   created_at, updated_at, session_header_mode, session_recovery_mode, prompt_cache_key_mode,
   price_input_per_m, price_output_per_m, price_cache_read_per_m, price_cache_write_per_m)
SELECT
   'Claude Opus 4.7 (fallback)', format, base_url, proxy, 'auth/claude-opus-4-7', api_key, api_key_hint,
   rate_per_second, rate_per_minute, context_window_k, reasoning_effort, thinking_type,
   false, 1, pool_exclude, streaming, max_tokens, max_tokens_field,
   session_header_key, user_agent, custom_headers,
   retry_connect_attempts, retry_connect_interval_ms, retry_empty_attempts,
   retry_empty_interval_ms, retry_stream_attempts, retry_stream_interval_ms,
   now(), now(), session_header_mode, session_recovery_mode, prompt_cache_key_mode,
   price_input_per_m, price_output_per_m, price_cache_read_per_m, price_cache_write_per_m
FROM llm_profiles WHERE is_default
  AND NOT EXISTS (SELECT 1 FROM llm_profiles WHERE model='auth/claude-opus-4-7')
LIMIT 1;

-- Fast profile: Claude Sonnet 4.6, for planning/orchestration/writing roles.
INSERT INTO llm_profiles
  (name, format, base_url, proxy, model, api_key, api_key_hint,
   rate_per_second, rate_per_minute, context_window_k, reasoning_effort, thinking_type,
   is_default, priority, pool_exclude, streaming, max_tokens, max_tokens_field,
   session_header_key, user_agent, custom_headers,
   retry_connect_attempts, retry_connect_interval_ms, retry_empty_attempts,
   retry_empty_interval_ms, retry_stream_attempts, retry_stream_interval_ms,
   created_at, updated_at, session_header_mode, session_recovery_mode, prompt_cache_key_mode,
   price_input_per_m, price_output_per_m, price_cache_read_per_m, price_cache_write_per_m)
SELECT
   'Claude Sonnet 4.6 (fast)', format, base_url, proxy, 'auth/claude-sonnet-4-6', api_key, api_key_hint,
   rate_per_second, rate_per_minute, context_window_k, reasoning_effort, thinking_type,
   false, 2, pool_exclude, streaming, max_tokens, max_tokens_field,
   session_header_key, user_agent, custom_headers,
   retry_connect_attempts, retry_connect_interval_ms, retry_empty_attempts,
   retry_empty_interval_ms, retry_stream_attempts, retry_stream_interval_ms,
   now(), now(), session_header_mode, session_recovery_mode, prompt_cache_key_mode,
   price_input_per_m, price_output_per_m, price_cache_read_per_m, price_cache_write_per_m
FROM llm_profiles WHERE is_default
  AND NOT EXISTS (SELECT 1 FROM llm_profiles WHERE model='auth/claude-sonnet-4-6')
LIMIT 1;

-- Role bindings (by agent key + profile model, so portable across ids).
UPDATE agents SET llm_profile_id = (SELECT id FROM llm_profiles WHERE is_default LIMIT 1), updated_at = now()
  WHERE key IN ('worker','pentest','retester');
UPDATE agents SET llm_profile_id = (SELECT id FROM llm_profiles WHERE model='auth/claude-sonnet-4-6' LIMIT 1), updated_at = now()
  WHERE key IN ('goals','planner','mainagent','auto','reporter');

-- Robust failover: enable the pool and let a bound role fall back to the chain.
INSERT INTO settings (key,value) VALUES ('llm_pool_enabled','true')       ON CONFLICT (key) DO UPDATE SET value='true';
INSERT INTO settings (key,value) VALUES ('llm_pool_bind_fallback','true') ON CONFLICT (key) DO UPDATE SET value='true';

COMMIT;

-- Pool settings are read by the engine at startup: restart the `artex` engine after applying.
