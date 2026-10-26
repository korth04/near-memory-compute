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

# Read capture register (MINMAX_STATIONS=1): at the SRAM's read port, where
# version B puts its engine (20 um above the SRAM, centred over dout1).
if { [$block findInst u_cap] ne "NULL" } {
  set cap_w [expr {[[[$block findInst u_cap] getMaster] getWidth] / double($dbu)}]
  set cap_x [expr {$sram_x + $dout1_center - $cap_w / 2.0}]
  set cap_y [expr {$sram_y + $sram_h + 20}]
  place_macro -macro_name u_cap -location [list $cap_x $cap_y] -orientation R0
  puts "minmax: u_cap at ($cap_x, $cap_y)"
}
