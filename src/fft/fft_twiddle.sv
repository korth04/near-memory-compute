// Twiddle factor W_N^e = cos(2*pi*e/N) - j sin(2*pi*e/N), e = 0..N/2-1.
//
// Built from the quarter-wave table c[i] = cos(2*pi*i/N), i = 0..N/4, with
// m = e mod N/4:
//   e <  N/4:  W = c[m]      - j c[N/4-m]
//   e >= N/4:  W = -c[N/4-m] - j c[m]          (W = -j * W_N^m)
// so one N/4+1 entry table (65 x 15 bits for N = 256) replaces a full
// N/2-entry complex ROM.
//
// Combinational. In fft_bfly_mul it sits between the input register (which
// holds the exponent) and the twiddle register, so the lookup has a cycle to
// itself. If it is ever hardened on its own, give it registered outputs
// first (study rule: register block boundaries).
import fft_pkg::*;

module fft_twiddle (
  input  logic [EW-1:0] e,
  output logic [CW-1:0] w,      // {im, re}, Q1.15
  output logic [DW-1:0] w_nim   // -im, for the multiplier (free here: both
                                // table values are >= 0, so no negation)
);

  logic          upper;          // e >= N/4
  logic [QI-1:0] m;              // e mod N/4
  logic [QI-1:0] m_comp;         // N/4 - m
  logic [DW-2:0] c_m, c_comp;    // c[m], c[N/4-m], both >= 0
  logic [DW-1:0] cm_s, cc_s;     // the same, as 16-bit signed values

  assign upper  = e[EW-1];
  assign m      = {1'b0, e[EW-2:0]};
  assign m_comp = QI'(N / 4) - m;

  fft_cos_rom u_rom_m    (.idx(m),      .val(c_m));
  fft_cos_rom u_rom_comp (.idx(m_comp), .val(c_comp));

  assign cm_s = {1'b0, c_m};
  assign cc_s = {1'b0, c_comp};

  always_comb begin
    if (!upper) begin
      w     = {DW'(-cc_s), cm_s};         // re = c[m],      im = -c[N/4-m]
      w_nim = cc_s;
    end else begin
      w     = {DW'(-cm_s), DW'(-cc_s)};   // re = -c[N/4-m], im = -c[m]
      w_nim = cm_s;
    end
  end

endmodule
