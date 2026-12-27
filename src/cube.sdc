create_clock -name clk54 -period 18.519 -waveform {0 9.2595} [get_ports {clk54}]
create_generated_clock -name clk -source [get_ports {clk54}] -master_clock clk54 -multiply_by 300 -divide_by 91 [get_pins {pll/second/CLKOUT0}]
create_generated_clock -name clk_x5 -source [get_ports {clk54}] -master_clock clk54 -multiply_by 1500 -divide_by 91 [get_pins {pll/second/CLKOUT1}]
set_clock_groups -asynchronous -group [get_clocks {clk54}] -group [get_clocks {clk clk_x5}]
set_false_path -from [get_regs {oser_reset*}] -to [get_pins {*serializer/RESET}]
report_max_frequency -mod_ins {cube}
