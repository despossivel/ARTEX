---
name: graphql-introspection
description: Invoke this skill when an in-scope target exposes a GraphQL endpoint (/graphql, /api/graphql, /v1/graphql, a POST that takes {query}) to map its schema via introspection (or reconstruct it when introspection is disabled) and test GraphQL-specific flaws — authorization gaps per field, query-depth/batching abuse, injection through resolvers, and information disclosure.
---

# graphql-introspection: map and test a GraphQL surface

GraphQL collapses a whole API behind one endpoint, so one missed authorization check or an
unbounded query exposes far more than a single REST route. This skill maps the schema, then tests
the flaws unique to GraphQL, staying within bounded, reproducible proof.

## Boundaries (read first)

- **Authorized, in-scope target only.** Confirm RoE; record it.
- **Bounded queries only.** No deeply-nested or batched query intended to exhaust the server —
  prove a DoS vector with a *measured* depth/alias response-time delta, not an actual outage.
- **Prove, don't loot.** For authz gaps, demonstrate cross-entity reach on **at most three**
  non-owned objects (same discipline as [[auth-bypass-playbook]]); read proofs preferred.

## Step 1 — Locate and fingerprint

Find the endpoint via [[api-recon]] and [[secrets-in-js]] (client bundles often hardcode the
GraphQL URL and queries). Confirm it speaks GraphQL:

```sh
curl -sSk -D - --max-time 12 -X POST "https://smgeo.com.br/graphql" \
  -H 'Content-Type: application/json' --data-raw '{"query":"{__typename}"}'
```

## Step 2 — Introspection (the schema)

```sh
# full introspection query — if enabled, this returns the entire type system
curl -sSk --max-time 20 -X POST "https://smgeo.com.br/graphql" \
  -H 'Content-Type: application/json' \
  --data-raw '{"query":"query{__schema{types{name kind fields{name args{name} type{name kind ofType{name}}}}}}"}'
```

If introspection is **disabled**: reconstruct the schema from field-suggestion errors ("Did you
mean …"), observed queries in client JS, and common type/field guessing. Note that suggestions
being on is itself an information-disclosure fact.

## Step 3 — GraphQL-specific tests

- **Field/object authorization (BOLA/BFLA).** With a low-priv (or no) token, query sensitive
  types/fields and other users' objects by id. A field that returns another tenant's data =
  broken authz. Mirror [[auth-bypass-playbook]] for the proof bar.
- **Mutations.** Enumerate mutations; test ones that change state with reversible values only,
  recording every touched id.
- **Query depth / aliasing / batching.** Measure a response-time or cost delta from a moderately
  nested or aliased query vs. a flat one — evidence of missing depth/complexity limits. Do not
  escalate to an actual exhaustion.
- **Injection through resolvers.** A resolver backed by SQL/NoSQL → route the payload through the
  argument and hand off to [[injection-sqlmap]].
- **Info disclosure.** Verbose errors, stack traces, debug fields, `__schema` on a supposedly
  locked endpoint.

## Step 4 — Get past the edge if needed

If the WAF blocks the POST body, adjust the request shape with [[waf-bypass-tamper]]
(content-type, GET-based `?query=`, body encoding) before concluding the endpoint is locked.

## Write-back

- **Finding** (`report_finding`): a confirmed flaw — the query/mutation, the response evidence,
  the impact as a number with denominator ("read 3/3 probed non-owned `Order` nodes via
  `order(id:)`; no field-level authz"). For introspection-enabled, register it only when it
  exposes sensitive internal types beyond the public API. Proof basis `executed-live`. See
  [[finding-evidence]].
- **Fact** (`record_fact`): the (partial) schema recovered, introspection on/off, suggestions
  on/off, depth-limit observations, and negatives ("mutations `x,y` enforce ownership; clean").
  Source `target_response`/`tool_output`.
- Tag with [[mitre-attack-mapping]] — T1190 *Exploit Public-Facing Application*; T1078 when a gap
  yields another identity's data.
