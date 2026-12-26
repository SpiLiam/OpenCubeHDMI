# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
"""What the console sends in each mode, from its own timing tables, and what the screen gets."""
from dataclasses import dataclass


@dataclass
class Mode:
    rows: int           # of a whole picture
    points: int         # a line
    halves: int         # half lines before all starts again
    bytes: int          # a point
    syncs: list         # half line where each vertical sync starts
    sync_halves: int    # how long it lasts
    first_lines: list   # line of the first row, for each field
    first_point: int
    h: int              # clocks a line on the screen
    v: int              # lines a picture
    code: int           # HDMI picture code

    @property
    def fields(self): return len(self.syncs)
    @property
    def size(self): return self.points * self.halves // 2 * self.bytes  # clocks of 54 MHz
    @property
    def remainder(self): return self.size / self.fields * 250 / 91 - self.h * self.v


MODES = {
    "480p": Mode(480, 858, 1050, 2, [0], 12, [36], 122, 2200, 1125, 16),
    "480i": Mode(480, 858, 1050, 4, [0, 525], 6, [18, 281], 119, 2200, 1125, 16),
    "240p": Mode(240, 858, 526, 4, [0], 6, [18], 119, 2216, 1119, 16),
    "576p": Mode(576, 864, 1250, 2, [10], 10, [49], 132, 2635, 1126, 31),
    "576i": Mode(576, 864, 1250, 4, [5, 630], 5, [24, 337], 132, 2635, 1126, 31),
    "288p": Mode(288, 864, 624, 4, [5], 5, [24], 132, 2652, 1117, 31),
}
if __name__ == "__main__":
    for name, m in MODES.items(): print(name, m.size, m.h, m.v, "%.2f" % m.remainder)
