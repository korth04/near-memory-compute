// Shared sizes for the near-memory max study.
//
// The hardened blocks (cpu_stub, max_engine, cpu_side_a) take their widths from
// this package instead of module parameters. A parameter override at an
// instantiation makes Yosys rename the module ($paramod...), and ORFS BLOCKS
// matches hardened macros to instances by module name.
package minmax_pkg;
  // sky130_sram_1rw1r_64x256_8: 256 words x 64 bits, 8-bit write mask
  localparam int unsigned AW    = 8;          // SRAM address width
  localparam int unsigned WW    = 64;         // SRAM word width
  localparam int unsigned MW    = WW / 8;     // write-mask width
  localparam int unsigned DW    = 32;         // element width (unsigned)
  localparam int unsigned LANES = WW / DW;    // elements per SRAM word
  localparam int unsigned LW    = AW + 1;     // length in words, 1..2**AW
endpackage
