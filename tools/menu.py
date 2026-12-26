# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
"""The words and the letters of the 12-row telemetry menu. Run `python tools/menu.py` to write src/menu_text.v."""

# 0..11: main menu; 16..27: confirmation prompt; 32..63: right-hand value strings (from col 14).
# Dynamic 2-char token pairs substituted in menu_view.v:
#   ^_ = seconds left, !" = LOCK OK/NO, #$ = PAD OK/NO, &' = AUD OK/NO
TEXT = {
    0:  "      OPENCUBEHDMI      ",
    1:  " INPUT",
    2:  " SCREEN",
    3:  " ASPECT",
    4:  " EDGES",
    5:  " SCAN",
    6:  " DEINT",
    7:  " RANGE",
    8:  " TEST",
    9:  " OK",
    10: " LOCK:!\"  PAD:#$  AUD:&'",
    11: " A:OK  L/R:SET  B:EXIT  ",

    16: "      OPENCUBEHDMI      ",
    19: "   KEEP THIS PICTURE?   ",
    21: "   A: YES      B: NO    ",
    23: "           ^_           ",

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
    # Deinterlacing (52..53)
    52: "<  BOB   >", 53: "<  ELA   >",
    # RGB range (54..55)
    54: "<  FULL  >", 55: "< TV LIM >",
    # Test pattern (56..58)
    56: "<  OFF   >", 57: "<  BARS  >", 58: "<  GRID  >",
}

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
}


def dots(letter):
    """8 rows of 8 dots, the leftmost in the highest bit."""
    return [int(row, 2) << 2 for row in LETTERS[letter].split()] + [0] if letter in LETTERS else [0] * 8


def row(number):
    """One of the 64 texts, 32 letters long."""
    words = TEXT.get(number, "")
    return (words if number < 32 else " " * 14 + words).ljust(32)[:32]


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
        out.write(case("menu_font", 9, 8, [d for c in range(32, 96) for d in dots(chr(c))]))
