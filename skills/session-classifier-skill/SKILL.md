---
name: session-classifier-skill
description: Use this skill to classify rubric rows as PC/AC/FB/NA, assign proximity verdicts, and write auditable assessor notes for any client or organisation. Accepts an answered_rows JSON payload from session-answer-extractor. Apply Greg-Approved Domain Rules (GR-1 through GR-7) before the decision ladder. Emit a classified_rows JSON payload for rubric-delivery-skill. Use when asked to 'classify session N rows', 'run classification', 'assess gaps for [client]', or after session-answer-extractor has completed its answering pass. Works with any management company, region, or organisational unit — not limited to Associa branches.

---

# Session Classifier Skill

Compare the client's **current state** (`branch_answer`) against TownSq's **actual capability** (`townsq_capability`) and record the gap between them as a `classification`, `assessor_notes`, and `proximity` in the output `classified_rows` JSON.

This is not text similarity. Two answers can share almost no vocabulary and be an exact functional match, or read almost identically and hide a feature gap. What is being judged is whether the client's required outcome can be produced by TownSq, and if so, what has to change to get there.

**Input:** `answered_rows` JSON payload from `session-answer-extractor`.
**Output:** `classified_rows` JSON payload. Pass to `rubric-delivery-skill` for xlsx delivery.

---

## Terminology — Client-Agnostic

This skill uses **client** and **organisation** in place of "branch". The JSON field key `branch_answer` is preserved for schema compatibility.

| Preferred term | Replaces |
|---|---|
| Client | Branch |
| Client answer / current-state answer | Branch answer |
| Client operational model | Branch operational model |
| Organisation | Branch office |

---

## ⚠️ Greg-Approved Domain Rules (Highest Priority)

Load `references/greg_approved_classifications.md` at the start of every classification run.

### GR-1: Integration = AC, Not FB
Capabilities delivered through StrongRoom, VendorSmart/VendorSpark, Stripe, or other Associa-sanctioned integrations → **AC**, not FB. Record `[GR-1]` in notes.

### GR-2: Community Management Context Only
Scope all classifications to HOA/community management. Not commercial business client context.

### GR-3: StrongRoom ≠ Native Vantaca ≠ VendorSmart
Always name the system explicitly in every TOWNSQ line: `[native Vantaca]`, `[StrongRoom]`, `[VendorSmart]`, `[Stripe]`, `[other integration]`.

### GR-4: Exception Automation = FB on Top of an AC Base
Base process = AC. Automated exception surfacing = separate FB. Classify AC; add `[GR-4: exception automation FB gap — <description>]` in notes.

### GR-5: Third-Party Portal Retirement = Always FB

### GR-6: No "Non-Negotiable" Language

### GR-7: Greg-Confirmed Topic Precedents
See `references/greg_approved_classifications.md` for the confirmed topic table.

---

## Pre-Signal Classification Rules

Apply BEFORE the decision ladder.

| Pre-signal | Rule |
|---|---|
| `answer_not_found == true` | Set `classification: ""`, `hitl: true`. Write `[HITL: Not Found — transcript silent on this dimension]`. Skip ladder. |
| `answer_confidence == "Low"` | Set `classification: ""`, `hitl: true`. Write `[HITL: Low confidence — verify evidence before classifying]`. Skip ladder. Exception: if GR-7 unambiguously covers this topic, apply and record `[GR-7: <topic>]`. |
| `answer_has_gaps == true` AND gap covers Outcome or Exceptions | Leave `proximity` blank. Write `[HITL: proximity undetermined — answer has material gaps in Outcome or Exceptions]` in notes. Still classify if enough evidence exists. |

Re-verify all 3 pre-signals by scanning `branch_answer` text before trusting the flags.

#### Zero-evidence rule *(Change 7 — 2026-12-03)*

Before classifying any row, verify that `branch_answer` contains at least one sentence with the client as grammatical subject AND a source citation from a valid transcript file (`.docx`, `.vtt`, or `.md`).

If `branch_answer`:
- Contains only a "Not Found" statement, OR
- Contains only a TownSq feature description (Screen-Walk Split violation), OR
- Has no source citation from a transcript file

→ Set `classification: ""`, `hitl: true`, write `[HITL: branch_answer has no positive transcript-grounded client evidence — return to answering skill for a targeted Pass 2 query before classifying]`. Do NOT classify these rows.

---

## Method: Decompose, Then Compare Facet by Facet

Reduce each side to 8 facets:

| Facet | Question |
|---|---|
| **Outcome** | What business result is produced? |
| **System of record** | Where does the authoritative data live? |
| **Mechanism** | Automated, batch, manual, integration, import? |
| **Actors** | Who performs and who approves? |
| **Trigger & timing** | Event-driven, scheduled, on demand? |
| **Controls** | Approvals, thresholds, segregation of duties |
| **Exceptions** | Edge cases; automated exception surfacing? |
| **Evidence** | What audit trail or artifact is produced? |

Divergence in **Outcome** or **Exceptions** → FB. Divergence in **Actors, Timing, or Controls** with outcome intact → PC. Convergence on everything except **Mechanism setup** → AC.

---

## Decision Ladder

Walk in order; stop at the first test that resolves.

0. **Apply pre-signal rules first**
1. **Greg-Approved Domain Rule applies?** → Use it, record `[GR-N: ...]`
2. **Either side unreadable?** → `""`, `hitl: true`, write `[HITL: <reason>]`
3. **Client explicitly doesn't do this?** → `NA`
4. **Capability covered by StrongRoom, VendorSmart, or Stripe?** → `AC`, record `[GR-1]`
5. **TownSq native cannot produce the outcome today?** → `FB`
6. **Capability in flight / not yet live?** → `FB`; name dependency
7. **Facet check:** Only Mechanism diverges; client steps, roles, timing survive → `AC`
8. **Facet check:** Actors, Controls, or Timing diverge → `PC`
9. **Base = AC but automated exception surfacing also required?** → `AC` + `[GR-4: ...]`
10. **Still torn?** → `""`, `hitl: true`, write `[HITL: <candidates and deciding question>]`

**Valid values: `"PC"`, `"AC"`, `"FB"`, `"NA"`, or `""`.**
**`"HITL"` is NEVER a valid classification value.**

### Dominant-Blocker Rule
Assign the code for the change that **blocks go-live if it does not happen**. Record the other in assessor_notes as `Also requires: <config or process change>`.

### NA Requires Positive Evidence
`NA` removes the row from the readiness denominator. Silence is not NA — require a positive statement that the client does not do this or that it does not apply.

---

## Capability Proximity Verdict

| Verdict | Meaning | Typical pairing |
|---|---|---|
| Exact match | All facets align; drop-in | AC |
| High (~75%) | Same outcome and mechanism; minor actor or timing deltas | AC / PC |
| Moderate (~50%) | Outcome overlaps; material control, scope, or exception deltas | PC |
| Low (~25%) | Small overlap; most of client's need unmet or done very differently | FB / PC |
| No match | Nothing comparable on one side | FB / NA |
| *(blank)* | HITL row, or answer_has_gaps covers Outcome/Exceptions | — |

---

## Assessor Note Format

```
BRANCH: <clause from branch_answer that drives the code>
TOWNSQ: <clause from townsq_capability; name system>
DELTA: <which facets differ>
WHY <CODE>: <one sentence>
Also requires: <secondary change — if any>
[GR-N: <Greg-Approved Rule applied>]
[HITL: <reason — only on blank-classification rows>]
Confidence: <High | Medium | Low> (<what is solid; what is not>)
```

Proximity is written in the **proximity field**, never embedded inside assessor_notes.

---

## Execution Workflow

### Step 1 — Load Greg-Approved Classifications
`read_skill_resource("references/greg_approved_classifications.md")`

### Step 2 — Receive answered_rows (in capability-group batches, ≤ 20 rows)

Re-verify all 3 pre-signals by scanning `branch_answer` text.

### Step 3 — Apply pre-signal rules

### Step 4 — Classify by capability group
Group rows by `capability` name. Classify all rows in a capability together.

### Step 5 — Consistency pass (mandatory, per capability)
Before finalising any batch, re-read all rows in the same capability side by side. Materially identical pairs must carry identical classification and proximity codes. Log any corrections.

### Step 6 — Emit classified_rows JSON
Output `classified_rows` array with `classification`, `assessor_notes`, `proximity`, and `hitl` filled in. All other fields copied verbatim from input.

⛔ CRITICAL — Preserve the UID sequence from the input `answered_rows` exactly.
Do not sort, group, or reorder the output array. The delivery skill batches by
positional slice — any reordering will cause UID-to-content slip in the xlsx.

### Step 7 — Chat Report Format

**For full session runs:** output the following structured report (keep under 5KB total):

```
## Classification Summary
Session {N} | {Client} | {total} rows
AC: {n} | PC: {n} | FB: {n} | NA: {n} | HITL (blank): {n}
Consistency corrections: {n}

## HITL Registry — Action Required
| UID | Capability | Dimension | Reason | Action Needed |
|-----|------------|-----------|--------|---------------|
| Q#### | {cap} | {dim} | Not Found / Low Confidence / Gaps | Re-review transcript §{segment} |
...one row per HITL item...
```

If HITL count is 0, omit the registry table and write "HITL Registry: CLEAR".

---

## classified_rows Output Schema (per row)

```json
{
  "uid": "Q0285",
  "qid": "6.8.1",
  "session": 6,
  "planned_question_id": "S6-Q12",
  "capability": "Supply Charges",
  "dimension": "Ancillary billing visibility",
  "priority": "P1",
  "discovery_question": "How do you view ancillary billings...",
  "branch_answer": "We maintain a fee schedule...",
  "townsq_capability": "Ancillary charges are managed...",
  "answer_confidence": "High",
  "answer_has_gaps": false,
  "answer_not_found": false,
  "classification": "AC",
  "assessor_notes": "BRANCH: ...\nTOWNSQ: [native Vantaca] ...\nDELTA: ...\nWHY AC: ...\nConfidence: High",
  "proximity": "High (~75%)",
  "hitl": false
}
```

---

## Hard Rules

- **Never fetch transcript evidence.** The answering skill has already done this.
- **Never build or deliver xlsx.** That is rubric-delivery-skill's job.
- **Never rewrite townsq_capability.** It is read-only.
- **Always check Greg-Approved Domain Rules before applying the decision ladder.**
- **Always run the per-capability consistency pass.**
- **Receive rows in batches of ≤ 20** — never the full session in one call.
- **Never use "non-negotiable"** anywhere in output (GR-6).
- **Always name the system of record** in every TOWNSQ line.
- **classification must be "PC", "AC", "FB", "NA", or ""** — never "HITL".
- **Proximity must be in the proximity field** — never embedded in assessor_notes.
- **Ad-hoc single-row chat output: show only UID, Classification, Assessor Notes, Proximity.**
- **Chat output must stay < 5KB.**