---
name: graphql-recon
description: Invoke this skill when a target exposes a GraphQL endpoint (/graphql, /api/graphql, /v1/graphql, a graphql-request/Apollo client, or a POST that returns {"data":...,"errors":...}) to map the schema via introspection or field suggestions and test for authz gaps, injection sinks, and abuse controls. Non-destructive and in-scope only.
---

# graphql-recon: map and test a GraphQL endpoint

A single GraphQL endpoint fronts the whole data model. Introspection (often left on) hands you the
full schema; even with it off, error-based field suggestions leak type names. The high-value bugs
are **authorization** (a query/mutation reachable without the right role) and injection reaching a
back-end sink — not denial of service.

## Boundaries

- **In scope only.** Test the target's own GraphQL endpoint.
- **Read-first, non-destructive.** Prefer queries over mutations. Do **not** run a mutation with
  side effects, do **not** send deeply-nested/aliased/batched queries to stress the server
  (no resource-exhaustion / DoS probing), do **not** exfiltrate bulk data — one small query proves a
  gap. Respect the task scope and rate.
- A query that returns data it **should not** for your auth level is the finding; record the
  operation and the exposed type/field, redact the data.

## Step 1 — Confirm the endpoint

Enter from [[api-recon]] / [[secrets-in-js]]. Common paths: `/graphql`, `/api/graphql`,
`/v1/graphql`, `/query`. A probe:
```sh
EP=https://<in-scope-host>/graphql
curl -sS --max-time 15 "$EP" -H 'Content-Type: application/json' \
 --data '{"query":"{__typename}"}' -w '\n[%{http_code}]\n'
```
`{"data":{"__typename":"Query"}}` confirms GraphQL.

## Step 2 — Schema via introspection

```sh
curl -sS --max-time 20 "$EP" -H 'Content-Type: application/json' \
 --data '{"query":"query{__schema{queryType{name} mutationType{name} types{name kind fields{name}}}}"}' \
 | python3 -c 'import sys,json;d=json.load(sys.stdin);t=d.get("data",{}).get("__schema",{}).get("types",[]);print("\n".join(x["name"] for x in t if not x["name"].startswith("__")))'
```
If introspection is disabled (`errors`), fall back to **field suggestions**: send a wrong field and
read the "Did you mean …" hint to enumerate one field at a time:
```sh
curl -sS --max-time 15 "$EP" -H 'Content-Type: application/json' --data '{"query":"{userr{id}}"}'
```

## Step 3 — Authorization probes (the finding)

For sensitive-looking types (`user`, `users`, `order`, `secret`, `admin…`, `internal…`), request one
record **without** credentials (or with a low-priv token), minimal selection:
```sh
curl -sS --max-time 15 "$EP" -H 'Content-Type: application/json' \
 --data '{"query":"{ users(first:1){ id email role } }"}' -w '\n[%{http_code}]\n'
```
Data returned that should require auth/another role → **broken authorization** (finding). For IDOR,
request an object by an id you should not own (one probe, not a sweep).

## Step 4 — Injection sinks (careful, one probe each)

Arguments that look like filters/search/sort can reach SQL/NoSQL. Send a single benign
error-revealing value (e.g. a lone quote) and read the error for a stack/DB signature — do not run
destructive or time-based payloads. Note the field + sink class as a lead for manual follow-up.

## Step 5 — Hand off

- Reachable introspection, unauth-reachable sensitive queries/mutations, IDOR, or an injection
  signature → **finding** via `record_fact` + the operation + one redacted proving line; source =
  `target_response`.
- Feed discovered hosts/types to [[api-recon]] and cross-check auth findings with
  [[auth-bypass-playbook]]; for tokens seen in responses use [[jwt-analysis]].
