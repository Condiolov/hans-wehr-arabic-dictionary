#!/usr/bin/env bash
#------------------------------------------------------------------------------
# Script  : arabic-dict.sh  — Hans Wehr Dictionary CLI
# Requires: sqlite3
#
# Usage:
#   ./arabic-dict.sh -search <term>    search all fields  (@ = wildcard)
#   ./arabic-dict.sh -id     <id>      show entry by id
#   ./arabic-dict.sh -edit   <id>      edit entry by id
#   ./arabic-dict.sh -stats            database statistics
#   ./arabic-dict.sh -help             show this help
#
# Search examples:
#   ./arabic-dict.sh -search book
#   ./arabic-dict.sh -search kit@b         (@ = wildcard → kitāb, kitab …)
#   ./arabic-dict.sh -search @prayer@      (contains "prayer")
#   ./arabic-dict.sh -search كتب           (Arabic script)
#   ./arabic-dict.sh -s eter@              (short form)
#------------------------------------------------------------------------------
DB="${HW_DB:-hans_wehr.db}"   # override: HW_DB=db/arabic-english-portuguese.db ./hw.sh -s book

# ── colors ────────────────────────────────────────────────────────────────────
BOLD='\033[1m';  DIM='\033[2m'
CYAN='\033[0;36m';  YELLOW='\033[0;33m'
GREEN='\033[0;32m'; RED='\033[0;31m'
BLUE='\033[0;34m';  RESET='\033[0m'

# ── helpers ───────────────────────────────────────────────────────────────────
die()  { echo -e "${RED}error:${RESET} $*" >&2; return 1 2>/dev/null || exit 1; }
hr()   { printf "${DIM}%s${RESET}\n" \
         "──────────────────────────────────────────────────────────────"; }

print_entry() {
    local id="$1" arabic="$2" number="$3" translit="$4" content="$5" content_pt="$6"
    hr
    printf "${BOLD}${CYAN}[%s]${RESET}  ${BOLD}%s${RESET}" "$id" "$arabic"
    [[ -n "$number"   ]] && printf "  ${DIM}#%s${RESET}" "$number"
    echo ""
    [[ -n "$translit"   ]] && printf "  ${YELLOW}translit :${RESET} %s\n" "$translit"
    [[ -n "$content"    ]] && printf "  ${GREEN}EN       :${RESET} %s\n" "$content"
    [[ -n "$content_pt" ]] && printf "  ${CYAN}PT       :${RESET} %s\n" "$content_pt"
}

fetch_row() {
    sqlite3 -separator $'\x1F' "$DB" \
        "SELECT id, arabic, number, translit, content, content_pt
         FROM entries WHERE id = $1;"
}

parse_row() {
    IFS=$'\x1F' read -r row_id row_arabic row_number \
                        row_translit row_content row_content_pt <<< "$1"
}

# ── guard ─────────────────────────────────────────────────────────────────────
[[ ! -f "$DB" ]] && die "database '$DB' not found. Set HW_DB env var to override."

# ── help ──────────────────────────────────────────────────────────────────────
usage() {
    echo ""
    echo -e "  ${BOLD}hw.sh${RESET} — Hans Wehr Dictionary CLI"
    echo ""
    echo -e "  ${YELLOW}-search${RESET}  <term>   search arabic / translit / EN / PT"
    echo -e "                   ${DIM}@ = wildcard  (kit@b → kitāb, kitab…)${RESET}"
    echo -e "  ${YELLOW}-id${RESET}      <id>     show entry by numeric id"
    echo -e "  ${YELLOW}-edit${RESET}    <id>     open interactive field editor"
    echo -e "  ${YELLOW}-stats${RESET}            database statistics"
    echo -e "  ${YELLOW}-help${RESET}             show this help"
    echo ""
    echo -e "  ${DIM}Short forms: -s -e  |  Override DB: HW_DB=other.db ./hw.sh -s book${RESET}"
    echo ""
    return 0 2>/dev/null || exit 0
}

# ── stats ─────────────────────────────────────────────────────────────────────
cmd_stats() {
    local total translated pending
    total=$(     sqlite3 "$DB" "SELECT COUNT(*) FROM entries;")
    translated=$(sqlite3 "$DB" "SELECT COUNT(*) FROM entries WHERE content_pt IS NOT NULL AND content_pt != '';")
    pending=$(   sqlite3 "$DB" "SELECT COUNT(*) FROM entries WHERE content_pt IS NULL OR content_pt = '';")

    echo ""
    hr
    printf "  ${BOLD}Database :${RESET} %s\n" "$DB"
    printf "  ${GREEN}Total    :${RESET} %d\n" "$total"
    printf "  ${CYAN}Translated (PT) :${RESET} %d  ${DIM}(%.1f%%)${RESET}\n" \
        "$translated" "$(echo "scale=1; $translated * 100 / $total" | bc)"
    printf "  ${YELLOW}Pending  :${RESET} %d\n" "$pending"
    hr
    echo ""
}

# ── show by id ────────────────────────────────────────────────────────────────
cmd_id() {
    [[ -z "$1" || ! "$1" =~ ^[0-9]+$ ]] && die "provide a valid numeric id."
    local row
    row=$(fetch_row "$1")
    [[ -z "$row" ]] && die "entry id=$1 not found."
    parse_row "$row"
    print_entry "$row_id" "$row_arabic" "$row_number" \
                "$row_translit" "$row_content" "$row_content_pt"
    hr; echo ""
}

# ── search ────────────────────────────────────────────────────────────────────
cmd_search() {
    [[ -z "$1" ]] && die "provide a search term."
    local raw="$1" pattern

    if [[ "$raw" == *@* ]]; then
        pattern="${raw//@/%}"
    else
        pattern="%${raw}%"
    fi

    local results
    results=$(sqlite3 -separator $'\x1F' "$DB" \
        "SELECT id, arabic, number, translit, content, content_pt
         FROM entries
         WHERE arabic     LIKE '$pattern'
            OR translit   LIKE '$pattern'
            OR content    LIKE '$pattern'
            OR content_pt LIKE '$pattern'
         ORDER BY id LIMIT 50;")

    if [[ -z "$results" ]]; then
        echo -e "\n  ${DIM}No results for:${RESET} $raw\n"; return 0 2>/dev/null || exit 0
    fi

    local count=0
    while IFS=$'\x1F' read -r id arabic number translit content content_pt; do
        print_entry "$id" "$arabic" "$number" "$translit" "$content" "$content_pt"
        (( count++ ))
    done <<< "$results"
    hr
    printf "\n  ${DIM}%d result(s) for:${RESET} ${BOLD}%s${RESET}\n\n" "$count" "$raw"
}

# ── edit ──────────────────────────────────────────────────────────────────────
cmd_edit() {
    [[ -z "$1" || ! "$1" =~ ^[0-9]+$ ]] && die "provide a valid numeric id."

    local row
    row=$(fetch_row "$1")
    [[ -z "$row" ]] && die "entry id=$1 not found."
    parse_row "$row"

    echo ""
    echo -e "  ${BOLD}Editing entry ${CYAN}id=${row_id}${RESET}"
    echo -e "  ${DIM}Press Enter to keep current value. Ctrl+C to abort.${RESET}"
    echo ""
    print_entry "$row_id" "$row_arabic" "$row_number" \
                "$row_translit" "$row_content" "$row_content_pt"
    hr; echo ""

    prompt() {
        local label="$1" cur="$2" val
        printf "  ${YELLOW}%-10s${RESET} ${DIM}%s${RESET}\n" "$label" "$cur"
        read -rp "  new value : " val
        echo "${val:-$cur}"
    }

    local new_arabic new_translit new_content new_content_pt
    new_arabic=$(    prompt "arabic"   "$row_arabic")
    new_translit=$(  prompt "translit" "$row_translit")
    new_content=$(   prompt "EN"       "$row_content")
    new_content_pt=$(prompt "PT"       "$row_content_pt")

    echo ""
    echo -e "  ${BOLD}Preview:${RESET}"
    print_entry "$row_id" "$new_arabic" "$row_number" \
                "$new_translit" "$new_content" "$new_content_pt"
    hr; echo ""

    read -rp "  Save changes? [y/N]: " confirm
    if [[ "$confirm" =~ ^[yY]$ ]]; then
        # escape single quotes for SQL
        local ea et ec ep
        ea="${new_arabic//\'/\'\'}"
        et="${new_translit//\'/\'\'}"
        ec="${new_content//\'/\'\'}"
        ep="${new_content_pt//\'/\'\'}"

        sqlite3 "$DB" \
            "UPDATE entries SET
                arabic     = '$ea',
                translit   = '$et',
                content    = '$ec',
                content_pt = '$ep'
             WHERE id = $row_id;"

        echo -e "\n  ${GREEN}✓ Entry id=${row_id} saved.${RESET}\n"
    else
        echo -e "\n  ${DIM}Cancelled — no changes written.${RESET}\n"
    fi
}

# ── dispatch ──────────────────────────────────────────────────────────────────
case "${1:-}" in
    -search|-s) cmd_search "${2:-}" ;;
    -id)        cmd_id     "${2:-}" ;;
    -edit|-e)   cmd_edit   "${2:-}" ;;
    -stats)     cmd_stats           ;;
    -help|-h|"") usage              ;;
    *) die "unknown option '${1}'. Use -help." ;;
esac
