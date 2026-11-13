# Top-level power grid for the Stockham FFT (sky130_sram_1rw1r_128x256_8):
# minmax_common/top_pdn.tcl with the SRAM straps moved to this macro's
# columns. Its pad pattern is the 64x256 one shifted right by 50.45 um
# (same columns, same spacings; checked from both LEFs, 2026-11-13).
#
# This is platforms/sky130hd/pdn.tcl plus two additions, marked "added":
#   1. The OpenRAM SRAM's supply pins are named vdd/gnd, which the platform's
#      global connections don't match.
#   2. A grid for the SRAM. Its supply pins are small met3 pads in
#      vertical columns, with VDD and VSS columns interleaved ~2 um apart (and
#      two columns alternating VDD/VSS along y). The platform's regular met4
#      pattern lands VSS vias next to vdd pads (shorts). Instead, three pairs
#      of met4 straps sit over single-net columns only (positions from the
#      macro LEF, relative to its origin; -offset is the first strap's centre;
#      1.2 um wide so met4-met5 vias fit).
# Hardened blocks (met4 power pins, see block_pdn.tcl) use the platform's
# default macro grids unchanged.
####################################
# global connections
####################################
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {^VDD$} -power
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {^VDDPE$}
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {^VDDCE$}
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {VPWR}
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {VPB}
add_global_connection -net {VSS} -inst_pattern {.*} -pin_pattern {^VSS$} -ground
add_global_connection -net {VSS} -inst_pattern {.*} -pin_pattern {^VSSE$}
add_global_connection -net {VSS} -inst_pattern {.*} -pin_pattern {VGND}
add_global_connection -net {VSS} -inst_pattern {.*} -pin_pattern {VNB}
# added (1)
add_global_connection -net {VDD} -inst_pattern {.*} -pin_pattern {^vdd$}
add_global_connection -net {VSS} -inst_pattern {.*} -pin_pattern {^gnd$}
global_connect
####################################
# voltage domains
####################################
set_voltage_domain -name {CORE} -power {VDD} -ground {VSS}
####################################
# standard cell grid
####################################
define_pdn_grid -name {grid} -voltage_domains {CORE} -pins {met5}
add_pdn_stripe -grid {grid} -layer {met1} -width {0.48} -pitch {5.44} -offset {0} -followpins
add_pdn_stripe -grid {grid} -layer {met4} -width {1.600} -pitch {27.140} -offset {13.570}
add_pdn_stripe -grid {grid} -layer {met5} -width {1.600} -pitch {27.200} -offset {13.600}
add_pdn_connect -grid {grid} -layers {met1 met4}
add_pdn_connect -grid {grid} -layers {met4 met5}
####################################
# added (2): SRAM grid
####################################
define_pdn_grid -name {sram} -voltage_domains {CORE} -macro \
  -cells {sky130_sram_1rw1r_128x256_8} -halo {2.0 2.0 2.0 2.0} -grid_over_boundary
# VSS over the gnd column at x=160.90, VDD over the vdd column at x=163.03 (LEF rect centres)
add_pdn_stripe -grid {sram} -layer {met4} -width {1.2} -spacing {1.3} -offset {160.55} \
  -pitch {1000} -number_of_straps 1 -starts_with GROUND
# VSS over x=167.09, VDD over x=168.45
add_pdn_stripe -grid {sram} -layer {met4} -width {1.2} -spacing {0.6} -offset {166.74} \
  -pitch {1000} -number_of_straps 1 -starts_with GROUND
# VDD over x=979.21, VSS over x=981.33
add_pdn_stripe -grid {sram} -layer {met4} -width {1.2} -spacing {1.25} -offset {978.91} \
  -pitch {1000} -number_of_straps 1 -starts_with POWER
add_pdn_connect -grid {sram} -layers {met3 met4}
add_pdn_connect -grid {sram} -layers {met4 met5}
####################################
# macro grids
####################################
####################################
# grid for: CORE_macro_grid_1
####################################
define_pdn_grid -name {CORE_macro_grid_1} -voltage_domains {CORE} -macro \
  -orient {R0 R180 MX MY} -halo {2.0 2.0 2.0 2.0} -default -grid_over_boundary
add_pdn_connect -grid {CORE_macro_grid_1} -layers {met4 met5}
####################################
# grid for: CORE_macro_grid_2
####################################
define_pdn_grid -name {CORE_macro_grid_2} -voltage_domains {CORE} -macro \
  -orient {R90 R270 MXR90 MYR90} -halo {2.0 2.0 2.0 2.0} -default -grid_over_boundary
add_pdn_connect -grid {CORE_macro_grid_2} -layers {met4 met5}
# Known macro defect, not fixable here: in the two mixed columns (x = 214.47
# and 927.04) the OpenRAM LEF has 258 vdd pads each overlapping a gnd pad on
# met3 (516 in all; the 64x256 macro has 2 x 130), so check_power_grid
# reports VDD/VSS "shorts" on u_sram whatever grid is built.
