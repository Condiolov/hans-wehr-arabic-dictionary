#!/usr/bin/env bash
#------------------------------------------------------------------------------
# Script : traduzir_db.sh
# Desc   : Traduz content (en → pt) do hans_wehr.db via LibreTranslate
#          Pré-processa: remove transliteração e árabe inline antes de traduzir
#          Salva em content_pt mantendo o mesmo id
#
# Uso    : ./traduzir_db.sh [quantidade]
#   ./traduzir_db.sh        # traduz 100 entradas
#   ./traduzir_db.sh 500    # traduz 500 entradas
#   ./traduzir_db.sh 0      # traduz TUDO
#
# Antes  : libretranslate --load-only en,pt --disable-web-ui
#------------------------------------------------------------------------------
DB="./hans_wehr.db"
CHECKPOINT="./.checkpoint_pt"
LT_URL="http://localhost:5000/translate"
BATCH="${1:-100}"

if [[ ! -f "$DB" ]]; then
    echo "Erro: banco '$DB' não encontrado.";
     read
     exit 1
fi

if ! curl -s --max-time 5 "$LT_URL" -o /dev/null 2>/dev/null; then
    echo ""
    echo "╔══════════════════════════════════════════════════════════╗"
    echo "║  LibreTranslate não está rodando!                        ║"
    echo "║  Em outro terminal:                                      ║"
    echo "║    libretranslate --load-only en,pt --disable-web-ui     ║"
    echo "╚══════════════════════════════════════════════════════════╝"
    echo ""; 
   read
    exit 1
fi

sqlite3 "$DB" "ALTER TABLE entries ADD COLUMN content_pt TEXT;" 2>/dev/null || true

LAST_ID=0
[[ -f "$CHECKPOINT" ]] && LAST_ID=$(cat "$CHECKPOINT")

TOTAL=$(sqlite3 "$DB" "SELECT COUNT(*) FROM entries;")
DONE=$(sqlite3  "$DB" "SELECT COUNT(*) FROM entries WHERE content_pt IS NOT NULL AND content_pt != '';")
PENDING=$(sqlite3 "$DB" "SELECT COUNT(*) FROM entries WHERE (content_pt IS NULL OR content_pt = '') AND id > $LAST_ID;")
[[ "$BATCH" -eq 0 ]] && LIMIT_CLAUSE="" || LIMIT_CLAUSE="LIMIT $BATCH"

echo ""
echo "════════════════════════════════════════════════════════"
printf "  Banco     : %s\n" "$DB"
printf "  Total     : %d  |  Traduzidas: %d  |  Pendentes: %d\n" "$TOTAL" "$DONE" "$PENDING"
printf "  Lote      : %s\n" "${BATCH:-tudo}"
printf "  Último id : %d\n" "$LAST_ID"
echo "  Ctrl+C    : salva checkpoint e para (retoma depois)"
echo "════════════════════════════════════════════════════════"
echo ""

if [[ "$PENDING" -eq 0 ]]; then
    echo "✓ Todas as entradas já foram traduzidas!"; 
   read
    exit 0
fi

# ── processador + tradutor (Python com placeholders) ─────────────────────────
# Estratégia:
#   1. Árabe (em parênteses ou solto) é extraído para placeholders P0, P1, ...
#   2. Diacríticos de transliteração são removidos
#   3. O texto limpo (com P0, P1...) é traduzido — o LibreTranslate preserva Pn
#   4. Após tradução, P0, P1... são restaurados com o árabe original
read -r -d '' TRANSLATE_PY << 'PYEOF'
import sys, re, json, urllib.request, urllib.error, unicodedata

LT_URL = sys.argv[1]
HAS_DIACRITIC = re.compile(r'[āīūṯḏṣḍṭẓġḥḫšžčǧḳʾʿʼ\u2018\u2019\u02be\u02bf]')
GRAM_ONLY = re.compile(r'^(I{1,3}V?|VI{0,3}|u|i|pl|II|III|IV|V|X)$', re.IGNORECASE)
PH_PAT = re.compile(r'^P\d+$')

def translate_raw(s):
    if not s.strip():
        return s
    payload = json.dumps({"q": s, "source": "en", "target": "pt", "format": "text"}).encode()
    req = urllib.request.Request(LT_URL, data=payload,
                                  headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            return json.loads(r.read()).get('translatedText', s)
    except Exception:
        return s

def process_and_translate(content):
    s = content
    # 1. expande abreviações Hans Wehr
    s = re.sub(r'\bs\.o\.', 'someone', s)
    s = re.sub(r'\bs\.th\.', 'something', s)

    # 2. extrai grupos parentéticos com árabe → placeholder P0, P1, ...
    placeholders = {}
    counter = [0]

    def extract_group(m):
        key = f'P{counter[0]}'
        placeholders[key] = m.group(0)
        counter[0] += 1
        return f' {key} '

    s = re.sub(r'\([^)]*[\u0600-\u06FF\uFB50-\uFDFF][^)]*\)', extract_group, s)

    # 3. extrai árabe solto (fora de parênteses) → placeholder
    def extract_arabic(m):
        key = f'P{counter[0]}'
        placeholders[key] = m.group(0)
        counter[0] += 1
        return f' {key} '

    s = re.sub(r'[\u0600-\u06FF\uFB50-\uFDFF\uFE70-\uFEFF\u0640،│]+', extract_arabic, s)

    # 4. remove parênteses órfãos restantes
    s = re.sub(r'[\(\)]', ' ', s)

    # 5. identifica o headword (primeiro token) e onde começa o corpo
    #    O primeiro token é SEMPRE a transliteração da entrada, mesmo sem diacríticos
    #    (ex: "amn safety" → headword="amn", corpo="safety...")
    #    Exceção: marcadores gramaticais de um char (i, u, I, V, X…)
    tokens = s.split()
    headword = ''
    search_from = 0
    if tokens:
        first = tokens[0]
        f_nfc = unicodedata.normalize('NFC', first)
        f_core = re.sub(r'[^a-zA-Z]', '', f_nfc)
        if not PH_PAT.match(first) and not GRAM_ONLY.match(f_core):
            headword = first
            search_from = 1

    # encontra início do corpo (pula marcadores gramaticais após o headword)
    start = search_from
    for i, p in enumerate(tokens[search_from:], search_from):
        if PH_PAT.match(p):
            start = i
            break
        p_nfc = unicodedata.normalize('NFC', p)
        core = re.sub(r'[^a-zA-Z]', '', p_nfc)
        if len(core) >= 2 and not HAS_DIACRITIC.search(p_nfc) and not GRAM_ONLY.match(core):
            start = i
            break

    body_tokens = tokens[start:]

    # 6. remove transliterações (diacríticos) apenas do corpo, não do headword
    cleaned = []
    for tok in body_tokens:
        if PH_PAT.match(tok):
            cleaned.append(tok)
            continue
        tok_nfc = unicodedata.normalize('NFC', tok)
        if HAS_DIACRITIC.search(tok_nfc):
            continue
        cleaned.append(tok)
    body = ' '.join(cleaned)
    body = re.sub(r'^[\s,;.\-|\'\")\]]+', '', body).strip()
    body = re.sub(r'\s{2,}', ' ', body)

    if not body:
        return headword if headword else ''

    # 7. traduz o corpo (placeholders P0, P1... sobrevivem intactos)
    translated = translate_raw(body)

    # 8. restaura placeholders com o árabe original
    for key, original in placeholders.items():
        translated = translated.replace(key, original)

    result = re.sub(r'\s{2,}', ' ', translated).strip()
    return (headword + ' ' + result).strip() if headword else result

content = sys.stdin.read().rstrip('\n')
print(process_and_translate(content))
PYEOF

# ── tradução ──────────────────────────────────────────────────────────────────
translate_entry() {
    local content="$1"
    echo "$content" | python3 -c "$TRANSLATE_PY" "$LT_URL"
}

# ── trap Ctrl+C ───────────────────────────────────────────────────────────────
CURRENT_ID="$LAST_ID"
trap '
    echo ""
    echo "⚠  Interrompido no id $CURRENT_ID. Checkpoint salvo."
    echo "$CURRENT_ID" > "$CHECKPOINT"
    DONE_NOW=$(sqlite3 "$DB" "SELECT COUNT(*) FROM entries WHERE content_pt IS NOT NULL AND content_pt != \"\";")
    printf "   Traduzidas: %d / %d\n" "$DONE_NOW" "$TOTAL"
    echo "   Continuar: ./traduzir_db.sh '"$BATCH"'"
    exit 0
' INT TERM

# ── loop principal ────────────────────────────────────────────────────────────
COUNT=0
while IFS='|' read -r row_id content; do
    CURRENT_ID="$row_id"
    content_pt=$(translate_entry "$content")
    content_pt_escaped="${content_pt//\'/\'\'}"
    sqlite3 "$DB" "UPDATE entries SET content_pt = '$content_pt_escaped' WHERE id = $row_id;"
    COUNT=$(( COUNT + 1 ))
    printf "[%d] id=%d\n  EN: %s\n  PT: %s\n" \
        "$COUNT" "$row_id" "${content:0:80}" "${content_pt:0:80}"
    echo "$row_id" > "$CHECKPOINT"
done < <(sqlite3 "$DB" \
    "SELECT id, content FROM entries
     WHERE (content_pt IS NULL OR content_pt = '') AND id > $LAST_ID
     ORDER BY id $LIMIT_CLAUSE;")

# ── resumo ────────────────────────────────────────────────────────────────────
echo ""
DONE_NOW=$(sqlite3 "$DB" "SELECT COUNT(*) FROM entries WHERE content_pt IS NOT NULL AND content_pt != '';")
echo "════════════════════════════════════════════════════════"
printf "  ✓ Traduzidas neste lote : %d\n" "$COUNT"
printf "  ✓ Total traduzidas      : %d / %d\n" "$DONE_NOW" "$TOTAL"
if [[ "$DONE_NOW" -ge "$TOTAL" ]]; then
    echo "  ✓ Tradução 100% concluída!"
    echo "$CURRENT_ID" > "$CHECKPOINT"
else
    printf "  → Faltam : %d\n" "$(( TOTAL - DONE_NOW ))"
    echo "  → Continuar: ./traduzir_db.sh $BATCH"
fi
echo "════════════════════════════════════════════════════════"
echo ""
