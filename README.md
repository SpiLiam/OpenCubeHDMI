# OpenCubeHDMI

Real-time **720p, 1080p and 1920×1440 (4:3)** HDMI output **with sound** and **Wave II 12-tap RAISR super-resolution** (0 SDRAM) for the GameCube, on a Gowin **GW5A-25** FPGA. [Version française](LISEZMOI.md)

> **Early work. Nothing here has run on a real board or with a real console yet.**
> Everything below is verified in simulation (Verilator + Gowin `prim_sim.v`) and by standalone Gowin EDA static timing analysis only. Do not buy parts or solder anything on the strength of it alone.

![OpenCubeHDMI test picture](docs/test-picture.png)

## Visual Showcase (Real-Game Verilator 10-Bit TMDS)

### Wave II — Real-Time 12-Tap RAISR Super-Resolution (1440p, 0 SDRAM)

Decoded directly from the **10-bit TMDS wire** of `bench_cube` (`PIC_DELAY = 70`) on native `1×` (`720×480`) captures of *Mario Kart: Double Dash!!* (`+1.23 dB Y`) and *The Legend of Zelda: The Wind Waker* (`+2.76 dB Y`) — side by side against `SHARP` and the Dolphin 3× HD ground truth:

![Wave II RAISR 1440p RTL comparison](docs/wave-ii-raisr.png)

### One-Click Presets, 12-Game Validation & Live OSD

Simulated from **12 real GameCube captures** (*Mario Kart: Double Dash!!*, *Wind Waker*, *Super Mario Sunshine*, *Luigi's Mansion*, *Metroid Prime*, *Star Fox Adventures*, *Pikmin 2*, *Sonic Heroes*, *Mario Party 5*, *Pokémon Colosseum*, *Tales of Symphonia*, *FF: Crystal Chronicles*) across `480p`/`480i`/`576p`/`576i` × `720p`/`1080p`/`1440p` — **[Presets visual report (`docs/PRESETS.md`)](docs/PRESETS.md)** · **[12/12 compatibility matrix (`docs/COMPATIBILITY.md`)](docs/COMPATIBILITY.md)**:

| One-Click Presets (`HD PURE` → `HD RAISR` → `CRT BVM`) with 4× Loupe | 12-Game Wave II 10-Bit TMDS Showcase (`12/12 PASS`) |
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

Most open-source GameCube HDMI mods forward the console's native resolution (up to 480p) and leave upscaling to the TV. OpenCubeHDMI upscales directly inside the FPGA with **sub-millisecond latency** and **zero external SDRAM**, supporting **720p, 1080p and 1920×1440 (4:3)** with dynamic clock switching (`3× PLLA + DCS`), **Wave II 12-tap learned RAISR super-resolution**, a **12-bit `9³×8` tetrahedral 3D LUT** with TPDF dithering, CRT bloom scanlines & phosphor masks, Audio Pro DSP, a 2-page on-screen menu, SPI NOR Flash persistence, USB-C WebSerial control, and a zero-wire TV self-test generator.

## Status

| Feature | State |
|---|---|
| HDMI transmitter (720p / 1080p / 1440p CVT-RB `+H/-V`, 50 & 60 Hz, Auto Game Mode, SPD `0x83`, HDMI 2.1 ALLM `0x81`, GCP `AVMUTE`, DVI mode, atomic 32/48 kHz Audio Pro) | verified in simulation |
| GameCube digital port receiver: 480p, 480i, 240p (263 & 262 lines, GBI/Swiss), and 50 Hz 576p, 576i, 288p (312/313 lines) | verified in simulation |
| Line-buffered scaler (40 rows × 720 px, 0 SDRAM, `< 1 ms` latency): **4:3 & 16:9**, **`SHARP` / `SMOOTH` / `CRISP` / `ULTRA` (Wave II 12-tap RAISR)**, 54 MHz 2D Bayer de-dither + selectable 2D CAS, 0-latency 5-dir ELA, bloom CRT scanlines & 6 masks, **`9³×8` 12-bit tetrahedral 3D LUT + TPDF dither**, 5 zoom/crop modes (`INT 2X` wrap-free), 9-bit `BT.601`/`BT.709` Full/TV Limited, `BARS`/`GRID`/`PLUGE`/`CHECK` | verified in simulation + Gowin STA (Rev A & Rev B) |
| Translucent **2-page 14-row** OSD (7 one-click presets, 2 s mode toast, live `AUD:48/32/NO` + stereo VU bars, 3 per-mode auto-profiles, 15 s auto-revert, 30 s auto-hide) + GCVideo-safe Joybus (`L+R+X+Y`, `0x41` Origin auto-calibration, `S2` / `L+R+X+Y+Start` 3 s factory reset) | verified in simulation |
| 8 MB SPI NOR Flash persistence (`src/flash_cfg.v`, ping-pong 4 KB sectors `0x7FE000`/`0x7FF000`, CRC-16-CCITT, sentinel `0x5A`), USB-C UART bridge & WebSerial UI (`src/uart_bridge.v`, `tools/opencube-ui.html`), zero-wire TV self-test (`src/gc_synth.v`, `src/pll_self.v`, `src/top_selftest.v`) | verified in simulation |
| Dynamic `148.352 MHz` ↔ `178.022 MHz` clock switching (`3× PLLA + DCS`) | verified with Gowin models |
| Bring-up on Sipeed Tang Primer 25K Dock | waiting for board |
| Final console / audio / Joybus / Flash / UART pin assignment & real GameCube test | to do |
| Flicker-free 3D motion-adaptive 480i (optional SDRAM) | to do |

## Wave II — Real-Time 12-Tap RAISR Super-Resolution (0 SDRAM)

Wave II replaces the Wave I `fxaa_lite.v` post-pass with a **pure fixed-point 12-tap learned RAISR / Learned-EASU luminance upscaler** running at 1 pixel/clock inside the exact **56/56 BSRAM** and **26.5/28 DSP** budget of the GW5A-25 — closing **≥ 178.017 MHz (`TNS = 0.000`)** on **both Rev A and Rev B** from the exact same RTL (`PIC_DELAY = 70`).

### Architecture

- **`src/raisr_3x.v` (22-clock latency after `c_d1`, `+18` clocks vs `mixed`):**
  - **0-DSP gradient, coherence & 16-angle octant classifier:** 4-stage restoring `ratio_q4` + 17-entry `sq4` LUT (`agx_2`/`agy_2` from registered `gx_1`/`gy_1`) and pipelined `R3a/R3b` + 11-bit threshold priority encoder.
  - **Pipelined `85/256` H/V blends:** `(5 × 17) / 256` one-adder-per-cycle stages in scalar registers (no wide multipliers).
  - **6× 16-bit `sdpb16_delay #(.DELAY(12))`:** maps strictly to **1 physical BSRAM per bank** (6 BSRAMs total, **0 SSRAM** on GW5A Rev A) instead of 32-bit `SDPB` doubling.
  - **12× `MULT12X12` signed MAC (`6.0 DSP`):** registered `PREG` + `OREG` + preserved fabric buffer FF (`p8_f`), preserved 2-input adder tree (`s9 → s10 → s11 → R11b >>> 7`), and **single-level strict `[min4, max4]` anti-ringing (`m = 0`) + `[16, 235]` studio-Y clamp**.
- **`src/raisr_rom.v` (generated by `tools/raisr_rom.py`):** 512 × 12 `int8` weights (`sum == 128` verified on 512/512 buckets, indexed by `{phase_idx[2:0], angle_bin[3:0], len2_bin[1:0]}`) packed into **3× `512×36` synchronous `block_rom`s** (3 pROM BSRAMs).
- **`src/enlarge.v` & `src/line_buf.v`:** zero-extra-BSRAM **idle-cycle 4-row read** on the existing 40-row `even_buf`/`odd_buf` ring buffer (`30 SDPB` BSRAMs), exact 20-clock `fcx_pipe` alignment, and constant `col_span_r` per zoom mode.
- **`src/pre_filter.v` (`cas_en`):** keeps 2D Bayer RGB565 de-dithering active in all filtered modes, while gating 1× 2D CAS to `CRISP` (`edge54 == 2'd2`) so `ULTRA` / `HD RAISR` avoid 1× CAS pre-ringing ahead of RAISR.

### Out-of-Sample Benchmark (6 Held-Out Games, Trained on 18 Disjoint Live-3D Games)

Evaluated in exact fixed-point against Dolphin 3× HD ground truth across 6 unseen games (*Mario Kart: Double Dash!!*, *Wind Waker*, *Metroid Prime*, *Pikmin 2*, *Sonic Heroes*, *Super Mario Sunshine*):

| Input | Algorithm | PSNR-RGB | PSNR-Y | SSIM-RGB | SSIM-Y | JAG Ratio | Edge-PSNR-Y | Halo |
|---|---|---|---|---|---|---|---|---|
| `gc_ycbcr422` | Wave I (`ultra` / FXAA-lite) | 27.73 dB | 28.62 dB | 0.9045 | 0.9181 | 0.8420 | 19.10 dB | 0.0475 |
| `gc_ycbcr422` | W2 T1 (`MuLUT`) | 29.81 dB | 30.92 dB | 0.9299 | 0.9444 | 0.6611 | 21.52 dB | 0.0102 |
| `gc_ycbcr422` | W2 T2 (`FSR-EASU`) | 29.82 dB | 30.94 dB | 0.9300 | 0.9434 | 0.6514 | 21.60 dB | 0.0059 |
| `gc_ycbcr422` | **B1 (`RAISR m=0`, implemented)** | **29.93 dB (`+2.20`)** | **31.08 dB (`+2.45`)** | **0.9314** | **0.9451** | **0.6565 (`-22.0 %`)** | **21.71 dB (`+2.61`)** | **0.0071 (`-85 %`)** |
| `gc_rgb565_bayer` | Wave I (`ultra` / FXAA-lite) | 26.91 dB | 28.00 dB | 0.8972 | 0.9135 | 0.9094 | 18.98 dB | 0.0417 |
| `gc_rgb565_bayer` | W2 T2 (`FSR-EASU`) | 28.65 dB | 30.00 dB | 0.9037 | 0.9303 | 0.6965 | 21.50 dB | 0.0052 |
| `gc_rgb565_bayer` | **B1 (`RAISR m=0`, implemented)** | **28.76 dB (`+1.85`)** | **30.16 dB (`+2.16`)** | **0.9076** | **0.9346** | **0.7178 (`-21.1 %`)** | **21.61 dB (`+2.63`)** | **0.0062 (`-85 %`)** |

### Real-Game 1440p 10-Bit TMDS RTL Verification (`PIC_DELAY = 70`)

| Game (480p → 1920×1440) | `SHARP` (RGB / Y) | **Wave II `RAISR` (RGB / Y)** | Gain (`ΔY` / `ΔRGB`) | Alignment |
|---|---|---|---|---|
| *Mario Kart: Double Dash!!* | 25.58 dB / 27.83 dB | **26.54 dB / 29.05 dB** | **`+1.23 dB Y`** / `+0.96 dB RGB` | `(1, 0)` (identical for `SHARP` & `RAISR`) |
| *The Wind Waker* | 28.13 dB / 30.81 dB | **30.07 dB / 33.58 dB** | **`+2.76 dB Y`** / `+1.94 dB RGB` | **`(0, 0)` exact** |

## 7 One-Click Presets

Accessible from **OSD Page 2 `[2/2]` → `PRESET`** (press **`L` / `R` / `Z`** to toggle pages) or instantaneously over **USB-C WebSerial** (`tools/opencube-ui.html`, UART `q1..q7`). Any manual image tweak automatically switches back to `CUSTOM` (`0`). Values below match `src/menu.v` verbatim:

| ID / UART | OSD Name | `EDGES` | `SCAN` | `MASK` | `COLOR` (3D LUT) | `ZOOM` | Description |
|---|---|---|---|---|---|---|---|
| `0` | `< CUSTOM >` | manual | manual | manual | manual | manual | User-customized combination |
| `1` / `q1` | `< HD PURE>` | `SHARP` | `OFF` | `OFF` | `OFF` | `FIT` | Raw square-pixel digital image, zero filtering |
| `2` / `q2` | `<HD ULTRA>` | `ULTRA` (RAISR) | `OFF` | `OFF` | `VIVID` | `FIT` | Wave II 12-tap RAISR + 2D Bayer de-dither + `VIVID` 3D LUT + TPDF |
| `3` / `q3` | `< CRT PVM>` | `CRISP` | `MED` | `GRILLE` | `CRT 2.4` | `FIT` | Pro Trinitron/PVM look (bloom scanlines + vertical aperture grille) |
| `4` / `q4` | `< CRT TV >` | `SMOOTH` | `LOW` | `SLOT` | `WARM D55` | `FIT` | Warm living-room shadow/slot-mask CRT |
| `5` / `q5` | `< CRT BVM>` | `SHARP` | `HIGH` | `RGB 3PX` | `CRT 2.4` | `FIT` | Sharp broadcast monitor with RGB phosphor triads |
| `6` / `q6` | `< GBP LCD>` | `SHARP` | `OFF` | `LCD GRD` | `GBA/GBP` | `GBP` | Game Boy Player integer crop + LCD grid & handheld palette |
| `7` / `q7` | `<HD RAISR>` | `ULTRA` (RAISR) | `OFF` | `OFF` | `OFF` | `FIT` | Wave II 12-tap RAISR with **neutral color** (`color_prof = 0`) |

All presets default to `DEINT = ELA`, `RANGE = FULL (0–255)`, and `MATRIX = BT.601`.

## Full System Architecture

- **Line-buffered scaler (`< 1 ms` latency, 0 SDRAM):** `15×` `1024×16` `SDPB` (`READ_MODE=1`) banks per half (**30 BSRAMs**, **40 console rows × 720 px** ring buffer — wrap-free `INT 2X` in `480p → 1080p`) with per-bank `OCE` gating and idle-cycle 4-row RAISR read.
- **Dynamic clock switching (`src/pll_cube.v`):** `148.352 MHz` (`54 × 250 / 91`) for 720p (`half=1`) / 1080p and `178.022 MHz` (`54 × 300 / 91`) for 1920×1440 via `3× PLLA + DCS`, with 64-cycle `wake_cnt` stability filter and registered `second_rst` / `locked_r`.
- **Image pipeline (`src/pre_filter.v`, `src/enlarge.v`, `src/raisr_3x.v`, `src/raisr_rom.v`, `src/color_lut3d.v`, `PIC_DELAY = 70`):**
  - **Aspect & Zoom/Crop:** `4:3` and `16:9` widescreen, plus `FIT` / `INT` / `CROP640` / `CROP704` / `GBP`.
  - **54 MHz pre-filter:** 2D Bayer RGB565 de-dithering + isotropic 2D CAS (`cas_en` active only in `CRISP` to prevent pre-ringing before RAISR).
  - **Edges & SR:** `SHARP`, `SMOOTH`, `CRISP` (4-tap clamped Catmull-Rom + luma-guided chroma snap), and **`ULTRA` (Wave II 12-tap RAISR + `[min4, max4]` anti-ringing)**.
  - **Deinterlacing (`480i` / `576i`):** Bob or 0-latency 5-direction virtual-midline ELA.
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

### Gowin EDA V1.9.11.03 Education (`GW5A-LV25MG121NC1/I0`, Wave II `PIC_DELAY = 70`, exact same RTL for Rev A & Rev B)

Constrained by `src/cube.sdc` (`clk = 178.017 MHz`, `clk54 = 53.999 MHz`):

| Metric | Rev A | Rev B |
|---|---|---|
| **Max frequency `clk`** *(target `178.017 MHz`)* | **`178.055 MHz`** (`TNS = 0.000`) | **`179.503 MHz`** (`TNS = 0.000`) |
| **Max frequency `clk54`** *(target `53.999 MHz`)* | **`71.739 MHz`** (`TNS = 0.000`) | **`78.138 MHz`** (`TNS = 0.000`) |
| **Timing violations (Setup / Hold)** | **`0 / 0`** | **`0 / 0`** |
| **Total Power** | **`505.919 mW`** | **`505.919 mW`** |
| **BSRAM** *(18 Kb blocks)* | **`56 / 56` (`100 %`)** (`39 SDPB + 5 pROM + 12 pROMX9`) | **`56 / 56` (`100 %`)** (`39 SDPB + 5 pROM + 12 pROMX9`) |
| **DSP** | **`26.5 / 28` (`95 %`)** (`25 MULT12X12 + 1 MULTADDALU12X12 + 13 MULTALU27X18`) | **`26.5 / 28` (`95 %`)** (`25 MULT12X12 + 1 MULTADDALU12X12 + 13 MULTALU27X18`) |
| **Logic** | `15,066 / 23,040` (`66 %`) · **`RAM16 = 0`** | `15,476 / 23,040` (`68 %`) · `RAM16 = 45` |
| **Registers** | `16,188 / 23,280` (`70 %`) (`16,167 Logic + 21 I/O`) | `15,439 / 23,280` (`67 %`) (`15,418 Logic + 21 I/O`) |
| **CLS** | `10,988 / 11,520` (`96 %`) | `10,909 / 11,520` (`95 %`) |

### Docker Simulation Suite (`tools/test.sh` + `prim_sim.v`: `1,243 ok / 0 BAD`)

- **HDMI test picture, Auto Game Mode & SPD** (`bench`): **18/18 ok**.
- **2-page OSD, Joybus, `HD RAISR` preset, toast HUD & `menu_view`** (`bench_menu`): **49/49 ok**.
- **SPI NOR Flash ping-pong & CRC/power-loss recovery** (`bench_flash`): **6/6 ok**.
- **USB-C UART bridge & live setters** (`bench_uart`): **17/17 ok**.
- **Zero-wire `gc_synth → cube` lock & 48/32 kHz audio** (`bench_synth`): **4/4 ok**.
- **Console → screen** (`720p`, `1080p`, `1440p` × 6 modes + `smooth` + 8 live mode changes): **394/394 ok**.
- **Wave D** (`16:9`, ACR `~1000 Hz`, `CRISP`, `ELA`, scanlines, `TV Limited`, `BARS`/`GRID`, pause recovery, live `1080p → 720p`): **179/179 ok**.
- **Wave E** (`240p` 262-line, `32 kHz`, `ALLM 0x81`, `MASK`, `PLUGE`, `CHECK`): **105/105 ok**.
- **Wave F** (`720p`/`1440p` `240p262`, `SLOT`/`SHADOW`, `720p`/`TV` `PLUGE`, `DVI`, `1-BCLK` I2S, live `48↔32 kHz` switch): **147/147 ok**.
- **Wave G** (`BT.709`, `RGB 3PX`, `LCD GRID`, `color_lut` 1/5/7, `INT`/`CROP640`/`GBP` zoom): **162/162 ok**.
- **Wave H Audio Pro** (`SWAP`, `MONO`, `MUTE`, `+6 dB`, `-6 dB`): **80/80 ok**.
- **Wave I / II** (`INT 2X` 40-row wrap-free, `1080p_ultra`, `1440p_ultra`, `1080p_ultra_vivid` with Wave II RAISR + 12-bit 3D LUT): **74/74 ok**.
- **Gowin primitive models (`prim_sim.v`)**: **8/8 ok** (`bench_pll`, `bench_pll_cube` `148.37 / 178.00 / 148.37 MHz`, `bench_top` `3000/3000`, `bench_top_cube` `3000/3000` in 1080p & 1440p, `top_selftest` GW5A elaboration).
- **Real-game 1440p TMDS RTL verification** (*mkdd*, *ww*, `sharp` & `ultra/RAISR`): **4/4 ok** (`1,247 ok / 0 BAD` combined).
- **12-game Wave II compatibility matrix** (`test/check.py --real` across `480p`/`480i`/`576p`/`576i` × `720p`/`1080p`/`1440p`): **[12/12 PASS (`207/207` checks)](docs/COMPATIBILITY.md)**.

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
| 1920×1440 (4:3) | ~1.78 Gbit/s | implemented & passes simulation + Gowin STA (**`178.055 / 179.503 MHz`** vs `178.017 MHz`, `TNS = 0.000`) |
| 2560×1440 | ~2.42 Gbit/s | not possible without an external HDMI TX (e.g., MS7210) |

## Hardware for Bring-Up

- Sipeed Tang Primer 25K with its Dock (Rev A or Rev B — both pass timing closure from the exact same RTL)
- Sipeed PMOD DVI module on the connector defined in [src/primer25k.cst](src/primer25k.cst)

> **Important pin warning:** `src/cube_room.cst` currently maps `clk54` to pin **`E2`** (the Tang Primer 25K Dock's onboard **50 MHz** oscillator) purely for timing and area measurement. Before wiring a real GameCube, move `clk54` to a free **`GCLKT` / `PLL_T_IN`** pin (e.g. `C11` on PMOD 1 or `E11` on PMOD 2) alongside the console digital AV, audio, Joybus, UART, and Flash pins.

## Build & Test

With [GOWIN EDA Education](https://www.gowinsemi.com/en/support/download_eda/):

```sh
gw_sh tools/gowin.tcl A          # or B, test picture only
gw_sh tools/gowin_cube.tcl A     # or B, full Wave II design (timing & resource audit)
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
| `src/cube.v`, `src/top_cube.v`, `src/pll_cube.v` | Top-level integration (`PIC_DELAY = 70`), `3× PLLA + DCS` clock switching |
| `src/cube_port.v`, `src/formats.v` | GameCube digital video port decoder & HDMI/CVT-RB timing tables |
| `src/pre_filter.v`, `src/line_buf.v`, `src/enlarge.v` | 54 MHz Bayer de-dither / gated 2D CAS, 40-row `SDPB` ring buffer, scaler & ELA |
| `src/raisr_3x.v`, `src/raisr_rom.v`, `tools/raisr_rom.py` | Wave II 12-tap learned RAISR upscaler, `6× sdpb16_delay`, `3× 512×36` weight ROM & generator |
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
