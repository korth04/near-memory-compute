// Multiplier half of the radix-2 DIF butterfly: y = (d * W_N^e) / 2.
//
// The butterfly is x = (a + b) / 2, y = ((a - b) * w) / 2. fft_core computes
// d = a - b and keeps x; this block gets d and the twiddle exponent e and
// returns y. That split is what the F2 variant places apart: fft_core next to
// the SRAM, this block on the CPU side (see fft_top_f2). In F0 and F3 both
// sit in the same place and the interface is just a few pipeline registers.
//
// d: {d_im, d_re}, 17-bit signed each (a - b of Q1.15 values). y: complex
// Q1.15 {im, re}. Twiddles come from fft_twiddle, |w_re|, |w_im| <= 32767.
// Rounding is round half up (add half an LSB, then arithmetic shift). y
// saturates to 16 bits (only reachable with inputs above complex
// magnitude 1).
//
// The complex product is
//   re = d_re * w_re + d_im * (-w_im)
//   im = d_re * w_im + d_im * w_re
// Each output is a sum of two real 17 x 16 products, built as one multiplier:
// 32 partial-product rows (16 per product), reduced in carry-save form.
//
// Pipeline (MUL_LAT = 6 clocks from in_v to out_v):
//   st0  input registers (block boundary)
//   st1  twiddle lookup (ROM + sign changes)
//   st2  partial products, carry-save tree 32 -> 7 rows (4 full-adder levels)
//   st3  carry-save tree 7 rows + rounding constant -> 2 rows (4 levels)
//   st4  one carry-propagate add (34-bit), keep bits [33:16]
//   st5  y saturated to 16 bits (output registers, block boundary)
//
// Why it is cut this way: at the 4 ns study clock a multiplier that ends in
// a carry-propagate adder doesn't fit one cycle in sky130hd. Carry-save trees
// have no carry propagation, so they can be cut at any level. The cuts come
// from full ORFS runs of the engine (sky130hd/fft_engine_check): 6 tree
// levels in one stage failed by 0.6 ns and a 4-row add by 0.4 ns; this
// version meets timing.
//
// Every register loads only when its valid bit is set, so idle cycles don't
// toggle the datapath.
import fft_pkg::*;

module fft_bfly_mul (
  input  logic           clk,
  input  logic           rst_n,
  input  logic           in_v,
  input  logic [DCW-1:0] d,       // {d_im, d_re}
  input  logic [EW-1:0]  e,       // twiddle exponent
  output logic           out_v,
  output logic [CW-1:0]  y        // {im, re}
);

  localparam int unsigned QW  = SDW + DW + 1;    // sum of two products: 34
  localparam int unsigned NPP = 2 * DW;          // partial-product rows: 32
  localparam int unsigned NC2 = 7;               // rows kept after st2

  // Partial-product row k of d * w (d signed, w 16-bit two's complement),
  // modulo 2^QW. w = -w[15] * 2^15 + sum_{k<15} w[k] * 2^k, so rows 0..14 are
  // w[k] ? d << k : 0, and row 15 is -(d << 15) when w[15] is set, i.e.
  // ~(d << 15) + 1. The +1 goes into bit 0 of row 1, which is always 0.
  function automatic logic [QW-1:0] pp_row(input logic signed [SDW-1:0] dv,
                                           input logic [DW-1:0]        wv,
                                           input int unsigned          k);
    logic [QW-1:0] dx;
    dx = QW'(dv);                                        // sign-extended
    if (k == DW - 1) begin
      pp_row = wv[DW-1] ? ~(dx << (DW - 1)) : '0;
    end else begin
      pp_row = wv[k] ? (dx << k) : '0;
      if (k == 1) pp_row[0] = wv[DW-1];
    end
  endfunction

  // ---- st0: input registers ----------------------------------------------
  logic                  v0;
  logic signed [SDW-1:0] d_re0, d_im0;
  logic        [EW-1:0]  e0;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      v0    <= 1'b0;
      d_re0 <= '0; d_im0 <= '0;
      e0    <= '0;
    end else begin
      v0 <= in_v;
      if (in_v) begin
        d_re0 <= d[0 +: SDW];
        d_im0 <= d[SDW +: SDW];
        e0    <= e;
      end
    end
  end

  // ---- st1: twiddle lookup -------------------------------------------------
  logic [CW-1:0] w0;
  logic [DW-1:0] w_nim0;

  fft_twiddle u_tw (
    .e     (e0),
    .w     (w0),
    .w_nim (w_nim0)
  );

  logic                  v1;
  logic signed [SDW-1:0] d_re1, d_im1;
  logic        [DW-1:0]  w_re1, w_im1, nw_im1;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      v1     <= 1'b0;
      d_re1  <= '0; d_im1 <= '0;
      w_re1  <= '0; w_im1 <= '0; nw_im1 <= '0;
    end else begin
      v1 <= v0;
      if (v0) begin
        d_re1  <= d_re0;
        d_im1  <= d_im0;
        w_re1  <= w0[0 +: DW];
        w_im1  <= w0[DW +: DW];
        nw_im1 <= w_nim0;
      end
    end
  end

  // ---- st2: partial products and first carry-save tree ---------------------
  logic [NPP-1:0][QW-1:0] pp_re, pp_im;
  logic [NC2-1:0][QW-1:0] cs_re, cs_im;

  always_comb begin
    for (int k = 0; k < DW; k++) begin
      pp_re[k]      = pp_row(d_re1, w_re1,  k);
      pp_re[DW + k] = pp_row(d_im1, nw_im1, k);
      pp_im[k]      = pp_row(d_re1, w_im1,  k);
      pp_im[DW + k] = pp_row(d_im1, w_re1,  k);
    end
  end

  fft_csa #(.W(QW), .NIN(NPP), .NOUT(NC2)) u_csa2_re (.in_rows(pp_re), .out_rows(cs_re));
  fft_csa #(.W(QW), .NIN(NPP), .NOUT(NC2)) u_csa2_im (.in_rows(pp_im), .out_rows(cs_im));

  logic                   v2;
  logic [NC2-1:0][QW-1:0] cs_re2, cs_im2;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      v2     <= 1'b0;
      cs_re2 <= '0; cs_im2 <= '0;
    end else begin
      v2 <= v1;
      if (v1) begin
        cs_re2 <= cs_re;
        cs_im2 <= cs_im;
      end
    end
  end

  // ---- st3: second carry-save tree, with the rounding constant -------------
  // The rows' sum modulo 2^34 is q + 2^15, where q (re or im of d * w,
  // units of 2^-30) fits 34-bit signed.
  localparam logic [QW-1:0] ROUND = QW'(1 << 15);

  logic [NC2:0][QW-1:0] r3_in_re, r3_in_im;
  logic [1:0][QW-1:0]   r3_re, r3_im;

  assign r3_in_re = {ROUND, cs_re2};
  assign r3_in_im = {ROUND, cs_im2};

  fft_csa #(.W(QW), .NIN(NC2 + 1), .NOUT(2)) u_csa3_re (.in_rows(r3_in_re), .out_rows(r3_re));
  fft_csa #(.W(QW), .NIN(NC2 + 1), .NOUT(2)) u_csa3_im (.in_rows(r3_in_im), .out_rows(r3_im));

  logic               v3;
  logic [1:0][QW-1:0] r_re3, r_im3;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      v3    <= 1'b0;
      r_re3 <= '0; r_im3 <= '0;
    end else begin
      v3 <= v2;
      if (v2) begin
        r_re3 <= r3_re;
        r_im3 <= r3_im;
      end
    end
  end

  // ---- st4: carry-propagate add ---------------------------------------------
  // y = round(q / 2^16) = (q + 2^15) >>> 16: bits [33:16] of the sum (18 bits).
  localparam int unsigned TW = QW - 16;

  /* verilator lint_off UNUSEDSIGNAL */  // the low 16 bits are rounded away
  logic [QW-1:0] sum_re, sum_im;
  /* verilator lint_on UNUSEDSIGNAL */

  assign sum_re = r_re3[0] + r_re3[1];
  assign sum_im = r_im3[0] + r_im3[1];

  logic          v4;
  logic [TW-1:0] t_re4, t_im4;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      v4    <= 1'b0;
      t_re4 <= '0; t_im4 <= '0;
    end else begin
      v4 <= v3;
      if (v3) begin
        t_re4 <= sum_re[QW-1:16];
        t_im4 <= sum_im[QW-1:16];
      end
    end
  end

  // ---- st5: saturate (output registers) -------------------------------------
  function automatic logic [DW-1:0] sat16(input logic [TW-1:0] t);
    if (t[TW-1:DW-1] == '0 || t[TW-1:DW-1] == '1) begin
      sat16 = t[DW-1:0];
    end else if (t[TW-1]) begin
      sat16 = {1'b1, {(DW-1){1'b0}}};      // most negative
    end else begin
      sat16 = {1'b0, {(DW-1){1'b1}}};      // most positive
    end
  endfunction

  logic          v5;
  logic [CW-1:0] y5;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      v5 <= 1'b0;
      y5 <= '0;
    end else begin
      v5 <= v4;
      if (v4) begin
        y5 <= {sat16(t_im4), sat16(t_re4)};
      end
    end
  end

  assign out_v = v5;
  assign y     = y5;

endmodule
