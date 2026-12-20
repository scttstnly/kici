# AGENTS.md — vPet

## What this is
kici: a native macOS desktop cat (Swift, AppKit + SwiftUI, macOS 14+) that climbs the frontmost window,
with hunger/weight/engagement/poop and a menu bar item. Sprites are rendered in Blender. See README.md.

## Structure
- `Sources/KiciCore` — pure logic (rules, petting, movement brain, persistence); `Tests/KiciCoreTests`.
- `Sources/kici` — the app (overlay panel, render loop, particles, window tracking, menu bar, debug probe).
- `art/` — Blender sprite generators (`kici_render.py`, `age_render.py` (kitten / senior looks), `big_render.py`, `shop_render.py`, `guest_render.py`, `mouse_render.py`, `bird_render.py`, `vacuum_render.py`), packer
  (`pack_sheets.py`), `palette.json`.
- `Resources/Sprites` — packed strips + `sprites.json` (generated; commit after re-rendering).
- Licensing: code MIT (`LICENSE`); character art all rights reserved (`ART-LICENSE.md`); bundled skills
  MIT by arjun988 (`.claude/skills/LICENSE`). Keep these notices when adding files.
- `Support/Info.plist`, `Support/AppIcon.*`, `scripts/build-app.sh` — .app bundling, icon, signing (runs on the MBP).
- `art/icon_render.py` + `art/make_icon.py` — app icon (Blender art, then squircle composite + .icns).
- `scripts/mbp.sh` — sync the edit host -> the Mac and test/build/run there.
- `.claude/skills/` — project-local Blender / technical-art skills.
- `.agent/` — memory, backups, scratch (gitignored).

## Build / test / run
Edit anywhere; on the Mac: `scripts/mbp.sh test` (swift test), `build` (kici.app), `install` (to ~/Applications), `run`, `deploy` (all of it).
Never build output into the repo. Art: `~/bin/blender -b -P art/kici_render.py -- OUT [anims] [variants]`
then `python3 art/pack_sheets.py`, then `python3 scripts/compress-sprites.py` (palette PNGs, about 5x smaller). Verify visually by reading the rendered PNGs / debug-probe snapshots.

## Conventions
- Swift 6 toolchain in Swift 5 language mode; no third-party dependencies.
- Game rules live in KiciCore and get a unit test; the app layer only wires and renders.
- All colours come from `art/palette.json`. Taste decisions (names, look, voice, pet design) are Scott's;
  use placeholders and record them in `.agent/MEMORY.md` under Open choices.
- The app must stay silent: never use NSSound/AVFoundation/AudioToolbox or NSBeep.

## UI / style
Pet: manga cel-shaded chibi cat, cream/peach (Scott). Menu popover: stock SwiftUI controls, native look.
Direction changes are Scott's call: propose options, don't pick.

## Standing rules
- Read `.agent/MEMORY.md` first; keep it current (decisions, gotchas, resume point).
- Back up a file to `.agent/backups/` before a significant rewrite; note how to revert.
- Confirm destructive or irreversible actions (deletes, force-push, hard reset, pushing, deploys).
- Install dependencies and toolchains yourself; stop only for real blockers (paid assets, secrets,
  system-wide changes needing consent, real ambiguity). Installing on the MBP counts as a system-wide
  change: ask first.
- Verify by running and reading real output (on the MBP where it matters) before moving on.
- Warn before expensive actions (big rewrites, long loops, paid APIs) and offer a cheaper path.
- Keep secrets out of code, logs and commits.
- Match existing UI conventions once they exist.
- Keep `README.md` and `AGENTS.md` current when structure or workflows change.

## Blender skills
- Blender / technical-art skills live in `.claude/skills/` (start with `blender-director`).
- Blender runs headless (`blender -b -P script.py`); no Blender MCP, so ignore the skills'
  "execute via MCP" steps.

## Machines
- Code may be edited on a separate host and built on the Mac via `scripts/mbp.sh` (ssh alias `mbp`).
  Host-specific details (paths, addresses, bulk storage) live in the untracked `.agent/MEMORY.md`.
- Raw renders go to `$KICI_RENDERS` (bulk storage), never into the repo.
