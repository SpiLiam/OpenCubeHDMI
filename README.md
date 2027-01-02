# OpenCubeHDMI

Real-time **720p, 1080p and 1920×1440 (4:3)** HDMI output **with sound** and **Wave III 16-tap D4-folded RAISR super-resolution** (0 SDRAM) for the GameCube, on a Gowin **GW5A-25** FPGA. [Version française](LISEZMOI.md)

> **Early work. Nothing here has run on a real board or with a real console yet.**
> Everything below is verified in simulation (Verilator + Gowin `prim_sim.v`) and by standalone Gowin EDA static timing analysis only. Do not buy parts or solder anything on the strength of it alone.

![OpenCubeHDMI test picture](docs/test-picture.png)

## Visual Showcase (Real-Game Verilator 10-Bit TMDS)

### Wave III — Real-Time 16-Tap D4-Folded RAISR Super-Resolution (1440p, 0 SDRAM)

Decoded directly from the **10-bit TMDS wire** of `bench_cube` (`PIC_DELAY = 67`) on native `1×` (`720×480`) captures of *Mario Kart: Double Dash!!* (`+1.22 dB Y` vs `SHARP`, `26.56 / 29.05 dB` bilinear GT) and *The Legend of Zelda: The Wind Waker* (`+2.91 dB Y` vs `SHARP`, `30.20 / 33.72 dB` bilinear GT, **`-40 %` crop spikes vs Wave II**) — side by side against `SHARP` and the Dolphin 3× HD ground truth:

![Wave III RAISR 1440p RTL comparison](docs/wave-iii-raisr.png)

*(Previous Wave II 12-tap comparison remains archived in [`docs/wave-ii-raisr.png`](docs/wave-ii-raisr.png).)*

### One-Click Presets, 12-Game Validation & Live OSD

Simulated from **12 real GameCube captures** (*Mario Kart: Double Dash!!*, *Wind Waker*, *Super Mario Sunshine*, *Luigi's Mansion*, *Metroid Prime*, *Star Fox Adventures*, *Pikmin 2*, *Sonic Heroes*, *Mario Party 5*, *Pokémon Colosseum*, *Tales of Symphonia*, *FF: Crystal Chronicles*) across `480p`/`480i`/`576p`/`576i` × `720p`/`1080p`/`1440p` — **[Presets visual report (`docs/PRESETS.md`)](docs/PRESETS.md)** · **[12/12 compatibility matrix (`docs/COMPATIBILITY.md`)](docs/COMPATIBILITY.md)**:

| One-Click Presets (`HD PURE` → `HD RAISR` → `CRT BVM`) with 4× Loupe | 12-Game Wave III 10-Bit TMDS Showcase (`12/12 PASS`) |
|---|---|
| ![Presets demo](docs/presets-demo.gif) | ![12-game showcase](docs/games-showcase.gif) |

| Live OSD Tour (`PRESET <HD RAISR>`) |
|---|
| ![OSD tour](docs/osd-tour.gif) |

### On-Screen Menu (Simulation)

Rendered directly from `src/menu_view.v`, `src/menu_text.v`, and `src/cube.v` blending over the simulated `480p → 1080p` frame:

| Page 1 — Picture & Output | Page 2 — Preset, Color, Zoom, Audio Pro & Flash |
|---|---|
| ![OSD Page 1](docs/osd-page1.png) | ![OSD Page 2](docs/osd-page2.png) |
| **15 s Resolution Confirmation** | **2 s Mode-Change Toast HUD** |
| ![OSD Confirm](docs/osd-confirm.png) | ![OSD Toast](docs/osd-toast.png) |

## Why

Most open-source GameCube HDMI mods forward the console's native resolution (up to 480p) and leave upscaling to the TV. OpenCubeHDMI upscales directly inside the FPGA with **sub-millisecond latency** and **zero external SDRAM**, supporting **720p, 1080p and 1920×1440 (4:3)** with dynamic clock switching (`3× PLLA + DCS`), **Wave III 16-tap D4-folded RAISR super-resolution**, a **12-bit `9³×8` tetrahedral 3D LUT** with TPDF dithering, CRT bloom scanlines & phosphor masks, Audio Pro DSP, a 2-page on-screen menu, SPI NOR Flash persistence, USB-C WebSerial control, and a zero-wire TV self-test generator.

## Status

| Feature | State |
|---|---|
| HDMI transmitter (720p / 1080p / 1440p CVT-RB `+H/-V`, 50 & 60 Hz, Auto Game Mode, SPD `0x83`, HDMI 2.1 ALLM `0x81`, GCP `AVMUTE`, DVI mode, atomic 32/48 kHz Audio Pro) | verified in simulation |
| GameCube digital port receiver: 480p, 480i, 240p (263 & 262 lines, GBI/Swiss), and 50 Hz 576p, 576i, 288p (312/313 lines) | verified in simulation |
| Line-buffered scaler (40 rows × 720 px, 0 SDRAM, `< 1 ms` latency): **4:3 & 16:9**, **`SHARP` / `SMOOTH` / `CRISP` / `ULTRA` (Wave III 16-tap D4-folded RAISR)**, 54 MHz `C3_pre` checkerboard Bayer de-dither + cosited chroma de-stripe + selectable 2D CAS, 0-latency 3-dir ELA, bloom CRT scanlines & 6 masks, **`9³×8` 12-bit tetrahedral 3D LUT + TPDF dither**, 5 zoom/crop modes (`INT 2X` wrap-free), 9-bit `BT.601`/`BT.709` Full/TV Limited, `BARS`/`GRID`/`PLUGE`/`CHECK` | verified in simulation + Gowin STA (Rev A & Rev B) |
| Translucent **2-page 14-row** OSD (7 one-click presets, 2 s mode toast, live `AUD:48/32/NO` + stereo VU bars, 3 per-mode auto-profiles, 15 s auto-revert, 30 s auto-hide) + GCVideo-safe Joybus (`L+R+X+Y`, `0x41` Origin auto-calibration, `S2` / `L+R+X+Y+Start` 3 s factory reset) | verified in simulation |
| 8 MB SPI NOR Flash persistence (`src/flash_cfg.v`, ping-pong 4 KB sectors `0x7FE000`/`0x7FF000`, CRC-16-CCITT, sentinel `0x5A`), USB-C UART bridge & WebSerial UI (`src/uart_bridge.v`, `tools/opencube-ui.html`), zero-wire TV self-test (`src/gc_synth.v`, `src/pll_self.v`, `src/top_selftest.v`) | verified in simulation |
| Dynamic `148.352 MHz` ↔ `178.022 MHz` clock switching (`3× PLLA + DCS`) | verified with Gowin models |
| Bring-up on Sipeed Tang Primer 25K Dock | waiting for board |
| Final console / audio / Joybus / Flash / UART pin assignment & real GameCube test | to do |
| Flicker-free 3D motion-adaptive 480i (optional SDRAM) | to do |

## Wave III — 16-Tap D4-Folded Multi-Phase RAISR & `C3_pre` (0 SDRAM)

Wave III upgrades Wave II inside the **exact same `56/56` BSRAM and `26.5/28` DSP budget** of the GW5A-25 — shortening pipeline latency by 3 clocks (`PIC_DELAY = 67`), lowering power (`502.62 / 502.56 mW`), and closing **Rev B at `187.485 MHz`** and **Rev A at `178.075 MHz` (`TNS = 0.000`, `RAM16 = 0`)** from the exact same RTL, with about 8 % of the CLS free. The router stops once the target is met, and the same design moves by several MHz from one small change to the next: always rebuild and read the timing report.

### Architecture

- **`src/pre_filter.v` (`C3_pre` / `c3ab_best` @ 54 MHz):** replaces the legacy 16× `soft_res` array with checkerboard-selective Bayer Y de-dithering (4-cardinal + gradient-invariant Laplacian + iso-dot), cosited 1D vertical `[1, 2, 1] / 4` chroma de-striping guided by even-column `Y`, and zero-bias `towards_c` rounding (preserving gated 2D CAS for `CRISP`).
- **`src/raisr_3x.v` (19-clock latency after `c_d1`, `+15` clocks vs `mixed`):**
  - **D4-folded 8-phase `qtr_plus_third` (Phase Set B):** folds `{0, 1/4, 1/3, 1/2, 2/3, 3/4, 1}` subpixel offsets into 8 canonical phases (`(0,1/3),(0,1/2),(0,1/4),(1/3,1/3),(1/3,1/2),(1/4,1/3),(1/4,1/4),(1/4,1/2)`) inside the exact same `3× 512×36` pROMs via a 2-stage 4×4 D4 patch permuter and `fcx_pre`-registered row-shift/flip controls.
  - **16-tap 4×4 full patch (`C4a`, 0 extra DSP):** packs **4× 3-bit signed power-of-2 CSD corner weights** (`{0, ±2, ±4, ±8}`) into the 12 previously unused pROM `[35:32]` bits (`nz_corners = 1,056 / 2,048`, exact `sum == 128`), delayed via 8 explicit scalar FF stages and folded into `R11a` with `+64` rounding.
  - **2-clock shift-only gradient blend + `R2_d4` + `6× sdpb16_delay #(.DELAY(8))`:** preserves `0` SSRAM on Rev A, uses `syn_preserve` on `w6`, split per-pROM `cc6_r0/r1/r2` capture FFs, and replicated `rom_addr_0/1/2` to crush routing delay on both revisions.
  - **Strict `[min4, max4]` anti-ringing (`m = 0`) & `[16, 235]` studio-Y clamp.**
- **`src/raisr_rom.v` (generated by `tools/raisr_rom.py`):** 512 × (`12 int8 + 4 × 3-bit CSD`) weights (`sum == 128` on 512/512 entries, `w12 ∈ [-48, 118]`), packed into **3× `512×36` synchronous pROMs** (`5 pROM + 12 pROMX9` physical blocks).
- **`src/enlarge.v`:** 3-bit exact-palindrome `fcy_raw` & `fcx_s0` subpixel phase quantization (`0..6`), `mix_s0..6` alignment, and `fcx_pre = fcx_pipe[15]`; what depends on the row changes at the start of a line only (`wr_fill`).

### Out-of-Sample Benchmark (6 Held-Out Games, Trained on 18 Disjoint Live-3D Games)

Strictly out-of-sample Python RTL-exact comparison (**Wave III `C3_pre + D4 8-phase + 16-tap C4a`** vs **Wave II `B1`**) across all three shipped HDMI output ratios on 6 unseen games (*Mario Kart: Double Dash!!*, *Wind Waker*, *Metroid Prime*, *Pikmin 2*, *Sonic Heroes*, *Super Mario Sunshine*):

| Shipped HDMI Mode | Clean `B1 → W3` (PSNR-Y) | Clean Spikes (`>60`) | Bayer `B1 → W3` (PSNR-Y) | Bayer Spikes (`>60`) | Wins |
|---|---|---|---|---|---|
| **1440p (`8/3 × 3`)** | `32.3576 → 32.5246` (**`+0.1670 dB`**) | `15 → 0` | `31.4313 → 31.5875` (**`+0.1562 dB`**) | `22 → 0` | **6 / 6** |
| **1080p 4:3 (`2 × 2.25`)** | `32.5326 → 32.8143` (**`+0.2818 dB`**) | `34 → 0` | `31.5629 → 31.8159` (**`+0.2529 dB`**) | `56 → 0` | **6 / 6** |
| **1080p 16:9 (`8/3 × 2.25`)** | `32.2181 → 32.5695` (**`+0.3514 dB`**) | `35 → 26` | `31.2833 → 31.6245` (**`+0.3412 dB`**) | `49 → 27` | **6 / 6** |

> These tables were measured with the first Wave III weights. Since then the third address field is the height of the edge (`max(|dx|,|dy|)` at 4 / 8 / 32) and the weights were trained again for it: +0.003 to +0.013 dB on average in these three modes on the same held-out games, so the figures stand. The colors are now mixed bilinearly in `ULTRA`: +0.02 to +0.30 dB (RGB) on four game pictures.

**18 / 18 wins** across all shipped HDMI modes vs Wave II `B1` (and over **`+2.3–2.8 dB`** above Wave I `fxaa_lite`).

### Real-Game 10-Bit TMDS RTL Verification (`acd9746`, `PIC_DELAY = 67`)

1440p (`1920×1440`) and 1080p (`1080p 4:3` & `1080p 16:9`, Lanczos GT) decoded straight from the **10-bit TMDS wire** — comparing `SHARP`, Wave III initial (`6af8964`), and current **`acd9746`** (`str-w1080` edge-strength ROM + smooth chroma in `ULTRA`):

| Game & Mode | `SHARP` (RGB / Y) | Wave III `6af8964` (RGB / Y) | **Current `acd9746` (RGB / Y)** | `SSIM` (RGB / Y) | Spikes (`>40` crop / `>60` full) |
|---|---|---|---|---|---|
| *mkdd* **1440p** *(Lanczos)* | `25.363 / 27.627 dB` | `26.295 / 28.783 dB` | **`26.497 / 28.793 dB`** (`+1.133 dB RGB`) | `0.8947 / 0.9246` | `0 → 0` / **`173 → 0`** |
| *mkdd* **1080p 4:3** *(Lanczos)* | `25.594 / 27.860 dB` | `26.484 / 28.951 dB` | **`26.655 / 28.950 dB`** (`+1.061 dB RGB`) | `0.9033 / 0.9303` | `1 → 0` / **`199 → 0`** |
| *mkdd* **1080p 16:9** *(Lanczos)* | `25.655 / 27.949 dB` | `26.378 / 28.800 dB` | **`26.503 / 28.802 dB`** (`+0.848 dB RGB`) | `0.8960 / 0.9245` | `0 → 0` / **`86 → 0`** |
| *ww* **1440p** *(Lanczos)* | `27.826 / 30.494 dB` | `29.774 / 33.166 dB` | **`30.290 / 33.219 dB`** (**`+2.465 dB RGB`**) | `0.9541 / 0.9687` | **`292 → 1`** / **`728 → 2`** |
| *ww* **1080p 4:3** *(Lanczos)* | `28.232 / 30.907 dB` | `30.132 / 33.496 dB` | **`30.600 / 33.523 dB`** (**`+2.367 dB RGB`**) | `0.9596 / 0.9728` | **`261 → 2`** / **`664 → 2`** |
| *ww* **1080p 16:9** *(Lanczos)* | `28.399 / 31.136 dB` | `30.022 / 33.221 dB` | **`30.353 / 33.251 dB`** (**`+1.954 dB RGB`**) | `0.9556 / 0.9697` | **`144 → 0`** / **`280 → 8`** |

## 7 One-Click Presets

Accessible from **OSD Page 2 `[2/2]` → `PRESET`** (press **`L` / `R` / `Z`** to toggle pages) or instantaneously over **USB-C WebSerial** (`tools/opencube-ui.html`, UART `q1..q7`). Any manual image tweak automatically switches back to `CUSTOM` (`0`). Values below match `src/menu.v` verbatim:

| ID / UART | OSD Name | `EDGES` | `SCAN` | `MASK` | `COLOR` (3D LUT) | `ZOOM` | Description |
|---|---|---|---|---|---|---|---|
| `0` | `< CUSTOM >` | manual | manual | manual | manual | manual | User-customized combination |
| `1` / `q1` | `< HD PURE>` | `SHARP` | `OFF` | `OFF` | `OFF` | `FIT` | Raw square-pixel digital image, zero filtering |
| `2` / `q2` | `<HD ULTRA>` | `ULTRA` (RAISR) | `OFF` | `OFF` | `VIVID` | `FIT` | Wave III 16-tap D4 RAISR + `C3_pre` + `VIVID` 3D LUT + TPDF |
| `3` / `q3` | `< CRT PVM>` | `CRISP` | `MED` | `GRILLE` | `CRT 2.4` | `FIT` | Pro Trinitron/PVM look (bloom scanlines + vertical aperture grille) |
| `4` / `q4` | `< CRT TV >` | `SMOOTH` | `LOW` | `SLOT` | `WARM D55` | `FIT` | Warm living-room shadow/slot-mask CRT |
| `5` / `q5` | `< CRT BVM>` | `SHARP` | `HIGH` | `RGB 3PX` | `CRT 2.4` | `FIT` | Sharp broadcast monitor with RGB phosphor triads |
| `6` / `q6` | `< GBP LCD>` | `SHARP` | `OFF` | `LCD GRD` | `GBA/GBP` | `INT` | Game Boy Player, two lines a row at 1080p + LCD grid & handheld palette |
| `7` / `q7` | `<HD RAISR>` | `ULTRA` (RAISR) | `OFF` | `OFF` | `OFF` | `FIT` | Wave III 16-tap D4 RAISR with **neutral color** (`color_prof = 0`) |

All presets default to `RANGE = FULL (0–255)` and `MATRIX = BT.601`. (`HD ULTRA` and `HD RAISR` leave `DEINT = OFF` for `+0.8–1.1 dB` better `480i/576i` quality; the other presets default to `DEINT = ELA`.)

## Full System Architecture

- **Line-buffered scaler (`< 1 ms` latency, 0 SDRAM):** `15×` `1024×16` `SDPB` (`READ_MODE=1`) banks per half (**30 BSRAMs**, **40 console rows × 720 px** ring buffer — wrap-free `INT 2X` in `480p → 1080p`) with per-bank `OCE` gating and idle-cycle 4-row RAISR read.
- **Dynamic clock switching (`src/pll_cube.v`):** `148.352 MHz` (`54 × 250 / 91`) for 720p (`half=1`) / 1080p and `178.022 MHz` (`54 × 300 / 91`) for 1920×1440 via `3× PLLA + DCS`, with 64-cycle `wake_cnt` stability filter and registered `second_rst` / `locked_r`.
- **Image pipeline (`src/pre_filter.v`, `src/enlarge.v`, `src/raisr_3x.v`, `src/raisr_rom.v`, `src/color_lut3d.v`, `PIC_DELAY = 67`):**
  - **Aspect & Zoom/Crop:** `4:3` and `16:9` widescreen, plus `FIT` / `INT` / `CROP640` / `CROP704`.
  - **54 MHz pre-filter (`C3_pre`):** checkerboard-selective Bayer RGB565 Y de-dithering + cosited 1D vertical chroma de-striping + zero-bias `towards_c` rounding + isotropic 2D CAS (`cas_en` active only in `CRISP` to prevent pre-ringing before RAISR).
  - **Edges & SR:** `SHARP`, `SMOOTH`, `CRISP` (4-tap clamped Catmull-Rom + luma-guided chroma snap), and **`ULTRA` (Wave III 16-tap D4-folded 8-phase RAISR + `[min4, max4]` anti-ringing)**.
  - **Deinterlacing (`480i` / `576i`):** Bob or 0-latency 3-direction virtual-midline ELA.
  - **Color matrix, 3D LUT & TPDF:** 9-bit `BT.601`/`BT.709`, Full `0–255` or TV Limited `16–235`, **`9×9×9 × 8` 12-bit tetrahedral 3D LUT** (`12× pROMX9`: `OFF`, `CRT 2.4`, `JP 9300K`, `WARM D55`, `GBA/GBP`, `BOOST`, `VIVID`, `DMG`), and **TPDF `12 → 8`-bit dithering**.
  - **CRT scanlines & phosphor masks:** phase-locked raised-cosine bloom scanlines (`OFF`/`LOW`/`MED`/`HIGH`) + 0-DSP/0-BSRAM `OFF`/`GRILLE`/`SLOT`/`SHADOW`/`RGB 3PX`/`LCD GRID` masks.
  - **Calibration patterns:** `BARS`, `GRID`, `PLUGE` (720p/1080p/1440p & Full/TV levels), and `CHECK`.
- **HDMI 1.4b / 2.1 & Audio Pro (`src/hdmi_tx.v`, `src/cube_sound.v`):**
  - 4-bank audio FIFO, atomic 32/48 kHz switching with hysteresis (`N = 4096 / 6144`, dynamic IEC-60958 bits, `aud_flush`), ~1000 Hz ACR (`CTS ≈ 74176 / 148352 / 178022`), pause watchdog, selectable 0-BCLK GC / 1-BCLK Philips I2S.
  - Audio Pro DSP: `STEREO`/`SWAP`/`MONO`/`MUTE` (pop-free ramp), `-12..+12 dB` gain (bit-exact `0 dB` bypass), pipelined 3-stage soft-clipper (`±24576`), and leaky peak stereo VU + clip telemetry.
  - AVI Auto Game Mode & Underscan (`PB1=0x12`, `PB3=0x88/0x84`, `PB5=0x30`, `BT.601`/`BT.709` `PB2`), SPD `0x83`, HDMI 2.1 ALLM `0x81`, GCP `0x03` `AVMUTE`, CVT-RB `+H/-V` on 1440p, and DVI mode.
- **2-page OSD, Flash, UART & Self-Test (`src/menu.v`, `src/menu_view.v`, `src/pad.v`, `src/flash_cfg.v`, `src/uart_bridge.v`, `src/gc_synth.v`):**
  - **Page 1:** `SCREEN`, `ASPECT`, `EDGES`, `SCAN`, `MASK`, `DEINT`, `RANGE`, `HDMI`, `TEST`, `OK`.
  - **Page 2:** `PRESET` (1..7), `COLOR`, `ZOOM`, `MATRIX`, `AUDIO`, `GAIN`, `I2S`, `AUTO PROF`, `SAVE`, `DEFAULTS`.
  - GCVideo-safe Joybus (`L+R+X+Y` 1 s open/close, `L+R+X+Y+D-pad` hotkeys, `L`/`R`/`Z` page toggle, `0x41` Origin stick calibration, ±25 % skew tolerance, 4-sample EMI deglitch, `S2` / `L+R+X+Y+Start` 3 s factory reset).
  - 8 MB SPI NOR Flash ping-pong log (`0x7FE000`/`0x7FF000`, magic `0xC5`, CRC-16-CCITT, sentinel `0x5A`, `< 20 µs` abort when empty).
  - USB-C UART bridge (`115200 8N1`, `?` 69-byte status dump, live setters `q1..q7`, `s` save, `X` factory reset) + zero-dependency WebSerial UI (`tools/opencube-ui.html`).
  - Zero-wire TV self-test (`50 MHz × 27 / 25 = 54.000 MHz`, synthetic `480p`/`240p`/`480i`/`240p262` + mod-3375 48/32 kHz audio).

## Verified Numbers

### Gowin EDA V1.9.11.03 Education (`GW5A-LV25MG121NC1/I0`, Wave III `PIC_DELAY = 67`, exact same RTL for Rev A & Rev B)

Constrained by `src/cube.sdc` (`clk = 178.017 MHz`, `clk54 = 53.999 MHz`):

| Metric | Rev A | Rev B |
|---|---|---|
| **Max frequency `clk`** *(target `178.017 MHz`)* | **`178.075 MHz`** (`TNS = 0.000`) | **`187.485 MHz`** (`TNS = 0.000`) |
| **Max frequency `clk54`** *(target `53.999 MHz`)* | **`81.381 MHz`** (`TNS = 0.000`) | **`70.154 MHz`** (`TNS = 0.000`) |
| **Timing violations (Setup / Hold)** | **`0 / 0`** | **`0 / 0`** |
| **Total Power** | **`502.616 mW`** | **`502.564 mW`** |
| **BSRAM** *(18 Kb blocks)* | **`56 / 56` (`100 %`)** (`39 SDPB + 5 pROM + 12 pROMX9`) | **`56 / 56` (`100 %`)** (`39 SDPB + 5 pROM + 12 pROMX9`) |
| **DSP** | **`26.5 / 28` (`95 %`)** (`25 MULT12X12`) | **`26.5 / 28` (`95 %`)** (`25 MULT12X12`) |
| **Logic** | `13,966 / 23,040` (`61 %`) · **`RAM16 = 0`** | `14,221 / 23,040` (`62 %`) · `RAM16 = 33` |
| **Registers** | `14,505 / 23,280` (`63 %`) (`14,484 Logic + 21 I/O`) | `13,744 / 23,280` (`60 %`) (`13,723 Logic + 21 I/O`) |
| **CLS** | `10,572 / 11,520` (`92 %`, 948 free) | `10,608 / 11,520` (`93 %`, 912 free) |

### Docker Simulation Suite (`tools/test.sh` + `prim_sim.v`: `1,267 ok / 0 BAD`)

- **HDMI test picture, Auto Game Mode & SPD** (`bench`): **18/18 ok**.
- **2-page OSD, Joybus, `HD RAISR` preset, toast HUD & `menu_view`** (`bench_menu`): **49/49 ok**.
- **SPI NOR Flash ping-pong & CRC/power-loss recovery** (`bench_flash`): **6/6 ok**.
- **USB-C UART bridge & live setters** (`bench_uart`): **17/17 ok**.
- **Zero-wire `gc_synth → cube` lock & 48/32 kHz audio** (`bench_synth`): **4/4 ok**.
- **Console → screen** (`720p`, `1080p`, `1440p` × 6 modes + `smooth` + 8 live mode changes): **394/394 ok**.
- **Wave D** (`16:9`, ACR `~1000 Hz`, `CRISP`, `ELA`, scanlines, `TV Limited`, `BARS`/`GRID`, pause recovery, live `1080p → 720p`): **180/180 ok**.
- **Wave E** (`240p` 262-line, `32 kHz`, `ALLM 0x81`, `MASK`, `PLUGE`, `CHECK`): **105/105 ok**.
- **Wave F** (`720p`/`1440p` `240p262`, `SLOT`/`SHADOW`, `720p`/`TV` `PLUGE`, `DVI`, `1-BCLK` I2S, live `48↔32 kHz` switch): **147/147 ok**.
- **Wave G** (`BT.709`, `RGB 3PX`, `LCD GRID`, `color_lut` 1/5/7, `INT`/`CROP640` zoom): **144/144 ok**.
- **Wave H Audio Pro** (`SWAP`, `MONO`, `MUTE`, `+6 dB`, `-6 dB`): **80/80 ok**.
- **Wave I / II / III** (`INT 2X` 40-row wrap-free, `1080p_ultra` `aligned_mean 10.58`, `1440p_ultra` `aligned_mean 17.27`, `bars 0.67/0.88`, `ramp 0.39/0.48`, `1080p_ultra_vivid` with Wave III 16-tap D4 RAISR + smooth chroma + 12-bit 3D LUT): **74/74 ok**.
- **Saved settings** (`bench_save`): **15/15 ok**.
- **Live changes, every row read is the right one** (`bench_live`: edge modes, console modes, zooms): **18/18 ok**.
- **Each row has one color up to the last column** (`test/level.py`: 16:9 and 1440p, scanlines, `ULTRA`, `SMOOTH`, `CRISP`): **8/8 ok**.
- **Gowin primitive models (`prim_sim.v`)**: **8/8 ok** (`bench_pll`, `bench_pll_cube` `148.37 / 178.00 / 148.37 MHz`, `bench_top` `3000/3000`, `bench_top_cube` `3000/3000` in 1080p & 1440p, `top_selftest` GW5A elaboration).
- **Real-game 1440p & 1080p TMDS RTL verification** (*mkdd*, *ww*, `sharp` & `ultra/RAISR` × `1440p`/`1080p 4:3`/`1080p 16:9`): **12/12 ok**.
- **12-game Wave III compatibility matrix** (`test/check.py --real` across `480p`/`480i`/`576p`/`576i` × `720p`/`1080p`/`1440p`): **[12/12 PASS (`207/207` checks)](docs/COMPATIBILITY.md)**.

### Supported Console & HDMI Timing Table

The output clock is derived directly from the console's 54 MHz (`× 250 / 91` for 720p/1080p, `× 300 / 91` for 1440p), keeping frame durations locked with `< 1 ms` latency and zero dropped frames:

| Console | Frames / s | 720p total | 1080p total | 1440p total |
|---|---|---|---|---|
| 480p, 480i | 59.94 | 1650 × 750 | 2200 × 1125 | 2000 × 1485 |
| 240p | 59.83 | 1662 × 746 | 2216 × 1119 | 2016 × 1476 |
| 240p (262 lines) | 60.05 | 1649 × 749 | 2188 × 1129 | 2007 × 1477 |
| 576p, 576i | 50.00 | 1978 × 750 | 2635 × 1126 | 2372 × 1501 |
| 288p | 50.08 | 1954 × 758 | 2652 × 1117 | 2351 × 1512 |

Known doubts: in 576i, field polarity follows libogc2's timing tables and must be confirmed on a real console. `1920×1440` is non-standard on consumer TVs (the 15 s auto-revert protects against black screens).

## Beyond 1080p

The GW5A-25 datasheet allows up to 2.0 Gbit/s per output lane pair.

| Picture, 60 Hz | Per lane pair | Status |
|---|---|---|
| 1280×720 | ~0.74 Gbit/s | implemented & passes simulation + Gowin STA |
| 1920×1080 | 1.49 Gbit/s | implemented & passes simulation + Gowin STA |
| 1920×1440 (4:3) | ~1.78 Gbit/s | implemented & passes simulation + Gowin STA (**`178.075 / 187.485 MHz`** vs `178.017 MHz`, `TNS = 0.000`) |
| 2560×1440 | ~2.42 Gbit/s | not possible without an external HDMI TX (e.g., MS7210) |

## Hardware for Bring-Up

- Sipeed Tang Primer 25K with its Dock (Rev A or Rev B — both pass timing closure from the exact same RTL)
- Sipeed PMOD DVI module on the connector defined in [src/primer25k.cst](src/primer25k.cst)

> **Important pin warning:** `src/cube_room.cst` currently maps `clk54` to pin **`E2`** (the Tang Primer 25K Dock's onboard **50 MHz** oscillator) purely for timing and area measurement. Before wiring a real GameCube, move `clk54` to a free **`GCLKT` / `PLL_T_IN`** pin (e.g. `C11` on PMOD 1 or `E11` on PMOD 2) alongside the console digital AV, audio, Joybus, UART, and Flash pins.

## Build & Test

With [GOWIN EDA Education](https://www.gowinsemi.com/en/support/download_eda/):

```sh
gw_sh tools/gowin.tcl A          # or B, test picture only
gw_sh tools/gowin_cube.tcl A     # or B, full Wave III design (timing & resource audit)
```

With Docker:

```sh
tools/run.sh test
GOWIN_IDE=/path/to/gowin/IDE tools/run.sh test      # adds Gowin prim_sim.v checks
OSS_CAD=/path/to/oss-cad-suite tools/run.sh speed   # open-source synthesis speed check
```

## Repository Map

| Path | Role |
|---|---|
| `src/cube.v`, `src/top_cube.v`, `src/pll_cube.v` | Top-level integration (`PIC_DELAY = 67`), `3× PLLA + DCS` clock switching |
| `src/cube_port.v`, `src/formats.v` | GameCube digital video port decoder & HDMI/CVT-RB timing tables |
| `src/pre_filter.v`, `src/line_buf.v`, `src/enlarge.v` | 54 MHz `C3_pre` de-dither / chroma de-stripe / gated 2D CAS, 40-row `SDPB` ring buffer, scaler & ELA |
| `src/raisr_3x.v`, `src/raisr_rom.v`, `tools/raisr_rom.py` | Wave III 16-tap D4-folded 8-phase RAISR upscaler, `6× sdpb16_delay`, `3× 512×36` weight ROM & generator |
| `src/color_lut3d.v`, `tools/color_lut3d.py` | `9³×8` 12-bit tetrahedral 3D LUT (`12× pROMX9`) + TPDF dithering |
| `src/hdmi_tx.v`, `src/cube_sound.v` | HDMI 1.4b/2.1 transmitter, InfoFrames & Audio Pro DSP |
| `src/menu.v`, `src/menu_view.v`, `src/menu_text.v`, `src/pad.v`, `tools/menu.py` | 2-page OSD (7 presets), Joybus controller & font/text generator |
| `src/flash_cfg.v`, `src/uart_bridge.v`, `tools/opencube-ui.html` | Ping-pong SPI NOR Flash, UART bridge & WebSerial UI |
| `src/gc_synth.v`, `src/pll_self.v`, `src/top_selftest.v` | Zero-wire TV self-test generator (`50 MHz → 54.000 MHz`) |
| `src/cube.sdc`, `src/cube_room.cst`, `src/primer25k.cst` | Timing & pin constraints (see `E2` warning above) |
| `test/bench*.v`, `test/check.py`, `test/console.py`, `test/modes.py` | Verilator testbenches, TMDS decoder/checker & GC stream generator |
| `tools/test.sh`, `tools/run.sh`, `tools/gowin*.tcl` | Full CI simulation & Gowin build scripts |
| `docs/` | Visual reports, Wave II RAISR comparison, 12-game matrix & OSD captures |

*(Legacy `src/color_lut.v`, `src/pattern.v`, `src/pair.v`, `src/pll.v`, `src/top.v`, `src/timing.sdc`, `src/open_tools.cst`, `tools/color_lut.py`, `tools/speed.sh`, and `tools/Dockerfile` remain for the standalone test-picture build and open-tools speed check.)*

## Licence

[CERN-OHL-S-2.0](LICENSE): you may use, modify, and sell this design provided modifications are published under the same licence.

An independent project, not affiliated with or endorsed by Nintendo. GameCube is a trademark of Nintendo.
