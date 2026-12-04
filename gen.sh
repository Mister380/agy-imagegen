#!/usr/bin/env bash
# agy-imagegen: generate ONE image through Antigravity CLI (agy) on a Google AI plan.
# Exit codes: 0 ok | 2 agy ran but no image | 3 blocked (429 now, or still inside a known block) | 4 budget used | 5 bad input
set -uo pipefail

HOME_DIR="${AGY_IMAGEGEN_HOME:-$HOME/.config/agy-imagegen}"
AGY_BIN="${AGY_BIN:-$HOME/.local/bin/agy}"
BRAIN="${AGY_BRAIN:-$HOME/.gemini/antigravity-cli/brain}"
mkdir -p "$HOME_DIR" && chmod 700 "$HOME_DIR"

# --- config (plain KEY=VALUE file, never executed) ---
BUDGET=6; WINDOW_H=5; OUT_DEFAULT="$HOME/Downloads"; TIMEOUT_S=400
CFG="$HOME_DIR/config"
if [ -f "$CFG" ]; then
  while IFS='=' read -r k v; do
    case "$k" in
      BUDGET|WINDOW_H|TIMEOUT_S) [[ "$v" =~ ^[0-9]+$ ]] && printf -v "$k" '%s' "$v" ;;
      OUT_DEFAULT) OUT_DEFAULT="${v/#\~/$HOME}" ;;
    esac
  done < "$CFG"
fi
LEDGER="$HOME_DIR/ledger.jsonl"; BLOCK="$HOME_DIR/blocked_until"

PROMPT_FILE=""; TEXT=""; OUT=""; DRY=0; STATUS=0; REFS=()
while [ $# -gt 0 ]; do
  case "$1" in
    --prompt-file) PROMPT_FILE="${2:-}"; shift 2;;
    --ref) REFS+=("${2:-}"); shift 2;;
    --out) OUT="${2:-}"; shift 2;;
    --dry-run) DRY=1; shift;;
    --status) STATUS=1; shift;;
    -h|--help) sed -n 2,3p "$0"; echo "usage: gen.sh [--prompt-file F | \"text\"] [--ref IMG]... [--out DIR] [--dry-run] [--status]"; exit 0;;
    *) TEXT="$1"; shift;;
  esac
done
OUT="${OUT:-$OUT_DEFAULT}"

py() { python3 -I -c "$@"; }

recent_count() {
  [ -f "$LEDGER" ] || { echo 0; return; }
  LEDGER="$LEDGER" WINDOW_H="$WINDOW_H" py '
import json,os,time,datetime
n=0; cut=time.time()-int(os.environ["WINDOW_H"])*3600
for l in open(os.environ["LEDGER"]):
    try: r=json.loads(l)
    except Exception: continue
    if not r.get("called"): continue
    t=datetime.datetime.strptime(r["ts"],"%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=datetime.timezone.utc).timestamp()
    if t>=cut: n+=1
print(n)'
}
blocked_epoch() { [ -f "$BLOCK" ] && head -1 "$BLOCK" || echo 0; }
iso_now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
ledger() { # ledger called ok note file
  LEDGER="$LEDGER" TS="$(iso_now)" CALLED="$1" OK="$2" NOTE="$3" FILE="$4" PROMPT="${PROMPT_FILE:-inline}" py '
import json,os
r={"ts":os.environ["TS"],"route":"agy","prompt":os.environ["PROMPT"],"called":os.environ["CALLED"]=="1","ok":os.environ["OK"]=="1","file":os.environ["FILE"] or None,"note":os.environ["NOTE"]}
open(os.environ["LEDGER"],"a").write(json.dumps(r)+"\n")'
}

NOW=$(date +%s); BL=$(blocked_epoch); RC=$(recent_count)

if [ "$STATUS" = 1 ]; then
  echo "calls in last ${WINDOW_H}h: $RC of budget $BUDGET"
  if [ "$BL" -gt "$NOW" ]; then echo "blocked until: $(sed -n 2p "$BLOCK") (epoch $BL)"; else echo "blocked: no"; fi
  echo "out dir: $OUT | ledger: $LEDGER | agy: $AGY_BIN"; exit 0
fi

# --- input checks ---
if [ -z "$PROMPT_FILE" ] && [ -z "$TEXT" ]; then echo "error: give --prompt-file FILE or prompt text" >&2; exit 5; fi
if [ -n "$PROMPT_FILE" ] && [ ! -f "$PROMPT_FILE" ]; then echo "error: prompt file not found: $PROMPT_FILE" >&2; exit 5; fi
for r in "${REFS[@]+"${REFS[@]}"}"; do
  [ -f "$r" ] || { echo "error: reference image not found: $r" >&2; exit 5; }
done
[ -x "$AGY_BIN" ] || { echo "error: agy not found at $AGY_BIN (install: curl -fsSL https://antigravity.google/cli/install.sh | bash, then sign in once with 'agy' in a terminal)" >&2; exit 5; }

# --- stop rules, checked BEFORE calling agy ---
if [ "$BL" -gt "$NOW" ]; then
  echo "blocked: image quota exhausted earlier; resets at $(sed -n 2p "$BLOCK"). Not calling agy." >&2; exit 3
fi
if [ "$RC" -ge "$BUDGET" ]; then
  echo "budget used: $RC calls in the last ${WINDOW_H}h (limit $BUDGET). Not calling agy. Raise BUDGET in $CFG only if you accept the quota risk." >&2; exit 4
fi

# --- build the instruction; strip provenance fields from a JSON prompt ---
SEND=""
if [ -n "$PROMPT_FILE" ]; then
  SEND=$(mktemp "${TMPDIR:-/tmp}/agyprompt.XXXXXX") && mv "$SEND" "$SEND.json" && SEND="$SEND.json"
  PF="$PROMPT_FILE" SD="$SEND" py '
import json,os
t=open(os.environ["PF"],encoding="utf-8").read()
try:
    d=json.loads(t)
    for k in ("reverse_engineered_from","reference_images"): d.pop(k,None)
    t=json.dumps(d,indent=2,ensure_ascii=False)
except Exception: pass
open(os.environ["SD"],"w",encoding="utf-8").write(t)'
  SRC="the brief in the file $SEND"
else
  SRC="this brief: $TEXT"
fi
INSTR="Use the image-generator subagent to generate EXACTLY ONE image from $SRC. Do not iterate and do not make variants."
for r in "${REFS[@]+"${REFS[@]}"}"; do INSTR="$INSTR Attach the image $r to the image generation call as a reference for the subject's exact design."; done
INSTR="$INSTR Report the saved file path."

if [ "$DRY" = 1 ]; then
  echo "[dry-run] would run: $AGY_BIN -p \"$INSTR\" --print-timeout ${TIMEOUT_S}s"
  echo "[dry-run] status: $RC of $BUDGET calls in ${WINDOW_H}h; out: $OUT"; rm -f "$SEND"; exit 0
fi

# --- call agy once ---
MARK=$(mktemp); LOG=$(mktemp)
timeout "$((TIMEOUT_S+30))" "$AGY_BIN" -p "$INSTR" --print-timeout "${TIMEOUT_S}s" >"$LOG" 2>&1
RCODE=$?
[ -n "$SEND" ] && rm -f "$SEND"

if grep -q -E 'RESOURCE_EXHAUSTED|QUOTA_EXHAUSTED|429' "$LOG"; then
  LOGF="$LOG" NOW="$NOW" BLOCK="$BLOCK" py '
import os,re,datetime,time
t=open(os.environ["LOGF"],errors="replace").read(); now=int(os.environ["NOW"]); ep=None
m=re.search(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ",t)
if m: ep=int(datetime.datetime.strptime(m.group(0),"%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=datetime.timezone.utc).timestamp())
if ep is None or ep<=now:
    m=re.search(r"reset after (?:(\d+)h)?(?:(\d+)m)?(?:(\d+)s)?",t)
    if m and any(m.groups()): ep=now+int(m.group(1) or 0)*3600+int(m.group(2) or 0)*60+int(m.group(3) or 0)
if ep is None or ep<=now: ep=now+5*3600
open(os.environ["BLOCK"],"w").write(str(ep)+"\n"+datetime.datetime.fromtimestamp(ep,datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")+"\n")'
  ledger 1 0 "429 quota exhausted; blocked until $(sed -n 2p "$BLOCK")" ""
  echo "429: image quota exhausted. Blocked until $(sed -n 2p "$BLOCK"). No retry." >&2; rm -f "$MARK" "$LOG"; exit 3
fi

NEW=$(find "$BRAIN" -type f \( -name '*.jpg' -o -name '*.jpeg' -o -name '*.png' -o -name '*.webp' \) -newer "$MARK" -not -path '*/.system_generated/*' 2>/dev/null | sort)
if [ -z "$NEW" ]; then
  ledger 1 0 "agy exit $RCODE, no image found" ""
  echo "no image produced (agy exit $RCODE). Log tail:" >&2; tail -c 600 "$LOG" >&2; rm -f "$MARK" "$LOG"; exit 2
fi

mkdir -p "$OUT"
BASE=$( [ -n "$PROMPT_FILE" ] && basename "$PROMPT_FILE" | sed 's/\.[^.]*$//' || echo "$TEXT" | tr -cs 'A-Za-z0-9' '-' | cut -c1-30 )
STAMP=$(date +%Y%m%d-%H%M%S); K=0; PRINT=""
while IFS= read -r f; do
  K=$((K+1)); EXT="${f##*.}"; DEST="$OUT/${BASE}-${STAMP}-v${K}.${EXT}"
  cp "$f" "$DEST"; PRINT="$PRINT$DEST"$'\n'
  PX=$(sips -g pixelWidth -g pixelHeight "$DEST" 2>/dev/null | awk '/pixel/{printf "%s ",$2}' | sed 's/ $//;s/ /x/')
  MF="$OUT/MANIFEST.md"
  [ -f "$MF" ] || printf '# Generated images\n\n| File | Prompt | Pixels | Time (UTC) |\n|---|---|---|---|\n' > "$MF"
  echo "| $(basename "$DEST") | ${PROMPT_FILE:-inline text} | ${PX:-?} | $(iso_now) |" >> "$MF"
done <<< "$NEW"
ledger 1 1 "ok, $K file(s); model not selectable (agy built-in image tool)" "$(printf '%s' "$PRINT" | head -1)"
printf '%s' "$PRINT"
[ "$K" -gt 1 ] && echo "note: agy produced $K files for one call" >&2
rm -f "$MARK" "$LOG"; exit 0
