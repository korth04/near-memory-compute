# fft_f0's floorplan (fft_common/macros.tcl) plus the pipeline stations:
#   u_wst: half way between the SRAM top edge and the CPU side, horizontally
#          between the CPU side's centre (over dout1) and the port-0 station's
#          (over din0): the middle of the engine write path
#   u_rqs: (FFT_STATIONS=2) read request station, same height, 20 um east of
#          u_wst
#   u_rst: (FFT_STATIONS=2) FFT_NEAR_GAP um north of the SRAM, centred over
#          the read data pins (dout1), beside the port-0 station
source [file join [file dirname [info script]] .. fft_common macros.tcl]

set wst [master_size $block u_wst $dbu]
set wst_x [expr {$sram_x + ($dout1_center + $din0_center) / 2.0 - [lindex $wst 0] / 2.0}]
set wst_y [expr {$sram_y + $sram_h + $sep / 2.0 - [lindex $wst 1] / 2.0}]
place_macro -macro_name u_wst -location [list $wst_x $wst_y] -orientation R0
puts "fft: u_wst at ($wst_x, $wst_y)"

if { [$block findInst u_rst] ne "NULL" } {
  set rst [master_size $block u_rst $dbu]
  set rst_x [expr {$sram_x + $dout1_center - [lindex $rst 0] / 2.0}]
  set rst_y [expr {$sram_y + $sram_h + $gap}]
  place_macro -macro_name u_rst -location [list $rst_x $rst_y] -orientation R0
  puts "fft: u_rst at ($rst_x, $rst_y)"
}

if { [$block findInst u_rqs] ne "NULL" } {
  set rqs [master_size $block u_rqs $dbu]
  set rqs_x [expr {$wst_x + [lindex $wst 0] + 20}]
  set rqs_y [expr {$sram_y + $sram_h + $sep / 2.0 - [lindex $rqs 1] / 2.0}]
  place_macro -macro_name u_rqs -location [list $rqs_x $rqs_y] -orientation R0
  puts "fft: u_rqs at ($rqs_x, $rqs_y)"
}
