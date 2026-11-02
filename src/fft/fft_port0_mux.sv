// SRAM port 0 (RW) sharing between the FFT engine (writes during an FFT) and
// the CPU side (loads input / reads results while the engine is idle). It
// sits next to the SRAM in every variant: in F2 and F3 inside the near-memory
// block, in F0 as its own small block (fft_p0_station).
//
// The engine has priority. The CPU side only accesses the SRAM when the engine
// is idle, so in practice they never collide.
//
// Registers (identical in every variant, so all variants have the same
// cycle counts):
// - Output register on everything going to the SRAM. Both sources arrive
//   from flops (the engine's write registers, the CPU stub's port-0
//   registers), cross whatever distance separates them from this block, go
//   through the mux and land here; the SRAM then sees a short flop -> pin
//   path. The SRAM's write pins (din0, wmask0) are on its far (south) edge,
//   so even a near block's writes run ~400 um over the macro. History: CPU
//   signals unregistered failed at 1000 um (f2_s1000_g20, -0.16 ns); with
//   input registers instead, the near block's mux output -> din0 failed
//   (f2 -0.15 ns, f3 -0.25 ns, 2026-11-01). F0 had a separate engine write
//   register in its station block, which is now this output register.
// - Read-return register on dout0 to the CPU side (loads only on a CPU read).
//   The SRAM drives dout0 after the falling edge, so straight to a far CPU
//   side it had half a cycle for the whole distance (f2_s1000_g20 failed by
//   0.06 ns on it).
//
// Timing: an engine write registered by fft_core at edge j reaches the SRAM
// at j+2 (one cycle later than without the output register). The stage
// drain covers that: the next stage's first read reaches the SRAM at least
// two cycles after the stage's last write is issued (drain -> next stage ->
// read address register -> SRAM), so the write still lands first; the
// testbench's SRAM model checks for same-cycle read/write of one address
// (+sram_verbose). FFT cycle count unchanged (1146 per FFT in loop mode).
// CPU reads: host_re at k -> stub register -> output register here at k+1
// -> SRAM latches at k+2 -> dout0 after the falling edge -> read-return
// register at k+3 -> fft_cpu_stub captures at k+4.
import fft_pkg::*;

module fft_port0_mux (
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
