# Shared by the ibex minmax tops (top_is, top_ia, top_ib) and their blocks
# (all use a port named clk). Same as minmax_common/constraint.sdc except
# the period.
#
# 10 ns (100 MHz), DECIDED 2026-11-13: ibex_core alone at 4 ns (the stub
# study's clock) failed by 4.72 ns after CTS; its own critical path (fetched
# instruction -> branch target -> prefetch fetch address) needs ~8.7 ns in
# sky130hd (report_clock_min_period 8.72 ns; ORFS's ibex targets 8 ns).
# One clock for everything, with margin. At this period the SRAM read has a
# ~4.5 ns half cycle, so distance rarely costs register stages.
set clk_period 10.0
set clk_io_pct 0.2

create_clock -name clk -period $clk_period [get_ports clk]
set_clock_uncertainty 0.1 [get_clocks clk]

set non_clock_inputs [all_inputs -no_clocks]
set_input_delay [expr {$clk_period * $clk_io_pct}] -clock clk $non_clock_inputs
set_output_delay [expr {$clk_period * $clk_io_pct}] -clock clk [all_outputs]
