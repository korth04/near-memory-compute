// CPU-side stand-in for the Stockham FFT: src/fft/fft_cpu_stub at the
// 128-bit word width (same logic).
//
// Registers everything that crosses its boundary, so every wire to the engine
// or the SRAM is a timed flop-to-flop path.
//
// - Host pins drive FFT commands and SRAM port 0 accesses (write input data,
//   read results). Host accesses are for when the engine is idle.
// - With host_loop set, the next FFT starts as soon as the previous one
//   finishes (steady-state activity for power measurement). The engine leaves
//   the source buffer unchanged, so every FFT in the loop is identical.
// - Reads: host_re at edge k -> port-0 register in fsk_port0_mux at k+1 ->
//   SRAM latches at k+2 -> data after the falling edge -> read-return
//   register in fsk_port0_mux at k+3 -> captured here at k+4 ->
//   host_rvalid / host_rdata.
import fsk_pkg::*;

module fsk_cpu_stub (
  input  logic          clk,
  input  logic          rst_n,
  // host interface (top-level pins)
  input  logic          host_start,
  input  logic          host_loop,
  input  logic [AW-1:0] host_src,
  input  logic [AW-1:0] host_dst,
  output logic          host_busy,
  output logic          host_done,
  input  logic          host_we,
  input  logic          host_re,
  input  logic [AW-1:0] host_addr,
  input  logic [WW-1:0] host_wdata,
  input  logic [MW-1:0] host_wmask,
  output logic          host_rvalid,
  output logic [WW-1:0] host_rdata,
  // engine command interface
  output logic          eng_start,
  output logic [AW-1:0] eng_src,
  output logic [AW-1:0] eng_dst,
  input  logic          eng_done,
  // SRAM port 0 (through fsk_port0_mux)
  output logic          sram_csb0,
  output logic          sram_web0,
  output logic [MW-1:0] sram_wmask0,
  output logic [AW-1:0] sram_addr0,
  output logic [WW-1:0] sram_din0,
  input  logic [WW-1:0] sram_dout0
);

  logic          start_q, loop_q;
  logic [AW-1:0] hsrc_q, hdst_q, src_q, dst_q;
  logic          eng_start_q, eng_done_q;
  logic          outstanding_q, host_done_q;
  logic          launch;

  assign launch = (start_q && !outstanding_q) || (loop_q && eng_done_q);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      start_q       <= 1'b0;
      loop_q        <= 1'b0;
      hsrc_q        <= '0;
      hdst_q        <= '0;
      src_q         <= '0;
      dst_q         <= '0;
      eng_start_q   <= 1'b0;
      eng_done_q    <= 1'b0;
      outstanding_q <= 1'b0;
      host_done_q   <= 1'b0;
    end else begin
      start_q     <= host_start;
      loop_q      <= host_loop;
      hsrc_q      <= host_src;
      hdst_q      <= host_dst;
      eng_done_q  <= eng_done;
      eng_start_q <= launch;
      host_done_q <= eng_done_q;

      // src/dst change only on a host launch, and reach the engine in the
      // same cycle as eng_start.
      if (start_q && !outstanding_q) begin
        src_q <= hsrc_q;
        dst_q <= hdst_q;
      end

      if (launch) begin
        outstanding_q <= 1'b1;
      end else if (eng_done_q) begin
        outstanding_q <= 1'b0;
      end
    end
  end

  // ---- SRAM port 0: one register stage from the host pins (and one more in
  // fsk_port0_mux) ---------------------------------------------------------------
  logic          we_q, re_q, rv1_q, rv2_q, rv3_q, rvalid_q;
  logic [AW-1:0] addr_q;
  logic [WW-1:0] wdata_q, rdata_q;
  logic [MW-1:0] wmask_q;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      we_q     <= 1'b0;
      re_q     <= 1'b0;
      addr_q   <= '0;
      wdata_q  <= '0;
      wmask_q  <= '0;
      rv1_q    <= 1'b0;
      rv2_q    <= 1'b0;
      rv3_q    <= 1'b0;
      rvalid_q <= 1'b0;
      rdata_q  <= '0;
    end else begin
      we_q     <= host_we;
      re_q     <= host_re && !host_we;
      rv1_q    <= re_q;
      rv2_q    <= rv1_q;
      rv3_q    <= rv2_q;
      rvalid_q <= rv3_q;
      if (host_we || host_re) begin
        addr_q <= host_addr;
      end
      if (host_we) begin
        wdata_q <= host_wdata;
        wmask_q <= host_wmask;
      end
      if (rv3_q) begin
        rdata_q <= sram_dout0;
      end
    end
  end

  assign eng_start   = eng_start_q;
  assign eng_src     = src_q;
  assign eng_dst     = dst_q;

  assign host_busy   = outstanding_q;
  assign host_done   = host_done_q;
  assign host_rvalid = rvalid_q;
  assign host_rdata  = rdata_q;

  assign sram_csb0   = !(we_q || re_q);
  assign sram_web0   = !we_q;
  assign sram_wmask0 = wmask_q;
  assign sram_addr0  = addr_q;
  assign sram_din0   = wdata_q;

endmodule
