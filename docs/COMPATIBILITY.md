# Multi-Game Compatibility Report (Wave III RAISR 16-Tap D4 RTL Validation)

**`12 / 12` real GameCube titles PASS (`207 ok / 0 BAD`)** across every native progressive and interlaced video mode (**`480p`**, **`480i`**, **`576p`**, **`576i`**) and all three HDMI output resolutions (**`720p`**, **`1080p`**, **`1440p`**).

Each frame was captured at native `1×` resolution, encoded into a cycle-accurate GameCube Digital AV port stream (`test/modes.py`), run through the **complete final Wave III Verilator RTL** (`cube_port.v → pre_filter.v (C3_pre) → line_buf.v → enlarge.v → raisr_3x.v / raisr_rom.v (16-tap D4) → color_lut3d.v → menu_view.v → hdmi_tx.v`, `PIC_DELAY = 67`), checked against HDMI/TMDS rules (`test/check.py --real`: sync widths, line/frame counts, blanking placement, AVI/SPD InfoFrames, Data Island ECC/sums/parity, audio sample continuity, CTS/N, IEC-60958 channel status, and DC balance), and decoded back straight from the **10-bit TMDS wire output**.

## Animated Showcase (Decoded 10-Bit TMDS)

![OpenCubeHDMI 12-game showcase](games-showcase.gif)

## Full Compatibility Matrix

![OpenCubeHDMI 12-game validation grid](games-compatibility.png)

| # | Game | Region | Console Mode | HDMI Output | Active Mode / Filters | Lock Drift | `check.py --real` | Status |
|---|---|---|---|---|---|---|---|---|
| 1 | *Mario Kart: Double Dash!!* | PAL | `480p` (60 Hz) | `1920×1080` | `HD ULTRA` (`RAISR + VIVID`) | ≤ 3 clk, 0 corr. | `17 ok / 0 bad` | **PASS** |
| 2 | *Zelda: The Wind Waker* | PAL | `480p` (60 Hz) | `1920×1080` | `CRT PVM` (`+crisp +scan=2 +mask=1 +color=1`) | ≤ 3 clk, 0 corr. | `17 ok / 0 bad` | **PASS** |
| 3 | *Super Mario Sunshine* | PAL | `480i` (60 Hz) | `1920×1440` | `3-dir ELA + RAISR` (`+ela +ultra +color=6`) | ≤ 2 clk, 0 corr. | `17 ok / 0 bad` | **PASS** |
| 4 | *Luigi's Mansion* | PAL 50 | `576i` (50 Hz) | `1920×1080` | `CRT TV` (`+ela +smooth +scan=1 +mask=2 +color=3`) | ≤ 3 clk, 1 corr. | `17 ok / 0 bad` | **PASS** |
| 5 | *Metroid Prime* | PAL | `480p` (60 Hz) | `1920×1440` | `HD ULTRA` (`RAISR + VIVID`) | ≤ 3 clk, 0 corr. | `17 ok / 0 bad` | **PASS** |
| 6 | *Star Fox Adventures* | PAL | `480p` (60 Hz) | `1920×1080` | `16:9 WIDE + RAISR` (`+wide +ultra +color=6`) | ≤ 3 clk, 0 corr. | `17 ok / 0 bad` | **PASS** |
| 7 | *Pikmin 2* | PAL | `480p` (60 Hz) | `1280×720` | `HD ULTRA` (`RAISR + VIVID`) | ≤ 4 clk, 0 corr. | `18 ok / 0 bad` | **PASS** |
| 8 | *Sonic Heroes* | PAL | `480p` (60 Hz) | `1280×720` | `HD CRISP` (`CAS + VIVID`) | ≤ 4 clk, 0 corr. | `18 ok / 0 bad` | **PASS** |
| 9 | *Mario Party 5* | PAL | `480p` (60 Hz) | `1920×1080` | `INT 2X + CRISP` (`+zoom=1 +crisp`) | ≤ 3 clk, 0 corr. | `17 ok / 0 bad` | **PASS** |
| 10 | *Pokémon Colosseum* | PAL | `480i` (60 Hz) | `1280×720` | `3-dir ELA + RAISR` (`+ela +ultra +color=6`) | ≤ 3 clk, 0 corr. | `18 ok / 0 bad` | **PASS** |
| 11 | *Tales of Symphonia* | PAL FR | `576i` (50 Hz) | `1920×1080` | `CRT PVM` (`+ela +crisp +scan=2 +mask=1 +color=1`) | ≤ 3 clk, 1 corr. | `17 ok / 0 bad` | **PASS** |
| 12 | *Final Fantasy: Crystal Chronicles* | PAL 50 | `576p` (50 Hz) | `1920×1440` | `HD ULTRA` (`RAISR + VIVID`) | ≤ 5 clk, 2 corr. | `17 ok / 0 bad` | **PASS** |

## Coverage Summary

- **Input modes:** `480p` (7), `480i` (2), `576i` (2), `576p` (1) — plus `240p`, `240p262`, and `288p` covered by `tools/test.sh`.
- **Output resolutions:** `720p` (`half=1`, 3 games), `1080p` (6 games), `1440p` (`fast_clk=1`, 3 games spanning `480p`, `480i`, and `576p`).
- **Features exercised simultaneously:** `pre_filter.v` (`C3_pre` checkerboard Bayer de-dither + cosited chroma de-stripe + gated 2D CAS), 40-row `line_buf.v` (idle-cycle 4-row read), luma-guided chroma snap, **Wave III `raisr_3x.v` + `raisr_rom.v` (`16-tap D4-folded 8-phase RAISR`)**, `color_lut3d.v` (`VIVID`, `CRT 2.4`, `WARM D55`), TPDF `12→8`-bit dithering, `3-dir ELA` deinterlacing, `CRT` scanlines & phosphor masks (`GRILLE`, `SLOT`), `16:9` widescreen AVI InfoFrame (`Star Fox Adventures`), and `INT 2X` exact integer framing (`Mario Party 5`).
- **Result:** **`207 ok / 0 BAD`** (`12/12 PASS`, re-verified on `acd9746`). The current circuit passes the whole `tools/test.sh` (`1,267 ok / 0 BAD` with `prim_sim.v`) and closes GW5A-25 **Rev A (`178.075 MHz`, board `178.258 MHz`)** and **Rev B (`187.485 MHz`)** timing with **`TNS = 0.000`** (`56/56 BSRAM`, `26.5/28 DSP`, `RAM16 = 0` on Rev A).

> **Reminder:** Everything above is verified in Verilator simulation and Gowin STA only; real hardware validation on a Tang Primer 25K Dock + GameCube is still pending.
