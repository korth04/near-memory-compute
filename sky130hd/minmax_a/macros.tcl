# Version A floorplan: SRAM at the south, read port (top edge) facing north;
# the CPU-side block (with the engine inside) MINMAX_SEPARATION um further
# north, centred over the SRAM's dout1 pins. The 64-bit read bus therefore
# runs straight north, and its length is the one variable.
set sep $::env(MINMAX_SEPARATION)

set block [ord::get_db_block]
set dbu [$block getDbUnitsPerMicron]

set sram_x 79.58
set sram_y 59.84
# dout1[0] .. dout1[63] span x = 166.455 .. 869.675 inside the macro LEF.
set dout1_center 518.065

set sram_h [expr {[[[$block findInst u_sram] getMaster] getHeight] / double($dbu)}]
set cpu_w  [expr {[[[$block findInst u_cpu] getMaster] getWidth] / double($dbu)}]

set cpu_x [expr {$sram_x + $dout1_center - $cpu_w / 2.0}]
set cpu_y [expr {$sram_y + $sram_h + $sep}]

place_macro -macro_name u_sram -location [list $sram_x $sram_y] -orientation R0
place_macro -macro_name u_cpu -location [list $cpu_x $cpu_y] -orientation R0

puts "minmax: u_sram at ($sram_x, $sram_y), u_cpu at ($cpu_x, $cpu_y), separation $sep um"
