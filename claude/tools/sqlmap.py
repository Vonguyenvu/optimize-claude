"""sqlmap: zero-token index of SQL projects (which script writes/reads which table).

Usage: python sqlmap.py <project_dir>
Writes <project_dir>/.sqlmap/SQLMAP.md. Claude greps it instead of opening many .sql files.
"""
import re
import sys
from collections import defaultdict
from pathlib import Path

SKIP = {".git", "node_modules", ".venv", "venv", "__pycache__", ".sqlmap", "graphify-out"}
IDENT = r'((?:"[^"]+"|\[[^\]]+\]|`[^`]+`|[A-Za-z_#@][\w$#@]*)(?:\s*\.{1,2}\s*(?:"[^"]+"|\[[^\]]+\]|`[^`]+`|[A-Za-z_#@][\w$#@]*)){0,2})'
WRITE = re.compile(
    r"\b(?:insert\s+(?:/\*.*?\*/\s*)?(?:all\s+)?(?:into|overwrite\s+table)|merge\s+(?:/\*.*?\*/\s*)?into"
    r"|create\s+(?:or\s+replace\s+)?(?:global\s+temporary\s+|temp(?:orary)?\s+)?(?:table|view|materialized\s+view)(?:\s+if\s+not\s+exists)?"
    r"|truncate\s+table|delete\s+from|drop\s+table(?:\s+if\s+exists)?|alter\s+table)\s+" + IDENT,
    re.I | re.S,
)
UPDATE = re.compile(r"\bupdate\s+(?:/\*.*?\*/\s*)?" + IDENT + r"(?:\s+\w+)?\s+set\b", re.I | re.S)
READ = re.compile(r"\b(?:from|join|using)\s+" + IDENT, re.I)
CTE = re.compile(r"(?:\bwith|,)\s*([A-Za-z_]\w*)\s+as\s*\(", re.I)
TARGET_HDR = re.compile(r"--\s*target\s*:\s*([\w.\"]+)", re.I)
NOT_TABLE = {"dual", "select", "lateral", "table", "unnest", "values", "the", "a", "an"}


def norm(name):
    return re.sub(r'["\[\]`\s]', "", name).upper()


def strip(sql):
    sql = re.sub(r"/\*(?!\s*\+).*?\*/", " ", sql, flags=re.S)
    sql = re.sub(r"--[^\n]*", " ", sql)
    return re.sub(r"'(?:[^']|'')*'", "''", sql)


def scan(path):
    raw = path.read_text(encoding="utf-8", errors="replace")
    hdr = {norm(m) for m in TARGET_HDR.findall(raw)}
    sql = strip(raw)
    ctes = {norm(c) for c in CTE.findall(sql)}
    writes = {norm(m) for m in WRITE.findall(sql)} | {norm(m) for m in UPDATE.findall(sql)} | hdr
    reads = {norm(m) for m in READ.findall(sql)}
    bad = lambda t: t.lower() in NOT_TABLE or t in ctes or t.isdigit()
    writes = {t for t in writes if not bad(t)}
    reads = {t for t in reads if not bad(t)} - writes
    return writes, reads


def main(root):
    root = Path(root).resolve()
    files = [p for p in root.rglob("*.sql") if not SKIP & set(p.relative_to(root).parts)]
    if not files:
        return 0
    writers, readers, per_file = defaultdict(set), defaultdict(set), {}
    for p in sorted(files):
        rel = p.relative_to(root).as_posix()
        w, r = scan(p)
        per_file[rel] = (w, r)
        for t in w:
            writers[t].add(rel)
        for t in r:
            readers[t].add(rel)
    tables = sorted(set(writers) | set(readers))
    out = [
        f"# SQLMAP ({len(files)} .sql files, {len(tables)} tables) - auto-generated, do not edit",
        "Grep this file for a table/script name. W = script writes/creates it, R = script reads it.",
        "",
        "## Tables",
    ]
    for t in tables:
        line = f"- {t}"
        if writers[t]:
            line += " | W: " + ", ".join(sorted(writers[t]))
        if readers[t]:
            line += " | R: " + ", ".join(sorted(readers[t]))
        out.append(line)
    out += ["", "## Scripts"]
    for rel, (w, r) in per_file.items():
        out.append(f"- {rel} | W: {', '.join(sorted(w)) or '-'} | R: {', '.join(sorted(r)) or '-'}")
    dest = root / ".sqlmap"
    dest.mkdir(exist_ok=True)
    (dest / "SQLMAP.md").write_text("\n".join(out) + "\n", encoding="utf-8")
    print(f"sqlmap: {len(files)} files, {len(tables)} tables -> {dest / 'SQLMAP.md'}")
    return 0


CODE_EXT = {".py", ".gd", ".js", ".jsx", ".mjs", ".cjs", ".ts", ".tsx", ".go", ".rs", ".java", ".kt", ".cs",
            ".rb", ".php", ".swift", ".c", ".h", ".cpp", ".hpp", ".lua", ".scala", ".dart", ".vue", ".svelte"}
PRUNE = SKIP | {"dist", "build", "target", "out", ".next", "vendor", "coverage", ".idea", ".vscode"}


def detect(root, limit=20000):
    """Print 'sql=0|1 code=0|1' quickly (prunes vendor dirs, caps files walked)."""
    import os
    sql = code = 0
    seen = 0
    for d, dirs, files in os.walk(root):
        dirs[:] = [x for x in dirs if x not in PRUNE and not x.startswith(".")]
        for f in files:
            ext = os.path.splitext(f)[1].lower()
            sql = sql or ext == ".sql"
            code = code or ext in CODE_EXT
            seen += 1
        if (sql and code) or seen > limit:
            break
    print(f"sql={int(sql)} code={int(code)}")
    return 0


if __name__ == "__main__":
    args = sys.argv[1:]
    if args[:1] == ["--detect"]:
        sys.exit(detect(args[1] if len(args) > 1 else "."))
    sys.exit(main(args[0] if args else "."))
