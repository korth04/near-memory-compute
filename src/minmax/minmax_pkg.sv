// Shared sizes for the near-memory reduction study.
//
// The hardened blocks take their widths from this package instead of module
// parameters. A parameter override at an instantiation makes Yosys rename the
// module ($paramod...), and ORFS BLOCKS matches hardened macros to instances
// by module name.
package minmax_pkg;
  // sky130_sram_1rw1r_64x256_8: 256 words x 64 bits, 8-bit write mask
  localparam int unsigned AW    = 8;          // SRAM address width
  localparam int unsigned WW    = 64;         // SRAM word width
  localparam int unsigned MW    = WW / 8;     // write-mask width
  localparam int unsigned DW    = 32;         // element width (unsigned)
  localparam int unsigned LANES = WW / DW;    // elements per SRAM word
  localparam int unsigned LW    = AW + 1;     // length in words, 1..2**AW

  // Result width: a sum of up to 2**AW * LANES = 512 elements of DW bits
  // needs DW + log2(512) = 41 bits to never overflow. Max uses the low DW.
  localparam int unsigned RW    = DW + AW + $clog2(LANES);

  // Operation select.
  localparam logic OP_MAX = 1'b0;  // unsigned maximum
  localparam logic OP_SUM = 1'b1;  // unsigned sum (reduction / compression)

  // Extra read latency: register stages added on the read round trip
  // (request toward the SRAM plus data back) by pipeline stations between
  // the engine and the SRAM. Set per floorplan by a constant at the top level.
  localparam int unsigned XW        = 3;
  localparam int unsigned MAX_EXTRA = (1 << XW) - 1;
endpackage
