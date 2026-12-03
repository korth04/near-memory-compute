# fft_f3's floorplan (fft_common/macros.tcl) plus the command station:
#   u_cst: centred over dout1 (as u_cpu and u_near), half way between the top
#          edge of the engine block and the bottom edge of the CPU side, so
#          start/src/dst and done cross two equal halves.
source [file join [file dirname [info script]] .. fft_common macros.tcl]

set near_h [lindex [master_size $block u_near $dbu] 1]
set cst [master_size $block u_cst $dbu]
set near_top [expr {$sram_y + $sram_h + $gap + $near_h}]
set cpu_bot  [expr {$sram_y + $sram_h + $sep}]
set cst_x [expr {$sram_x + $dout1_center - [lindex $cst 0] / 2.0}]
set cst_y [expr {($near_top + $cpu_bot) / 2.0 - [lindex $cst 1] / 2.0}]
place_macro -macro_name u_cst -location [list $cst_x $cst_y] -orientation R0
puts "fft: u_cst at ($cst_x, $cst_y), halves [expr {($cpu_bot - $near_top - [lindex $cst 1]) / 2.0}] um"
