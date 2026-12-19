---
title: Fortress
subtitle: BBC Micro (PACE Software, 1983) edition for macOS, version 0.2
cover: ../04_gameplay_level1.png
cover_alt: Fortress v0.2 gameplay in authentic BBC Micro MODE 1
palette: 0000AA 1C3FD1 E8EEFF
---
A faithful native macOS port of **Fortress** — Mat Newman / Amcom's 1983 BBC Micro Model B isometric shoot-'em-up (published by PACE Software), widely known as the BBC Micro's unofficial conversion of Sega's arcade classic *Zaxxon* (1982).

**v0.2** delivers the playtested authentic **BBC Micro MODE 1** experience (4 colours, exact decoded sprites including Mat Newman's `"MAT"` wall panel, exact Level 1 & Level 2 courses, 25 Hz timing, TI SN76489-style synthesized SFX, joystick `✕`/`A` start & `CoreHaptics` crash rumble, retained Mouse mode, and the new arcade-inspired app icon) inside the collection's standard BBC function-key frame. Stage 2 (**Hi-Res** Metal visuals & optional Arcade *Zaxxon* add-ons) comes next.

# Gallery

| ![Title page](../00_title.png) | ![Level 1 fortress](../04_gameplay_level1.png) |
|---|---|
| ![Electric force-field wall](../05_electric_wall.png) | ![Fortress boss](../06_boss.png) |

# The screen

The game runs in a fixed 4:3 picture (1024 × 768) over a strip of twelve red BBC function keys, in a 1024 × 832 window that keeps its aspect ratio when resized or full screen (letterboxed in black).

- **Along the top (44 pt):** your **SCORE** (left), the **HIGH** score (centre), and the current **LEVEL** (right).
- **Along the bottom (24 pt):** your spare ships (left), the section progress bar (centre), and the authentic 14-segment red/white **FUEL** gauge (right).
- **The strip:** press a function key or click it on the strip. Keys that can't be used at the moment are dimmed; a key that is on is blue.

## Function keys

| Key | What it does |
|---|---|
| F1 | PLAY from the title page; RESUME when paused (blue PLAYING during a game) |
| F2 | PAUSE, and again to carry on |
| F3 | SOUND on / off |
| F4 | MUSIC (dimmed in v0.2 — authentic BBC *Fortress* has SFX only) |
| F5 | HI-SCORES: `"The terrific ten..."` full 10-entry table (title page) |
| F6 | CONTROLS: keyboard, mouse and controller bindings (title page) |
| F7 | BRIEFING: mission rules and target scoring (title page) |
| F8 | CONTROL: cycles **KEYS**, **MOUSE** or **JOYSTICK** (title page or paused) |
| F9 | Unused |
| F10 | FULLSCRN: full screen on / off |
| F11 | TITLE: leave the current run for the title page (prompts for initials if you qualify) |
| F12 | HI-RES (dimmed in v0.2 — unlocked in Stage 2) |

| ![High scores (F5)](../01_high_scores.png) | ![Mission briefing (F7)](../03_briefing.png) |
|---|---|

# Gameplay & Rules (Verified from 1983 6502 Code)

All physics, courses, sprites, and scoring come straight from the companion disassembly repository (**`Redbreva/Fortress_BBC_Disassembly`**).

- **Two full fortress courses** then a harder repeating loop (`LEVEL 3*`):
  - **Level 1 (`0x0a00–0x0bff`):** 10 sections, 962 ticks — 25 fuel tanks, 41 silos, 27 turrets, 8 fighter waves, 1 large solid wall, 2 electric walls, 3 small walls, 2 boss targets.
  - **Level 2 (`0x0c00–0x0e67`):** 10 sections, 1,069 ticks — 26 fuel tanks, 57 silos, 31 turrets, 11 fighter waves, 2 large solid walls, 1 electric wall, 4 small walls, 2 boss targets.
- **Fuel:** starts at **60** and drains **1 every 3 ticks** (constant regardless of altitude — verified straight from `0x3f6f` in the 6502 code; altitude only shifts the engine hum pitch). Values below 4 snap to 0, locking controls and forcing a dive to the ground. Shooting a fuel tank refills **+12** (**+11** on Level 3+ hard loop).
- **Wall gates:** watch your **ground shadow** to judge altitude.
  - **Large solid wall:** fly through the **high opening** (`x ∈ [35, 52]`, `alt ∈ [48, 63]`).
  - **Electric force-field wall:** fly through the **mid-height opening** (`x ∈ [27, 50]`, `alt ∈ [32, 39]`).
- **Scoring:** Rocket `100` · Fuel tank `200` · Gun turret `300` · Rocket silo `300` · Enemy fighter `750` · Boss (4 hits) `5,000`.
- **Lives:** `3` starting ships, plus a single extra life at **10,000** points.
- **High scores:** Top 10 `"The terrific ten..."`, seeded with the original alternating `Amcom` / `Mat Newman` defaults (`10,000` down to `1,000`), saved to `~/Library/Application Support/Fortress/highscores.json`.

\pagebreak

# Controls

The keyboard always works. **F8** (on the title page or when paused) chooses what else flies the ship: **KEYS** (default), **MOUSE** (pointer steering), or **JOYSTICK** (DualSense / Xbox controller). Your choice is remembered between launches.

| Action | Keyboard | Mouse / Trackpad (F8 MOUSE) | DualSense / Xbox (F8 JOYSTICK) |
|---|---|---|---|
| Start | Space, Return or F1 |  | ✕ / A |
| Fly | ← → ↑ ↓ or W A S D | Ship follows the pointer (clamped to authentic speed) | Left stick or D-pad |
| Fire | Space, Return, Z, J or Ctrl | Left click and hold | A / ✕, RT / R2, RB / R1 |
| Pause | F2, Esc or P |  | Menu / Options |
| Back (close page) | Esc or same F-key |  | ○ / B |
| Sound | F3 or M |  |  |
| Full screen | F10 or ⌃⌘F |  |  |
| Title | F11 |  |  |

The pointer stays the ordinary arrow and is always visible; a click never starts a game. With **F8 = JOYSTICK**, compatible DualSense / Xbox controllers also trigger a sharp impact + decaying explosion rumble via CoreHaptics whenever you crash or are blown up.

# Credits & Reference

- **Original game:** *Fortress* (1983), written by **Mat Newman** (**Amcom**), published by **PACE Software**. Inspired by Sega's *Zaxxon* (1982).
- **Disassembly & extracted data:** [`Redbreva/Fortress_BBC_Disassembly`](https://github.com/Redbreva/Fortress_BBC_Disassembly) (based on Level 7's human-authored disassembly).
- **macOS v0.2 build:** Swift 5.10+, AppKit, Metal, AVFoundation, GameController, CoreHaptics, zero external dependencies.
