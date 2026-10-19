// Unsigned max over a contiguous range of SRAM words.
//
// Each 64-bit word holds LANES 32-bit elements; all lanes are compared every
// cycle, so the engine consumes one word per clock once the pipeline is full.
//
// Pipeline (one read issued per cycle):
//   edge k   : csb_q/addr_q (registered outputs) present the address
//   edge k+1 : SRAM latches the address; dout valid ~0.4 ns after the
//              following falling edge
//   edge k+2 : rd_q captures dout (half-cycle path: SRAM -> wire -> rd_q)
//   edge k+3 : acc_q / result_q updated from rd_q
//
// The SRAM-to-rd_q half-cycle path is the one whose wire length changes
// between version A (engine on the CPU side) and version B (engine next to
// the SRAM).
//
// Ranges that run past the last address wrap to 0. len_words == 0 finishes
// immediately with result 0.
import minmax_pkg::*;

module max_engine (
  input  logic          clk,
  input  logic          rst_n,
  // command interface (from the CPU side)
  input  logic          start,
  input  logic [AW-1:0] base_addr,
  input  logic [LW-1:0] len_words,
  output logic          busy,
  output logic          done,
  output logic [DW-1:0] result,
  // SRAM read port
  output logic          sram_csb,
  output logic [AW-1:0] sram_addr,
  input  logic [WW-1:0] sram_dout
);

  // ---- issue stage -------------------------------------------------------
  logic          csb_q;
  logic [AW-1:0] addr_q;
  logic [LW-1:0] remain_q;   // reads still to issue after the current one
  logic          busy_q;

  // ---- read-return tracking ----------------------------------------------
  logic          v1_q, last1_q;     // SRAM latched a read at this edge
  logic          rd_v_q, rd_last_q; // rd_q holds valid data
  logic [WW-1:0] rd_q;

  // ---- compare stage -----------------------------------------------------
  logic [DW-1:0] acc_q;
  logic [DW-1:0] result_q;
  logic          done_q;

  logic          accept;
  logic          issue_last;
  logic [DW-1:0] lane_max;
  logic [DW-1:0] acc_next;

  assign accept     = start && !busy_q;
  assign issue_last = !csb_q && (remain_q == '0);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      csb_q    <= 1'b1;
      addr_q   <= '0;
      remain_q <= '0;
    end else if (accept && (len_words != '0)) begin
      csb_q    <= 1'b0;
      addr_q   <= base_addr;
      remain_q <= len_words - 1'b1;
    end else if (!csb_q) begin
      if (issue_last) begin
        csb_q <= 1'b1;
      end else begin
        addr_q   <= addr_q + 1'b1;
        remain_q <= remain_q - 1'b1;
      end
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      v1_q      <= 1'b0;
      last1_q   <= 1'b0;
      rd_v_q    <= 1'b0;
      rd_last_q <= 1'b0;
    end else begin
      v1_q      <= !csb_q;
      last1_q   <= issue_last;
      rd_v_q    <= v1_q;
      rd_last_q <= last1_q;
    end
  end

  // Data capture is enabled only for valid returns, so idle cycles don't
  // toggle the 64 capture flops.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rd_q <= '0;
    end else if (v1_q) begin
      rd_q <= sram_dout;
    end
  end

  always_comb begin
    lane_max = rd_q[DW-1:0];
    for (int unsigned i = 1; i < LANES; i++) begin
      if (rd_q[i*DW +: DW] > lane_max) begin
        lane_max = rd_q[i*DW +: DW];
      end
    end
    acc_next = (lane_max > acc_q) ? lane_max : acc_q;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy_q   <= 1'b0;
      acc_q    <= '0;
      result_q <= '0;
      done_q   <= 1'b0;
    end else begin
      done_q <= 1'b0;
      if (accept) begin
        acc_q <= '0;
        if (len_words == '0) begin
          result_q <= '0;
          done_q   <= 1'b1;
        end else begin
          busy_q <= 1'b1;
        end
      end else if (rd_v_q) begin
        acc_q <= acc_next;
        if (rd_last_q) begin
          result_q <= acc_next;
          done_q   <= 1'b1;
          busy_q   <= 1'b0;
        end
      end
    end
  end

  assign busy      = busy_q;
  assign done      = done_q;
  assign result    = result_q;
  assign sram_csb  = csb_q;
  assign sram_addr = addr_q;

endmodule
