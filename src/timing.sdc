create_clock -name clk_50m -period 20 -waveform {0 10} [get_ports {clk_50m}]
create_generated_clock -name clk -source [get_ports {clk_50m}] -master_clock clk_50m -multiply_by 119 -divide_by 40 [get_pins {pll/plla/CLKOUT0}]
create_generated_clock -name clk_x5 -source [get_ports {clk_50m}] -master_clock clk_50m -multiply_by 119 -divide_by 8 [get_pins {pll/plla/CLKOUT1}]
report_max_frequency -mod_ins {tx pattern}
