#!/bin/sh
# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
# Simulates test picture, console->screen (720p/1080p/1440p x 6 modes), mode changes, menu/pad, and PLL switching.
set -e
export PYTHONDONTWRITEBYTECODE=1
mkdir -p /tmp/t && cd /tmp/t
iverilog -g2012 -DSHORT -o short /work/test/bench.v /work/src/pattern.v /work/src/formats.v /work/src/hdmi_tx.v 2>/dev/null
vvp short > /dev/null
if tail -n +2300 wire.txt | grep -qi x; then echo "BAD  undefined values on the wire"; exit 1; fi
echo "ok   no undefined value"
verilator --binary --timing -O3 -CFLAGS -O2 -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD -j 4 -o bench --top-module bench \
    /work/test/bench.v /work/src/pattern.v /work/src/formats.v /work/src/hdmi_tx.v > verilator.log 2>&1 || { tail -20 verilator.log; exit 1; }
./obj_dir/bench > /dev/null
python3 /work/test/check.py

echo "--- menu, pad & menu_view"
mkdir -p /tmp/m && cd /tmp/m
verilator --binary --timing -O3 -CFLAGS -O2 -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD -j 4 -o bench_menu --top-module bench_menu \
    /work/test/bench_menu.v /work/src/menu.v /work/src/pad.v /work/src/menu_view.v /work/src/menu_text.v > verilator.log 2>&1 || { tail -20 verilator.log; exit 1; }
./obj_dir/bench_menu | grep -v finish | tee menu.txt
if grep -q BAD menu.txt; then echo "BAD  menu checks"; exit 1; fi

mkdir -p /tmp/c && cd /tmp/c
verilator --binary --timing -O3 -CFLAGS -O2 -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD -j 4 -o bench --top-module bench_cube /work/test/bench_cube.v \
    /work/src/cube.v /work/src/cube_port.v /work/src/cube_sound.v /work/src/line_buf.v /work/src/enlarge.v /work/src/formats.v \
    /work/src/menu.v /work/src/pad.v /work/src/menu_view.v /work/src/menu_text.v /work/src/hdmi_tx.v > verilator.log 2>&1 || { tail -20 verilator.log; exit 1; }

one() {     # mode, res, smooth|""
    local mode="$1" res="$2" sm="$3"
    local d="/tmp/c/${res}_${mode}_${sm}"
    mkdir -p "$d" && cd "$d"
    echo "--- console to screen, $res $mode $sm"
    python3 /work/test/console.py "$mode" "$res" ${sm:+$sm}
    local args
    args=$(python3 -c "
import sys; sys.path.insert(0, '/work/test')
from modes import MODES
m = MODES['$mode']; r, h, v, *_ = m.for_res('$res')
print(f'+res={r.index} +size={m.size} +frame={m.size // m.fields} +points={h * v}')")
    /tmp/c/obj_dir/bench $args ${sm:++$sm} +more=6 | grep -v finish
    python3 /work/test/check.py "$mode" "$res"
}

change() {  # first mode, second mode, res
    local m1="$1" m2="$2" res="$3"
    local d="/tmp/c/chg_${res}_${m1}_${m2}"
    mkdir -p "$d" && cd "$d"
    cp "/tmp/c/${res}_${m1}_/port.hex" port.hex
    cp "/tmp/c/${res}_${m2}_/port.hex" after.hex
    local ri
    ri=$(python3 -c "import sys; sys.path.insert(0,'/work/test'); from modes import RESOLUTIONS; print(RESOLUTIONS['$res'].index)")
    echo "--- change $res: $m1 -> $m2"
    /tmp/c/obj_dir/bench +res=$ri +size=$(wc -l < port.hex) +change=$(wc -l < after.hex) | grep -v finish
}

rm -f /tmp/c/*.txt
# 1080p: all 6 console modes + smooth
for mode in 480p 480i 240p 576p 576i 288p; do
    (one "$mode" 1080p "" > "/tmp/c/1_1080p_${mode}.txt" 2>&1; true) &
done
(one 480p 1080p smooth > "/tmp/c/1_1080p_480p_smooth.txt" 2>&1; true) &
(one 240p 1080p smooth > "/tmp/c/1_1080p_240p_smooth.txt" 2>&1; true) &
wait
# 720p & 1440p: representative modes covering 60p, 60i, 240p, 50p, 50i, 288p, smooth
for mode in 480p 480i 240p 576p 288p; do
    (one "$mode" 720p "" > "/tmp/c/2_720p_${mode}.txt" 2>&1; true) &
    (one "$mode" 1440p "" > "/tmp/c/3_1440p_${mode}.txt" 2>&1; true) &
done
wait
(one 480p 720p smooth > "/tmp/c/2_720p_480p_smooth.txt" 2>&1; true) &
(one 480p 1440p smooth > "/tmp/c/3_1440p_480p_smooth.txt" 2>&1; true) &
wait
for modes in "480i 480p" "480p 480i" "480i 240p" "576p 480p" "240p 288p"; do
    (change $modes 1080p > "/tmp/c/4_chg_1080p_${modes}.txt" 2>&1; true) &
done
(change 480i 480p 720p  > "/tmp/c/4_chg_720p_480i_480p.txt" 2>&1; true) &
(change 576p 480p 1440p > "/tmp/c/4_chg_1440p_576p_480p.txt" 2>&1; true) &
(change 480i 240p 1440p > "/tmp/c/4_chg_1440p_480i_240p.txt" 2>&1; true) &
wait
cat /tmp/c/*.txt
if grep -q BAD /tmp/c/*.txt; then echo "BAD  console to screen"; exit 1; fi
echo "ALL CONSOLE->SCREEN CHECKS PASSED ($(grep -c '^ok' /tmp/c/*.txt | awk -F: '{s+=$2} END{print s}') checks)"

echo "--- Wave D macro stress tests"
rm -f /tmp/c/5_*.txt
waved() {   # tag, mode, res, bench_flags, check_flags
    local tag="$1" mode="$2" res="$3" bflags="$4" cflags="$5"
    local d="/tmp/c/wd_${tag}"
    mkdir -p "$d" && cd "$d"
    echo "--- Wave D: $tag"
    if echo "$bflags" | grep -q nosig; then
        touch sound.txt
        /tmp/c/obj_dir/bench $bflags | grep -v finish
        python3 /work/test/check.py "$mode" "$res" $cflags
    elif echo "$bflags" | grep -q switch720; then
        cp "/tmp/c/${res}_${mode}_/port.hex" port.hex
        /tmp/c/obj_dir/bench +res=1 +size=$(wc -l < port.hex) +frame=$(wc -l < port.hex) +points=2475000 $bflags | grep -v finish
        python3 /work/test/console.py "$mode" 720p
        python3 /work/test/check.py "$mode" 720p $cflags
    else
        cp "/tmp/c/${res}_${mode}_/port.hex" port.hex
        cp "/tmp/c/${res}_${mode}_/expected.npy" expected.npy
        local args
        args=$(python3 -c "
import sys; sys.path.insert(0, '/work/test')
from modes import MODES
m = MODES['$mode']; r, h, v, *_ = m.for_res('$res')
print(f'+res={r.index} +size={m.size} +frame={m.size // m.fields} +points={h * v}')")
        /tmp/c/obj_dir/bench $args $bflags | grep -v finish
        python3 /work/test/check.py "$mode" "$res" $cflags
    fi
}
(waved 1080p_wide    480p 1080p "+wide"          "--wide --acr1000"  > /tmp/c/5_1080p_wide.txt 2>&1; true) &
(waved 720p_wide     480p 720p  "+wide"          "--wide --acr1000"  > /tmp/c/5_720p_wide.txt 2>&1; true) &
(waved 1080p_crisp   480p 1080p "+crisp"         "--crisp"           > /tmp/c/5_1080p_crisp.txt 2>&1; true) &
(waved 1080p_ela     480i 1080p "+ela"           "--ela"             > /tmp/c/5_1080p_ela.txt 2>&1; true) &
(waved 1080p_scan2   480p 1080p "+scan=2"        "--scan=2"          > /tmp/c/5_1080p_scan2.txt 2>&1; true) &
(waved 1080p_tvrange 480p 1080p "+tvrange"       "--tvrange"         > /tmp/c/5_1080p_tvrange.txt 2>&1; true) &
(waved 1080p_bars    480p 1080p "+res=1 +nosig +pat=1 +points=2475000" "--pat=bars --nosound" > /tmp/c/5_1080p_bars.txt 2>&1; true) &
(waved 1080p_grid    480p 1080p "+res=1 +nosig +pat=2 +points=2475000" "--pat=grid --nosound" > /tmp/c/5_1080p_grid.txt 2>&1; true) &
(waved switch720     480p 1080p "+switch720"     ""                  > /tmp/c/5_switch720.txt 2>&1; true) &
(waved audpause      480p 1080p "+audpause"      "--audpause"        > /tmp/c/5_audpause.txt 2>&1; true) &
wait
cat /tmp/c/5_*.txt
if grep -q BAD /tmp/c/5_*.txt; then echo "BAD  Wave D stress tests"; exit 1; fi
echo "ALL WAVE D CHECKS PASSED ($(grep -c '^ok' /tmp/c/5_*.txt | awk -F: '{s+=$2} END{print s}') checks)"

echo "--- Wave E hardware fixes & feature tests"
rm -f /tmp/c/6_*.txt
wavee_240p262() {
    local d="/tmp/c/we_240p262"
    mkdir -p "$d" && cd "$d"
    echo "--- Wave E: 1080p 240p262 (GBI/Swiss 60.054 Hz)"
    python3 /work/test/console.py 240p262 1080p
    /tmp/c/obj_dir/bench +res=1 +size=$(wc -l < port.hex) +frame=$(wc -l < port.hex) +points=2470252 +more=2 | grep -v finish
    python3 /work/test/check.py 240p262 1080p
}
(wavee_240p262                                                              > /tmp/c/6_240p262.txt 2>&1; true) &
(waved 1080p_aud32k  480p 1080p "+aud32k"        "--aud32k"                 > /tmp/c/6_aud32k.txt 2>&1; true) &
(waved 1080p_allm    480p 1080p "+allm"          "--allm"                   > /tmp/c/6_allm.txt 2>&1; true) &
(waved 1080p_mask1   480p 1080p "+mask=1"        "--mask"                   > /tmp/c/6_mask1.txt 2>&1; true) &
(waved 1080p_pluge   480p 1080p "+res=1 +nosig +pat=3 +points=2475000" "--pat=pluge --nosound" > /tmp/c/6_pluge.txt 2>&1; true) &
(waved 1080p_check   480p 1080p "+res=1 +nosig +pat=4 +points=2475000" "--pat=check --nosound" > /tmp/c/6_check.txt 2>&1; true) &
wait
cat /tmp/c/6_*.txt
if grep -q BAD /tmp/c/6_*.txt; then echo "BAD  Wave E tests"; exit 1; fi
echo "ALL WAVE E CHECKS PASSED ($(grep -c '^ok' /tmp/c/6_*.txt | awk -F: '{s+=$2} END{print s}') checks)"

maker=/gowin/simlib/gw5a/prim_sim.v
if [ -f "$maker" ]; then
    cd /tmp
    iverilog -g2012 -s bench_pll -o bench_pll /work/test/bench_pll.v /work/src/pll.v "$maker" 2>/dev/null && vvp bench_pll | grep -v finish
    iverilog -g2012 -s bench_pll_cube -o bench_pll_cube /work/test/bench_pll_cube.v /work/src/pll_cube.v "$maker" 2>/dev/null && vvp bench_pll_cube | grep -v finish
    iverilog -g2012 -s bench_top -o bench_top /work/test/bench_top.v /work/src/top.v /work/src/pair.v /work/src/formats.v /work/src/hdmi_tx.v /work/src/pattern.v "$maker" 2>/dev/null && vvp bench_top | grep -v finish
    iverilog -g2012 -s bench_top_cube -o bench_top_cube /work/test/bench_top_cube.v /work/src/top_cube.v /work/src/pair.v /work/src/cube.v /work/src/cube_port.v /work/src/cube_sound.v /work/src/line_buf.v /work/src/enlarge.v /work/src/formats.v /work/src/menu.v /work/src/menu_view.v /work/src/menu_text.v /work/src/pad.v /work/src/hdmi_tx.v "$maker" 2>/dev/null && vvp bench_top_cube | grep -v finish
else
    echo "skipped: the whole design with the maker's models (set GOWIN_IDE)"
fi
