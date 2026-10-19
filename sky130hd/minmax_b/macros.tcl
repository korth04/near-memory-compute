# Version B floorplan. Same SRAM position and CPU location as version A
# (minmax_a/macros.tcl), so the only geometric difference is where the
# engine sits:
#   u_sram: south, read port (top edge) facing north
#   u_eng:  MINMAX_ENGINE_GAP um north of the SRAM, centred over dout1
#   u_cpu:  MINMAX_SEPARATION um north of the SRAM, centred over dout1
#           (bottom edge at the same y as A's CPU-side block)
set sep $::env(MINMAX_SEPARATION)
set gap $::env(MINMAX_ENGINE_GAP)

set block [ord::get_db_block]
set dbu [$block getDbUnitsPerMicron]

set sram_x 79.58
set sram_y 59.84
# dout1[0] .. dout1[63] span x = 166.455 .. 869.675 inside the macro LEF.
set dout1_center 518.065

proc master_size { block name dbu } {
  set m [[$block findInst $name] getMaster]
  return [list [expr {[$m getWidth] / double($dbu)}] [expr {[$m getHeight] / double($dbu)}]]
}
set sram_h [lindex [master_size $block u_sram $dbu] 1]
set eng_w  [lindex [master_size $block u_eng $dbu] 0]
set cpu_w  [lindex [master_size $block u_cpu $dbu] 0]

set eng_x [expr {$sram_x + $dout1_center - $eng_w / 2.0}]
set eng_y [expr {$sram_y + $sram_h + $gap}]
set cpu_x [expr {$sram_x + $dout1_center - $cpu_w / 2.0}]
set cpu_y [expr {$sram_y + $sram_h + $sep}]

place_macro -macro_name u_sram -location [list $sram_x $sram_y] -orientation R0
place_macro -macro_name u_eng -location [list $eng_x $eng_y] -orientation R0
place_macro -macro_name u_cpu -location [list $cpu_x $cpu_y] -orientation R0

puts "minmax: u_sram at ($sram_x, $sram_y), u_eng at ($eng_x, $eng_y), u_cpu at ($cpu_x, $cpu_y), engine gap $gap um, separation $sep um"
