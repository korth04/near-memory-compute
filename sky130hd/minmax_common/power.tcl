# Power of a finished minmax design (top or hardened block) using switching
# activity from simulation instead of ORFS's default activity guess.
#
#   util/docker_shell make DESIGN_CONFIG=/work/nmc-study/sky130hd/<design>/config.mk \
#     RUN_SCRIPT=/work/nmc-study/sky130hd/minmax_common/power.tcl \
#     MINMAX_VCD=/work/nmc-study/src/minmax/tb/build/top_a/top_a_loop.vcd \
#     MINMAX_VCD_SCOPE=tb_minmax/dut run
#
# For a block, point DESIGN_CONFIG at the block's config.mk and extend the
# scope to the block's instance, e.g. tb_minmax/dut/u_cpu.
#
# The VCD (make vcd in src/minmax/tb) covers only the loop-mode window:
# back-to-back full 256-word scans, i.e. steady-state operation.
source $::env(SCRIPTS_DIR)/load.tcl
load_design 6_final.odb 6_final.sdc
read_spef $::env(RESULTS_DIR)/6_final.spef
set_propagated_clock [all_clocks]

read_vcd -scope $::env(MINMAX_VCD_SCOPE) $::env(MINMAX_VCD)

puts "\n==== activity annotation ($::env(DESIGN_NAME), scope $::env(MINMAX_VCD_SCOPE))"
report_activity_annotation

puts "\n==== power ($::env(DESIGN_NAME))"
report_power -digits 6

set macros [get_cells -filter "is_macro == true" *]
if { [llength $macros] > 0 } {
  puts "\n==== power per macro instance"
  report_power -instances $macros -digits 6
}
