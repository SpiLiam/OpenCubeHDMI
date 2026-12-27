# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
"""What the console sends in each mode, from its own timing tables, and what the screen gets."""
from dataclasses import dataclass


@dataclass
class Resolution:
    index: int
    name: str
    w: int              # active width
    h: int              # active height
    half: int           # 1 when a point lasts two clocks
    back: int           # h_total - h_sync
    sync_w: int         # h_sync_end - h_sync
    v_front: int        # v_sync - v_active
    shape: int          # AVI aspect byte
    target_w: int       # scaled console picture width
    target_h: int       # scaled console picture height
    x_off: int          # horizontal centering offset
    cts: float          # expected CTS for N = 6144
    ratio_num: int      # point_clock / 54MHz = ratio_num / 91


RESOLUTIONS = {
    "720p":  Resolution(0, "720p",  1280,  720, 1, 260, 40, 5, 0x68,  960,  720, 160,  74175.8, 125),
    "1080p": Resolution(1, "1080p", 1920, 1080, 0, 192, 44, 4, 0x68, 1440, 1080, 240, 148351.6, 250),
    "1440p": Resolution(2, "1440p", 1920, 1440, 0,  72, 32, 4, 0x58, 1920, 1440,   0, 178022.0, 300),
}

# (res_name, mode_name) -> (h_total, v_total, lines, stretch)
TOTALS = {
    ("720p",  "480p"): (1650,  750,  0, 1),
    ("720p",  "480i"): (1650,  750,  0, 1),
    ("720p",  "240p"):    (1662,  746,  5, 1),
    ("720p",  "240p262"): (1649,  749, 14, 3),
    ("720p",  "576p"):    (1978,  750,  8, 2),
    ("720p",  "576i"): (1978,  750,  8, 2),
    ("720p",  "288p"): (1954,  758, 11, 1),
    ("1080p", "480p"): (2200, 1125,  0, 1),
    ("1080p", "480i"): (2200, 1125,  0, 1),
    ("1080p", "240p"):    (2216, 1119, 10, 1),
    ("1080p", "240p262"): (2188, 1129, 17, 2),
    ("1080p", "576p"):    (2635, 1126, 23, 1),
    ("1080p", "576i"): (2635, 1126, 23, 1),
    ("1080p", "288p"): (2652, 1117,  2, 1),
    ("1440p", "480p"): (2000, 1485,  0, 1),
    ("1440p", "480i"): (2000, 1485,  0, 1),
    ("1440p", "240p"):    (2016, 1476, 14, 3),
    ("1440p", "240p262"): (2007, 1477,  4, 1),
    ("1440p", "576p"):    (2372, 1501, 23, 3),
    ("1440p", "576i"): (2372, 1501, 23, 3),
    ("1440p", "288p"): (2351, 1512, 15, 2),
}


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
    h: int              # 1080p clocks a line (legacy default)
    v: int              # 1080p lines a picture
    code: int           # 1080p HDMI picture code
    pal: bool

    @property
    def fields(self): return len(self.syncs)
    @property
    def size(self): return self.points * self.halves // 2 * self.bytes  # clocks of 54 MHz
    @property
    def remainder(self): return self.size / self.fields * 250 / 91 - self.h * self.v

    def for_res(self, res_name):
        r = RESOLUTIONS[res_name]
        h, v, lines, stretch = TOTALS[(res_name, self.name)]
        rem = self.size / self.fields * r.ratio_num / 91 - h * v
        code = 0 if res_name == "1440p" else (19 if self.pal else 4) if res_name == "720p" else (31 if self.pal else 16)
        return r, h, v, lines, stretch, rem, code


MODES = {
    "480p": Mode(480, 858, 1050, 2, [0],      12, [36],      122, 2200, 1125, 16, False),
    "480i": Mode(480, 858, 1050, 4, [0, 525],  6, [18, 281], 119, 2200, 1125, 16, False),
    "240p":    Mode(240, 858,  526, 4, [0],       6, [18],      119, 2216, 1119, 16, False),
    "240p262": Mode(240, 858,  524, 4, [0],       6, [18],      119, 2188, 1129, 16, False),
    "576p": Mode(576, 864, 1250, 2, [10],     10, [49],      132, 2635, 1126, 31, True),
    "576i": Mode(576, 864, 1250, 4, [5, 630],  5, [24, 337], 132, 2635, 1126, 31, True),
    "288p": Mode(288, 864,  624, 4, [5],       5, [24],      132, 2652, 1117, 31, True),
}
for _n, _m in MODES.items():
    _m.name = _n

if __name__ == "__main__":
    for res_name in ("720p", "1080p", "1440p"):
        for name, m in MODES.items():
            r, h, v, lines, stretch, rem, code = m.for_res(res_name)
            print(f"{res_name:5s} {name:4s}: {h}x{v} +{rem:5.2f} ({lines}x{stretch}) code={code}")
