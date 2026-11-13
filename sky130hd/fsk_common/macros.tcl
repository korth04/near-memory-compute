# Stockham FFT floorplan: fft_common/macros.tcl for the 128x256 SRAM
# (1141.72 x 632.475 um):
#   u_sram: south, read port (top edge) facing north
#   u_near: (F2, F3) FFT_NEAR_GAP um north of the SRAM, centred over dout1
#   u_p0:   (F0 only, port-0 station) FFT_NEAR_GAP um north of the SRAM,
#           centred over the write data pins (din0)
#   u_cpu:  FFT_SEPARATION um north of the SRAM, centred over dout1
#
# The SRAM's write port is on its other (south) edge: din0 at y = 2.7 um,
# x = 229-971 um inside the macro. The macro obstructs met1-met3 only, so
# write wires from any block in the north run over it on met4, adding about
# the macro height (632 um) to every write wire in every variant.
set sep $::env(FFT_SEPARATION)
set gap $::env(FFT_NEAR_GAP)

set block [ord::get_db_block]
set dbu [$block getDbUnitsPerMicron]

set sram_x 79.58
set sram_y 59.84
# dout1[0] .. dout1[127] span x = 216.9 .. 925.2 inside the macro LEF.
set dout1_center 571.1
# din0 pins span x = 228.9 .. 970.7 on the south edge.
set din0_center 599.8

proc master_size { block name dbu } {
  set m [[$block findInst $name] getMaster]
  return [list [expr {[$m getWidth] / double($dbu)}] [expr {[$m getHeight] / double($dbu)}]]
}
set sram_h [lindex [master_size $block u_sram $dbu] 1]
set cpu_w  [lindex [master_size $block u_cpu $dbu] 0]

set cpu_x [expr {$sram_x + $dout1_center - $cpu_w / 2.0}]
set cpu_y [expr {$sram_y + $sram_h + $sep}]

place_macro -macro_name u_sram -location [list $sram_x $sram_y] -orientation R0
place_macro -macro_name u_cpu -location [list $cpu_x $cpu_y] -orientation R0
puts "fsk: u_sram at ($sram_x, $sram_y), u_cpu at ($cpu_x, $cpu_y), separation $sep um"

if { [$block findInst u_near] ne "NULL" } {
  set near_w [lindex [master_size $block u_near $dbu] 0]
  set near_x [expr {$sram_x + $dout1_center - $near_w / 2.0}]
  set near_y [expr {$sram_y + $sram_h + $gap}]
  place_macro -macro_name u_near -location [list $near_x $near_y] -orientation R0
  puts "fsk: u_near at ($near_x, $near_y), gap $gap um"
}

if { [$block findInst u_p0] ne "NULL" } {
  set p0_w [lindex [master_size $block u_p0 $dbu] 0]
  set p0_x [expr {$sram_x + $din0_center - $p0_w / 2.0}]
  set p0_y [expr {$sram_y + $sram_h + $gap}]
  place_macro -macro_name u_p0 -location [list $p0_x $p0_y] -orientation R0
  puts "fsk: u_p0 at ($p0_x, $p0_y), gap $gap um"
}
