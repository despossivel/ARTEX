---
name: mitre-attack-mapping
description: Invoke this skill to classify recon and exploitation activity against the MITRE ATT&CK Enterprise matrix — to tag every fact and finding with the tactic and technique ID, plan the next step by tactic (recon → initial access → execution → …), and produce ATT&CK-aligned reporting. It is a classification and planning aid, not a license to perform any technique.
---

# mitre-attack-mapping: tag and plan the engagement by ATT&CK TTPs

MITRE ATT&CK gives every action in an engagement a shared name: a **tactic** (the attacker's
goal) and a **technique ID** (how). Tagging facts and findings with these makes the knowledge
graph queryable, makes the report map to a framework the client already uses, and makes the
*next* move obvious — you plan along the tactic chain instead of ad hoc.

**This skill classifies and plans; it does not authorize anything.** Only perform techniques
that are inside the authorized scope and the rules of engagement. A technique ID on a fact is a
label, never an instruction to run an attack.

## How to use it

1. **Tag write-backs.** When you `record_fact` or `report_finding`, put the ATT&CK tactic and
   technique ID in the detail, e.g. `[ATT&CK T1190 Exploit Public-Facing Application]`. One
   primary technique per item; add a secondary only when a chain is genuinely distinct.
2. **Plan by tactic.** Ask "which tactic am I in, and what is the next tactic the evidence
   supports?" Recon findings (TA0043) feed Initial-Access hypotheses (TA0001); confirm each
   gate before moving on — do not skip to a later tactic without evidence for it.
3. **Report by tactic.** Group the final report's findings under their tactic so the client sees
   coverage and chains, not a flat list.

## Tactic → technique quick map (web / external engagement)

**TA0043 Reconnaissance** (pre-access, mostly what this platform's recon phase does)
- T1595 *Active Scanning* — port/service sweeps (`px nmap`), content discovery, vuln scanning
  (see [[socks-egress-recon]], [[nuclei-scan]], [[api-recon]]).
- T1590 *Gather Victim Network Information* — DNS, subdomains, IP ranges, edge/origin
  ([[edge-origin-recon]], [[scope-pivot-recon]]).
- T1591 *Gather Victim Org Information* — ownership, business relationships.
- T1592 *Gather Victim Host Information* — tech stack, fingerprints.
- T1596 *Search Open Technical Databases* — certs (.003), CDN/DNS/WHOIS ([[tls-cert-ct-recon]]).
- T1589 *Gather Victim Identity Information* — emails, usernames, leaked creds (OSINT only).

**TA0001 Initial Access**
- T1190 *Exploit Public-Facing Application* — the core web-app finding class (injection, auth
  bypass, SSRF, deserialization, file upload reaching code).
- T1133 *External Remote Services* — exposed VPN/RDP/SSH/admin portals.
- T1078 *Valid Accounts* — default/weak/leaked credentials that log in.

**TA0002 Execution** — T1059 *Command and Scripting Interpreter* (RCE via the app).
**TA0004 Privilege Escalation** / **TA0005 Defense Evasion** — e.g. T1548 abuse of elevation;
edge/WAF bypass that defeats a control maps here when it evades a defense (see
[[edge-origin-recon]]).
**TA0006 Credential Access** — T1552 *Unsecured Credentials* (keys/tokens in JS, configs, repos).
**TA0007 Discovery** — post-access enumeration of the app/host.
**TA0009 Collection** / **TA0010 Exfiltration** — T1530 *Data from Cloud Storage* (open
buckets), unauthorized data actually returned — the measured impact of a data-exposure finding.

## Boundaries

- Scope and rules of engagement override the matrix: a technique that is out of scope or against
  RoE is not performed, only noted as a gap.
- A technique tag does **not** upgrade a hypothesis to a finding. The finding gates still apply:
  it is confirmed only when actually triggered with reproducible evidence ([[finding-evidence]]).
- Prefer the **least** technique that proves the point; this platform's job is to demonstrate
  reachability and impact, not to run a full kill chain for its own sake.

## Write-back

- Add the `[ATT&CK <Txxxx> <name>]` tag inside each relevant fact/finding detail.
- Optionally keep one consolidating fact per tactic summarizing coverage ("TA0043: ports, DNS,
  certs, content covered; TA0001: 2 T1190 candidates open, 1 confirmed") so the planner and the
  report can see the chain at a glance.
