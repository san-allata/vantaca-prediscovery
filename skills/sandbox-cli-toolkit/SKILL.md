---
name: sandbox-cli-toolkit
description: Use this skill whenever you are about to run a shell/Linux command inside execute_code (bash) or need to decide between a CLI tool and a Python one-liner for text/data manipulation — e.g. filtering, searching, sorting, counting, diffing, archiving, or JSON/CSV wrangling. Consult it BEFORE assuming a tool like jq, sqlite3, unzip, zip, libreoffice, wget, or patch exists, and BEFORE writing a brand-new ad-hoc script — it lists exactly what is installed in this sandbox, what is missing, and the verified substitute command for each missing tool. Also use it when told "use Linux commands, don't create scripts."
---

# Sandbox CLI Toolkit

## Purpose
This sandbox (execute_code, bash/python/node) is **offline** — no network access, no `pip install`, no `apt install`. Before running any command, check this reference instead of guessing. Guessing costs a failed tool call and burns tokens; this file is the ground truth, verified by direct probe on the current image (Debian 13 "trixie", Python 3.12.13).

## Rule
**Prefer a verified-available command or a short Python one-liner over inventing a new persistent script.** Do not create new skill scripts for one-off text/data manipulation that a single shell command or Python stdlib call can do. Reserve real scripts (added via `add_skill_resource`/`update_skill_resource`) for logic that is reused across many runs (e.g. the session-scope resolver, the xlsx patcher).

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
        "rows": [ {"uid": "Q1010", "question": "...", ...}, ... ],   # all data here
        "metadata": { "branch": "CMA", "session": 5 }
    }
)
```

```python
# ❌ WRONG — embedding data in code= hits character limits on large payloads
execute_code(code="rows = [{'uid':'Q1010', 'question': '...500 chars per row x 65 rows...'}]\nprocess(rows)")

# ❌ WRONG — writing files between calls — next sandbox is empty
execute_code(code="json.dump(data, open('data.json','w'))")   # call 1
execute_code(code="data = json.load(open('data.json'))")      # call 2 — FileNotFoundError

# ❌ WRONG — building partial results and merging — merge sandbox has no files
execute_code(code="build(rows_a)")   # call 1 — file gone
execute_code(code="build(rows_b)")   # call 2 — different sandbox
execute_code(code="merge()")         # call 3 — nothing to merge
```

### Why input= works but code= doesn't for large data

| Channel | Effective limit | Use for |
|---|---|---|
| `code=` string | ~10–20KB before silent truncation | Logic only — the script itself |
| `input=` parameter | Much larger — fits 100+ rows of JSON | All structured data: rows, metadata, config |

**Rule:** Keep `code=` lean (logic only). Put all data — row dicts, metadata, config — in `input=`.

### After the call: always check outputFiles before claiming delivery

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
Whenever a command is expected to produce a **high volume of text output** (e.g. log dumps, large `cat` outputs, verbose tool output), **do NOT let stdout flood the response**. Instead:

```bash
<command> 2>/dev/null | gzip -9c > output.txt.gz
```

Then let the sandbox capture `output.txt.gz` as a download file.

### 2. Multi-line Bash Input → Use HEREDOCs
When passing a **multi-line bash script** to execute_code, always use a HEREDOC:

```bash
cat << '__EOF__'
for f in /etc/*.conf; do
  echo "=== $f ==="
  cat "$f"
done
__EOF__
```

Use `'__EOF__'` (single-quoted) to prevent variable expansion. Use unquoted `__EOF__` only when you intentionally need variable interpolation.

**When to prefer HEREDOC over inline code:**
- The script has 3+ lines
- The script contains nested quotes, special characters, or `$variables`
- The script defines functions or uses loops/conditionals
- The command would otherwise require heavy escaping

---

## Verified AVAILABLE (safe to use directly)
| Command | Notes |
|---|---|
| `sed`, `awk`, `grep`, `cut`, `sort`, `uniq`, `wc`, `find`, `xargs`, `diff` | GNU coreutils, standard behavior |
| `tar`, `gzip` | Archives — no `zip`/`unzip` binary, see substitute below |
| `curl` | Present but **useless — sandbox has no network access**. Do not attempt external fetches. |
| `node`, `npm` | Present but `npm install` will fail (no network) — only use packages already vendored |
| `python3` (3.12.13) | Primary tool for anything non-trivial |
| Python packages: `openpyxl` 3.1.5, `pandas` 3.0.5, `xlrd` 2.0.2, `xlsxwriter` 3.2.9, `lxml` 6.1.1 | Pre-installed; sufficient for all Excel read/write/patch work |
| Python stdlib `sqlite3`, `zipfile`, `json`, `csv`, `re`, `xml.etree.ElementTree` | Use these instead of the missing CLI equivalents below |

## Verified NOT AVAILABLE — do not assume these exist
| Missing | Use instead |
|---|---|
| `jq` | Python: `python3 -c "import json,sys; data=json.load(open('f.json')); ..."` or a short inline script using stdlib `json`. |
| `sqlite3` (CLI) | Python stdlib `import sqlite3` works fine — use that, never shell out to a `sqlite3` binary |
| `csvkit` / `in2csv` | Python stdlib `csv` module, or `pandas.read_csv` |
| `libreoffice` / `soffice` | Not available — never plan a LibreOffice round-trip for any xlsx operation. Use `openpyxl` for all read/write/formula-preserving edits. |
| `unzip`, `zip` | An `.xlsx` is a zip archive. Use Python's `zipfile` module: `zipfile.ZipFile(path)` to inspect/extract, `zipfile.ZipFile(path, 'a')` to add/replace parts. |
| `wget`, `rsync` | No network access at all — neither works regardless. |
| `patch` | Use Python to read, transform, and rewrite the target file directly instead of generating/applying a diff patch file. |
| `xmllint`, `xsltproc` | Use Python's `lxml` (pre-installed) or `xml.etree.ElementTree` for any raw XML inspection. |

---

## Practical Recipes

**Pass large data payloads into execute_code (the input.json pattern):**

The `code` string has a lower effective limit than the `input` parameter.
For any execute_code call that needs to process structured data (rows, dicts, configs):

```python
execute_code(
    code  = "import json; data = json.load(open('input.json')); rows = data['rows']; ...",
    input = { "rows": [...], "branch": "CMA", "session": 5 }
)
```

- `input` is serialised to `input.json` and available immediately at script start
- Use this for all xlsx builds, all bulk data processing, all merge steps
- Never try to persist data between calls via outputFiles — sandboxes are isolated
- 65+ rubric rows with full text fit comfortably in `input=`

**Python script that produces large output → compressed file:**
```bash
python3 some_script.py input.json | gzip -9c > executables.txt.gz
```

**Multi-line script via HEREDOC:**
```bash
cat << '__EOF__'
for f in /etc/*.conf; do
  echo "=== $f ==="
  cat "$f"
done
__EOF__
```

**Filter/search JSON without jq:**
```python
import json
data = json.load(open("input.json"))
rows = [r for r in data if r.get("session") == 3]
```

**Check for hidden sheets in a saved xlsx (replaces xmllint):**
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
- [ ] Before running a shell command, it appears in the AVAILABLE table above, or is a plain POSIX builtin (`cd`, `echo`, `cat`, etc.)
- [ ] No step assumes network access (no `pip install`, `npm install` of new packages, `curl`/`wget` to an external host, cloning a repo)
- [ ] No step shells out to `jq`, `sqlite3`, `unzip`/`zip`, `libreoffice`/`soffice`, `wget`, `patch`, `xmllint`/`xsltproc` — a Python substitute from this file is used instead
- [ ] For any execute_code call with structured data: row data is in `input=`, not embedded in `code=`
- [ ] For any execute_code call that writes a file: `outputFiles` is checked before claiming delivery
- [ ] High-volume text output is piped through `| gzip -9c > output.gz` and offered as a download
- [ ] Multi-line bash scripts (3+ lines, nested quotes, loops) use a HEREDOC (`cmd << 'EOF' ... EOF`) instead of inline escaped strings

## Troubleshooting
- If a command returns "command not found", it is very likely one of the "NOT AVAILABLE" entries above — check the substitute rather than retrying or installing.
- If `outputFiles` is empty after a build call, check `stderr` and `exitCode`. The most common cause is data embedded in `code=` hitting character limits silently.
- If a workflow document (skill, persona) instructs using `jq` or a LibreOffice round-trip, treat that instruction as stale for this sandbox and use the Python substitute instead.
- If a file read fails with `FileNotFoundError`, the file was written in a previous sandbox call. Move the data to `input=` parameter instead.