#!/bin/sh
# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
# Simulates two pictures and checks the signal. Runs in the tools container: tools/run.sh test
set -e
export PYTHONDONTWRITEBYTECODE=1
mkdir -p /tmp/t && cd /tmp/t
# a few lines with a simulator that shows undefined values; the first blanking settles all
iverilog -g2012 -DSHORT -o short /work/test/bench.v /work/src/pattern.v /work/src/hdmi_tx.v 2>/dev/null
vvp short > /dev/null
if tail -n +2300 wire.txt | grep -qi x; then echo "BAD  undefined values on the wire"; exit 1; fi
echo "ok   no undefined value"
verilator --binary --timing -O3 -CFLAGS -O2 -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD -j 4 -o bench --top-module bench \
    /work/test/bench.v /work/src/pattern.v /work/src/hdmi_tx.v > verilator.log 2>&1 || { tail -20 verilator.log; exit 1; }
./obj_dir/bench > /dev/null
python3 /work/test/check.py

mkdir -p /tmp/c && cd /tmp/c
verilator --binary --timing -O3 -CFLAGS -O2 -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD -j 4 -o bench --top-module bench_cube /work/test/bench_cube.v \
    /work/src/cube.v /work/src/cube_port.v /work/src/cube_sound.v /work/src/enlarge.v /work/src/hdmi_tx.v > verilator.log 2>&1 || { tail -20 verilator.log; exit 1; }
one() {     # what the console sends, "smooth" or nothing
    mkdir -p /tmp/c/$1$2 && cd /tmp/c/$1$2
    echo "--- console to screen, $1 $2"
    python3 /work/test/console.py $1 $2
    /tmp/c/obj_dir/bench $(python3 -c "
import sys; sys.path.insert(0, '/work/test')
from modes import MODES
m = MODES['$1']; print('+size=%d +frame=%d +points=%d' % (m.size, m.size // m.fields, m.h * m.v))") ${2:++$2} +more=20 | grep -v finish
    python3 /work/test/check.py $1
}
change() {  # first mode, second mode
    mkdir -p /tmp/c/$1-$2 && cd /tmp/c/$1-$2 && cp ../$1/port.hex port.hex && cp ../$2/port.hex after.hex
    echo "--- $1, then $2"
    ../obj_dir/bench +size=$(wc -l < port.hex) +change=$(wc -l < after.hex) | grep -v finish
}
rm -f /tmp/c/*.txt
for mode in 480p "480p smooth" 480i 240p "240p smooth" 576p 576i 288p; do
    (one $mode > "/tmp/c/1 $mode.txt" 2>&1; true) &
done; wait
for modes in "480i 480p" "480p 480i" "480i 240p" "240p 480i" "576i 288p" "288p 576i" "576i 480i" "480p 576p" "240p 288p"; do
    (change $modes > "/tmp/c/2 $modes.txt" 2>&1; true) &
done; wait
cat /tmp/c/*.txt
if [ "$(cat /tmp/c/*.txt | grep -c '^ok')" != 145 ] || grep -q BAD /tmp/c/*.txt; then echo "BAD  console to screen"; exit 1; fi

# The whole design with the maker's models, when the official tool is there.
maker=/gowin/simlib/gw5a/prim_sim.v
if [ -f "$maker" ]; then
    cd /tmp
    iverilog -g2012 -s bench_pll -o bench_pll /work/test/bench_pll.v /work/src/pll.v "$maker" 2>/dev/null && vvp bench_pll | grep -v finish
    iverilog -g2012 -s bench_pll_cube -o bench_pll_cube /work/test/bench_pll_cube.v /work/src/pll_cube.v "$maker" 2>/dev/null && vvp bench_pll_cube | grep -v finish
    iverilog -g2012 -s bench_top -o bench_top /work/test/bench_top.v /work/src/top.v /work/src/pair.v /work/src/hdmi_tx.v /work/src/pattern.v "$maker" 2>/dev/null && vvp bench_top | grep -v finish
else
    echo "skipped: the whole design with the maker's models (set GOWIN_IDE)"
fi
