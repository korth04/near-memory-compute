# ORFS ibex SDC at the study clock (4 ns) with the study's IO budget (20%)
# and uncertainty (0.1 ns); ORFS's own uses 8 ns and a 1.095 ns latency.
current_design ibex_core
set clk_period 4.0
set clk_io_pct 0.2
create_clock -name clk -period $clk_period [get_ports clk_i]
set_clock_uncertainty 0.1 [get_clocks clk]
set non_clock_inputs [all_inputs -no_clocks]
set_input_delay [expr {$clk_period * $clk_io_pct}] -clock clk $non_clock_inputs
set_output_delay [expr {$clk_period * $clk_io_pct}] -clock clk [all_outputs]
