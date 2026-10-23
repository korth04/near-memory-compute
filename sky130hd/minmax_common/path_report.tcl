# Worst setup and hold path of each interface that crosses the chip, for a
# finished minmax top level, optionally re-timed at a different clock period.
#
#   util/docker_shell make DESIGN_CONFIG=/work/nmc-study/sky130hd/<top>/config.mk \
#     RUN_SCRIPT=/work/nmc-study/sky130hd/minmax_common/path_report.tcl \
#     RUN_LOG_NAME_STEM=path_report PATH_PERIOD=1.6 run
#
# Re-timing a layout built for another period is an estimate: wire and cell
# delays are unchanged, but ORFS never repaired timing for the new period, so
# slacks are pessimistic (no extra buffering or upsizing was done).
source $::env(SCRIPTS_DIR)/load.tcl
load_design 6_final.odb 6_final.sdc
read_spef $::env(RESULTS_DIR)/6_final.spef

if { [info exists ::env(PATH_PERIOD)] && $::env(PATH_PERIOD) ne "" } {
  create_clock -name clk -period $::env(PATH_PERIOD) [get_ports clk]
  set_clock_uncertainty 0.1 [get_clocks clk]
}
set_propagated_clock [all_clocks]
puts "minmax path_report: $::env(DESIGN_NAME), clock period [get_property [get_clocks clk] period] ns"

# name -> {through|to pins}
set groups [list \
  read_data  through [get_pins -quiet u_sram/dout1*] \
  read_req   to      [get_pins -quiet {u_sram/addr1* u_sram/csb1}] \
  write      to      [get_pins -quiet {u_sram/addr0* u_sram/din0* u_sram/csb0 u_sram/web0 u_sram/wmask0*}] \
  eng_cmd    through [get_pins -quiet {u_eng/start u_eng/base_addr* u_eng/len_words*}] \
  eng_result through [get_pins -quiet {u_eng/done u_eng/result*}] \
]

foreach {name how pins} $groups {
  if { [llength $pins] == 0 } { continue }
  foreach delay {max min} {
    puts "\n==== $name $delay"
    report_checks -path_delay $delay -$how $pins -format full_clock_expanded \
      -fields {fanout cap slew} -digits 3
  }
}
