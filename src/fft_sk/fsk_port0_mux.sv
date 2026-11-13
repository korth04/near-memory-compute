// SRAM port 0 (RW) sharing for the Stockham FFT: src/fft/fft_port0_mux at
// the 128-bit word width (same logic and registers; see that file for why
// each register is there and the history behind it).
//
// The engine (writes during an FFT) has priority over the CPU side (loads
// input / reads results while the engine is idle). It sits next to the SRAM
// in every variant: inside the near-memory block in F2 and F3, as its own
// small block (fsk_p0_station) in F0.
//
// Registers: an output register on everything to the SRAM, and a
// read-return register on dout0 to the CPU side (loads only on a CPU read).
// An engine write registered by fsk_core at edge j reaches the SRAM at j+2;
// the stage drain covers that (the next stage's first read reaches the SRAM
// later), which the testbench's SRAM model checks (+sram_verbose).
// CPU reads: host_re at k -> stub register -> output register here at k+1
// -> SRAM latches at k+2 -> dout0 after the falling edge -> read-return
// register at k+3 -> fsk_cpu_stub captures at k+4.
import fsk_pkg::*;

module fsk_port0_mux (
  input  logic          clk,
  input  logic          rst_n,
  // engine (write only)
  input  logic          eng_wr_en,
  input  logic [AW-1:0] eng_wr_addr,
  input  logic [WW-1:0] eng_wr_data,
  // CPU side (SRAM port 0 signals)
  input  logic          cpu_csb0,
  input  logic          cpu_web0,
  input  logic [MW-1:0] cpu_wmask0,
  input  logic [AW-1:0] cpu_addr0,
  input  logic [WW-1:0] cpu_din0,
  // SRAM port 0
  output logic          sram_csb0,
  output logic          sram_web0,
  output logic [MW-1:0] sram_wmask0,
  output logic [AW-1:0] sram_addr0,
  output logic [WW-1:0] sram_din0,
  // read data: from the SRAM, registered, to the CPU side
  input  logic [WW-1:0] sram_dout0,
  output logic [WW-1:0] cpu_dout0
);

  logic          csb_d, web_d;
  logic [MW-1:0] wmask_d;
  logic [AW-1:0] addr_d;
  logic [WW-1:0] din_d;

  logic          csb_q, web_q;
  logic [MW-1:0] wmask_q;
  logic [AW-1:0] addr_q;
  logic [WW-1:0] din_q;
  logic          rd_q;
  logic [WW-1:0] dout_q;

  always_comb begin
    csb_d   = eng_wr_en ? 1'b0        : cpu_csb0;
    web_d   = eng_wr_en ? 1'b0        : cpu_web0;
    wmask_d = eng_wr_en ? '1          : cpu_wmask0;
    addr_d  = eng_wr_en ? eng_wr_addr : cpu_addr0;
    din_d   = eng_wr_en ? eng_wr_data : cpu_din0;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      csb_q   <= 1'b1;
      web_q   <= 1'b1;
      wmask_q <= '0;
      addr_q  <= '0;
      din_q   <= '0;
      rd_q    <= 1'b0;
      dout_q  <= '0;
    end else begin
      csb_q <= csb_d;
      web_q <= web_d;
      // Address, mask and data load every cycle. Gating them with csb_d
      // made cpu_csb0, after its long crossing, the enable of ~80 flops:
      // f2_s1000_g20 failed by 0.28 ns on it. Idle toggling stays low: the
      // CPU stub's port-0 registers change only on an access, and the
      // engine writes every cycle within a stage, so the source only flips
      // at stage boundaries (the SRAM ignores these values while csb = 1).
      wmask_q <= wmask_d;
      addr_q  <= addr_d;
      din_q   <= din_d;
      // A read is at the SRAM this cycle (it latches at the next edge); its
      // data is captured one edge after that. Only the CPU reads on port 0.
      rd_q <= !csb_q && web_q;
      if (rd_q) begin
        dout_q <= sram_dout0;
      end
    end
  end

  assign sram_csb0   = csb_q;
  assign sram_web0   = web_q;
  assign sram_wmask0 = wmask_q;
  assign sram_addr0  = addr_q;
  assign sram_din0   = din_q;
  assign cpu_dout0   = dout_q;

endmodule
