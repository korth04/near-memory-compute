# Extract what vcd_power.py needs to compute top-level power from simulation
# activity, for a finished minmax top level.
#
# Why not just read_vcd + report_power: OpenSTA spreads activity along the
# timing graph from ports and register outputs. Outputs of black-box macros
# (the SRAM, and hardened blocks whose abstract Liberty has no functions) are
# never reached, so every net they drive, and every buffer behind them, gets
# activity 0, and per-pin annotations there are ignored. At the top level
# that's every signal net. (Inside the blocks read_vcd works: activity starts
# at the block's own ports; use power.tcl there.)
#
# So instead, per top-level signal net and per active standard cell:
#   net:  total capacitance from the extracted parasitics (SPEF)
#   cell: internal power at activity 1.0 (one transition per clock cycle)
# each tagged with the RTL signal it carries, found by tracing through
# buffers to a hardened-block pin (block pin names match the RTL; this also
# sidesteps the SRAM's reversed bus order) or a top-level port.
# vcd_power.py scales these by each signal's toggle rate from the VCD.
#
#   util/docker_shell make DESIGN_CONFIG=/work/nmc-study/sky130hd/<top>/config.mk \
#     RUN_SCRIPT=/work/nmc-study/sky130hd/minmax_common/net_power_data.tcl run
# Output: $RESULTS_DIR/net_power_data.csv
source $::env(SCRIPTS_DIR)/load.tcl
load_design 6_final.odb 6_final.sdc
read_spef $::env(RESULTS_DIR)/6_final.spef
set_propagated_clock [all_clocks]

# Top-level report_power with ORFS's default activity, at full precision.
# Only its activity-independent or exact parts are used: the clock group
# (clock activity is known exactly), leakage, and the SRAM macro (fixed
# energy per clock edge). Must run before the activity override below.
report_power -digits 6 > $::env(RESULTS_DIR)/top_power_default.rpt

# Hardened block masters (their pins name the RTL signals). NMC_BLOCK_CELLS
# overrides the minmax list (the FFT post.sh sets it).
if { [info exists ::env(NMC_BLOCK_CELLS)] && $::env(NMC_BLOCK_CELLS) ne "" } {
  set block_cells $::env(NMC_BLOCK_CELLS)
} else {
  set block_cells {cpu_side_a cpu_stub reduce_engine rd_capture link_station cpu_ibex cpu_side_ia}
}
set scene [lindex [get_scenes] 0]

proc is_block_pin { pin } {
  global block_cells
  set inst [get_cells -quiet -of_objects $pin]
  return [expr {$inst ne "" && [lsearch -exact $block_cells [get_property $inst ref_name]] >= 0}]
}

proc is_buffer_inst { inst } {
  set lc [get_lib_cells -quiet -of_objects $inst]
  return [expr {$lc ne "" && ([get_property $lc is_buffer] || [get_property $lc is_inverter])}]
}

# RTL identity of a net: a hardened-block pin on it, else search forward
# through buffers, else backward through buffers, else a top-level port.
proc net_identity { net { depth 0 } { dir both } } {
  # (repeater chains grow with distance: 64 was enough up to 2 mm only)
  if { $depth > 512 } { return "" }
  set port ""
  foreach pin [get_pins -quiet -of_objects $net] {
    if { [is_block_pin $pin] } { return [get_full_name $pin] }
  }
  foreach p [get_ports -quiet -of_objects $net] { set port [get_full_name $p] }
  if { $dir ne "back" } {
    foreach pin [get_pins -quiet -of_objects $net] {
      if { [get_property $pin direction] ne "input" } { continue }
      set inst [get_cells -of_objects $pin]
      if { ![is_buffer_inst $inst] } { continue }
      foreach out [get_pins -quiet -of_objects $inst -filter "direction == output"] {
        set id [net_identity [get_nets -of_objects $out] [expr {$depth + 1}] fwd]
        if { $id ne "" } { return $id }
      }
    }
  }
  if { $dir ne "fwd" } {
    foreach pin [get_pins -quiet -of_objects $net] {
      if { [get_property $pin direction] ne "output" } { continue }
      set inst [get_cells -of_objects $pin]
      if { ![is_buffer_inst $inst] } { continue }
      foreach in [get_pins -quiet -of_objects $inst -filter "direction == input"] {
        set id [net_identity [get_nets -of_objects $in] [expr {$depth + 1}] back]
        if { $id ne "" } { return $id }
      }
    }
  }
  return $port
}

# Capacitance (F) with the SPEF parasitics: total, and the pin part
# (wire = total - pin). Routed lengths come from the DEF (analyze.py).
proc net_caps { net } {
  global scene
  return [list [$net capacitance $scene max] [$net pin_capacitance $scene max]]
}
# Pass 1: which nets to report, their RTL identity, and the standard cells
# driving them. Clock nets (clk and the CTS clknet_*) are left to
# report_power, which handles clock activity correctly.
set signal_nets {}
set active_cells {}
foreach net [get_nets *] {
  set name [get_full_name $net]
  if { [string match clknet* $name] || $name eq "clk" } { continue }
  # Skip supplies before querying ports: in this OpenROAD build,
  # get_ports -filter "direction == ..." on the VDD port crashes (signal 11).
  if { [$net is_power] || [$net is_ground] } { continue }
  set drivers [get_pins -quiet -of_objects $net -filter "direction == output"]
  if { $drivers eq "" && [get_ports -quiet -of_objects $net -filter "direction == input"] eq "" } { continue }
  set id [net_identity $net]
  lappend signal_nets [list $net $id]
  foreach d $drivers {
    set inst [get_cells -of_objects $d]
    if { [is_block_pin $d] || [string match "sky130_sram_*" [get_property $inst ref_name]] } { continue }
    lappend active_cells [list $inst $id $name]
  }
}

set out [open $::env(RESULTS_DIR)/net_power_data.csv w]
# cell_int: value = internal power (W) at activity 1, net = its output net
# net:      value = total C (F), pin_cap = pin part (F)
puts $out "kind,name,identity,value,net,pin_cap"

# Pass 2: cell internal power (W) at activity 1.0. Global activity overrides
# all propagation, so this is a clean per-transition measure. Power queries
# run before the direct capacitance calls below.
set_power_activity -global -activity 1.0 -duty 0.5
set insts {}
foreach entry $active_cells { lappend insts [lindex $entry 0] }
# report_power output isn't captured by with_output_to_variable; use a file.
set rpt_file $::env(RESULTS_DIR)/net_power_cells.rpt
report_power -instances $insts -digits 6 > $rpt_file
set fh [open $rpt_file]
set rpt [read $fh]
close $fh
set internal [dict create]
foreach line [split $rpt "\n"] {
  if { [llength $line] == 5 && [string is double -strict [lindex $line 0]] } {
    dict set internal [lindex $line 4] [lindex $line 0]
  }
}
foreach entry $active_cells {
  lassign $entry inst id onet
  set name [get_full_name $inst]
  if { ![dict exists $internal $name] } { error "no power line for $name" }
  puts $out "cell_int,$name,$id,[dict get $internal $name],$onet,"
}

# Pass 3: net capacitance (F), pin + wire, with the SPEF parasitics.
foreach entry $signal_nets {
  lassign $entry net id
  set name [get_full_name $net]
  lassign [net_caps $net] ctot cpin
  puts $out "net,$name,$id,$ctot,$name,$cpin"
}
close $out
puts "net_power_data: wrote $::env(RESULTS_DIR)/net_power_data.csv ([llength $signal_nets] nets, [llength $active_cells] cells)"
