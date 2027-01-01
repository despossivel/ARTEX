---
name: deserialization-recon
description: Invoke this skill when user-controlled data is deserialized by the server — a serialized blob in a cookie, hidden field, header, query or body (Java rO0AB/aced0005, PHP O:/a: objects, .NET ViewState/BinaryFormatter, Python pickle, Ruby Marshal, Node node-serialize), or a framework that signs-and-deserializes (Rails cookie, Django, JSF/ViewState). Identify the format and gadget surface and prove the sink non-destructively (benign OOB marker), then hand off to manual exploitation.
---

# deserialization-recon: detect and safely prove insecure deserialization

If the server turns attacker-controlled bytes back into objects, a gadget chain in the app's
dependencies can lead to RCE. This skill **finds** the deserialization sink, identifies the
stack/format, and proves the vulnerability with the **smallest, non-destructive** signal — never a
payload that changes or damages the system.

## Boundaries

- **In scope only**, and on data captured from the in-scope target.
- **Non-destructive proof only.** Prove the sink with a benign signal: a gadget that triggers an
  **out-of-band DNS/HTTP callback** to an in-scope canary, a detectable delay, or an error that
  reveals the deserializer. Do **not** run RCE that writes files, spawns shells, changes data, or
  persists — that is manual-exploitation territory, handed off with evidence.
- Generate payloads **offline** (ysoserial/phpggc/ysoserial.net) in the sandbox; send one probe.

## Step 1 — Spot serialized input & fingerprint the format

From [[api-recon]] / [[secrets-in-js]] / responses, inspect cookies, hidden fields, headers, query
and body for serialized blobs:

| Stack | Signature (raw or base64) |
|---|---|
| Java | `rO0AB...` (b64) / `ac ed 00 05` (hex), `application/x-java-serialized-object` |
| PHP | `O:<n>:"Class":...`, `a:<n>:{...}` |
| .NET | `AAEAAAD/////` (BinaryFormatter, b64), `__VIEWSTATE` / `/wEP...` |
| Python | pickle opcodes `\x80\x04` / `(dp0`, `cos\nsystem` |
| Ruby | Marshal `\x04\x08`, `BAh` (b64) |
| Node | `{"rce":"_$$ND_FUNC$$_..."}` (node-serialize) |

```sh
echo '<blob>' | base64 -d 2>/dev/null | xxd | head   # confirm magic bytes
```

## Step 2 — Map the gadget surface (offline)

Identify the framework/version (headers, error pages, bundled libs from [[codeaudit]] /
[[third-party-code-review]]) and which gadget chains the present dependencies enable
(Commons-Collections, Spring, etc. for Java; framework gadgets for phpggc). This is reconnaissance —
no traffic to the target.

## Step 3 — Prove the sink (benign OOB marker)

Craft a payload whose only effect is an OOB callback to your in-scope canary (e.g. a DNS/URL lookup
gadget), then send **one** probe in the blob's place:
```sh
# Java example (tool available in sandbox): a URLDNS-style chain -> DNS callback only
java -jar ysoserial.jar URLDNS "http://<your-canary-host>/deser-$(date +%s)" | base64 -w0
# place the result where the serialized blob goes (cookie/field/header), send once
```
A callback from the server = confirmed deserialization of attacker data (**finding**). If no OOB,
rely on a detectable error or timing differential; never escalate to a system-changing gadget.

## Step 4 — Signed-but-trusted tokens

If the blob is signed (Rails/Django cookie, JWT carrying serialized state), its safety may rest on a
secret — route the token to [[jwt-analysis]] (weak-secret/alg checks). A recovered secret + a
deserialization sink is a full chain; prove each half minimally and hand off.

## Step 5 — Hand off

- A confirmed sink (OOB callback / revealing error) → **finding** via `record_fact`: the input
  location, the stack/format, the gadget class, and one proving line (the callback or error);
  source = `target_response` + `tool_output`. Mark it RCE-capable and hand the weaponization to a
  human/manual step. Cross-link [[api-security]] and [[codeaudit]].
