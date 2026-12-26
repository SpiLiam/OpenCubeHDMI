# OpenCubeHDMI

1080p60 HDMI output **with sound** for the GameCube, on a Gowin GW5A-25 FPGA. [Version française](LISEZMOI.md)

> **Early work. Nothing here has run on a real board or with a real console yet.**
> Everything below is checked in simulation and by the Gowin tool only. Do not buy parts or solder anything on the strength of it.

![The test picture](docs/test-picture.png)

## Why

The usual open-source HDMI mods for the GameCube output the console's own picture, up to 480p, and the television enlarges it. The plan here is to enlarge it inside the console, with a chip fast enough for 1080p.

## State

| Step | State |
|---|---|
| HDMI 1080p transmitter, 50 and 60 Hz, with 48 kHz sound | works in simulation |
| Test on a Sipeed Tang Primer 25K | waiting for the board |
| Read the picture and sound of the GameCube digital port: 480p, 480i, 240p, and at 50 Hz 576p, 576i, 288p | works in simulation |
| Enlarge all of them to 1080p, in step with the console | works in simulation |
| Choose the pins and connect a real console | to do |
| Flicker-free 480i (needs a memory chip), board to fit in the console | to do |

What was checked:

- The signal is read back by a separate decoder ([test/check.py](test/check.py)): timing, picture, balance of ones and zeros, correction codes, every sound sample.
- The whole design runs with Gowin's own models of the clock block and serial outputs.
- A simulated console ([test/console.py](test/console.py)) sends pictures and sound in the six modes as the real port should, and changes mode along the way. The screen side is compared with a picture worked out separately: every point is right, within 1.3 % of rounding, and no sound sample is lost.
- Gowin tool V1.9.11.03 Education, for the whole chip: 180 MHz (chip revision A) and 175 MHz (revision B), 148.4 needed. It uses about 6 % of the logic and 58 % of the memory.

How it works: each point is doubled in width (720 to 1440). In height, for 480 rows, 9 lines are made from 4 rows and only 3 of them are a mix, so the picture stays sharp. The screen's clock is made from the console's 54 MHz (× 250 / 91), so in 480p and 480i both pictures last exactly as long: standard 1080p at 59.94 Hz, no skipped picture, and less than 1 ms of delay.

The other modes do not last a whole number of standard lines. The screen's clock stays the same, but the invisible border changes a little, and a few invisible lines last one clock more, so that the two pictures never drift apart:

| Console | Pictures a second | Total size, border included | Standard |
|---|---|---|---|
| 576p, 576i | 50.00 | 2635 × 1126 | 2640 × 1125 |
| 240p | 59.83 | 2216 × 1119 | 2200 × 1125 |
| 288p | 50.08 | 2652 × 1117 | 2640 × 1125 |

The visible part is always 1920 × 1080. Most screens should accept these small differences; only real ones will tell.

480i and 576i send every other row, 60 or 50 times a second. Each of these fields is enlarged by itself, at its true height, so nothing has to wait for the next one. Fine details still flicker as they do on any simple converter; removing that takes a memory chip.

Known doubts: in 576i, which field is the upper one comes from the timing tables of libogc2, and must be confirmed on a real console. Also, these clocks use decimal settings, which the Gowin speed report ignores. In the test picture the multiplier is 14.875. The spare version (`whole`) uses 15 instead: 150 MHz, 1 % fast, which is outside the HDMI tolerance of 0.5 %.

## Beyond 1080p

Calculated, not tried. The chip's data sheet allows up to 2.0 Gbit/s on each output pair.

| Picture, 60 Hz | On each pair | With this chip alone |
|---|---|---|
| 1920×1080 | 1.49 Gbit/s | yes, the current goal |
| 1920×1440 (4:3) | about 1.78 Gbit/s | possible on paper |
| 2560×1440 | about 2.42 Gbit/s | no |

- **1920×1440** suits a console whose picture is mostly 4:3: 1440 is exactly 3 × 480, so every line is simply tripled, where 1080p needs some smoothing (× 2.25). It is not a standard television mode, so many screens may refuse it. The logic would have to reach about 178 MHz; today it reaches 175 to 180 MHz.
- **2560×1440** needs a separate HDMI transmitter chip, such as the MS7210, and a custom board. We have not found its official documentation, but a public [Linux driver](https://github.com/avmwww/ms7210-linux-driver) shows how it is set up.

Neither adds detail: the console still draws 480 lines. 1080p comes first; the enlarging step is planned with an adjustable size, so that 1920×1440 can be tried later on the same board.

## Hardware for the test

- Sipeed Tang Primer 25K with its dock
- Sipeed PMOD DVI module, on the connector whose pins are in [src/primer25k.cst](src/primer25k.cst)

The picture shows colour bars, a sliding square, a grey ramp, one-pixel stripes and a white border on all four sides. A beep goes from left to right. Holding button S1 removes the sound data.

## Build the file for the board

With [GOWIN EDA Education](https://www.gowinsemi.com/en/support/download_eda/), from this folder:

```
gw_sh tools/gowin.tcl A          # or B, the revision of the chip
gw_sh tools/gowin.tcl A whole    # spare version
gw_sh tools/gowin_cube.tcl A     # the whole chip with the console side: speed and room only, no pins yet
```

The file is `build/image1080p_A/impl/pnr/image1080p_A.fs`.

## Run the checks

Only Docker is needed:

```
tools/run.sh test
GOWIN_IDE=/path/to/gowin/IDE tools/run.sh test      # adds the whole design with Gowin's models
OSS_CAD=/path/to/oss-cad-suite tools/run.sh speed   # speed with the open tools
```

`speed` needs [oss-cad-suite](https://github.com/YosysHQ/oss-cad-suite-build) for Linux. The 2026-12-26 build crashes on this chip; 2026-12-22 works.

## Licence

[CERN-OHL-S-2.0](LICENSE): use it, change it, sell it, but publish your changes under the same licence.

An independent project, not linked to or approved by Nintendo. GameCube is a trademark of Nintendo.
