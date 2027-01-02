# SPDX-FileCopyrightText: 2026 SpiLiam
# SPDX-License-Identifier: CERN-OHL-S-2.0
# Source: https://github.com/SpiLiam/OpenCubeHDMI
# Speed and room of the whole chip, with the official tool, from the project folder: gw_sh tools/gowin_cube.tcl A   (or B)
# With "board" after it: the pins of a real board instead of free ones.
set revision [expr {[lsearch $argv B] >= 0 ? "B" : "A"}]
set pins [expr {[lsearch $argv board] >= 0 ? "primer25k_cube.cst" : "cube_room.cst"}]
file mkdir build
create_project -name cube_$revision -dir build -pn GW5A-LV25MG121NC1/I0 -device_version $revision -force
foreach file [list top_cube.v pll_cube.v pair.v cube.v cube_port.v pre_filter.v cube_sound.v line_buf.v enlarge.v raisr_rom.v raisr_3x.v color_lut3d.v formats.v hdmi_tx.v menu.v menu_view.v menu_text.v pad.v flash_cfg.v uart_bridge.v $pins cube.sdc] {
    add_file [file normalize ../../src/$file]
}
set_option -top_module top_cube
set_option -verilog_std sysv2017
set_option -use_sspi_as_gpio 1
set_option -use_ready_as_gpio 1
set_option -use_cpu_as_gpio 1
set_option -use_mspi_as_gpio 1
set_option -timing_driven 1
set_option -global_freq 200
set_option -route_maxfan 32
set_option -place_option 2
set_option -route_option 2
set_option -clock_route_order 1
set_option -gen_text_timing_rpt 1
run all
