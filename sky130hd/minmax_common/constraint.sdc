# Shared by the minmax tops and hardened blocks (all use a port named clk).
#
# 20 ns is deliberately relaxed: with no violations to repair, A and B get no
# timing-repair buffers that would skew the power comparison, and path delay
# can be read directly as period - slack. Compare energy per scan
# (power x cycles x period), which doesn't depend on the period chosen.
set clk_period 20.0
set clk_io_pct 0.2

create_clock -name clk -period $clk_period [get_ports clk]
set_clock_uncertainty 0.1 [get_clocks clk]

set non_clock_inputs [all_inputs -no_clocks]
set_input_delay [expr {$clk_period * $clk_io_pct}] -clock clk $non_clock_inputs
set_output_delay [expr {$clk_period * $clk_io_pct}] -clock clk [all_outputs]
