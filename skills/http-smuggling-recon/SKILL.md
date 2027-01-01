---
name: http-smuggling-recon
description: Invoke this skill when an in-scope target chains a front-end proxy/CDN/load-balancer to a back-end (e.g. a WAF/edge in front of an app server) and you want to safely detect HTTP request smuggling / request desync (CL.TE, TE.CL, TE.TE, CL.0, and HTTP/2 downgrade H2.CL / H2.TE) using timing-first, non-destructive methods — detection and minimal proof only, never shared-cache poisoning.
---

# http-smuggling-recon: detect request desync between edge and origin

When a front-end (CDN/WAF/LB) and a back-end disagree about where one HTTP request ends, an
attacker can smuggle a second request across the boundary. A chained edge — exactly the
GFE/WAF/origin shape [[edge-origin-recon]] maps — is the precondition. This skill **detects** the
desync and proves it minimally. It is a high-impact, high-blast-radius class, so safety rules are
non-negotiable.

## Boundaries (read first — this class can hit other users)

- **Authorized, in-scope target only.** Confirm the program allows active testing and does not
  ban it; record the decision as a fact.
- **Timing-first detection.** Prove a desync with a **differential time delay** (a crafted
  request that makes the back-end wait) before anything else. Do not escalate to capturing other
  users' requests or poisoning a shared cache/queue.
- **No persistent poisoning.** Never leave a smuggled request queued that a real user's
  connection could pick up. Target only your own connection; use a short, self-contained probe.
- **Stop at proof.** A reproducible desync (the timing differential, or your own second request
  reflected back to you) is the finding. Do not weaponize it against other sessions.
- **Non-destructive.** No state-changing smuggled request unless it is against your own object
  and is the only way to demonstrate the boundary (then reversible, IDs recorded).

## Why raw bytes, and how to send them here

`curl` normalizes headers and will not emit the ambiguous `Content-Length`/`Transfer-Encoding`
combinations smuggling needs. Send **raw bytes** through the egress proxy with `px python3` (so
the socket is routed via the scoped SOCKS) or `px nc`. Address the target by **hostname**.

## Detection methodology (timing differential)

Test each variant against an in-scope host. The idea: a request the front-end and back-end parse
differently makes the back-end block waiting for bytes that never come → a measurable delay.

- **CL.TE** — front-end uses `Content-Length`, back-end uses `Transfer-Encoding`.
- **TE.CL** — the reverse.
- **TE.TE** — both support TE but one can be tricked into ignoring it (obfuscated `Transfer-Encoding`).
- **CL.0** — back-end ignores the body entirely.
- **H2.CL / H2.TE** — the front speaks HTTP/2 to you and downgrades to HTTP/1 to the origin,
  re-introducing CL/TE ambiguity (relevant here — the target advertised HTTP/2 and HTTP/3).

Example timing probe skeleton (CL.TE), sent raw via the proxy:
```python
# px python3 probe.py   — crafted, self-contained, times the back-end wait
import socket, ssl, time
host="<in-scope-host>"
# A normal baseline, then a TE-obfuscated body the back-end will wait on.
probe=("POST / HTTP/1.1\r\nHost: %s\r\nTransfer-Encoding: chunked\r\n"
       "Content-Length: 4\r\n\r\n1\r\nA\r\nX" % host)   # ambiguous CL vs TE
ctx=ssl.create_default_context()
t=time.time()
with ctx.wrap_socket(socket.create_connection((host,443),timeout=20),server_hostname=host) as s:
    s.sendall(probe.encode()); 
    try: s.recv(4096)
    except: pass
print("elapsed", round(time.time()-t,2))
# A significant, repeatable delay vs a well-formed baseline request = desync signal.
```
Run the baseline and the probe several times; a consistent delta (seconds) on the probe only is
the signal. Then confirm with a second, independent variant before calling it.

For **HTTP/2 downgrade** cases, use an h2-capable client (curl `--http2` for baseline; raw h2
framing via a small python h2 library if present) to send headers the downgrade will mangle.

## Write-back

- **Finding** (`report_finding`): a reproduced desync — the exact raw request bytes, the two
  variants that agree, the timing/reflection evidence, and the measured impact described
  conservatively (e.g. "back-end desync confirmed via CL.TE timing; not escalated per RoE").
  Proof basis `executed-live`. See [[finding-evidence]].
- **Fact** (`record_fact`): a suspected-but-unconfirmed desync (one weak signal) with what you
  tried and why it is not yet a finding; the front/back parser pair inferred.
- Tag with [[mitre-attack-mapping]] — T1190 *Exploit Public-Facing Application*.
