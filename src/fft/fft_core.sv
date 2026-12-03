// Radix-2 DIF FFT core, N = 256 complex points, over one dual-port SRAM:
// everything in the FFT engine except the butterfly's multiplier.
//
// fft_core does the memory-facing work (sequencing, addresses, gather and
// scatter of SRAM words) and the add/subtract half of each butterfly:
//   x = (a + b) / 2       kept here, written back to the SRAM by this block
//   d = a - b             sent out to fft_bfly_mul with the twiddle exponent
//   y = d * w / 2         comes back from fft_bfly_mul
// So per butterfly 34 + 7 bits go out and 32 come back, instead of the 128
// bits of SRAM data the whole butterfly touches. Where fft_bfly_mul sits is
// the F2 experiment (fft_top_f2); fft_engine joins the two for F0 and F3.
//
// x waits in a small queue until its y returns. The queue makes the core
// independent of the multiplier's round-trip latency: y results come back in
// order, each with a valid bit, and each pops one x.
//
// Memory use
//   The input is read from src_base..src_base+127 (word addresses) and the
//   result is written to dst_base..dst_base+127: stage 0 reads src and writes
//   dst, stages 1..7 work in place in dst. The input is left unchanged, so a
//   loop of FFTs does identical work every time (steady state for power).
//   src == dst gives a plain in-place FFT. Addresses wrap at 256.
//   Output order is bit-reversed: X[k] is sample bitrev8(k) of dst.
//
// Ports: reads on SRAM port 1 (R), writes on SRAM port 0 (RW). One word read
// and one word written per clock in steady state, i.e. one butterfly per
// clock (the butterfly is fully pipelined).
//
// Schedule for stage s (butterfly span h = N/2 >> s samples):
//   s < 7 (h >= 2): the two operands of a butterfly sit in different words.
//     Words A and B = A + h/2 are read back to back. Lane 0 of A and B forms
//     one butterfly, lane 1 the next. Results go back to A (the two x) then
//     B (the two y).
//   s = 7 (h = 1): both operands sit in one word: read a word, one
//     butterfly, write the word.
//   Either way: 128 reads, 128 butterflies, 128 writes per stage, in the same
//   word order. So reads, butterflies and writes each use a plain counter
//   and the same address function; only valid bits travel down the pipeline.
//
// Between stages the pipeline drains (every word read in stage s is written
// back before stage s+1 reads), which avoids read-after-write hazards in the
// SRAM. Cost: 15 idle cycles per stage with the multiplier attached directly
// (~11% at N = 256); more if the round trip to fft_bfly_mul gets longer.
//
// Pipeline, read issued at edge k (registered SRAM outputs, as in minmax),
// with fft_bfly_mul attached directly (fft_engine):
//   k+1   SRAM latches the read address; data appears after the falling edge
//   k+2   rd_q captures the word
//   k+3   gather register (bf_*): operands and twiddle exponent
//   k+4   add register: d and e out to fft_bfly_mul; x into the queue
//   k+5   fft_bfly_mul input registers
//   k+11  fft_bfly_mul output (MUL_LAT = 6)
//   k+12  y return register
//   k+13  write registers (wr_*_q) -> fft_port0_mux output register at k+14
//         -> SRAM latches the write at k+15
// The command inputs (start, src_base, dst_base) are registered at the block
// boundary first, as in reduce_engine. Every output is a register.
import fft_pkg::*;

module fft_core (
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
  // SRAM port 0 (write), through fft_port0_mux
  output logic          sram_wr_en,
  output logic [AW-1:0] sram_wr_addr,
  output logic [WW-1:0] sram_wr_data,
  // to / from fft_bfly_mul
  output logic           mul_v,
  output logic [DCW-1:0] mul_d,     // {d_im, d_re}
  output logic [EW-1:0]  mul_e,     // twiddle exponent
  input  logic           mul_yv,
  input  logic [CW-1:0]  mul_y      // {im, re}
);

  localparam logic [SW-1:0] LAST_STAGE = SW'(LOGN - 1);

  // Word index (0..127) of the r-th access of stage s, for reads and writes.
  //   s < 7: access r is word A (r even) or B = A + hw (r odd) of pair r/2,
  //          hw = h/2 = 64 >> s words. A = pair index with a 0 inserted at
  //          bit log2(hw).
  //   s = 7: access r is word r.
  function automatic logic [NWB-1:0] word_of(input logic [NWB-1:0] r,
                                             input logic [SW-1:0]  s);
    logic [NWB-1:0] hw, lo, c;
    hw = NWB'(1 << (LOGN - 2)) >> s;
    lo = hw - NWB'(1);
    c  = {1'b0, r[NWB-1:1]};
    if (s == LAST_STAGE) begin
      word_of = r;
    end else begin
      word_of = ((c & ~lo) << 1) | (c & lo) | (r[0] ? hw : '0);
    end
  endfunction

  // Twiddle exponent of butterfly `lane` of pair c in stage s. The upper
  // operand is sample i = 2*A + lane (A = word_of(2c, s)); its exponent is
  // (i mod h) * 2^s = (i << s) mod N/2. Only the low 7-s bits of i survive
  // the shift, and those equal the low bits of 2c + lane (A keeps c's low
  // 6-s bits). So e = ((2c + lane) << s) mod N/2, with no word_of. In the
  // last stage (s = 7) this is 0, as it must be.
  function automatic logic [EW-1:0] exp_of(input logic [NWB-2:0] c,
                                           input logic           lane,
                                           input logic [SW-1:0]  s);
    exp_of = EW'({c, lane} << s);      // low bits of a left shift: width-safe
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
  logic [AW-1:0] src_q, dst_q;
  logic [4:0]    inflight_q;           // words read but not yet written back
  logic          accept, drained, wr_fire;

  assign accept  = start_r && !busy_q;
  assign drained = busy_q && !reading_q && (inflight_q == '0);

  // ---- read issue -----------------------------------------------------------------
  logic [NWB-1:0] rcnt_q;
  logic           csb_q;
  logic [AW-1:0]  raddr_q;
  logic [AW-1:0]  rbase;

  assign rbase = (stage_q == '0) ? src_q : dst_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy_q    <= 1'b0;
      done_q    <= 1'b0;
      stage_q   <= '0;
      reading_q <= 1'b0;
      src_q     <= '0;
      dst_q     <= '0;
      rcnt_q    <= '0;
    end else begin
      done_q <= 1'b0;
      if (accept) begin
        busy_q    <= 1'b1;
        stage_q   <= '0;
        reading_q <= 1'b1;
        src_q     <= src_r;
        dst_q     <= dst_r;
        rcnt_q    <= '0;
      end else if (reading_q) begin
        rcnt_q <= rcnt_q + 1'b1;          // wraps to 0 after 127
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
        raddr_q <= rbase + AW'(word_of(rcnt_q, stage_q));
      end
    end
  end

  // Reads issued minus writes issued. Back to 0 means the stage has drained.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      inflight_q <= '0;
    end else begin
      inflight_q <= inflight_q + {4'd0, reading_q} - {4'd0, wr_fire};
    end
  end

  // ---- read return -------------------------------------------------------------------
  logic          rv1_q, rv_q;
  logic [WW-1:0] rd_q;

  // FFT_RD_VALID: the cycle the word is on sram_rd_data.
`ifdef FFT_RD_STATION
  // fft_rq_station registers the read request and fft_rd_station the read
  // data (fft_top_f0st, FFT_STATIONS=2): the word arrives two cycles later. Only
  // the valid bit changes; the stage drain follows the writes, so each stage
  // gets two cycles longer by itself.
  logic          rvs1_q, rvs2_q;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rvs1_q <= 1'b0;
      rvs2_q <= 1'b0;
    end else begin
      rvs1_q <= rv1_q;
      rvs2_q <= rvs1_q;
    end
  end
`define FFT_RD_VALID rvs2_q
`else
`define FFT_RD_VALID rv1_q
`endif

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rv1_q <= 1'b0;
      rv_q  <= 1'b0;
      rd_q  <= '0;
    end else begin
      rv1_q <= !csb_q;
      rv_q  <= `FFT_RD_VALID;
      if (`FFT_RD_VALID) begin
        rd_q <= sram_rd_data;
      end
    end
  end
`undef FFT_RD_VALID

  // ---- gather: words -> butterfly operands ------------------------------------------
  logic           single;              // last stage: both operands in one word
  logic [NWB-1:0] gcnt_q;              // words received this stage
  logic [WW-1:0]  wa_q;                // word A, waiting for word B
  logic           hi_pend_q;           // lane-1 butterfly due next cycle
  logic [CW-1:0]  hi_a_q, hi_b_q;
  logic [EW-1:0]  hi_e_q;
  logic           is_b;
  logic [EW-1:0]  e_lane0, e_lane1;

  logic           g_v;                 // gather output (registered below)
  logic [CW-1:0]  g_a, g_b;
  logic [EW-1:0]  g_e;

  assign single  = (stage_q == LAST_STAGE);
  assign is_b    = !single && gcnt_q[0];
  // Pair index c = gcnt / 2 (read order is A, B). In the last stage the
  // exponent is 0 whatever gcnt is.
  assign e_lane0 = exp_of(gcnt_q[NWB-1:1], 1'b0, stage_q);
  assign e_lane1 = exp_of(gcnt_q[NWB-1:1], 1'b1, stage_q);

  always_comb begin
    g_v = 1'b0;
    g_a = hi_a_q;
    g_b = hi_b_q;
    g_e = hi_e_q;
    if (rv_q && single) begin
      g_v = 1'b1;
      g_a = rd_q[0  +: CW];
      g_b = rd_q[CW +: CW];
      g_e = e_lane0;                    // always 0 in the last stage
    end else if (rv_q && is_b) begin
      g_v = 1'b1;
      g_a = wa_q[0 +: CW];
      g_b = rd_q[0 +: CW];
      g_e = e_lane0;
    end else if (hi_pend_q) begin
      g_v = 1'b1;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      gcnt_q    <= '0;
      wa_q      <= '0;
      hi_pend_q <= 1'b0;
      hi_a_q    <= '0;
      hi_b_q    <= '0;
      hi_e_q    <= '0;
    end else begin
      hi_pend_q <= rv_q && is_b;
      if (accept) begin
        gcnt_q <= '0;
      end else if (rv_q) begin
        gcnt_q <= gcnt_q + 1'b1;
      end
      if (rv_q && !single && !is_b) begin
        wa_q <= rd_q;
      end
      if (rv_q && is_b) begin
        hi_a_q <= wa_q[CW +: CW];
        hi_b_q <= rd_q[CW +: CW];
        hi_e_q <= e_lane1;
      end
    end
  end

  // Gather register: operands and exponent of the next butterfly. Loads
  // only on valid operands.
  logic           bf_in_v;
  logic [CW-1:0]  bf_a, bf_b;
  logic [EW-1:0]  bf_e;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      bf_in_v <= 1'b0;
      bf_a    <= '0;
      bf_b    <= '0;
      bf_e    <= '0;
    end else begin
      bf_in_v <= g_v;
      if (g_v) begin
        bf_a <= g_a;
        bf_b <= g_b;
        bf_e <= g_e;
      end
    end
  end

  // ---- add/subtract half of the butterfly ---------------------------------------------
  // x = (a + b + 1) >>> 1 per component (round half up): bits [16:1] of the
  // 17-bit sum a + b + 1, which can't overflow (a + b is in [-65536, 65534]).
  // d = a - b, 17 bits per component, goes to fft_bfly_mul.
  logic signed [SDW-1:0] a_re, a_im, b_re, b_im;
  /* verilator lint_off UNUSEDSIGNAL */  // bit 0 is shifted out
  logic signed [SDW-1:0] xr_half, xi_half;
  /* verilator lint_on UNUSEDSIGNAL */
  logic        [CW-1:0]  x_new;

  assign a_re    = SDW'(signed'(bf_a[0  +: DW]));
  assign a_im    = SDW'(signed'(bf_a[DW +: DW]));
  assign b_re    = SDW'(signed'(bf_b[0  +: DW]));
  assign b_im    = SDW'(signed'(bf_b[DW +: DW]));
  assign xr_half = a_re + b_re + SDW'(1);
  assign xi_half = a_im + b_im + SDW'(1);
  assign x_new   = {xi_half[DW:1], xr_half[DW:1]};

  // Add register: the block's outputs to fft_bfly_mul.
  logic           ad_v;
  logic [DCW-1:0] ad_d;
  logic [EW-1:0]  ad_e;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ad_v <= 1'b0;
      ad_d <= '0;
      ad_e <= '0;
    end else begin
      ad_v <= bf_in_v;
      if (bf_in_v) begin
        ad_d <= {a_im - b_im, a_re - b_re};
        ad_e <= bf_e;
      end
    end
  end

  // y return register (block boundary). Loads only on valid results.
  logic          yv_q;
  logic [CW-1:0] y_q;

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

  // x queue: written with the add register, popped by each returning y.
  // Only one entry loads per butterfly (cheaper than shifting x through a
  // delay line as long as the round trip).
  logic [XQD-1:0][CW-1:0] xq_q;
  logic [XQB-1:0]         xq_wr_q, xq_rd_q;
  logic [CW-1:0]          xq_head;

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
  // Simulation check: the queue never overflows or underflows (Yosys
  // defines SYNTHESIS, so ORFS doesn't see this).
  logic [XQB-1:0] xq_occ;
  assign xq_occ = xq_wr_q - xq_rd_q;
  always @(posedge clk) begin
    if (rst_n && bf_in_v && !yv_q && xq_occ == XQB'(XQD - 1))
      $error("fft_core: x queue overflow");
    if (rst_n && yv_q && !bf_in_v && xq_occ == '0)
      $error("fft_core: y returned with the x queue empty");
  end
`endif

  // Butterfly results as the scatter sees them.
  logic          bf_out_v;
  logic [CW-1:0] bf_x, bf_y;

  assign bf_out_v = yv_q;
  assign bf_x     = xq_head;
  assign bf_y     = y_q;

  // ---- scatter: butterfly results -> words --------------------------------------------
  // Pair stages: lane-0 result is held; the lane-1 result completes word A
  // (written at once) and word B (written next cycle).
  logic           lane_q;              // next butterfly output is lane 1
  logic [CW-1:0]  x0_q, y0_q;
  logic           bw_pend_q;
  logic [WW-1:0]  bw_q;
  logic [NWB-1:0] wcnt_q;              // words written this stage
  logic [WW-1:0]  wdata;

  logic           wen_q;
  logic [AW-1:0]  waddr_q;
  logic [WW-1:0]  wdata_q;

  always_comb begin
    wr_fire = 1'b0;
    wdata   = bw_q;
    if (bw_pend_q) begin
      wr_fire = 1'b1;
    end else if (bf_out_v && single) begin
      wr_fire = 1'b1;
      wdata   = {bf_y, bf_x};
    end else if (bf_out_v && lane_q) begin
      wr_fire = 1'b1;
      wdata   = {bf_x, x0_q};
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      lane_q    <= 1'b0;
      x0_q      <= '0;
      y0_q      <= '0;
      bw_pend_q <= 1'b0;
      bw_q      <= '0;
      wcnt_q    <= '0;
    end else begin
      bw_pend_q <= bf_out_v && !single && lane_q;
      if (accept) begin
        lane_q <= 1'b0;
        wcnt_q <= '0;
      end else begin
        if (bf_out_v && !single) begin
          lane_q <= !lane_q;
        end
        if (wr_fire) begin
          wcnt_q <= wcnt_q + 1'b1;
        end
      end
      if (bf_out_v && !single && !lane_q) begin
        x0_q <= bf_x;
        y0_q <= bf_y;
      end
      if (bf_out_v && !single && lane_q) begin
        bw_q <= {bf_y, y0_q};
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
      if (wr_fire) begin
        waddr_q <= dst_q + AW'(word_of(wcnt_q, stage_q));
        wdata_q <= wdata;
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
