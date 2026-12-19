---
title: Fortress
subtitle: Zaxxon 2027 Hi-Res & BBC Micro (PACE Software, 1983) edition for macOS, version 1.0
cover: ../00_title.png
cover_alt: Fortress v1.0 2027 Hi-Res Edition title screen
palette: 0A1432 00A8E8 E8F4FF
---
A native macOS port and modern 2027 Hi-Res reimagining of **Fortress** — Mat Newman / Amcom's 1983 BBC Micro Model B isometric shoot-'em-up (published by PACE Software), widely known as the BBC Micro's unofficial conversion of Sega's arcade classic *Zaxxon* (1982).

**v1.0** delivers both the full **2027 Hi-Res HDR** vision (3D isometric armored bulkheads, riveted steel decks, dynamic point lights, Metal bloom + ACES tone mapping, synthwave soundtrack, vertical Arcade *Zaxxon* Altimeter, Space Sector dogfight, and the 8-HP **Zaxxon Mech Boss**) and an instant live toggle (**F12**) to the playtested **authentic 1983 BBC Micro MODE 1** edition inside the collection's standard BBC function-key frame.

# Gallery

| ![Hi-Res Title](../00_title.png) | ![Fortress 1 Hi-Res](../02_fortress1_hires.png) |
|---|---|
| ![Electric Laser Gate](../03_electric_gate_hires.png) | ![Space Sector](../04_space_sector.png) |
| ![Fortress 2 Mech Boss](../05_fortress2_mech_boss.png) | ![BBC Micro Gameplay](../06_fortress_micro.png) |

# The screen

The game runs in a fixed 4:3 picture (1024 × 768) over a strip of twelve red BBC function keys, in a 1024 × 832 window that keeps its aspect ratio when resized or full screen (letterboxed in black).

- **Along the top (44 pt):** your **SCORE** (left), the **HIGH** score (centre), and the current **SECTOR** (`FORTRESS 1`, `SPACE`, `FORTRESS 2`, or `LEVEL 3*`) (right).
- **Along the left (Hi-Res fortress sectors):** the vertical **Arcade *Zaxxon* Altimeter (`ALT`, `H`–`L`)** with a glowing cyan ship marker and a live **safe-altitude bracket** when approaching a wall or laser gate (**emerald green `OK`** when matched, blinking **amber `UP`/`DN`** when you need to climb or dive).
- **Along the bottom (24 pt):** your spare ships (left), the section / dogfight progress bar (centre), and the authentic 14-segment red/white **FUEL** gauge (right).
- **The strip:** press a function key or click it on the strip. Keys that can't be used at the moment are dimmed; a key that is on is blue.

## Function keys

| Key | What it does |
|---|---|
| F1 | PLAY from the title page; RESUME when paused (blue PLAYING during a game) |
| F2 | PAUSE, and again to carry on |
| F3 | SOUND effects on / off |
| F4 | MUSIC: procedural 2027 synthwave soundtrack on / off |
| F5 | HI-SCORES: `"The terrific ten..."` full 10-entry table (title page) |
| F6 | CONTROLS: keyboard, mouse and controller bindings (title page) |
| F7 | BRIEFING: mission rules, sector flow and target scoring (title page) |
| F8 | CONTROL: cycles **KEYS**, **MOUSE** or **JOYSTICK** (title page or paused) |
| F9 | RULES: switches **ARCADE** (*Zaxxon* Space Sector + Mech Boss) / **BBC** (strict 1983 rules) |
| F10 | FULLSCRN: full screen on / off |
| F11 | TITLE: leave the current run for the title page (prompts for initials if you qualify) |
| F12 | HI-RES: instant live toggle between **2027 Hi-Res HDR** and **BBC Micro MODE 1** (also **G**) |

| ![High scores (F5)](../07_high_scores.png) | ![Mission briefing (F7)](../09_briefing.png) |
|---|---|

# Gameplay & Rules

All core physics, courses, sprites, and scoring come straight from the companion disassembly repository (**`Redbreva/Fortress_BBC_Disassembly`**), extended with optional Arcade *Zaxxon* sectors when **F9 = ARCADE** (default).

- **Arcade *Zaxxon* Mode (`F9 = ARCADE`):**
  1. **Fortress 1 (`0x0a00–0x0bff`):** 10 sections, 962 ticks — cool gunmetal steel-blue armor, 25 fuel tanks, 41 silos, 27 turrets, 8 fighter waves, 1 large solid wall, 2 electric laser gates, 3 small walls, 2 power-core boss targets.
  2. **Space Sector Dogfight:** warp-speed starfield & ringed gas giant — fend off incoming interceptor squadrons with slower fuel drain. Clearing the sector awards a **+2,000** bonus.
  3. **Fortress 2 (`0x0c00–0x0e67`):** obsidian-crimson palette shift (honouring Sega's `&fffa = 1` bank switch), 10 sections, 1,069 ticks, culminating in the towering **8-HP Zaxxon Mech Boss** firing aimed plasma missiles (**+10,000** pts!).
  4. **Hard Loop (`LEVEL 3*`+):** loops continuously at increased difficulty (`0x0c`).
- **Authentic BBC Micro Mode (`F9 = BBC`):** skips Space Sector and uses the exact 1983 **Level 1 → Level 2 → Level 3\*** progression and 4-HP boss targets.
- **Fuel:** starts at **60** and drains **1 every 3 ticks** (constant regardless of altitude — verified straight from `0x3f6f` in the 6502 code; half rate in Space Sector). Values below 4 snap to 0, locking controls and forcing a dive. Shooting a fuel tank refills **+12** (**+11** on hard loop).
- **Passing Walls & Laser Gates:**
  - **How to find the right height (Hi-Res):** watch the **Altimeter (`ALT`)** on the left as a wall or laser gate approaches. The highlighted bracket shows the safe height window: climb or dive until your cyan bar sits inside it — the bracket turns **emerald green** with **`OK`** (otherwise it blinks **amber `UP`/`DN`**).
  - **Horizontal alignment:** watch the **glowing ring reticle** on the deck directly beneath your ship (connected by the vertical drop-line). When both height and left/right position line up with the opening, the **deck ring & drop-line also turn emerald green**.
  - **Large solid wall:** fly over the glowing amber **high notch** (`x ∈ [35, 52]`, `alt ∈ [48, 63]`).
  - **Electric laser gate:** **fly straight through** the pulsing crimson-orange **mid-height opening** (`x ∈ [27, 50]`, `alt ∈ [32, 39]`) — just like the 1983 BBC Micro original, the beams inside the gate opening are harmless while you are at the right height and X position. (In BBC Micro mode, judge height by lining up your black ground shadow with the wall opening.)
- **Scoring:** Rocket `100` · Fuel tank `200` · Gun turret `300` · Rocket silo `300` · Enemy fighter `750` · Space Sector clear `2,000` · BBC Boss (4 hits) `5,000` · Zaxxon Mech Boss (8 hits) `10,000`.
- **Lives:** `3` starting ships, plus a single extra life at **10,000** points.
- **High scores:** Top 10 `"The terrific ten..."`, seeded with the original alternating `Amcom` / `Mat Newman` defaults (`10,000` down to `1,000`), saved to `~/Library/Application Support/Fortress/highscores.json`.

\pagebreak

# Audio & Controls

Stereo `AVAudioEngine` sound switches automatically with the display mode:
- **Hi-Res mode:** procedural **2027 synthwave soundtrack** (**F4**) with distinct themes for Title, Fortress 1/2, Space Sector, and Mech Boss, ping-pong delay, and punchy sub-bass stereo sci-fi SFX.
- **BBC Micro mode:** authentic TI SN76489-style synthesized SFX (altitude-pitched engine hum, laser sweep, LFSR noise explosions, electric fence warble, low-fuel warning).

The keyboard always works. **F8** (on the title page or when paused) chooses what else flies the ship: **KEYS** (default), **MOUSE**, or **JOYSTICK** (DualSense / Xbox). Your display, rules, and control preferences are remembered between launches.

| Action | Keyboard | Mouse / Trackpad (F8 MOUSE) | DualSense / Xbox (F8 JOYSTICK) |
|---|---|---|---|
| Start | Space, Return or F1 |  | ✕ / A |
| Fly | ← → ↑ ↓ or W A S D | Ship follows the pointer | Left stick or D-pad |
| Fire | Space, Return, Z, J or Ctrl | Left click and hold | A / ✕, RT / R2, RB / R1 |
| Pause / Resume | F2, Esc or P (F1 / Space / Return to resume) |  | Menu / Options / Share to pause; Options, Share, ✕ / A or ○ / B to resume |
| Back (close page) | Esc or same F-key |  | ○ / B |
| Sound / Music | F3 (SFX) · F4 (Music) |  |  |
| Rules / Display | F9 (Arcade/BBC) · F12 or G (Hi-Res/BBC) |  |  |
| Full screen / Title | F10 or ⌃⌘F · F11 (Title) |  |  |

The pointer stays the ordinary arrow and is always visible; a click never starts a game. On DualSense / Xbox controllers, **CoreHaptics** delivers crash/explosion rumble, the **DualSense light bar** shifts colour with remaining fuel, and the adaptive **`R2` trigger** adds tactile weapon resistance.

# Credits & Reference

- **Original game:** *Fortress* (1983), written by **Mat Newman** (**Amcom**), published by **PACE Software**. Inspired by Sega's *Zaxxon* (1982).
- **Disassembly & extracted data:** [`Redbreva/Fortress_BBC_Disassembly`](https://github.com/Redbreva/Fortress_BBC_Disassembly) (based on Level 7's human-authored disassembly).
- **macOS v1.0 build:** Swift 5.10+, AppKit, Metal (`.rgba16Float` HDR + bloom + ACES), AVFoundation, GameController, CoreHaptics, Vision cutouts, zero external dependencies.
