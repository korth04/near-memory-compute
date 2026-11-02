# Quick structural check of the RTL with the ORFS Yosys (no tech mapping).
# Run from flow/ (docker_shell mounts flow/ at /work):
#   util/docker_shell bash /work/nmc-study/src/fft/tb/yosys_check.sh
# Checks every top (FFT_TOP from yosys_check.sh). For timing, use the real
# ORFS flow (sky130hd/fft_engine_check, sky130hd/fft_*).
yosys -import

set src [file normalize [file dirname [info script]]/..]
set top $::env(FFT_TOP)

read_liberty -lib $::env(FLOW_HOME)/platforms/sky130ram/sky130_sram_1rw1r_64x256_8/sky130_sram_1rw1r_64x256_8_TT_1p8V_25C.lib
read_verilog -sv $src/fft_pkg.sv $src/fft_cos_rom.sv $src/fft_twiddle.sv $src/fft_csa.sv \
  $src/fft_bfly_mul.sv $src/fft_core.sv $src/fft_engine.sv $src/fft_port0_mux.sv \
  $src/fft_cpu_stub.sv $src/fft_p0_station.sv $src/fft_cpu_side_f0.sv $src/fft_top_f0.sv \
  $src/fft_near_f2.sv $src/fft_cpu_side_f2.sv $src/fft_top_f2.sv \
  $src/fft_near_f3.sv $src/fft_top_f3.sv
hierarchy -check -top $top
yosys proc
check -assert
synth -top $top
tee -o $src/tb/yosys_check_$top.rpt stat
