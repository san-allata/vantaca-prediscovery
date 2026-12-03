# Session Processing Guide

> ⛔ HARD RULE — READ BEFORE ANY OTHER STEP
> `xlsx_builder.py` is the ONLY production xlsx builder.
> Call it via `execute_code` — NEVER via `run_skill_script`.
> `run_skill_script` and `execute_code` are isolated sandboxes.
> Files written by `run_skill_script` are NEVER captured in `outputFiles`
> and CANNOT be delivered as downloads.

**Canonical operational guide for session-answer-extractor**
Last updated: 2026-12-03 — Change 7: Pass 2 completion gate added (approved by Cristian Gaspari, 2026-12-03).

---

## 1. Overview

This guide documents the proven end-to-end pattern for processing any discovery session transcript against the Master Rubric for any client or organisation.

**Output:** One xlsx workbook per batch, named `Assessment_{Client}_Session{N}_Run{M}.xlsx`. Deliver as a **clickable download link** via `render_content`.

---

## 2. Pre-flight Checklist

- [ ] User has provided a session number (or range)
- [ ] Session Mapping CSV is accessible
- [ ] Transcript file is accessible
- [ ] `references/greg_approved_classifications.md` loaded via `read_skill_resource`
- [ ] Client/organisation name confirmed

---

## 3. Step-by-Step Workflow

### Step 1 — Extract Session Rows

Call `session-mapping-extractor`'s `scripts/extract_session_rows.py` via `run_skill_script`, or fall back to querying the spreadsheet directly.

Build the rubric_rows dict immediately:

```python
rubric_rows = {row['uid']: row for row in extracted_rows}
valid_uids  = set(rubric_rows.keys())
```

**Read all subsequent field values from `rubric_rows[uid]`. Never from memory or search results.**

### Step 2 — Load Greg-Approved Classifications

`read_skill_resource(skillId, "references/greg_approved_classifications.md")`

### Step 3 — Fetch Transcript Evidence

Use 2–4 targeted `get_information_from_dataProduct` calls per topic cluster.

#### ⚠️ Evidence Source Filter (MANDATORY)

**Valid transcript file extensions: `.docx`, `.vtt`, `.md`**

Discard chunks from `.xlsx`, `.csv`, and filenames containing: `MasterRubric`, `plain`, `mapping`, `Associa`, `Rubric`, `Crosswalk`, `Facilitator`, `Guide`.

Only use chunks whose source filename contains the client/session name and `Session`.

### Step 3c — Evidence Coverage Verification (MANDATORY)
After all fetch queries, group retained chunks by `capability`. For each capability group in `rubric_rows`, verify at least one retained chunk exists before writing answers for that group.

**If a capability group has zero retained chunks:**
1. Re-query with a broader search term for that capability.
2. If still zero after re-query → write `Not Found — no transcript evidence retained for this capability group after source filter` and set `answer_confidence: "Low"`.
3. Log the gap in the Step 6 chat summary as a coverage warning.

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

Accumulate ALL rows as a Python list of dicts. Do NOT build partial xlsx files at this stage.

### Step 5 — Extract Current-State Answers

For each row:
1. Read `exact_master_rubric_question` for this UID.
2. Write `branch_answer` in first-person plural ("We…"), client staff as subject.
3. Apply Screen-Walk Split Rule.
4. Set `answer_confidence`, `answer_has_gaps`, `answer_not_found`.

---

## 6. Final xlsx Delivery — The input= Pattern (MANDATORY)

> ⛔ CRITICAL: Every `execute_code` call runs in an isolated sandbox. The `input=` parameter is the ONLY reliable way to pass row data into the builder.

### The rule: batches of ≤ 50 rows, one `execute_code` call per batch, NO merge step

Sessions with more than 50 rows **must be split into batches of at most 50 rows**. Each batch is a separate `execute_code` call that **writes its own xlsx file and delivers it immediately**. There is no merge step.

```python
BATCH_SIZE = 50
batches = [all_rows[i:i+BATCH_SIZE] for i in range(0, len(all_rows), BATCH_SIZE)]
```

Each batch receives:
```python
execute_code(
    code  = <full content of xlsx_builder.py> + "\nbuild(json.load(open('input.json')))",
    input = {
        "branch":  "<client name>",
        "session": N,
        "run":     run_number,
        "rows":    batch   # ← at most 50 rows
    }
)
```

**After every execute_code build call:** if `outputFiles` is empty → STOP, report, retry.

---

## 7. Post-Delivery UID Recheck Protocol

After all batches are delivered, run the diff script against the CSV to verify:
- UID present in delivery
- dimension matches CSV
- capability matches CSV
- planned_question_id matches CSV
- priority matches CSV
- discovery_question[:60] matches CSV
- townsq_capability[:60] matches CSV

If **any** mismatch is found → build corrective run(s) covering only the affected UIDs. Deliver corrective runs as `CorrRun{A}` files and document which original runs are superseded.
