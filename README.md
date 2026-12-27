# OpenCubeHDMI

720p, 1080p and 1920×1440 HDMI output **with sound** for the GameCube, on a Gowin GW5A-25 FPGA. [Version française](LISEZMOI.md)

> **Early work. Nothing here has run on a real board or with a real console yet.**
> Everything below is checked in simulation and by the Gowin tool only. Do not buy parts or solder anything on the strength of it.

![The test picture](docs/test-picture.png)

## Why

The usual open-source HDMI mods for the GameCube output the console's own picture, up to 480p, and the television enlarges it. OpenCubeHDMI enlarges it inside the FPGA with sub-millisecond latency (no external SDRAM needed for line-buffered scaling), supporting **720p, 1080p and 1920×1440 (4:3)** with dynamic clock switching (`3× PLLA + DCS`), image processing, audio hardening and an on-screen menu.

## State

| Step | State |
|---|---|
| HDMI transmitter (720p / 1080p / 1440p, 50 & 60 Hz, Auto Game Mode, SPD `0x83`, HDMI 2.1 ALLM `0x81`, 32/48 kHz auto-detect sound) | works in simulation |
| Read the GameCube digital port: 480p, 480i, 240p (263 & 262 lines, GBI/Swiss), and at 50 Hz 576p, 576i, 288p (312 lines) | works in simulation |
| Upscaling in step with the console: **4:3 & 16:9**, `SHARP` / `SMOOTH` / `CRISP`, **5-dir ELA** deinterlacing, **bloom CRT scanlines & phosphor masks** (`GRILLE` / `SLOT` / `SHADOW`), **9-bit BT.601 Full / TV Limited**, **RGB565 dither coring**, `BARS` / `GRID` / `PLUGE` / `CHECK` test patterns | works in simulation |
| Translucent 14-row GameCube-styled OSD (10 settings + live `AUD:48/32/NO` telemetry + 15 s auto-revert + 30 s auto-hide), self-calibrating Joybus (`L+R+Z` open/close, `L+R+Z+D-pad` quick hotkeys, analog stick) & board buttons | works in simulation |
| Dynamic `148.352 MHz` ↔ `178.022 MHz` clock switching (`3× PLLA + DCS`) | works with Gowin models |
| Test on a Sipeed Tang Primer 25K Dock | waiting for the board |
| Assign final console / audio / Joybus pins and connect a real GameCube | to do |
| Persistent settings in SPI NOR Flash, flicker-free 3D motion-adaptive 480i (optional SDRAM) | to do |

### Features & Architecture

- **Line-buffered scaler (`< 1 ms` latency, no SDRAM):** `12×` `1024×16` `SDPB` (`READ_MODE=1`) banks per half (**24 BSRAMs** total, 32 console rows × 720 px ring buffer) with per-bank `OCE` output-register gating for lower dynamic power.
- **Dynamic clock switching:** `pll_cube.v` drives `148.352 MHz` (`54 × 250 / 91`) for 720p (`half=1`) / 1080p and `178.022 MHz` (`54 × 300 / 91`) for 1920×1440 via `3× PLLA + DCS`, with a 64-cycle `wake_cnt` stability filter and registered `second_rst` / `locked_r`.
- **Image processing (`src/enlarge.v`):**
  - **Aspect:** `4:3` and `16:9` widescreen (edge-to-edge on 720p / 1080p, AVI `0x28` on 1440p).
  - **Edges:** `SHARP`, `SMOOTH`, and **`CRISP`** (4-tap Catmull-Rom chroma + halo-free adaptive CAS luma with **RGB565 Bayer dither coring**).
  - **Deinterlacing (`480i` / `576i`):** Bob or **windowed 5-direction virtual-midline ELA** (0 extra DSP/BSRAM).
  - **Colour matrix:** **9-bit BT.601** (2× precision vs 8-bit, 0-DSP shift-add `yy9` cutting usage to **`6.5 / 28` DSP**), selectable **Full `0–255`** or **TV Limited `16–235`** (pillarbox black at `16`).
  - **CRT scanlines & phosphor masks:** phase-locked raised-cosine profile (`OFF` / `LOW` / `MED` / `HIGH`) with **bloom preservation** on bright areas, plus 0-DSP/0-BSRAM **`OFF` / `GRILLE` / `SLOT` / `SHADOW`** phosphor masks.
  - **Built-in calibration patterns:** `BARS` (8 SMPTE bars + 16-step monotonic ramp), `GRID` (border, centre crosshair, 64 px grid), **`PLUGE`** (sub-black / ref black / +2 / +4 / +8 % / white), and **`CHECK`** (1×1 checkerboard + 0 % border + 5 % safe frame), usable even without a console signal.
- **HDMI 1.4b / 2.1 & Audio hardening (`src/hdmi_tx.v`, `src/cube_sound.v`):**
  - **4-pair audio FIFO** (registered write path `fifo_we`/`fifo_wdata`), **32 kHz / 48 kHz auto-detection with hysteresis** (`N = 4096 / 6144`, dynamic IEC-60958 channel-status bits), exact **~1000 Hz ACR** (`CTS ≈ 74176 / 148352 / 178022`), pause watchdog, 4-stage pure shift-add soft-mute ramp, deferred `do_restart` VBlank fix (`do_restart_r` / `do_restart_ext`), and safe `sound_on_t` latching outside Data Islands.
  - **InfoFrames:** **AVI Auto Game Mode & Underscan** (`PB1=0x12`, `PB3=0x88/0x84`, `PB5=0x30`), **SPD InfoFrame `0x83`** (`OpenCube` / `OpenCubeHDMI` / `Game`), and selectable **HDMI 2.1 ALLM HF-VSIF `0x81`** or DVI output mode.
- **OSD & Joybus (`src/menu.v`, `src/menu_view.v`, `src/pad.v`):**
  - **14-row** translucent overlay with **10 settings** (`SCREEN`, `ASPECT`, `EDGES`, `SCAN`, `MASK`, `DEINT`, `RANGE`, `HDMI`, `TEST`, `OK`), live signal/controller/audio telemetry (`AUD:48/32/NO`), atomic toggle CDC (`cfg_tog` / `mode_tog` with `cdc_hold` guard), independent 5 ms debounce for board buttons `S1`/`S2`, 15 s auto-revert safety guard on resolution changes, and **30 s inactivity auto-hide**.
  - Self-calibrating Joybus reader tolerating **±25 %** clock skew, 4-sample EMI deglitch filter, disconnect watchdog, **analog stick navigation** (Schmitt hysteresis), **`L+R+Z+D-pad` quick hotkeys** without opening the OSD, and **`L+R+Z` 1 s** open/close.

### Verified Numbers

**Gowin EDA V1.9.11.03 Education (`GW5A-LV25MG121NC1/I0`, `cube.sdc` constrained to `178.027 MHz`):**

| Metric | Rev A | Rev B |
|---|---|---|
| **Max frequency `clk`** *(target `178.027 MHz`)* | **`195.982 MHz`** (`+0.515 ns`) | **`179.775 MHz`** (`+0.055 ns`) |
| **Timing violations (Setup / Hold / Recovery / Removal / MPW)** | **`0`** (`TNS = 0.000`, MPW `+0.568 ns`) | **`0`** (`TNS = 0.000`, MPW `+0.568 ns`) |
| **Total Power** | **`292.967 mW`** | **`292.918 mW`** |
| **BSRAM** *(18 Kb blocks)* | **`26 / 56` (`47 %`)** (`24 SDPB + 2 pROM`) | **`26 / 56` (`47 %`)** |
| **DSP** | **`6.5 / 28` (`24 %`)** | **`6.5 / 28` (`24 %`)** |
| **Logic / Registers** | `5,820 / 23,040` (`26 %`) · `7,122 / 23,280` (`31 %`) · `RAM16 = 0` | `5,983 / 23,040` (`26 %`) · `6,767 / 23,280` (`30 %`) |

**Docker simulation suite (`tools/test.sh`, exit code `0`, `739` `ok`, `0` failures):**

- **HDMI test picture, Auto Game Mode & SPD** (`bench`): OK (`PB1=0x12`, `PB3=0x88`, `PB5=0x30`, SPD `0x83`).
- **Menu, Joybus & OSD** (`bench_menu`): **36/36 checks OK** (quick hotkeys, 10 settings, 15 s auto-revert, disconnect watchdog, analog stick, ±25 % Joybus skew, 2-cycle EMI glitch rejection, 30 s auto-hide, `L+R+Z` close, 14-row box, `DELAY=37`, `AUD:48/32/NO`).
- **Console → screen** (`720p`, `1080p`, `1440p` × 6 modes + `smooth` + live mode changes): **394/394 checks OK**.
- **Wave D stress tests** (16:9 `720p`/`1080p` + `~1000 Hz` ACR, `CRISP`, 5-dir `ELA`, `CRT` scanlines with bloom, `TV Limited [16, 235]` incl. pillarbox borders, `BARS`/`GRID`, `15 ms` audio pause recovery, live `1080p → 720p` switch without PLL reset): **179/179 checks OK**.
- **Wave E hardware fixes & feature tests** (`240p` 262-line GBI/Swiss, `32 kHz` auto-detect, `ALLM 0x81`, CRT `MASK`, `PLUGE`, `CHECK`): **105/105 checks OK**.
- **Gowin primitive models** (`prim_sim.v`): `bench_pll`, `bench_pll_cube` (`148.37 / 178.00 / 148.37 MHz`), `bench_top` (`3000/3000`), `bench_top_cube` (`3000/3000` in 1080p & 1440p).

The screen's clock is derived from the console's 54 MHz (`× 250 / 91` for 720p/1080p, `× 300 / 91` for 1440p), so in 480p and 480i both pictures last exactly as long: no skipped picture and less than 1 ms of delay. For modes that do not fit an exact integer number of standard lines, the invisible border adjusts slightly:

| Console | Pictures / s | 720p total | 1080p total | 1440p total |
|---|---|---|---|---|
| 480p, 480i | 59.94 | 1650 × 750 | 2200 × 1125 | 2000 × 1485 |
| 240p | 59.83 | 1662 × 746 | 2216 × 1119 | 2016 × 1476 |
| 240p (262 lines) | 60.05 | 1649 × 749 | 2188 × 1129 | 2007 × 1477 |
| 576p, 576i | 50.00 | 1978 × 750 | 2635 × 1126 | 2372 × 1501 |
| 288p | 50.08 | 1954 × 758 | 2652 × 1117 | 2351 × 1512 |

Known doubts: in 576i, field polarity comes from libogc2's timing tables and must be confirmed on a real console. `1920×1440` is non-standard on consumer TVs, so some displays may reject it (the 15 s auto-revert protects against black screens).

## Beyond 1080p

The chip's datasheet allows up to 2.0 Gbit/s on each output pair.

| Picture, 60 Hz | On each pair | Status |
|---|---|---|
| 1280×720 | ~0.74 Gbit/s | implemented & passes simulation + Gowin |
| 1920×1080 | 1.49 Gbit/s | implemented & passes simulation + Gowin |
| 1920×1440 (4:3) | ~1.78 Gbit/s | implemented & passes simulation + Gowin (`196.0 / 179.8 MHz` vs `178.0 MHz`) |
| 2560×1440 | ~2.42 Gbit/s | not possible without an external HDMI TX (e.g., MS7210) |

## Hardware for the test

- Sipeed Tang Primer 25K with its Dock
- Sipeed PMOD DVI module, on the connector whose pins are in [src/primer25k.cst](src/primer25k.cst)

> **Important pin warning:** `src/cube_room.cst` currently maps `clk54` to pin **`E2`** (the Tang Primer 25K Dock's onboard **50 MHz** oscillator) purely for timing and area measurement. Before wiring a real GameCube, `clk54` must be moved to a free **`GCLKT` / `PLL_T_IN`** pin (e.g. `C11` on PMOD 1 or `E11` on PMOD 2) alongside the console digital AV, audio and Joybus pins.

## Build the file for the board

With [GOWIN EDA Education](https://www.gowinsemi.com/en/support/download_eda/), from this folder:

```sh
gw_sh tools/gowin.tcl A          # or B, test picture only
gw_sh tools/gowin_cube.tcl A     # or B, full design (timing & resource audit; see pin warning above)
```

## Run the checks

Only Docker is needed:

```sh
tools/run.sh test
GOWIN_IDE=/path/to/gowin/IDE tools/run.sh test      # adds the whole design with Gowin's models
OSS_CAD=/path/to/oss-cad-suite tools/run.sh speed   # speed with the open tools
```

## Licence

[CERN-OHL-S-2.0](LICENSE): use it, change it, sell it, but publish your changes under the same licence.

An independent project, not linked to or approved by Nintendo. GameCube is a trademark of Nintendo.
