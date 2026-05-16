# Hans Wehr — Arabic-Portuguese-English Dictionary

Open-format conversion of the classic **Hans Wehr Dictionary of Modern Written Arabic** (SQLite, TXT, YAML), with automatic machine translation from English into **Portuguese**.

Useful for Arabic learners, language app developers, Semitic linguistics researchers, flashcard creators (Anki, etc.) and NLP pipelines.

---

## Available files

| File | Languages | Entries |
|------|-----------|---------|
| `db/arabic-portuguese.db` · `txt/arabic-portuguese.txt` · `yaml/arabic-portuguese.yaml` | Arabic → Portuguese | translated only |
| `db/arabic-english.db` · `txt/arabic-english.txt` · `yaml/arabic-english.yaml` | Arabic → English | all |
| `db/arabic-english-portuguese.db` · `txt/arabic-english-portuguese.txt` · `yaml/arabic-english-portuguese.yaml` | Arabic → English + Portuguese | translated only |
| `hans_wehr.db` | Full source database | all |

**Folder layout:**
```
db/     ← SQLite databases
txt/    ← plain text exports
yaml/   ← structured YAML exports
```

---

## Data structure

### SQLite (`.db`)

```sql
-- db/arabic-portuguese.db  and  db/arabic-english.db
CREATE TABLE entries (
    id       INTEGER PRIMARY KEY,
    arabic   TEXT NOT NULL,   -- Arabic script word
    number   INTEGER,         -- entry number in the original book
    translit TEXT,            -- transliteration (e.g. kitāb, ʿilm)
    content  TEXT NOT NULL    -- definition (PT in ar_pt, EN in ar_en)
);

-- ar_en_pt.db
CREATE TABLE entries (
    id         INTEGER PRIMARY KEY,
    arabic     TEXT NOT NULL,
    number     INTEGER,
    translit   TEXT,
    content_en TEXT NOT NULL,  -- English definition
    content_pt TEXT            -- Portuguese definition
);
```

**Search keys:**
- `arabic` — exact or prefix match: `WHERE arabic = 'كتب'` / `WHERE arabic LIKE 'كت%'`
- `translit` — transliteration search: `WHERE translit LIKE 'kit%'`
- `content` — definition search: `WHERE content LIKE '%book%'`
- FTS5 available in `hans_wehr.db`: `entries_fts MATCH 'book'`

---

### TXT (`.txt`)

Human-readable format, one entry per block:

```
[42] كَتَبَ  (kataba)
EN: to write, to prescribe, to correspond with someone

[43] كِتَاب  (kitāb)
PT: livro; escrita; carta; documento; contrato
```

Each entry contains:
- `[id]` — unique numeric identifier
- Original Arabic script
- `(translit)` — transliteration in parentheses, when available
- `EN:` or `PT:` — definition in the file's language

---

### YAML (`.yaml`)

Structured format for integration with applications, APIs and data pipelines:

```yaml
- id: 43
  arabic: كِتَاب
  translit: kitāb
  pt: livro; escrita; carta; documento; contrato

- id: 44
  arabic: مَكْتَبَة
  translit: maktaba
  en: library; bookshop; desk
  pt: biblioteca; livraria; escrivaninha
```

Strings containing special characters (`:`, `[`, `#`, etc.) are automatically double-quoted for valid YAML.

---

## How to use

### Python

```python
import sqlite3

con = sqlite3.connect("ar_en_pt.db")
cur = con.cursor()

# search by Arabic word
cur.execute("SELECT * FROM entries WHERE arabic = ?", ("كتب",))

# search by transliteration prefix
cur.execute("SELECT * FROM entries WHERE translit LIKE ?", ("kit%",))

# search by Portuguese meaning
cur.execute("SELECT * FROM entries WHERE content_pt LIKE ?", ("%livro%",))
```

### Terminal

```bash
# exact match
sqlite3 db/arabic-english-portuguese.db "SELECT arabic, translit, content_pt FROM entries WHERE arabic = 'كتب';"

# full-text search (hans_wehr.db only)
sqlite3 hans_wehr.db "SELECT e.arabic, e.content FROM entries_fts f JOIN entries e ON f.rowid = e.id WHERE entries_fts MATCH 'eternal';"
```

---

## Transliteration

The dictionary uses the Hans Wehr transliteration system. Special characters:

| Arabic | Translit | Meaning |
|--------|----------|---------|
| ا | ā | long alef |
| ي | ī | long ya |
| و | ū | long waw |
| ع | ʿ | ʿayn |
| ح | ḥ | emphatic ha |
| ط | ṭ | emphatic ta |
| ص | ṣ | emphatic sad |
| ث | ṯ | tha |

---

## Scripts

| Script | Function |
|--------|----------|
| `traduzir_db2.sh` | Translates EN→PT via LibreTranslate (resumable by checkpoint) |
| `exportar_dbs.sh` | Generates all `.db`, `.txt` and `.yaml` export files |
| `busca_db.sh` | Interactive search in the terminal (Arabic/EN full-text) |
| `arabic-dict.sh` | CLI editor and searcher — see below |

---

## Translation — LibreTranslate

The Portuguese definitions were generated with **[LibreTranslate](https://github.com/LibreTranslate/LibreTranslate)**, a free and open-source machine translation API that runs fully offline.

```bash
# install
pip install libretranslate

# run locally (loads only EN and PT models — faster, less RAM)
libretranslate --load-only en,pt --disable-web-ui
```

The translation pipeline (`traduzir_db2.sh`) pre-processes each entry before sending it to LibreTranslate:
- Arabic script is extracted and preserved via placeholders
- Transliteration tokens (ā, ī, ū, ʿ, ḥ…) are stripped
- The entry headword is kept as-is in the output
- Placeholders are restored after translation

> LibreTranslate runs at `http://localhost:5000` by default. No API key or internet connection required.

---

## arabic-dict.sh — CLI Tool

Fast command-line interface for searching and editing entries directly in `hans_wehr.db`.

```bash
./arabic-dict.sh -search <term>   # search all fields (arabic, translit, EN, PT)
./arabic-dict.sh -id     <id>     # show entry by id
./arabic-dict.sh -edit   <id>     # open interactive editor for entry by id
./arabic-dict.sh -stats           # database statistics
./arabic-dict.sh -help            # show usage
```

### Search — `-search` / `-s`

Searches simultaneously across all fields: Arabic script, transliteration, English definition and Portuguese definition.

```bash
./arabic-dict.sh -search book           # matches any field containing "book"
./arabic-dict.sh -search kit@b          # @ = wildcard  →  kitāb, kitab, kittb …
./arabic-dict.sh -search @livro@        # contains "livro" anywhere
./arabic-dict.sh -search كتب            # Arabic script search
./arabic-dict.sh -s eternal             # short form
```

The `@` character acts as a SQL wildcard (`%`). If no `@` is used, the term is automatically wrapped as `%term%` (substring match).

Results are displayed with color-coded fields:
- **Arabic** — bold, in the header
- `translit` — transliteration (yellow)
- `EN` — English definition (green)
- `PT` — Portuguese definition (cyan)

### Editor — `-edit` / `-e`

Opens an interactive editor for any entry by numeric `id`.

```bash
./arabic-dict.sh -edit 42
./arabic-dict.sh -e 42
```

Workflow:
1. Displays the current entry with all fields
2. Prompts for each field — **press Enter to keep the current value**
3. Shows a preview of the changes before saving
4. Confirms with `y` before writing to the database

Fields editable: `arabic`, `translit`, `EN (content)`, `PT (content_pt)`.

---

## Tags / Keywords

arabic portuguese dictionary · arabic english dictionary · Hans Wehr português · قاموس عربي برتغالي · Arabic English Portuguese · dicionário árabe digital · Arabic NLP dataset · Arabic flashcards · Anki arabic · arabic sqlite database · arabic yaml dataset · arabic transliteration · Modern Written Arabic · MSA dictionary · learn arabic portuguese · arabic open data · قاموس هانز فير · arabic language learning · semitic linguistics · arabic corpus

---

## Source & Credits

The source word list (TXT) was obtained from **[a3f/arabic-wordlists](https://github.com/a3f/arabic-wordlists)**, which contains digitized entries from the **Hans Wehr Arabic-English dictionary** corpus.

The Portuguese translations (`content_pt`) were generated from the English definitions using **[LibreTranslate](https://github.com/LibreTranslate/LibreTranslate)** with custom pre-processing to preserve Arabic script and transliteration headwords.

---
