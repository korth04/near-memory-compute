# Pin sides for a hardened block (ORFS IO_CONSTRAINTS, sourced at the end of
# floorplan; place_pins honors it in 3_2_place_iop).
#
# Why: hardened alone, a block gets its pins wherever its own wirelength is
# shortest, so they land on all four sides. In the study floorplan (SRAM in
# the south, blocks stacked north of it) that adds ~10.5 mm to minmax's read
# bus in every layout, and in FFT F0 it left too little of the cycle for a
# 1 mm crossing. Decided 2026-11-01: each pin goes on the side facing what it
# connects to. The SRAM is always south of every block, and the CPU side is
# always the northmost block.
#
# NMC_PIN_ROLE (set in the block's config.mk):
#   cpu   CPU-side block: every pin except host_* (testbench I/O), clk and
#         rst_n goes on the bottom edge. Its traffic goes south, to the SRAM
#         or to a near-memory block that sits between it and the SRAM.
#   near  Near-memory block (between the SRAM and the CPU side): sram_* pins
#         (and rd_capture's rd_data_i, from the SRAM) on the bottom edge,
#         everything else except clk and rst_n on the top edge (towards the
#         CPU side).
# clk, rst_n and host_* stay free (ORFS default placement).
set role $::env(NMC_PIN_ROLE)

set south {}
set north {}
foreach port [get_ports *] {
  set name [get_property $port name]
  if { [regexp {^(clk|rst_n)$} $name] || [regexp {^host_} $name] } {
    continue
  }
  switch $role {
    cpu {
      lappend south $name
    }
    near {
      if { [regexp {^(sram_|rd_data_i)} $name] } {
        lappend south $name
      } else {
        lappend north $name
      }
    }
    default {
      error "block_pins.tcl: NMC_PIN_ROLE must be cpu or near, got '$role'"
    }
  }
}

if { [llength $south] > 0 } {
  set_io_pin_constraint -region bottom:* -pin_names $south
}
if { [llength $north] > 0 } {
  set_io_pin_constraint -region top:* -pin_names $north
}
puts "block_pins: role $role, [llength $south] pins on the bottom edge, [llength $north] on the top edge"
