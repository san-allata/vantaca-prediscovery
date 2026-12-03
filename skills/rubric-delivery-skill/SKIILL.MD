---
name: rubric-delivery-skill
description: Use this skill to build and deliver Assessment xlsx workbooks from classified rubric rows. Accepts a classified_rows JSON payload (merged answered_rows + classified_rows, keyed by UID), runs the pre-build metadata validation gate, calls execute_code with the xlsx builder using the input= data-bus pattern, and delivers the file as a download via render_content. Use this skill after session-rubric-answerer (answering) and branch-assessor-skills (classification) have both completed their passes.
---

# Rubric Delivery Skill

## Purpose

Build and deliver Assessment xlsx workbooks from a fully classified row payload. This skill owns **only** the validation, batching, build, and delivery steps. It does not answer questions, classify rows, or fetch transcript evidence.

## ⛔ Batch Size Rule — 50 rows maximum per execute_code call

Every `execute_code` call must receive **at most 50 rows** via the `input=` parameter. Sessions with more rows must be split into batches of ≤ 50. Each batch is built and delivered as its own xlsx file immediately — there is **no merge step**.

```python
BATCH_SIZE = 50
batches = [all_rows[i:i+BATCH_SIZE] for i in range(0, len(all_rows), BATCH_SIZE)]
```

## Input

A merged JSON payload — `answered_rows` (from `session-rubric-answerer`) joined with classification output (from `branch-assessor-skills`) — keyed by UID.

## Workflow

### Step 1 — Receive and validate the merged payload

Verify merge was done by UID key (never by position). Confirm per row:
- `uid` — present and in `valid_uids`
- `discovery_question` — verbatim from CSV
- `townsq_capability` — verbatim from CSV
- `classification` — one of `"PC"`, `"AC"`, `"FB"`, `"NA"`, `""` — never `"HITL"`

Any unmatched UID → set `classification: ""`, `hitl: true`, write `[HITL: UID mismatch on merge]` in `assessor_notes`.

### Step 2 — Assert total row count

```python
assert len(all_rows) == len(valid_uids), (
    f"STOP — row count {len(all_rows)} ≠ UID count {len(valid_uids)}. "
    f"Do not build. Reconcile the manifest before proceeding."
)
```

STOP if mismatch. Output the UID manifest (UID | Planned Q ID | Capability | Dimension) for all rows present, diff against `valid_uids` to identify missing or extra UIDs, and report the gap before any batch build call. Do not proceed until counts match exactly.

### Step 3 — Split into batches of ≤ 50 rows

```python
BATCH_SIZE = 50
batches = [all_rows[i:i+BATCH_SIZE] for i in range(0, len(all_rows), BATCH_SIZE)]
# e.g. 65 rows → [[row0..row49], [row50..row64]]
# e.g. 100 rows → [[row0..row49], [row50..row99]]
```

### Step 4 — Load xlsx builder

```
read_skill_resource(skillId, "references/xlsx_builder.py")
```

Store verbatim. Do not rewrite.

### Step 5 — For each batch: build and deliver immediately

For each batch (run number starts at 1):

```python
assert len(batch) <= 50, f"Batch {run} exceeds 50-row limit: {len(batch)} rows"

execute_code(
    code  = <full content of references/xlsx_builder.py> + "\nbuild(json.load(open('input.json')))",
    input = {
        "branch":  "<branch name>",
        "session": <N>,
        "run":     <run_number>,       # 1, 2, 3, ...
        "rows":    batch               # ← at most 50 rows
    }
)
```

**After each call**, check `outputFiles` before continuing:

```python
if not output_files:
    # STOP — do not proceed to next batch — report and retry this batch
    raise RuntimeError(f"outputFiles empty for Run {run}. Check stderr.")

render_content(
    displayType = "download",
    title       = f"Assessment_{branch}_Session{N}_Run{run}.xlsx",
    content     = output_files[0]["blobKey"],
    metadata    = {
        "filename": f"Assessment_{branch}_Session{N}_Run{run}.xlsx",
        "mimeType": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    }
)
```

Deliver each batch file immediately after it is built. Do not wait until all batches are done.

### Step 6 — Report

After all batches are delivered:

```markdown
## Delivery Summary
- Branch / Session / Total rows: {N}
- Batches delivered: {M} files ({BATCH_SIZE} rows each, last batch may be smaller)

## Files Delivered
- Assessment_{Branch}_Session{N}_Run1.xlsx — rows 1–50
- Assessment_{Branch}_Session{N}_Run2.xlsx — rows 51–{N}
- ...

## Classification Breakdown (all batches combined)
| AC | PC | FB | NA | Blank (HITL) |
```

---

## ⚠️ Anti-patterns — never do these

```python
# ❌ Passing more than 50 rows in one input= call
execute_code(input={"rows": all_rows})  # WRONG if len(all_rows) > 50

# ❌ Embedding rows in code= — hits limits even on small batches
execute_code(code="rows = [{'uid':'Q0001', ...50 rows...}]\nbuild(rows)")

# ❌ Writing files between calls — next sandbox is empty
execute_code(code="json.dump(rows, open('data.json','w'))")   # call 1
execute_code(code="rows = json.load(open('data.json'))")      # call 2 — FileNotFoundError

# ❌ Building partial files and merging — merge sandbox has no files
execute_code(code="build(rows_a)")   # call 1 — file gone
execute_code(code="merge()")         # call 2 — no files to merge

# ❌ Trying to open xlsx files from a previous call
execute_code(code="wb = openpyxl.load_workbook('run1.xlsx')")  # FileNotFoundError
```

---

## Output Column Schema (13 columns, fixed order)

| # | Column | Field key |
|---|---|---|
| 1 | UID | `uid` |
| 2 | QID | `qid` |
| 3 | Session | `session` |
| 4 | Planned Question ID | `planned_question_id` |
| 5 | Capability | `capability` |
| 6 | Dimension | `dimension` |
| 7 | Priority | `priority` |
| 8 | Discovery Question | `discovery_question` |
| 9 | Branch Answer | `branch_answer` |
| 10 | TownSq Capability | `townsq_capability` |
| 11 | Classification | `classification` |
| 12 | Assessor Notes | `assessor_notes` |
| 13 | Proximity | `proximity` |

**Never add columns beyond 13.**

---

## Row Dict Schema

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
  "branch_answer": "We maintain a fee schedule...\n\nSource: ...",
  "townsq_capability": "Ancillary charges are managed as Reimbursable Items...",
  "classification": "AC",
  "assessor_notes": "BRANCH: ...\nTOWNSQ: ...\nDELTA: ...\nWHY AC: ...\nConfidence: High",
  "proximity": "High (~75%)",
  "hitl": false
}
```

**`classification`**: `"PC"` / `"AC"` / `"FB"` / `"NA"` / `""`. **Never `"HITL"`.**
**`hitl`**: `true` for blank-classification rows — builder applies amber fill, cell stays blank.

---

## Hard Rules

- **Batch size is ≤ 50 rows per `execute_code` call — always**
- **Each batch is delivered immediately as its own xlsx file — no merge step**
- **Always use `input=` parameter as the data bus** — never embed row data inside `code=`
- **Never pass more than 50 rows in a single `input=` call**
- **Always read `references/xlsx_builder.py` before building** — embed verbatim, never rewrite
- **Never add columns** — 13-column schema is fixed
- **Merge by UID key only** — never by row index or position
- **If `outputFiles` is empty after any batch call** — STOP. Report. Retry that batch. Never proceed to next batch.
- **`classification` must be `"PC"`, `"AC"`, `"FB"`, `"NA"`, or `""`** — never `"HITL"`
- **Chat output must stay < 5KB**