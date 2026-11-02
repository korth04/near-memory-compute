// Shared sizes for the near-memory FFT study.
//
// Same rule as minmax_pkg: hardened blocks take their sizes from this package,
// not from module parameters, so Yosys keeps the module names that ORFS BLOCKS
// matches on.
//
// Data format
//   complex sample : {im, re}, each a signed 16-bit Q1.15 value (CW = 32 bits)
//   SRAM word      : {sample 2w+1, sample 2w} (two samples per 64-bit word)
//   twiddle        : {im, re}, Q1.15, cos(0) stored as 32767
//
// The FFT is radix-2 decimation in frequency (DIF): natural-order input,
// bit-reversed output (X[k] lands at sample position bitrev(k)). Every stage
// scales by 1/2, so the result is DFT(x) / N and can't overflow as long as
// every input sample has complex magnitude <= 1 (|re|, |im| <= 23170 always
// works). Larger inputs saturate in the butterfly.
package fft_pkg;
  // sky130_sram_1rw1r_64x256_8: 256 words x 64 bits, 8-bit write mask
  localparam int unsigned AW    = 8;            // SRAM address width
  localparam int unsigned WW    = 64;           // SRAM word width
  localparam int unsigned MW    = WW / 8;       // write-mask width
  localparam int unsigned DW    = 16;           // real / imag component width
  localparam int unsigned CW    = 2 * DW;       // complex sample width
  /* verilator lint_off UNUSEDPARAM */
  localparam int unsigned LANES = WW / CW;      // samples per SRAM word (2)

  // Transform size. N = 256 uses 128 SRAM words, half the SRAM, so a source
  // and a destination buffer both fit (see fft_engine).
  localparam int unsigned LOGN  = 8;
  localparam int unsigned N     = 1 << LOGN;
  localparam int unsigned NWB   = LOGN - 1;     // word-index bits (N/2 words)
  localparam int unsigned SW    = 3;            // stage-index bits ($clog2(LOGN))
  localparam int unsigned EW    = LOGN - 1;     // twiddle exponent bits (0..N/2-1)
  localparam int unsigned QI    = LOGN - 1;     // quarter cos table index (0..N/4)

  // Butterfly split (see fft_core / fft_bfly_mul):
  //   d = a - b, sent from fft_core to fft_bfly_mul as {d_im, d_re}, 17 bits each
  //   y = d * w / 2, returned to fft_core; x = (a + b) / 2 stays in fft_core
  localparam int unsigned SDW = DW + 1;         // sum / difference component: 17
  localparam int unsigned DCW = 2 * SDW;        // complex difference: 34

  // fft_bfly_mul latency, input to output. For reference only: fft_core
  // follows the valid bits, not this number.
  localparam int unsigned MUL_LAT = 6;

  // fft_core's x queue: x waits here until its y returns from fft_bfly_mul.
  // An entry lives 9 cycles (written with the add register, popped the cycle
  // after its y reaches the return register), so 9 are in use at most; 16
  // leave room for pipeline stations on a long crossing.
  localparam int unsigned XQB = 4;              // queue index bits
  localparam int unsigned XQD = 1 << XQB;       // queue depth
  /* verilator lint_on UNUSEDPARAM */
endpackage
