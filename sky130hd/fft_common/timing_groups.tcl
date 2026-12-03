# FFT interface groups for minmax_common/timing.tcl (NMC_TIMING_GROUPS_TCL).
# Pins that don't exist in a variant match nothing and the group is skipped:
#   F0: u_cpu (stub + engine), u_p0 (port-0 station)
#   F2: u_cpu (stub + multiplier), u_near (fft_core + port-0 mux)
#   F3: u_cpu (stub), u_near (engine + port-0 mux)
#   F0 stations: u_wst (write), u_rqs (read request), u_rst (read data)
#   F3 station: u_cst (command/done; command and done then cover its engine half)
set groups [list \
  read_data    through [get_pins -quiet u_sram/dout1*] \
  read_req     to      [get_pins -quiet {u_sram/addr1* u_sram/csb1}] \
  write        to      [get_pins -quiet {u_sram/addr0* u_sram/din0* u_sram/csb0 u_sram/web0 u_sram/wmask0*}] \
  eng_write    through [get_pins -quiet {u_p0/eng_wr_en u_p0/eng_wr_addr* u_p0/eng_wr_data* u_wst/eng_wr_en u_wst/eng_wr_addr* u_wst/eng_wr_data*}] \
  read_data_st through [get_pins -quiet u_rst/cpu_rd_data*] \
  read_req_st  through [get_pins -quiet {u_rqs/cpu_rd_csb u_rqs/cpu_rd_addr*}] \
  mul_out      through [get_pins -quiet {u_cpu/mul_v u_cpu/mul_d* u_cpu/mul_e*}] \
  mul_back     through [get_pins -quiet {u_near/mul_yv u_near/mul_y*}] \
  command      through [get_pins -quiet {u_near/start u_near/src_base* u_near/dst_base*}] \
  done         through [get_pins -quiet u_near/done] \
  command_st   through [get_pins -quiet {u_cst/eng_start u_cst/eng_src* u_cst/eng_dst*}] \
  done_st      through [get_pins -quiet u_cst/eng_done] \
  cpu_port0    through [get_pins -quiet {u_near/cpu_csb0 u_near/cpu_web0 u_near/cpu_wmask0* u_near/cpu_addr0* u_near/cpu_din0* u_p0/cpu_csb0 u_p0/cpu_web0 u_p0/cpu_wmask0* u_p0/cpu_addr0* u_p0/cpu_din0*}] \
  cpu_readback through [get_pins -quiet u_cpu/sram_dout0*] \
]
