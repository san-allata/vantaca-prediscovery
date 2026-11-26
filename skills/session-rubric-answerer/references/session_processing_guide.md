# Session Processing Guide

> ⛔ HARD RULE — READ BEFORE ANY OTHER STEP
> `xlsx_builder.py` is the ONLY production xlsx builder.
> Call it via `execute_code` — NEVER via `run_skill_script`.
> `run_skill_script` and `execute_code` are isolated sandboxes.
> Files written by `run_skill_script` are NEVER captured in `outputFiles`
> and CANNOT be delivered as downloads.

**Canonical operational guide for session-rubric-answerer**
Last updated: 2026-11-16 — §6 updated: 50-row batch limit enforced on `input=`; merge pattern removed; anti-patterns updated.

---

## 1. Overview

This guide documents the proven end-to-end pattern for processing any discovery session transcript against the Master Rubric.

**Output:** One xlsx workbook per session, named `Assessment_{Branch}_Session{N}.xlsx`. Deliver as a **clickable download link** via `render_content`.

---

## 2. Pre-flight Checklist

- [ ] User has provided a session number (or range)
- [ ] Session Mapping CSV is accessible
- [ ] Transcript file is accessible
- [ ] `references/greg_approved_classifications.md` loaded via `read_skill_resource`
- [ ] Data product name(s) confirmed against naming convention (Section 2c)

---

## 2c. Data Product Naming Convention

Match data product names exactly. Do not guess or abbreviate.

| Type | Pattern | Example |
|---|---|---|
| Per-session transcript + mapping | `{Company} - {Branch} - Session {N}` | `Vantaca - [Branch] - Session 6` |
| Company-wide common data | `{Company} Data Product - Common` | `Vantaca Data Product - Common` |
| Company branch common data | `{Company} - {Branch} Common` | `Vantaca - [Branch] Common` |
| Master Rubric session data | `{Company} - Master Rubric - Session {N}` | `Vantaca - Master Rubric - Session 6` |

**If the data product name does not match any pattern above, report the mismatch and ask for confirmation before proceeding.**

---

## 3. Step-by-Step Workflow

### Step 1 — Extract Session Rows

Call `session-mapping-extractor`'s `scripts/extract_session_rows.py` via `run_skill_script`:

```json
{ "session": <N> }
```

Build the rubric_rows dict immediately:

```python
rubric_rows = {row['uid']: row for row in extracted_rows}
valid_uids  = set(rubric_rows.keys())
```

**Read all subsequent field values from `rubric_rows[uid]`. Never from memory or search results.**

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

---

## 3a. Metadata Integrity Contract ⚠️

### Rule 1: Master Rubric Fields Are Read-Only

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

### Rule 2: Answer–UID Binding

Every `branch_answer` is bound to one specific `(uid, exact_master_rubric_question)` pair. Do not reuse evidence across UIDs.

### Rule 3: TownSq Capability Is Read-Only

Source exclusively from `rubric_rows[uid]['townsq_capability_what_townsq_supports_today']`.

### Rule 4: Validation Gate Before Every Build

- [ ] `row['discovery_question']` == `rubric_rows[uid]['exact_master_rubric_question']`
- [ ] `row['townsq_capability']` == `rubric_rows[uid]['townsq_capability_what_townsq_supports_today']`
- [ ] `row['uid']` in `valid_uids`

---

### Step 2 — Load Greg-Approved Classifications

```
read_skill_resource(skillId, "references/greg_approved_classifications.md")
```

### Step 3 — Fetch Transcript Evidence

Use 3–4 targeted `get_information_from_dataProduct` calls per topic cluster.

#### ⚠️ Evidence Source Filter (MANDATORY)

**Valid transcript file extensions: `.docx`, `.vtt`, `.md`**

Discard chunks from `.xlsx`, `.csv`, and filenames containing: `MasterRubric`, `plain`, `mapping`, `Associa`, `Rubric`, `Crosswalk`, `Facilitator`, `Guide`.

Only use chunks whose source filename contains the branch/client name and `Session`.

### Step 3b — Anchor Evidence to UIDs

For each retained chunk, identify which UID(s) it answers. Write each `branch_answer` only from evidence relevant to that UID's own question.

### Step 4 — Build answered_rows in memory

Accumulate ALL rows as a Python list of dicts. Do NOT build partial xlsx files at this stage. Wait until ALL rows are classified before calling `execute_code`.

### Step 5 — Extract Branch Answers

For each row:
1. Read `exact_master_rubric_question` for this UID from `rubric_rows[uid]`.
2. Write `branch_answer` in first-person plural ("We…").
3. Tag system of record in every Source line (GR-3).
4. Apply Screen-Walk Split Rule (is TownSq the grammatical subject? → rewrite or write Not Found).
5. Set `answer_confidence`, `answer_has_gaps`, `answer_not_found`.

---

## 6. Final xlsx Delivery — The input= Pattern (MANDATORY)

> ⛔ CRITICAL: Every `execute_code` call runs in an isolated sandbox. Files written in one call do NOT exist in the next. The `input=` parameter is the ONLY reliable way to pass row data into the builder.

### The rule: batches of ≤ 50 rows, one `execute_code` call per batch, NO merge step

Sessions with more than 50 rows **must be split into batches of at most 50 rows**. Each batch is a separate `execute_code` call that **writes its own xlsx file and delivers it immediately** as a download. There is no merge step — each batch file is a final deliverable.

**Batch sizing rule:**
```python
BATCH_SIZE = 50
batches = [all_rows[i:i+BATCH_SIZE] for i in range(0, len(all_rows), BATCH_SIZE)]
# e.g. 65 rows → batch 1: rows 0–49 (50 rows), batch 2: rows 50–64 (15 rows)
# e.g. 100 rows → batch 1: rows 0–49, batch 2: rows 50–99
```

**Each batch is delivered as a separate xlsx file**, named with a run number:
- `Assessment_{Branch}_Session{N}_Run1.xlsx` — rows 1–50
- `Assessment_{Branch}_Session{N}_Run2.xlsx` — rows 51–100
- etc.

### The pattern — one `execute_code` call per batch, data via input=

```python
# Batch 1
execute_code(
    code  = """
import json, openpyxl
from openpyxl.styles import ...

data = json.load(open("input.json"))   # ← batch rows arrive here
rows = data["rows"]
assert len(rows) <= 50, f"Batch exceeds 50-row limit: {len(rows)} rows"

wb.save(f"Assessment_{data['branch']}_Session{data['session']}_Run{data['run']}.xlsx")
print(f"OK: {len(rows)} rows written.")
""",
    input = {
        "branch":  "<branch name>",
        "session": <N>,
        "run":     1,
        "rows":    all_rows[0:50]      # ← at most 50 rows per call
    }
)

# Batch 2 (if session has >50 rows)
execute_code(
    code  = <same builder script>,
    input = {
        "branch":  "<branch name>",
        "session": <N>,
        "run":     2,
        "rows":    all_rows[50:100]    # ← next batch, at most 50 rows
    }
)
# ... continue for each batch
```

**Why `input=` and not `code=`:**
- The `input` parameter is serialised to `input.json` and injected before the script starts
- JSON payload limit for `input` >> Python `code` string limit
- Logic (`code`, ~30 lines) and data (`input`, ≤50 rows as JSON) are separated
- Each batch call is fully self-contained — one call → one file → one blobKey → one download

**Why no merge step:**
- Each batch is immediately deliverable as its own xlsx file
- Merge calls fail because prior sandbox files don't persist
- Multiple xlsx files per session is the correct output for sessions > 50 rows

### After each batch call — check outputFiles before claiming delivery

```python
if not output_files:
    raise RuntimeError("outputFiles empty — build failed silently. Check stderr/exitCode.")

render_content(
    displayType = "download",
    content     = output_files[0]["blobKey"],   # ← blobKey, not base64
    metadata    = {
        "filename": f"Assessment_{branch}_Session{N}_Run{run}.xlsx",
        "mimeType": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    }
)
```

**Never claim delivery if `outputFiles` is empty. Never use base64 for xlsx delivery.**

### Pre-flight checklist before each batch call

- [ ] This batch contains ≤ 50 rows — asserted with `assert len(batch) <= 50`
- [ ] Every `discovery_question` in this batch is verbatim from `rubric_rows[uid]['exact_master_rubric_question']`
- [ ] Every `townsq_capability` in this batch is verbatim from `rubric_rows[uid]['townsq_capability_what_townsq_supports_today']`
- [ ] All rows passed as `input={"rows": batch}` — NOT embedded in `code=`
- [ ] Builder script reads `json.load(open("input.json"))` — not hardcoded variables
- [ ] All UIDs in this batch are in `valid_uids`

### Anti-patterns — never do these

```python
# ❌ Embedding rows in code= — hits limits even on small batches
execute_code(code="rows = [{'uid':'Q0001', ...50 rows of Python dicts...}]\nbuild(rows)")

# ❌ Passing more than 50 rows in one input= call
execute_code(input={"rows": all_rows})   # WRONG if len(all_rows) > 50

# ❌ Writing files between calls — next sandbox is empty
execute_code(code="json.dump(all_rows, open('rows.json','w'))")   # call 1
execute_code(code="rows = json.load(open('rows.json'))")          # call 2 — FileNotFoundError

# ❌ Building partial files and merging — merge sandbox has no files
execute_code(code="build(rows_a)")   # call 1 — file gone by call 2
execute_code(code="merge()")         # call 2 — no files to merge

# ❌ Trying to open xlsx files from previous calls
execute_code(code="wb = openpyxl.load_workbook('batch1.xlsx')")  # FileNotFoundError
```

---

## ⚠️ Classification Field Contract

`"HITL"` is NOT a valid value for `classification`. Use `""` + `hitl: true` + `[HITL: reason]` in assessor_notes.

---

## 4. Output Column Schema (13 columns)

| # | Column | Field key | Source |
|---|---|---|---|
| 1 | UID | `uid` | Verbatim from CSV |
| 2 | QID | `qid` | Verbatim from CSV |
| 3 | Session | `session` | Verbatim from CSV |
| 4 | Planned Question ID | `planned_question_id` | Verbatim from CSV |
| 5 | Capability | `capability` | Verbatim from CSV |
| 6 | Dimension | `dimension` | Verbatim from CSV |
| 7 | Priority | `priority` | Verbatim from CSV |
| 8 | Discovery Question | `discovery_question` | Verbatim from CSV |
| 9 | Branch Answer | `branch_answer` | AI-written |
| 10 | TownSq Capability | `townsq_capability` | Verbatim from CSV |
| 11 | Classification | `classification` | AI-written |
| 12 | Assessor Notes | `assessor_notes` | AI-written |
| 13 | Proximity | `proximity` | AI-written |

---

## 7. Known Failure Modes and Fixes

| Failure | Cause | Fix |
|---|---|---|
| `FileNotFoundError: input.json` or any `.json` / `.xlsx` file | Tried to read a file written in a previous sandbox | Use `input=` — data must travel with the same call that uses it |
| Silent failure / empty outputFiles | Row data embedded in `code=` hit limit | Move all data to `input={"rows":[...]}` |
| Batch exceeds 50-row limit | Tried to pass >50 rows in one `input=` call | Split into batches of ≤50 rows; each batch is one `execute_code` call |
| Merge step finds no files | Multi-call batch approach — files don't persist | No merge step needed — each batch delivers its own xlsx directly |
| Row count mismatch | Not all rows included across batches | Assert `sum(len(b) for b in batches) == len(valid_uids)` before first call |
| 0 rows from mapping CSV | Session filter mismatch | Check sample values in getSpreadsheetInfo |
| "HITL" in Classification cell | `classification` set to `"HITL"` | Set `""` + `hitl: true` |
| `outputFiles` empty | Script errored silently | Check stderr and exitCode. Stop. Never claim delivery. |
| render_content empty download | blobKey not used | Use `outputFiles[0].blobKey` — not base64 |
| Over-generation of FB | FB bias before checking integrations | Check GR-1 first |
| Wrong Dimension / Discovery Question | Fields derived from context | Read from `rubric_rows[uid]` only |
| Branch answer describes TownSq | Non-transcript chunks used | Apply Evidence Source Filter |
| Branch answer opens with "TownSq supports…" | Screen-walk session | Apply Screen-Walk Split Rule |

---

## 8. Transcript Evidence Quality Rules

- Cite speaker and timestamp for every answer.
- Tag system of record in every Source line.
- Valid transcript extensions: `.docx`, `.vtt`, `.md`.
- Do not use TownSq capability column as branch evidence.
- `Not Found` is valid when transcript is genuinely silent.
- Append a GAPS line when sub-parts are unanswered.
- `branch_answer` is always first-person plural ("We…").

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
Confidence: <High | Medium | Low>
```

---

## 10. Greg-Approved Classifications Reference

See `references/greg_approved_classifications.md`. Load at Step 2.

GR-1 (integration = AC) | GR-2 (community context) | GR-3 (systems distinct) | GR-4 (exception automation = FB on AC) | GR-5 (portal retirement = FB) | GR-6 (no non-negotiable) | GR-7 (14 confirmed topics).

---

## 11. Reference Runs

### Example A — 65-row session (2026-11-12)

Split into 2 batches under the 50-row rule:
- Batch 1 (Run 1): 50 rows → `Assessment_{Branch}_Session5_Run1.xlsx`
- Batch 2 (Run 2): 15 rows → `Assessment_{Branch}_Session5_Run2.xlsx`
- Both delivered as separate downloads via `render_content`

### Example B — 100-row session (2026-09-10)

Split into 2 batches:
- Batch 1 (Run 1): 50 rows → `Assessment_{Branch}_Session6_Run1.xlsx`
- Batch 2 (Run 2): 50 rows → `Assessment_{Branch}_Session6_Run2.xlsx`
