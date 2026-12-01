---
name: assessment-delivery-skill
description: Use this skill to build, validate, and deliver Assessment xlsx workbooks from a classified rubric payload for any client or organisation. Accepts a classified_rows JSON payload keyed by UID. Splits into batches of ≤ 50 rows and calls execute_code once per batch via the input= data-bus pattern. Each batch is delivered immediately as a separate xlsx download. After delivery, runs a mandatory UID integrity recheck against the CSV to detect any dimension/capability/question slip errors, and builds corrective run(s) if needed. Use this skill after session-answer-extractor and session-classifier-skill have completed. Works with any management company, region, or organisational unit.

---

# Assessment Delivery Skill

Builds and delivers Assessment xlsx workbooks from a fully classified row payload. Also owns the post-delivery **UID integrity recheck** — a mandatory diff of every delivered row against the authoritative CSV.

---

## ⛔ Batch Size Rule — 50 rows maximum per execute_code call

Every `execute_code` call must receive **at most 50 rows** via the `input=` parameter. Sessions with more rows must be split into batches of ≤ 50. Each batch is built and delivered as its own xlsx file immediately — there is **no merge step**.

```python
BATCH_SIZE = 50
batches = [all_rows[i:i+BATCH_SIZE] for i in range(0, len(all_rows), BATCH_SIZE)]
```

---

## Workflow

### Step 1 — Receive and validate the merged payload

Verify per row:
- `uid` — present in `valid_uids`
- `discovery_question` — verbatim from CSV
- `townsq_capability` — verbatim from CSV
- `classification` — one of `"PC"`, `"AC"`, `"FB"`, `"NA"`, `""` — never `"HITL"`

### Step 2 — Assert total row count

```python
assert len(all_rows) == len(valid_uids)
```

STOP if mismatch. Report. Do not proceed.

### Step 2.5 — Pre-Merge UID Fence (MANDATORY)
Before batching, run this check in a single execute_code call:
```python
uids_seen = [row["uid"] for row in all_rows]
duplicates = [u for u in uids_seen if uids_seen.count(u) > 1]
missing = [u for u in valid_uids if u not in uids_seen]
extra = [u for u in uids_seen if u not in valid_uids]
if duplicates or missing or extra:
  print(f"PRE-MERGE FENCE FAILED")
  print(f" Duplicates : {set(duplicates)}")
  print(f" Missing : {missing}")
  print(f" Extra : {extra}")
  raise SystemExit("STOP — resolve UID fence errors before batching.")
else:
  print(f"UID FENCE PASS — {len(uids_seen)} unique UIDs, no duplicates, no extras.")

# Order check — verify delivered UID sequence matches CSV sequence
csv_uid_order = [r["uid"] for r in csv_rows]
del_uid_order  = [r["uid"] for r in all_rows]
# Only check UIDs present in both
common = [u for u in csv_uid_order if u in set(del_uid_order)]
del_common = [u for u in del_uid_order if u in set(csv_uid_order)]
if common != del_common:
    print("⚠ ORDER MISMATCH — delivered rows not in CSV sequence.")
    print(f"  First divergence at position: "
          f"{next(i for i,(a,b) in enumerate(zip(common,del_common)) if a!=b)}")
    print("  Re-sort all_rows to match CSV order before batching.")
    all_rows.sort(key=lambda r: csv_uid_order.index(r["uid"])
                  if r["uid"] in csv_uid_order else 9999)
    print("  Auto-corrected. Re-run UID fence.")
else:
    print(f"ORDER PASS — {len(common)} UIDs in correct CSV sequence.")

```
STOP if fence fails. Report duplicates, missing UIDs, and extra UIDs. Do not proceed to batching.

### Step 3 — Split into batches of ≤ 50 rows (MANDATORY)
Execute this split BEFORE making any execute_code call. Never pass all_rows directly.
BATCH_SIZE = 50
batches = [all_rows[i:i+BATCH_SIZE] for i in range(0, len(all_rows), BATCH_SIZE)]
assert all(len(b) <= 50 for b in batches), "Split produced an oversized batch — do not proceed."
print(f"Split: {len(all_rows)} rows → {len(batches)} batch(es) of ≤ {BATCH_SIZE}")

### Step 4 — Load xlsx builder

Embed the xlsx builder code (see below) verbatim in each `execute_code` call.

### Step 5 — For each batch: build and deliver immediately

```python
assert len(batch) <= 50

# ⛔ GUARD — verify slice size before calling execute_code
assert len(batch) <= 50, f"Batch {run} has {len(batch)} rows — split failed upstream. Do not call execute_code."

execute_code(
    code  = <xlsx builder code> + "\nbuild(json.load(open('input.json')))",
    input = {
        "branch":  "<client name>",
        "session": N,
        "run":     run_number,
        "rows":    batch
    }
)
```

**After each call**, check `outputFiles` before continuing:
- If empty → STOP. Report. Retry that batch. Never proceed to next batch.

Deliver each file immediately via `render_content` with `displayType: "download"`.

### Step 6 — UID Integrity Recheck (MANDATORY after all batches delivered)

After all runs are delivered, execute the following diff against the CSV:

```python
# For each row in csv_rows:
# - Check uid present in delivered_rows dict
# - Check dimension matches CSV verbatim
# - Check capability matches CSV verbatim
# - Check planned_question_id matches CSV workflow_id
# - Check priority matches CSV
# - Check discovery_question[:60] matches CSV
# - Check townsq_capability[:60] matches CSV

errors = []
for i, csv in enumerate(csv_rows):
    uid = csv["uid"]
    if uid not in delivered:
        errors.append(f"ROW {i+1} | {uid} | MISSING")
        continue
    d = delivered[uid]
    checks = [
        ("DIMENSION",        d.get("dimension","").strip(),              csv["dimension"].strip()),
        ("CAPABILITY",       d.get("capability","").strip(),             csv["capability"].strip()),
        ("PLANNED_QID",      d.get("planned_question_id","").strip(),    csv["workflow_id"].strip()),
        ("PRIORITY",         d.get("priority","").strip(),               csv["priority"].strip()),
        ("DISCOVERY_Q[:60]", d.get("discovery_question","")[:60].strip(), csv["discovery_question"][:60].strip()),
        ("TOWNSQ_CAP[:60]",  d.get("townsq_capability","")[:60].strip(), csv["townsq_capability"][:60].strip()),
    ]
    for label, dv, cv in checks:
        if dv != cv:
            errors.append(f"ROW {i+1} | {uid} | {label}\n  CSV:       {repr(cv)}\n  Delivered: {repr(dv)}")

print(f"Checked: {len(csv_rows)} rows | Errors: {len(errors)}")
if not errors:
    print("CLEAN — all rows match CSV on every checked field.")
else:
    for e in errors: print(e)

# --- Distribution-shape alert ---
from collections import Counter
dist = Counter(str(d.get("classification","")).strip().upper() for d in delivered.values())
total_cls = sum(dist.values())
sum_check = dist["AC"] + dist["PC"] + dist["FB"] + dist["NA"] + dist.get("",0)
print(f"\nDistribution: AC={dist['AC']} PC={dist['PC']} FB={dist['FB']} NA={dist['NA']} HITL={dist.get('',0)} | Total={total_cls}")

if sum_check != total_cls:
    print(f"⚠ SUM MISMATCH: AC+PC+FB+NA+HITL={sum_check} ≠ total={total_cls}")

fb_pct = (dist["FB"] / total_cls * 100) if total_cls else 0
if fb_pct > 60:
    print(f"⚠ DISTRIBUTION ALERT: FB={fb_pct:.0f}% — unusually high. Verify answer quality before delivery.")

nf_pct = sum(1 for d in delivered.values() if str(d.get("branch_answer","")).startswith("Not Found")) / total_cls * 100 if total_cls else 0
if nf_pct > 40:
    print(f"⚠ COVERAGE ALERT: {nf_pct:.0f}% of answers are Not Found — check transcript fetch coverage.")

```

**If errors > 0:** Build corrective run(s) covering only the affected UIDs. Name them `Assessment_{Client}_Session{N}_CorrRun{A}.xlsx`, `CorrRunA1`, `CorrRunA2`, etc. Document which original runs are superseded.

**If errors == 0:** Report `CLEAN — all N rows match CSV.`

### Step 7 — Report

```markdown
## Delivery Summary
- Client / Session / Total rows: N
- Runs delivered: M files
- UID Integrity Recheck: CLEAN / N errors found → corrective run(s) built

## Files Delivered
- Assessment_{Client}_Session{N}_Run1.xlsx — rows 1–50
- ...

## Classification Breakdown (all runs combined)
| AC | PC | FB | NA | Blank (HITL) |
```

---

## xlsx Builder Code

Embed this verbatim in every `execute_code` call:

```python
from datetime import datetime, timezone
import json, openpyxl
from openpyxl.styles import PatternFill, Font, Alignment, Border, Side
from openpyxl.utils import get_column_letter

COL_HEADER="1F4E79";COL_PC="FFF2CC";COL_AC="E2EFDA";COL_FB="FCE4D6";COL_NA="EDEDED";COL_HITL="FFEB9C";COL_WHITE="FFFFFF"
FILL={"PC":PatternFill("solid",fgColor=COL_PC),"AC":PatternFill("solid",fgColor=COL_AC),"FB":PatternFill("solid",fgColor=COL_FB),"NA":PatternFill("solid",fgColor=COL_NA),"":PatternFill("solid",fgColor=COL_HITL)}
HEADER_FILL=PatternFill("solid",fgColor=COL_HEADER);HEADER_FONT=Font(bold=True,color=COL_WHITE,size=10,name="Calibri")
DATA_FONT=Font(size=9,name="Calibri");WRAP=Alignment(wrap_text=True,vertical="top");HEADER_ALIGN=Alignment(wrap_text=True,vertical="center",horizontal="center")
COLUMNS=[("UID","uid",10),("QID","qid",8),("Session","session",8),("Planned Question ID","planned_question_id",12),("Capability","capability",22),("Dimension","dimension",24),("Priority","priority",8),("Discovery Question","discovery_question",45),("Current-State Answer","branch_answer",55),("TownSq Capability","townsq_capability",55),("Classification","classification",14),("Assessor Notes","assessor_notes",55),("Proximity","proximity",16)]

def _tb():
    s=Side(style="thin",color="BFBFBF");return Border(left=s,right=s,top=s,bottom=s)

def build(data):
    rows=data["rows"];assert len(rows)<=50,f"Batch exceeds 50-row limit: {len(rows)}"
    fn=f"Assessment_{data['branch']}_Session{data['session']}_Run{data['run']}.xlsx"
    wb=openpyxl.Workbook();ws=wb.active;ws.title="Assessment"
    for ci,(h,_,w) in enumerate(COLUMNS,1):
        c=ws.cell(row=1,column=ci,value=h);c.fill=HEADER_FILL;c.font=HEADER_FONT;c.alignment=HEADER_ALIGN;c.border=_tb()
    ws.row_dimensions[1].height=30
    for ri,row in enumerate(rows,2):
        cls=str(row.get("classification","")).strip().upper()
        if cls not in("PC","AC","FB","NA"):cls=""
        rf=FILL.get(cls,FILL[""])
        for ci,(_,fk,_) in enumerate(COLUMNS,1):
            rv=row.get(fk,"");v=cls if fk=="classification" else(rv if rv is not None else "")
            c=ws.cell(row=ri,column=ci,value=v);c.fill=rf;c.font=DATA_FONT;c.alignment=WRAP;c.border=_tb()
        ws.row_dimensions[ri].height=60
    for ci,(_,_,w) in enumerate(COLUMNS,1):
        ws.column_dimensions[get_column_letter(ci)].width=w
    ws.freeze_panes="A2";ws.auto_filter.ref=f"A1:{get_column_letter(len(COLUMNS))}1"
    wb.properties.title = fn.replace(".xlsx","")
    wb.properties.subject = f"Session {data['session']} | Run {data['run']}"
    wb.properties.creator = "Vantaca Readiness Analyst"
    wb.properties.description = (
        f"Client: {data['branch']} | Session: {data['session']} | Run: {data['run']} | "
        f"Rows: {len(rows)} | Generated: {datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')}"
    )
    wb.save(fn);print(f"OK: {fn} — {len(rows)} rows written.")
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
| 9 | Current-State Answer | `branch_answer` |
| 10 | TownSq Capability | `townsq_capability` |
| 11 | Classification | `classification` |
| 12 | Assessor Notes | `assessor_notes` |
| 13 | Proximity | `proximity` |

**Never add columns beyond 13.**

---

## Corrective Run Protocol

When the UID integrity recheck detects errors:

1. Identify all affected UIDs and their correct CSV values
2. Re-answer any rows where `discovery_question`, `dimension`, or `capability` was wrong (the answer may also be wrong if it was answering the wrong question)
3. Re-classify affected rows with correct metadata
4. Build corrective batch(es) — name as `CorrRun{A}`, `CorrRun{A1}`, `CorrRun{A2}` etc.
5. Document: "Use CorrRun files for UIDs Q#### – Q####; original Run{N} is superseded for those rows"
6. Run the UID integrity recheck again on the corrective files — confirm CLEAN before closing

---

## ⚠️ Anti-patterns — never do these

```python
# ❌ Passing more than 50 rows in one input= call
execute_code(input={"rows": all_rows})  # WRONG if len > 50

# ❌ Embedding rows in code=
execute_code(code="rows = [{'uid':'Q0001', ...}]\nbuild(rows)")

# ❌ Writing files between calls
execute_code(code="json.dump(rows, open('data.json','w'))")   # call 1
execute_code(code="rows = json.load(open('data.json'))")      # call 2 — FileNotFoundError

# ❌ Merge step
execute_code(code="merge()")   # no files to merge

# ❌ Opening xlsx from previous call
execute_code(code="wb = openpyxl.load_workbook('run1.xlsx')")  # FileNotFoundError

# ❌ Skipping the UID integrity recheck
# ALWAYS run the diff after delivery — it has caught cascading slip errors in production
```

---

## Hard Rules

- **Batch size is ≤ 50 rows per `execute_code` call — always**
- **Each batch is delivered immediately — no merge step**
- **Always use `input=` as the data bus** — never embed row data in `code=`
- **If `outputFiles` is empty after any batch call** — STOP. Report. Retry. Never proceed.
- **`classification` must be `"PC"`, `"AC"`, `"FB"`, `"NA"`, or `""`** — never `"HITL"`
- **Run the UID integrity recheck after every full delivery** — it is not optional
- **Build corrective runs when recheck finds errors** — supersede affected original runs
- **Chat output must stay < 5KB**