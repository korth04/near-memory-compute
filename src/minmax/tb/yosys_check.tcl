# Quick structural check of the RTL with the ORFS Yosys (no tech mapping).
# Run from flow/ (docker_shell mounts flow/ at /work):
#   util/docker_shell env TOP=top_a yosys -q -c /work/nmc-study/src/minmax/tb/yosys_check.tcl
yosys -import

set top $::env(TOP)
set src [file normalize [file dirname [info script]]/..]

read_liberty -lib $::env(FLOW_HOME)/platforms/sky130ram/sky130_sram_1rw1r_64x256_8/sky130_sram_1rw1r_64x256_8_TT_1p8V_25C.lib
read_verilog -sv $src/minmax_pkg.sv $src/reduce_engine.sv $src/cpu_stub.sv $src/cpu_side_a.sv $src/$top.sv
hierarchy -check -top $top
yosys proc
check -assert
synth -top $top
tee -o $src/tb/yosys_check_$top.rpt stat
