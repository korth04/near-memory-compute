# Timing of every interface that crosses the chip, for a finished minmax top
# level, as numbers (results/.../timing.csv) plus full path reports (log).
#
#   util/docker_shell make DESIGN_CONFIG=/work/nmc-study/sky130hd/<top>/config.mk \
#     FLOW_VARIANT=<variant> RUN_SCRIPT=/work/nmc-study/sky130hd/minmax_common/timing.tcl \
#     RUN_LOG_NAME_STEM=timing run
#
# Same setup as ORFS's final report: routed parasitics (SPEF), propagated
# clocks. The hardened blocks are timed through their abstract Liberty: a
# block input's setup/hold already includes the block-internal path to its
# flop and the block's own clock-tree delay (min/max_clock_tree_path).
#
# CSV columns, per group and check (max = setup, min = hold), worst path:
#   slack, data arrival, data required (ns, from time 0 of the launch edge)
#   launch_edge     ideal edge that launches (SRAM read data: falling edge)
#   start_arrival   arrival at the path's first pin: launch edge + clock
#                   latency + clk->Q (or SRAM clk->dout)
#   wire_delay      arrival - start_arrival: wires and repeaters
#   src_latency     clock network delay to the launching instance
#   clk_to_q        start_arrival - launch_edge - src_latency
#   tgt_latency     clock network delay to the capturing instance
#   margin          setup or hold requirement of the endpoint
#   n_repeaters     buffer/inverter stages on the path
#   nets            the path's nets, ';'-separated (lengths come from the DEF)
source $::env(SCRIPTS_DIR)/load.tcl
load_design 6_final.odb 6_final.sdc
read_spef $::env(RESULTS_DIR)/6_final.spef
set_propagated_clock [all_clocks]

set period [get_property [get_clocks clk] period]
puts "minmax timing: $::env(DESIGN_NAME) $::env(FLOW_VARIANT), clock period $period ns"

# Interface groups: name, how (through / to), pins. NMC_TIMING_GROUPS_TCL
# names a file that sets $groups instead (the FFT uses this); default minmax.
if { [info exists ::env(NMC_TIMING_GROUPS_TCL)] && $::env(NMC_TIMING_GROUPS_TCL) ne "" } {
  source $::env(NMC_TIMING_GROUPS_TCL)
} else {
  set groups [list \
    read_data     through [get_pins -quiet u_sram/dout1*] \
    read_data_cap through [get_pins -quiet u_cap/rd_data_o*] \
    read_req      to      [get_pins -quiet {u_sram/addr1* u_sram/csb1}] \
    write         to      [get_pins -quiet {u_sram/addr0* u_sram/din0* u_sram/csb0 u_sram/web0 u_sram/wmask0*}] \
    command       through [get_pins -quiet {u_eng/start u_eng/op u_eng/base_addr* u_eng/len_words*}] \
    result        through [get_pins -quiet {u_eng/done u_eng/result*}] \
  ]
}

proc is_repeater { pin } {
  set inst [get_cells -quiet -of_objects $pin]
  if { $inst eq "" } { return 0 }
  set lc [get_lib_cells -quiet -of_objects $inst]
  if { $lc eq "" } { return 0 }
  if { [get_property $pin direction] ne "output" } { return 0 }
  return [expr {[get_property $lc is_buffer] || [get_property $lc is_inverter]}]
}

proc path_nets { pins } {
  set nets {}
  foreach pin $pins {
    set net [get_nets -quiet -of_objects $pin]
    if { $net ne "" && [lsearch -exact $nets [get_full_name $net]] < 0 } {
      lappend nets [get_full_name $net]
    }
  }
  return [join $nets ";"]
}

set csv [open $::env(RESULTS_DIR)/timing.csv w]
puts $csv "group,check,slack,arrival,required,launch_edge,start_arrival,wire_delay,src_latency,clk_to_q,tgt_latency,margin,n_repeaters,startpoint,endpoint,nets"

foreach {name how pins} $groups {
  if { [llength $pins] == 0 } { continue }
  foreach delay {max min} {
    set pe [lindex [find_timing_paths -$how $pins -path_delay $delay] 0]
    if { $pe eq "" } { continue }
    set points [get_property $pe points]
    set pts {}
    foreach pt $points { lappend pts [get_property $pt pin] }
    set start_arr [get_property [lindex $points 0] arrival]
    set nrep 0
    foreach pin $pts { if { [is_repeater $pin] } { incr nrep } }
    set sp [get_full_name [get_property $pe startpoint]]
    set ep [get_full_name [get_property $pe endpoint]]
    # PathEnd methods return seconds (OpenSTA's internal unit)
    set tgt [expr {[$pe target_clk_delay] * 1e9}]
    set arr [expr {[$pe data_arrival_time] * 1e9}]
    set req [expr {[$pe data_required_time] * 1e9}]
    set margin [expr {[$pe margin] * 1e9}]
    set slack [get_property $pe slack]
    # Done with $pe: the pin arrival query below re-runs the search, which
    # frees the PathEnd (using it afterwards crashes OpenROAD).
    # launch edge: falling for the SRAM's read data, else rising (time 0).
    # Launch clock latency = clock arrival at the start instance's clock pin
    # minus the ideal edge.
    set fall [string match u_sram/dout* $sp]
    set launch [expr {$fall ? $period / 2.0 : 0.0}]
    set sinst [lindex [split $sp /] 0]
    if { $sinst eq "u_sram" } {
      set ckpin [expr {[string match u_sram/*1* $sp] ? "u_sram/clk1" : "u_sram/clk0"}]
    } else {
      set ckpin $sinst/clk
    }
    set src [expr {[get_property [get_pins $ckpin] arrival_${delay}_[expr {$fall ? "fall" : "rise"}]] - $launch}]
    puts $csv [format "%s,%s,%.4f,%.4f,%.4f,%.3f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%d,%s,%s,%s" \
      $name $delay $slack $arr $req $launch $start_arr [expr {$arr - $start_arr}] \
      $src [expr {$start_arr - $launch - $src}] $tgt $margin $nrep $sp $ep [path_nets $pts]]
    puts "\n==== $name [expr {$delay eq "max" ? "setup" : "hold"}]"
    report_checks -$how $pins -path_delay $delay -format full_clock_expanded \
      -fields {fanout cap slew} -digits 3
  }
}
close $csv

puts "\n==== summary"
report_wns
report_tns
report_worst_slack -max
report_worst_slack -min
puts "minmax: wrote $::env(RESULTS_DIR)/timing.csv"
