---
name: sandbox-cli-toolkit
description: Use this skill whenever you are about to run a shell/Linux command inside execute_code (bash) or need to decide between a CLI tool and a Python one-liner for text/data manipulation — e.g. filtering, searching, sorting, counting, diffing, archiving, or JSON/CSV wrangling. Consult it BEFORE assuming a tool like jq, sqlite3, unzip, zip, libreoffice, wget, or patch exists, and BEFORE writing a brand-new ad-hoc script — it lists exactly what is installed in this sandbox, what is missing, and the verified substitute command for each missing tool. Also use it when told "use Linux commands, don't create scripts."
---

# Sandbox CLI Toolkit

## Purpose
This sandbox (execute_code, bash/python/node) is **offline** — no network access, no `pip install`, no `apt install`. Before running any command, check this reference instead of guessing. Guessing costs a failed tool call and burns tokens; this file is the ground truth, verified by direct probe on the current image (Debian 13 "trixie", Python 3.12.13).

## Rule
**Prefer a verified-available command or a short Python one-liner over inventing a new persistent script.** Do not create new skill scripts for one-off text/data manipulation that a single shell command or Python stdlib call can do. Reserve real scripts for logic that is reused across many runs.

---

## ⛔ CRITICAL: The input= Data-Bus Pattern for execute_code

> This is the most important pattern in this toolkit. Read it before every execute_code call that processes structured data.

### The problem: sandboxes are isolated

Every `execute_code` call runs in a **completely fresh, isolated sandbox**. Files written in one call do not exist in the next call. There is **no shared filesystem** between calls.

### The solution: pass data via input=, not via code= or file writes

```python
# ✅ CORRECT — data rides in the input= parameter, injected as input.json at startup
execute_code(
    code  = """
import json
data = json.load(open("input.json"))   # data arrives here before script runs
rows = data["rows"]
# ... process rows ...
""",
    input = {
        "rows": [ {"uid": "Q0001", "question": "...", ...}, ... ],   # all data here
        "metadata": { "branch": "<branch name>", "session": 1 }
    }
)
```

```python
# ❌ WRONG — embedding data in code= hits character limits on large payloads
execute_code(code="rows = [{'uid':'Q0001', 'question': '...500 chars per row x 50 rows...'}]\nprocess(rows)")

# ❌ WRONG — writing files between calls — next sandbox is empty
execute_code(code="json.dump(data, open('data.json','w'))")   # call 1
execute_code(code="data = json.load(open('data.json'))")      # call 2 — FileNotFoundError

# ❌ WRONG — building partial results and merging — merge sandbox has no files
execute_code(code="build(rows_a)")   # call 1 — file gone
execute_code(code="merge()")         # call 2 — nothing to merge

# ❌ WRONG — trying to open xlsx files from a previous call
execute_code(code="wb = openpyxl.load_workbook('run1.xlsx')")  # FileNotFoundError
```

### Batch size limit: ≤ 50 rows per input= call

For structured data builds (e.g. rubric assessment xlsx), the `input=` payload must not exceed **50 rows** per call. For sessions with more rows, split into batches and make one `execute_code` call per batch. Each batch produces and delivers its own output file. **There is no merge step** — merge calls fail because prior sandbox files do not persist.

```python
BATCH_SIZE = 50
batches = [all_rows[i:i+BATCH_SIZE] for i in range(0, len(all_rows), BATCH_SIZE)]

for run, batch in enumerate(batches, 1):
    assert len(batch) <= 50
    execute_code(
        code  = <builder script>,
        input = {"branch": "<branch>", "session": N, "run": run, "rows": batch}
    )
    # deliver output immediately — do NOT collect and merge
```

### Why input= works but code= doesn't for large data

| Channel | Effective limit | Use for |
|---|---|---|
| `code=` string | ~10–20KB before silent truncation | Logic only — the script itself |
| `input=` parameter | Much larger — fits 50 rows of JSON comfortably | All structured data: rows, metadata, config |

**Rule:** Keep `code=` lean (logic only). Put all data — row dicts, metadata, config — in `input=`. Never exceed 50 rows per call.

### After every execute_code build call: check outputFiles before claiming delivery

```python
if not output_files:
    # STOP — file was not captured — do not claim delivery
    raise RuntimeError("outputFiles empty — script may have failed silently. Check stderr/exitCode.")

# Use blobKey as content in render_content — never base64
render_content(content=output_files[0]["blobKey"], ...)
```

---

## Output Handling Rules

### 1. Large Text Output → Compress + Save as File

```bash
<command> 2>/dev/null | gzip -9c > output.txt.gz
```

### 2. Multi-line Bash Input → Use HEREDOCs

```bash
cat << '__EOF__'
for f in /etc/*.conf; do
  echo "=== $f ==="
  cat "$f"
done
__EOF__
```

Use `'__EOF__'` (single-quoted) to prevent variable expansion.

**When to prefer HEREDOC:** 3+ lines, nested quotes, special characters, loops/conditionals.

---

## Verified AVAILABLE (safe to use directly)
| Command | Notes |
|---|---|
| `sed`, `awk`, `grep`, `cut`, `sort`, `uniq`, `wc`, `find`, `xargs`, `diff` | GNU coreutils |
| `tar`, `gzip` | Archives — no `zip`/`unzip` binary |
| `curl` | Present but **useless — no network access** |
| `node`, `npm` | Present but `npm install` will fail (no network) |
| `python3` (3.12.13) | Primary tool for anything non-trivial |
| Python packages: `openpyxl` 3.1.5, `pandas` 3.0.5, `xlrd` 2.0.2, `xlsxwriter` 3.2.9, `lxml` 6.1.1 | Pre-installed |
| Python stdlib `sqlite3`, `zipfile`, `json`, `csv`, `re`, `xml.etree.ElementTree` | Use instead of missing CLI tools |

## Verified NOT AVAILABLE — do not assume these exist
| Missing | Use instead |
|---|---|
| `jq` | Python stdlib `json` |
| `sqlite3` (CLI) | Python `import sqlite3` |
| `csvkit` / `in2csv` | Python stdlib `csv` or `pandas.read_csv` |
| `libreoffice` / `soffice` | `openpyxl` for all xlsx work |
| `unzip`, `zip` | Python `zipfile` module |
| `wget`, `rsync` | No network access |
| `patch` | Python file read/transform/write |
| `xmllint`, `xsltproc` | Python `lxml` or `xml.etree.ElementTree` |

---

## Practical Recipes

**Pass structured data into execute_code (the input= pattern, ≤ 50 rows per call):**

```python
# Single batch (≤50 rows)
execute_code(
    code  = "import json; data = json.load(open('input.json')); rows = data['rows']; ...",
    input = { "rows": rows_batch, "branch": "<branch>", "session": N, "run": 1 }
)

# Multiple batches for larger datasets
BATCH_SIZE = 50
for run, batch in enumerate(all_rows[i:i+BATCH_SIZE] for i in range(0, len(all_rows), BATCH_SIZE), 1):
    execute_code(
        code  = <builder>,
        input = { "rows": batch, "branch": "<branch>", "session": N, "run": run }
    )
    # deliver output immediately — no merge step
```

- `input` is serialised to `input.json` and available immediately at script start
- Never exceed 50 rows per call
- Never try to persist data between calls — sandboxes are isolated
- Never attempt a merge step — files from prior calls are gone

**Filter/search JSON without jq:**
```python
import json
data = json.load(open("input.json"))
rows = [r for r in data if r.get("session") == 3]
```

**Check for hidden sheets in xlsx:**
```python
import zipfile, re
with zipfile.ZipFile("workbook.xlsx") as z:
    for name in z.namelist():
        if name.startswith("xl/worksheets/sheet"):
            xml = z.read(name).decode("utf-8", errors="ignore")
            if 'hidden="1"' in re.sub(r"\s+", " ", xml):
                print(f"HIDDEN SHEET FOUND: {name}")
```

---

## Validation Checklist
- [ ] Before running a shell command, it appears in the AVAILABLE table above
- [ ] No step assumes network access
- [ ] No step shells out to `jq`, `sqlite3`, `unzip`/`zip`, `libreoffice`/`soffice`, `wget`, `patch`, `xmllint`/`xsltproc`
- [ ] For any execute_code call with structured data: row data is in `input=`, not embedded in `code=`
- [ ] Each `input=` call contains **at most 50 rows** of structured data
- [ ] For any execute_code call that writes a file: `outputFiles` is checked before claiming delivery
- [ ] No merge step attempted — each batch delivers its own file directly
- [ ] High-volume text output is piped through `| gzip -9c > output.gz`
- [ ] Multi-line bash scripts use a HEREDOC

## Troubleshooting
- "command not found" → check NOT AVAILABLE table and use the Python substitute
- `outputFiles` empty → check `stderr` and `exitCode`; most common cause is data in `code=` hitting limits
- `FileNotFoundError: data.json` → file was written in a previous sandbox; move data to `input=` parameter
- `FileNotFoundError: run1.xlsx` → prior batch xlsx was in a different sandbox; no merge step is possible or needed
- If a workflow document instructs using `jq` or a LibreOffice round-trip → use the Python substitute instead
- If a workflow document instructs a merge step → skip it; each batch is a standalone deliverable