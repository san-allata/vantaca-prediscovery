# Session Processing Guide

> ⛔ HARD RULE — READ BEFORE ANY OTHER STEP
> `xlsx_builder.py` is the ONLY production xlsx builder.
> Call it via `execute_code` — NEVER via `run_skill_script`.
> `run_skill_script` and `execute_code` are isolated sandboxes.
> Files written by `run_skill_script` are NEVER captured in `outputFiles`
> and CANNOT be delivered as downloads.

**Canonical operational guide for session-rubric-answerer**
Last updated: 2026-12-03 — Change 7: Pass 2 completion gate added (approved by Cristian Gaspari, 2026-12-03).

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
- [ ] Branch operational model confirmed and recorded in working notes (Step 2c)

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

Source exclusively from `rubric_rows[uid]['townsq_capability_what_townsq_supports_today']`. **Never use the TownSq capability column as evidence for a branch answer.**

### Rule 4: Validation Gate Before Every Build

- [ ] `row['discovery_question']` == `rubric_rows[uid]['exact_master_rubric_question']`
- [ ] `row['townsq_capability']` == `rubric_rows[uid]['townsq_capability_what_townsq_supports_today']`
- [ ] `row['uid']` in `valid_uids`

---

### Step 2 — Load Greg-Approved Classifications

```
read_skill_resource(skillId, "references/greg_approved_classifications.md")
```

---

### Step 2c — Branch Operational Model Pre-flight *(Change 1 — 2026-11-26)*

Before fetching any transcript evidence, identify the branch's operational model for maintenance and record it in working notes. This determines how to frame answers for capability groups that the rubric covers differently depending on model type.

**Ask and record:**
- Does this branch employ internal maintenance staff or technicians?
- Does the TownSq capability column for a given row describe more than one operational path?

**Rule:** When the TownSq capability column describes multiple operational paths, scope the branch answer and classification to the path that matches the branch's confirmed model. The absence of one path at this branch does not make the row NA — the applicable path must still be answered.

**NA is only valid when the branch explicitly states the entire activity does not occur at all** — covering all described paths.

---

### Step 3 — Fetch Transcript Evidence

Use 3–4 targeted `get_information_from_dataProduct` calls per topic cluster.

#### ⚠️ Evidence Source Filter (MANDATORY)

**Valid transcript file extensions: `.docx`, `.vtt`, `.md`**

Discard chunks from `.xlsx`, `.csv`, and filenames containing: `MasterRubric`, `plain`, `mapping`, `Associa`, `Rubric`, `Crosswalk`, `Facilitator`, `Guide`.

Retain chunks whose source filename contains the branch/client name and `Session`. **Cross-session transcripts from the same branch are valid evidence sources provided they pass this filter.**

### Step 3b — Anchor Evidence to UIDs

For each retained chunk, identify which UID(s) it answers. Write each `branch_answer` only from evidence relevant to that UID's own question.

---

### Step 3c — Evidence Coverage Verification *(Change 4 — 2026-11-26)*

After all evidence-fetch queries and before writing any answers:

For each planned question group in the session, confirm at least one retained transcript chunk exists. If a group has no retained chunk:
1. Run one additional targeted query using terms specific to that group's subject matter (e.g., for a tracking or follow-up group: terms such as "follow up", "outstanding", "reminder", "overdue").
2. If the additional query still returns no retained chunks from a valid transcript → write Not Found with `answer_not_found: true` for all rows in that group and flag the group in the session report.
3. Do not construct branch answers from the TownSq capability column. Cross-session transcripts from the same branch are valid evidence sources provided they pass the Evidence Source Filter. If no retained chunk from any valid transcript covers a capability group, that group has no valid evidence — write Not Found and flag in the report.

---

### Step 3d — Pass 2 Completion Gate ⛔ HARD STOP *(Change 7 — 2026-12-03)*

**A thin row is any row where ANY of the following are true:**
- `answer_not_found == true`
- `answer_confidence == "Low"`
- `answer_has_gaps == true`
- The branch_answer draft is "Not Found" for any reason
- Zero retained transcript chunks exist for that UID's capability group after the Evidence Source Filter

**Before writing final answers or accumulating answered_rows, do all of the following:**

1. Print the full thin_rows list (by UID) identified after Pass 1 broad queries.
2. For every UID in thin_rows, confirm a targeted Pass 2 query was issued using that row's specific `capability` + `dimension` as search terms.
3. If any thin_rows UID has no corresponding Pass 2 query on record → issue the missing queries now. Do not proceed until every thin UID has been queried at the dimension level.

**Output this block to chat before proceeding to Step 4:**

```
PASS 2 GATE CHECK
─────────────────
Pass 1 thin rows identified: {N}
Pass 2 queries issued (one per unique capability/dimension pair): {M}
UIDs with no Pass 2 query yet: {list, or "none"}
Status: ✅ CLEAR  /  ⛔ BLOCKED — issuing missing queries now
```

**If Status = BLOCKED:** issue the missing queries, re-run this gate, and only proceed when Status = ✅ CLEAR. This gate must show ✅ CLEAR in chat before Step 4 begins. Never skip it.

---

### Step 4 — Build answered_rows in memory

Accumulate ALL rows as a Python list of dicts. Do NOT build partial xlsx files at this stage. Wait until ALL rows are classified before calling `execute_code`.

### Step 5 — Extract Branch Answers

For each row:
1. Read `exact_master_rubric_question` for this UID from `rubric_rows[uid]`.
2. Apply Branch Operational Model Pre-flight framing (Step 2c).
3. Apply NA and Activity Reframing rules (see §8 below).
4. Write `branch_answer` in first-person plural ("We…").
5. Tag system of record in every Source line (GR-3).
6. Apply Screen-Walk Split Rule (is TownSq the grammatical subject? → rewrite or write Not Found).
7. Set `answer_confidence`, `answer_has_gaps`, `answer_not_found`.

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
- [ ] All UIDs in this batch are listed in the pre-build UID log published to chat before this call *(Change 5 — 2026-11-26)*

### Pre-build UID log *(Change 5 — 2026-11-26)*

Before every `execute_code` build call, publish to chat:

```
Run {N} — {count} rows: Q####, Q####, Q####, ...
```

This log is the authoritative record of which rows are included in the batch. If the tool output echo shows truncated content, the UID log remains the reference for pre-delivery review.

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
| NA written on a row where the branch uses a different operational model than the rubric's primary path | TownSq capability column's primary path does not match branch model; alternative path in same column ignored | Identify branch operational model (Step 2c). Read all paths in the capability column before classifying. |
| "Not Found" written when the activity exists under a different role at the branch | Question framed around a role absent at this branch; equivalent role not checked | Apply Activity Reframing rule (§8). Identify the equivalent role and answer from that frame. |
| Transcript silent on a topic → row marked NA | Silence conflated with "not applicable" | Silence = Not Found + blank + HITL, not NA. NA requires a positive branch statement (§8). |
| Answer constructed without transcript evidence | Evidence retrieval gap; no retained chunks for a capability group | Run coverage verification (Step 3c). Do a targeted re-query before writing answers. |
| Thin rows left blank without Pass 2 queries | Pass 2 gate skipped or not enforced | Step 3d gate must show ✅ CLEAR before Step 4 begins. Issue missing dimension-level queries first. |

---

## 8. Transcript Evidence Quality Rules

- Cite speaker and timestamp for every answer.
- Tag system of record in every Source line.
- Valid transcript extensions: `.docx`, `.vtt`, `.md`.
- Cross-session transcripts from the same branch are valid evidence sources provided they pass the Evidence Source Filter.
- **Never use the TownSq capability column as evidence for a branch answer.**
- `Not Found` is valid when no valid transcript evidence exists for the topic — but apply the NA and Activity Reframing rules first.
- Append a GAPS line when sub-parts are unanswered.
- `branch_answer` is always first-person plural ("We…").

### NA vs Not Found distinction *(Change 2 — 2026-11-26)*

- `NA` requires a **positive statement from a branch speaker** that the activity does not apply. Silence alone is never sufficient for NA.
- If the transcript is silent on a topic → write `Not Found — transcript did not address this dimension`, set `answer_not_found: true`. The classifier applies `blank + [HITL: transcript silent]`.
- If the transcript is silent AND the TownSq capability column describes a path applicable to this branch → answer from that path; do not write Not Found.

### Activity Reframing Rule *(Change 3 — 2026-11-26)*

Before writing Not Found for any row where the rubric question references a specific role (e.g., technician, field worker, internal staff):

1. Confirm whether that role exists at this branch.
2. If not, identify whether an equivalent activity occurs under a different role (e.g., vendor, manager, admin).
3. If the equivalent activity exists in the transcript → answer from that frame with the actual actor as subject. Do not write Not Found.
4. Only write Not Found if no equivalent activity can be found in any role frame present in the transcript.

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
