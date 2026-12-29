# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
"""The words and letters of the 2-page 14-row telemetry menu + toast HUD.
Fits strictly in a single 64x32x6 menu_text BSRAM and 512x8 menu_font BSRAM.
Run `python tools/menu.py` to write src/menu_text.v.
"""

# Full 24-col headers/footers/telemetry/prompt (cols 0..23)
FULL_ROWS = {
    0:  "   OPENCUBEHDMI  [1/2]  ",
    12: " LOCK:!\" PAD:#$ AUD:&'()",
    13: " A:OK L/R:PAGE  B:EXIT  ",
    14: "   OPENCUBEHDMI  [2/2]  ",
    15: " A:SET L/R:PAGE B:EXIT  ",
    16: "      OPENCUBEHDMI      ",
    20: "   KEEP THIS PICTURE?   ",
    22: "   A: YES      B: NO    ",
    24: "           ^_           ",
}

# Left labels (cols 0..13) — Page 0 (rows 1..11), Page 1 (rows 26..35)
LEFT_TEXT = {
    1:  " INPUT",
    2:  " SCREEN",
    3:  " ASPECT",
    4:  " EDGES",
    5:  " SCAN",
    6:  " MASK",
    7:  " DEINT",
    8:  " RANGE",
    9:  " HDMI",
    10: " TEST",
    11: " OK",

    26: " PRESET",
    27: " COLOR",
    28: " ZOOM",
    29: " MATRIX",
    30: " AUDIO",
    31: " GAIN",
    32: " I2S",
    33: " AUTO PROF",
    34: " SAVE",
    35: " DEFAULTS",
}

# Bank 0 right-hand 10-char value strings (cols 14..23)
BANK0_RIGHT = {
    # PRESET 0..7 (cols 14..23 of rows 1..8, zero overlap with LEFT_TEXT cols 0..13!)
    1:  "< CUSTOM >",
    2:  "< HD PURE>",
    3:  "<HD ULTRA>",
    4:  "< CRT PVM>",
    5:  "< CRT TV >",
    6:  "< CRT BVM>",
    7:  "< GBP LCD>",
    8:  "<HD RAISR>",
    # EDGES 3 (ULTRA)
    9:  "< ULTRA  >",
    # MASK 4..5 (spare confirm rows)
    17: "< RGB 3PX>",
    18: "< LCD GRD>",
    # MATRIX 0..1
    19: "< BT.601 >",
    21: "< BT.709 >",
    # AUTO PROF ON / SAVE idle / SAVE done
    23: "<   ON   >",
    25: "< FLASH  >",
    31: "< SAVED  >",
    # TEST 0..4
    26: "<  OFF   >", 27: "<  BARS  >", 28: "<  GRID  >", 29: "< PLUGE  >", 30: "< CHECK  >",
    # Console input modes (32..39)
    32: " 240P 60HZ", 33: " 480I 60HZ", 34: " 480P 60HZ", 35: " NO SIGNAL",
    36: " 288P 50HZ", 37: " 576I 50HZ", 38: " 576P 50HZ", 39: " NO SIGNAL",
    # Screen resolution (40..42)
    40: "<  720P  >", 41: "< 1080P  >", 42: "< 1440P  >",
    # Aspect ratio (43..44)
    43: "<  4:3   >", 44: "<  16:9  >",
    # Edges (45..47)
    45: "< SHARP  >", 46: "< SMOOTH >", 47: "< CRISP  >",
    # CRT scanlines (48..51)
    48: "<  OFF   >", 49: "<  LOW   >", 50: "<  MED   >", 51: "<  HIGH  >",
    # CRT phosphor mask 0..3 (52..55)
    52: "<  OFF   >", 53: "< GRILLE >", 54: "<  SLOT  >", 55: "< SHADOW >",
    # Deinterlacing (56..57)
    56: "<  BOB   >", 57: "<  ELA   >",
    # RGB range (58..59)
    58: "<  FULL  >", 59: "< TV LIM >",
    # HDMI output mode (60..62)
    60: "<  GAME  >", 61: "<  ALLM  >", 62: "<  DVI   >",
    # DEFAULTS
    63: "< RESET  >",
}

# Bank 1 right-hand 10-char value strings (cols 0..9 of rows 36..63, ZERO overlap with LEFT_TEXT!)
BANK1_RIGHT = {
    # COLOR 0..7 (36..43)
    36: "<  OFF   >", 37: "< CRT2.4 >", 38: "< JP9300 >", 39: "< WARMD55>",
    40: "< GBA/GBP>", 41: "< BOOST  >", 42: "< VIVID  >", 43: "< DMG GRN>",
    # ZOOM 0..4 (44..48)
    44: "<  FIT   >", 45: "< INT 2X >", 46: "< CROP640>", 47: "< CROP704>", 48: "<  GBP   >",
    # AUDIO 0..3 (49..52)
    49: "< STEREO >", 50: "<  SWAP  >", 51: "<  MONO  >", 52: "<  MUTE  >",
    # GAIN 0..7 (53..60)
    53: "<  0 DB  >", 54: "< +3 DB  >", 55: "< +6 DB  >", 56: "< +9 DB  >",
    57: "< +12 DB >", 58: "< -3 DB  >", 59: "< -6 DB  >", 60: "< -12 DB >",
    # I2S 0..1 (61..62)
    61: "< GC 0B  >", 62: "< I2S 1B >",
    # BACK (63)
    63: "<  BACK  >",
}

# Collision checks
for r in FULL_ROWS:
    assert r not in LEFT_TEXT and r not in BANK0_RIGHT and r not in BANK1_RIGHT, f"Collision on FULL row {r}"
for r in BANK1_RIGHT:
    assert r not in LEFT_TEXT, f"Collision between BANK1 and LEFT on row {r}"
for r, s in LEFT_TEXT.items():
    assert len(s) <= 14, f"LEFT_TEXT[{r}] too long: {s!r}"
for r, s in BANK0_RIGHT.items():
    assert len(s) == 10, f"BANK0_RIGHT[{r}] must be 10 chars: {s!r}"
for r, s in BANK1_RIGHT.items():
    assert len(s) == 10, f"BANK1_RIGHT[{r}] must be 10 chars: {s!r}"

LETTERS = {
    "A": "01110 10001 10001 11111 10001 10001 10001", "B": "11110 10001 10001 11110 10001 10001 11110",
    "C": "01110 10001 10000 10000 10000 10001 01110", "D": "11110 10001 10001 10001 10001 10001 11110",
    "E": "11111 10000 10000 11110 10000 10000 11111", "F": "11111 10000 10000 11110 10000 10000 10000",
    "G": "01110 10001 10000 10111 10001 10001 01110", "H": "10001 10001 10001 11111 10001 10001 10001",
    "I": "01110 00100 00100 00100 00100 00100 01110", "J": "00111 00010 00010 00010 00010 10010 01100",
    "K": "10001 10010 10100 11000 10100 10010 10001", "L": "10000 10000 10000 10000 10000 10000 11111",
    "M": "10001 11011 10101 10101 10001 10001 10001", "N": "10001 11001 11001 10101 10011 10011 10001",
    "O": "01110 10001 10001 10001 10001 10001 01110", "P": "11110 10001 10001 11110 10000 10000 10000",
    "Q": "01110 10001 10001 10001 10101 10010 01101", "R": "11110 10001 10001 11110 10100 10010 10001",
    "S": "01111 10000 10000 01110 00001 00001 11110", "T": "11111 00100 00100 00100 00100 00100 00100",
    "U": "10001 10001 10001 10001 10001 10001 01110", "V": "10001 10001 10001 10001 01010 01010 00100",
    "W": "10001 10001 10001 10101 10101 11011 10001", "X": "10001 01010 00100 00100 00100 01010 10001",
    "Y": "10001 10001 01010 00100 00100 00100 00100", "Z": "11111 00001 00010 00100 01000 10000 11111",
    "0": "01110 10001 10011 10101 11001 10001 01110", "1": "00100 01100 00100 00100 00100 00100 01110",
    "2": "01110 10001 00001 00110 01000 10000 11111", "3": "11110 00001 00001 01110 00001 00001 11110",
    "4": "00010 00110 01010 10010 11111 00010 00010", "5": "11111 10000 11110 00001 00001 10001 01110",
    "6": "01110 10000 10000 11110 10001 10001 01110", "7": "11111 00001 00010 00100 01000 01000 01000",
    "8": "01110 10001 10001 01110 10001 10001 01110", "9": "01110 10001 10001 01111 00001 00001 01110",
    "<": "00010 00100 01000 10000 01000 00100 00010", ">": "01000 00100 00010 00001 00010 00100 01000",
    "?": "01110 10001 00001 00110 00100 00000 00100", ":": "00000 00100 00100 00000 00100 00100 00000",
    "/": "00001 00010 00010 00100 01000 01000 10000", "%": "11001 11010 00010 00100 01000 01011 10011",
    "-": "00000 00000 00000 11111 00000 00000 00000", ".": "00000 00000 00000 00000 00000 01100 01100",
    "+": "00000 00100 00100 11111 00100 00100 00000",
    "[": "01110 01000 01000 01000 01000 01000 01110", "]": "01110 00010 00010 00010 00010 00010 01110",
}


def dots(code):
    """8 rows of 8 dots, leftmost in MSB. Slots 1..7 hold bottom-up VU bargraph glyphs."""
    idx = code - 32
    if 1 <= idx <= 7:
        return [0x7C if r >= (7 - idx) else 0x00 for r in range(7)] + [0]
    ch = chr(code)
    return [int(r, 2) << 2 for r in LETTERS[ch].split()] + [0] if ch in LETTERS else [0] * 8


def row(number):
    """One of the 64 texts, 32 characters long, combining FULL_ROWS, LEFT_TEXT, BANK1_RIGHT, BANK0_RIGHT."""
    buf = [" "] * 32
    if number in FULL_ROWS:
        for i, c in enumerate(FULL_ROWS[number]):
            buf[i] = c
    if number in LEFT_TEXT:
        for i, c in enumerate(LEFT_TEXT[number]):
            buf[i] = c
    if number in BANK1_RIGHT:
        for i, c in enumerate(BANK1_RIGHT[number]):
            buf[i] = c
    if number in BANK0_RIGHT:
        for i, c in enumerate(BANK0_RIGHT[number]):
            buf[14 + i] = c
    return "".join(buf)


def case(name, width_in, width_out, values):
    lines = "\n".join(f"        {width_in}'d{at}: out <= {width_out}'d{v};" for at, v in enumerate(values) if v)
    return (f"module {name} (input wire clk, input wire [{width_in - 1}:0] at, output reg [{width_out - 1}:0] out)"
            f" /* synthesis syn_romstyle = \"block_rom\" */;\n    always @(posedge clk) case (at)\n{lines}\n"
            f"        default: out <= {width_out}'d0;\n    endcase\nendmodule\n")


if __name__ == "__main__":
    head = "".join("//" + line[1:] for line in open(__file__, encoding="utf8").readlines()[:3])
    with open("src/menu_text.v", "w", encoding="utf8", newline="\n") as out:
        out.write(head + "// Written by tools/menu.py: change it there.\n")
        out.write(case("menu_text", 11, 6, [ord(c) - 32 for n in range(64) for c in row(n)]))
        out.write(case("menu_font", 9, 8, [d for c in range(32, 96) for d in dots(c)]))
