// Carry-save (Wallace-style) reduction: NIN rows of W bits -> NOUT rows of
// W bits with the same sum modulo 2^W. Combinational.
//
// Each level replaces every group of 3 rows with 2 using 3:2 compressors
// (bitwise full adders: sum = a ^ b ^ c, carry = majority(a, b, c) << 1), so
// a level costs one full-adder delay no matter how wide W is: there is no
// carry propagation. Rows left over from a level pass through. Levels repeat
// until NOUT rows (or fewer) remain; missing outputs are zero. Needs
// NIN > NOUT (at least one level).
//
// Used inside fft_bfly_mul only (a parameterized module, so not one to harden on
// its own: Yosys renames it $paramod).
module fft_csa #(
  parameter int unsigned W    = 34,
  parameter int unsigned NIN  = 32,
  parameter int unsigned NOUT = 4
) (
  input  logic [NIN-1:0][W-1:0]  in_rows,
  output logic [NOUT-1:0][W-1:0] out_rows
);

  // Rows left after lvl levels. (Written in the plain style Yosys's
  // constant-function evaluators accept: no return, no while, and no
  // calls between constant functions, which Icarus rejects.)
  function automatic integer rows_at(input integer lvl);
    integer r;
    r = NIN;
    for (integer i = 0; i < lvl; i = i + 1) r = r - r / 3;
    rows_at = r;
  endfunction

  // Levels needed to get from NIN down to NOUT rows or fewer (never more
  // than NIN levels).
  function automatic integer levels(input integer nin);
    integer n, r;
    n = 0;
    r = nin;
    for (integer t = 0; t < nin; t = t + 1) begin
      if (r > NOUT) begin
        r = r - r / 3;
        n = n + 1;
      end
    end
    levels = n;
  endfunction

  localparam int unsigned NL = levels(NIN);

  // One signal per level (g_lvl[l].o, RO rows), so each level is its own net
  // for the simulators and lint. Flat vectors (row r = bits [r*W +: W]):
  // Yosys can't size 2-D packed arrays declared inside generate blocks.
  for (genvar l = 0; l < NL; l++) begin : g_lvl
    localparam int unsigned RI = rows_at(l);
    localparam int unsigned NG = RI / 3;
    localparam int unsigned RO = RI - NG;

    logic [RI*W-1:0] i;
    logic [RO*W-1:0] o;

    if (l == 0) begin : g_in
      assign i = in_rows;
    end else begin : g_prev
      assign i = g_lvl[l-1].o;
    end

    for (genvar g = 0; g < NG; g++) begin : g_csa
      logic [W-1:0] a, b, c;
      assign a = i[(3*g)*W   +: W];
      assign b = i[(3*g+1)*W +: W];
      assign c = i[(3*g+2)*W +: W];
      assign o[(2*g)*W   +: W] = a ^ b ^ c;
      assign o[(2*g+1)*W +: W] = ((a & b) | (a & c) | (b & c)) << 1;
    end
    for (genvar j = 0; j < RI - 3 * NG; j++) begin : g_pass
      assign o[(2*NG+j)*W +: W] = i[(3*NG+j)*W +: W];
    end
  end

  for (genvar k = 0; k < NOUT; k++) begin : g_out
    if (k < rows_at(NL)) begin : g_row
      assign out_rows[k] = g_lvl[NL-1].o[k*W +: W];
    end else begin : g_zero
      assign out_rows[k] = '0;
    end
  end

endmodule
