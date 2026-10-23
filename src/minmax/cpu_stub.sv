// CPU-side stand-in.
//
// Registers everything that crosses its boundary, so every wire between this
// block and the engine or SRAM is a timed flop-to-flop path. Its placement
// sets the "CPU" location in both versions.
//
// - Host pins (top-level I/O) drive commands and SRAM writes.
// - With host_loop set, the next scan starts as soon as the previous one
//   finishes, giving steady-state activity for power measurement.
// - Port 0 of the SRAM (RW) is used only for writes from here; the engine
//   reads through port 1.
import minmax_pkg::*;

module cpu_stub (
  input  logic          clk,
  input  logic          rst_n,
  // host interface (top-level pins)
  input  logic          host_start,
  input  logic          host_op,
  input  logic          host_loop,
  input  logic [AW-1:0] host_base,
  input  logic [LW-1:0] host_len,
  output logic          host_busy,
  output logic          host_done,
  output logic [RW-1:0] host_result,
  input  logic          host_we,
  input  logic [AW-1:0] host_waddr,
  input  logic [WW-1:0] host_wdata,
  input  logic [MW-1:0] host_wmask,
  // engine command interface
  output logic          eng_start,
  output logic          eng_op,
  output logic [AW-1:0] eng_base,
  output logic [LW-1:0] eng_len,
  input  logic          eng_done,
  input  logic [RW-1:0] eng_result,
  // SRAM port 0 (write only)
  output logic          sram_csb0,
  output logic          sram_web0,
  output logic [MW-1:0] sram_wmask0,
  output logic [AW-1:0] sram_addr0,
  output logic [WW-1:0] sram_din0
);

  logic          start_q, loop_q, hop_q, op_q;
  logic [AW-1:0] hbase_q, base_q;
  logic [LW-1:0] hlen_q, len_q;
  logic          eng_start_q;
  logic          eng_done_q;
  logic [RW-1:0] result_q;
  logic          outstanding_q;
  logic          host_done_q;

  logic          we_q;
  logic [AW-1:0] waddr_q;
  logic [WW-1:0] wdata_q;
  logic [MW-1:0] wmask_q;

  logic          launch;

  // A host start is taken only when no scan is outstanding. In loop mode a
  // finished scan relaunches with the stored base/len.
  assign launch = (start_q && !outstanding_q) || (loop_q && eng_done_q);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      start_q       <= 1'b0;
      loop_q        <= 1'b0;
      hop_q         <= OP_MAX;
      op_q          <= OP_MAX;
      hbase_q       <= '0;
      hlen_q        <= '0;
      base_q        <= '0;
      len_q         <= '0;
      eng_start_q   <= 1'b0;
      eng_done_q    <= 1'b0;
      result_q      <= '0;
      outstanding_q <= 1'b0;
      host_done_q   <= 1'b0;
    end else begin
      start_q     <= host_start;
      loop_q      <= host_loop;
      hop_q       <= host_op;
      hbase_q     <= host_base;
      hlen_q      <= host_len;
      eng_done_q  <= eng_done;
      eng_start_q <= launch;
      host_done_q <= eng_done_q;

      // op/base/len change only on a host launch, and reach the engine in
      // the same cycle as eng_start.
      if (start_q && !outstanding_q) begin
        op_q   <= hop_q;
        base_q <= hbase_q;
        len_q  <= hlen_q;
      end

      if (eng_done_q) begin
        result_q <= eng_result;
      end

      if (launch) begin
        outstanding_q <= 1'b1;
      end else if (eng_done_q) begin
        outstanding_q <= 1'b0;
      end
    end
  end

  // Write path: one register stage between host pins and SRAM port 0. Data
  // registers load only on writes to avoid idle toggling.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      we_q    <= 1'b0;
      waddr_q <= '0;
      wdata_q <= '0;
      wmask_q <= '0;
    end else begin
      we_q <= host_we;
      if (host_we) begin
        waddr_q <= host_waddr;
        wdata_q <= host_wdata;
        wmask_q <= host_wmask;
      end
    end
  end

  assign eng_start   = eng_start_q;
  assign eng_op      = op_q;
  assign eng_base    = base_q;
  assign eng_len     = len_q;

  assign host_busy   = outstanding_q;
  assign host_done   = host_done_q;
  assign host_result = result_q;

  assign sram_csb0   = !we_q;
  assign sram_web0   = !we_q;
  assign sram_wmask0 = wmask_q;
  assign sram_addr0  = waddr_q;
  assign sram_din0   = wdata_q;

endmodule
