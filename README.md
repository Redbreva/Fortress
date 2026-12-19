# Fortress — v0.2 (BBC Micro Edition for macOS)

A faithful native macOS port of **Fortress** — Mat Newman / Amcom's 1983 BBC Micro Model B isometric shoot-'em-up (published by PACE Software), the BBC Micro's unofficial conversion of Sega's arcade classic *Zaxxon* (1982).

> **v0.2 status:** Playtested authentic BBC Micro MODE 1 build (joystick `✕`/`A` start, `○`/`B` back, `CoreHaptics` crash rumble, `MOUSE` mode retained, and new arcade *Zaxxon*-inspired app icon). **Stage 2** (Hi-Res Metal visuals, HDR bloom, and optional Arcade *Zaxxon* add-ons) is next.

## Gallery (v0.2)

| Title page | Level 1 fortress |
|---|---|
| ![Title page](docs/00_title.png) | ![Level 1 fortress](docs/04_gameplay_level1.png) |
| **Electric force-field wall** | **Fortress boss** |
| ![Electric force-field wall](docs/05_electric_wall.png) | ![Fortress boss](docs/06_boss.png) |
| **High scores (F5)** | **Mission briefing (F7)** |
| ![High scores (F5)](docs/01_high_scores.png) | ![Mission briefing (F7)](docs/03_briefing.png) |
| **Completion screen** | **Paused** |
| ![Completion screen](docs/07_completion.png) | ![Paused](docs/08_paused.png) |

## What's in v0.2

- **Shared BBC frame:** fixed 4:3 picture (`1024 × 768`) above the 12-key red BBC function-key strip (`1024 × 832` window, letterboxed in black on resize or full screen).
- **100% verified BBC Micro data:** imported directly from [`Redbreva/Fortress_BBC_Disassembly`](https://github.com/Redbreva/Fortress_BBC_Disassembly) via `tools/import_disassembly_data.py`:
  - Exact 4-colour MODE 1 palette (`Blue`, `Red`, `Black`, `White`), flicker-free nearest-neighbour rendering.
  - All 34 decoded sprites including `sprite_panel` with Mat Newman's **`"MAT"`** signature on the wall side.
  - Complete **Level 1** (`10` sections, `962` ticks) and **Level 2** (`10` sections, `1,069` ticks), looping into `LEVEL 3*` with `difficulty = 0x0c`.
  - Exact 6502-verified fuel economy (max `60`, constant `-1` per `3` ticks, `+12`/`+11` refill), wall apertures, BCD scoring (`100`–`5,000`), single extra life at `10,000`, and `"The terrific ten..."` default high scores (`Amcom` / `Mat Newman`).
- **SN76489-style audio (`AVAudioEngine`):** altitude-pitched engine hum, laser sweep, LFSR noise explosions, low-fuel warning beep, electric fence warble, and death sweep.
- **Controls (`F8`):** **KEYS** (default), **MOUSE** (retained after playtesting), or **JOYSTICK** (DualSense / Xbox with `✕`/`A` start, `○`/`B` back, and `CoreHaptics` crash/explosion rumble).
- **Arcade-inspired AppIcon:** custom white-and-crimson *Zaxxon*-style starfighter over an artist's-vision isometric fortress backdrop (`assets/AppIcon.png`).
- **Reserved for Stage 2 (dimmed in v0.2):** `F4` Music, `F12` Hi-Res mode.

## Building & Testing

Builds live outside iCloud Drive in `~/Developer/Builds/Fortress` (`FORTRESS_BUILD_DIR` to override).

```zsh
# Re-import data from ../Fortress_BBC_Disassembly/data/
python3 tools/import_disassembly_data.py

# Run unit tests
./run_tests.sh

# Build & ad-hoc sign ~/Developer/Builds/Fortress/Fortress.app
./bundle_app.sh

# Build the illustrated A4 PDF user guide
python3 docs/guide/build_guide.py
```

## User Guide

`Fortress_UserGuide.pdf` is built from [docs/guide/Fortress_UserGuide.md](docs/guide/Fortress_UserGuide.md) using `docs/guide/build_guide.py` (needs `wordcraft-cli`). The playable release bundle and PDF are also surfaced in `~/Documents/Programming Projects/Games/Fortress/`.
