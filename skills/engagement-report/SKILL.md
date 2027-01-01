---
name: engagement-report
description: Invoke this skill to assemble the engagement-level deliverable from findings already recorded in ARTEX — an executive summary, a severity-ranked findings table, per-finding detail backed by captured evidence, remediation, and a retest checklist. This is the final report that ties the whole test together; the per-finding report bodies are written by the reporter agent, and this skill composes them into one auditable document.
---

# engagement-report: compose the auditable final deliverable

A penetration test is only as good as the report the client can act on. ARTEX already keeps every
finding bound to the assets and HTTP traffic that prove it, and the **reporter agent** writes a
detailed body per finding when `report_finding` fires. This skill composes those into the
engagement-level deliverable and guarantees every claim traces back to evidence.

## Boundaries (read first)

- **Evidence-bound, no invention.** Every finding, severity, and impact statement must trace to a
  recorded finding, its evidence quote, and the captured request/response. Do not add findings or
  inflate impact that the graph does not support. If a number lacks a denominator, fix it before
  it ships ([[finding-evidence]]).
- **Respect the proof basis.** Label each finding's basis (`executed-live` vs. inferred) honestly;
  unconfirmed leads go in an "observations / facts" section, not the findings table.
- **Client-facing tone.** Conservative, reproducible, remediation-first. No weaponization detail
  beyond what proves the issue.

## Step 1 — Gather the record

Pull the engagement state from ARTEX rather than from memory:

- `list_task_findings` / the findings list — every registered vulnerability with its severity,
  status, and finding_id.
- `get_task_graph` — the exploration graph (what was tried, coverage) and the asset graph (scope
  actually reached).
- Per finding: the reporter-written body, the evidence quotes, and `get_finding_traffic` for the
  request/response that justifies it.
- The scope/RoE facts and any coverage/negative facts (a precise "tested clean" is part of the
  story).

## Step 2 — Structure the document

1. **Executive summary** — plain-language: what was in scope, the testing window, the headline
   risk, counts by severity, and the single most important action. No jargon.
2. **Scope & methodology** — authorized targets (`smgeo.com.br`, `niceplanet.com.br`,
   `sirflor.com.br` or whatever the task scope lists), dates, approach, and explicit limitations
   (what was not tested and why, e.g. WAF-fronted areas, destructive classes excluded by RoE).
3. **Findings table** — ranked by severity; each row: id, title, affected asset, severity
   (+CVSS vector if used), status (open/retested). Register distinct entry points as distinct
   rows, mirroring how they were filed.
4. **Finding detail** — per finding: description, affected endpoint, reproduction (the exact
   request), evidence (the captured response quote), impact with its denominator, proof basis, the
   MITRE technique ([[mitre-attack-mapping]]), and remediation.
5. **Observations / hardening** — facts and weak oracles that are not findings but worth noting.
6. **Retest checklist** — one line per finding with the exact reproduction step, so a retest
   (the `retester` agent or a human) can confirm fix status deterministically.
7. **Appendix** — asset inventory reached, coverage summary, tooling.

## Step 3 — Rank and sanity-check

- Order by real risk (impact × exposure), not by tool severity labels. A bypassable WAF that
  exposes an auth flaw outranks an informational header.
- Verify each finding is still accurate — if in doubt, trigger a retest before it ships.
- Confirm remediation is specific and testable, not "validate input".

## Step 4 — Produce and write back

- Write the composed Markdown back into the engagement record (the report tooling / task report
  field), so it lives with the task and its evidence — not only in chat.
- If the operator wants a shareable copy, offer to publish it; do not leak scope or client detail
  to any external service without explicit approval.

## Write-back

- The deliverable itself is the output; persist it with the task so it is reproducible and
  auditable.
- **Fact** (`record_fact`): that the report was assembled, which findings it covers, and any gap
  you flagged (a finding missing evidence, a coverage hole) so it can be closed before delivery.
- Tag the reporting activity with [[mitre-attack-mapping]] for completeness of the ATT&CK coverage
  summary across the engagement.
