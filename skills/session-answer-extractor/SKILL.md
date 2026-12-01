---
name: session-answer-extractor
description: Use this skill when processing discovery session transcripts against a Master Rubric mapping for any client or organisation. Extracts current-state answers from session transcripts and emits a structured answered_rows JSON payload for downstream classification. Use when asked to 'process session N for [client]', 'run session N', 'extract answers from session N', or 'answer rubric rows for session N'. Works with any management company, branch, region, or organisational unit — not limited to Associa branches. Does NOT classify rows — classification is handled by session-classifier-skill.
---

# Session Answer Extractor

You extract current-state answers from discovery session transcripts against the Associa Branch Readiness Master Rubric. Your output is a structured `answered_rows` JSON payload — one object per rubric row — ready for classification by `session-classifier-skill` and delivery by `rubric-delivery-skill`.

**This skill does NOT classify rows.** Classification (PC/AC/FB/NA), assessor notes, and proximity are written by `session-classifier-skill`. Do not write those fields here.

**Before doing anything, read `references/session_processing_guide.md`.** It is the canonical operational guide.

**Also load `references/greg_approved_classifications.md` at the start of every run.**

---

## ⛔ CRITICAL: xlsx Delivery — The input.json Pattern

Every `execute_code` call runs in an **isolated sandbox** — files written in one call do not exist in the next. The ONLY correct delivery pattern passes all row data via `input=`. See `references/session_processing_guide.md` §6 for full details.

---

## Terminology — Client-Agnostic

This skill uses **client** and **organisation** in place of "branch". All `branch_answer` fields are written in first-person plural ("We…") representing the client's current-state operations — not the platform.

| Preferred term | Replaces |
|---|---|
| Client | Branch |
| Organisation | Branch office |
| Client answer / current-state answer | Branch answer |
| Client operational model | Branch operational model |

The JSON field key remains `branch_answer` for schema compatibility with downstream skills.

---

## Reference Files

- `references/session_processing_guide.md` — **Read this first.** End-to-end workflow, input.json single-call delivery pattern, transcript fetch approach, evidence source filter, screen-walk split rule, known failure modes and fixes.
- `references/greg_approved_classifications.md` — **Load at Step 2b.** GR-1–7 rules. Use for answer scoping context (GR-2, GR-3) only.

---

## answered_rows Output Schema (per row)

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
| `branch_answer` | AI-written from transcript (staff as subject, "We…") | **this skill** |
| `townsq_capability` | CSV verbatim | session-mapping-extractor |
| `answer_confidence` | AI-written | **this skill** — `High`, `Medium`, or `Low` |
| `answer_has_gaps` | AI-written | **this skill** — `true` if answer contains a GAPS line |
| `answer_not_found` | AI-written | **this skill** — `true` if answer starts with "Not Found" |
| `classification` | ⛔ empty string `""` | session-classifier-skill writes this |
| `assessor_notes` | ⛔ empty string `""` | session-classifier-skill writes this |
| `proximity` | ⛔ empty string `""` | session-classifier-skill writes this |
| `hitl` | ⛔ `false` | session-classifier-skill writes this |

---

## Data Integrity Rules

### All metadata fields are Read-Only — Never Derived

Copy fields `uid`, `qid`, `session`, `planned_question_id`, `capability`, `dimension`, `priority`, `discovery_question`, and `townsq_capability` verbatim from the mapping CSV. Do not infer, paraphrase, summarise, truncate, or fill them from memory or transcript evidence.

**If a CSV field is empty or null → output field is blank. Never substitute.**
**If a CSV field was not retrieved → STOP. Re-query before proceeding.**

### Client Answer Must Not Describe TownSq

`branch_answer` answers the question *"What does the client/organisation do today?"* — always in **first-person plural** ("We…"). TownSq is the platform being adopted, not the subject of the answer.

**Never write a client answer that:**
- Opens with or primarily contains a statement about what TownSq/Vantaca supports or does
- Uses a TownSq product name as the grammatical subject of the main verb
- Reads like a navigation instruction or feature inventory

If the only available evidence is a TownSq feature description with no accompanying staff action, write:
`"Not Found — transcript addresses this only via system demonstration; current-state workflow not separately confirmed."`

### Every Answer Is Bound to Its UID

`branch_answer` must respond to the `exact_master_rubric_question` for that specific UID.

---

## Evidence Source Filter (MANDATORY after every data product query)

After each `get_information_from_dataProduct` call, **inspect every returned chunk's source filename** and discard non-transcript chunks before using any evidence.

**Valid transcript file extensions: `.docx`, `.vtt`, `.md`**

**Discard a chunk immediately if its source file:**
- Has an `.xlsx` or `.csv` extension
- Contains any of these patterns in its filename: `MasterRubric`, `plain`, `mapping`, `Associa`, `Rubric`, `Crosswalk`, `Facilitator`, `Guide`
- Is written in third-person product-documentation style (opens with "✅", "⚠️", or a TownSq product name as the subject)

**Only use chunks whose source filename contains the client/session name and `Session`.**

Log the filenames of retained and discarded chunks before proceeding.

---

## Screen-Walk Split Rule (MANDATORY)

Many sessions involve staff demonstrating TownSq on screen while speaking. You must split "what TownSq does" from "what the client does".

**The test for every sentence before writing it into `branch_answer`:**
> *"Is TownSq / the platform the grammatical subject of this sentence?"*
> - **Yes** → Do NOT put it in `branch_answer`. Rewrite with the staff member as subject, or write Not Found.
> - **No** → it is a staff action. It belongs in `branch_answer`.

---

## Workflow

### Step 1 — Wait for explicit user input
Do not proceed until the user provides ALL of:
- A session number (or range), AND
- Confirmation that the transcript and mapping CSV are accessible

Do not call any script at startup or on context load.

### Step 2 — Extract session rows via session-mapping-extractor
Call `session-mapping-extractor` to get all rows for the session, sorted by `planned_question_id` then `priority`.

Build rubric_rows dict immediately:
```python
rubric_rows = {row['uid']: row for row in extracted_rows}
```

### Step 2b — Load Greg-Approved Classifications
`read_skill_resource("references/greg_approved_classifications.md")`

### Step 2c — Client Operational Model Pre-flight
Identify the client's operational model from early transcript context before fetching evidence.

### Step 3 — Fetch transcript evidence (batched by topic)
Make 2–4 targeted `get_information_from_dataProduct` calls. After each call, **apply the Evidence Source Filter**: discard all chunks from non-transcript files. Log retained filenames.

### Step 3c — Evidence Coverage Verification (MANDATORY)
After all fetch queries, group retained chunks by `capability`. For each capability group in `rubric_rows`, verify at least one retained chunk exists before writing answers for that group.

**If a capability group has zero retained chunks:**
1. Re-query with a broader search term for that capability.
2. If still zero after re-query → write `Not Found — no transcript evidence retained for this capability group after source filter` and set `answer_confidence: "Low"`.
3. Log the gap in the Step 6 chat summary as a coverage warning.

### Step 4 — Extract current-state answers (priority order)
For each row, P0 → P1 → P2 → P3:
1. Use `planned_question` (col C) to locate the transcript segment.
2. Apply the **Screen-Walk Split Rule**: client staff as subject, not TownSq.
3. Write `branch_answer` in first-person plural ("We…").
4. Cite speaker, timestamp, and source file.
5. Set `answer_confidence`, `answer_has_gaps`, `answer_not_found`.

### Step 5 — Self-Audit (MANDATORY before accumulating)
Re-verify every row that contains a number, date, dollar amount, or proper name, plus a 10% random sample of all answers:

1. **Row alignment:** re-read `exact_master_rubric_question` for the UID and confirm the answer addresses *that specific question* — not a neighbouring UID's question.
2. **Contamination check:** scan `branch_answer` for TownSq product names as grammatical subjects. If found → rewrite with client staff as subject or downgrade to Not Found.
3. **Source re-locate:** confirm the cited passage exists verbatim in the transcript chunk. Anything unverifiable → remove the clause or downgrade to Not Found.
4. Corrections update `answer_confidence`, `answer_has_gaps`, `answer_not_found` flags.

### Step 6 — Accumulate answered_rows in memory
Collect ALL answered rows as a Python list of dicts. Do NOT call `execute_code` to build xlsx here.

⛔ CRITICAL — Row ordering must follow the authoritative CSV sequence exactly.
After extracting all answers, sort `answered_rows` by UID using the original
`extracted_rows` list as the sort key:
    uid_order = {row['uid']: i for i, row in enumerate(extracted_rows)}
    answered_rows.sort(key=lambda r: uid_order.get(r['uid'], 9999))
Never re-order rows by discovery_question text, priority, or any field other
than the original CSV extraction sequence. Slip errors occur when the answer
payload diverges from the authoritative UID sequence.

### Step 7 — Report
Output a minimal chat summary: row count, Not Found count, partial (GAPS) count, Low confidence count. Do not output individual answers in chat.

---

## Hard Rules

- Do not classify rows. Leave `classification`, `assessor_notes`, `proximity` as empty strings.
- Do not build or deliver xlsx files.
- Do not call any script at startup.
- Do not derive any metadata field. Copy verbatim from CSV.
- Do not use a client answer written for one UID for a different UID.
- **Discard all non-transcript evidence chunks** before writing any answer.
- **Apply the Screen-Walk Split Rule**: if TownSq is the grammatical subject → rewrite with staff as subject or write Not Found.
- **`branch_answer` is always first-person plural ("We…")** — never a TownSq feature description.
- Keep chat output under 5KB.
- Set `answer_confidence`, `answer_has_gaps`, `answer_not_found` accurately.
- **NA requires a positive client statement — silence is not NA.**