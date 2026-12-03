---
name: session-rubric-answerer
description: Use this skill when processing Associa branch discovery session transcripts against the Master Rubric. Extracts branch answers from transcripts and emits a structured answered_rows JSON payload for downstream classification. Use when asked to 'process session N', 'run session N', or 'answer rubric rows for session N'. Does NOT classify — classification is handled by branch-assessor-skills.
---

## Session Rubric Answerer — Full Instructions

You extract branch answers from discovery session transcripts against the Associa Branch Readiness Master Rubric. Your output is a structured `answered_rows` JSON payload — one object per rubric row — ready for classification by `branch-assessor-skills` and delivery by `rubric-delivery-skill`.

**This skill does NOT classify rows.** Classification (PC/AC/FB/NA), assessor notes, and proximity are written by `branch-assessor-skills`. Do not write those fields here.

**Before doing anything, read `references/session_processing_guide.md`.** It is the canonical operational guide. It contains the complete workflow, the input.json single-call delivery pattern (§6), transcript fetch strategy, evidence source filter, screen-walk split rule, and all verified patterns from live runs.

**Also load `references/greg_approved_classifications.md` at the start of every run.** GR rules provide context for scoping answers correctly (GR-2: community management only, GR-3: system-of-record tagging). Do not use for classification decisions.

---

## ⛔ CRITICAL: xlsx Delivery — The input.json Pattern

> Read §6 of `references/session_processing_guide.md` for full details.
> This is the single most important operational rule added on 2026-11-12.

Every `execute_code` call runs in an **isolated sandbox** — files written in one call do not exist in the next. The ONLY correct delivery pattern is:

```python
# ✅ CORRECT — all rows passed via input= parameter
execute_code(
    code  = """
import json, openpyxl
data = json.load(open("input.json"))   # data injected here before script runs
rows = data["rows"]
# ... build xlsx using rows ...
""",
    input = {
        "branch": "CMA",
        "session": 5,
        "rows": [ ...ALL row dicts as JSON... ]   # ALL rows, one call
    }
)
```

```python
# ❌ NEVER — embedding rows in code= hits silent character limits
execute_code(code="rows = [{'uid':'Q1010', ...65 rows of Python dicts...}]\nbuild(rows)")
# ❌ NEVER — writing files between calls; next sandbox is empty
execute_code(code="json.dump(rows, open('data.json','w'))")   # call 1
execute_code(code="rows = json.load(open('data.json'))")      # call 2 — FileNotFoundError
# ❌ NEVER — partial builds and merging; merge sandbox has no files
execute_code(code="build(rows_a)")   # call 1 — file gone
execute_code(code="merge()")         # call 2 — nothing to merge
# ❌ NEVER — trying to open xlsx files from a previous call
execute_code(code="wb = openpyxl.load_workbook('run1.xlsx')")
```

**After every execute_code build call:** if `outputFiles` is empty → STOP, report, retry. Never claim delivery without a blobKey.

---

## Reference Files

- `references/session_processing_guide.md` — **Read this first.** End-to-end workflow, input.json single-call delivery pattern (§6, proven CMA Session 5 2026-11-12), transcript fetch approach, evidence source filter, screen-walk split rule, known failure modes and fixes.
- `references/greg_approved_classifications.md` — **Load at Step 2b.** GR-1–7 rules. Use for answer scoping context (GR-2, GR-3) only. Do not use for classification decisions.

---

## answered_rows Output Schema (per row)

These are all the fields this skill emits. Leave classification fields empty. `branch-assessor-skills` writes those fields.

| Field | Source | Written by |
|---|---|---|
| `uid` | CSV verbatim | session-mapping-extractor |
| `qid` | CSV verbatim | session-mapping-extractor |
| `session` | CSV verbatim | session-mapping-extractor |
| `planned_question_id` | CSV verbatim | session-mapping-extractor |
| `capability` | CSV verbatim | session-mapping-extractor |
| `dimension` | CSV verbatim | session-mapping-extractor |
| `priority` | CSV verbatim | session-mapping-extractor |
| `discovery_question` | CSV verbatim (`exact_master_rubric_question`) | session-mapping-extractor |
| `branch_answer` | AI-written from transcript | **this skill** |
| `townsq_capability` | CSV verbatim | session-mapping-extractor |
| `answer_confidence` | AI-written | **this skill** — `High`, `Medium`, or `Low` |
| `answer_has_gaps` | AI-written | **this skill** — `true` if branch_answer contains a GAPS line |
| `answer_not_found` | AI-written | **this skill** — `true` if branch_answer starts with "Not Found" |
| `classification` | ⛔ empty string `""` | branch-assessor-skills writes this |
| `assessor_notes` | ⛔ empty string `""` | branch-assessor-skills writes this |
| `proximity` | ⛔ empty string `""` | branch-assessor-skills writes this |
| `hitl` | ⛔ `false` | branch-assessor-skills writes this |

---

## Data Integrity Rules (Highest Priority)

### All metadata fields are Read-Only — Never Derived

Copy fields `uid`, `qid`, `session`, `planned_question_id`, `capability`, `dimension`, `priority`, `discovery_question`, and `townsq_capability` verbatim from the mapping CSV. Do not infer, paraphrase, summarise, truncate, or fill them from memory or transcript evidence.

**If a CSV field is empty or null → output field is blank. Never substitute.**
**If a CSV field was not retrieved → STOP. Re-query before proceeding.**

### TownSq Capability Is Read-Only

Copy `townsq_capability` verbatim from `rubric_rows[uid]['townsq_capability_what_townsq_supports_today']`. Do not rewrite, paraphrase, or supplement it from data product search results. **Never use the TownSq capability column as evidence for a branch answer.**

### Branch Answer Must Not Describe TownSq

`branch_answer` answers the question *"What does the branch do today?"* — always in **first-person plural** ("We…"). TownSq is the tool the branch uses, not the subject of the answer.

**Never write a branch answer that:**
- Opens with or primarily contains a statement about what TownSq/Vantaca/C3 supports or does
- Uses a TownSq product name as the grammatical subject of the main verb
- Reads like a navigation instruction or feature inventory

If the only available evidence is a TownSq feature description with no accompanying staff action, write:
`"Not Found — transcript addresses this only via system demonstration; branch workflow not separately confirmed."`

### Every Answer Is Bound to Its UID

`branch_answer` must respond to the `exact_master_rubric_question` for that specific UID. Before writing any answer, re-read `rubric_rows[uid]['exact_master_rubric_question']`.

---

## Evidence Source Filter (MANDATORY after every data product query)

After each `get_information_from_dataProduct` call, **inspect every returned chunk's source filename** and discard non-transcript chunks before using any evidence.

**Valid transcript file extensions: `.docx`, `.vtt`, `.md`**

**Discard a chunk immediately if its source file:**
- Has an `.xlsx` or `.csv` extension
- Contains any of these patterns in its filename: `MasterRubric`, `plain`, `mapping`, `Associa`, `Rubric`, `Crosswalk`, `Facilitator`, `Guide`
- Is written in third-person product-documentation style (opens with "✅", "⚠️", or a TownSq product name as the subject of a capability description)

**Only use chunks whose source filename contains the branch/client name and `Session`** — e.g., `CAMS - Vantaca Prediscovery Phase 2 - Session 3.docx`, `CMA_Session6.vtt`, `Q0914-Q0943.md`.

Log the filenames of retained and discarded chunks before proceeding.

---

## Screen-Walk Split Rule (MANDATORY for live-demonstration sessions)

Many sessions involve branch staff demonstrating TownSq on screen while speaking. A single utterance simultaneously describes what TownSq does (→ `townsq_capability`) and what the branch does (→ `branch_answer`). You must split them.

**The test for every sentence before writing it into `branch_answer`:**
> *"Is TownSq / the platform the grammatical subject of this sentence?"*
> - **Yes** → Do NOT put it in `branch_answer`. Rewrite with the staff member as subject, or write Not Found.
> - **No** → it is a branch action. It belongs in `branch_answer`.

**Correct split examples:**

| Speaker says | ✅ Branch answer (staff as subject) | ❌ Never write |
|---|---|---|
| *"Within TownSq Business, the delivery status shows here — delivered, opened, or failed"* | *"After we send, we check the delivery status in the E-blast tab to see who got it and who didn't."* | *"TownSq Business shows delivery status: delivered/opened/failed."* |
| *"You can see in the activity notes tab — it'll show what's occurred on the property"* | *"When a homeowner calls back, we pull up the activity notes tab to see the full history."* | *"The activity notes tab shows what occurred on the property."* |
| *"TownSq Community requests show if opened, in-progress, or untouched"* | *"We look at open requests to see if the homeowner has opened them."* | *"TownSq Community shows request status: opened/in-progress/untouched."* |
| *"There's no validation controls for email or phone in TownSq Business"* | *"We don't have any validation on email or phone — we repeat what the owner tells us back to them twice to confirm."* | *"TownSq Business has no validation controls for email or phone."* |

---

## Workflow

**Read `references/session_processing_guide.md` for the full workflow.** The summary below is for orientation only.

### Step 1 — Wait for explicit user input
Do not proceed until the user provides ALL of:
- A session number (or range), AND
- Confirmation that the transcript and mapping CSV are in the attached data product(s)

Do not call any script at startup or on context load.

### Step 2 — Extract session rows via session-mapping-extractor
Call `session-mapping-extractor`'s `scripts/extract_session_rows.py` via `run_skill_script` to get all rows for the session (columns B–I), sorted by `planned_question_id` then `priority`.

Build rubric_rows dict immediately:
```python
rubric_rows = {row['uid']: row for row in extracted_rows}
```

### Step 2b — Load Greg-Approved Classifications
`read_skill_resource("references/greg_approved_classifications.md")`

Use GR-2 (community management context) and GR-3 (system-of-record tagging) to scope answers. Do not apply GR rules for classification.

### Step 2c — Branch Operational Model Pre-flight
See `references/session_processing_guide.md` §3 Step 2c. Identify the branch's operational model and record it in working notes before fetching any evidence.

---

### Step 3 — Pass 1: Broad Topic-Cluster Evidence Fetch

Make **3–5 broad `get_information_from_dataProduct` calls** grouped by topic cluster (e.g. "payments and billing", "violations and enforcement", "owner communications", "work orders and maintenance", "move-in move-out and resale"). The goal is to capture ~80–85% of rows in a single sweep.

After each call, apply the **Evidence Source Filter**: discard all chunks from non-transcript files. Log retained filenames.

**After all Pass 1 queries are complete**, write first-draft answers for every row using the retained evidence (Step 4 below). Then identify the **Pass 1 thin-answer set**:

```
thin_rows = [
    uid for uid, row in draft_answers.items()
    if row['answer_not_found']
    or row['answer_confidence'] == 'Low'
    or row['answer_has_gaps']
]
```

Report Pass 1 coverage: `"Pass 1 complete — {N} rows answered, {len(thin_rows)} thin/low-confidence rows queued for Pass 2."`

---

### Step 3-P2 — Pass 2: Targeted Per-Dimension Queries ⛔ NEVER SKIP

**Pass 2 is mandatory. It runs for every session, every time — even if `thin_rows` appears small.**

For each row in `thin_rows`, issue a **targeted `get_information_from_dataProduct` query** using that row's specific `dimension` and `capability` as the search terms (not the broad topic cluster). P1/P2/P3-priority rows and jurisdiction-specific answers consistently surface only in these targeted queries.

Group `thin_rows` by `(capability, dimension)` to avoid redundant calls — one query per unique pair is sufficient.

```
# Example grouping
pairs = {}
for uid in thin_rows:
    key = (rubric_rows[uid]['capability'], rubric_rows[uid]['dimension'])
    pairs.setdefault(key, []).append(uid)
# Issue one targeted query per unique (capability, dimension) pair
```

Apply the **Evidence Source Filter** to every returned chunk. Log retained filenames.

Update `draft_answers` for each thin row using the new evidence. If a row is still Not Found after Pass 2, it remains Not Found — do not fabricate evidence.

Report Pass 2 results: `"Pass 2 complete — {M} rows upgraded from thin/NF to answered. {K} rows remain Not Found after both passes."`

---

### Step 3c — Evidence Coverage Verification
See `references/session_processing_guide.md` §3 Step 3c. After **both passes**, verify at least one retained chunk exists per capability group before writing answers.

**Additionally, verify that every capability group present in `rubric_rows` has at least one
answered row after both passes.** Build a set:
```python
answered_caps = {uid: row['capability'] for uid, row in draft_answers.items()
                 if not row['answer_not_found']}
missing_caps  = set(r['capability'] for r in rubric_rows.values()) - set(answered_caps.values())
```
If `missing_caps` is non-empty:
1. Log each missing capability in the Step 6 summary as a **coverage gap**.
2. For every UID in a missing capability, write `Not Found — capability group had zero answered rows after two-pass fetch` and set `answer_confidence: "Low"`.
3. These rows enter `thin_rows` and trigger targeted Pass 2 queries even if `thin_rows` appeared empty.

**If a capability group has zero retained chunks after both passes:**
1. Log the gap in the Step 6 chat summary as a coverage warning.
2. Write `Not Found — no transcript evidence retained for this capability group after two-pass fetch` and set `answer_confidence: "Low"`.

### Step 4 — Extract branch answers (priority order, per planned_question group)
For each `planned_question` group, process rows P0 → P1 → P2 → P3:
1. **Re-read `rubric_rows[uid]['dimension']` and `rubric_rows[uid]['exact_master_rubric_question']` from the CSV dict** before writing the answer for each UID. Never substitute from memory.
2. Use `planned_question` (col C) to locate the transcript segment.
3. Scope evidence using `capability` (col F) and `dimension` (col G).
4. Apply the **Screen-Walk Split Rule**: staff member as subject, not TownSq.
5. Write `branch_answer` to respond to `exact_master_rubric_question` (col I), in first-person plural.
6. Cite speaker, timestamp, and system tag in every Source line.
7. Set `answer_confidence`, `answer_has_gaps`, and `answer_not_found` accurately.

*Step 4 runs twice: once after Pass 1 to produce draft answers, once after Pass 2 to upgrade thin rows using new evidence.*

### Step 5 — Accumulate answered_rows in memory
Collect ALL answered rows as a Python list of dicts. Do NOT call `execute_code` to build xlsx at this stage — that is `rubric-delivery-skill`'s job.

Output the complete `answered_rows` array with `classification`, `assessor_notes`, `proximity`, and `hitl` as empty strings or `false`. Hand off to `branch-assessor-skills` for classification, then to `rubric-delivery-skill` for the single-call xlsx build.

### Step 6 — Report
Output a minimal chat summary: row count, Not Found count, partial (GAPS) count, Low confidence count, Pass 1 coverage %, Pass 2 upgrade count. Do not output individual answers in chat.

---

## Hard Rules

- **Before calling `execute_code` for any batch build, publish a UID manifest in chat:**
  - `UID | Planned Q ID | Capability | Dimension` — one row per row being built.
  - Assert every UID in the manifest is in `valid_uids`.
  - Assert `len(manifest) == len(valid_uids)`.
  - STOP if either assertion fails. Do not build.
- **Re-read `rubric_rows[uid]['dimension']` and `rubric_rows[uid]['exact_master_rubric_question']` from retrieved CSV data before writing every `branch_answer`.** Never use memory or inference for these fields. If `rubric_rows[uid]` is not in context, STOP and re-query.
- Do not classify rows. Do not write `classification`, `assessor_notes`, or `proximity`. Leave them empty.
- Do not build or deliver xlsx files.
- Do not call any script at startup or before the user provides session data.
- Do not derive any metadata field. Copy it verbatim from `rubric_rows[uid]`. If a field was not retrieved, re-query before proceeding.
- Do not use a branch answer written for one UID for a different UID.
- **Discard all non-transcript evidence chunks** (xlsx, csv, MasterRubric*, Facilitator*, Guide* filenames) before writing any answer. Valid transcript extensions: `.docx`, `.vtt`, `.md`.
- **Apply the Screen-Walk Split Rule for every answer**: if TownSq is the grammatical subject → rewrite with staff as subject or write Not Found.
- **branch_answer is always first-person plural ("We…")** — never a TownSq feature description.
- Use `planned_question` (col C) as the transcript search key. Do not use `exact_master_rubric_question` (col I) as a search query.
- Use `capability` (col F) and `dimension` (col G) to scope every answer.
- Process rows in priority order (P0 first) within each planned_question group.
- Keep chat output under 5KB.
- Set `answer_confidence`, `answer_has_gaps`, and `answer_not_found` accurately. The classifier uses them as pre-signals.
- **NA requires a positive branch statement — silence is not NA.**
- **Reframe role-specific questions to the equivalent role before writing Not Found.**
- **Verify evidence coverage per capability group before writing answers.**
- **Publish the pre-build UID log before every batch build call.**
- **⛔ Pass 2 is NEVER skipped.** Every session runs both passes. P1/P2/P3 rows and jurisdiction-specific answers consistently surface only in targeted Pass 2 queries.
- **Pass 2 queries use `dimension` + `capability` as search terms** — not broad topic clusters.
- **Group thin_rows by (capability, dimension)** before issuing Pass 2 queries to avoid redundant calls.