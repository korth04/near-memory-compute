// Shared sizes for the Stockham ("vectorized") FFT: same transform and
// arithmetic as the in-place FFT (src/fft, fft_pkg), on the wider SRAM
// sky130_sram_1rw1r_128x256_8 with two butterflies per clock.
//
// The butterfly arithmetic is the in-place FFT's: fsk_bfly_mul, fsk_twiddle
// and fsk_cos_rom are generated from src/fft/fft_bfly_mul, fft_twiddle and
// fft_cos_rom by gen_arith.sh (only the package and module names change;
// fft_csa is shared as is). They can't import fft_pkg directly: Verilator and
// Yosys put file-scope imports into one shared scope, and fft_pkg's WW, MW
// and LANES (64-bit SRAM) would collide with the values here. The arithmetic
// sizes below must equal fft_pkg's (they do; the generated copies are
// checked bit-exact by the testbench). Same rule as the other packages:
// hardened blocks take their sizes from here, not from module parameters.
//
// Data format
//   complex sample : {im, re}, each a signed 16-bit Q1.15 value (CW = 32 bits)
//   SRAM word      : {sample 4w+3, 4w+2, 4w+1, 4w} (four samples per word)
//   buffer         : 64 words = N samples. The engine uses three buffers:
//                    src (input, never written), dst (result) and
//                    tmp = dst + 64 (scratch), addresses mod 256.
package fsk_pkg;
  // sky130_sram_1rw1r_128x256_8: 256 words x 128 bits, 8-bit write mask
  // groups (16 mask bits)
  localparam int unsigned AW    = 8;            // SRAM address width
  localparam int unsigned WW    = 128;          // SRAM word width
  localparam int unsigned MW    = WW / 8;       // write-mask width
  localparam int unsigned DW    = 16;           // = fft_pkg::DW
  localparam int unsigned CW    = 2 * DW;       // = fft_pkg::CW
  /* verilator lint_off UNUSEDPARAM */
  localparam int unsigned LANES = WW / CW;      // samples per SRAM word (4)

  localparam int unsigned LOGN  = 8;            // = fft_pkg::LOGN
  localparam int unsigned N     = 1 << LOGN;
  localparam int unsigned NBW   = LOGN - 2;     // word-index bits in a buffer (64 words)
  localparam int unsigned SW    = 3;            // stage-index bits
  localparam int unsigned EW    = LOGN - 1;     // = fft_pkg::EW, twiddle exponent bits
  localparam int unsigned QI    = LOGN - 1;     // = fft_pkg::QI, quarter cos table index

  // Butterflies per clock. Each read word holds 4 samples, so a word pair
  // (A, B = A + 32) feeds 4 butterflies; with one read and one write per
  // clock that is 2 butterflies per clock (NBF lanes of the datapath).
  localparam int unsigned NBF   = 2;

  // Butterfly split, per lane (see fft_pkg / fsk_core)
  localparam int unsigned SDW   = DW + 1;       // = fft_pkg::SDW
  localparam int unsigned DCW   = 2 * SDW;      // = fft_pkg::DCW
  localparam int unsigned MUL_LAT = 6;          // = fft_pkg::MUL_LAT (reference only)

  // fsk_core's x queue: one entry (NBF x values) per clock; an entry lives
  // ~9 cycles with the multipliers attached directly (as in fft_core).
  localparam int unsigned XQB   = 4;
  localparam int unsigned XQD   = 1 << XQB;
  /* verilator lint_on UNUSEDPARAM */
endpackage
