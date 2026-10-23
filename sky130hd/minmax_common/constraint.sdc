# Shared by the minmax tops and hardened blocks (all use a port named clk).
#
# 1.6 ns (625 MHz) is the study clock for all RTL: about 20 FO4 inverter
# delays in sky130hd (FO4 ~80 ps, TT), the cycle length of a modern CPU
# expressed in FO4 rather than in GHz. At this period ORFS repairs timing
# (buffering, upsizing), which is part of what distance costs. Compare energy
# per scan (power x cycles x period).
set clk_period 1.6
set clk_io_pct 0.2

create_clock -name clk -period $clk_period [get_ports clk]
set_clock_uncertainty 0.1 [get_clocks clk]

set non_clock_inputs [all_inputs -no_clocks]
set_input_delay [expr {$clk_period * $clk_io_pct}] -clock clk $non_clock_inputs
set_output_delay [expr {$clk_period * $clk_io_pct}] -clock clk [all_outputs]
