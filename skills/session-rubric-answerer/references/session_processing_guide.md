# Session Processing Guide

> ⛔ HARD RULE — READ BEFORE ANY OTHER STEP
> `xlsx_builder.py` is the ONLY production xlsx builder.
> Call it via `execute_code` — NEVER via `run_skill_script`.
> `run_skill_script` and `execute_code` are isolated sandboxes.
> Files written by `run_skill_script` are NEVER captured in `outputFiles`
> and CANNOT be delivered as downloads. Any xlsx built via `run_skill_script`
> produces a link to nothing. If you are about to call `run_skill_script`
> with the builder script — STOP and switch to `execute_code`.

**Canonical operational guide for session-rubric-answerer**
Last updated: 2026-11-12 — added §6 input.json delivery pattern (single-call xlsx build); §6 supersedes all previous batching guidance for the final delivery step.

---

## 1. Overview

This guide documents the proven end-to-end pattern for processing any discovery session transcript against the Master Rubric. It was written after a live session run that encountered and resolved three distinct failure modes, then updated with classification corrections from four Greg Hamm SME review sessions, then updated again (2026-11-04) with evidence source filter and screen-walk split rules after a session audit identified TownSq-description contamination in branch answers, then updated again (2026-11-12) with the input.json single-call delivery pattern proven on a 65-row session.

**Output:** One xlsx workbook per session, named `Assessment_{Branch}_Session{N}.xlsx`. Deliver as a **clickable download link** in chat via `render_content`.

---

## 2. Pre-flight Checklist

Confirm all items before running anything:

- [ ] User has provided a session number (or range)
- [ ] Session Mapping CSV is accessible (chat upload or attached data product)
- [ ] Transcript file is accessible (chat upload or attached data product)
- [ ] `references/greg_approved_classifications.md` loaded via `read_skill_resource`
- [ ] Data product name(s) confirmed against naming convention (Section 2c)

Do NOT proceed if any item is unchecked.

---

## 2c. Data Product Naming Convention

Match data product names exactly. Do not guess or abbreviate.

| Type | Pattern | Example |
|---|---|---|
| Per-session transcript + mapping | `{Company} - {Branch} - Session {N}` | `Vantaca - {Branch} - Session 6` |
| Company-wide common data | `{Company} Data Product - Common` | `Vantaca Data Product - Common` |
| Company branch common data | `{Company} - {Branch} Common` | `Vantaca - {Branch} Common` |
| Master Rubric session data | `{Company} - Master Rubric - Session {N}` | `Vantaca - Master Rubric - Session 6` |

**If the data product name does not match any pattern above, report the mismatch and ask for confirmation before proceeding. Do not query a data product whose name has not been confirmed.**

---

## 3. Step-by-Step Workflow

### Step 1 — Extract Session Rows via session-mapping-extractor

Call `session-mapping-extractor`'s `scripts/extract_session_rows.py` via `run_skill_script`:

```json
{ "session": <N> }
```

The script returns columns B–I sorted by `planned_question_id` then `priority`. Build the rubric_rows dict immediately:

```python
rubric_rows = {row['uid']: row for row in extracted_rows}
```

**Read all subsequent field values from `rubric_rows[uid]`. Do not read them from memory, transcript evidence, or data product search results.**

**Known column names:**

| Field key | CSV original name |
|---|---|
| `planned_question_id` | Planned Question ID |
| `planned_question` | Planned Question |
| `uid` | UID |
| `qid` | QID |
| `capability` | Capability |
| `dimension` | Dimension |
| `priority` | Priority |
| `exact_master_rubric_question` | Exact Master Rubric Question |
| `townsq_capability_what_townsq_supports_today` | TownSq Capability— what TownSq supports today |

**Expected row count per session:** 60–110 rows typical. If result is 0, check the session number filter value.

---

## 3a. Metadata Integrity Contract ⚠️ (MANDATORY — enforced before every batch build)

### Rule 1: Master Rubric Fields Are Read-Only — Never Derived

Copy the following fields verbatim, character-for-character, from the mapping CSV stored in `rubric_rows[uid]`:

| Output row field | Source — `rubric_rows[uid]` key |
|---|---|
| `uid` | `uid` |
| `qid` | `qid` |
| `session` | `session` |
| `planned_question_id` | `planned_question_id` |
| `capability` | `capability` |
| `dimension` | `dimension` |
| `priority` | `priority` |
| `discovery_question` | `exact_master_rubric_question` |
| `townsq_capability` | `townsq_capability_what_townsq_supports_today` |

**If a CSV field is empty or null → output field is blank. Never substitute.**
**If a CSV field was not retrieved → STOP. Re-query before proceeding. Do not fill from memory.**

### Rule 2: Answer–UID Binding

Every `branch_answer` is bound to one specific `(uid, exact_master_rubric_question)` pair.

Before writing any branch answer:
1. Re-read `exact_master_rubric_question` for that UID from `rubric_rows[uid]`.
2. Confirm the transcript evidence cited is an answer to that specific question.
3. Do not reuse one evidence chunk as the answer for a different UID's question.

### Rule 3: TownSq Capability Is Also Read-Only

Source `townsq_capability` exclusively from `rubric_rows[uid]['townsq_capability_what_townsq_supports_today']`. Do not rewrite, paraphrase, or supplement it from data product search results.

### Rule 4: Validation Gate Before Every Build

Before passing rows to `execute_code`, confirm each row:

- [ ] `row['uid']` == `rubric_rows[uid]['uid']` — exact match
- [ ] `row['dimension']` == `rubric_rows[uid]['dimension']` — exact string
- [ ] `row['discovery_question']` == `rubric_rows[uid]['exact_master_rubric_question']` — exact string
- [ ] `row['townsq_capability']` == `rubric_rows[uid]['townsq_capability_what_townsq_supports_today']` — exact string
- [ ] `row['branch_answer']` Source citation references evidence relevant to `row['discovery_question']`

Print a one-line pre-build report before the `execute_code` call.

---

### Step 2 — Load Greg-Approved Classifications

```
read_skill_resource(skillId, "references/greg_approved_classifications.md")
```

Hold in context for the full run.

### Step 3 — Fetch Transcript Evidence (Batched by Topic)

**Do NOT load the full transcript in one call.** Use 3–4 targeted `get_information_from_dataProduct` calls per topic cluster.

**Context scoping (GR-2):** Interpret all evidence through the lens of HOA/community management.

**System-of-record tagging (GR-3):** Tag each evidence piece: `[StrongRoom]`, `[VendorSmart]`, `[native Vantaca]`, `[Stripe]`, `[other]`.

#### ⚠️ Evidence Source Filter (MANDATORY after every data product query)

After each `get_information_from_dataProduct` call, inspect every returned chunk's source filename and discard non-transcript chunks before using any evidence.

**Valid transcript file extensions: `.docx`, `.vtt`, `.md`**

**Discard a chunk immediately if its source file:**
- Has an `.xlsx` or `.csv` extension
- Contains any of these patterns in its filename: `MasterRubric`, `plain`, `mapping`, `Associa`, `Rubric`, `Crosswalk`, `Facilitator`, `Guide`
- Is written in third-person product-documentation style (opens with "✅", "⚠️", or a TownSq product name as the subject of a capability description)

**Only use chunks whose source filename contains the branch/client name and `Session`** — e.g., `{Company} - Vantaca Prediscovery Phase 2 - Session 3.docx`, `{Branch}_Session6.vtt`.

Log the filenames of all retained and discarded chunks before proceeding to Step 3b.

---

### Step 3b — Anchor Evidence to UIDs ⚠️ (MANDATORY before extracting answers)

After fetching and filtering transcript evidence, before writing any branch answer:

1. List every UID and its `exact_master_rubric_question` from `rubric_rows`.
2. For each retained evidence chunk, identify which specific UID(s) it is relevant to.
3. Write each branch answer only from evidence relevant to that UID's own question.
4. Do NOT reuse one evidence chunk as the answer for a different UID's question.

---

### Step 4 — Build answered_rows in memory

Accumulate ALL rows as a Python list of dicts in memory — do NOT build partial xlsx files at this stage. Every row must have:

- All metadata fields copied verbatim from `rubric_rows[uid]`
- `branch_answer` grounded in transcript evidence
- `classification`, `assessor_notes`, `proximity` from branch-assessor-skills
- `hitl` flag set correctly

Do not call `execute_code` for xlsx until ALL rows are ready. See §6 for the delivery call.

### Step 5 — Extract Branch Answers

For each row:
1. Read `exact_master_rubric_question` for this UID from `rubric_rows[uid]`. Answer that question only.
2. Check `references/greg_approved_classifications.md` for topic rulings.
3. Use `planned_question` (col C) as the transcript search key to locate evidence.
4. Scope evidence to `capability` (col F) and `dimension` (col G).
5. Process rows in priority order: P0 → P1 → P2 → P3.
6. Tag system of record in the Source line (GR-3).
7. Write `branch_answer` in first-person plural.
8. If partial: append `"\n\nGAPS: {what is missing}"`
9. If not found: `"Not Found — {brief reason}\n\nSource: {file}\n\nGAPS: {topic} not discussed"`
10. Set `answer_confidence`, `answer_has_gaps`, `answer_not_found`.

#### ⚠️ Screen-Walk Split Rule (MANDATORY for live-demonstration sessions)

**The test for every sentence before writing it into `branch_answer`:**
> *Is TownSq / the platform the grammatical subject of this sentence?*
> - **Yes** → Do NOT put it in `branch_answer`. Rewrite with the staff member as subject, or write Not Found.
> - **No** → it is a branch action. It belongs in `branch_answer`.

#### ⚠️ Branch Answer Must Not Describe TownSq

`branch_answer` answers *"What does the branch do today?"* — always in first-person plural ("We…"). Never opens with a TownSq feature description, navigation instruction, or feature inventory.

---

## 6. Final xlsx Delivery — The input.json Pattern (MANDATORY)

> ⛔ THIS IS THE ONLY CORRECT DELIVERY PATTERN. Proven on a 65-row session (2026-11-12, delivered in one call).

### Why sandboxes break multi-call approaches

Every `execute_code` call runs in a **completely fresh, isolated sandbox**. Files written in call #1 do not exist in call #2. There is no shared filesystem between calls.

This means:
- Writing `batch_a.json` in call #1 and reading it in call #2 → `FileNotFoundError`
- Embedding all rows as Python dict literals inside `code=` → silent failure or character-limit truncation on 50+ row sessions
- Building partial files across multiple calls and merging → merge call has no files to read

### The correct pattern — one call, data via input=

```python
execute_code(
    code  = """
import json, openpyxl
# ... builder logic (keep lean — logic only, ~30 lines) ...
data = json.load(open("input.json"))   # ← data arrives here, injected at startup
rows = data["rows"]
# ... build xlsx ...
wb.save(f"Assessment_{data['branch']}_Session{data['session']}.xlsx")
print(f"OK: {len(rows)} rows written.")
""",
    input = {
        "branch": "<branch name>",
        "session": <N>,
        "rows": [ ...all row dicts... ]   # ← ALL rows in one payload
    }
)
```

**Why this works:**
- The `input` parameter is serialised to `input.json` and **injected into the sandbox before the script starts**
- The JSON payload limit for `input` is much larger than the Python `code` string limit
- Logic (code, ~30 lines) is separated from data (input, all rows as JSON)
- 65+ rows fit comfortably; no batching or merging needed
- One call → one file → one blobKey → one download

### Anti-patterns — never do these

```python
# ❌ WRONG: row data embedded in code string
execute_code(code="rows = [{'uid':'Q0001', ...65 rows...}]\nbuild(rows)")

# ❌ WRONG: writing files between calls — next sandbox is empty
execute_code(code="json.dump(all_rows, open('rows.json','w'))")   # call 1
execute_code(code="rows = json.load(open('rows.json'))")          # call 2 — FileNotFoundError

# ❌ WRONG: partial builds and merging — merge sandbox has no files
execute_code(code="build(rows_a)")  # call 1 — file gone
execute_code(code="merge()")        # call 2 — nothing to merge
```

### Pre-flight checklist before the delivery call

- [ ] All row dicts are assembled in memory as a Python list
- [ ] Every `discovery_question` is verbatim from `rubric_rows[uid]['exact_master_rubric_question']`
- [ ] Every `townsq_capability` is verbatim from `rubric_rows[uid]['townsq_capability_what_townsq_supports_today']`
- [ ] All rows passed as `input={"rows": [...]}` — NOT embedded in `code=`
- [ ] Builder script reads `json.load(open("input.json"))` — not hardcoded variables
- [ ] Row count == `len(rubric_rows)` — asserted before the call
- [ ] No UID absent from `rubric_rows` — asserted before the call

### After the call — check outputFiles before claiming delivery

```python
if not output_files:
    raise RuntimeError("outputFiles empty — build failed silently. Check stderr/exitCode.")

render_content(
    displayType = "download",
    content     = output_files[0]["blobKey"],   # ← blobKey, not base64
    ...
)
```

**Never claim delivery if `outputFiles` is empty. Never use base64 for xlsx delivery.**

---

## ⚠️ Classification Field Contract (MANDATORY)

`"HITL"` is NOT a valid value for the `classification` field.

For HITL rows: `"classification": ""` + `"hitl": true` + `[HITL: <reason>]` in `assessor_notes`.

---

## 4. Output Column Schema (13 columns, fixed order)

| # | Column | Field key | Source |
|---|---|---|---|
| 1 | UID | `uid` | Copied verbatim from CSV |
| 2 | QID | `qid` | Copied verbatim from CSV |
| 3 | Session | `session` | Copied verbatim from CSV |
| 4 | Planned Question ID | `planned_question_id` | Copied verbatim from CSV |
| 5 | Capability | `capability` | Copied verbatim from CSV |
| 6 | Dimension | `dimension` | Copied verbatim from CSV |
| 7 | Priority | `priority` | Copied verbatim from CSV |
| 8 | Discovery Question | `discovery_question` | Copied verbatim from CSV |
| 9 | Branch Answer | `branch_answer` | AI-written — grounded in transcript |
| 10 | TownSq Capability | `townsq_capability` | Copied verbatim from CSV |
| 11 | Classification | `classification` | AI-written by branch-assessor-skills |
| 12 | Assessor Notes | `assessor_notes` | AI-written by branch-assessor-skills |
| 13 | Proximity | `proximity` | AI-written by branch-assessor-skills |

---

## 7. Known Failure Modes and Fixes

| Failure | Cause | Fix |
|---|---|---|
| `FileNotFoundError: input.json` or `batch_a.json` | Tried to read a file written in a previous sandbox | Use `input=` parameter — data must travel with the call that uses it |
| Silent failure / empty outputFiles | Row data embedded in `code=` string hit character limit | Move all row data to `input={"rows":[...]}` parameter |
| Merge step finds no files | Multi-call batch approach — files don't persist | Build everything in one call using `input=` pattern (§6) |
| Response cut off mid-run | Payload too large for `code=` string | Move data to `input=` — it has a much higher limit |
| Transcript evidence missing | Single broad query | Use 3–4 targeted topic-cluster queries |
| 0 rows from mapping CSV | Session stored as number, queried as string | Check sample values in getSpreadsheetInfo output |
| "HITL" in Classification cell | `classification` set to `"HITL"` | Set `"classification": ""` + `"hitl": true` |
| `outputFiles` empty after `execute_code` | Script errored silently | Check stderr and exitCode. Stop. Never claim delivery. |
| render_content produces empty download | blobKey not used correctly | Use `outputFiles[0].blobKey` as content — not base64 |
| Over-generation of FB | FB bias applied before checking integrations | Check GR-1 first |
| Wrong context | AI evaluating business-client features | Scope to HOA community management (GR-2) |
| StrongRoom/Vantaca conflation | Treating StrongRoom as native Vantaca | Tag system of record in Source lines (GR-3) |
| Wrong Dimension or Discovery Question | Fields derived from context instead of CSV | Read from `rubric_rows[uid]`. Run Rule 4 gate. |
| TownSq Capability rewritten | AI paraphrased from search results | Read from `rubric_rows[uid]` only |
| Branch answer addresses wrong question | Evidence not anchored to UID | Follow Step 3b |
| Branch answer describes TownSq | Non-transcript chunks used as evidence | Apply Evidence Source Filter (Step 3) |
| Branch answer opens with "TownSq supports…" | Screen-walk session | Apply Screen-Walk Split Rule (Step 5) |

---

## 8. Transcript Evidence Quality Rules

- Cite speaker and timestamp for every answer.
- Tag system of record in every Source line.
- Scope to community management context.
- Do not use chunks from non-transcript files as branch evidence.
- Do not use the TownSq capability column as branch evidence.
- Synthesize only explicit statements. Do not infer.
- `Not Found` is valid when the transcript is genuinely silent.
- Append a GAPS line when sub-parts are unanswered.
- **branch_answer is always first-person plural ("We…").**

---

## 9. Assessor Note Format

```
BRANCH: <clause from branch answer>
TOWNSQ: <clause from TownSq capability; name system>
DELTA: <which facets differ>
WHY <CODE>: <one sentence>
[Also requires: <secondary config or FB automation layer>]
[GR-N: <Greg-Approved Rule applied>]
[HITL: <reason — only on blank-classification rows>]
[RECOMMENDATION: <improvement note>]
Confidence: <High | Medium | Low> (<what is solid; what is not>)
```

Write Proximity in col 13, not inside Assessor Notes. Do not use "non-negotiable" (GR-6).

---

## 10. Greg-Approved Classifications Reference

See `references/greg_approved_classifications.md`. Load at Step 2.

GR-1 (integration = AC) | GR-2 (community context) | GR-3 (systems distinct) | GR-4 (exception automation = FB on AC) | GR-5 (portal retirement = FB) | GR-6 (no non-negotiable) | GR-7 (14 confirmed topics).

---

## 11. Reference Runs

Add a row here each time a session is successfully processed. These runs are the authoritative benchmarks for expected row counts, capability groups, and classification distributions.

| Date | Branch | Session | Rows | UID Range | Capabilities | AC | PC | FB | NA | Blank(HITL) | Transcript |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 2026-11-12 | {Branch} | 5 | 65 | Q1010–Q1074 | Maintenance/WO, Insurance Tracking, Property/Assoc Details, Work Intake/Escalation | 38 | 21 | 5 | 0 | 1 | `{Company} - Vantaca PreDiscovery Phase 2 - Session 5 - Maintenance Issues, Vendors, and Field Work.docx` |
| 2026-09-10 | {Branch} | 6 (Run 1) | 39 | — | Management Fee Admin (6.15) | 14 | 3 | 18 | 4 | 7 | `{Company} _ Financial Operations Discovery - Session 6.vtt` |
| 2026-09-10 | {Branch} | 6 (Run 2) | 32 | — | Systems (6.12.9), Supply Charges (6.8), Reimbursables (6.9) | 18 | 3 | 8 | 3 | 14 | `{Company} _ Financial Operations Discovery - Session 6.vtt` |

> **Note:** `{Branch}` and `{Company}` above refer to the actual branch/company processed on those dates. Replace with the real names when this guide is instantiated for a specific engagement.
