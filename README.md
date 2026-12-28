# Fortress — v1.5 (Zaxxon 2027 Hi-Res & BBC Micro Edition for macOS)

A native macOS port and modern 2027 Hi-Res reimagining of **Fortress** — Mat Newman / Amcom's 1983 BBC Micro Model B isometric shoot-'em-up (published by PACE Software), the BBC Micro's unofficial conversion of Sega's arcade classic *Zaxxon* (1982).

> **v1.0 highlights:** Play in **2027 Hi-Res HDR** mode (3D isometric armored bulkheads, riveted steel decks, dynamic point lighting, 4-level Metal bloom + ACES tone mapping, procedural synthwave soundtrack, Arcade *Zaxxon* Altimeter, **Space Sector** dogfight with ringed gas giant, and the 8-HP **Zaxxon Mech Boss** in Fortress 2) — or press **`F12`** / **`G`** at any time for **razor-sharp authentic 1983 BBC Micro MODE 1**.

## What's New in v1.5

- **Click to start**: with MOUSE chosen on `F8`, a click on the picture now starts the game, and closes the High scores, Controls and Briefing pages. The title page says so. With KEYS or JOYSTICK, a click still does nothing.

## What Was New in v1.4

- **A clean start**: the key or button that starts a game is no longer also taken as your first move or shot in it.

## What Was New in v1.3

- **Rockets now climb out of their silos** in Hi-Res, with smoke and a glow in the shaft, instead of appearing at full length. A silo that is waiting to fire shows its rocket's nose.
- **A silo is empty once it has fired**, in Hi-Res and in the BBC Micro picture, as on the original.
- **BBC Micro picture:** a rocket now lines up with its silo.

The rockets' speed, height and timing are unchanged.

## What Was New in v1.2

- **The game starts in the BBC Micro picture the first time** you play, in place of Hi-Res. After that it starts in whichever you last chose with `F12`, as before; a choice you have already saved is kept.

The game is unchanged.

## What Was New in v1.1

- **Losing the controller pauses the game**, and the pause screen says when it has reconnected. `Space` or `F1` carries on with the keyboard.
- **Low-battery warning** for the controller.
- **A clearer pause screen**, showing which controls are chosen and that `F11` ends the game.

## Gallery

| Hi-Res Title (2027 Edition) | Authentic BBC Micro Title (F12) |
|---|---|
| ![Hi-Res Title](docs/00_title.png) | ![BBC Micro Title](docs/01_title_micro.png) |
| **Fortress 1 — 3D Isometric Corridor** | **Electric Laser Gate & HDR Light Spill** |
| ![Fortress 1 Hi-Res](docs/02_fortress1_hires.png) | ![Electric Laser Gate](docs/03_electric_gate_hires.png) |
| **Space Sector Dogfight (Arcade Rules)** | **Fortress 2 & Zaxxon Mech Boss** |
| ![Space Sector](docs/04_space_sector.png) | ![Fortress 2 Mech Boss](docs/05_fortress2_mech_boss.png) |
| **BBC Micro MODE 1 Gameplay (F12)** | **High Scores (F5)** |
| ![BBC Micro Gameplay](docs/06_fortress_micro.png) | ![High Scores](docs/07_high_scores.png) |
| **Controls (F6)** | **Mission Briefing (F7)** |
| ![Controls](docs/08_controls.png) | ![Mission Briefing](docs/09_briefing.png) |

## What's in v1.0

- **2027 Hi-Res HDR Metal Pipeline:**
  - Linear `.rgba16Float` HDR rendering with **4-level bloom** and **ACES filmic tone mapping**.
  - Exact inverse-isometric **riveted steel deck** shader with recessed cooling grates, industrial yellow/black hazard stripes, deep-space nebula, warp-speed streaks, a sunlit **ringed gas giant** in Space Sector, and **8 real-time dynamic HDR point lights** (thrusters, plasma bolts, force-fields, rockets, mech core).
  - True **3D isometric armored walls** (`quad` shader projection) with beveled roof caps, `"MAT-83"` armor stencil homage, flashing amber beacons, and sizzling crimson-orange 5-beam HDR electric force-field gates.
  - 7 custom cohesive Hi-Res isometric sprites embedded directly in the app binary (`SpriteBankData.swift`) — player starfighter, fuel tank, twin gun turret, missile silo, rocket, enemy interceptor, and towering **Zaxxon Mech Boss**.
  - **Vertical Arcade *Zaxxon* Altimeter (`ALT`, `H`–`L`)** with a live safe-altitude gate bracket (turns **emerald green `OK`** with a matching green deck reticle when aligned, or blinks **amber `UP`/`DN`** when climbing/diving is needed).
- **Arcade *Zaxxon* Rules (`F9 = ARCADE`, default):**
  - Full progression: **Fortress 1 → Space Sector Dogfight (+2,000 bonus) → Fortress 2 (crimson-amber palette shift + 8-HP Zaxxon Mech Boss, +10,000 pts) → Level 3\* Hard Loop**.
- **Authentic BBC Micro Mode (`F12 = BBC`, `F9 = BBC`):**
  - Instant live toggle to razor-sharp nearest-neighbour 4-colour MODE 1 graphics (`Blue`, `Red`, `Black`, `White`), all 34 original decoded sprites (including Mat Newman's `"MAT"` wall panel), strict 1983 Level 1 → Level 2 progression, and verified 6502 rules from [`Redbreva/Fortress_BBC_Disassembly`](https://github.com/Redbreva/Fortress_BBC_Disassembly).
- **Stereo Audio (`AVAudioEngine`):**
  - Procedural **2027 synthwave soundtrack** (`F4` toggle, distinct themes for Title, Fortress 1/2, Space Sector, Mech Boss, with ping-pong delay) plus punchy HDR sci-fi explosions in Hi-Res and SN76489-style chip SFX in BBC Micro mode.
- **Controls (`F8`):** **KEYS** (default), **MOUSE** (pointer steering), or **JOYSTICK** (DualSense / Xbox with `✕`/`A` start, `○`/`B` back, **`Options` / `Share` / `✕` / `A` / `○` / `B` resume from pause**, **CoreHaptics** crash/explosion rumble, DualSense fuel-colour **light bar**, and adaptive `R2` trigger feedback).
- **Shared BBC Frame:** fixed `1024 × 768` 4:3 picture above the 12-key red BBC function-key strip (`1024 × 832` window, letterboxed in black on resize or full screen).
- **Arcade-inspired AppIcon:** custom white-and-crimson *Zaxxon*-style starfighter over an isometric fortress backdrop (`assets/AppIcon.png`).

## Building & Testing

Builds live outside iCloud Drive in `~/Developer/Builds/Fortress` (`FORTRESS_BUILD_DIR` to override).

```zsh
# Re-import 1983 data from ../Fortress_BBC_Disassembly/data/
python3 tools/import_disassembly_data.py

# Run unit tests (12/12 covering both BBC 1983 & Arcade Zaxxon rules)
./run_tests.sh

# Build & ad-hoc sign ~/Developer/Builds/Fortress/Fortress.app
./bundle_app.sh

# Build the illustrated A4 PDF user guide
python3 docs/guide/build_guide.py
```

### In a browser

`Web` builds the same game for a web browser, from the same source: see [Web/README.md](Web/README.md). It is not part of the
Mac download, and the Mac app doesn't need it.

## User Guide

`Fortress_UserGuide.pdf` is built from [docs/guide/Fortress_UserGuide.md](docs/guide/Fortress_UserGuide.md) using `docs/guide/build_guide.py` (needs `wordcraft-cli`). The playable release bundle and PDF are surfaced in `~/Documents/Programming Projects/Games/Fortress/`.
