#!/usr/bin/env bash
#------------------------------------------------------------------------------
# Script : exportar_dbs.sh  (Hans Wehr export tool)
# Desc   : Generates derived databases and text exports from hans_wehr.db
#
#   db/arabic-portuguese.db              Arabic + Portuguese
#   db/arabic-english.db                 Arabic + English  (all entries)
#   db/arabic-english-portuguese.db      Arabic + English + Portuguese
#
#   txt/  and  yaml/  mirrors of the above
#
# Usage  : ./exportar_dbs.sh
#------------------------------------------------------------------------------
SRC="hans_wehr.db"

if [[ ! -f "$SRC" ]]; then
    echo "Error: source database '$SRC' not found."
    exit 1
fi

mkdir -p db txt yaml

TOTAL=$(sqlite3 "$SRC" "SELECT COUNT(*) FROM entries;")
TRANSLATED=$(sqlite3 "$SRC" "SELECT COUNT(*) FROM entries WHERE content_pt IS NOT NULL AND content_pt != '';")

echo ""
echo "════════════════════════════════════════════════════════"
printf "  Source      : %s\n" "$SRC"
printf "  Total       : %d  |  Translated: %d\n" "$TOTAL" "$TRANSLATED"
echo "════════════════════════════════════════════════════════"
echo ""

# ── helper ────────────────────────────────────────────────────────────────────
create_db() {
    local dest="$1" schema="$2" insert="$3" index="$4"
    rm -f "$dest"
    sqlite3 "$dest" "$schema"
    sqlite3 "$dest" "ATTACH '$SRC' AS src; $insert"
    [[ -n "$index" ]] && sqlite3 "$dest" "$index"
    local count
    count=$(sqlite3 "$dest" "SELECT COUNT(*) FROM entries;")
    printf "  %-42s → %d entries\n" "$dest" "$count"
}

echo "  Generating .db files..."
echo ""

# ── 1. Arabic + Portuguese ────────────────────────────────────────────────────
create_db "db/arabic-portuguese.db" \
    "CREATE TABLE entries (
        id       INTEGER PRIMARY KEY,
        arabic   TEXT NOT NULL,
        number   INTEGER,
        translit TEXT,
        content  TEXT NOT NULL
     );" \
    "INSERT INTO entries (id, arabic, number, translit, content)
     SELECT id, arabic, number, translit, content_pt
     FROM src.entries
     WHERE content_pt IS NOT NULL AND content_pt != '';" \
    "CREATE INDEX idx_arabic ON entries(arabic);"

# ── 2. Arabic + English ───────────────────────────────────────────────────────
create_db "db/arabic-english.db" \
    "CREATE TABLE entries (
        id       INTEGER PRIMARY KEY,
        arabic   TEXT NOT NULL,
        number   INTEGER,
        translit TEXT,
        content  TEXT NOT NULL
     );" \
    "INSERT INTO entries (id, arabic, number, translit, content)
     SELECT id, arabic, number, translit, content
     FROM src.entries;" \
    "CREATE INDEX idx_arabic ON entries(arabic);"

# ── 3. Arabic + English + Portuguese ──────────────────────────────────────────
create_db "db/arabic-english-portuguese.db" \
    "CREATE TABLE entries (
        id         INTEGER PRIMARY KEY,
        arabic     TEXT NOT NULL,
        number     INTEGER,
        translit   TEXT,
        content_en TEXT NOT NULL,
        content_pt TEXT
     );" \
    "INSERT INTO entries (id, arabic, number, translit, content_en, content_pt)
     SELECT id, arabic, number, translit, content, content_pt
     FROM src.entries
     WHERE content_pt IS NOT NULL AND content_pt != '';" \
    "CREATE INDEX idx_arabic ON entries(arabic);"

echo ""
echo "  Generating .txt and .yaml files..."
echo ""

python3 << 'PYEOF'
import sqlite3

SRC = "hans_wehr.db"

def yaml_scalar(s):
    if s is None:
        return "~"
    if any(c in s for c in (':', '#', '[', ']', '{', '}', ',', '&', '*', '?',
                             '|', '-', '<', '>', '=', '!', '%', '@', '`',
                             '"', "'", '\n', '\r')):
        escaped = s.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n')
        return f'"{escaped}"'
    if not s.strip() or s[0] in (' ', '\t'):
        return f'"{s.replace(chr(92), chr(92)*2).replace(chr(34), chr(92)+chr(34))}"'
    return s

def write_entry_txt(ft, r, fields):
    head = f"[{r['id']}] {r['arabic']}"
    if r['translit']:
        head += f"  ({r['translit']})"
    ft.write(head + "\n")
    for label, col in fields:
        val = r[col]
        if val:
            ft.write(f"{label}: {val}\n")
    ft.write("\n")

def write_entry_yaml(fy, r, fields):
    fy.write(f"- id: {r['id']}\n")
    fy.write(f"  arabic: {yaml_scalar(r['arabic'])}\n")
    if r['translit']:
        fy.write(f"  translit: {yaml_scalar(r['translit'])}\n")
    for label, col in fields:
        val = r[col]
        if val:
            fy.write(f"  {label}: {yaml_scalar(val)}\n")

con = sqlite3.connect(SRC)
con.row_factory = sqlite3.Row
cur = con.cursor()

# arabic-portuguese
rows = cur.execute("""
    SELECT id, arabic, number, translit, content_pt
    FROM entries WHERE content_pt IS NOT NULL AND content_pt != ''
    ORDER BY id""").fetchall()
with open("txt/arabic-portuguese.txt", "w", encoding="utf-8") as ft, \
     open("yaml/arabic-portuguese.yaml", "w", encoding="utf-8") as fy:
    fy.write("# Hans Wehr — Arabic-Portuguese\n---\n")
    for r in rows:
        write_entry_txt(ft, r, [("PT", "content_pt")])
        write_entry_yaml(fy, r, [("pt", "content_pt")])
print(f"  txt/arabic-portuguese.txt  /  yaml/arabic-portuguese.yaml   → {len(rows)} entries")

# arabic-english
rows = cur.execute("""
    SELECT id, arabic, number, translit, content
    FROM entries ORDER BY id""").fetchall()
with open("txt/arabic-english.txt", "w", encoding="utf-8") as ft, \
     open("yaml/arabic-english.yaml", "w", encoding="utf-8") as fy:
    fy.write("# Hans Wehr — Arabic-English\n---\n")
    for r in rows:
        write_entry_txt(ft, r, [("EN", "content")])
        write_entry_yaml(fy, r, [("en", "content")])
print(f"  txt/arabic-english.txt     /  yaml/arabic-english.yaml      → {len(rows)} entries")

# arabic-english-portuguese
rows = cur.execute("""
    SELECT id, arabic, number, translit, content, content_pt
    FROM entries WHERE content_pt IS NOT NULL AND content_pt != ''
    ORDER BY id""").fetchall()
with open("txt/arabic-english-portuguese.txt", "w", encoding="utf-8") as ft, \
     open("yaml/arabic-english-portuguese.yaml", "w", encoding="utf-8") as fy:
    fy.write("# Hans Wehr — Arabic-English-Portuguese\n---\n")
    for r in rows:
        write_entry_txt(ft, r, [("EN", "content"), ("PT", "content_pt")])
        write_entry_yaml(fy, r, [("en", "content"), ("pt", "content_pt")])
print(f"  txt/arabic-english-portuguese.txt  /  yaml/arabic-english-portuguese.yaml → {len(rows)} entries")

con.close()
PYEOF

echo ""
echo "════════════════════════════════════════════════════════"
echo "  All files generated:"
echo "  db/   arabic-portuguese.db"
echo "        arabic-english.db"
echo "        arabic-english-portuguese.db"
echo "  txt/  arabic-portuguese.txt"
echo "        arabic-english.txt"
echo "        arabic-english-portuguese.txt"
echo "  yaml/ arabic-portuguese.yaml"
echo "        arabic-english.yaml"
echo "        arabic-english-portuguese.yaml"
echo "════════════════════════════════════════════════════════"
echo ""

SRC="hans_wehr.db"

if [[ ! -f "$SRC" ]]; then
    echo "Erro: banco '$SRC' não encontrado."
    exit 1
fi

TOTAL=$(sqlite3 "$SRC" "SELECT COUNT(*) FROM entries;")
TRADUZIDAS=$(sqlite3 "$SRC" "SELECT COUNT(*) FROM entries WHERE content_pt IS NOT NULL AND content_pt != '';")

echo ""
echo "════════════════════════════════════════════════════════"
printf "  Fonte       : %s\n" "$SRC"
printf "  Total       : %d  |  Traduzidas: %d\n" "$TOTAL" "$TRADUZIDAS"
echo "════════════════════════════════════════════════════════"
echo ""

# ── função auxiliar ───────────────────────────────────────────────────────────
create_db() {
    local dest="$1"
    local schema="$2"
    local insert="$3"
    local index="$4"

    rm -f "$dest"
    sqlite3 "$dest" "$schema"
    sqlite3 "$dest" "ATTACH '$SRC' AS src; $insert"
    [[ -n "$index" ]] && sqlite3 "$dest" "$index"
    local count
    count=$(sqlite3 "$dest" "SELECT COUNT(*) FROM entries;")
    printf "  %-20s → %d entradas\n" "$dest" "$count"
}

# ── 1. Árabe + Português ──────────────────────────────────────────────────────
create_db "ar_pt.db" \
    "CREATE TABLE entries (
        id       INTEGER PRIMARY KEY,
        arabic   TEXT NOT NULL,
        number   INTEGER,
        translit TEXT,
        content  TEXT NOT NULL
     );" \
    "INSERT INTO entries (id, arabic, number, translit, content)
     SELECT id, arabic, number, translit, content_pt
     FROM src.entries
     WHERE content_pt IS NOT NULL AND content_pt != '';" \
    "CREATE INDEX idx_arabic ON entries(arabic);"

# ── 2. Árabe + Inglês ─────────────────────────────────────────────────────────
create_db "ar_en.db" \
    "CREATE TABLE entries (
        id       INTEGER PRIMARY KEY,
        arabic   TEXT NOT NULL,
        number   INTEGER,
        translit TEXT,
        content  TEXT NOT NULL
     );" \
    "INSERT INTO entries (id, arabic, number, translit, content)
     SELECT id, arabic, number, translit, content
     FROM src.entries;" \
    "CREATE INDEX idx_arabic ON entries(arabic);"

# ── 3. Árabe + Inglês + Português ─────────────────────────────────────────────
create_db "ar_en_pt.db" \
    "CREATE TABLE entries (
        id         INTEGER PRIMARY KEY,
        arabic     TEXT NOT NULL,
        number     INTEGER,
        translit   TEXT,
        content_en TEXT NOT NULL,
        content_pt TEXT
     );" \
    "INSERT INTO entries (id, arabic, number, translit, content_en, content_pt)
     SELECT id, arabic, number, translit, content, content_pt
     FROM src.entries
     WHERE content_pt IS NOT NULL AND content_pt != '';" \
    "CREATE INDEX idx_arabic ON entries(arabic);"

