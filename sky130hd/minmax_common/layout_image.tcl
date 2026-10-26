# Layout picture of a finished minmax top level with the nets that cross
# between CPU side and memory highlighted by function. Needs
# net_power_data.csv (post.sh) for each net's RTL identity.
#
#   util/docker_shell make DESIGN_CONFIG=/work/nmc-study/sky130hd/<top>/config.mk \
#     FLOW_VARIANT=<variant> RUN_SCRIPT=/work/nmc-study/sky130hd/minmax_common/layout_image.tcl \
#     RUN_LOG_NAME_STEM=layout_image run
# Output: $REPORTS_DIR/minmax_layout.webp.png (save_image appends .png)
#
# Highlight groups and OpenROAD's fixed colors for them:
#   0 read data (green)   1 read request (yellow)   2 command (cyan)
#   3 result (magenta)    4 write (red)
source $::env(SCRIPTS_DIR)/load.tcl
load_design 6_final.odb 6_final.sdc

proc group_index { identity } {
  set pin [lindex [split $identity /] end]
  regsub {\[[0-9]+\]$} $pin {} pin
  switch -regexp -- $pin {
    {^(sram_dout1?|rd_data_[io])$}                   { return 0 }
    {^(sram_addr1?|sram_csb1?|rd_req_[io])$}         { return 1 }
    {^sram_\w+0$}                                     { return 4 }
    {^(eng_start|eng_op|eng_base|eng_len|start|op|base_addr|len_words)$} { return 2 }
    {^(eng_done|eng_result|done|result|busy)$}        { return 3 }
  }
  return -1
}

set fh [open $::env(RESULTS_DIR)/net_power_data.csv]
gets $fh
set by_group [dict create]
while { [gets $fh line] >= 0 } {
  lassign [split $line ,] kind name identity
  if { $kind ne "net" } { continue }
  set g [group_index $identity]
  if { $g >= 0 } { dict lappend by_group $g $name }
}
close $fh
set ::minmax_groups $by_group

proc minmax_save {} {
  gui::clear_highlights -1
  gui::clear_selections
  gui::fit
  gui::set_display_controls "*" visible false
  gui::set_display_controls "Layers/*" visible true
  gui::set_display_controls "Nets/*" visible true
  gui::set_display_controls "Nets/Power" visible false
  gui::set_display_controls "Nets/Ground" visible false
  gui::set_display_controls "Instances/*" visible true
  gui::set_display_controls "Instances/Physical/*" visible false
  gui::set_display_controls "Shape Types/*" visible true
  gui::set_display_controls "Misc/Scale bar" visible true
  gui::set_display_controls "Misc/Instances/Names" visible true
  # dim everything that is not highlighted
  gui::set_display_controls "Nets/Signal" visible false
  gui::set_display_controls "Nets/Clock" visible true
  dict for {g nets} $::minmax_groups {
    foreach n $nets {
      set net [[ord::get_db_block] findNet $n]
      if { $net ne "NULL" } { gui::highlight_net $n $g }
    }
  }
  set h [ord::dbu_to_microns [[[ord::get_db_block] getBBox] getDY]]
  save_image -resolution [expr {$h / 1000.0}] $::env(REPORTS_DIR)/minmax_layout.webp
}

gui::show "minmax_save" false
puts "minmax: wrote $::env(REPORTS_DIR)/minmax_layout.webp"
