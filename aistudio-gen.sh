#!/usr/bin/env bash
# aistudio-gen: ONE image from Nano Banana Pro (gemini-3-pro-image) in Google AI Studio, driven in the HEADED GStack Browser
# (the profile you signed in with once, by hand; no cookie file). Headless modes are refused by Google: the same profile windowless got
# GenerateContent 403, headed got 200. So a window is needed.
# usage: aistudio-gen.sh PROMPT_TEXT_FILE OUT_FILE.jpg [--ratio 3:4] [--ref IMG] [--model ID] [--dry-run]
#   --model ID   AI Studio model id, default gemini-3-pro-image (Nano Banana Pro); gemini-nano-banana-2.1 = Nano Banana 2.1
#   --dry-run    do everything except submit (checks account, model switch, settings); no request is sent
# exit: 0 ok | 2 no image | 3 denied/blocked (stop, no retry) | 5 bad input
# env: AISTUDIO_ACCOUNT (required) = text the AI Studio sidebar shows for YOUR account, e.g. the start of your email
#      ("jane.doe" for jane.doe@gmail.com). The script stops if the page does not show it.
#
# IMPORTANT: gstack resolves its server from the CURRENT DIRECTORY. This script always runs from $HOME, where the
# signed-in headed server lives. Running gstack from another folder silently starts a second, empty, unsigned server.
set -u   # no pipefail: grep -q closes pipes early
cd "$HOME" || exit 5
B="${GSTACK_BROWSE:-$HOME/.claude/skills/gstack/browse/dist/browse}"
PF="${1:-}"; OUTF="${2:-}"; shift 2 2>/dev/null || true
RATIO="1:1"; REF=""; MODEL="gemini-3-pro-image"; DRY=0
while [ $# -gt 0 ]; do case "$1" in --ratio) RATIO="$2"; shift 2;; --ref) REF="$2"; shift 2;; --model) MODEL="$2"; shift 2;; --dry-run) DRY=1; shift;; *) shift;; esac; done
[ -f "$PF" ] && [ -n "$OUTF" ] || { echo "usage: aistudio-gen.sh PROMPT_TEXT_FILE OUT_FILE [--ratio R] [--ref IMG]" >&2; exit 5; }
[ -z "$REF" ] || [ -f "$REF" ] || { echo "error: reference not found: $REF" >&2; exit 5; }
[ -n "${AISTUDIO_ACCOUNT:-}" ] || { echo "error: set AISTUDIO_ACCOUNT to the start of the Google account email that has the AI plan (e.g. jane.doe)" >&2; exit 5; }
unset BROWSE_STATE_FILE BROWSE_TAB
LEDGER="$(dirname "$OUTF")/LEDGER.jsonl"
log() { printf '{"ts":"%s","route":"aistudio-playground-headed","prompt":"%s","model":"%s","ratio":"%s","file":%s,"ok":%s,"note":"%s"}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(basename "$PF")" "$MODEL" "$RATIO" "$1" "$2" "$3" >> "$LEDGER"; }
case "$MODEL" in *[!A-Za-z0-9._-]*|"") echo "error: bad model id: $MODEL" >&2; exit 5;; esac
URL="https://aistudio.google.com/prompts/new_chat?model=$MODEL"

# 1. headed server (never call `status` first: it auto-starts a headless server that blocks `connect`)
if ! pgrep -f 'user-data-dir=.*\.gstack/chromium-profile' >/dev/null 2>&1; then
  "$B" stop >/dev/null 2>&1; timeout 150 "$B" connect >/dev/null 2>&1; sleep 4
  timeout 90 "$B" goto "$URL" >/dev/null 2>&1; sleep 8     # first goto after connect opens tab 2
fi
# 2. work in tab 2 (AI Studio). The account check below stops the script if it is not signed in as $AISTUDIO_ACCOUNT.
export BROWSE_TAB="${AISTUDIO_TAB:-2}"
timeout 90 "$B" goto "$URL" >/dev/null 2>&1; sleep 6
OKACC=0; for i in 1 2 3 4 5 6; do "$B" text 2>&1 | grep -q -F "$AISTUDIO_ACCOUNT" && { OKACC=1; break; }; sleep 5; done  # the sidebar truncates the email
[ "$OKACC" = 1 ] || { echo "not signed in as $AISTUDIO_ACCOUNT: stop" >&2; log null false "wrong or no account"; exit 3; }
"$B" network --clear >/dev/null 2>&1
# AI Studio (since ~2026-11-30) can open with the Run settings panel collapsed: no model card, no aspect ratio. Open it.
if ! "$B" snapshot -i 2>&1 | grep -a -q -F '[combobox] "Aspect ratio"'; then
  TG=$("$B" snapshot -i 2>&1 | grep -a -F '[button] "Toggle run settings panel"' | head -1 | grep -o '@e[0-9]*' | head -1)
  [ -n "$TG" ] && { "$B" click "$TG" >/dev/null 2>&1; sleep 3; }
fi
# model check: the model CARD button in Run settings must contain the exact requested id, else stop BEFORE any request.
# (Do not grep the page text: gstack's own banner line quotes the URL, which contains the requested id even when AI Studio
#  silently fell back to its default model.)
card() { "$B" snapshot -i 2>&1 | grep -a -F '[button] "'; }
SHOWN=""; for i in 1 2 3 4; do card | grep -a -q -F " $MODEL " && { SHOWN=1; break; }; sleep 3; done
[ -n "$SHOWN" ] || { echo "model not offered or not selected: $MODEL (the model card shows: $(card | grep -a -o -E '\[button\] "[^"]*gemini[a-z0-9.-]*' | head -1 | cut -c10-80))" >&2; log null false "model not selected: $MODEL"; exit 5; }

# 3a. reference image (before settings: an open aspect-ratio popup blocks the attach click)
if [ -n "$REF" ]; then
  timeout 70 "$B" click "[aria-label='Insert images or files']" >/dev/null 2>&1; sleep 1
  timeout 90 "$B" upload "input[type=file]" "$REF" >/dev/null 2>&1; sleep 4
  timeout 30 "$B" press Escape >/dev/null 2>&1; sleep 1   # close the leftover insert menu
  "$B" text 2>&1 | grep -q "$(basename "$REF")" || { echo "reference did not attach: stop" >&2; log null false "reference did not attach"; exit 2; }
fi
# 3. settings: grounding off, aspect ratio
S=$("$B" snapshot -i 2>&1)
G=$(echo "$S" | grep -E '\[switch\] "Grounding with Google Search"' | head -1)
if echo "$G" | grep -q checked; then timeout 70 "$B" click "$(echo "$G" | grep -o '@e[0-9]*' | head -1)" >/dev/null 2>&1; sleep 2; fi
S=$("$B" snapshot -i 2>&1); AR=$(echo "$S" | grep -E '\[combobox\] "Aspect ratio"' | head -1 | grep -o '@e[0-9]*' | head -1)
if [ -n "$AR" ] && ! echo "$S" | grep -E '\[combobox\] "Aspect ratio"' | grep -q ": $RATIO"; then
  timeout 70 "$B" click "$AR" >/dev/null 2>&1; sleep 1
  O=$("$B" snapshot -i 2>&1 | grep -E "\[option\] \"$RATIO\"" | head -1 | grep -o '@e[0-9]*' | head -1)
  [ -n "$O" ] && timeout 70 "$B" click "$O" >/dev/null 2>&1; sleep 1
fi
# 5. prompt
TB=$("$B" snapshot -i 2>&1 | grep -E '\[textbox\] "Enter a prompt"' | head -1 | grep -o '@e[0-9]*' | head -1)
timeout 60 "$B" fill "${TB:-textarea[aria-label='Enter a prompt']}" "$(cat "$PF")" >/dev/null 2>&1; sleep 1
# 6. run once (Cmd+Enter; a Run button click hangs)
if [ "$DRY" = 1 ]; then echo "dry-run ok: account, model $MODEL, ratio $RATIO, settings and prompt ready; nothing submitted"; exit 0; fi
timeout 40 "$B" press Meta+Enter >/dev/null 2>&1
RES=""
for i in $(seq 1 30); do
  sleep 6
  TXT=$("$B" text 2>&1)
  if echo "$TXT" | grep -q -i -E 'permission denied|Failed to generate'; then RES=denied; break; fi
  if "$B" snapshot 2>&1 | grep -q -E '\[img\] "Generated Image'; then RES=ok; break; fi   # full snapshot: -i does not list the image
done
if [ "$RES" = denied ]; then
  ST=$("$B" network 2>&1 | grep GenerateContent | tail -1 | grep -o ' [0-9][0-9][0-9] ' | head -1)
  echo "denied by Google (HTTP$ST). Stop; no retry." >&2; log null false "denied HTTP$ST"; exit 3
fi
[ "$RES" = ok ] || { echo "no image after 180 s" >&2; log null false "timeout"; exit 2; }
IMG=$("$B" snapshot 2>&1 | grep -E '\[img\] "Generated Image' | tail -1 | grep -o '@e[0-9]*' | head -1)
mkdir -p "$(dirname "$OUTF")"; timeout 90 "$B" download "$IMG" "$OUTF" >/dev/null 2>&1
if [ -s "$OUTF" ] && file "$OUTF" | grep -q -i image; then
  PX=$(sips -g pixelWidth -g pixelHeight "$OUTF" | awk '/pixel/{printf "%s ",$2}' | sed 's/ $//;s/ /x/')
  log "\"$OUTF\"" true "ok $PX"; echo "$OUTF ($PX)"; exit 0
fi
log null false "download failed"; echo "image shown but download failed" >&2; exit 2
