#!/bin/sh
# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
# Simulates two pictures and checks the signal. Runs in the tools container: tools/run.sh test
set -e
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
one() {     # what the console sends, options of the bench
    mkdir -p /tmp/c/$1 && cd /tmp/c/$1
    echo "--- console to screen, $1"
    python3 /work/test/console.py $1
    shift
    /tmp/c/obj_dir/bench "$@" | grep -v finish
    python3 /work/test/check.py console
}
(one 480p > 480p.txt; true) & (one smooth +smooth > smooth.txt; true) & (one 480i +size=1801800 > 480i.txt; true) & wait
cat 480p.txt smooth.txt 480i.txt
change() {  # first mode, second mode, their sizes
    mkdir -p /tmp/c/$1-$2 && cd /tmp/c/$1-$2 && cp ../$1/port.hex port.hex && cp ../$2/port.hex after.hex
    echo "--- $1, then $2"
    ../obj_dir/bench +size=$3 +change=$4 | grep -v finish
}
change 480i 480p 1801800 900900 > change1.txt & change 480p 480i 900900 1801800 > change2.txt & wait
cat change1.txt change2.txt
if [ "$(cat /tmp/c/*.txt | grep -c '^ok')" != 53 ] || grep -q BAD /tmp/c/*.txt; then echo "BAD  console to screen"; exit 1; fi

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
