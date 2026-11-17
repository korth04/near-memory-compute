read_db /work/results/sky130hd/fsk_i3/i3_s1000_g20/3_5_place_dp-failed.odb
set block [ord::get_db_block]
set dbu [$block getDbUnitsPerMicron]
foreach i [$block getInsts] {
  if {[[$i getMaster] isBlock]} {
    set bb [$i getBBox]
    puts [format "MACRO %-8s x %8.1f..%8.1f  y %8.1f..%8.1f" [$i getName] [expr {[$bb xMin]/double($dbu)}] [expr {[$bb xMax]/double($dbu)}] [expr {[$bb yMin]/double($dbu)}] [expr {[$bb yMax]/double($dbu)}]]
  }
}
foreach n {wire1836 wire1851 wire1885 wire1965 wire2065 wire2371 wire2418 wire2436 wire2263 wire2252 wire2249 wire1839} {
  set i [$block findInst $n]
  if {$i eq "NULL"} continue
  set bb [$i getBBox]
  puts [format "CELL %-9s %-28s x %8.1f y %8.1f  status %s" $n [[$i getMaster] getName] [expr {[$bb xMin]/double($dbu)}] [expr {[$bb yMin]/double($dbu)}] [$i getPlacementStatus]]
}
exit
