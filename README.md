# agy-imagegen

Generate images from a **Google AI Pro plan** with no API key and no extra cost, from the terminal. It is packaged as an agent skill (Claude Code format; any agent that can run shell scripts can use it).

> **Agent reading this:** follow "Install for an agent" step by step. Steps marked **HUMAN** need the user at the keyboard. Do not try to do them yourself. Then use `SKILL.md` as the operating manual.

## Two lanes

| Lane | Script | Model | Needs a window? | Limit |
|---|---|---|---|---|
| A. Antigravity CLI (`agy`) | `gen.sh` | Nano Banana 2 (`gemini-3.1-flash-image`), not selectable | No, fully headless | Hidden cap: a 429 after about 12 images per 5-hour window |
| B. Google AI Studio | `aistudio-gen.sh` | Nano Banana Pro (`gemini-3-pro-image`) by default; `--model` switches | **Yes**: a visible browser window | Not measured; AI Studio says use without an API key is free |

Use lane B for Nano Banana Pro or an exact aspect ratio. Use lane A when no window is acceptable.

## Requirements

- macOS (the scripts use `sips`, BSD `date` and `mktemp`). Linux needs small edits.
- `bash`, `python3`, `timeout` (`brew install coreutils` if missing).
- A Google account with an AI Pro (or higher) plan.
- Lane A: the Antigravity CLI.
- Lane B: [gstack](https://github.com/garrytan/gstack) (its `browse` tool drives a real Chromium window).

## Install for an agent

1. Clone into the skills folder, so the paths in `SKILL.md` work:
   ```bash
   git clone <this-repo-url> ~/.claude/skills/agy-imagegen
   chmod +x ~/.claude/skills/agy-imagegen/*.sh
   ```
   Another agent: clone anywhere and replace `~/.claude/skills/agy-imagegen` in `SKILL.md` with the clone path. Add `SKILL.md` to the agent's instructions or skill list.
2. Check that lane A's logic works without spending quota:
   ```bash
   ~/.claude/skills/agy-imagegen/test.sh    # expect "6 passed, 0 failed"
   ```
3. Lane A setup:
   ```bash
   curl -fsSL https://antigravity.google/cli/install.sh | bash   # installs agy to ~/.local/bin/agy
   ```
   **HUMAN:** run `agy` once in a real terminal and sign in with the Google account that has the AI plan.
   Then check it: `~/.claude/skills/agy-imagegen/gen.sh --status` and `gen.sh --dry-run "a red bicycle"`. Neither command calls agy.
4. Lane B setup (optional):
   - Install gstack per its README, at `~/.claude/skills/gstack`. Another location: set `GSTACK_BROWSE=/path/to/gstack/browse/dist/browse`.
   - **HUMAN:** from `$HOME`, start the headed browser (`$GSTACK_BROWSE connect`), open https://aistudio.google.com and sign in once with the AI-plan account.
   - Set the account guard, e.g. in the shell profile: `export AISTUDIO_ACCOUNT=jane.doe` (the start of the email; the AI Studio sidebar truncates it). The script refuses to run without it, and stops if the page shows another account.
   - Test without spending a request:
     ```bash
     echo "a red bicycle on a white background" > /tmp/p.txt
     ~/.claude/skills/agy-imagegen/aistudio-gen.sh /tmp/p.txt /tmp/out.jpg --ratio 1:1 --dry-run
     ```

## Use

```bash
# Lane A (headless)
gen.sh "a watercolor fox" --out ~/Downloads
gen.sh --prompt-file brief.json --ref reference.png

# Lane B (visible window, Nano Banana Pro)
aistudio-gen.sh prompt.txt ~/Downloads/fox.jpg --ratio 3:4 [--ref reference.png] [--model gemini-nano-banana-2.1]
```

Both print the saved path. Full options, config file and exit codes: `SKILL.md`.

| Exit | Meaning |
|---|---|
| 0 | Image saved |
| 2 | Ran, but no image |
| 3 | Quota hit (429) or access denied: **stop, do not retry** |
| 4 | Local budget used (lane A; `BUDGET` in `~/.config/agy-imagegen/config`) |
| 5 | Bad input or setup missing |

## Rules for agents

- One image per call. No retry loops. Stop at the first refusal (429, permission denied) and tell the user.
- Never read, copy or export agy credentials or the browser profile's cookies. No stealth, no headless workaround: Google refuses headless sessions for lane B, on purpose.
- In AI Studio, never click "Claim free API credits", billing, API keys or upgrade. A billing or paid-key message means stop.
- Look at the image before telling the user it matches the brief.

## Files

| File | What it is |
|---|---|
| `SKILL.md` | Operating manual for the agent (skill frontmatter + rules) |
| `gen.sh` | Lane A: one image through agy; ledger, budget, 429 block |
| `aistudio-gen.sh` | Lane B: one image through AI Studio in a headed gstack browser |
| `test.sh` | Lane A tests with a fake agy (no quota used) |

State lives in `~/.config/agy-imagegen/` (lane A ledger and block file) and `LEDGER.jsonl` next to the output (lane B). None of it belongs in this repo.

## Caveats

- Lane B drives the AI Studio web page. When Google changes the page, the selectors can break; `--dry-run` shows where.
- The lane A cap is not shown in `agy /usage`. Tracked upstream: google-antigravity/antigravity-cli#1680.
- Image size and ratio in lane A are picked by agy.
- Using a consumer plan this way is subject to Google's terms. Keep usage personal and in line with them.
