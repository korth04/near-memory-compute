# Shared by the minmax tops and hardened blocks (all use a port named clk).
#
# 4 ns (250 MHz) is the study clock for all RTL. 1.6 ns (~20 FO4, a modern
# CPU cycle in FO4) was the first choice, but the engine's stages need ~3.1 ns
# in sky130hd (flop overhead alone is ~0.6 ns), so it would have needed
# much finer pipelining. At 4 ns the engine meets timing as written, and the
# SRAM read (data valid ~0.5 ns after the falling edge) still leaves only
# ~1.4 ns of wire, so distance still costs cycles. ORFS repairs timing
# (buffering, upsizing) at this period, which is part of what distance costs.
# Compare energy per scan (power x cycles x period).
set clk_period 4.0
set clk_io_pct 0.2

create_clock -name clk -period $clk_period [get_ports clk]
set_clock_uncertainty 0.1 [get_clocks clk]

set non_clock_inputs [all_inputs -no_clocks]
set_input_delay [expr {$clk_period * $clk_io_pct}] -clock clk $non_clock_inputs
set_output_delay [expr {$clk_period * $clk_io_pct}] -clock clk [all_outputs]
