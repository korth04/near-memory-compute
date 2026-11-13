// Stockham radix-2 DIF FFT core, N = 256, two butterflies per clock, over
// one dual-port 128-bit SRAM: everything in the engine except the two
// butterfly multipliers (the counterpart of src/fft/fft_core).
//
// Same butterflies, twiddles and arithmetic as the in-place FFT (fft_core),
// stored differently (Stockham autosort, the "vectorized" formulation of
// radix-2: Swarztrauber 1982, Van Loan 1992):
//   stage t (s = 2^t), for j = 0..N/2-1, p = j >> t:
//     a = x[j], b = x[j + N/2], e = p << t
//     y[j + s*p]     = (a + b) / 2
//     y[j + s*p + s] = (a - b) * W_N^e / 2
//   out of place (x and y are different buffers), result in natural order
//   (no bit reversal). Every stage reads the same way (j with j + N/2) and
//   writes contiguous words, so the loop is unit-stride and identical in
//   every stage: that regularity is what lets a wide word feed several
//   butterflies at once.
//
// With 4 samples per word: pair g (g = 0..31) reads word g (samples 4g..4g+3)
// and word g + 32 (4g+128..), i.e. 4 butterflies (lanes l = 0..3,
// j = 4g + l), and writes 2 words:
//   t >= 2: word wx = (j + ((j >> t) << t)) / 4 holds the 4 sums, word
//           wx + 2^(t-2) the 4 products (all 4 lanes share p)
//   t = 1:  words 2g, 2g+1 = {x0 x1 y0 y1}, {x2 x3 y2 y3} (lowest lane first)
//   t = 0:  words 2g, 2g+1 = {x0 y0 x1 y1}, {x2 y2 x3 y3}
// One read and one write per clock = 4 butterflies per 2 clocks. Checked
// against the in-place model before the RTL was written: bit-exact, natural
// order, every word of every stage written exactly once.
//
// Memory use
//   src (input, read in stage 0 only, never written), dst, tmp = dst + 64
//   (word addresses, mod 256). Stage t reads src (t = 0), tmp (t odd) or dst
//   (t even > 0) and writes tmp (t even) or dst (t odd), so stage 7 leaves
//   the result in dst. 192 of the 256 words; the input survives, so a loop
//   of FFTs does identical work (steady state for power). src == dst works
//   too (input consumed in stage 0).
//
// Ports: reads on SRAM port 1 (R), writes on port 0 (RW) through
// fsk_port0_mux. Between stages the pipeline drains (the next stage reads
// what this one wrote), as in fft_core.
//
// Pipeline, read issued at edge k (registered SRAM outputs):
//   k+1   SRAM latches the address; data after the falling edge
//   k+2   rd_q captures the word
//   k+3   gather register: 2 butterflies (lanes 0,1 at word B's arrival,
//         lanes 2,3 one clock later) and their twiddle exponents
//   k+4   add register: 2 differences + exponents out to the multipliers;
//         2 sums into the x queue
//   k+5 .. k+11  fsk_mul2 (two fft_bfly_mul, MUL_LAT = 6)
//   k+12  y return register
//   k+13  write registers (lanes 2,3 complete both words of the pair: the
//         first is written at once, the second the next clock)
// The command inputs are registered at the block boundary first; every
// output is a register.
import fsk_pkg::*;

module fsk_core (
  input  logic          clk,
  input  logic          rst_n,
  // command interface (from the CPU side)
  input  logic          start,
  input  logic [AW-1:0] src_base,
  input  logic [AW-1:0] dst_base,
  output logic          busy,
  output logic          done,
  // SRAM port 1 (read)
  output logic          sram_rd_csb,
  output logic [AW-1:0] sram_rd_addr,
  input  logic [WW-1:0] sram_rd_data,
  // SRAM port 0 (write), through fsk_port0_mux
  output logic          sram_wr_en,
  output logic [AW-1:0] sram_wr_addr,
  output logic [WW-1:0] sram_wr_data,
  // to / from fsk_mul2 (lane i in bits [i*width +: width])
  output logic               mul_v,
  output logic [NBF*DCW-1:0] mul_d,     // {d_im, d_re} per lane
  output logic [NBF*EW-1:0]  mul_e,     // twiddle exponent per lane
  input  logic               mul_yv,
  input  logic [NBF*CW-1:0]  mul_y      // {im, re} per lane
);

  localparam logic [SW-1:0] LAST_STAGE = SW'(LOGN - 1);
  localparam logic [AW-1:0] TMP_OFS    = AW'(1 << NBW);   // tmp = dst + 64

  // Twiddle exponent of sample j = 4g + l in stage t: (j >> t) << t.
  function automatic logic [EW-1:0] exp_of(input logic [NBW-2:0] g,
                                           input logic [1:0]     l,
                                           input logic [SW-1:0]  t);
    exp_of = ({g, l} >> t) << t;
  endfunction

  // First write word of pair g in stage t: (j + ((j >> t) << t)) / 4 with
  // j = 4g, i.e. g + g for t < 2 and g + ((g >> (t-2)) << (t-2)) otherwise.
  function automatic logic [NBW-1:0] wx_of(input logic [NBW-2:0] g,
                                           input logic [SW-1:0]  t);
    logic [NBW-1:0] gx;
    gx = NBW'(g);
    if (t < SW'(2)) begin
      wx_of = gx + gx;
    end else begin
      wx_of = gx + ((gx >> (t - SW'(2))) << (t - SW'(2)));
    end
  endfunction

  // Offset of the second write word: 1 for t < 2, 2^(t-2) otherwise.
  function automatic logic [NBW-1:0] wy_ofs(input logic [SW-1:0] t);
    if (t < SW'(2)) begin
      wy_ofs = NBW'(1);
    end else begin
      wy_ofs = NBW'(1) << (t - SW'(2));
    end
  endfunction

  // ---- command input register ---------------------------------------------
  logic          start_r;
  logic [AW-1:0] src_r, dst_r;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      start_r <= 1'b0;
      src_r   <= '0;
      dst_r   <= '0;
    end else begin
      start_r <= start;
      src_r   <= src_base;
      dst_r   <= dst_base;
    end
  end

  // ---- sequencer ---------------------------------------------------------------
  logic          busy_q, done_q;
  logic [SW-1:0] stage_q;
  logic          reading_q;            // issuing this stage's reads
  logic [AW-1:0] src_q, dst_q, tmp_q;
  logic [5:0]    inflight_q;           // words read but not yet written back
  logic          accept, drained, wr_fire;

  assign accept  = start_r && !busy_q;
  assign drained = busy_q && !reading_q && (inflight_q == '0);

  // ---- read issue -----------------------------------------------------------------
  // Read r of a stage: pair g = r / 2, word g (r even) or g + 32 (r odd).
  logic [NBW-1:0] rcnt_q;
  logic           csb_q;
  logic [AW-1:0]  raddr_q;
  logic [AW-1:0]  rbase, wbase;

  assign rbase = (stage_q == '0) ? src_q : (stage_q[0] ? tmp_q : dst_q);
  assign wbase = stage_q[0] ? dst_q : tmp_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy_q    <= 1'b0;
      done_q    <= 1'b0;
      stage_q   <= '0;
      reading_q <= 1'b0;
      src_q     <= '0;
      dst_q     <= '0;
      tmp_q     <= '0;
      rcnt_q    <= '0;
    end else begin
      done_q <= 1'b0;
      if (accept) begin
        busy_q    <= 1'b1;
        stage_q   <= '0;
        reading_q <= 1'b1;
        src_q     <= src_r;
        dst_q     <= dst_r;
        tmp_q     <= dst_r + TMP_OFS;
        rcnt_q    <= '0;
      end else if (reading_q) begin
        rcnt_q <= rcnt_q + 1'b1;          // wraps to 0 after 63
        if (rcnt_q == '1) begin
          reading_q <= 1'b0;
        end
      end else if (drained) begin
        if (stage_q == LAST_STAGE) begin
          busy_q <= 1'b0;
          done_q <= 1'b1;
        end else begin
          stage_q   <= stage_q + 1'b1;
          reading_q <= 1'b1;
        end
      end
    end
  end

  // Read address registers load only on reads (no idle toggling).
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      csb_q   <= 1'b1;
      raddr_q <= '0;
    end else begin
      csb_q <= !reading_q;
      if (reading_q) begin
        raddr_q <= rbase + AW'({rcnt_q[0], rcnt_q[NBW-1:1]});
      end
    end
  end

  // Reads issued minus writes issued. Back to 0 means the stage has drained.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      inflight_q <= '0;
    end else begin
      inflight_q <= inflight_q + {5'd0, reading_q} - {5'd0, wr_fire};
    end
  end

  // ---- read return -------------------------------------------------------------------
  logic          rv1_q, rv_q;
  logic [WW-1:0] rd_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rv1_q <= 1'b0;
      rv_q  <= 1'b0;
      rd_q  <= '0;
    end else begin
      rv1_q <= !csb_q;
      rv_q  <= rv1_q;
      if (rv1_q) begin
        rd_q <= sram_rd_data;
      end
    end
  end

  // ---- gather: word pair -> 2 x 2 butterflies -----------------------------------------
  // Word A (even read) waits in wa_q. When word B arrives, lanes 0 and 1 go
  // to the butterflies at once; lanes 2 and 3 are held and follow next clock.
  logic [NBW-1:0] gcnt_q;              // words received this stage
  logic [WW-1:0]  wa_q;
  logic           hi_pend_q;
  logic [CW-1:0]  hi_a0_q, hi_b0_q, hi_a1_q, hi_b1_q;
  logic [EW-1:0]  hi_e0_q, hi_e1_q;
  logic           is_b;
  logic [NBW-2:0] gpair;

  logic           g_v;                 // gather output (registered below)
  logic [CW-1:0]  g_a0, g_b0, g_a1, g_b1;
  logic [EW-1:0]  g_e0, g_e1;

  assign is_b  = gcnt_q[0];
  assign gpair = gcnt_q[NBW-1:1];

  always_comb begin
    g_v  = 1'b0;
    g_a0 = hi_a0_q;
    g_b0 = hi_b0_q;
    g_a1 = hi_a1_q;
    g_b1 = hi_b1_q;
    g_e0 = hi_e0_q;
    g_e1 = hi_e1_q;
    if (rv_q && is_b) begin
      g_v  = 1'b1;
      g_a0 = wa_q[0  +: CW];
      g_b0 = rd_q[0  +: CW];
      g_a1 = wa_q[CW +: CW];
      g_b1 = rd_q[CW +: CW];
      g_e0 = exp_of(gpair, 2'd0, stage_q);
      g_e1 = exp_of(gpair, 2'd1, stage_q);
    end else if (hi_pend_q) begin
      g_v = 1'b1;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      gcnt_q    <= '0;
      wa_q      <= '0;
      hi_pend_q <= 1'b0;
      hi_a0_q   <= '0;
      hi_b0_q   <= '0;
      hi_a1_q   <= '0;
      hi_b1_q   <= '0;
      hi_e0_q   <= '0;
      hi_e1_q   <= '0;
    end else begin
      hi_pend_q <= rv_q && is_b;
      if (accept) begin
        gcnt_q <= '0;
      end else if (rv_q) begin
        gcnt_q <= gcnt_q + 1'b1;
      end
      if (rv_q && !is_b) begin
        wa_q <= rd_q;
      end
      if (rv_q && is_b) begin
        hi_a0_q <= wa_q[2*CW +: CW];
        hi_b0_q <= rd_q[2*CW +: CW];
        hi_a1_q <= wa_q[3*CW +: CW];
        hi_b1_q <= rd_q[3*CW +: CW];
        hi_e0_q <= exp_of(gpair, 2'd2, stage_q);
        hi_e1_q <= exp_of(gpair, 2'd3, stage_q);
      end
    end
  end

  // Gather register: operands and exponents of the next 2 butterflies.
  logic           bf_in_v;
  logic [CW-1:0]  bf_a0, bf_b0, bf_a1, bf_b1;
  logic [EW-1:0]  bf_e0, bf_e1;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      bf_in_v <= 1'b0;
      bf_a0   <= '0;
      bf_b0   <= '0;
      bf_a1   <= '0;
      bf_b1   <= '0;
      bf_e0   <= '0;
      bf_e1   <= '0;
    end else begin
      bf_in_v <= g_v;
      if (g_v) begin
        bf_a0 <= g_a0;
        bf_b0 <= g_b0;
        bf_a1 <= g_a1;
        bf_b1 <= g_b1;
        bf_e0 <= g_e0;
        bf_e1 <= g_e1;
      end
    end
  end

  // ---- add/subtract half of the butterflies ---------------------------------------------
  // As fft_core, per lane: x = (a + b + 1) >>> 1, d = a - b (17 bits).
  function automatic logic [CW-1:0] half_sum(input logic [CW-1:0] a,
                                             input logic [CW-1:0] b);
    /* verilator lint_off UNUSEDSIGNAL */  // bit 0 is shifted out
    logic signed [SDW-1:0] sr, si;
    /* verilator lint_on UNUSEDSIGNAL */
    sr = SDW'(signed'(a[0 +: DW])) + SDW'(signed'(b[0 +: DW])) + SDW'(1);
    si = SDW'(signed'(a[DW +: DW])) + SDW'(signed'(b[DW +: DW])) + SDW'(1);
    half_sum = {si[DW:1], sr[DW:1]};
  endfunction

  function automatic logic [DCW-1:0] diff(input logic [CW-1:0] a,
                                          input logic [CW-1:0] b);
    logic signed [SDW-1:0] dr, di;
    dr = SDW'(signed'(a[0 +: DW])) - SDW'(signed'(b[0 +: DW]));
    di = SDW'(signed'(a[DW +: DW])) - SDW'(signed'(b[DW +: DW]));
    diff = {di, dr};
  endfunction

  logic [NBF*CW-1:0] x_new;

  assign x_new = {half_sum(bf_a1, bf_b1), half_sum(bf_a0, bf_b0)};

  // Add register: the block's outputs to the multipliers.
  logic               ad_v;
  logic [NBF*DCW-1:0] ad_d;
  logic [NBF*EW-1:0]  ad_e;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ad_v <= 1'b0;
      ad_d <= '0;
      ad_e <= '0;
    end else begin
      ad_v <= bf_in_v;
      if (bf_in_v) begin
        ad_d <= {diff(bf_a1, bf_b1), diff(bf_a0, bf_b0)};
        ad_e <= {bf_e1, bf_e0};
      end
    end
  end

  // y return register (block boundary). Loads only on valid results.
  logic              yv_q;
  logic [NBF*CW-1:0] y_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      yv_q <= 1'b0;
      y_q  <= '0;
    end else begin
      yv_q <= mul_yv;
      if (mul_yv) begin
        y_q <= mul_y;
      end
    end
  end

  // x queue: one entry (both lanes' x) per clock, popped by each returning y.
  logic [XQD-1:0][NBF*CW-1:0] xq_q;
  logic [XQB-1:0]             xq_wr_q, xq_rd_q;
  logic [NBF*CW-1:0]          xq_head;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      xq_q    <= '0;
      xq_wr_q <= '0;
      xq_rd_q <= '0;
    end else begin
      if (bf_in_v) begin
        xq_q[xq_wr_q] <= x_new;
        xq_wr_q       <= xq_wr_q + 1'b1;
      end
      if (yv_q) begin
        xq_rd_q <= xq_rd_q + 1'b1;
      end
    end
  end

  assign xq_head = xq_q[xq_rd_q];

`ifndef SYNTHESIS
  // Simulation check: the queue never overflows or underflows.
  logic [XQB-1:0] xq_occ;
  assign xq_occ = xq_wr_q - xq_rd_q;
  always @(posedge clk) begin
    if (rst_n && bf_in_v && !yv_q && xq_occ == XQB'(XQD - 1))
      $error("fsk_core: x queue overflow");
    if (rst_n && yv_q && !bf_in_v && xq_occ == '0)
      $error("fsk_core: y returned with the x queue empty");
  end
`endif

  // ---- scatter: 4 butterfly results -> 2 words ------------------------------------------
  // Lanes 0,1 (first output clock of a pair) are held; lanes 2,3 complete
  // both words: the first is written at once, the second next clock.
  logic [CW-1:0]  x0, x1, x2, x3, y0, y1, y2, y3;
  logic           half_q;              // next output is lanes 2,3
  logic [CW-1:0]  x0_q, x1_q, y0_q, y1_q;
  logic           pend_q;
  logic [WW-1:0]  w2_q;
  logic [NBW-1:0] w2_addr_q;
  logic [NBW-2:0] wpair_q;             // pairs completed this stage
  logic [WW-1:0]  w1, w2;
  logic [NBW-1:0] wx, wy;

  assign x0 = x0_q;
  assign x1 = x1_q;
  assign y0 = y0_q;
  assign y1 = y1_q;
  assign x2 = xq_head[0  +: CW];
  assign x3 = xq_head[CW +: CW];
  assign y2 = y_q[0  +: CW];
  assign y3 = y_q[CW +: CW];

  always_comb begin
    if (stage_q == SW'(0)) begin
      w1 = {y1, x1, y0, x0};
      w2 = {y3, x3, y2, x2};
    end else if (stage_q == SW'(1)) begin
      w1 = {y1, y0, x1, x0};
      w2 = {y3, y2, x3, x2};
    end else begin
      w1 = {x3, x2, x1, x0};
      w2 = {y3, y2, y1, y0};
    end
  end

  assign wx = wx_of(wpair_q, stage_q);
  assign wy = wx + wy_ofs(stage_q);

  logic           wen_q;
  logic [AW-1:0]  waddr_q;
  logic [WW-1:0]  wdata_q;
  logic           w1_fire;

  assign w1_fire = yv_q && half_q;
  assign wr_fire = w1_fire || pend_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      half_q    <= 1'b0;
      x0_q      <= '0;
      x1_q      <= '0;
      y0_q      <= '0;
      y1_q      <= '0;
      pend_q    <= 1'b0;
      w2_q      <= '0;
      w2_addr_q <= '0;
      wpair_q   <= '0;
    end else begin
      pend_q <= w1_fire;
      if (accept) begin
        half_q  <= 1'b0;
        wpair_q <= '0;
      end else if (yv_q) begin
        half_q <= !half_q;
        if (half_q) begin
          wpair_q <= wpair_q + 1'b1;      // wraps to 0 after 31
        end
      end
      if (yv_q && !half_q) begin
        x0_q <= xq_head[0  +: CW];
        x1_q <= xq_head[CW +: CW];
        y0_q <= y_q[0  +: CW];
        y1_q <= y_q[CW +: CW];
      end
      if (w1_fire) begin
        w2_q      <= w2;
        w2_addr_q <= wy;
      end
    end
  end

  // Write registers: load only on writes.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wen_q   <= 1'b0;
      waddr_q <= '0;
      wdata_q <= '0;
    end else begin
      wen_q <= wr_fire;
      if (w1_fire) begin
        waddr_q <= wbase + AW'(wx);
        wdata_q <= w1;
      end else if (pend_q) begin
        waddr_q <= wbase + AW'(w2_addr_q);
        wdata_q <= w2_q;
      end
    end
  end

  assign busy         = busy_q;
  assign done         = done_q;
  assign sram_rd_csb  = csb_q;
  assign sram_rd_addr = raddr_q;
  assign sram_wr_en   = wen_q;
  assign sram_wr_addr = waddr_q;
  assign sram_wr_data = wdata_q;
  assign mul_v        = ad_v;
  assign mul_d        = ad_d;
  assign mul_e        = ad_e;

endmodule
