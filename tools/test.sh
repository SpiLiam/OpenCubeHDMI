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

echo "--- console to screen"
mkdir -p /tmp/c && cd /tmp/c
python3 /work/test/console.py
verilator --binary --timing -O3 -CFLAGS -O2 -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD -j 4 -o bench --top-module bench_cube /work/test/bench_cube.v \
    /work/src/cube.v /work/src/cube_port.v /work/src/cube_sound.v /work/src/enlarge.v /work/src/hdmi_tx.v > verilator.log 2>&1 || { tail -20 verilator.log; exit 1; }
./obj_dir/bench | grep -v finish
python3 /work/test/check.py console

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
