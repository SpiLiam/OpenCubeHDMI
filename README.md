# OpenCubeHDMI

720p, 1080p and 1920×1440 HDMI output **with sound** for the GameCube, on a Gowin GW5A-25 FPGA. [Version française](LISEZMOI.md)

> **Early work. Nothing here has run on a real board or with a real console yet.**
> Everything below is checked in simulation and by the Gowin tool only. Do not buy parts or solder anything on the strength of it.

![The test picture](docs/test-picture.png)

### One-Click Presets & OSD Showcase (Real-Game Verilator 1080p TMDS)

Simulated from native `1×` (`720×480`) captures of *Mario Kart: Double Dash!!* (pure gameplay) and *The Wind Waker* through the full FPGA pipeline — **[full visual report & 4× comparisons (`docs/PRESETS.md`)](docs/PRESETS.md)**:

| One-Click Presets (`HD PURE` → `CRT BVM`) with 4× Loupe | Live OSD Tour (`PRESET < CRT PVM >`) |
|---|---|
| ![Presets demo](docs/presets-demo.gif) | ![OSD tour](docs/osd-tour.gif) |

### On-Screen Menu (Simulation)

Rendered directly from `src/menu_view.v`, `src/menu_text.v`, and `src/cube.v` blending over the simulated `480p → 1080p` frame:

| Page 1 — Picture & Output | Page 2 — Color, Zoom, Audio Pro & Flash |
|---|---|
| ![OSD Page 1](docs/osd-page1.png) | ![OSD Page 2](docs/osd-page2.png) |
| **15 s Resolution Confirmation** | **2 s Mode-Change Toast HUD** |
| ![OSD Confirm](docs/osd-confirm.png) | ![OSD Toast](docs/osd-toast.png) |

## Why

The usual open-source HDMI mods for the GameCube output the console's own picture, up to 480p, and the television enlarges it. OpenCubeHDMI enlarges it inside the FPGA with sub-millisecond latency (no external SDRAM needed for line-buffered scaling), supporting **720p, 1080p and 1920×1440 (4:3)** with dynamic clock switching (`3× PLLA + DCS`), 1D color LUTs, Audio Pro DSP, a 2-page on-screen menu, SPI NOR Flash persistence, USB-C WebSerial control, and a zero-wire TV self-test generator.

## State

| Step | State |
|---|---|
| HDMI transmitter (720p / 1080p / 1440p CVT-RB `+H/-V`, 50 & 60 Hz, Auto Game Mode, SPD `0x83`, HDMI 2.1 ALLM `0x81`, GCP `AVMUTE`, DVI mode, 32/48 kHz atomic Audio Pro) | works in simulation |
| Read the GameCube digital port: 480p, 480i, 240p (263 & 262 lines, GBI/Swiss), and at 50 Hz 576p, 576i, 288p (312/313 lines) | works in simulation |
| Upscaling in step with the console: **4:3 & 16:9**, `SHARP` / `SMOOTH` / `CRISP`, **0-latency 5-dir ELA**, **bloom CRT scanlines & 6 masks** (`OFF` / `GRILLE` / `SLOT` / `SHADOW` / `RGB 3PX` / `LCD GRID`), **8 1D color LUTs**, **5 zoom/crop modes** (incl. `GBP`), **9-bit `BT.601` / `BT.709` Full / TV Limited**, **RGB565 dither coring**, `BARS` / `GRID` / `PLUGE` / `CHECK` | works in simulation |
| Translucent **2-page 14-row** GameCube-styled OSD (20 settings + 2 s mode-change toast HUD + live `AUD:48/32/NO` & stereo VU bars + per-mode auto-profiles + 15 s auto-revert + 30 s auto-hide), self-calibrating Joybus (`L+R+X+Y` open/close, `L+R+X+Y+D-pad` hotkeys, `0x41` Origin stick calibration, `S2` boot / `L+R+X+Y+Start` 3 s factory reset) | works in simulation |
| Persistent settings in 8 MB SPI NOR Flash (`src/flash_cfg.v`, ping-pong 4 KB sectors `0x7FE000`/`0x7FF000`, CRC-16-CCITT, commit sentinel `0x5A`), USB-C UART telemetry/control (`src/uart_bridge.v` + `tools/opencube-ui.html`), and zero-wire TV self-test (`src/gc_synth.v` + `src/pll_self.v` + `src/top_selftest.v`) | works in simulation |
| Dynamic `148.352 MHz` ↔ `178.022 MHz` clock switching (`3× PLLA + DCS`) | works with Gowin models |
| Test on a Sipeed Tang Primer 25K Dock | waiting for the board |
| Assign final console / audio / Joybus pins and connect a real GameCube | to do |
| Flicker-free 3D motion-adaptive 480i (optional SDRAM) | to do |

### Features & Architecture

- **Line-buffered scaler (`< 1 ms` latency, no SDRAM):** `12×` `1024×16` `SDPB` (`READ_MODE=1`) banks per half (**24 BSRAMs** total, 32 console rows × 720 px ring buffer) with per-bank `OCE` output-register gating for lower dynamic power and `syn_srlstyle = "registers"` cutting Rev B `RAM16` from `28` to `2`.
- **Dynamic clock switching:** `pll_cube.v` drives `148.352 MHz` (`54 × 250 / 91`) for 720p (`half=1`) / 1080p and `178.022 MHz` (`54 × 300 / 91`) for 1920×1440 via `3× PLLA + DCS`, with a 64-cycle `wake_cnt` stability filter and registered `second_rst` / `locked_r`.
- **Image processing (`src/enlarge.v`, `src/color_lut.v`, `PICTURE_DELAY = 39`):**
  - **Aspect & Zoom/Crop:** `4:3` and `16:9` widescreen (edge-to-edge on 720p / 1080p), plus **`FIT` / `INT` / `CROP640` / `CROP704` / `GBP`** (`240×160` integer scaling).
  - **Edges:** `SHARP`, `SMOOTH`, and **`CRISP`** (4-tap Catmull-Rom chroma + halo-free adaptive CAS luma with **RGB565 Bayer dither coring**).
  - **Deinterlacing (`480i` / `576i`):** Bob or **0-latency 5-direction virtual-midline ELA**.
  - **Colour matrix & 1D LUTs:** selectable **9-bit `BT.601` / `BT.709`**, **Full `0–255`** or **TV Limited `16–235`** (pillarbox black at `16`), and 3× `2048×8` `pROM` LUTs offering **`OFF` / `CRT 2.4` / `JP 9300K` / `WARM D55` / `GBA/GBP` / `BOOST` / `VIVID` / `DMG`**.
  - **CRT scanlines & phosphor masks:** phase-locked raised-cosine profile (`OFF` / `LOW` / `MED` / `HIGH`) with **bloom preservation** on bright areas, plus 0-DSP/0-BSRAM **`OFF` / `GRILLE` / `SLOT` / `SHADOW` / `RGB 3PX` / `LCD GRID`** masks.
  - **Built-in calibration patterns:** `BARS`, `GRID`, `PLUGE` (fixed 720p/1080p/1440p & Full/TV levels), and `CHECK`, usable even without a console signal.
- **HDMI 1.4b / 2.1 & Audio Pro (`src/hdmi_tx.v`, `src/cube_sound.v`):**
  - **4-bank audio FIFO**, **atomic 32 kHz / 48 kHz switching with hysteresis** (`N = 4096 / 6144`, dynamic IEC-60958 channel-status bits, `aud_flush`), exact **~1000 Hz ACR** (`CTS ≈ 74176 / 148352 / 178022`), pause watchdog, and selectable **0-BCLK GC / 1-BCLK Philips I2S**.
  - **Audio Pro DSP:** channel routing (**`STEREO` / `SWAP` / `MONO` / `MUTE`** with pop-free ramp), digital gain **`-12..+12 dB`** on 1 time-multiplexed DSP multiplier (**bit-exact `0 dB` bypass**), soft-clipper (knee `±24576`), and pipelined leaky peak stereo **VU + clip** telemetry.
  - **InfoFrames & sync:** **AVI Auto Game Mode & Underscan** (`PB1=0x12`, `PB3=0x88/0x84`, `PB5=0x30`, explicit `BT.601`/`BT.709` `PB2`), **SPD `0x83`** (`OpenCube` / `OpenCubeHDMI` / `Game`), **HDMI 2.1 ALLM `0x81`** (with explicit exit clear), **GCP `0x03` `AVMUTE`**, CVT-RB `+H/-V` polarity on 1440p, and DVI mode (0 Data Islands).
- **2-page OSD, Flash, UART & Zero-Wire Self-Test (`src/menu.v`, `src/menu_view.v`, `src/pad.v`, `src/flash_cfg.v`, `src/uart_bridge.v`, `src/gc_synth.v`):**
  - **2-page 14-row** translucent overlay fitting in the same single `menu_text` + `menu_font` BSRAM pair (`DELAY = 39`):
    - **Page 1:** `SCREEN`, `ASPECT`, `EDGES`, `SCAN`, `MASK`, `DEINT`, `RANGE`, `HDMI`, `TEST`, `OK`.
    - **Page 2:** `PRESET` (`CUSTOM` / `HD PURE` / `HD CRISP` / `CRT PVM` / `CRT TV` / `CRT BVM` / `GBP LCD`), `COLOR`, `ZOOM`, `MATRIX`, `AUDIO`, `GAIN`, `I2S`, `AUTO PROF`, `SAVE`, `DEFAULTS`.
    - Live `LOCK`/`PAD`/`AUD:48/32/NO` + stereo VU bargraph glyphs, **2 s mode-change toast HUD** (armed after initial lock), 3 cached **auto-profiles** (`480p/576p`, `480i/576i`, `240p/288p`), frozen atomic `prev_cfg` CDC snapshot, 15 s auto-revert, and 30 s auto-hide.
  - **GCVideo-safe Joybus:** **`L+R+X+Y` 1 s** open/close and **`L+R+X+Y+D-pad`** quick hotkeys (no conflict with Melee / F-Zero GX / Swiss IGR `L+R+Z`), **`L`/`R`/`Z`** page toggle inside OSD, **`0x41` Origin** stick-drift auto-calibration, ±25 % skew tolerance, 4-sample EMI deglitch, disconnect watchdog, and **`S2` at boot / `L+R+X+Y+Start` 3 s** factory reset.
  - **8 MB SPI NOR Flash (`flash_cfg.v`):** dual 4 KB ping-pong sectors (`0x7FE000` / `0x7FF000`), 16-byte append-only log (magic `0xC5`, `{ver, gen}`, 80-bit payload, CRC-16-CCITT, commit sentinel `0x5A`), fast-abort on `0xFF` at boot (`< 20 µs` when empty/unconnected).
  - **USB-C UART bridge & WebSerial UI (`uart_bridge.v`, `tools/opencube-ui.html`):** 115200 8N1 `?` 69-byte status dump (incl. `Q<preset>`), 2-char live setters (`q1..q6` one-click presets), `s` Flash save, `X` factory reset, zero-dependency Chrome/Edge WebSerial UI.
  - **Zero-wire real-TV self-test (`gc_synth.v`, `pll_self.v`, `top_selftest.v`):** `50 MHz × 27 / 25 = 54.000 MHz` (0 ppm) feeding synthetic `480p`/`240p`/`480i`/`240p262` + exact mod-3375 48/32 kHz audio NCO.

### Verified Numbers

**Gowin EDA V1.9.11.03 Education (`GW5A-LV25MG121NC1/I0`, `cube.sdc` constrained to `178.017 MHz`):**

| Metric | Rev A | Rev B |
|---|---|---|
| **Max frequency `clk`** *(target `178.017 MHz`)* | **`178.751 MHz`** (`TNS = 0.000`) | **`179.121 MHz`** (`TNS = 0.000`) |
| **Max frequency `clk54`** *(target `53.999 MHz`)* | **`109.182 MHz`** | **`108.236 MHz`** |
| **Timing violations (Setup / Hold)** | **`0`** (`TNS = 0.000`) | **`0`** (`TNS = 0.000`) |
| **Total Power** | **`303.504 mW`** | **`303.528 mW`** |
| **BSRAM** *(18 Kb blocks)* | **`29 / 56` (`52 %`)** (`24 SDPB + 5 pROM`, `gowin_add_SDPB = 0`) | **`29 / 56` (`52 %`)** (`24 SDPB + 5 pROM`, `gowin_add_SDPB = 0`) |
| **DSP** | **`8.5 / 28` (`31 %`)** | **`8.5 / 28` (`31 %`)** |
| **Logic / Registers** | `8,049 / 23,040` (`35 %`) · `8,330 / 23,280` (`36 %`) · `RAM16 = 0` | `8,140 / 23,040` (`36 %`) · `8,313 / 23,280` (`36 %`) · `RAM16 = 2` |

**Docker simulation suite (`tools/test.sh`, `1,162` `ok`, `0` `BAD`):**

- **HDMI test picture, Auto Game Mode & SPD** (`bench`): OK (`PB1=0x12`, `PB3=0x88`, `PB5=0x30`, SPD `0x83`).
- **2-page OSD, Joybus & toast HUD** (`bench_menu`): **46/46 checks OK**.
- **SPI NOR Flash ping-pong & CRC/power-loss recovery** (`bench_flash`): **6/6 checks OK**.
- **USB-C UART bridge & live setters** (`bench_uart`): **14/14 checks OK**.
- **Zero-wire `gc_synth → cube` lock & 48/32 kHz audio** (`bench_synth`): **4/4 checks OK**.
- **Console → screen** (`720p`, `1080p`, `1440p` × 6 modes + `smooth` + live mode changes): **394/394 checks OK**.
- **Wave D stress tests** (`16:9`, ACR `~1000 Hz`, `CRISP`, `ELA`, scanlines, `TV Limited`, `BARS`/`GRID`, pause recovery, live `1080p → 720p`): **179/179 checks OK**.
- **Wave E tests** (`240p` 262-line, `32 kHz`, `ALLM 0x81`, `MASK`, `PLUGE`, `CHECK`): **105/105 checks OK**.
- **Wave F hardening tests** (`720p`/`1440p` `240p262`, `SLOT`/`SHADOW` masks, `720p`/`TV` `PLUGE`, `DVI`, `1-BCLK` I2S, live `48↔32 kHz` switch): **147/147 checks OK**.
- **Wave G ultimate image tests** (`BT.709`, `RGB 3PX`, `LCD GRID`, `color_lut` 1/5/7, `INT`/`CROP640`/`GBP` zoom): **162/162 checks OK**.
- **Wave H Audio Pro tests** (`SWAP`, `MONO`, `MUTE`, `+6 dB`, `-6 dB`): **80/80 checks OK**.
- **Gowin primitive models** (`prim_sim.v`): `bench_pll`, `bench_pll_cube` (`148.37 / 178.00 / 148.37 MHz`), `bench_top` (`3000/3000`), `bench_top_cube` (`3000/3000` in 1080p & 1440p), and `top_selftest` GW5A elaboration (`ok` with `-s GSR -s top_selftest`).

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
| 1920×1440 (4:3) | ~1.78 Gbit/s | implemented & passes simulation + Gowin (`189.5 / 182.9 MHz` vs `178.0 MHz`) |
| 2560×1440 | ~2.42 Gbit/s | not possible without an external HDMI TX (e.g., MS7210) |

## Hardware for the test

- Sipeed Tang Primer 25K with its Dock
- Sipeed PMOD DVI module, on the connector whose pins are in [src/primer25k.cst](src/primer25k.cst)

> **Important pin warning:** `src/cube_room.cst` currently maps `clk54` to pin **`E2`** (the Tang Primer 25K Dock's onboard **50 MHz** oscillator) purely for timing and area measurement. Before wiring a real GameCube, `clk54` must be moved to a free **`GCLKT` / `PLL_T_IN`** pin (e.g. `C11` on PMOD 1 or `E11` on PMOD 2) alongside the console digital AV, audio, Joybus, UART, and Flash pins.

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
