# Layout picture of a finished FFT top level with the nets between blocks,
# SRAM and I/O highlighted by function (FFT version of
# minmax_common/layout_image.tcl). Needs net_power_data.csv (fft post.sh) for
# each net's RTL identity (the block pin or port it carries, traced through
# repeaters).
#
#   util/docker_shell make DESIGN_CONFIG=/work/nmc-study/sky130hd/fft_<v>/config.mk \
#     FLOW_VARIANT=<variant> RUN_SCRIPT=/work/nmc-study/sky130hd/fft_common/layout_image.tcl \
#     RUN_LOG_NAME_STEM=layout_image run
# Output: $REPORTS_DIR/fft_layout.webp.png (save_image appends .png)
#
# Highlight groups (OpenROAD's fixed colors; see results/README.md legend):
#   0 SRAM read data (dout1)          1 SRAM read request (addr1, csb1)
#   2 command (start, src, dst)       3 done
#   4 writes (port 0 into the SRAM, and F0's engine writes to the station)
#   5 multiplier traffic (F2: d, e out; y back)
#   6 CPU port-0 traffic (input load, read-back)
source $::env(SCRIPTS_DIR)/load.tcl
load_design 6_final.odb 6_final.sdc

proc group_index { identity } {
  set pin [lindex [split $identity /] end]
  regsub {\[[0-9]+\]$} $pin {} pin
  switch -regexp -- $pin {
    {^(sram_dout1|sram_rd_data|cpu_rd_data)$}         { return 0 }
    {^(sram_addr1|sram_csb1|cpu_rd_csb|cpu_rd_addr)$} { return 1 }
    {^(eng_start|eng_src|eng_dst|start|src_base|dst_base|sram_start|sram_src|sram_dst)$} { return 2 }
    {^(eng_done|done|sram_done)$}                     { return 3 }
    {^(sram_dout0|cpu_dout0|cpu_csb0|cpu_web0|cpu_wmask0|cpu_addr0|cpu_din0)$} { return 6 }
    {^(sram_csb0|sram_web0|sram_wmask0|sram_addr0|sram_din0|eng_wr_en|eng_wr_addr|eng_wr_data|sram_wr_en|sram_wr_addr|sram_wr_data)$} { return 4 }
    {^mul_}                                           { return 5 }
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
set ::fft_groups $by_group
dict for {g nets} $by_group { puts "fft layout: group $g, [llength $nets] nets" }

proc fft_save {} {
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
  dict for {g nets} $::fft_groups {
    foreach n $nets {
      set net [[ord::get_db_block] findNet $n]
      if { $net ne "NULL" } { gui::highlight_net $n $g }
    }
  }
  set h [ord::dbu_to_microns [[[ord::get_db_block] getBBox] getDY]]
  save_image -resolution [expr {$h / 1000.0}] $::env(REPORTS_DIR)/fft_layout.webp
}

gui::show "fft_save" false
puts "fft: wrote $::env(REPORTS_DIR)/fft_layout.webp"
