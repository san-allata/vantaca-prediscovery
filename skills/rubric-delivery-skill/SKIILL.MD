---
name: rubric-delivery-skill
description: Use this skill to build and deliver Assessment xlsx workbooks from classified rubric rows. Accepts a classified_rows JSON payload (merged answered_rows + classified_rows, keyed by UID), runs the pre-build metadata validation gate, calls execute_code with the xlsx builder using the input= data-bus pattern, and delivers the file as a download via render_content. Use this skill after session-rubric-answerer (answering) and branch-assessor-skills (classification) have both completed their passes.
---

# Rubric Delivery Skill

## Purpose

Build and deliver Assessment xlsx workbooks from a fully classified row payload. This skill owns **only** the merge, validation, build, and delivery steps. It does not answer questions, classify rows, or fetch transcript evidence.

## Input

A merged JSON payload — `answered_rows` (from `session-rubric-answerer`) joined with classification output (from `branch-assessor-skills`) — keyed by UID. Every row must carry all 13 output fields before this skill runs.

## Workflow

### Step 1 — Receive and validate the merged payload

Accept the merged rows. Verify the merge was done by UID key (never by position):

```python
assert row['uid'] == classified_row['uid'], f"UID mismatch: {row['uid']} vs {classified_row['uid']}"
```

Any unmatched UID → set `classification: ""`, `hitl: true`, write `[HITL: UID mismatch on merge — verify row binding]` in `assessor_notes`.

### Step 2 — Run the pre-build metadata validation gate

Before building, confirm per-row:
- `uid` — present and non-empty
- `dimension` — present and non-empty
- `discovery_question` — present and non-empty, verbatim from CSV
- `townsq_capability` — present and non-empty, verbatim from CSV
- `branch_answer` — present and non-empty (or `hitl: true` if Not Found)
- `classification` — one of `"PC"`, `"AC"`, `"FB"`, `"NA"`, `""` — never `"HITL"`

If any check fails: correct from source or set `classification: ""` + `hitl: true` with `[HITL: metadata validation failed — field missing or invalid]`. Never build with invalid metadata.

### Step 3 — Assert row count

```python
assert len(all_rows) == len(rubric_rows), f"Row count mismatch: {len(all_rows)} vs {len(rubric_rows)}"
```

STOP if mismatch. Report discrepancy. Do not proceed.

### Step 4 — Load xlsx builder

```
read_skill_resource(skillId, "references/xlsx_builder.py")
```

Store the returned content verbatim. **Do not rewrite or paraphrase it.**

### Step 5 — Build xlsx in ONE call using the input= data-bus pattern

> ⛔ CRITICAL: Every `execute_code` call runs in an isolated sandbox. Files written in one call do not exist in the next. The ONLY reliable delivery pattern is passing ALL row data via the `input=` parameter in the same call that runs the builder.

```python
execute_code(
    code  = <full content of references/xlsx_builder.py> + "\nbuild(json.load(open('input.json')))",
    input = {
        "branch":  "<branch name>",
        "session": <session number>,
        "run":     1,
        "rows":    [ ...ALL row dicts... ]   # ← every row, not batches
    }
)
```

**Why `input=` and not `code=`:**
- `input` is serialised to `input.json` and injected before the script starts
- JSON payload limit >> Python `code` string limit — 65+ rows fit comfortably
- Logic (builder script) and data (rows) are separated
- One call → one file → one blobKey → one download

#### ⚠️ Anti-patterns — never do these

```python
# ❌ WRONG: row data embedded in code string — hits limits on 50+ row sessions
execute_code(code="rows = [{'uid':'Q1010', ...65 rows of Python dicts...}]\nbuild(rows)")

# ❌ WRONG: writing files between calls — next sandbox is empty
execute_code(code="json.dump(rows, open('data.json','w'))")   # call 1
execute_code(code="rows = json.load(open('data.json'))")      # call 2 — FileNotFoundError

# ❌ WRONG: building partial files and merging — merge sandbox has no files
execute_code(code="build(rows_a)")   # call 1 — file gone by call 2
execute_code(code="build(rows_b)")   # call 2 — different sandbox
execute_code(code="merge()")         # call 3 — no files to merge
```

### Step 6 — Check outputFiles and deliver

After `execute_code` returns:

```python
if not output_files:
    # STOP — do not claim delivery — report and retry
    raise RuntimeError("outputFiles empty — build failed silently. Check stderr.")
```

If `outputFiles` is non-empty, deliver immediately:

```
render_content(
    displayType = "download",
    title       = "Assessment_{Branch}_Session{N}.xlsx",
    content     = outputFiles[0].blobKey,   # ← blobKey, not base64
    metadata    = {
        "filename": "Assessment_{Branch}_Session{N}.xlsx",
        "mimeType": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    }
)
```

### Step 7 — Report

```markdown
## Delivery Summary
- Branch: {branch} / Session: {N} / Total rows: {count}

## Classification Breakdown
| Code | Count |
|---|---|
| AC | X | PC | X | FB | X | NA | X | Blank (HITL) | X |

## File Delivered
- Assessment_{Branch}_Session{N}.xlsx — {count} rows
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

- **Always use `input=` parameter as the data bus** — never embed row data inside `code=`
- **Always pass ALL rows in one `execute_code` call** — never split into batches and merge
- **Always read `references/xlsx_builder.py` before building** — embed verbatim, never rewrite
- **Never add columns** — 13-column schema is fixed
- **Merge by UID key only** — never by row index or position
- **If `outputFiles` is empty** — STOP. Report and retry. Never claim delivery without a blobKey.
- **`classification` must be `"PC"`, `"AC"`, `"FB"`, `"NA"`, or `""`** — never `"HITL"`
- **Chat output must stay < 5KB**