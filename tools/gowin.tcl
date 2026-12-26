# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
# With the official tool, from the project folder:   gw_sh tools/gowin.tcl A          revision of the chip, A or B
#                                                      gw_sh tools/gowin.tcl A whole    spare version at 150 MHz
set revision [expr {[lsearch $argv B] >= 0 ? "B" : "A"}]
set whole [expr {[lsearch $argv whole] >= 0}]
set name image1080p_$revision[expr {$whole ? "_150" : ""}]
file mkdir build
create_project -name $name -dir build -pn GW5A-LV25MG121NC1/I0 -device_version $revision -force
set in [open ../../src/pll.v]; set text [read $in]; close $in
set out [open pll.v w]; if {$whole} { puts $out "`define WHOLE" }; puts -nonewline $out $text; close $out
add_file [file normalize pll.v]
foreach file {top.v pair.v hdmi_tx.v pattern.v primer25k.cst timing.sdc} { add_file [file normalize ../../src/$file] }
set_option -top_module top
set_option -verilog_std sysv2017
set_option -use_sspi_as_gpio 1
set_option -use_ready_as_gpio 1
set_option -use_cpu_as_gpio 1
set_option -timing_driven 1
set_option -gen_text_timing_rpt 1
run all
