---
name: socks-egress-recon
description: Invoke this skill when running network recon tools (nmap, nc, dig/DNS, curl/HTTP crawling) from a worker whose egress goes through the per-task SOCKS/HTTP egress proxy, so commands actually reach in-scope targets instead of failing with "network unreachable" — covers the px wrapper, which tool uses which path, and the common egress errors.
---

# socks-egress-recon: reach the target through the scoped, audited egress proxy

The worker sandbox has **no direct route to the internet**. Every outbound connection leaves
through the per-task egress proxy, which enforces the authorized scope (by domain) and writes
an audit record for each connection. This skill is the playbook for running recon tools so they
traverse that proxy correctly.

## How egress works here

- `HTTP_PROXY` / `HTTPS_PROXY` / `ALL_PROXY` are set in the worker. **`curl`, `wget`, and any
  HTTP client that honors these env vars already egress correctly** — use them normally; they
  resolve the hostname remotely at the proxy (`socks5h`).
- **Raw TCP tools (`nmap`, `nc`, `ncat`, `telnet`) do not honor the proxy env.** Run them
  through the **`px`** wrapper, which derives the per-task SOCKS endpoint from `ALL_PROXY` and
  runs the command under proxychains-ng with remote DNS.
- Scope is enforced by **domain**. Address every target by **hostname**, never a raw IP — a bare
  IP is denied by the proxy even when it belongs to an in-scope host. An out-of-scope host is
  denied and the deny is logged.
- SOCKS CONNECT carries **TCP only, no UDP**. UDP scans (`-sU`), SYN scans (`-sS`), and ICMP
  ping sweeps do not work. Use TCP connect scans (`-sT -Pn`).

## Recipes

Port / service discovery (TCP connect, no ping, by hostname):
```sh
px nmap -sT -Pn -n --max-retries 2 --host-timeout 90s -p 80,443,8080,8443,8000,3000 <in-scope-host>
px nmap -sT -Pn --top-ports 200 <in-scope-host>          # broader sweep
px nmap -sT -Pn -sV -p 443 <in-scope-host>               # service/version on a known-open port
```

HTTP recon (curl directly — do NOT wrap curl in px, that double-proxies and fails):
```sh
curl -sSk -D - -o /dev/null --max-time 15 https://<in-scope-host>/
curl -sSk --max-time 15 -H 'User-Agent: Mozilla/5.0' https://<in-scope-host>/robots.txt
```

Name resolution (remote, via the proxy):
```sh
px host <in-scope-host>            # resolves through the proxy's resolver
# or let curl resolve+fetch in one step (it uses socks5h remote DNS):
curl -sS -o /dev/null -w '%{remote_ip}\n' --max-time 10 https://<in-scope-host>/
```

Raw TCP banner / single-port check:
```sh
printf 'HEAD / HTTP/1.0\r\nHost: <in-scope-host>\r\n\r\n' | px nc -w 8 <in-scope-host> 80
```

## Common errors → fix

| Symptom | Cause | Fix |
|---|---|---|
| `dig @8.8.8.8 ...` / `nmap` → **network unreachable** | raw socket on the internal sandbox net | run it under `px`, address by **hostname** |
| `px curl ...` returns `000` / hangs | curl already proxies; proxychains double-wraps it | run `curl` **without** `px` |
| nmap by **IP** shows all `closed`/`filtered` | proxy scope is by domain; raw IP is denied | scan the **hostname**, not the IP |
| out-of-scope host → `000` / refused | scope allowlist blocked it (audited as `deny`) | only target in-scope hostnames |
| `proxychains: proxy ... has invalid value or is not numeric` | config needs a numeric proxy IP | `px` already resolves this; if calling proxychains by hand, give the proxy an IP |

## Write-back

- **Assets** (`insert_assets`): each open port/service (with `port`, `service_type`, and any
  `technologies`); each resolved host/IP.
- **Facts** (`record_fact`): scan coverage (ports tried vs. open), resolution results, and any
  egress limitation you hit — so a later worker does not repeat a blocked path. Source =
  `tool_output`.
- When a command fails for an **environmental** reason that `px`/curl/hostname does not fix (and
  only then), hand the exact one-line command to the operator with `ask_operator`; do not retry
  variants.

Classify the activity with [[mitre-attack-mapping]] — port/service/DNS sweeps are T1595
*Active Scanning* and T1590 *Gather Victim Network Information*.
