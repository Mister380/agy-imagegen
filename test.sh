#!/usr/bin/env bash
# Tests for gen.sh using a fake agy: no quota used. Prints PASS/FAIL per case.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; GEN="$HERE/gen.sh"
W=$(mktemp -d); export AGY_IMAGEGEN_HOME="$W/home" AGY_BRAIN="$W/brain" FAKE_COUNT="$W/count" FAKE_SEEN="$W/seen"
mkdir -p "$AGY_BRAIN"; echo 0 > "$FAKE_COUNT"
cat > "$W/fake-agy" <<'EOF'
#!/usr/bin/env bash
n=$(cat "$FAKE_COUNT"); echo $((n+1)) > "$FAKE_COUNT"
instr="$2"; p=$(printf '%s' "$instr" | grep -o -E '/[^ ]*agyprompt[^ ]*\.json' | head -1); [ -n "$p" ] && cp "$p" "$FAKE_SEEN"
printf '%s' "$instr" > "$FAKE_SEEN.instr"
if [ "${FAKE_MODE:-ok}" = "429" ]; then
  echo "The subagent failed: 429 RESOURCE_EXHAUSTED (QUOTA_EXHAUSTED on gemini-3.1-flash-image). Your quota will reset after 3h55m35s. (reset timestamp: $(date -u -v+3H -v+55M +%Y-%m-%dT%H:%M:%SZ))"; exit 0
fi
if [ "${FAKE_MODE:-ok}" = "none" ]; then echo "done, but nothing saved"; exit 0; fi
d="$AGY_BRAIN/conv$n"; mkdir -p "$d"; printf 'fakeimage%s' "$n" > "$d/img_$n.jpg"; echo "saved $d/img_$n.jpg"
EOF
chmod +x "$W/fake-agy"; export AGY_BIN="$W/fake-agy"
printf 'ref' > "$W/ref.png"
cat > "$W/p.json" <<'EOF'
{"prompt_id":"t","intent":"x","reverse_engineered_from":[{"file":"secret-inspiration.jpg"}],"reference_images":[{"path":"/tmp/leak.png"}]}
EOF
OUT="$W/out"; pass=0; fail=0
ok() { if [ "$2" = "1" ]; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1"; fail=$((fail+1)); fi; }
calls() { cat "$FAKE_COUNT"; }

# 1 success path: file copied, ledger row, manifest row, provenance stripped, ref attached in instruction
FAKE_MODE=ok "$GEN" --prompt-file "$W/p.json" --ref "$W/ref.png" --out "$OUT" >"$W/o1" 2>"$W/e1"; c=$?
r=1; [ $c -eq 0 ] || r=0; ls "$OUT"/*.jpg >/dev/null 2>&1 || r=0
grep -q '"ok": true' "$AGY_IMAGEGEN_HOME/ledger.jsonl" || r=0; grep -q 'p.json' "$OUT/MANIFEST.md" || r=0
grep -q 'secret-inspiration' "$FAKE_SEEN" && r=0; grep -q 'leak.png' "$FAKE_SEEN" && r=0
grep -q "ref.png" "$FAKE_SEEN.instr" || r=0
grep -q "XXXXXX" "$FAKE_SEEN.instr" && r=0   # temp name must be really random (macOS mktemp needs trailing X)
ok "1 success: file copied, ledger+manifest written, provenance stripped, reference attached" $r

# 2 429: exit 3, block file written, next call refused WITHOUT calling agy
before=$(calls); FAKE_MODE=429 "$GEN" --prompt-file "$W/p.json" --out "$OUT" >/dev/null 2>"$W/e2"; c=$?
r=1; [ $c -eq 3 ] || r=0; [ -s "$AGY_IMAGEGEN_HOME/blocked_until" ] || r=0
mid=$(calls); FAKE_MODE=ok "$GEN" --prompt-file "$W/p.json" --out "$OUT" >/dev/null 2>"$W/e2b"; c2=$?; after=$(calls)
[ $c2 -eq 3 ] || r=0; [ "$mid" = "$after" ] || r=0; grep -q 'blocked' "$W/e2b" || r=0
ok "2 429: exit 3, reset time stored, next call refused before reset without calling agy" $r

# 3 budget: 3rd counted call refused with BUDGET=2
rm -f "$AGY_IMAGEGEN_HOME/blocked_until" "$AGY_IMAGEGEN_HOME/ledger.jsonl"; printf 'BUDGET=2\n' > "$AGY_IMAGEGEN_HOME/config"
FAKE_MODE=ok "$GEN" --prompt-file "$W/p.json" --out "$OUT" >/dev/null 2>&1; FAKE_MODE=ok "$GEN" --prompt-file "$W/p.json" --out "$OUT" >/dev/null 2>&1
b=$(calls); FAKE_MODE=ok "$GEN" --prompt-file "$W/p.json" --out "$OUT" >/dev/null 2>"$W/e3"; c=$?; a=$(calls)
r=1; [ $c -eq 4 ] || r=0; [ "$a" = "$b" ] || r=0; grep -q 'budget used' "$W/e3" || r=0
ok "3 budget: call over the limit refused (exit 4) without calling agy" $r

# 4 missing reference file: clear error, exit 5, agy not called
rm -f "$AGY_IMAGEGEN_HOME/config"; b=$(calls); FAKE_MODE=ok "$GEN" --prompt-file "$W/p.json" --ref "$W/nope.png" --out "$OUT" >/dev/null 2>"$W/e4"; c=$?; a=$(calls)
r=1; [ $c -eq 5 ] || r=0; [ "$a" = "$b" ] || r=0; grep -q 'reference image not found' "$W/e4" || r=0
ok "4 missing reference: clear error, exit 5, agy not called" $r

# 5 no image produced: exit 2, ledger records failure
rm -f "$AGY_IMAGEGEN_HOME/ledger.jsonl"; FAKE_MODE=none "$GEN" --prompt-file "$W/p.json" --out "$OUT" >/dev/null 2>&1; c=$?
r=1; [ $c -eq 2 ] || r=0; grep -q '"ok": false' "$AGY_IMAGEGEN_HOME/ledger.jsonl" || r=0
ok "5 no image: exit 2 and failure recorded" $r

# 6 dry-run and status never call agy
b=$(calls); "$GEN" --prompt-file "$W/p.json" --dry-run >/dev/null 2>&1; "$GEN" --status >/dev/null 2>&1; a=$(calls)
ok "6 --dry-run and --status do not call agy" $([ "$a" = "$b" ] && echo 1 || echo 0)

echo "---- $pass passed, $fail failed"; rm -rf "$W"; [ $fail -eq 0 ]
