#!/bin/sh
# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
# Places the picture in the chip with the open tools and measures its speed. They cannot write the 3.3 V pairs of this
# board: the file for a real board comes from gowin.tcl.
# Runs in the tools container: tools/run.sh speed [seed]
# The build of 2026-12-26 of these tools crashes on any clocked GW5A design; the one of 12-22 works.
set -e
suite=${SUITE:-$(dirname "$(ls -d /oss/bin /oss/*/bin 2>/dev/null | head -1)")}
[ -x "$suite/bin/yosys" ] || { echo "set OSS_CAD to an oss-cad-suite folder for Linux"; exit 1; }
export PATH=$suite/bin:$PATH
seed=${1:-1}; d=/tmp/b$seed; mkdir -p $d; cd $d
yosys -q -l yosys.log -p "read_verilog -sv -DOPEN_TOOLS /work/src/top.v /work/src/pair.v /work/src/pll.v /work/src/hdmi_tx.v /work/src/pattern.v; synth_gowin -family gw5a -top top -json net.json" > /dev/null
nextpnr-himbaechel --json net.json --write pnr.json --device GW5A-LV25MG121NES --vopt family=GW5A-25A \
    --vopt cst=/work/src/open_tools.cst --vopt sspi_as_gpio --freq 148.75 --seed $seed --report report.json > pnr.log 2>&1 || { grep -i "error" -A3 pnr.log; exit 1; }
echo "seed $seed: $(grep "Max frequency" pnr.log | tail -1)"
