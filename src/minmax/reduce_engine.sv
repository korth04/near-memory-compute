// Unsigned reduction (max or sum) over a contiguous range of SRAM words.
//
// Each 64-bit word holds LANES 32-bit elements. The engine issues one read
// per clock and consumes one word per clock once the pipeline is full.
//
//   op = OP_MAX: result = max of all elements (low DW bits, upper bits 0)
//   op = OP_SUM: result = sum of all elements, RW = 41 bits, never overflows
//
// The command inputs (start, op, base_addr, len_words) are registered at the
// block boundary first, so a long wire from the CPU side gets a whole cycle
// and no engine logic. That costs one cycle per scan, in A and B alike (A
// has the same engine inside its CPU-side block).
//
// Pipeline, for a read issued at edge k (csb_q/addr_q registered outputs):
//   edge k+1            the SRAM latches the address
//   edge k+2+rd_extra   rd_q captures the returning word
//   +1                  s1_q: lanes combined (lane max, or lane sum)
//   +1                  acc_q: accumulated; result_q on the last word
//
// rd_extra is the number of register stages that pipeline stations add on
// the read round trip (request toward the SRAM plus data back). It is a
// constant tied off at the top level for each floorplan, so this hardened
// block is the same in every configuration. The rd_q capture is gated by a
// valid bit delayed by that many cycles.
//
// The two compute stages each hold one adder or one comparator, so the
// 41-bit add has a cycle to itself (about 3 ns in sky130hd).
//
// Ranges that run past the last address wrap to 0. len_words == 0 finishes
// immediately with result 0.
import minmax_pkg::*;

module reduce_engine (
  input  logic          clk,
  input  logic          rst_n,
  // command interface (from the CPU side)
  input  logic          start,
  input  logic          op,
  input  logic [AW-1:0] base_addr,
  input  logic [LW-1:0] len_words,
  output logic          busy,
  output logic          done,
  output logic [RW-1:0] result,
  // static configuration: extra read-latency cycles (tied off at the top)
  input  logic [XW-1:0] rd_extra,
  // SRAM read port (directly, or through pipeline stations)
  output logic          sram_csb,
  output logic [AW-1:0] sram_addr,
  input  logic [WW-1:0] sram_dout
);

  // ---- command input register -------------------------------------------
  logic          start_r, op_r;
  logic [AW-1:0] base_r;
  logic [LW-1:0] len_r;

  // ---- issue stage -------------------------------------------------------
  logic          csb_q;
  logic [AW-1:0] addr_q;
  logic [LW-1:0] remain_q;   // reads still to issue after the current one
  logic          busy_q;
  logic          op_q;

  // ---- read-return tracking ----------------------------------------------
  // vsh_q[i]/lsh_q[i]: a read (and whether it is the last one) whose data
  // reaches the engine input i cycles from now relative to rd_extra = i.
  logic [MAX_EXTRA:0] vsh_q, lsh_q;
  logic               cap_v, cap_last;
  logic               rd_v_q, rd_last_q;
  logic [WW-1:0]      rd_q;

  // ---- compute stages ----------------------------------------------------
  logic [DW:0]   s1_q;            // lane max (zero-extended) or lane sum
  logic          s1_v_q, s1_last_q;
  logic [RW-1:0] acc_q;
  logic [RW-1:0] result_q;
  logic          done_q;

  logic          accept;
  logic          issue_last;
  logic [DW-1:0] lane0, lane1;
  logic [DW:0]   s1_next;
  logic [RW-1:0] s1_ext;
  logic [RW-1:0] acc_next;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      start_r <= 1'b0;
      op_r    <= OP_MAX;
      base_r  <= '0;
      len_r   <= '0;
    end else begin
      start_r <= start;
      op_r    <= op;
      base_r  <= base_addr;
      len_r   <= len_words;
    end
  end

  assign accept     = start_r && !busy_q;
  assign issue_last = !csb_q && (remain_q == '0);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      csb_q    <= 1'b1;
      addr_q   <= '0;
      remain_q <= '0;
    end else if (accept && (len_r != '0)) begin
      csb_q    <= 1'b0;
      addr_q   <= base_r;
      remain_q <= len_r - 1'b1;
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
      vsh_q     <= '0;
      lsh_q     <= '0;
      rd_v_q    <= 1'b0;
      rd_last_q <= 1'b0;
    end else begin
      vsh_q     <= {vsh_q[MAX_EXTRA-1:0], !csb_q};
      lsh_q     <= {lsh_q[MAX_EXTRA-1:0], issue_last};
      rd_v_q    <= cap_v;
      rd_last_q <= cap_last;
    end
  end

  assign cap_v    = vsh_q[rd_extra];
  assign cap_last = lsh_q[rd_extra];

  // Capture and compute registers load only on valid data, so idle cycles
  // don't toggle them.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rd_q <= '0;
    end else if (cap_v) begin
      rd_q <= sram_dout;
    end
  end

  // LANES == 2 (see minmax_pkg): one lane pair per word.
  assign lane0 = rd_q[0  +: DW];
  assign lane1 = rd_q[DW +: DW];

  always_comb begin
    if (op_q == OP_SUM) begin
      s1_next = {1'b0, lane0} + {1'b0, lane1};
    end else begin
      s1_next = {1'b0, (lane1 > lane0) ? lane1 : lane0};
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      s1_q      <= '0;
      s1_v_q    <= 1'b0;
      s1_last_q <= 1'b0;
    end else begin
      s1_v_q    <= rd_v_q;
      s1_last_q <= rd_last_q;
      if (rd_v_q) begin
        s1_q <= s1_next;
      end
    end
  end

  assign s1_ext = RW'(s1_q);

  always_comb begin
    if (op_q == OP_SUM) begin
      acc_next = acc_q + s1_ext;
    end else begin
      acc_next = (s1_ext > acc_q) ? s1_ext : acc_q;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy_q   <= 1'b0;
      op_q     <= OP_MAX;
      acc_q    <= '0;
      result_q <= '0;
      done_q   <= 1'b0;
    end else begin
      done_q <= 1'b0;
      if (accept) begin
        op_q  <= op_r;
        acc_q <= '0;
        if (len_r == '0) begin
          result_q <= '0;
          done_q   <= 1'b1;
        end else begin
          busy_q <= 1'b1;
        end
      end else if (s1_v_q) begin
        acc_q <= acc_next;
        if (s1_last_q) begin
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
