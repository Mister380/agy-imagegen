---
name: agy-imagegen
description: Use when the user wants an image generated through their Google AI Pro plan with no API key and no extra cost, or asks for a Google/Gemini/Nano Banana image from the terminal. Two lanes - `gen.sh` (agy, headless, Nano Banana 2, capped) and `aistudio-gen.sh` (AI Studio in a visible GStack window, real Nano Banana Pro). One image per call, a ledger, and a stop on the first refusal.
---

# agy-imagegen

Two lanes to generate ONE image from the user's Google AI plan.

| Lane | Script | Model | Window? | Limit |
|---|---|---|---|---|
| A. Antigravity CLI | `gen.sh` | Nano Banana 2 (`gemini-3.1-flash-image`), not selectable | no, fully headless | hidden image cap: a 429 after about 12 images per 5-hour window, resets with the window |
| B. AI Studio Playground | `aistudio-gen.sh` | Nano Banana Pro (`gemini-3-pro-image`), real | YES: a visible GStack Browser window | not measured; AI Studio's UI says usage without an API key is free of charge |

Pick B when the user wants Nano Banana Pro or exact aspect ratios (3:4, 1:1, 16:9 all honored). Pick A when no window is acceptable.

## Lane A: `gen.sh` (agy)

```bash
~/.claude/skills/agy-imagegen/gen.sh [--prompt-file FILE | "text"] [--ref IMG]... [--out DIR] [--dry-run] [--status]
```

- Prints the saved path(s). `Read` the file before reporting.
- `--prompt-file` takes a JSON or text brief; `reverse_engineered_from` and `reference_images` are stripped before sending (pass references with `--ref`).
- `--ref IMG` attaches a reference image. Whether the model follows it is not guaranteed: compare with the reference.
- `--status` shows calls in the window and the block time; `--dry-run` shows the instruction. Neither calls agy.
- Config `~/.config/agy-imagegen/config` (plain KEY=VALUE, never executed): BUDGET (6 per window), WINDOW_H (5), OUT_DEFAULT (~/Downloads), TIMEOUT_S (400). State in `~/.config/agy-imagegen/` (ledger.jsonl, blocked_until), mode 700.
- Exit codes: 0 ok, 2 agy ran but no image, 3 blocked by 429, 4 budget used, 5 bad input. The first 429 stores the reset time and every later call refuses before it calls agy.
- Image size and ratio are chosen by agy (observed 1376x768 for 16:9, 896x1200 for 3:4). The cap is not shown in `agy /usage` (GitHub google-antigravity/antigravity-cli#1680).
- Setup: `curl -fsSL https://antigravity.google/cli/install.sh | bash`, then run `agy` once in a real terminal to sign in.
- Test without quota: `test.sh` (fake agy, 6 cases).

## Lane B: `aistudio-gen.sh` (AI Studio, visible window)

```bash
~/.claude/skills/agy-imagegen/aistudio-gen.sh PROMPT_TEXT_FILE OUT_FILE.jpg [--ratio 3:4] [--ref IMG] [--model ID] [--dry-run]
```

- `--model ID` switches the model (default `gemini-3-pro-image` = Nano Banana Pro; `gemini-nano-banana-2.1` = Nano Banana 2.1, list price about $0.034 per image against $0.134, UI use is free). The id goes in the page URL and the script then reads the Run settings model card: if the card does not show that exact id (AI Studio silently falls back to its default model on an unknown id) it stops with exit 5 and names the model it did get, before any request. Find ids in the model picker (search "nano banana"). Tested: Pro and 2.1 select; a bogus id is refused.
- `--dry-run` does everything except submit (account, model switch, reference, settings, prompt): use it to test a model switch without spending a request.

- Needs gstack (https://github.com/garrytan/gstack) installed at `~/.claude/skills/gstack`, or `GSTACK_BROWSE` pointing at its `browse/dist/browse` binary.
- Drives the HEADED GStack Browser, in the profile where the user signed in to the Google account with the AI Pro plan (passkey sign-in done once by the user in that window; no cookie file, no credentials handled by the script).
- Why a window: Google refuses headless sessions. Same profile, same account: windowless `GenerateContent` returned 403 "permission denied", headed returned 200. Do not try to disguise the browser.
- Sets grounding off, picks the aspect ratio, attaches the reference with the `upload` command, fills the prompt, submits with Cmd+Enter (a Run button click hangs), waits for the image, saves it with `download`. Appends to `LEDGER.jsonl` in the output folder.
- Exit codes: 0 ok, 2 no image, 3 denied or wrong account (stop, no retry), 5 bad input.
- Set `AISTUDIO_ACCOUNT` to the start of the user's Google email (e.g. `jane.doe`). The script stops if the AI Studio page does not show it (the sidebar truncates the email). It must be the account with the AI Pro plan.
- gstack finds its server from the CURRENT DIRECTORY. The script runs from `$HOME`, where the signed-in server lives; run from another folder and gstack starts a second, empty, unsigned server.
- Never click: "Claim free API credits", billing, API keys, upgrade. Any billing or paid-key message means stop.

## Rules (both lanes)

- One image per call, no retry loops. Stop at the first refusal (429 or permission denied) and say so.
- Never read or copy agy's credentials or the GStack profile's cookies. No stealth, no workaround for a refusal.
- Report what was not checked, and look at the image before saying it matches the brief.
