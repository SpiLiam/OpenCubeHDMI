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

echo "--- menu, pad, menu_view, flash, uart & gc_synth"
mkdir -p /tmp/m && cd /tmp/m
verilator --binary --timing -O3 -CFLAGS -O2 -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD -j 4 -o bench_menu --top-module bench_menu \
    /work/test/bench_menu.v /work/src/menu.v /work/src/pad.v /work/src/menu_view.v /work/src/menu_text.v > verilator.log 2>&1 || { tail -20 verilator.log; exit 1; }
./obj_dir/bench_menu | grep -v finish | tee menu.txt
if grep -q BAD menu.txt || ! grep -q 'ALL MENU CHECKS PASSED' menu.txt; then echo "BAD  menu checks"; exit 1; fi

verilator --binary --timing -O3 -CFLAGS -O2 -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD -j 4 -o bench_flash --top-module bench_flash \
    /work/test/bench_flash.v /work/src/flash_cfg.v > verilator_flash.log 2>&1 || { tail -20 verilator_flash.log; exit 1; }
./obj_dir/bench_flash | grep -v finish | tee flash.txt
if grep -q BAD flash.txt || ! grep -q 'ALL FLASH CHECKS PASSED' flash.txt; then echo "BAD  flash checks"; exit 1; fi

verilator --binary --timing -O3 -CFLAGS -O2 -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD -j 4 -o bench_uart --top-module bench_uart \
    /work/test/bench_uart.v /work/src/uart_bridge.v /work/src/menu.v /work/src/pad.v > verilator_uart.log 2>&1 || { tail -20 verilator_uart.log; exit 1; }
./obj_dir/bench_uart | grep -v finish | tee uart.txt
if grep -q BAD uart.txt || ! grep -q 'ALL UART CHECKS PASSED' uart.txt; then echo "BAD  uart checks"; exit 1; fi

verilator --binary --timing -O3 -CFLAGS -O2 -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD -j 4 -o bench_save --top-module bench_save \
    /work/test/bench_save.v /work/src/menu.v /work/src/pad.v /work/src/flash_cfg.v > verilator_save.log 2>&1 || { tail -20 verilator_save.log; exit 1; }
./obj_dir/bench_save | grep -v finish | tee save.txt
if grep -q BAD save.txt || [ "$(grep -c '^ok' save.txt)" != 15 ]; then echo "BAD  saved settings"; exit 1; fi

mkdir -p /tmp/c && cd /tmp/c
verilator --binary --timing -O3 -CFLAGS -O2 -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD -j 4 -o bench --top-module bench_cube /work/test/bench_cube.v \
    /work/src/cube.v /work/src/cube_port.v /work/src/pre_filter.v /work/src/cube_sound.v /work/src/line_buf.v /work/src/enlarge.v /work/src/raisr_rom.v /work/src/raisr_3x.v /work/src/color_lut3d.v /work/src/formats.v \
    /work/src/menu.v /work/src/pad.v /work/src/menu_view.v /work/src/menu_text.v /work/src/flash_cfg.v /work/src/uart_bridge.v /work/src/hdmi_tx.v > verilator.log 2>&1 || { tail -20 verilator.log; exit 1; }

verilator --binary --timing -O3 -CFLAGS -O2 -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD -j 4 -o bench_synth --top-module bench_synth /work/test/bench_synth.v \
    /work/src/gc_synth.v /work/src/cube.v /work/src/cube_port.v /work/src/pre_filter.v /work/src/cube_sound.v /work/src/line_buf.v /work/src/enlarge.v /work/src/raisr_rom.v /work/src/raisr_3x.v /work/src/color_lut3d.v /work/src/formats.v \
    /work/src/menu.v /work/src/pad.v /work/src/menu_view.v /work/src/menu_text.v /work/src/flash_cfg.v /work/src/uart_bridge.v /work/src/hdmi_tx.v > verilator_synth.log 2>&1 || { tail -20 verilator_synth.log; exit 1; }
./obj_dir/bench_synth | grep -v finish | tee synth.txt
if grep -q BAD synth.txt || ! grep -q '^ok' synth.txt; then echo "BAD  synth checks"; exit 1; fi

judge() {   # what to say, files: every job must have said something good, nothing bad, and reached its end
    local say="$1" f wrong=0; shift
    cat "$@" | grep -v '^finished$'
    for f in "$@"; do
        if grep -q BAD "$f"; then wrong=1; fi
        if ! grep -q '^ok' "$f" || [ "$(tail -n 1 "$f")" != finished ]; then echo "BAD  $f stops before its end"; wrong=1; fi
    done
    if [ $wrong != 0 ]; then echo "$say"; exit 1; fi
}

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
    (one "$mode" 1080p "" > "/tmp/c/1_1080p_${mode}.txt" 2>&1; echo finished >> "/tmp/c/1_1080p_${mode}.txt") &
done
(one 480p 1080p smooth > "/tmp/c/1_1080p_480p_smooth.txt" 2>&1; echo finished >> "/tmp/c/1_1080p_480p_smooth.txt") &
(one 240p 1080p smooth > "/tmp/c/1_1080p_240p_smooth.txt" 2>&1; echo finished >> "/tmp/c/1_1080p_240p_smooth.txt") &
wait
# 720p & 1440p: representative modes covering 60p, 60i, 240p, 50p, 50i, 288p, smooth
for mode in 480p 480i 240p 576p 288p; do
    (one "$mode" 720p "" > "/tmp/c/2_720p_${mode}.txt" 2>&1; echo finished >> "/tmp/c/2_720p_${mode}.txt") &
    (one "$mode" 1440p "" > "/tmp/c/3_1440p_${mode}.txt" 2>&1; echo finished >> "/tmp/c/3_1440p_${mode}.txt") &
done
wait
(one 480p 720p smooth > "/tmp/c/2_720p_480p_smooth.txt" 2>&1; echo finished >> "/tmp/c/2_720p_480p_smooth.txt") &
(one 480p 1440p smooth > "/tmp/c/3_1440p_480p_smooth.txt" 2>&1; echo finished >> "/tmp/c/3_1440p_480p_smooth.txt") &
wait
for modes in "480i 480p" "480p 480i" "480i 240p" "576p 480p" "240p 288p"; do
    (change $modes 1080p > "/tmp/c/4_chg_1080p_${modes}.txt" 2>&1; echo finished >> "/tmp/c/4_chg_1080p_${modes}.txt") &
done
(change 480i 480p 720p  > "/tmp/c/4_chg_720p_480i_480p.txt" 2>&1; echo finished >> "/tmp/c/4_chg_720p_480i_480p.txt") &
(change 576p 480p 1440p > "/tmp/c/4_chg_1440p_576p_480p.txt" 2>&1; echo finished >> "/tmp/c/4_chg_1440p_576p_480p.txt") &
(change 480i 240p 1440p > "/tmp/c/4_chg_1440p_480i_240p.txt" 2>&1; echo finished >> "/tmp/c/4_chg_1440p_480i_240p.txt") &
wait
judge "BAD  console to screen" /tmp/c/*.txt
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
(waved 1080p_wide    480p 1080p "+wide"          "--wide --acr1000"  > /tmp/c/5_1080p_wide.txt 2>&1; echo finished >> /tmp/c/5_1080p_wide.txt) &
(waved 720p_wide     480p 720p  "+wide"          "--wide --acr1000"  > /tmp/c/5_720p_wide.txt 2>&1; echo finished >> /tmp/c/5_720p_wide.txt) &
(waved 1080p_crisp   480p 1080p "+crisp"         "--crisp"           > /tmp/c/5_1080p_crisp.txt 2>&1; echo finished >> /tmp/c/5_1080p_crisp.txt) &
(waved 1080p_ela     480i 1080p "+ela"           "--ela"             > /tmp/c/5_1080p_ela.txt 2>&1; echo finished >> /tmp/c/5_1080p_ela.txt) &
(waved 1080p_scan2   480p 1080p "+scan=2"        "--scan=2"          > /tmp/c/5_1080p_scan2.txt 2>&1; echo finished >> /tmp/c/5_1080p_scan2.txt) &
(waved 1080p_tvrange 480p 1080p "+tvrange"       "--tvrange"         > /tmp/c/5_1080p_tvrange.txt 2>&1; echo finished >> /tmp/c/5_1080p_tvrange.txt) &
(waved 1080p_bars    480p 1080p "+res=1 +nosig +pat=1 +points=2475000" "--pat=bars --nosound" > /tmp/c/5_1080p_bars.txt 2>&1; echo finished >> /tmp/c/5_1080p_bars.txt) &
(waved 1080p_grid    480p 1080p "+res=1 +nosig +pat=2 +points=2475000" "--pat=grid --nosound" > /tmp/c/5_1080p_grid.txt 2>&1; echo finished >> /tmp/c/5_1080p_grid.txt) &
(waved switch720     480p 1080p "+switch720"     ""                  > /tmp/c/5_switch720.txt 2>&1; echo finished >> /tmp/c/5_switch720.txt) &
(waved audpause      480p 1080p "+audpause"      "--audpause"        > /tmp/c/5_audpause.txt 2>&1; echo finished >> /tmp/c/5_audpause.txt) &
wait
judge "BAD  Wave D stress tests" /tmp/c/5_*.txt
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
(wavee_240p262                                                              > /tmp/c/6_240p262.txt 2>&1; echo finished >> /tmp/c/6_240p262.txt) &
(waved 1080p_aud32k  480p 1080p "+aud32k"        "--aud32k"                 > /tmp/c/6_aud32k.txt 2>&1; echo finished >> /tmp/c/6_aud32k.txt) &
(waved 1080p_allm    480p 1080p "+allm"          "--allm"                   > /tmp/c/6_allm.txt 2>&1; echo finished >> /tmp/c/6_allm.txt) &
(waved 1080p_mask1   480p 1080p "+mask=1"        "--mask"                   > /tmp/c/6_mask1.txt 2>&1; echo finished >> /tmp/c/6_mask1.txt) &
(waved 1080p_pluge   480p 1080p "+res=1 +nosig +pat=3 +points=2475000" "--pat=pluge --nosound" > /tmp/c/6_pluge.txt 2>&1; echo finished >> /tmp/c/6_pluge.txt) &
(waved 1080p_check   480p 1080p "+res=1 +nosig +pat=4 +points=2475000" "--pat=check --nosound" > /tmp/c/6_check.txt 2>&1; echo finished >> /tmp/c/6_check.txt) &
wait
judge "BAD  Wave E tests" /tmp/c/6_*.txt
echo "ALL WAVE E CHECKS PASSED ($(grep -c '^ok' /tmp/c/6_*.txt | awk -F: '{s+=$2} END{print s}') checks)"

echo "--- each row has one color up to the last column"
rm -f /tmp/c/9_*.txt
mkdir -p /tmp/c/level && cd /tmp/c/level && python3 /work/test/console.py 480p stripes
level() {    # tag, res, points, bench flags
    mkdir -p "/tmp/c/level/$1" && cd "/tmp/c/level/$1" && cp ../port.hex . && rm -f picture0.ppm
    /tmp/c/obj_dir/bench +size=900900 +frame=900900 +points=$3 $4 | grep -v finish
    python3 /work/test/check.py 480p "$2" --real > check.txt
    python3 /work/test/level.py 0 1920
}
(level ultra_scan  1440p 2970000 "+res=2 +ultra +scan=3"         > /tmp/c/9_ultra_scan.txt 2>&1;  echo finished >> /tmp/c/9_ultra_scan.txt) &
(level wide_ultra  1080p 2475000 "+res=1 +ultra +wide"           > /tmp/c/9_wide_ultra.txt 2>&1;  echo finished >> /tmp/c/9_wide_ultra.txt) &
(level wide_smooth 1080p 2475000 "+res=1 +smooth +wide +scan=2"  > /tmp/c/9_wide_smooth.txt 2>&1; echo finished >> /tmp/c/9_wide_smooth.txt) &
(level crisp       1440p 2970000 "+res=2 +crisp"                 > /tmp/c/9_crisp.txt 2>&1;       echo finished >> /tmp/c/9_crisp.txt) &
wait
judge "BAD  line ends" /tmp/c/9_*.txt
echo "ALL LINE END CHECKS PASSED ($(grep -c '^ok' /tmp/c/9_*.txt | awk -F: '{s+=$2} END{print s}') checks)"

echo "--- Wave F hardware hardening & coverage tests"
rm -f /tmp/c/7_*.txt
wavef_240p262() {
    local res="$1" pts="$2" ri="$3"
    local d="/tmp/c/wf_240p262_${res}"
    mkdir -p "$d" && cd "$d"
    echo "--- Wave F: $res 240p262"
    python3 /work/test/console.py 240p262 "$res"
    /tmp/c/obj_dir/bench +res=$ri +size=$(wc -l < port.hex) +frame=$(wc -l < port.hex) +points=$pts +more=2 | grep -v finish
    python3 /work/test/check.py 240p262 "$res"
}
(wavef_240p262 720p  2470202 0 > /tmp/c/7_240p262_720p.txt 2>&1; echo finished >> /tmp/c/7_240p262_720p.txt) &
(wavef_240p262 1440p 2964339 2 > /tmp/c/7_240p262_1440p.txt 2>&1; echo finished >> /tmp/c/7_240p262_1440p.txt) &
(waved 1080p_mask2     480p 1080p "+mask=2"    "--mask=2" > /tmp/c/7_mask2.txt 2>&1; echo finished >> /tmp/c/7_mask2.txt) &
(waved 1080p_mask3     480p 1080p "+mask=3"    "--mask=3" > /tmp/c/7_mask3.txt 2>&1; echo finished >> /tmp/c/7_mask3.txt) &
(waved 720p_pluge      480p 720p  "+res=0 +nosig +pat=3 +points=2475000" "--pat=pluge --nosound" > /tmp/c/7_pluge_720p.txt 2>&1; echo finished >> /tmp/c/7_pluge_720p.txt) &
(waved 1080p_pluge_tv  480p 1080p "+res=1 +nosig +pat=3 +tvrange +points=2475000" "--pat=pluge --tvrange --nosound" > /tmp/c/7_pluge_tv.txt 2>&1; echo finished >> /tmp/c/7_pluge_tv.txt) &
(waved 1080p_dvi       480p 1080p "+dvi"       "--dvi --nosound" > /tmp/c/7_dvi.txt 2>&1; echo finished >> /tmp/c/7_dvi.txt) &
(waved 1080p_i2s1      480p 1080p "+i2s1"      "" > /tmp/c/7_i2s1.txt 2>&1; echo finished >> /tmp/c/7_i2s1.txt) &
(waved 1080p_audswitch 480p 1080p "+audswitch" "--audswitch" > /tmp/c/7_audswitch.txt 2>&1; echo finished >> /tmp/c/7_audswitch.txt) &
wait
judge "BAD  Wave F tests" /tmp/c/7_*.txt
echo "ALL WAVE F CHECKS PASSED ($(grep -c '^ok' /tmp/c/7_*.txt | awk -F: '{s+=$2} END{print s}') checks)"

echo "--- Wave G ultimate image & DSP tests"
rm -f /tmp/c/8_*.txt
(waved 1080p_bt709   480p 1080p "+bt709"   "--bt709"  > /tmp/c/8_bt709.txt 2>&1; echo finished >> /tmp/c/8_bt709.txt) &
(waved 1080p_mask4   480p 1080p "+mask=4"  "--mask=4" > /tmp/c/8_mask4.txt 2>&1; echo finished >> /tmp/c/8_mask4.txt) &
(waved 1080p_mask5   480p 1080p "+mask=5"  "--mask=5" > /tmp/c/8_mask5.txt 2>&1; echo finished >> /tmp/c/8_mask5.txt) &
(waved 1080p_color1  480p 1080p "+color=1" "--color=1" > /tmp/c/8_color1.txt 2>&1; echo finished >> /tmp/c/8_color1.txt) &
(waved 1080p_color5  480p 1080p "+color=5" "--color=5" > /tmp/c/8_color5.txt 2>&1; echo finished >> /tmp/c/8_color5.txt) &
(waved 1080p_color7  480p 1080p "+color=7" "--color=7" > /tmp/c/8_color7.txt 2>&1; echo finished >> /tmp/c/8_color7.txt) &
(waved 1080p_zoom1   480p 1080p "+zoom=1"  "--zoom=1" > /tmp/c/8_zoom1.txt 2>&1; echo finished >> /tmp/c/8_zoom1.txt) &
(waved 1440p_zoom2   480p 1440p "+zoom=2"  "--zoom=2" > /tmp/c/8_zoom2.txt 2>&1; echo finished >> /tmp/c/8_zoom2.txt) &
wait
judge "BAD  Wave G tests" /tmp/c/8_*.txt
echo "ALL WAVE G CHECKS PASSED ($(grep -c '^ok' /tmp/c/8_*.txt | awk -F: '{s+=$2} END{print s}') checks)"

echo "--- Wave H Audio Pro tests"
rm -f /tmp/c/9_*.txt
(waved 1080p_audswap 480p 1080p "+audroute=1" "--audroute=1" > /tmp/c/9_audswap.txt 2>&1; echo finished >> /tmp/c/9_audswap.txt) &
(waved 1080p_audmono 480p 1080p "+audroute=2" "--audroute=2" > /tmp/c/9_audmono.txt 2>&1; echo finished >> /tmp/c/9_audmono.txt) &
(waved 1080p_audmute 480p 1080p "+audroute=3" "--audroute=3" > /tmp/c/9_audmute.txt 2>&1; echo finished >> /tmp/c/9_audmute.txt) &
(waved 1080p_audp6   480p 1080p "+audgain=2"  "--audgain=2"  > /tmp/c/9_audp6.txt 2>&1; echo finished >> /tmp/c/9_audp6.txt) &
(waved 1080p_audm6   480p 1080p "+audgain=6"  "--audgain=6"  > /tmp/c/9_audm6.txt 2>&1; echo finished >> /tmp/c/9_audm6.txt) &
wait
judge "BAD  Wave H tests" /tmp/c/9_*.txt
echo "ALL WAVE H AUDIO CHECKS PASSED ($(grep -c '^ok' /tmp/c/9_*.txt | awk -F: '{s+=$2} END{print s}') checks)"

echo "--- Wave I / II Ultra-Smooth RAISR & 3D LUT tests"
rm -f /tmp/c/10_*.txt
(waved 1080p_ultra       480p 1080p "+ultra"          "--ultra"         > /tmp/c/10_ultra.txt 2>&1; echo finished >> /tmp/c/10_ultra.txt) &
(waved 1080p_ultra_vivid 480p 1080p "+ultra +color=6" "--ultra --color=6" > /tmp/c/10_ultra_vivid.txt 2>&1; echo finished >> /tmp/c/10_ultra_vivid.txt) &
(waved 1440p_ultra       480p 1440p "+ultra"          "--ultra"         > /tmp/c/10_ultra_1440p.txt 2>&1; echo finished >> /tmp/c/10_ultra_1440p.txt) &
(waved 1080p_int2x_wi    480p 1080p "+zoom=1"         "--zoom=1"        > /tmp/c/10_int2x_wi.txt 2>&1; echo finished >> /tmp/c/10_int2x_wi.txt) &
wait
judge "BAD  Wave I / II tests" /tmp/c/10_*.txt
echo "ALL WAVE I / II CHECKS PASSED ($(grep -c '^ok' /tmp/c/10_*.txt | awk -F: '{s+=$2} END{print s}') checks)"

echo "--- settings and console modes that change with a picture on the screen, zooms: every row read is the right one"
mkdir -p /tmp/l && cd /tmp/l
verilator --binary --timing -O3 -CFLAGS -O2 -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD -j 4 -o bench_live --top-module bench_live /work/test/bench_live.v \
    /work/src/cube.v /work/src/cube_port.v /work/src/pre_filter.v /work/src/cube_sound.v /work/src/line_buf.v /work/src/enlarge.v /work/src/raisr_rom.v /work/src/raisr_3x.v /work/src/color_lut3d.v /work/src/formats.v \
    /work/src/menu.v /work/src/pad.v /work/src/menu_view.v /work/src/menu_text.v /work/src/flash_cfg.v /work/src/uart_bridge.v /work/src/hdmi_tx.v > verilator.log 2>&1 || { tail -20 verilator.log; exit 1; }
for mode in 480p 480i 240p 576p 576i 288p; do
    (mkdir -p /tmp/l/$mode && cd /tmp/l/$mode && python3 /work/test/console.py $mode rows) &
done
wait
rm -f /tmp/c/11_*.txt
live() {    # first mode, mode after or -, arguments
    local first="$1" after="$2" d; shift 2
    d="/tmp/l/$(echo "${first}_${after}_$*" | tr ' +=' '___')"
    mkdir -p "$d" && cd "$d"
    echo "--- $first $after $*"
    ln -sf "/tmp/l/$first/port.hex" port.hex
    if [ "$after" != - ]; then ln -sf "/tmp/l/$after/port.hex" after.hex; set -- "+change=$(wc -l < after.hex)" "$@"; fi
    /tmp/l/obj_dir/bench_live "+size=$(wc -l < port.hex)" "$@" | grep -v finish
}
n=10
while read -r first after args; do
    n=$((n + 1))
    (live "$first" "$after" $args > "/tmp/c/11_$n.txt" 2>&1; echo finished >> "/tmp/c/11_$n.txt") &
    if [ $((n % 10)) = 0 ]; then wait; fi
done << 'LIST'
480p - +edge=0 +say=6533 +when=3456789
480p - +edge=0 +say=6532 +when=3656789
480p - +edge=3 +say=6530 +when=3456789
576i - +edge=0 +say=6533 +when=5356789
480i 480p +edge=3 +when=5000000 +restarts=2
480i 480p +edge=0 +when=5000000 +restarts=2
480p 480i +edge=3 +when=3456789 +restarts=2
480i 576i +edge=2 +when=5000000 +restarts=2
240p 480p +edge=3 +when=3456789 +restarts=2
576p 480p +edge=3 +when=3456789 +restarts=2
480i - +edge=3 +ela +when=900000 +pictures=7 +restarts=1
288p - +res=2 +points=2970000 +edge=3 +when=900000 +pictures=7 +restarts=1
480p - +zoom=1 +edge=3 +when=900000 +pictures=7 +restarts=1
240p - +zoom=1 +edge=0 +when=900000 +pictures=7 +restarts=1
480p - +zoom=2 +res=0 +points=1237500 +when=900000 +pictures=7 +restarts=1
480p - +zoom=2 +edge=3 +when=900000 +pictures=7 +restarts=1
480p - +zoom=3 +edge=3 +when=900000 +pictures=7 +restarts=1
480p - +zoom=3 +res=2 +points=2970000 +when=900000 +pictures=7 +restarts=1
LIST
wait
judge "BAD  live changes" /tmp/c/11_*.txt

maker=/gowin/simlib/gw5a/prim_sim.v
if [ -f "$maker" ]; then
    cd /tmp
    iverilog -g2012 -s bench_pll -o bench_pll /work/test/bench_pll.v /work/src/pll.v "$maker" 2>/dev/null && vvp bench_pll | grep -v finish
    iverilog -g2012 -s bench_pll_cube -o bench_pll_cube /work/test/bench_pll_cube.v /work/src/pll_cube.v "$maker" 2>/dev/null && vvp bench_pll_cube | grep -v finish
    iverilog -g2012 -s bench_top -o bench_top /work/test/bench_top.v /work/src/top.v /work/src/pair.v /work/src/formats.v /work/src/hdmi_tx.v /work/src/pattern.v "$maker" 2>/dev/null && vvp bench_top | grep -v finish
    iverilog -g2012 -s bench_top_cube -o bench_top_cube /work/test/bench_top_cube.v /work/src/top_cube.v /work/src/pair.v /work/src/cube.v /work/src/cube_port.v /work/src/pre_filter.v /work/src/cube_sound.v /work/src/line_buf.v /work/src/enlarge.v /work/src/raisr_rom.v /work/src/raisr_3x.v /work/src/color_lut3d.v /work/src/formats.v /work/src/menu.v /work/src/menu_view.v /work/src/menu_text.v /work/src/pad.v /work/src/flash_cfg.v /work/src/uart_bridge.v /work/src/hdmi_tx.v "$maker" 2>/dev/null && vvp bench_top_cube | grep -v finish
    iverilog -g2012 -s GSR -s top_selftest -o top_selftest.vvp /work/src/top_selftest.v /work/src/pll_self.v /work/src/pll_cube.v /work/src/gc_synth.v /work/src/pair.v /work/src/cube.v /work/src/cube_port.v /work/src/pre_filter.v /work/src/cube_sound.v /work/src/line_buf.v /work/src/enlarge.v /work/src/raisr_rom.v /work/src/raisr_3x.v /work/src/color_lut3d.v /work/src/formats.v /work/src/menu.v /work/src/menu_view.v /work/src/menu_text.v /work/src/pad.v /work/src/flash_cfg.v /work/src/uart_bridge.v /work/src/hdmi_tx.v "$maker" 2>/dev/null && echo "ok   top_selftest elaborates cleanly with GW5A prim_sim"
else
    echo "SKIPPED: the whole design with the maker's models (set GOWIN_IDE)"
fi
